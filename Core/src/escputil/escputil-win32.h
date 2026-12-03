/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_ESCPUTIL_WIN32_H
#define VIRAGE_ESCPUTIL_WIN32_H
#include <stddef.h>
int escputil_win32_list_usb(void);
int escputil_win32_cancel_usb(const char *,char *,size_t);
int escputil_win32_open(const char *,int exclusive,char *,size_t);
void escputil_win32_close(void);
int escputil_win32_submit(const unsigned char *,size_t,const char *,const char *,
                        const char *,const char *,const char *,char *,size_t);
#endif
