// SPDX-License-Identifier: GPL-2.0
/*
 * rcu_lat: how long RCU grace periods take right now.
 *
 *   rcu_lat -d SECONDS [-c CPU]
 *
 * membarrier(MEMBARRIER_CMD_GLOBAL) returns after synchronize_rcu(), so its
 * duration is one grace period as a caller sees it. Called back to back
 * for SECONDS from CPU (default: the last online one, pinned); prints the
 * number of calls and the mean, median, 90th percentile and maximum in
 * microseconds. A CPU that spins with preemption disabled reports no
 * quiescent state, so waiters held in such a spin for long stretch every
 * grace period, and with them every RCU-deferred free.
 */
#define _GNU_SOURCE
#include <linux/membarrier.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define MAX	200000

static double now(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec * 1e-9;
}

static int cmp(const void *a, const void *b)
{
	double x = *(const double *)a, y = *(const double *)b;

	return x < y ? -1 : x > y;
}

int main(int argc, char **argv)
{
	static double lat[MAX];
	int secs = 4, cpu = sysconf(_SC_NPROCESSORS_ONLN) - 1, opt, n = 0;
	double end, sum = 0;
	cpu_set_t set;

	while ((opt = getopt(argc, argv, "d:c:")) != -1) {
		switch (opt) {
		case 'd': secs = atoi(optarg); break;
		case 'c': cpu = atoi(optarg); break;
		default:
			fprintf(stderr, "usage: %s -d SECONDS [-c CPU]\n", argv[0]);
			return 2;
		}
	}
	CPU_ZERO(&set);
	CPU_SET(cpu, &set);
	sched_setaffinity(0, sizeof(set), &set);
	end = now() + secs;
	while (now() < end && n < MAX) {
		double t0 = now();

		if (syscall(SYS_membarrier, MEMBARRIER_CMD_GLOBAL, 0, 0)) {
			perror("membarrier");
			return 1;
		}
		lat[n] = (now() - t0) * 1e6;
		sum += lat[n++];
	}
	if (!n)
		return 1;
	qsort(lat, n, sizeof(lat[0]), cmp);
	printf("grace periods %d mean %.0f us median %.0f us p90 %.0f us max %.0f us\n",
	       n, sum / n, lat[n / 2], lat[n * 9 / 10], lat[n - 1]);
	return 0;
}
