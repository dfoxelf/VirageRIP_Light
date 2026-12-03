/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_D4_WIN32_H
#define VIRAGE_D4_WIN32_H
#include <stddef.h>
struct timeval { long tv_sec, tv_usec; };
struct itimerval { int unused; };
int d4_platform_read(int fd,void *data,unsigned int count);
int d4_platform_write(int fd,const void *data,unsigned int count);
int d4_platform_time(struct timeval *value,void *unused);
void d4_platform_sleep(long microseconds);
#undef read
#undef write
#define read d4_platform_read
#define write d4_platform_write
#define gettimeofday d4_platform_time
#define getppid() 1
#endif
