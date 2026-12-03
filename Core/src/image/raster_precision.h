/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_RASTER_PRECISION_H
#define VIRAGE_RASTER_PRECISION_H
#include <stddef.h>
#include <stdint.h>
#include <string.h>
/* Native-endian samples, separate buffers when expanding/reducing.
 * Expand 8-bit codes exactly; reduction rounds to the nearest 8-bit code. */
static int virage_convert_raster_row(const unsigned char *input,unsigned char *output,
                                    size_t samples,int from_bits,int to_bits) {
  if(!input||!output||(from_bits!=8&&from_bits!=16)||(to_bits!=8&&to_bits!=16))return -1;
  if(from_bits==to_bits){memmove(output,input,samples*(size_t)(from_bits/8));return 0;}
  if(to_bits==16) {
    uint16_t *out=(uint16_t *)output;
    for(size_t i=0;i<samples;i++)out[i]=(uint16_t)((unsigned)input[i]*257u);
  } else {
    const uint16_t *in=(const uint16_t *)input;
    for(size_t i=0;i<samples;i++)output[i]=(unsigned char)(((uint32_t)in[i]+128u)/257u);
  }
  return 0;
}
#endif
