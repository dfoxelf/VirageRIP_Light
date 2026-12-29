/*
 * tirage-resample.h — source-image resampling for the 600-dpi print family.
 *
 * Wraps a tirage_source_t so that rows come out on the printer's output grid:
 *   - 600-family sources (300/600/1200 ppi -> 2400): integer replication;
 *   - 720-family sources (360/720/1440 ppi -> 2400): integer replication to
 *     the 2880 grid, then a 6:5 Lanczos-3 decimation (Q14 fixed point,
 *     separable, edge replication). Continuous-tone 16-bit; never after dither.
 * The wrapper always yields the 16-bit variant of the source type.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_RESAMPLE_H
#define TIRAGE_RESAMPLE_H

#include <tirage/tirage.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct tirage_resampler tirage_resampler_t;

/* Returns NULL (with a message) when the ppi pair is not supported. The
   returned wrapper's tirage_source_t is valid until tirage_resampler_free().
   The wrapped source must outlive the wrapper. */
extern tirage_resampler_t *tirage_resampler_create(const tirage_source_t *src,
						   int src_xppi, int src_yppi,
						   int out_xppi, int out_yppi,
						   char *err, size_t errlen);
typedef enum {
  TIRAGE_RESAMPLE_NEAREST,
  TIRAGE_RESAMPLE_BILINEAR,
  TIRAGE_RESAMPLE_MITCHELL,
  TIRAGE_RESAMPLE_LANCZOS3,
  TIRAGE_RESAMPLE_AUTO
} tirage_resample_method_t;

/* Sample a specified output grid from continuous-tone source data. */
extern tirage_resampler_t *tirage_resampler_create_grid(const tirage_source_t *src,
                                                       int width, int height, tirage_resample_method_t method,
                                                       char *err, size_t errlen);
/* Resample to the selected printer grid after applying physical placement. */
extern tirage_resampler_t *tirage_resampler_create_for_print(const tirage_source_t *src,
    double width_pt, double height_pt, int xdpi, int ydpi, tirage_resample_method_t method,
    char *err, size_t errlen);
/* Bit mask: 1 for the fixed 2880-to-2400 filter on X, 2 for Y. */
extern int tirage_resampler_lanczos65_axes(const tirage_resampler_t *rs);
extern const tirage_source_t *tirage_resampler_source(tirage_resampler_t *rs);
extern void tirage_resampler_free(tirage_resampler_t *rs);

/* Size accounting used by the wrapper (also useful for the app): */
extern int tirage_resample_length(int n_in, int src_ppi, int out_ppi);

/* The 6:5 kernel itself, exported for tests: one row, single channel with
   stride; nin samples on the 2880 grid -> nout on the 2400 grid. */
extern void tirage_rs65_row(const unsigned short *in, int nin, int in_stride,
			    unsigned short *out, int nout, int out_stride);
/* Vertical: rows[k] (k=0..7) are the 2880-grid rows base-3 .. base+4 for
   output row n (phase = n % 5); all rows have `count` samples. */
extern void tirage_rs65_rows(const unsigned short *const rows[8], int phase,
			     unsigned short *out, int count);
extern void tirage_rs65_map(int n, int *base, int *phase);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_RESAMPLE_H */
