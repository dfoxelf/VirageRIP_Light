/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* USBPRINT device discovery; GPL-3.0-only. */
#ifndef TIRAGE_USB_DEVICES_H
#define TIRAGE_USB_DEVICES_H
#include <stddef.h>
int tirage_list_usb(void);
int tirage_usb_instance_matches_port(const wchar_t *instance,const wchar_t *port);
char *tirage_resolve_queue_usb(const char *queue,char *error,size_t capacity);
char *tirage_resolve_usb(const char *selector,char *error,size_t capacity);
#endif
