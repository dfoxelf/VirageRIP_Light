/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include "thumbnail_preview.h"
static int calls;
static int get_row(void *context,int row,unsigned char *out,size_t bytes) {
  (void)context;assert(bytes==64);calls++;
  for(int x=0;x<64;x++)out[x]=(unsigned char)(row*7+x);
  return 0;
}
int main(void) {
  tirage_source_t source={0};source.width=64;source.height=32;source.type=TIRAGE_SRC_GRAY8;source.get_row=get_row;
  FILE *f=tmpfile();assert(f);char error[256];int w=0,h=0;
  assert(!virage_write_thumbnail(f,&source,32,&w,&h,error,sizeof error));
  assert(w==32&&h==16&&calls==16);
  rewind(f);unsigned char data[54+96*16];assert(fread(data,1,sizeof data,f)==sizeof data);
  assert(data[0]=='B'&&data[1]=='M'&&data[18]==32&&data[22]==240&&data[23]==255&&data[28]==24);
  assert(data[54]==0&&data[54+3*31]==63&&data[54+15*96]==217&&data[54+15*96+31*3]==24);
  assert(!virage_write_thumbnail(f,&source,VIRAGE_THUMBNAIL_MAX_SIDE,&w,&h,error,sizeof error));
  assert(w==64&&h==32&&calls==48);
  assert(virage_write_thumbnail(f,&source,VIRAGE_THUMBNAIL_MAX_SIDE+1,&w,&h,error,sizeof error)<0);
  fclose(f);return 0;
}
