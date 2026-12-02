// SPDX-License-Identifier: GPL-2.0
/* will-it-scale body. Each thread owns its descriptor in one shared fd table. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

char *testcase_description = "Toggle and verify one close-on-exec flag per thread";

void *testcase(unsigned long long *iterations, unsigned long worker)
{
	int fd = open("/dev/null", O_RDONLY);
	int flag = 0;

	if (fd < 0) {
		perror("open");
		exit(EXIT_FAILURE);
	}
	for (;;) {
		flag ^= FD_CLOEXEC;
		if (fcntl(fd, F_SETFD, flag) < 0 || fcntl(fd, F_GETFD) != flag) {
			fprintf(stderr, "worker %lu could not set and verify its flag\n", worker);
			exit(EXIT_FAILURE);
		}
		++*iterations;
	}
}
