// SPDX-License-Identifier: GPL-2.0
/*
 * ksample: a system-wide IP profile that leaves delegation alone.
 *
 *   ksample -d SECONDS [-F HZ] [-c CPUS] > samples.txt
 *
 * `perf record` asks for mmap side-band records (attr.mmap), and while any
 * such event exists every mmap(), munmap() and brk() calls
 * perf_event_mmap() -> perf_iterate_sb(), which reads perf's per-CPU
 * state: the translator hands those sections back (pcpu_deny "perf_*"), so
 * the mmap lock's sites switch off and the profile shows plain mode
 * (trend-20261124-60cpu README). This sampler opens one cycles event per
 * CPU with IP samples only and no side-band records of any kind, reads the
 * ring buffers once at the end, and prints "cpu ip count" lines (ip in hex,
 * user-space IPs folded into 0) and a "lost cpu n" line per CPU that lost
 * records. ksample_report.py symbolizes them, image addresses included.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <linux/perf_event.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

#define MAX_CPUS	256
#define RING_PAGES	64		/* data pages per CPU, a power of two: 16 k samples */
#define MAX_IPS		65536		/* distinct IPs per CPU */

struct hist {
	uint64_t ip[MAX_IPS];
	uint64_t n[MAX_IPS];
	int used;
};

static struct hist *h[MAX_CPUS];

static void count(int cpu, uint64_t ip)
{
	struct hist *t = h[cpu];
	unsigned int i = (ip * 0x9E3779B97F4A7C15ull) >> 48 & (MAX_IPS - 1);

	if (ip < 0xffff800000000000ull)
		ip = 0;				/* user space */
	for (;;) {
		if (t->n[i] && t->ip[i] == ip) {
			t->n[i]++;
			return;
		}
		if (!t->n[i]) {
			if (t->used >= MAX_IPS - 1)
				return;
			t->ip[i] = ip;
			t->n[i] = 1;
			t->used++;
			return;
		}
		i = (i + 1) & (MAX_IPS - 1);
	}
}

int main(int argc, char **argv)
{
	int fd[MAX_CPUS], ncpu = sysconf(_SC_NPROCESSORS_ONLN), hz = 999, secs = 4, opt, c;
	void *ring[MAX_CPUS];
	size_t len = (RING_PAGES + 1) * 4096;
	unsigned long long lost[MAX_CPUS] = { 0 };

	while ((opt = getopt(argc, argv, "d:F:c:")) != -1) {
		switch (opt) {
		case 'd': secs = atoi(optarg); break;
		case 'F': hz = atoi(optarg); break;
		case 'c': ncpu = atoi(optarg); break;
		default:
			fprintf(stderr, "usage: %s -d SECONDS [-F HZ] [-c CPUS]\n", argv[0]);
			return 2;
		}
	}
	if (ncpu > MAX_CPUS)
		ncpu = MAX_CPUS;
	for (c = 0; c < ncpu; c++) {
		struct perf_event_attr a;

		memset(&a, 0, sizeof(a));
		a.size = sizeof(a);
		a.type = PERF_TYPE_HARDWARE;
		a.config = PERF_COUNT_HW_CPU_CYCLES;
		a.sample_freq = hz;
		a.freq = 1;
		a.sample_type = PERF_SAMPLE_IP;
		a.disabled = 1;
		a.exclude_hv = 1;
		/* No mmap, mmap2, comm, task, ...: nothing that makes the kernel
		 * report side-band events, which is the point. */
		fd[c] = syscall(SYS_perf_event_open, &a, -1, c, -1, 0);
		if (fd[c] < 0) {
			fprintf(stderr, "perf_event_open cpu %d: %s\n", c, strerror(errno));
			return 1;
		}
		ring[c] = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd[c], 0);
		if (ring[c] == MAP_FAILED) {
			perror("mmap");
			return 1;
		}
		h[c] = calloc(1, sizeof(struct hist));
	}
	for (c = 0; c < ncpu; c++)
		ioctl(fd[c], PERF_EVENT_IOC_ENABLE, 0);
	sleep(secs);
	for (c = 0; c < ncpu; c++)
		ioctl(fd[c], PERF_EVENT_IOC_DISABLE, 0);
	for (c = 0; c < ncpu; c++) {
		struct perf_event_mmap_page *mp = ring[c];
		char *data = (char *)ring[c] + 4096;
		uint64_t head = __atomic_load_n(&mp->data_head, __ATOMIC_ACQUIRE), tail = mp->data_tail;
		uint64_t mask = RING_PAGES * 4096 - 1;

		if (head - tail > mask + 1)
			tail = head - (mask + 1);	/* overwritten: keep what is there */
		while (tail < head) {
			struct perf_event_header eh;
			uint64_t v[2];
			size_t i;

			for (i = 0; i < sizeof(eh); i++)
				((char *)&eh)[i] = data[(tail + i) & mask];
			if (eh.size < sizeof(eh))
				break;
			if (eh.type == PERF_RECORD_SAMPLE || eh.type == PERF_RECORD_LOST) {
				for (i = 0; i < sizeof(v); i++)
					((char *)v)[i] = data[(tail + sizeof(eh) + i) & mask];
				if (eh.type == PERF_RECORD_SAMPLE)
					count(c, v[0]);
				else
					lost[c] += v[1];
			}
			tail += eh.size;
		}
	}
	for (c = 0; c < ncpu; c++) {
		int i;

		for (i = 0; i < MAX_IPS; i++)
			if (h[c]->n[i])
				printf("%d %llx %llu\n", c, (unsigned long long)h[c]->ip[i],
				       (unsigned long long)h[c]->n[i]);
		if (lost[c])
			printf("lost %d %llu\n", c, lost[c]);
	}
	return 0;
}
