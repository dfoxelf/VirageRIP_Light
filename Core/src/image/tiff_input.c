/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Native bounded TIFF input, GPL-3.0-only. 2026-11-14.
 * libtiff returns native-endian samples: never use the 8-bit RGBA helper.
 * Disable mmap and use chunked scanline reads, including single-strip files.
 * Planar images have an independent sequential decoder for each plane.
 */
#include "tiff_input.h"
#include <tiffio.h>
#include <stdint.h>
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ROW_LIMIT (4u * 1024u * 1024u)
#define TILE_CACHE_LIMIT (32u * 1024u * 1024u)
#define TIFF_ALLOC_LIMIT (32u * 1024u * 1024u)
#define CACHE_SLOTS 64
typedef struct { uint32_t id; unsigned char *data; uint64_t stamp; } tile_entry;
struct tirage_tiff {
 TIFF *handles[4];
 uint32_t width,height,tile_width,tile_height,next_row[4];
 uint16_t depth,output_depth,spp,photo,planar,orientation,alpha;
 uint16_t palette[256][3];
 int channels,tiled,failed,last_valid;
 uint32_t last_row;
 size_t scanbytes,tilebytes;
 unsigned char *row;
 tile_entry cache[CACHE_SLOTS];
 unsigned cache_count,cache_capacity;
 uint64_t stamp;
};
static int message(TIFF *tif, void *ctx, const char *module, const char *format, va_list args) {
 tirage_tiff *im=ctx;(void)tif;
 im->failed=1;
 fprintf(stderr,"TIFF: %s: ",module?module:"decoder");vfprintf(stderr,format,args);fputc('\n',stderr);
 return 1;
}
static int warning(TIFF *tif, void *ctx, const char *module, const char *format, va_list args) {
 (void)tif;(void)ctx;fprintf(stderr,"TIFF warning: %s: ",module?module:"decoder");
 vfprintf(stderr,format,args);fputc('\n',stderr);return 1;
}
static TIFF *open_handle(const char *path,tirage_tiff *im) {
 wchar_t *wide=tirage_wide(path);TIFF *tif=NULL;
 TIFFOpenOptions *opts=TIFFOpenOptionsAlloc();
 if(wide&&opts) {
  TIFFOpenOptionsSetMaxSingleMemAlloc(opts,TIFF_ALLOC_LIMIT);
  TIFFOpenOptionsSetMaxCumulatedMemAlloc(opts,TIFF_ALLOC_LIMIT);
  TIFFOpenOptionsSetErrorHandlerExtR(opts,message,im);
  TIFFOpenOptionsSetWarningHandlerExtR(opts,warning,im);
  tif=TIFFOpenWExt(wide,"rmO",opts);
 }
 if(opts)TIFFOpenOptionsFree(opts);free(wide);return tif;
}
/* Report standard and private tags, including metadata and reduced-image IFDs.
 * The depth limit bounds circular or excessively nested SubIFD references. */
static int report_directory(TIFF *tif, FILE *output, unsigned int depth)
{
  const long flags = TIFFPRINT_STRIPS | TIFFPRINT_CURVES | TIFFPRINT_COLORMAP;
  uint64_t exif = 0, gps = 0, *sub_offsets = NULL;
  uint16_t count = 0;
  void *sub_data = NULL;
  int ok = 1;
  TIFFPrintDirectory(tif, output, flags);
  TIFFGetField(tif, TIFFTAG_EXIFIFD, &exif);
  TIFFGetField(tif, TIFFTAG_GPSIFD, &gps);
  if (depth < 32 && TIFFGetField(tif, TIFFTAG_SUBIFD, &count, &sub_data) && count)
    {
      sub_offsets = malloc((size_t)count * sizeof(*sub_offsets));
      if (!sub_offsets)
        return 0;
      memcpy(sub_offsets, sub_data, (size_t)count * sizeof(*sub_offsets));
    }
  else if (depth == 32 && TIFFGetField(tif, TIFFTAG_SUBIFD, &count, &sub_data) && count)
    {
      fputs("TIFF: SubIFD nesting exceeds 32 levels.\n", stderr);
      ok = 0;
    }
  if (exif)
    {
      fputs("\nEXIF\n", output);
      if (TIFFReadEXIFDirectory(tif, exif))
        TIFFPrintDirectory(tif, output, flags);
      else
        ok = 0;
    }
  if (gps)
    {
      fputs("\nGPS\n", output);
      if (TIFFReadGPSDirectory(tif, gps))
        TIFFPrintDirectory(tif, output, flags);
      else
        ok = 0;
    }
  if (sub_offsets)
    {
      for (uint16_t i = 0; i < count; ++i)
        {
          fprintf(output, "\nSubIFD %u (depth %u)\n", (unsigned)i + 1, depth + 1);
          if (!TIFFSetSubDirectory(tif, sub_offsets[i]) || !report_directory(tif, output, depth + 1))
            ok = 0;
        }
      free(sub_offsets);
    }
  return ok;
}

