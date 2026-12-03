/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_ESCPUTIL_CORE_H
#define VIRAGE_ESCPUTIL_CORE_H
#include <stddef.h>
#include <stdio.h>
typedef struct { char name[96]; int percent; } escputil_ink;
typedef struct { escputil_ink ink[32]; int count,state; } escputil_status;
int escputil_decode_bdc(const unsigned char *,size_t,escputil_status *);
void escputil_status_json(FILE *,const escputil_status *);
int escputil_make_command(const char *model,const char *action,unsigned char *,size_t,size_t *);
int escputil_query_snmp(const char *,escputil_status *,char *,size_t);
typedef enum {
    ESCPUTIL_CANCEL_ACCEPTED=0,
    ESCPUTIL_CANCEL_FAILED=1,
    ESCPUTIL_CANCEL_UNCONFIRMED=3
} escputil_cancel_result;
escputil_cancel_result escputil_cancel_snmp(const char *,char *,size_t);
int escputil_query_snmp_expected(const char *,escputil_status *,int,char *,size_t);
#endif
