/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_MODE_DENSITY_H
#define VIRAGE_MODE_DENSITY_H
#include <stddef.h>
#include <string.h>
static int virage_needs_mode_density(int raw16,int mode,const char *format) {
  return !raw16&&(mode==2||mode==4||(mode==1&&format&&!strcmp(format,"quad")));
}
/* Scale actual LUT output, not the source gray coordinate. Keep the raw16
 * range saturated for low-DPI modes whose coefficient exceeds one. */
static void virage_scale_mode_density(unsigned short *row,size_t count,double density) {
  if(density==1.0)return;
  for(size_t i=0;i<count;i++) {
    double value=row[i]*density;
    row[i]=(unsigned short)(value>=65535.0?65535.0:value<=0.0?0.0:value+0.5);
  }
}
#endif