int tirage_tiff_report(const char *path, FILE *output)
{
  tirage_tiff context = {0};
  TIFF *tif = open_handle(path, &context);
  if (!tif)
    {
      fputs("Cannot open TIFF for metadata inspection.\n", stderr);
      return -1;
    }
  fprintf(output, "%s · %s endian\n",
          TIFFIsBigTIFF(tif) ? "BigTIFF" : "TIFF", TIFFIsBigEndian(tif) ? "big" : "little");
  const tdir_t count = TIFFNumberOfDirectories(tif);
  int ok = count > 0;
  for (tdir_t i = 0; i < count; ++i)
    {
      fprintf(output, "\nIFD %u\n", (unsigned)i);
      if (!TIFFSetDirectory(tif, i) || !report_directory(tif, output, 0))
        ok = 0;
    }
  TIFFClose(tif);
  return ok && !context.failed && !ferror(output) ? 0 : -1;
}

int tirage_tiff_get_ppi(const tirage_tiff *im, double *x_ppi, double *y_ppi) {
 if(!im)return -1;
 TIFF *tif=im->handles[0];
 float x,y;
 uint16_t unit;
 if(!TIFFGetField(tif,TIFFTAG_XRESOLUTION,&x)||!TIFFGetField(tif,TIFFTAG_YRESOLUTION,&y)||
    !TIFFGetFieldDefaulted(tif,TIFFTAG_RESOLUTIONUNIT,&unit)||
    (unit!=RESUNIT_INCH&&unit!=RESUNIT_CENTIMETER)||
    !isfinite(x)||!isfinite(y)||x<=0||y<=0)return -1;
 double units_per_inch=unit==RESUNIT_CENTIMETER?2.54:1.0;
 *x_ppi=x*units_per_inch;
 *y_ppi=y*units_per_inch;
 return 0;
}
void tirage_tiff_close(tirage_tiff *im) {
 if(!im)return;
 for(int i=0;i<4;i++)if(im->handles[i])TIFFClose(im->handles[i]);
 for(unsigned i=0;i<im->cache_count;i++)free(im->cache[i].data);
 free(im->row);free(im);
}
/* TIFF palettes store 16-bit values even when the indices are 8-bit.
 * Keep a copy because restarting a strip can reload the TIFF directory. */
