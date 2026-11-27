// SPDX-License-Identifier: GPL-2.0
/*
 * append FILE SECONDS: a service writing its log: append 100-byte lines to
 * FILE (O_APPEND, one write() per line) for SECONDS; prints the number of
 * lines and the time taken. Several of them, each on its own file of one
 * directory, with a log follower (tail -F) watching all files through
 * inotify, model log shipping on a host with many services.
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static double now(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec + t.tv_nsec / 1e9;
}

int main(int argc, char **argv)
{
	char line[101];
	double secs, t0, t = 0;
	long n = 0;
	int fd;

	if (argc != 3) {
		fprintf(stderr, "usage: append FILE SECONDS\n");
		return 2;
	}
	fd = open(argv[1], O_WRONLY | O_APPEND | O_CREAT, 0644);
	if (fd < 0) {
		perror(argv[1]);
		return 1;
	}
	memset(line, 'x', sizeof(line) - 1);
	line[sizeof(line) - 2] = '\n';
	secs = atof(argv[2]);
	t0 = now();
	for (;;) {
		if (write(fd, line, sizeof(line) - 1) != sizeof(line) - 1) {
			perror("write");
			return 1;
		}
		n++;
		if (!(n & 63) && (t = now() - t0) >= secs)
			break;
	}
	printf("%ld %.3f\n", n, t);
	return 0;
}
