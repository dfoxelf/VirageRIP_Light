/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_THUMBNAIL_PREVIEW_H
#define VIRAGE_THUMBNAIL_PREVIEW_H
#include <tirage/tirage.h>
#include <stdint.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define VIRAGE_THUMBNAIL_MAX_SIDE 8192
#define VIRAGE_THUMBNAIL_MAX_PIXELS (4u * 1024u * 1024u)

static void virage_bmp_u32(unsigned char *p,uint32_t value) {
  for(int i=0;i<4;i++)p[i]=(unsigned char)(value>>(8*i));
}
/* Top-down 24-bit BMP, one source row and one thumbnail row in memory.
 * No source-sized bitmap or print stream is generated. */
static int virage_write_thumbnail(FILE *out,const tirage_source_t *src,int maximum,
                                  int *thumb_width,int *thumb_height,char *error,size_t error_size) {
  const char *reason="Unsupported source for thumbnail";
  unsigned char *input=NULL,*row=NULL;
  if(!src){if(error&&error_size)snprintf(error,error_size,"Missing thumbnail source");return -1;}
  int channels=tirage_source_channels(src);
  int bits=(src->type==TIRAGE_SRC_GRAY16||src->type==TIRAGE_SRC_RGB16||src->type==TIRAGE_SRC_K16)?16:8;
  int is_k=src->type==TIRAGE_SRC_K8||src->type==TIRAGE_SRC_K16;
  if(!out||!src->get_row||src->width<1||src->height<1||
     maximum<16||maximum>VIRAGE_THUMBNAIL_MAX_SIDE||src->type==TIRAGE_SRC_RAW16||(channels!=1&&channels!=3)||(bits!=8&&bits!=16))goto fail;
  size_t input_bytes=tirage_source_row_bytes(src);
  reason="Thumbnail source row exceeds the 8 MiB limit";
  if(!input_bytes||input_bytes>8u*1024u*1024u)goto fail;
  double scale=1.0;
  if(src->width>maximum)scale=(double)maximum/src->width;
  if(src->height*scale>maximum)scale=(double)maximum/src->height;
  /* Preserve more detail in narrow panoramas without allocating a large square preview. */
  double pixel_scale=sqrt((double)VIRAGE_THUMBNAIL_MAX_PIXELS/src->width/src->height);
  if(pixel_scale<scale)scale=pixel_scale;
  int width=(int)(src->width*scale),height=(int)(src->height*scale);
  if(width<1)width=1;if(height<1)height=1;
  size_t stride=((size_t)width*3+3)&~(size_t)3;
  reason="Cannot allocate thumbnail row";
  input=malloc(input_bytes);row=calloc(1,stride);
  if(!input||!row)goto fail;
  unsigned char header[54]={0};header[0]='B';header[1]='M';
  virage_bmp_u32(header+2,(uint32_t)(54+stride*height));virage_bmp_u32(header+10,54);
  virage_bmp_u32(header+14,40);virage_bmp_u32(header+18,(uint32_t)width);
  virage_bmp_u32(header+22,(uint32_t)(-height));header[26]=1;header[28]=24;
  virage_bmp_u32(header+34,(uint32_t)(stride*height));
  reason="Cannot write thumbnail";
  if(fwrite(header,1,sizeof header,out)!=sizeof header)goto fail;
  for(int y=0;y<height;y++) {
    int sy=height==1?0:(int)((int64_t)y*(src->height-1)/(height-1));
    reason="Cannot read source row for thumbnail";
    if(src->get_row(src->ctx,sy,input,input_bytes))goto fail;
    for(int x=0;x<width;x++) {
      int sx=width==1?0:(int)((int64_t)x*(src->width-1)/(width-1));
      for(int c=0;c<3;c++) {
        size_t sample=(size_t)sx*channels+(channels==3?2-c:0);
        unsigned value=bits==8?input[sample]:((unsigned)((uint16_t *)input)[sample]+128u)/257u;
        row[(size_t)x*3+c]=(unsigned char)(is_k?255-value:value);
      }
    }
    reason="Cannot write thumbnail";
    if(fwrite(row,1,stride,out)!=stride)goto fail;
  }
  *thumb_width=width;*thumb_height=height;free(input);free(row);return 0;
fail:
  if(error&&error_size)snprintf(error,error_size,"%s",reason);
  free(input);free(row);return -1;
}
#endif
