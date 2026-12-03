/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_ESCPUTIL_QUEUE_H
#define VIRAGE_ESCPUTIL_QUEUE_H
#include <windows.h>
#include "escputil-core.h"
typedef struct {
 const wchar_t *schema;
 DWORD type;
 const BYTE *data;
 ULONG size;
} escputil_bidi_value;
/* Decode a complete GetAll reply. No printer or COM object is opened here. */
int escputil_decode_bidi(const escputil_bidi_value *,size_t,escputil_status *);
int escputil_decode_queue_bdc(const BYTE *,size_t,escputil_status *);
int escputil_parse_driver_bytes(const wchar_t *,BYTE *,size_t,size_t *);
int escputil_is_status_command(const BYTE *,size_t);
size_t escputil_bidi_termination(int,BYTE *,size_t);
int escputil_query_queue(const char *,escputil_status *,char *,size_t);
#endif
