/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Windows portability layer, GPL-3.0-only. Original engine notices retained. */
#ifndef TIRAGE_WINDOWS_COMPAT_H
#define TIRAGE_WINDOWS_COMPAT_H
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <io.h>
#include <direct.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <process.h>
#include <fcntl.h>
#include <errno.h>
#ifndef __attribute__
#define __attribute__(x)
#endif
#define __inline__ __inline
#ifndef PATH_MAX
#define PATH_MAX 32768
#endif
#ifndef MAXPATHLEN
#define MAXPATHLEN PATH_MAX
#endif
#ifndef S_ISDIR
#define S_ISDIR(m) (((m) & _S_IFMT) == _S_IFDIR)
#define S_ISREG(m) (((m) & _S_IFMT) == _S_IFREG)
#endif
#ifndef R_OK
#define R_OK 4
#define W_OK 2
#define F_OK 0
#endif
#define strcasecmp _stricmp
#define strncasecmp _strnicmp
#define strdup _strdup
#define getpid _getpid
#define fileno _fileno
#define fdopen _fdopen
#define popen _popen
#define pclose _pclose
#define unlink _unlink
#define close _close
#define read _read
#define write _write
#define lseek _lseek
#define chmod _chmod
#define mkdir(path, mode) _mkdir(path)
char *tirage_strndup(const char *, size_t);
int tirage_setenv(const char *, const char *, int);
#define setenv tirage_setenv
char *tirage_mkdtemp(char *);
#define mkdtemp tirage_mkdtemp
char *tirage_strcasestr(const char *,const char *);
#define strcasestr tirage_strcasestr
char *tirage_strsep(char **,const char *);
#define strsep tirage_strsep
int tirage_windows_datadir(char *, size_t);
FILE *tirage_fopen(const char *, const char *);
int tirage_stat(const char *, struct stat *);
int tirage_access(const char *, int);
int tirage_lstat(const char *, struct stat *);
wchar_t *tirage_wide(const char *);
char *tirage_utf8(const wchar_t *);
#define strndup tirage_strndup
#ifndef TIRAGE_COMPAT_IMPLEMENTATION
#define fopen tirage_fopen
#define stat(path, buf) tirage_stat(path, buf)
#define lstat(path, buf) tirage_lstat(path, buf)
#define access(path, mode) tirage_access(path, mode)
#endif
#endif
