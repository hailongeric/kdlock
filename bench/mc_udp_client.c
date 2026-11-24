// SPDX-License-Identifier: GPL-2.0
/*
 * mc_udp_client: load for memcached's UDP protocol (memcached -U PORT).
 *
 *   mc_udp_client -s HOST -u PORT -t THREADS [-c FIRST_CPU] [-w WINDOW]
 *                 [-k KEYS] [-d SECONDS] [-v VALUE_BYTES]
 *
 * memcached serves UDP from one socket that every worker thread reads
 * (it dup()s the socket for each thread), so its receive queue is shared by
 * all workers. This client stores KEYS keys once, then runs THREADS
 * threads, thread i pinned to CPU FIRST_CPU + i, each with its own
 * connected UDP socket and WINDOW requests in flight: "get key:N" in one
 * datagram with memcached's 8-byte frame header (request id, sequence 0,
 * 1 datagram, reserved). A reply completes its request id; a request
 * without a reply after 200 ms is sent again and counted as lost. Prints
 * gets per second over SECONDS after one second of warm-up ("average:N"),
 * and hits, misses and losses.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define MAX_THREADS	256
#define MAX_WINDOW	64

static struct sockaddr_in srv;
static int nkeys = 10000, window = 8, vbytes = 32, first_cpu;
static _Atomic int stop, counting;
static _Atomic unsigned long long gets, hits, misses, lost;

static double now(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec * 1e-9;
}

static int udp_socket(void)
{
	int fd = socket(AF_INET, SOCK_DGRAM, 0);

	if (fd < 0 || connect(fd, (struct sockaddr *)&srv, sizeof(srv)) < 0) {
		perror("socket/connect");
		exit(1);
	}
	return fd;
}

static int frame(char *buf, unsigned short id, const char *cmd, int len)
{
	unsigned short h[4] = { htons(id), 0, htons(1), 0 };

	memcpy(buf, h, 8);
	memcpy(buf + 8, cmd, len);
	return 8 + len;
}

static void preload(void)
{
	char cmd[512], buf[600], rep[2048], val[256];
	int fd = udp_socket(), i, n;
	struct pollfd p = { .fd = fd, .events = POLLIN };

	memset(val, 'v', vbytes);
	val[vbytes] = 0;
	for (i = 0; i < nkeys; i++) {
		n = snprintf(cmd, sizeof(cmd), "set key:%d 0 0 %d\r\n%s\r\n", i, vbytes, val);
		n = frame(buf, (unsigned short)i, cmd, n);
		send(fd, buf, n, 0);
		if (poll(&p, 1, 1000) <= 0 || recv(fd, rep, sizeof(rep), 0) < 8) {
			fprintf(stderr, "preload: no reply for key %d\n", i);
			exit(1);
		}
	}
	close(fd);
}

static void *worker(void *arg)
{
	long t = (long)arg;
	unsigned short id = 0;
	double sent_at[MAX_WINDOW];
	unsigned short slot_id[MAX_WINDOW];
	unsigned int rng = 2654435761u * (t + 1);
	char buf[600], rep[4096], cmd[64];
	int fd = udp_socket(), i, n;
	cpu_set_t set;

	CPU_ZERO(&set);
	CPU_SET(first_cpu + t, &set);
	pthread_setaffinity_np(pthread_self(), sizeof(set), &set);

	for (i = 0; i < window; i++) {
		rng = rng * 1103515245 + 12345;
		n = snprintf(cmd, sizeof(cmd), "get key:%u\r\n", (rng >> 8) % nkeys);
		slot_id[i] = ++id;
		send(fd, buf, frame(buf, slot_id[i], cmd, n), 0);
		sent_at[i] = now();
	}
	while (!atomic_load(&stop)) {
		struct pollfd p = { .fd = fd, .events = POLLIN };
		double t1;
		unsigned short rid;

		if (poll(&p, 1, 50) > 0 && (n = recv(fd, rep, sizeof(rep), 0)) >= 8) {
			memcpy(&rid, rep, 2);
			rid = ntohs(rid);
			for (i = 0; i < window; i++)
				if (slot_id[i] == rid)
					break;
			if (i < window) {
				if (atomic_load(&counting)) {
					atomic_fetch_add_explicit(&gets, 1, memory_order_relaxed);
					if (n > 13 && !memcmp(rep + 8, "VALUE", 5))
						atomic_fetch_add_explicit(&hits, 1, memory_order_relaxed);
					else
						atomic_fetch_add_explicit(&misses, 1, memory_order_relaxed);
				}
				rng = rng * 1103515245 + 12345;
				n = snprintf(cmd, sizeof(cmd), "get key:%u\r\n", (rng >> 8) % nkeys);
				slot_id[i] = ++id;
				send(fd, buf, frame(buf, slot_id[i], cmd, n), 0);
				sent_at[i] = now();
			}
		}
		/* Requests (or replies) the network dropped: send again. */
		t1 = now();
		for (i = 0; i < window; i++)
			if (t1 - sent_at[i] > 0.2) {
				if (atomic_load(&counting))
					atomic_fetch_add_explicit(&lost, 1, memory_order_relaxed);
				rng = rng * 1103515245 + 12345;
				n = snprintf(cmd, sizeof(cmd), "get key:%u\r\n", (rng >> 8) % nkeys);
				slot_id[i] = ++id;
				send(fd, buf, frame(buf, slot_id[i], cmd, n), 0);
				sent_at[i] = t1;
			}
	}
	close(fd);
	return NULL;
}