static int load_palette(TIFF *tif, tirage_tiff *im) {
 uint16_t *red,*green,*blue;
 if(im->depth!=8||im->spp!=1||!TIFFGetField(tif,TIFFTAG_COLORMAP,&red,&green,&blue))return -1;
 for(unsigned i=0;i<256;i++) {
  if(red[i]!=green[i]||red[i]!=blue[i])im->channels=3;
  if(red[i]%257||green[i]%257||blue[i]%257)im->output_depth=16;
  im->palette[i][0]=red[i];
  im->palette[i][1]=green[i];
  im->palette[i][2]=blue[i];
 }
 return 0;
}
tirage_tiff *tirage_tiff_open(const char *path,int *width,int *height,int *channels,int *maxval,
                            char *error,size_t error_size) {
 tirage_tiff *im=calloc(1,sizeof *im);TIFF *tif;uint16_t format,compression,extra=0,*extras=NULL;
 const char *reason="Cannot open TIFF";
 if(!im)goto fail;
 tif=im->handles[0]=open_handle(path,im);if(!tif||im->failed)goto fail;
 reason="TIFF needs one image; multiple pages are not supported by this command";
 if(!TIFFLastDirectory(tif))goto fail;
 reason="Invalid TIFF dimensions";
 if(!TIFFGetField(tif,TIFFTAG_IMAGEWIDTH,&im->width)||!TIFFGetField(tif,TIFFTAG_IMAGELENGTH,&im->height)||
    !im->width||!im->height||im->width>INT_MAX||im->height>INT_MAX)goto fail;
 TIFFGetFieldDefaulted(tif,TIFFTAG_BITSPERSAMPLE,&im->depth);
 TIFFGetFieldDefaulted(tif,TIFFTAG_SAMPLESPERPIXEL,&im->spp);
 TIFFGetFieldDefaulted(tif,TIFFTAG_SAMPLEFORMAT,&format);
 TIFFGetFieldDefaulted(tif,TIFFTAG_PLANARCONFIG,&im->planar);
 TIFFGetFieldDefaulted(tif,TIFFTAG_ORIENTATION,&im->orientation);
 TIFFGetFieldDefaulted(tif,TIFFTAG_COMPRESSION,&compression);
 reason="TIFF must contain unsigned 8-bit or 16-bit samples";
 if((im->depth!=8&&im->depth!=16)||format!=SAMPLEFORMAT_UINT)goto fail;
 reason="TIFF must be grayscale, RGB or 8-bit indexed color (CMYK and Lab are not supported)";
 if(!TIFFGetField(tif,TIFFTAG_PHOTOMETRIC,&im->photo))goto fail;
 im->channels=im->photo==PHOTOMETRIC_RGB?3:1;
 im->output_depth=im->depth;
 if(im->photo==PHOTOMETRIC_PALETTE) {
  reason="Indexed TIFF needs a color map and one 8-bit index per pixel";
  if(load_palette(tif,im))goto fail;
 } else if(im->photo!=PHOTOMETRIC_RGB&&im->photo!=PHOTOMETRIC_MINISBLACK&&im->photo!=PHOTOMETRIC_MINISWHITE)goto fail;
 reason="TIFF has unsupported extra channels; only one declared alpha channel is supported";
 if(im->photo!=PHOTOMETRIC_PALETTE&&im->spp!=im->channels) {
  if(im->spp!=im->channels+1||!TIFFGetField(tif,TIFFTAG_EXTRASAMPLES,&extra,&extras)||extra!=1||
     (extras[0]!=EXTRASAMPLE_ASSOCALPHA&&extras[0]!=EXTRASAMPLE_UNASSALPHA))goto fail;
  im->alpha=extras[0];
 }
 reason="Invalid TIFF planar configuration";
 if(im->planar!=PLANARCONFIG_CONTIG&&im->planar!=PLANARCONFIG_SEPARATE)goto fail;
 reason="TIFF orientation 5..8 requires rotating the image before printing";
 if(im->orientation<1||im->orientation>4)goto fail;
 reason="Unsupported TIFF compression (supported: none, LZW, ZIP/Deflate, PackBits)";
 if(compression!=COMPRESSION_NONE&&compression!=COMPRESSION_LZW&&compression!=COMPRESSION_ADOBE_DEFLATE&&
    compression!=COMPRESSION_DEFLATE&&compression!=COMPRESSION_PACKBITS)goto fail;
 if(!TIFFIsCODECConfigured(compression))goto fail;
 im->tiled=TIFFIsTiled(tif);
 reason="TIFF row exceeds the 4 MiB streaming row limit";
 im->scanbytes=(size_t)im->width*im->spp*(im->depth/8);
 if(im->scanbytes>ROW_LIMIT||(uint64_t)im->width*im->channels*(im->output_depth/8)>ROW_LIMIT)goto fail;
 if(im->tiled) {
  uint64_t bytes=TIFFTileSize64(tif);
  reason="TIFF tile exceeds the 32 MiB decoding limit; save with smaller tiles";
  if(!TIFFGetField(tif,TIFFTAG_TILEWIDTH,&im->tile_width)||!TIFFGetField(tif,TIFFTAG_TILELENGTH,&im->tile_height)||
     !im->tile_width||!im->tile_height||!bytes||bytes>TILE_CACHE_LIMIT)goto fail;
  im->tilebytes=(size_t)bytes;
  im->cache_capacity=(unsigned)(TILE_CACHE_LIMIT/bytes);
  if(im->cache_capacity>CACHE_SLOTS)im->cache_capacity=CACHE_SLOTS;
 } else {
  uint64_t bytes=TIFFScanlineSize64(tif);
  reason="Invalid TIFF scanline size";
  if(!bytes||bytes!=(uint64_t)im->width*(im->planar==PLANARCONFIG_SEPARATE?1:im->spp)*(im->depth/8))goto fail;
  /* One reusable interleaved row, also used to gather planar scanlines. */
  if(im->planar==PLANARCONFIG_SEPARATE) {
   for(int c=1;c<im->spp;c++) {
    im->handles[c]=open_handle(path,im);if(!im->handles[c]||im->failed)goto fail;
   }
  }
 }
 reason="Cannot allocate TIFF row buffer";
 im->row=malloc(im->scanbytes);if(!im->row)goto fail;
 if(im->failed)goto fail;
 *width=(int)im->width;*height=(int)im->height;*channels=im->channels;*maxval=im->output_depth==16?65535:255;
 fprintf(stderr,"TIFF input: %ux%u %u-bit %s, %s, orientation=%u, tile_cache_limit=%u\n",
         im->width,im->height,im->output_depth,im->channels==3?"RGB":"gray",im->tiled?"tiled":"scanlines",
         im->orientation,TILE_CACHE_LIMIT);
 return im;
fail:
 snprintf(error,error_size,"%s",reason);tirage_tiff_close(im);return NULL;
}
static unsigned char *tile(tirage_tiff *im,uint32_t x,uint32_t y,uint16_t plane) {
 TIFF *tif=im->handles[0];uint32_t id=TIFFComputeTile(tif,x,y,0,plane);
 tile_entry *entry=NULL;
 for(unsigned i=0;i<im->cache_count;i++)if(im->cache[i].id==id){entry=&im->cache[i];break;}
 if(entry){entry->stamp=++im->stamp;return entry->data;}
 if(im->cache_count<im->cache_capacity) {
  entry=&im->cache[im->cache_count];entry->data=malloc(im->tilebytes);
  if(!entry->data)return NULL;im->cache_count++;
 } else {
  entry=&im->cache[0];
  for(unsigned i=1;i<im->cache_count;i++)if(im->cache[i].stamp<entry->stamp)entry=&im->cache[i];
 }
 if(TIFFReadEncodedTile(tif,id,entry->data,(tmsize_t)im->tilebytes)!=(tmsize_t)im->tilebytes)return NULL;
 entry->id=id;entry->stamp=++im->stamp;return entry->data;
}
static int raw_row(tirage_tiff *im,uint32_t row) {
 if(im->last_valid&&im->last_row==row)return 0;
 unsigned samplebytes=im->depth/8;
 if(im->tiled) {
  unsigned planes=im->planar==PLANARCONFIG_SEPARATE?im->spp:1;
  unsigned stride=im->planar==PLANARCONFIG_SEPARATE?1:im->spp;
  for(unsigned c=0;c<planes;c++)for(uint32_t x=0;x<im->width;) {
   unsigned char *data=tile(im,x,row,(uint16_t)c);if(!data)return -1;
   uint32_t count=im->tile_width;if(count>im->width-x)count=im->width-x;
   data+=(size_t)(row%im->tile_height)*im->tile_width*stride*samplebytes;
   if(planes==1)memcpy(im->row+(size_t)x*im->spp*samplebytes,data,(size_t)count*im->spp*samplebytes);
   else for(uint32_t i=0;i<count;i++)memcpy(im->row+((size_t)(x+i)*im->spp+c)*samplebytes,data+(size_t)i*samplebytes,samplebytes);
   x+=count;
  }
 } else {
  unsigned planes=im->planar==PLANARCONFIG_SEPARATE?im->spp:1;
  /* A planar scanline is staged at the tail, then interleaved in reverse.
   * Use an independent temporary row to avoid overwriting earlier planes. */
  unsigned char *plane=planes>1?malloc((size_t)im->width*samplebytes):im->row;
  if(!plane)return -1;
  int result=0;
  for(unsigned c=0;c<planes;c++) {
   TIFF *tif=im->handles[c];
   if(row<im->next_row[c]) {
    if(!TIFFSetDirectory(tif,0)){result=-1;break;}im->next_row[c]=0;
   }
   while(im->next_row[c]<=row) {
    if(TIFFReadScanline(tif,plane,im->next_row[c],(uint16_t)c)<0){result=-1;break;}
    im->next_row[c]++;
   }
   if(result)break;
   if(planes>1)for(uint32_t x=0;x<im->width;x++)
    memcpy(im->row+((size_t)x*im->spp+c)*samplebytes,plane+(size_t)x*samplebytes,samplebytes);
  }
  if(planes>1)free(plane);if(result)return result;
 }
 if(im->failed)return -1;
 im->last_valid=1;im->last_row=row;return 0;
}
int tirage_tiff_row(tirage_tiff *im,int row,unsigned char *out,size_t bytes) {
 if(!im||im->failed||row<0||(uint32_t)row>=im->height||bytes!=(size_t)im->width*im->channels*(im->output_depth/8))return -1;
 uint32_t y=im->orientation>=3?im->height-1-(uint32_t)row:(uint32_t)row;
 if(raw_row(im,y)){im->failed=1;fputs("TIFF: cannot decode source row\n",stderr);return -1;}
 if(im->photo==PHOTOMETRIC_PALETTE) {
  for(uint32_t x=0;x<im->width;x++) {
   uint32_t sx=(im->orientation==2||im->orientation==3)?im->width-1-x:x;
   const uint16_t *color=im->palette[im->row[sx]];
   for(int c=0;c<im->channels;c++) {
    size_t i=(size_t)x*im->channels+c;
    if(im->output_depth==16)((uint16_t*)out)[i]=color[c];
    else out[i]=(unsigned char)(color[c]/257);
   }
  }
  return 0;
 }
 unsigned max=im->depth==16?65535:255;
 for(uint32_t x=0;x<im->width;x++) {
  uint32_t sx=(im->orientation==2||im->orientation==3)?im->width-1-x:x;
  size_t pos=(size_t)sx*im->spp;
  unsigned a=im->alpha?(im->depth==16?((uint16_t*)im->row)[pos+im->channels]:im->row[pos+im->channels]):max;
  for(int c=0;c<im->channels;c++) {
   unsigned v=im->depth==16?((uint16_t*)im->row)[pos+c]:im->row[pos+c];
   if(im->photo==PHOTOMETRIC_MINISWHITE)v=im->alpha==EXTRASAMPLE_ASSOCALPHA?(a>=v?a-v:0):max-v;
   if(im->alpha==EXTRASAMPLE_UNASSALPHA)v=(unsigned)(((uint64_t)v*a+(uint64_t)max*(max-a)+max/2)/max);
   else if(im->alpha==EXTRASAMPLE_ASSOCALPHA){v+=max-a;if(v>max)v=max;}
   if(im->depth==16)((uint16_t*)out)[(size_t)x*im->channels+c]=(uint16_t)v;
   else out[(size_t)x*im->channels+c]=(unsigned char)v;
  }
 }
 return 0;
}
