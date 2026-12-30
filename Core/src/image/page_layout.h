/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */
#ifndef TIRAGE_PAGE_LAYOUT_H
#define TIRAGE_PAGE_LAYOUT_H
#include <tirage/tirage.h>
typedef struct {
 double left,top,width,height;
 int rotation;
} tirage_placement;
/* Rotation: -1 auto (fit only), or 0, 90, 180, or 270 counterclockwise. Unset anchors: -1,
   or NaN when clip is enabled. Clipping is applied separately to the raster. */
int tirage_plan_placement(int width,int height,double dpi_x,double dpi_y,int fit,int rotation,
                          double left,double top,double l,double r,double b,double t,int clip,
                          tirage_placement *result,char *error,size_t error_size);
/* Clip to whole source pixels and return the crop in pre-rotation,
   pre-mirror source coordinates. Return failure if no pixels remain. */
int tirage_clip_placement(tirage_placement *placement,int width,int height,int flip_x,int flip_y,
                          double l,double r,double b,double t,int crop[4]);
typedef struct tirage_rotation tirage_rotation;
/* Quarter turns prepare the raster before output and poll cancel during decoding. */
tirage_rotation *tirage_rotation_create(const tirage_source_t *,int quarter_turn,int mirror_y,
                                        int (*cancel)(void *),void *cancel_context,char *,size_t);
const tirage_source_t *tirage_rotation_source(tirage_rotation *);
size_t tirage_rotation_buffer_bytes(const tirage_rotation *);
void tirage_rotation_free(tirage_rotation *);
#endif
