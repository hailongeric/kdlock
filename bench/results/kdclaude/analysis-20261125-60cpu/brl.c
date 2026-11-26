// SPDX-License-Identifier: GPL-2.0
/*
 * brl FILE SLOT SECONDS: take and release a write lock on bytes
 * [SLOT * 64, SLOT * 64 + 32) of FILE with fcntl (F_SETLKW, then F_UNLCK)
 * for SECONDS; prints the number of lock/unlock pairs and the time taken.
 * Run on a CIFS mount, every pair is two SMB2 LOCK requests to the server,
 * where smbd records the range in brlock.tdb and sets the same POSIX lock
 * on the shared file. The slots do not overlap, so no request waits for
 * another client's range.
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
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
	struct flock fl = { .l_whence = SEEK_SET, .l_len = 32 };
	double secs, t0, t = 0;
	long n = 0;
	int fd;

	if (argc != 4) {
		fprintf(stderr, "usage: brl FILE SLOT SECONDS\n");
		return 2;
	}
	fd = open(argv[1], O_RDWR | O_CREAT, 0666);
	if (fd < 0) {
		perror(argv[1]);
		return 1;
	}
	fl.l_start = atol(argv[2]) * 64;
	secs = atof(argv[3]);
	t0 = now();
	for (;;) {
		fl.l_type = F_WRLCK;
		if (fcntl(fd, F_SETLKW, &fl)) {
			perror("lock");
			return 1;
		}
		fl.l_type = F_UNLCK;
		if (fcntl(fd, F_SETLK, &fl)) {
			perror("unlock");
			return 1;
		}
		n++;
		if (!(n & 7) && (t = now() - t0) >= secs)
			break;
	}
	printf("%ld %.3f\n", n, t);
	return 0;
}
