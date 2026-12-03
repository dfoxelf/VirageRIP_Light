/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Bounded two-buffer producer/sender interface. GPL-3.0-only. */
#ifndef TIRAGE_STREAM_OUTPUT_H
#define TIRAGE_STREAM_OUTPUT_H
#include <stddef.h>
typedef struct tirage_stream tirage_stream;
tirage_stream *tirage_stream_open(const char *file,const char *printer,const char *host,const char *usb,
 const char *port,size_t buffer_bytes,int prefill,char *err,size_t errlen);
tirage_stream *tirage_stream_open_named(const char *file,const char *printer,const char *host,const char *usb,
 const char *port,const char *title,size_t buffer_bytes,int prefill,char *err,size_t errlen);
/* The caller keeps the Windows event handle valid until the stream is joined. */
tirage_stream *tirage_stream_open_named_cancelable(const char *file,const char *printer,const char *host,const char *usb,
 const char *port,const char *title,size_t buffer_bytes,int prefill,void *cancel_event,char *err,size_t errlen);
void tirage_stream_write(void *,const char *,size_t);
int tirage_stream_failed(tirage_stream *);
void tirage_stream_source_row(tirage_stream *,int);
int tirage_stream_finish(tirage_stream *,int success);
/* Joins the sender and preserves its first transport error before freeing it. */
int tirage_stream_finish_error(tirage_stream *,int success,char *,size_t);
#endif
