/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Native bounded TIFF input. GPL-3.0-only. */
#ifndef TIRAGE_TIFF_INPUT_H
#define TIRAGE_TIFF_INPUT_H
#include <stddef.h>
#include <stdio.h>
typedef struct tirage_tiff tirage_tiff;
tirage_tiff *tirage_tiff_open(const char *path, int *width, int *height,
                            int *channels, int *maxval, char *error, size_t error_size);
int tirage_tiff_get_ppi(const tirage_tiff *, double *x_ppi, double *y_ppi);
int tirage_tiff_row(tirage_tiff *, int row, unsigned char *buffer, size_t bytes);
/* Reports TIFF directories and metadata without decoding image pixels. */
int tirage_tiff_report(const char *path, FILE *output);
void tirage_tiff_close(tirage_tiff *);
#endif
