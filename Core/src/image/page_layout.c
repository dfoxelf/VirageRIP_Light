/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */
#include "page_layout.h"
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define BAND_LIMIT ((size_t)8*1024*1024)
#define ROW_LIMIT ((size_t)8*1024*1024)
#define BAND_ROWS 256
static double smaller(double a,double b){return a<b?a:b;}
int tirage_plan_placement(int width,int height,double dpi_x,double dpi_y,int fit,int rotation,
                          double left,double top,double l,double r,double b,double t,int clip,
                          tirage_placement *out,char *error,size_t error_size) {
 const char *reason="Invalid image dimensions, DPI or placement";
 if(clip&&!fit) {
  if(isnan(left))left=l;
  if(isnan(top))top=t;
 }
 if(!out||width<=0||height<=0||!isfinite(dpi_x)||dpi_x<=0||!isfinite(dpi_y)||dpi_y<=0||!isfinite(left)||!isfinite(top)||
    !isfinite(l)||!isfinite(r)||!isfinite(b)||!isfinite(t)||r<=l||b<=t)goto fail;
 reason="--rotate must be auto, 0, 90, 180, or 270; auto requires --fit-page";
 if(rotation==-1 ? !fit : (rotation<0||rotation>270||rotation%90!=0))goto fail;
 if(rotation==90||rotation==270) {
  double original_x=dpi_x;
  dpi_x=dpi_y;dpi_y=original_x;
 }
 if(clip&&!fit) {
  double w=(rotation%180!=0?height:width)*72.0/dpi_x;
  double h=(rotation%180!=0?width:height)*72.0/dpi_y;
  if(!isfinite(w)||!isfinite(h)||w<=0||h<=0)goto fail;
  *out=(tirage_placement){left,top,w,h,rotation};
  return 0;
 }
 double x=left>=0?left:l,y=top>=0?top:t;
 reason="Image origin is outside the printable area";
 if(x<l||y<t||x>=r||y>=b)goto fail;
 double avail_w=r-x,avail_h=b-y;
 if(rotation==-1) {
  double normal=smaller(avail_w/width,avail_h/height);
  double turned=smaller(avail_w/height,avail_h/width);
  rotation=turned>normal*(1.0+1e-12)?90:0;
 }
 double w=rotation%180!=0?height:width,h=rotation%180!=0?width:height;
 if(fit) {
  double scale=smaller(avail_w/w,avail_h/h);
  out->width=w*scale;out->height=h*scale;
  /* Clamp roundoff at the printable boundary, never enlarge it. */
  if(out->width>avail_w)out->width=avail_w;
  if(out->height>avail_h)out->height=avail_h;
  if(left<0)x+=(avail_w-out->width)*0.5;
  if(top<0)y+=(avail_h-out->height)*0.5;
 } else {out->width=w*72.0/dpi_x;out->height=h*72.0/dpi_y;}
 reason="Image exceeds the printable area; use --fit-page to fit and auto-rotate";
 if(!isfinite(out->width)||!isfinite(out->height)||out->width<=0||out->height<=0||
    x+out->width>r+1e-7||y+out->height>b+1e-7)goto fail;
 out->left=x;out->top=y;out->rotation=rotation;return 0;
fail:
 snprintf(error,error_size,"%s",reason);return -1;
}

static int clip_index(double offset,double pitch,int length,int first) {
 double pixels=offset/pitch;
 double edge=first?ceil(pixels-1e-8):floor(pixels+1e-8);
 return (int)fmax(0,fmin(length,edge));
}

int tirage_clip_placement(tirage_placement *p,int width,int height,int flip_x,int flip_y,
                          double l,double r,double b,double t,int crop[4]) {
 const int turned=p->rotation%180!=0;
 if(p->rotation>=180){flip_x=!flip_x;flip_y=!flip_y;}
 const int columns=turned?height:width, rows=turned?width:height;
 const double px=p->width/columns, py=p->height/rows;
 const int x0=clip_index(l-p->left,px,columns,1);
 const int x1=clip_index(r-p->left,px,columns,0);
 const int y0=clip_index(t-p->top,py,rows,1);
 const int y1=clip_index(b-p->top,py,rows,0);

 if(x1<=x0||y1<=y0)return -1;
 if(!x0&&!y0&&x1==columns&&y1==rows) {
  crop[0]=0;crop[1]=0;crop[2]=width;crop[3]=height;
  return 0;
 }
 crop[0]=turned?width-y1:x0;
 crop[1]=turned?x0:y0;
 crop[2]=turned?y1-y0:x1-x0;
 crop[3]=turned?x1-x0:y1-y0;
 if(flip_x)crop[0]=width-crop[0]-crop[2];
 if(flip_y)crop[1]=height-crop[1]-crop[3];

 p->left=fmax(l,p->left+x0*px);
 p->top=fmax(t,p->top+y0*py);
 p->width=fmin((x1-x0)*px,r-p->left);
 p->height=fmin((y1-y0)*py,b-p->top);
 return 0;
}

