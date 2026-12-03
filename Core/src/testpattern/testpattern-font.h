/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_TP_FONT_H
#define VIRAGE_TP_FONT_H
#include <stddef.h>
/* Original geometric Latin font on a 16 x 24 design grid. No font files/API. */
int tp_font_valid(const char *text);
double tp_font_width(const char *text,double points);
double tp_font_height(double points);
double tp_font_coverage(const char *text,double points,int dpi,double x_mm,double y_mm);
size_t tp_font_cache_bytes(void);
void tp_font_clear(void);
#endif
