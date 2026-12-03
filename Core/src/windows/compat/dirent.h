/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

#ifndef TIRAGE_DIRENT_H
#define TIRAGE_DIRENT_H
struct dirent { char d_name[1024]; };
typedef struct tirage_dir DIR;
DIR *opendir(const char *);
struct dirent *readdir(DIR *);
int closedir(DIR *);
#endif
