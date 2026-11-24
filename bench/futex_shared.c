// SPDX-License-Identifier: GPL-2.0
/*
 * futex_shared: threads of one process on one futex word.
 *
 *   futex_shared -t THREADS [-s SECONDS] [-w WARMUP] -m wait|mutex
 *
 * Thread i runs on CPU i. Every futex call on the word takes the same
 * hash-bucket lock (hb->lock, a spinlock), and inside it reads or updates
 * the word in user memory: futex_get_value_locked() under
 * pagefault_disable(), the user access the copy may make behind its guard.
 *
 *   wait   FUTEX_WAIT_PRIVATE with a value the word never has: the kernel
 *          locks the bucket, reads the word, sees the mismatch, unlocks and
 *          returns EAGAIN. Pure bucket-lock contention around a user read.
 *   mutex  a futex mutex (the three-state one of Drepper's "Futexes Are
 *          Tricky") around a counter: waiters sleep in FUTEX_WAIT, the
 *          unlocker wakes one with FUTEX_WAKE. A wrong word read in the
 *          kernel loses a wake-up (a thread sleeps for good: the run hangs
 *          and the timeout below ends it) or breaks nothing; the counter
 *          must equal the operations done.
 *
 * Output, as will-it-scale prints it: operations per second over SECONDS
 * after WARMUP, "average:N", and for mutex "ok" or "MISMATCH".
 */
#define _GNU_SOURCE
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define MAX_THREADS	1024

struct counter {
	_Atomic unsigned long long n;
	char pad[64 - sizeof(unsigned long long)];
} __attribute__((aligned(64)));

static struct counter done[MAX_THREADS];
static _Atomic int stop, ready, go;
static _Atomic unsigned int word __attribute__((aligned(64)));
static unsigned long long shared_count __attribute__((aligned(64)));
static int mode_mutex;

static long futex(_Atomic unsigned int *uaddr, int op, unsigned int val)
{
	return syscall(SYS_futex, uaddr, op, val, NULL, NULL, 0);
}

/* 0 free, 1 locked, 2 locked with waiters. */
static void mutex_lock(void)
{
	unsigned int c = 0;

	if (atomic_compare_exchange_strong(&word, &c, 1))
		return;
	if (c != 2)
		c = atomic_exchange(&word, 2);
	while (c != 0) {
		futex(&word, FUTEX_WAIT_PRIVATE, 2);
		c = atomic_exchange(&word, 2);
	}
}

static void mutex_unlock(void)
{
	if (atomic_fetch_sub(&word, 1) != 1) {
		atomic_store(&word, 0);
		futex(&word, FUTEX_WAKE_PRIVATE, 1);
	}
}

static void *worker(void *arg)
{
	long i = (long)arg;
	cpu_set_t set;

	CPU_ZERO(&set);
	CPU_SET(i % CPU_SETSIZE, &set);
	pthread_setaffinity_np(pthread_self(), sizeof(set), &set);
	atomic_fetch_add(&ready, 1);
	while (!atomic_load(&go))
		;
	while (!atomic_load(&stop)) {
		if (mode_mutex) {
			mutex_lock();
			shared_count++;
			mutex_unlock();
		} else if (futex(&word, FUTEX_WAIT_PRIVATE, 1) == 0) {
			fprintf(stderr, "FUTEX_WAIT returned 0 on a word that is never 1\n");
			exit(1);
		}
		atomic_fetch_add_explicit(&done[i].n, 1, memory_order_relaxed);
	}
	return NULL;
}

static unsigned long long total(int n)
{
	unsigned long long s = 0;
	int i;

	for (i = 0; i < n; i++)
		s += atomic_load_explicit(&done[i].n, memory_order_relaxed);
	return s;
}

static double now(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec * 1e-9;
}

int main(int argc, char **argv)
{
	int threads = 1, seconds = 10, warmup = 1, opt;
	pthread_t tid[MAX_THREADS];
	unsigned long long c0, c1, all;
	const char *mode = "wait";
	double t0, t1;
	long i;

	while ((opt = getopt(argc, argv, "t:s:w:m:")) != -1) {
		switch (opt) {
		case 't': threads = atoi(optarg); break;
		case 's': seconds = atoi(optarg); break;
		case 'w': warmup = atoi(optarg); break;
		case 'm': mode = optarg; break;
		default:
			fprintf(stderr, "usage: %s -t THREADS [-s SECONDS] [-w WARMUP] -m wait|mutex\n", argv[0]);
			return 2;
		}
	}
	if (threads < 1 || threads > MAX_THREADS ||
	    (strcmp(mode, "wait") && strcmp(mode, "mutex"))) {
		fprintf(stderr, "bad arguments\n");
		return 2;
	}
	mode_mutex = !strcmp(mode, "mutex");
	/* A run that loses a wake-up hangs: end it, the caller sees no average. */
	alarm(warmup + seconds + 30);
	for (i = 0; i < threads; i++)
		if (pthread_create(&tid[i], NULL, worker, (void *)i)) {
			perror("pthread_create");
			return 1;
		}
	while (atomic_load(&ready) < threads)
		usleep(1000);
	atomic_store(&go, 1);
	sleep(warmup);
	c0 = total(threads);
	t0 = now();
	sleep(seconds);
	c1 = total(threads);
	t1 = now();
	atomic_store(&stop, 1);
	for (i = 0; i < threads; i++)
		pthread_join(tid[i], NULL);
	all = total(threads);
	printf("threads:%d mode:%s", threads, mode);
	if (mode_mutex)
		printf(" count:%llu ops:%llu %s", shared_count, all,
		       shared_count == all ? "ok" : "MISMATCH");
	printf("\naverage:%.0f\n", (c1 - c0) / (t1 - t0));
	return mode_mutex && shared_count != all;
}