struct tirage_rotation {
 tirage_source_t input,output;
 unsigned char *source_row,*band;
 size_t input_bytes,output_bytes,pixel_bytes,allocated;
 int band_rows,band_start,band_count,failed,mirror_y;
};
static int rotated_row(void *context,int row,unsigned char *out,size_t bytes) {
 tirage_rotation *rot=context;
 if(!rot||rot->failed||row<0||row>=rot->output.height||bytes!=rot->output_bytes)return -1;
 if(row<rot->band_start||row>=rot->band_start+rot->band_count) {
  int start=(row/rot->band_rows)*rot->band_rows;
  int count=rot->output.height-start;if(count>rot->band_rows)count=rot->band_rows;
  /* A counterclockwise output row is an input column, read top to bottom.
   * Gather a bounded band in one sequential pass through the input.
   * No whole-page RAM allocation or intermediate page file is created.
   * Compressed scanline inputs are reread for each band; tiled readers
   * can reuse their existing bounded tile cache. */
  for(int y=0;y<rot->input.height;y++) {
   if(rot->input.get_row(rot->input.ctx,y,rot->source_row,rot->input_bytes)) {
    rot->failed=1;return -1;
   }
   size_t offset=(size_t)(rot->mirror_y?rot->input.height-1-y:y)*rot->pixel_bytes;
   for(int x=0;x<count;x++)
    memcpy(rot->band+(size_t)x*rot->output_bytes+offset,
           rot->source_row+(size_t)(rot->input.width-1-start-x)*rot->pixel_bytes,rot->pixel_bytes);
  }
  rot->band_start=start;rot->band_count=count;
 }
 memcpy(out,rot->band+(size_t)(row-rot->band_start)*rot->output_bytes,bytes);return 0;
}
/* Read scanlines forward within each band, even for vertical mirroring.
   A codec that only decodes forward restarts once per band instead of per row. */
static int reversed_row(void *context,int row,unsigned char *out,size_t bytes) {
 tirage_rotation *rot=context;
 if(!rot||rot->failed||row<0||row>=rot->output.height||bytes!=rot->output_bytes)return -1;
 if(row<rot->band_start||row>=rot->band_start+rot->band_count) {
  int start=(row/rot->band_rows)*rot->band_rows;
  int count=rot->output.height-start;if(count>rot->band_rows)count=rot->band_rows;
  for(int i=0;i<count;i++) {
   int input_y=rot->input.height-start-count+i;
   unsigned char *target=rot->band+(size_t)(count-1-i)*bytes;
   if(rot->input.get_row(rot->input.ctx,input_y,target,bytes)){rot->failed=1;return -1;}
  }
  rot->band_start=start;rot->band_count=count;
 }
 memcpy(out,rot->band+(size_t)(row-rot->band_start)*bytes,bytes);return 0;
}

tirage_rotation *tirage_rotation_create(const tirage_source_t *src,int quarter_turn,int mirror_y,
                                         char *error,size_t error_size) {
 const char *reason="Invalid source for rotation";
 if(!src||src->width<=0||src->height<=0||!src->get_row)goto fail;
 size_t input_bytes=tirage_source_row_bytes(src);
 if(!input_bytes||input_bytes%(size_t)src->width)goto fail;
 size_t pixel_bytes=input_bytes/(size_t)src->width;
 reason="Rotation/mirroring row exceeds the 8 MiB working-row limit";
 int output_height=quarter_turn?src->width:src->height;
 int output_width=quarter_turn?src->height:src->width;
 if(input_bytes>ROW_LIMIT||pixel_bytes>ROW_LIMIT/(size_t)output_width)goto fail;
 size_t output_bytes=(size_t)output_width*pixel_bytes;
 size_t band_rows=BAND_LIMIT/output_bytes;
 if(band_rows>BAND_ROWS)band_rows=BAND_ROWS;
 if(band_rows>(size_t)output_height)band_rows=(size_t)output_height;
 if(!band_rows)goto fail;
 reason="Cannot allocate bounded rotation buffers";
 tirage_rotation *rot=calloc(1,sizeof *rot);if(!rot)goto fail;
 rot->input=*src;rot->output=*src;
 rot->output.width=output_width;rot->output.height=output_height;
 rot->mirror_y=mirror_y;
 rot->input_bytes=input_bytes;rot->output_bytes=output_bytes;rot->pixel_bytes=pixel_bytes;
 rot->band_rows=(int)band_rows;rot->band_start=-1;
 rot->allocated=band_rows*output_bytes+(quarter_turn?input_bytes:0);
 if(quarter_turn)rot->source_row=malloc(input_bytes);
 rot->band=malloc(band_rows*output_bytes);
 if((quarter_turn&&!rot->source_row)||!rot->band){tirage_rotation_free(rot);goto fail;}
 rot->output.ctx=rot;rot->output.get_row=quarter_turn?rotated_row:reversed_row;return rot;
fail:
 snprintf(error,error_size,"%s",reason);return NULL;
}
const tirage_source_t *tirage_rotation_source(tirage_rotation *rot){return rot?&rot->output:NULL;}
size_t tirage_rotation_buffer_bytes(const tirage_rotation *rot){return rot?rot->allocated:0;}
void tirage_rotation_free(tirage_rotation *rot){if(rot){free(rot->source_row);free(rot->band);free(rot);}}
