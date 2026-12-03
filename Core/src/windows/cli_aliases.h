/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef TIRAGE_CLI_ALIASES_H
#define TIRAGE_CLI_ALIASES_H
#include <tirage/tirage.h>
const char *tirage_alias_model(const char *);
const char *tirage_alias_feed(const char *);
const char *tirage_alias_speed(const char *);
int tirage_alias_boolean(const char *);
int tirage_alias_resolution(tirage_job_t *,const char *,char *,size_t,char *,size_t);
#endif
