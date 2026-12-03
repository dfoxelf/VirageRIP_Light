/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * VirageRIP API additions; upstream notices follow. */
/*
 * tirage.h — TirageRIP driver layer: a thin, single-threaded API over the
 * Gutenprint core that prints N-channel 16-bit ink data through the escp2
 * driver's raw path, with per-slot linearization from a .tiragecurves set.
 *
 * All calls must happen on one thread; tirage_init() once per process.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_H
#define TIRAGE_H

#include <stddef.h>
#include <stdio.h>
#include <gutenprint/gutenprint.h>
#include <tirage/tirage-heads.h>
#include <tirage/tirage-curveset.h>
#include <tirage/tirage-lut.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---- library ---------------------------------------------------------- */

/* Initialise the core. datadir NULL selects tirage_default_datadir(). */
extern int tirage_init(const char *datadir);
/* <exe>/../Resources/xml, else <exe>/xml, else Gutenprint's data path. */
extern const char *tirage_default_datadir(void);
extern const char *tirage_version(void);

/* ---- source images ----------------------------------------------------- */

typedef enum
{
  TIRAGE_SRC_GRAY8,    /* 1 x 8-bit, white = 255 = no ink */
  TIRAGE_SRC_GRAY16,   /* 1 x 16-bit, white = 65535 */
  TIRAGE_SRC_RGB8,     /* 3 x 8-bit, gray taken from G */
  TIRAGE_SRC_RGB16,
  TIRAGE_SRC_K8,       /* 1 x 8-bit ink demand, 255 = full */
  TIRAGE_SRC_K16,
  TIRAGE_SRC_CMYK8,    /* 4 x 8-bit ink demand, C M Y K */
  TIRAGE_SRC_CMYK16,
  TIRAGE_SRC_KCMY8,    /* 4 x 8-bit, K C M Y */
  TIRAGE_SRC_KCMY16,
  TIRAGE_SRC_RAW16     /* N x 16-bit head-slot values, already linearized */
} tirage_source_type_t;

typedef struct
{
  tirage_source_type_t type;
  int width, height;            /* pixels */
  int channels;                 /* RAW16 only: must equal the head's channels */
  /* Copy row `row` (0-based, top down) into buf; bytes = row size.
     Return 0 on success, non-zero to abort the print. */
  int (*get_row)(void *ctx, int row, unsigned char *buf, size_t bytes);
  void *ctx;
} tirage_source_t;

extern size_t tirage_source_row_bytes(const tirage_source_t *src);
extern int tirage_source_channels(const tirage_source_t *src);

/* ---- jobs -------------------------------------------------------------- */

typedef struct tirage_job tirage_job_t;
typedef void (*tirage_write_fn)(void *ctx, const char *buf, size_t bytes);
typedef void (*tirage_log_fn)(void *ctx, const char *msg);   /* one line, no newline */

/* Open a driver (e.g. "escp2-p800") with its defaults, InkSet=custom and the
   head with the most raw channels. */
extern tirage_job_t *tirage_job_create(const char *driver, char *err, size_t errlen);
extern void tirage_job_destroy(tirage_job_t *job);
extern void tirage_job_set_log(tirage_job_t *job, tirage_log_fn fn, void *ctx);

extern stp_vars_t *tirage_job_vars(tirage_job_t *job);          /* escape hatch */
extern const tirage_head_t *tirage_job_head(const tirage_job_t *job);
extern int tirage_job_set_head_channels(tirage_job_t *job, int channels,
					char *err, size_t errlen);

/* Generic option by Gutenprint parameter name, value as text. */
extern int tirage_job_set_option(tirage_job_t *job, const char *name, const char *value,
				 char *err, size_t errlen);
/* "Installed" (InkSet=custom, no black-switch command), "Photo", "Matte". */
extern int tirage_job_set_black_position(tirage_job_t *job, const char *position,
					 char *err, size_t errlen);
/* Named page size, or "Custom" with width/height in points. */
extern int tirage_job_set_page(tirage_job_t *job, const char *name, double w_pt, double h_pt,
			       char *err, size_t errlen);
/* Image placement in points from the page's top-left corner. */
extern void tirage_job_set_placement(tirage_job_t *job, double left_pt, double top_pt,
				     double width_pt, double height_pt);
extern void tirage_job_get_imageable_area(tirage_job_t *job, double *left, double *right,
					  double *bottom, double *top);
extern void tirage_job_get_page_size(tirage_job_t *job, double *w_pt, double *h_pt);
extern int tirage_job_get_resolution(tirage_job_t *job, int *xdpi, int *ydpi);

/* Curve handling: exactly one of these before printing a non-RAW16 source.
   The curve set must outlive the job. strict != 0 turns resolution/mode
   mismatches into errors instead of warnings. */
extern int tirage_job_set_curveset(tirage_job_t *job, const tirage_curveset_t *cs,
				   int strict, char *err, size_t errlen);
extern int tirage_job_set_calibration_slot(tirage_job_t *job, const char *slot_name,
					   char *err, size_t errlen);
extern void tirage_job_set_no_curves(tirage_job_t *job);   /* Gray -> nothing */
/* QuadToneRIP-style calibration: the RGB image itself names the ink of every
   pixel and its amount (tirage_calimage_ink); no curves. Chart ink numbers
   follow tirage_head_qtr_order ("K C M Y LC LM LK LLK ..."). */
extern void tirage_job_set_calibration_image(tirage_job_t *job);
/* VirageRIP: calibration-only absolute limit, 0..100 percent. */
extern int tirage_job_set_calibration_limit(tirage_job_t *,int percent);
extern const char *tirage_job_calibration_order(tirage_job_t *job, char *buf, size_t len);
extern unsigned long tirage_job_unmapped_pixels(const tirage_job_t *job);  /* chart inks the head lacks */

/* VirageRIP cooperative cancellation: callback checked before each source row.
   Nonzero stops source reads; the driver flushes pending passes, terminates
   the page according to the physical feed, and ends the job normally.
   print/page return 1 for requested cancellation, 0 for success, -1 on error. */
extern void tirage_job_set_cancel_callback(tirage_job_t *,int (*)(void *),void *);
/* Print one page (JobMode=Job: start_job/print/end_job). */
extern int tirage_job_print(tirage_job_t *job, const tirage_source_t *src,
			    tirage_write_fn write, void *wctx, char *err, size_t errlen);
/* Multi-page: begin once, page per page, end once. */
extern int tirage_job_begin(tirage_job_t *job, const tirage_source_t *first,
			    tirage_write_fn write, void *wctx, char *err, size_t errlen);
extern int tirage_job_page(tirage_job_t *job, const tirage_source_t *src, char *err, size_t errlen);
extern int tirage_job_end(tirage_job_t *job, char *err, size_t errlen);

extern const tirage_lut_t *tirage_job_lut(const tirage_job_t *job);
extern unsigned long tirage_job_nonneutral_pixels(const tirage_job_t *job);
/* TSV: input slot demand value (every `step`-th entry; 1 = all). */
extern int tirage_job_dump_luts(tirage_job_t *job, FILE *fp, int step);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_H */
