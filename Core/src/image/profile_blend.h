/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_PROFILE_BLEND_H
#define VIRAGE_PROFILE_BLEND_H
#include <tirage/tirage-curveset.h>
typedef struct {
  double weights[3][3]; /* profiles x highlights/midtones/shadows; columns total 100 */
  int gamma; /* -15..15; 0 is identity */
  int limit; /* -50..50; 0 is identity */
} virage_blend_options;
void virage_blend_defaults(virage_blend_options *o);
/* Modifies the first owned profile; the remaining profiles stay unchanged.
 * Mapping, calibration and ink darkness must agree before any curve changes.
 * Tables are bounded independently of image dimensions. */
int virage_blend_profiles(tirage_curveset_t *profiles[3],const virage_blend_options *o,
                         char *err,size_t errlen);
double virage_blend_weight(double demand,const double hms[3]);
#endif
