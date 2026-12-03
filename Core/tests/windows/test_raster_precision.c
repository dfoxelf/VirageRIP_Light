/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include "raster_precision.h"
int main(void) {
  unsigned char codes[256],roundtrip[256];uint16_t expanded[256];
  for(unsigned i=0;i<256;i++)codes[i]=(unsigned char)i;
  assert(!virage_convert_raster_row(codes,(unsigned char *)expanded,256,8,16));
  assert(expanded[0]==0&&expanded[1]==257&&expanded[127]==32639&&expanded[128]==32896&&expanded[255]==65535);
  assert(!virage_convert_raster_row((const unsigned char *)expanded,roundtrip,256,16,8));
  assert(!memcmp(codes,roundtrip,256));
  const uint16_t values[]={0,1,127,128,129,256,257,258,32767,32768,65406,65407,65534,65535};
  const unsigned char expected[]={0,0,0,0,1,1,1,1,127,128,254,255,255,255};
  unsigned char reduced[sizeof expected];
  assert(!virage_convert_raster_row((const unsigned char *)values,reduced,sizeof expected,16,8));
  assert(!memcmp(reduced,expected,sizeof expected));
  const unsigned char rgb[]={0,128,255,1,2,3};uint16_t rgb16[6];
  assert(!virage_convert_raster_row(rgb,(unsigned char *)rgb16,6,8,16));
  assert(rgb16[0]==0&&rgb16[1]==32896&&rgb16[2]==65535&&rgb16[3]==257&&rgb16[4]==514&&rgb16[5]==771);
  assert(!virage_convert_raster_row(codes,roundtrip,256,8,8));
  assert(!memcmp(codes,roundtrip,256));
  assert(virage_convert_raster_row(codes,roundtrip,1,8,15)<0);
  assert(virage_convert_raster_row(NULL,roundtrip,1,8,8)<0);
  return 0;
}