int main(int argc, char **argv)
{
	const char *host = "127.0.0.1";
	int port = 11411, threads = 16, secs = 10, opt;
	pthread_t tid[MAX_THREADS];
	unsigned long long g0, g1;
	double t0, t1;
	long i;

	while ((opt = getopt(argc, argv, "s:u:t:c:w:k:d:v:")) != -1) {
		switch (opt) {
		case 's': host = optarg; break;
		case 'u': port = atoi(optarg); break;
		case 't': threads = atoi(optarg); break;
		case 'c': first_cpu = atoi(optarg); break;
		case 'w': window = atoi(optarg); break;
		case 'k': nkeys = atoi(optarg); break;
		case 'd': secs = atoi(optarg); break;
		case 'v': vbytes = atoi(optarg); break;
		default:
			fprintf(stderr, "usage: %s -s HOST -u PORT -t THREADS [-c CPU] [-w WINDOW] [-k KEYS] [-d S] [-v BYTES]\n", argv[0]);
			return 2;
		}
	}
	if (threads < 1 || threads > MAX_THREADS || window < 1 || window > MAX_WINDOW ||
	    vbytes < 1 || vbytes > 200 || nkeys < 1) {
		fprintf(stderr, "bad arguments\n");
		return 2;
	}
	memset(&srv, 0, sizeof(srv));
	srv.sin_family = AF_INET;
	srv.sin_port = htons(port);
	inet_pton(AF_INET, host, &srv.sin_addr);
	preload();
	for (i = 0; i < threads; i++)
		pthread_create(&tid[i], NULL, worker, (void *)i);
	sleep(1);
	atomic_store(&counting, 1);
	g0 = atomic_load(&gets);
	t0 = now();
	sleep(secs);
	g1 = atomic_load(&gets);
	t1 = now();
	atomic_store(&counting, 0);
	atomic_store(&stop, 1);
	for (i = 0; i < threads; i++)
		pthread_join(tid[i], NULL);
	printf("gets:%llu hits:%llu misses:%llu lost:%llu\n", (unsigned long long)atomic_load(&gets),
	       (unsigned long long)atomic_load(&hits), (unsigned long long)atomic_load(&misses),
	       (unsigned long long)atomic_load(&lost));
	printf("average:%.0f\n", (g1 - g0) / (t1 - t0));
	return 0;
}
