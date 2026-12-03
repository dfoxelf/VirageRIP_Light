/*
 * tirage-lut.h — per-(input, slot) 65536-entry lookup tables built from a
 * curve set, and the row transforms that feed Gutenprint's raw path.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef TIRAGE_LUT_H
#define TIRAGE_LUT_H

#include <tirage/tirage-curveset.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct
{
  int n_inputs;                  /* order of the demand channels */
  int n_slots;                   /* == head channels; raw-index order */
  char *input_names[TIRAGE_MAX_INPUTS];
  unsigned short *table[TIRAGE_MAX_INPUTS][TIRAGE_MAX_SLOTS]; /* 65536 entries or NULL */
  double darkness[TIRAGE_MAX_SLOTS];  /* per slot, default 1.0 */
  int darkness_known;                 /* 1 when the profile stated them */
} tirage_lut_t;

/* Build the tables for `head` from `cs`. `input_order` (n_inputs names,
   e.g. {"Gray"} or {"Cyan","Magenta","Yellow","Black"}) fixes the demand
   channel order; NULL uses the curve set's own input order. Every named
   input must exist in the set. */
extern tirage_lut_t *tirage_lut_build(const tirage_curveset_t *cs,
				      const tirage_head_t *head,
				      const char *const *input_order, int n_inputs,
				      char *err, size_t errlen);

/* One input ("Gray") routed 1:1 to a single slot (calibration prints) or,
   with slot_index < 0, to no slot at all. */
extern tirage_lut_t *tirage_lut_identity(const tirage_head_t *head, int slot_index);

extern void tirage_lut_free(tirage_lut_t *lut);
extern int tirage_lut_input_index(const tirage_lut_t *lut, const char *name);

/* demand: width * n_inputs interleaved; out: width * n_slots interleaved.
   out[s] = clamp(sum over inputs of table[i][s][demand[i]]). */
extern void tirage_lut_apply(const tirage_lut_t *lut, const unsigned short *demand,
			     unsigned short *out, int width);

/* Demand builders (single "Gray" input): demand = 65535 - luminance for
   white-is-zero-ink sources; K sources are already ink demand. RGB uses the
   green channel and counts non-neutral pixels (|R-G| or |B-G| > 2/255). */
extern void tirage_demand_from_gray16(const unsigned short *g, unsigned short *demand, int width);
extern void tirage_demand_from_gray8(const unsigned char *g, unsigned short *demand, int width);
extern void tirage_demand_from_rgb16(const unsigned short *rgb, unsigned short *demand,
				     int width, unsigned long *nonneutral);
extern void tirage_demand_from_rgb8(const unsigned char *rgb, unsigned short *demand,
				    int width, unsigned long *nonneutral);
extern void tirage_demand_from_k16(const unsigned short *k, unsigned short *demand, int width);
extern void tirage_demand_from_k8(const unsigned char *k, unsigned short *demand, int width);
/* CMYK / KCMY sources: four demand channels in the order C, M, Y, K. */
extern void tirage_demand_from_cmyk16(const unsigned short *cmyk, unsigned short *demand,
				      int width, int kcmy_order);
extern void tirage_demand_from_cmyk8(const unsigned char *cmyk, unsigned short *demand,
				     int width, int kcmy_order);


/* QuadToneRIP ink-separation chart encoding (CurveDesign/Images/inkseparation*.tif):
   the red byte is a one-cold mask naming the ink, 127 = ink 0, 191 = 1,
   223 = 2, 239 = 3, 247 = 4, 251 = 5, 253 = 6, 254 = 7; when red is 255 the
   blue byte names inks 8..15 the same way; red = blue = 255 = no ink.
   Green is the inverse amount: 255 = none, 0 = the full drop. Ink numbers
   follow the QTR channel order (tirage_head_qtr_order). */
extern int tirage_calimage_ink(unsigned r8, unsigned b8);   /* -1 = no ink */

/* Decode one chart row (interleaved RGB, 8- or 16-bit) into raw slot values:
   slot_of_ink[i] is the raw slot for chart ink i (< 0 = none). Pixels naming
   an ink the head does not have print nothing and are counted in *unmapped. */
extern void tirage_calimage_row8(const unsigned char *rgb, int w, const int *slot_of_ink,
                                 int n_inks, int channels, unsigned short *out,
                                 unsigned long *unmapped);
extern void tirage_calimage_row16(const unsigned short *rgb, int w, const int *slot_of_ink,
                                  int n_inks, int channels, unsigned short *out,
                                  unsigned long *unmapped);

#ifdef __cplusplus
}
#endif

#endif /* TIRAGE_LUT_H */
