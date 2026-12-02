// SPDX-License-Identifier: GPL-2.0
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define MAX_WORKERS 128

/* Every alias maps offset zero of the same memfd. The mutex admits values
 * 0 (free), 1 (locked), and 2 (possibly contended). */
struct shared_page {
	_Atomic unsigned int word;
	_Alignas(64) uint64_t counter;
};

struct counts {
	unsigned long mismatches, waits, woken;
};

struct control {
	_Atomic unsigned int ready, go;
	struct counts per_worker[MAX_WORKERS];
};

static struct control *control;
static char *slots;
static size_t page_size;
static int fd, iterations, cpus[MAX_WORKERS];
static pid_t parent_pid;

_Static_assert(sizeof(unsigned int) == 4 && ATOMIC_INT_LOCK_FREE == 2,
	       "the Linux futex word must be a lock-free 32-bit integer");

static void fail(const char *operation)
{
	perror(operation);
	_exit(1);
}

static void pthread_check(int error, const char *operation)
{
	if (error) {
		errno = error;
		fail(operation);
	}
}

static long futex(_Atomic unsigned int *word, int operation, unsigned int value)
{
	return syscall(SYS_futex, word, operation, value, NULL, NULL, 0);
}

static void acquire(_Atomic unsigned int *word, struct counts *counts)
{
	unsigned int value = 0;
	if (atomic_compare_exchange_strong(word, &value, 1))
		return;
	while (atomic_exchange(word, 2) != 0) {
		if (futex(word, FUTEX_WAIT, 2) == 0)
			counts->waits++;
		else if (errno != EAGAIN && errno != EINTR)
			fail("FUTEX_WAIT on contended mutex");
	}
}

static void release(_Atomic unsigned int *word, struct counts *counts)
{
	if (atomic_exchange(word, 0) == 2) {
		long woken = futex(word, FUTEX_WAKE, 1);
		if (woken < 0)
			fail("FUTEX_WAKE");
		counts->woken += (unsigned long)woken;
	}
}

static void *worker(void *arg)
{
	int index = *(int *)arg;
	cpu_set_t set;
	CPU_ZERO(&set);
	CPU_SET(cpus[index], &set);
	if (sched_setaffinity(0, sizeof(set), &set))
		fail("sched_setaffinity");

	/* MAP_FIXED replaces only this worker's page of our reserved range.
	 * Threads see every worker's alias. A child sees only its own alias. */
	struct shared_page *page = mmap(slots + index * page_size, page_size,
		PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, fd, 0);
	if (page == MAP_FAILED)
		fail("mmap shared alias");
	atomic_fetch_add(&control->ready, 1);
	while (!atomic_load(&control->go))
		sched_yield();

	struct counts counts = {0};
	for (int i = 0; i < iterations; i++) {
		/* A waiter must read a live mutex value in [0,2]. The read must
		 * return EAGAIN through the same API in both address-space arms. */
		if (futex(&page->word, FUTEX_WAIT, UINT_MAX) != -1 || errno != EAGAIN) {
			fprintf(stderr, "worker %d: expected EAGAIN on known mismatch\n", index);
			_exit(1);
		}
		counts.mismatches++;
		acquire(&page->word, &counts);
		page->counter++;
		release(&page->word, &counts);
	}
	control->per_worker[index] = counts;
	return NULL;
}

static int number(const char *arg, int limit)
{
	char *end;
	errno = 0;
	long value = strtol(arg, &end, 10);
	if (errno || *arg == '\0' || *end || value < 1 || value > limit) {
		fprintf(stderr, "expected an integer in [1,%d]: %s\n", limit, arg);
		exit(2);
	}
	return value;
}

int main(int argc, char **argv)
{
	if (argc != 4 || (strcmp(argv[1], "threads") && strcmp(argv[1], "processes"))) {
		fprintf(stderr, "usage: %s threads|processes WORKERS ITERATIONS\n", argv[0]);
		return 2;
	}
	int processes = !strcmp(argv[1], "processes");
	int workers = number(argv[2], MAX_WORKERS);
	iterations = number(argv[3], INT_MAX);
	cpu_set_t allowed;
	if (sched_getaffinity(0, sizeof(allowed), &allowed))
		fail("sched_getaffinity");
	int ncpu = 0;
	for (int cpu = 0; cpu < CPU_SETSIZE && ncpu < workers; cpu++)
		if (CPU_ISSET(cpu, &allowed))
			cpus[ncpu++] = cpu;
	if (ncpu != workers || workers < 2) {
		fprintf(stderr, "need at least two workers and one allowed CPU per worker\n");
		return 2;
	}

	page_size = (size_t)sysconf(_SC_PAGESIZE);
	fd = memfd_create("futex-word", MFD_CLOEXEC);
	if (fd < 0 || ftruncate(fd, page_size))
		fail("create backing page");
	control = mmap(NULL, sizeof(*control), PROT_READ | PROT_WRITE,
		       MAP_SHARED | MAP_ANONYMOUS, -1, 0);
	slots = mmap(NULL, workers * page_size, PROT_NONE,
		     MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	/* Keep this additional alias in the parent for initialization and the
	 * final read. No worker ever supplies it in a futex syscall. */
	struct shared_page *summary = mmap(NULL, page_size, PROT_READ | PROT_WRITE,
					    MAP_SHARED, fd, 0);
	if (control == MAP_FAILED || slots == MAP_FAILED || summary == MAP_FAILED)
		fail("reserve mappings");
	atomic_init(&control->ready, 0);
	atomic_init(&control->go, 0);
	atomic_init(&summary->word, 0);
	summary->counter = 0;

	pthread_t threads[MAX_WORKERS];
	pid_t pids[MAX_WORKERS];
	int indices[MAX_WORKERS];
	parent_pid = getpid();
	alarm(120);
	for (int i = 0; i < workers; i++) {
		indices[i] = i;
		if (processes) {
			pids[i] = fork();
			if (pids[i] < 0)
				fail("fork");
			if (!pids[i]) {
				if (prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != parent_pid)
					_exit(1);
				worker(&indices[i]);
				_exit(0);
			}
		} else {
			pthread_check(pthread_create(&threads[i], NULL, worker, &indices[i]),
				      "pthread_create");
		}
	}
	while (atomic_load(&control->ready) != (unsigned int)workers)
		usleep(1000);
	atomic_store(&control->go, 1);
	for (int i = 0; i < workers; i++) {
		if (processes) {
			int status;
			if (waitpid(pids[i], &status, 0) != pids[i] ||
			    !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
				fprintf(stderr, "worker %d failed\n", i);
				return 1;
			}
		} else {
			pthread_check(pthread_join(threads[i], NULL), "pthread_join");
		}
	}
	alarm(0);
	struct counts sum = {0};
	for (int i = 0; i < workers; i++) {
		sum.mismatches += control->per_worker[i].mismatches;
		sum.waits += control->per_worker[i].waits;
		sum.woken += control->per_worker[i].woken;
	}
	unsigned long expected = (unsigned long)workers * iterations;
	printf("arm=%s workers=%d iterations=%d counter=%llu mismatch_eagain=%lu "
	       "wait_returns=%lu wake_recipients=%lu aliases=%p+%zu*i\n",
	       argv[1], workers, iterations, (unsigned long long)summary->counter,
	       sum.mismatches, sum.waits, sum.woken, (void *)slots, page_size);
	return !(summary->counter == expected && sum.mismatches == expected &&
		 sum.waits > 0 && sum.woken > 0 && atomic_load(&summary->word) == 0);
}
