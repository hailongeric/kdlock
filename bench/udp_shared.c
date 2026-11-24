// SPDX-License-Identifier: GPL-2.0
/*
 * udp_shared: threads of one process on one UDP socket.
 *
 *   udp_shared -t THREADS [-s SECONDS] [-b BYTES] [-w WARMUP]
 *
 * The socket is bound to 127.0.0.1 on an ephemeral port. Thread i runs on
 * CPU i and loops: sendto() of BYTES to the socket's own address, then
 * recv() from it. Every datagram of every thread goes through the one
 * socket: enqueued in the sender's loopback softirq
 * (__udp_enqueue_schedule_skb(), sk_receive_queue.lock), dequeued by
 * whichever thread receives next (__skb_recv_udp(), the reader queue and
 * sk_receive_queue locks), with the socket's receive memory accounting and
 * the wake-ups of threads waiting in recv() in between. A thread may
 * receive another thread's datagram; the queue never runs dry for all of
 * them, since each waits only after it sent one.
 *
 * Output, as will-it-scale prints it: round trips (send + receive) per
 * second over SECONDS after WARMUP, "average:N", and the datagrams lost
 * (receive timeouts) on another line.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define MAX_THREADS	1024

struct counter {
	_Atomic unsigned long long n;
	char pad[64 - sizeof(unsigned long long)];
} __attribute__((aligned(64)));

static struct counter done[MAX_THREADS];
static _Atomic unsigned long long timeouts;
static _Atomic int stop, ready;
static int fd, bytes = 16;
static struct sockaddr_in self;

static void *worker(void *arg)
{
	long i = (long)arg;
	char buf[65536];
	cpu_set_t set;

	CPU_ZERO(&set);
	CPU_SET(i % CPU_SETSIZE, &set);
	pthread_setaffinity_np(pthread_self(), sizeof(set), &set);
	memset(buf, (int)i, sizeof(buf));
	atomic_fetch_add(&ready, 1);
	while (!atomic_load(&stop)) {
		if (sendto(fd, buf, bytes, 0, (struct sockaddr *)&self, sizeof(self)) < 0) {
			if (errno == ENOBUFS || errno == EAGAIN)
				continue;
			perror("sendto");
			exit(1);
		}
		/* Each thread has one datagram in flight; a lost one times out. */
		while (recv(fd, buf, sizeof(buf), 0) < 0) {
			if (errno == EAGAIN || errno == EWOULDBLOCK) {
				atomic_fetch_add(&timeouts, 1);
				break;
			}
			if (errno != EINTR) {
				perror("recv");
				exit(1);
			}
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
	int threads = 1, seconds = 10, warmup = 1, opt, rcvbuf = 16 << 20;
	struct timeval tmo = { .tv_sec = 1 };
	socklen_t len = sizeof(self);
	pthread_t tid[MAX_THREADS];
	unsigned long long c0, c1;
	double t0, t1;
	long i;

	while ((opt = getopt(argc, argv, "t:s:b:w:")) != -1) {
		switch (opt) {
		case 't': threads = atoi(optarg); break;
		case 's': seconds = atoi(optarg); break;
		case 'b': bytes = atoi(optarg); break;
		case 'w': warmup = atoi(optarg); break;
		default:
			fprintf(stderr, "usage: %s -t THREADS [-s SECONDS] [-b BYTES] [-w WARMUP]\n", argv[0]);
			return 2;
		}
	}
	if (threads < 1 || threads > MAX_THREADS || bytes < 1 || bytes > 65000) {
		fprintf(stderr, "bad arguments\n");
		return 2;
	}
	fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) {
		perror("socket");
		return 1;
	}
	/* Room for every thread's datagram; FORCE needs CAP_NET_ADMIN. */
	if (setsockopt(fd, SOL_SOCKET, SO_RCVBUFFORCE, &rcvbuf, sizeof(rcvbuf)) < 0)
		setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &rcvbuf, sizeof(rcvbuf));
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tmo, sizeof(tmo));
	memset(&self, 0, sizeof(self));
	self.sin_family = AF_INET;
	self.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (bind(fd, (struct sockaddr *)&self, sizeof(self)) < 0 ||
	    getsockname(fd, (struct sockaddr *)&self, &len) < 0) {
		perror("bind");
		return 1;
	}
	for (i = 0; i < threads; i++)
		if (pthread_create(&tid[i], NULL, worker, (void *)i)) {
			perror("pthread_create");
			return 1;
		}
	while (atomic_load(&ready) < threads)
		usleep(1000);
	sleep(warmup);
	c0 = total(threads);
	t0 = now();
	sleep(seconds);
	c1 = total(threads);
	t1 = now();
	atomic_store(&stop, 1);
	for (i = 0; i < threads; i++)
		pthread_join(tid[i], NULL);
	printf("threads:%d bytes:%d lost:%llu\n", threads, bytes, atomic_load(&timeouts));
	printf("average:%.0f\n", (c1 - c0) / (t1 - t0));
	return 0;
}
