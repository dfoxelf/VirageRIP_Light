/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Windows port contributions; original authorship and license notices follow.
 */

/*
 * virage-print — print a TIFF/PGM/PPM through the TirageRIP pipeline to an
 * ESC/P2 file, without CUPS. Development and app-side tool.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#include <tirage/tirage.h>
#include <tirage/tirage-resample.h>
#include <gutenprint/escp2-api.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <getopt.h>
#include <errno.h>
#include <math.h>
#include <windows.h>
#include "stream_output.h"
#include "usb_devices.h"
#include "tiff_input.h"
#include "page_layout.h"
#include "cli_aliases.h"
#include "virage_version.h"
#include "profile_blend.h"
#include "raster_precision.h"
#include "thumbnail_preview.h"

/* One event per GUI-owned job; never interrupts a partially sent command. */
static HANDLE cancel_event_handle;
static void close_cancel_event(void) {if(cancel_event_handle){CloseHandle(cancel_event_handle);cancel_event_handle=NULL;}}
static int gui_cancel_requested(void *unused) {
  (void)unused;
  return cancel_event_handle && WaitForSingleObject(cancel_event_handle,0)==WAIT_OBJECT_0;
}
/* File-backed PNM: only the current row is read; no image-sized allocation. */
typedef struct {
 int width,height,maxval,channels;
 FILE *file;__int64 data_offset;size_t rowbytes;
 tirage_tiff *tiff;
} pnm_t;
static int pnm_token(FILE *fp,char *buf,size_t n) {
 int c;size_t i=0;
 while((c=fgetc(fp))!=EOF) {
  if(c=='#'){while(c!=EOF&&c!='\n')c=fgetc(fp);continue;}
  if(c==' '||c=='\t'||c=='\n'||c=='\r') {
   if(i){if(c=='\r'){int next=fgetc(fp);if(next!='\n'&&next!=EOF)ungetc(next,fp);}break;}
   continue;
  }
  if(i>=n-1)return 0;buf[i++]=(char)c;
 }
 buf[i]=0;return i>0;
}
static int pnm_integer(FILE *fp,int *out) {
 char b[64],*end;long value;
 if(!pnm_token(fp,b,sizeof b))return -1;
 value=strtol(b,&end,10);if(*end||value<=0||value>INT_MAX)return -1;
 *out=(int)value;return 0;
}
static int pnm_read(const char *path,pnm_t *img) {
 char tok[64];__int64 size,need;
 unsigned char magic[4];char error[512];
 FILE *fp=fopen(path,"rb");if(!fp)return -1;
 if(fread(magic,1,4,fp)==4 &&
    ((!memcmp(magic,"II",2)&&(magic[2]==42||magic[2]==43)&&magic[3]==0)||
     (!memcmp(magic,"MM",2)&&magic[2]==0&&(magic[3]==42||magic[3]==43)))) {
  img->tiff=tirage_tiff_open(path,&img->width,&img->height,&img->channels,&img->maxval,error,sizeof error);
  if(!img->tiff){fprintf(stderr,"virage-print: %s\n",error);fclose(fp);return -2;}
  img->file=fp;img->rowbytes=(size_t)img->width*img->channels*(img->maxval==65535?2:1);return 0;
 }
 rewind(fp);
 if(!pnm_token(fp,tok,sizeof tok)||(strcmp(tok,"P5")&&strcmp(tok,"P6")))goto invalid;
 img->channels=!strcmp(tok,"P6")?3:1;
 if(pnm_integer(fp,&img->width)||pnm_integer(fp,&img->height)||pnm_integer(fp,&img->maxval))goto invalid;
 if(img->maxval!=255&&img->maxval!=65535)goto invalid;
 img->rowbytes=(size_t)img->width*img->channels*(img->maxval==65535?2:1);
 img->data_offset=_ftelli64(fp);
 if(img->data_offset<0||img->rowbytes>((uint64_t)INT64_MAX-img->data_offset)/(unsigned)img->height)goto invalid;
 need=img->data_offset+(__int64)img->rowbytes*img->height;
 if(_fseeki64(fp,0,SEEK_END)||(size=_ftelli64(fp))<need||_fseeki64(fp,img->data_offset,SEEK_SET))goto invalid;
 img->file=fp;return 0;
invalid:
 fclose(fp);return -2;
}
static void image_close(pnm_t *img) {
 tirage_tiff_close(img->tiff);if(img->file)fclose(img->file);
}
typedef struct { const pnm_t *img;size_t rowbytes;tirage_stream *stream;
 unsigned char *decode_row;int raster_bits,crop_x,crop_y,width,height,flip_x,negative; } rowctx_t;
static int get_row(void *context,int row,unsigned char *buf,size_t bytes) {
 rowctx_t *r=context;
 if((r->stream&&tirage_stream_failed(r->stream))||row<0||row>=r->height||bytes!=r->rowbytes)return -1;
 row+=r->crop_y;
 unsigned char *raw=r->decode_row?r->decode_row:buf;
 size_t raw_bytes=r->img->rowbytes;
 if(r->img->tiff) {
  if(tirage_tiff_row(r->img->tiff,row,raw,raw_bytes))return -1;
 } else {
  if(_fseeki64(r->img->file,r->img->data_offset+(__int64)row*raw_bytes,SEEK_SET)||fread(raw,1,raw_bytes,r->img->file)!=raw_bytes)return -1;
  if(r->img->maxval==65535) {
   unsigned short *native=(unsigned short *)raw;
   for(size_t i=0;i<raw_bytes/2;i++)native[i]=(unsigned short)((raw[2*i]<<8)|raw[2*i+1]);
  }
 }
 const int source_bits=r->img->maxval==65535?16:8;
 const size_t samples=(size_t)r->width*r->img->channels;
 unsigned char *pixels=raw+(size_t)r->crop_x*r->img->channels*(source_bits/8);
 if(r->negative) {
  if(source_bits==16) {
   unsigned short *values=(unsigned short *)pixels;
   for(size_t i=0;i<samples;i++)values[i]=(unsigned short)(65535u-values[i]);
  } else {
   for(size_t i=0;i<samples;i++)pixels[i]=(unsigned char)(255u-pixels[i]);
  }
 }
 if(r->decode_row && virage_convert_raster_row(pixels,buf,samples,source_bits,r->raster_bits))return -1;
 if(r->flip_x) {
  size_t pixel_bytes=(size_t)r->img->channels*(r->raster_bits/8);
  for(int x=0;x<r->width/2;x++) {
   unsigned char *a=buf+(size_t)x*pixel_bytes,*b=buf+(size_t)(r->width-1-x)*pixel_bytes;
   for(size_t k=0;k<pixel_bytes;k++){unsigned char v=a[k];a[k]=b[k];b[k]=v;}
  }
 }
 if(r->stream)tirage_stream_source_row(r->stream,row);return 0;
}
/* Crop coordinates use the orientation-corrected original source, before --rotate. */
static int parse_crop_pixels(const char *text,int crop[4]) {
 const char *p=text;char *end;
 for(int i=0;i<4;i++) {
  errno=0;long long v=strtoll(p,&end,10);
  if(errno||end==p||v<0||v>INT_MAX||(i>=2&&v==0))return -1;
  crop[i]=(int)v;
  if(i<3){if(*end!=',')return -1;p=end+1;}
  else if(*end)return -1;
 }
 return 0;
}
static int same_input_output(const pnm_t *img,const char *path) {
 BY_HANDLE_FILE_INFORMATION a,b;int same=0;
 if(!path||!strcmp(path,"-"))return 0;
 wchar_t *wide=tirage_wide(path);if(!wide)return -1;
 HANDLE output=CreateFileW(wide,0,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,NULL,OPEN_EXISTING,0,NULL);
 free(wide);if(output==INVALID_HANDLE_VALUE)return 0;
 if(GetFileInformationByHandle((HANDLE)_get_osfhandle(_fileno(img->file)),&a)&&GetFileInformationByHandle(output,&b))
  same=a.dwVolumeSerialNumber==b.dwVolumeSerialNumber&&a.nFileIndexHigh==b.nFileIndexHigh&&a.nFileIndexLow==b.nFileIndexLow;
 CloseHandle(output);return same;
}

static void
log_line(void *ctx, const char *msg)
{
  (void) ctx;
  fprintf(stderr, "virage-print: %s\n", msg);
}

static void
usage(void)
{
  fputs("usage: virage-print --driver ID [options] --input IMG.tif|IMG.pgm|IMG.ppm (--output OUT.prn | --printer QUEUE | --host HOST | --usb SELECTOR)\n"
	"  --printer QUEUE       stream directly to a Windows RAW printer queue\n"
        "  --host HOST           stream directly to TCP (default --port 9100)\n"
        "  --usb SELECTOR        stream directly to a unique USBPRINT device (name, ID or path)\n"
        "  --list-usb            discover USBPRINT interfaces without opening printers\n"
        "  --cancel-event NAME   cooperative GUI cancellation; finish current page stream\n"
	"  --buffer-kib N        each of two output buffers, 4..16384 KiB (default 256)\n"
        "  --prefill-buffers N   initial ready buffers, 1 or 2 (default 1)\n"
        "  --output -            binary stdout; do not pipe through Windows PowerShell 5 text pipelines\n"
        "  Familiar aliases (same renderer, XML capabilities):\n"
        "    --PRINTER QuadP600 | --driver escp2-p600\n"
        "    --Pagesize/--PageSize, --Resolution, --MediaType, --ripCurve1, --stpDither\n"
        "    --ripFeed Sheet, --RipSpeed hispeed|lospeed, --RipBlack Installed|Photo|Matte\n"
        "    --scale-to-fit yes|no (same as --fit-page when yes)\n"
        "    --scale-percent N (same as --scaling N)\n"
        "    Resolution=2880 means 2880x1440; 1440 means 1440x720, resolved via XML\n"
        "  --datadir DIR         XML data directory (default: auto)\n"
	"  --resolution NAME     driver resolution name (see --list-options)\n"
	"  --media NAME          MediaType\n"
	"  --slot NAME           InputSlot\n"
	"  --dither NAME         DitherAlgorithm\n"
	"  --fixed-drop CODE     Use one drop code (1-3) from the selected mode\n"
	"                        (Ordered, OrderedNew, EvenTone, HybridEvenTone, Adaptive)\n"
	"  --direction NAME      PrintingDirection (Unidirectional, Bidirectional)\n"
	"  --black POS           Installed | Photo | Matte (default Installed)\n"
	"  --set NAME=VALUE      any other driver option (repeatable)\n"
	"  --page NAME|WxH       page size name or custom width x height in points\n"
	"  --flip mirror cropped source horizontally before rotation\n"
        "  --mirror-axis horizontal|vertical  mirror the print in feed coordinates after rotation\n"
	"  --negative            invert source tones before rasterization\n"
	"  --crop-pixels X,Y,W,H crop original source before rotation; streaming, no image rewrite\n"
        "  --fit-page            fit to printable area, preserve aspect, center and auto-rotate\n"
	"  --stretch-to-printable fill printable area using independent width and height\n"
	"  --rotate auto|0|90|180|270  counterclockwise rotation (auto requires --fit-page)\n"
	"  --preview FILE.bmp --preview-max N (16 to 8192)  bounded source thumbnail\n"
        "  --tiff-info FILE      Report TIFF metadata without decoding image pixels\n"
        "  --layout-info         JSON page/image placement, no print destination\n"
        "  --raster-depth auto|8|16  input raster precision; conversion uses one row\n"
        "  --dpi N               source pixel pitch for placement (default 360)\n"
        "  --scaling N           percent of TIFF physical size (100 = original size)\n"
        "                        use without --dpi or --fit-page\n"
        "  --resample[=auto|nearest|bilinear|mitchell|lanczos3]\n"
        "                        resample to the print grid before dithering (bare flag: auto)\n"
	"  --left PT --top PT    image position (default: imageable area corner)\n"
        "  --clip-to-printable   signed offsets, print only the part inside printable bounds\n"
        "  --view-coordinates   left/top in the clockwise-turned sheet view (default: printable top-left)\n"
	"  --ripCurve1 FILE --ripCurve2 FILE --ripCurve3 FILE (use - for unused)\n"
        "  --ripBlend1H/1M/1S N  likewise 2H/2M/2S and 3H/3M/3S; each region totals 100\n"
        "  --profile-dir DIR     resolve profile names in this folder\n"
        "  --export-profile FILE save the composed profile; omit --input for export only\n"
        "  --copies 1..999 --title TEXT\n"
        "  --ColorModel QTRIP|QTRIP16|QTCAL --ripCalLimit 0..100 (calibration only)\n"
        "  --ripGamma -15..15 --ripLimit -50..50 (defaults 0)\n"
        "  --curveset FILE       .tiragecurves package (strict mode check with --strict)\n"
	"  --cal-slot NAME       route gray 1:1 to one slot (calibration print)\n"
	"  --no-curves           gray produces no ink (dry run)\n"
	"  --cal-image           ink-separation chart: the RGB image names ink and amount\n"
	"  --k                   treat a gray image as ink demand (K) instead of luminance\n"
	"  --dump-luts FILE      write the effective LUTs (TSV, every 256th entry)\n"
	"  --mode-info           print the resolution's dot-mode triple and exit\n"
	"  --list-options        list print options and advanced parameter ranges, then exit\n", stderr);
}

static void
list_choices(tirage_job_t *job, const char *name)
{
  stp_parameter_t desc;
  int i;
  stp_describe_parameter(tirage_job_vars(job), name, &desc);
  printf("%s:", name);
  if (desc.p_type == STP_PARAMETER_TYPE_STRING_LIST && desc.bounds.str)
    for (i = 0; i < (int) stp_string_list_count(desc.bounds.str); i++)
      printf(" %s%s", stp_string_list_param(desc.bounds.str, i)->name,
	     desc.deflt.str && !strcmp(desc.deflt.str, stp_string_list_param(desc.bounds.str, i)->name) ? "*" : "");
  printf("\n");
  stp_parameter_description_destroy(&desc);
}

static void
list_advanced_options(tirage_job_t *job)
{
  const char *names[] = {
    "PageDryTime", "ScanDryTime", "ScanMinDryTime", "PlatenGap",
    "PaperThickness", "VacuumIntensity", "FeedAdjustment", "BandEnhancement", NULL
  };
  const stp_vars_t *vars = tirage_job_vars(job);
  const char *driver = stp_get_driver(vars);
  /* The 38xx desktop models share media files with vacuum-equipped devices. */
  int desktop_38xx = !strcmp(driver, "escp2-3800") || !strcmp(driver, "escp2-3880") ||
                     !strcmp(driver, "escp2-3885");
  for(int i=0;names[i];i++) {
    if(desktop_38xx && !strcmp(names[i], "VacuumIntensity"))continue;
    stp_parameter_t option;
    stp_describe_parameter(vars, names[i], &option);
    if(option.is_active && option.p_type==STP_PARAMETER_TYPE_INT)
      printf("Advanced %s %d %d\n", names[i], option.bounds.integer.lower,
             option.bounds.integer.upper);
    if(option.is_active && option.p_type==STP_PARAMETER_TYPE_DOUBLE)
      printf("Advanced %s %.8g %.8g\n", names[i], option.bounds.dbl.lower,
             option.bounds.dbl.upper);
    stp_parameter_description_destroy(&option);
  }
}

static int
apply_fixed_drop(tirage_job_t *job, int code)
{
  static const char *names[] = { "DropSize1", "DropSize2", "DropSize3" };
  stp_vars_t *vars = tirage_job_vars(job);
  const char *algorithm = stp_get_string_parameter(vars, "DitherAlgorithm");
  int count;
  double drops[3];

  if (!algorithm || (strcmp(algorithm, "Ordered") != 0 &&
                     strcmp(algorithm, "OrderedNew") != 0 &&
                     strcmp(algorithm, "EvenTone") != 0 &&
                     strcmp(algorithm, "HybridEvenTone") != 0 &&
                     strcmp(algorithm, "Adaptive") != 0))
    {
      fputs("--fixed-drop requires Ordered, OrderedNew, EvenTone, HybridEvenTone or Adaptive\n", stderr);
      return -1;
    }
  if (stp_escp2_get_mode_info(vars, NULL, NULL, &count, drops) < 0 ||
      code > count || drops[code - 1] <= 0.0)
    {
      fprintf(stderr, "Drop code %d is unavailable at the selected resolution\n", code);
      return -1;
    }

  /* Keep the native position in the table: the dither treats zero entries
     as disabled and uses the original table position as the ESC/P2 code. */
  for (int i = 0; i < count; i++)
    stp_set_float_parameter(vars, names[i], i + 1 == code ? drops[i] : 0.0);
  return 0;
}

int
main(int argc, char **argv)
{
  static struct option longopts[] = {
    {"driver", 1, 0, 'd'}, {"datadir", 1, 0, 'D'}, {"resolution", 1, 0, 'r'},
    {"media", 1, 0, 'm'}, {"slot", 1, 0, 's'}, {"dither", 1, 0, 'a'},
    {"direction", 1, 0, 'x'}, {"black", 1, 0, 'b'}, {"set", 1, 0, 'S'},
    {"page", 1, 0, 'p'}, {"dpi", 1, 0, 'R'}, {"left", 1, 0, 'L'}, {"top", 1, 0, 'T'},
    {"curveset", 1, 0, 'c'}, {"strict", 0, 0, 'Z'}, {"cal-slot", 1, 0, 'C'},
    {"no-curves", 0, 0, 'N'}, {"cal-image", 0, 0, 'I'}, {"k", 0, 0, 'K'}, {"dump-luts", 1, 0, 'u'}, {"resample", 2, 0, 'E'},
    {"mode-info", 0, 0, 'M'}, {"list-options", 0, 0, 'l'},
    {"fixed-drop", 1, 0, 1059},
    {"stretch-to-printable", 0, 0, 1060},
    {"negative", 0, 0, 1061}, {"tiff-info", 1, 0, 1062},
    {"printer", 1, 0, 1000}, {"host", 1, 0, 1001}, {"port", 1, 0, 1002},
    {"buffer-kib", 1, 0, 1003}, {"prefill-buffers", 1, 0, 1004},
    {"usb", 1, 0, 1005}, {"list-usb", 0, 0, 1006},
    {"fit-page", 0, 0, 1007}, {"rotate", 1, 0, 1008},
    {"PRINTER", 1, 0, 1010}, {"Pagesize", 1, 0, 'p'}, {"PageSize", 1, 0, 'p'},
    {"Resolution", 1, 0, 'r'}, {"MediaType", 1, 0, 'm'},
    {"ripFeed", 1, 0, 1011}, {"RipSpeed", 1, 0, 1012}, {"ripSpeed", 1, 0, 1012},
    {"RipBlack", 1, 0, 'b'}, {"ripBlack", 1, 0, 'b'}, {"ripCurve1", 1, 0, 'c'},
    {"stpDither", 1, 0, 'a'}, {"scale-to-fit", 1, 0, 1013},
    {"flip",0,0,1054}, {"crop-pixels",1,0,1053}, {"cancel-event",1,0,1052}, {"layout-info",0,0,1049}, {"preview",1,0,1050}, {"preview-max",1,0,1051}, {"raster-depth",1,0,1048}, {"copies",1,0,1044}, {"title",1,0,1045}, {"ColorModel",1,0,1046}, {"ripCalLimit",1,0,1047}, {"profile-dir",1,0,1042}, {"export-profile",1,0,1043}, {"ripCurve2",1,0,1020}, {"ripCurve3",1,0,1021},
    {"ripBlend1H",1,0,1030}, {"ripBlend1M",1,0,1031}, {"ripBlend1S",1,0,1032}, {"ripBlend2H",1,0,1033}, {"ripBlend2M",1,0,1034}, {"ripBlend2S",1,0,1035}, {"ripBlend3H",1,0,1036}, {"ripBlend3M",1,0,1037}, {"ripBlend3S",1,0,1038},
    {"ripGamma",1,0,1040}, {"ripLimit",1,0,1041},
    {"clip-to-printable",0,0,1055}, {"mirror-axis",1,0,1056}, {"view-coordinates",0,0,1057},
    {"scaling",1,0,1058}, {"scale-percent",1,0,1058}, {"input", 1, 0, 'i'}, {"output", 1, 0, 'o'}, {"help", 0, 0, 'h'}, {"version", 0, 0, 1099}, {0, 0, 0, 0}
  };
  const char *driver = NULL, *datadir = NULL, *resolution = NULL, *media = NULL, *slot = NULL;
  const char *dither = NULL, *direction = NULL, *black = NULL, *page = NULL;
  const char *curveset = NULL, *cal_slot = NULL, *dump = NULL, *input = NULL, *output = NULL;
  const char *printer=NULL,*host=NULL,*usb=NULL,*port="9100";
  int flip_x=0, flip_y=0, mirror_axis=0;const char *crop_text=NULL;int crop[4]={0,0,0,0};
  const char *title=NULL,*color_model=NULL;int copies=1,cal_limit=100,cal_limit_set=0;
  int raster_depth=0,raster_depth_set=0;
  int fixed_drop = 0;
  int layout_info=0,preview_max=768,negative=0;const char *preview=NULL,*cancel_event_name=NULL;
  int list_usb=0,fit_page=0,stretch_page=0,rotation=0,rotation_set=0,model_alias=0;
  char resolved_resolution[128];
  size_t buffer_kib=256;int prefill=1;
  const char *sets[64];
  int nsets = 0, strict = 0, no_curves = 0, cal_image = 0, as_k = 0, mode_info = 0, list = 0;
  const char *resample_method = NULL;
  tirage_resample_method_t filter = TIRAGE_RESAMPLE_AUTO;
  double dpi = 360.0, scale_percent = 0.0, left = -1, top = -1;
  int dpi_set = 0, clip = 0, left_set = 0, top_set = 0, view_coordinates = 0;
  int c, i, rc;
  const char *other_curves[2]={NULL,NULL},*profile_dir=NULL,*export_profile=NULL;
  char profile_paths[3][4096];
  virage_blend_options blend;int blend_set=0;
  virage_blend_defaults(&blend);
  char err[512]="";
  tirage_job_t *job;

  while ((c = getopt_long(argc, argv, "d:r:m:i:o:h", longopts, NULL)) != -1)
    switch (c)
      {
      case 1099: puts("VirageRIP Light " VIRAGERIP_VERSION "; GPL-3.0-only; based on TirageRIP 0.2.1 / Gutenprint 5.3.5");return 0;
      case 1062: return tirage_tiff_report(optarg, stdout) != 0;
      case 1052: cancel_event_name=optarg;break;
      case 1049: layout_info=1;break;
      case 1050: preview=optarg;break;
      case 1051: {char *end;long n=strtol(optarg,&end,10);if(!*optarg||*end||n<16||n>VIRAGE_THUMBNAIL_MAX_SIDE){fprintf(stderr,"preview-max must be from 16 to %d\n",VIRAGE_THUMBNAIL_MAX_SIDE);return 2;}preview_max=(int)n;break;}
      case 1048:
        raster_depth_set=1;
        if(!strcmp(optarg,"auto"))raster_depth=0;
        else if(!strcmp(optarg,"8"))raster_depth=8;
        else if(!strcmp(optarg,"16"))raster_depth=16;
        else {fputs("raster-depth must be auto, 8 or 16\n",stderr);return 2;}
        break;
      case 1044: {char *end;long n=strtol(optarg,&end,10);if(!*optarg||*end||n<1||n>999){fputs("copies must be from 1 to 999\n",stderr);return 2;}copies=(int)n;break;}
      case 1045: title=optarg;break;
      case 1046: color_model=optarg;break;
      case 1047: {char *end;long n=strtol(optarg,&end,10);if(!*optarg||*end||n<0||n>100){fputs("ripCalLimit must be from 0 to 100\n",stderr);return 2;}cal_limit=(int)n;cal_limit_set=1;break;}
      case 1042: profile_dir=optarg;break;
      case 1043: export_profile=optarg;break;
      case 1020: other_curves[0]=optarg;blend_set=1;break;
      case 1021: other_curves[1]=optarg;blend_set=1;break;
      case 1030: case 1031: case 1032: case 1033: case 1034: case 1035: case 1036: case 1037: case 1038: {
        char *end;double value=strtod(optarg,&end);
        if(!*optarg||*end||!isfinite(value)||value<0||value>100){fputs("Blend weights must be numbers from 0 to 100\n",stderr);return 2;}
        blend.weights[(c-1030)/3][(c-1030)%3]=value;blend_set=1;break;
      }
      case 1040: case 1041: {
        char *end;long value=strtol(optarg,&end,10);int bound=c==1040?15:50;
        if(!*optarg||*end||value < -bound||value > bound){fprintf(stderr,"%s must be an integer from %d to %d\n",c==1040?"ripGamma":"ripLimit",-bound,bound);return 2;}
        if(c==1040)blend.gamma=(int)value;else blend.limit=(int)value;blend_set=1;break;
      }
      case 'd': driver = optarg; model_alias=0; break;
      case 'D': datadir = optarg; break;
      case 'r': resolution = optarg; break;
      case 'm': media = optarg; break;
      case 's': slot = optarg; break;
      case 'a': dither = optarg; break;
      case 1059:
        if (optarg[0] < '1' || optarg[0] > '3' || optarg[1])
          {
            fputs("--fixed-drop requires a drop code from 1 to 3\n", stderr);
            return 2;
          }
        fixed_drop = optarg[0] - '0';
        break;
      case 'x': direction = optarg; break;
      case 'b': black = optarg; break;
      case 'S': if (nsets < 64) sets[nsets++] = optarg; break;
      case 'p': page = optarg; break;
      case 'R': dpi = atof(optarg); dpi_set = 1; break;
      case 1058: {
        char *end;
        scale_percent=strtod(optarg,&end);
        if(end==optarg||*end||!isfinite(scale_percent)||scale_percent<=0){
          fputs("scaling/scale-percent must be a positive finite percentage\n",stderr);
          return 2;
        }
        break;
      }
      case 'L': case 'T': {
        char *end;
        double value=strtod(optarg,&end);
        if(end==optarg||*end||!isfinite(value)){fputs("left/top must be finite numbers\n",stderr);return 2;}
        if(c=='L'){left=value;left_set=1;}
        else{top=value;top_set=1;}
        break;
      }
      case 'c': curveset = optarg; break;
      case 'Z': strict = 1; break;
      case 'C': cal_slot = optarg; break;
      case 'N': no_curves = 1; break;
      case 'I': cal_image = 1; break;
      case 'K': as_k = 1; break;
      case 'u': dump = optarg; break;
      case 'E':
        if(!optarg && optind<argc && argv[optind][0]!='-')optarg=argv[optind++];
        resample_method=optarg?optarg:"auto";
        if(!strcmp(resample_method,"auto"))filter=TIRAGE_RESAMPLE_AUTO;
        else if(!strcmp(resample_method,"nearest"))filter=TIRAGE_RESAMPLE_NEAREST;
        else if(!strcmp(resample_method,"bilinear"))filter=TIRAGE_RESAMPLE_BILINEAR;
        else if(!strcmp(resample_method,"mitchell"))filter=TIRAGE_RESAMPLE_MITCHELL;
        else if(!strcmp(resample_method,"lanczos3"))filter=TIRAGE_RESAMPLE_LANCZOS3;
        else {
          fputs("--resample must be auto, nearest, bilinear, mitchell, or lanczos3\n",stderr);return 2;
        }
        break;
      case 'M': mode_info = 1; break;
      case 'l': list = 1; break;
      case 1000: printer=optarg;break;
      case 1001: host=optarg;break;
      case 1002: port=optarg;break;
      case 1003: buffer_kib=(size_t)strtoul(optarg,NULL,10);break;
      case 1004: prefill=atoi(optarg);break;
      case 1005: usb=optarg;break;
      case 1006: list_usb=1;break;
      case 1054: flip_x=1;break;
      case 1055: clip=1;break;
      case 1057: view_coordinates=1;break;
      case 1056:
        if(!strcmp(optarg,"horizontal"))mirror_axis=1;
        else if(!strcmp(optarg,"vertical"))mirror_axis=2;
        else{fputs("mirror-axis must be horizontal or vertical\n",stderr);return 2;}
        break;
      case 1053: crop_text=optarg;if(parse_crop_pixels(crop_text,crop)){fputs("--crop-pixels expects nonnegative X,Y and positive W,H integers\n",stderr);return 2;}break;
      case 1007: fit_page=1;break;
      case 1060: stretch_page=1;break;
      case 1061: negative=1;break;
      case 1008:
        rotation_set=1;
        if(!strcmp(optarg,"auto"))rotation=-1;
        else if(!strcmp(optarg,"0"))rotation=0;
        else if(!strcmp(optarg,"90"))rotation=90;
        else if(!strcmp(optarg,"180"))rotation=180;
        else if(!strcmp(optarg,"270"))rotation=270;
        else {fputs("--rotate must be auto, 0, 90, 180, or 270\n",stderr);return 2;}
        break;
      case 1010: driver=optarg;model_alias=1;break;
      case 1011: slot=tirage_alias_feed(optarg);break;
      case 1012: direction=tirage_alias_speed(optarg);break;
      case 1013:
        fit_page=tirage_alias_boolean(optarg);
        if(fit_page<0){fputs("--scale-to-fit expects yes/no, true/false or 1/0\n",stderr);return 2;}
        break;
      case 'i': input = optarg; break;
      case 'o': output = optarg; break;
      default: usage(); return 2;
      }
  if(optind<argc){fprintf(stderr,"Unexpected argument: %s; use --NAME VALUE or --NAME=VALUE\n",argv[optind]);return 2;}
  if(list_usb)return tirage_list_usb();
  if(cal_image && resample_method && filter!=TIRAGE_RESAMPLE_NEAREST){
    fputs("RGB ink selector charts require nearest-neighbour resampling\n",stderr);return 2;
  }
  if(scale_percent&&(dpi_set||fit_page)){
    fputs("--scaling/--scale-percent cannot be combined with --dpi or --fit-page\n",stderr);
    return 2;
  }
  if(stretch_page&&(fit_page||clip||view_coordinates||left_set||top_set||preview||scale_percent||rotation<0)){
    fputs("--stretch-to-printable requires explicit or default orientation and cannot be combined with fit, manual placement, thumbnail or input scaling\n",stderr);
    return 2;
  }
  if(view_coordinates&&(!clip||fit_page||preview||left_set!=top_set)){
    fputs("view-coordinates requires clip-to-printable, both left/top or neither, and no fit or thumbnail preview\n",stderr);
    return 2;
  }
  if(mirror_axis&&(flip_x||preview)){
    fputs("Use mirror-axis for print/layout, without flip or thumbnail preview\n",stderr);return 2;
  }
  if(cancel_event_name) {
    const char *prefix="Local\\VirageRIP-Cancel-";
    size_t prefix_length=strlen(prefix);
    if(strncmp(cancel_event_name,prefix,prefix_length)||strlen(cancel_event_name)!=prefix_length+32||strspn(cancel_event_name+prefix_length,"0123456789abcdefABCDEF")!=32){fputs("Invalid cancel event name\n",stderr);return 2;}
    cancel_event_handle=OpenEventA(SYNCHRONIZE,FALSE,cancel_event_name);
    if(!cancel_event_handle){fprintf(stderr,"Cannot open cancel event (%lu)\n",(unsigned long)GetLastError());return 2;}
    atexit(close_cancel_event);
  }
  if((layout_info&&preview)||((layout_info||preview)&&(output||printer||host||usb||export_profile||cancel_event_name))){fputs("Preview/layout queries cannot have a print destination or profile export\n",stderr);return 2;}

  if(color_model) {
    if(!strcmp(color_model,"QTCAL")){cal_image=1;}
    else if(strcmp(color_model,"QTRIP")&&strcmp(color_model,"QTRIP16")){fputs("ColorModel must be QTRIP, QTRIP16 or QTCAL\n",stderr);return 2;}
  }
  if(color_model&&(!strcmp(color_model,"QTRIP")||!strcmp(color_model,"QTRIP16"))) {
    int model_depth=!strcmp(color_model,"QTRIP16")?16:8;
    if(raster_depth_set&&raster_depth&&raster_depth!=model_depth){fputs("ColorModel conflicts with raster-depth\n",stderr);return 2;}
    if(!raster_depth_set)raster_depth=model_depth;
  }
  if((!!curveset+!!cal_slot+!!cal_image+!!no_curves)>1){fputs("Choose one profile or calibration mode\n",stderr);return 2;}
  if(negative&&cal_image){fputs("--negative cannot be used with an RGB ink-separation chart\n",stderr);return 2;}
  if(cal_limit_set&&!cal_slot&&!cal_image){fputs("ripCalLimit requires a calibration mode\n",stderr);return 2;}

  if(fit_page&&!rotation_set)rotation=-1;
  if (!driver)
    {
      usage();
      return 2;
    }
  if (tirage_init(datadir) < 0)
    {
      fprintf(stderr, "virage-print: cannot initialise the core (data dir %s)\n",
	      datadir ? datadir : tirage_default_datadir());
      return 1;
    }
  if(model_alias) {
    const char *resolved=tirage_alias_model(driver);
    if(!resolved){fprintf(stderr,"virage-print: PRINTER=%s is not in the XML model catalog\n",driver);return 1;}
    fprintf(stderr,"virage-print: PRINTER=%s -> %s\n",driver,resolved);driver=resolved;
  }
  job = tirage_job_create(driver, err, sizeof err);
  if (!job)
    {
      fprintf(stderr, "virage-print: %s\n", err);
      return 1;
    }
  tirage_job_set_log(job, log_line, NULL);
  tirage_job_set_calibration_limit(job,cal_limit);
#define SET(name, val) do { if ((val) && tirage_job_set_option(job, name, val, err, sizeof err) < 0) \
    { fprintf(stderr, "virage-print: %s\n", err); return 1; } } while (0)
  if(resolution) {
    if(tirage_alias_resolution(job,resolution,resolved_resolution,sizeof resolved_resolution,err,sizeof err)) {
      fprintf(stderr,"virage-print: %s\n",err);tirage_job_destroy(job);return 1;
    }
    resolution=resolved_resolution;
  }
  SET("Resolution", resolution);
  SET("MediaType", media);
  SET("InputSlot", slot);
  SET("DitherAlgorithm", dither);
  SET("PrintingDirection", direction);
  for (i = 0; i < nsets; i++)
    {
      char *eq = strchr(sets[i], '=');
      char name[64];
      if (!eq || (size_t) (eq - sets[i]) >= sizeof name)
	{
	  fprintf(stderr, "virage-print: --set needs NAME=VALUE\n");
	  return 2;
	}
      memcpy(name, sets[i], eq - sets[i]);
      name[eq - sets[i]] = '\0';
      SET(name, eq + 1);
    }
  if (black && tirage_job_set_black_position(job, black, err, sizeof err) < 0)
    {
      fprintf(stderr, "virage-print: %s\n", err);
      return 1;
    }
  if (page)
    {
      double w = 0, h = 0;
      if (sscanf(page, "%lfx%lf", &w, &h) == 2)
	rc = tirage_job_set_page(job, "Custom", w, h, err, sizeof err);
      else
	rc = tirage_job_set_page(job, page, 0, 0, err, sizeof err);
      if (rc < 0)
	{
	  fprintf(stderr, "virage-print: %s\n", err);
	  return 1;
	}
    }
  if (list)
    {
      const char *names[] = { "Resolution", "MediaType", "InputSlot", "DitherAlgorithm",
			      "PrintingDirection", "InkSet", "RawChannels", "Weave", NULL };
      const tirage_head_t *h = tirage_job_head(job);
      stp_dimension_t max_width, max_height, min_width, min_height;
      stp_get_size_limit(tirage_job_vars(job), &max_width, &max_height, &min_width, &min_height);
      printf("PageSizeMaximum: %.12g %.12g\n", (double) max_width, (double) max_height);
      for (i = 0; names[i]; i++)
	list_choices(job, names[i]);
      list_advanced_options(job);
      printf("Head: %s %d channels [%s]\n", h->inkset, h->channels, h->qtr_header);
      return 0;
    }
  if (mode_info)
    {
      int bits, ink, nd, xd, yd;
      double drops[3];
      if (stp_escp2_get_mode_info(tirage_job_vars(job), &bits, &ink, &nd, drops) < 0)
	{
	  fprintf(stderr, "virage-print: no mode info\n");
	  return 1;
	}
      if (fixed_drop && apply_fixed_drop(job, fixed_drop) < 0)
        {
          tirage_job_destroy(job);
          return 2;
        }
      tirage_job_get_resolution(job, &xd, &yd);
      printf("resolution=%s dpi=%dx%d bits=%d inkType=%d drops=%d [%g %g %g]\n",
	     stp_get_string_parameter(tirage_job_vars(job), "Resolution"), xd, yd, bits, ink, nd,
	     drops[0], drops[1], drops[2]);
      if (fixed_drop)
        printf("fixed-drop=%d\n", fixed_drop);
      return 0;
    }
  {
    tirage_curveset_t *cs = NULL;
    if(curveset&&!strcmp(curveset,"-"))curveset=NULL;
    if (curveset) {
      tirage_curveset_t *profiles[3]={NULL,NULL,NULL};
      const char *paths[3]={curveset,other_curves[0],other_curves[1]};
      for(int k=0;k<3;k++)if(paths[k]&&strcmp(paths[k],"-")&&profile_dir) {
        if(tirage_profile_locate(profile_dir,paths[k],profile_paths[k],sizeof profile_paths[k])==0)paths[k]=profile_paths[k];
      }
      profiles[0]=tirage_curveset_load_checked(paths[0],driver,err,sizeof err);
      if(!profiles[0]){fprintf(stderr,"virage-print: %s\n",err);return 1;}
      int failed=0;
      for(int k=0;k<2;k++)if(other_curves[k]&&strcmp(other_curves[k],"-")) {
        profiles[k+1]=tirage_curveset_load_checked(paths[k+1],driver,err,sizeof err);
        if(!profiles[k+1]){failed=1;break;}
      }
      if(!failed&&blend_set&&virage_blend_profiles(profiles,&blend,err,sizeof err))failed=1;
      cs=profiles[0];
      for(int k=1;k<3;k++)if(profiles[k])tirage_curveset_free(profiles[k]);
      if(failed||tirage_job_set_curveset(job,cs,strict,err,sizeof err)<0) {
        fprintf(stderr,"virage-print: %s\n",err);tirage_curveset_free(cs);tirage_job_destroy(job);return 1;
      }
      if(blend_set)fprintf(stderr,"PROFILE gamma=%d limit=%d blend=%g,%g,%g;%g,%g,%g;%g,%g,%g\n",blend.gamma,blend.limit,
        blend.weights[0][0],blend.weights[0][1],blend.weights[0][2],blend.weights[1][0],blend.weights[1][1],blend.weights[1][2],blend.weights[2][0],blend.weights[2][1],blend.weights[2][2]);
    }
    else if(blend_set) {
      fputs("Profile adjustments require --ripCurve1 or --curveset\n",stderr);return 2;
    }
    else if (cal_slot)
      {
	if (tirage_job_set_calibration_slot(job, cal_slot, err, sizeof err) < 0)
	  {
	    fprintf(stderr, "virage-print: %s\n", err);
	    return 1;
	  }
      }
    else if (cal_image)
      tirage_job_set_calibration_image(job);
    else if (no_curves)
      tirage_job_set_no_curves(job);
    if (fixed_drop && apply_fixed_drop(job, fixed_drop) < 0)
      {
        if (cs) tirage_curveset_free(cs);
        tirage_job_destroy(job);
        return 2;
      }
    if(export_profile) {
      if(!cs||tirage_curveset_write_file(cs,export_profile)<0){fputs("Cannot export profile\n",stderr);return 1;}
      if(!input){tirage_curveset_free(cs);tirage_job_destroy(job);return 0;}
    }
    if (!input || (!(layout_info||preview)&&(!!output+!!printer+!!host+!!usb)!=1) || buffer_kib<4 || buffer_kib>16384 || prefill<1 || prefill>2)
      {
	usage();
	return 2;
      }
    {
      pnm_t img;
      memset(&img, 0, sizeof img);
      rc = pnm_read(input, &img);
      if (rc)
	{
	  fprintf(stderr, "virage-print: cannot read %s as 8/16-bit TIFF/PGM/PPM (%d)\n", input, rc);
	  return 1;
	}
      if (cal_image && !preview && !layout_info && img.channels != 3)
        {
          fprintf(stderr, "virage-print: the calibration image mode needs an RGB ink-separation chart (this source has %d channels)\n",
                  img.channels);
          image_close(&img);
          if (cs)
            tirage_curveset_free(cs);
          tirage_job_destroy(job);
          return 1;
        }
      {
	tirage_source_t src;
	rowctx_t rctx;
	tirage_stream *out;
        if(same_input_output(&img,output)!=0){fputs("Input and output must be different files\n",stderr);image_close(&img);return 1;}
        double l,r,b,t,wpt,hpt;
        tirage_placement placement;
        tirage_rotation *turned=NULL;
        const tirage_source_t *oriented=&src;
        if(!crop_text){crop[0]=crop[1]=0;crop[2]=img.width;crop[3]=img.height;}
        if(crop[0]>=img.width||crop[1]>=img.height||crop[2]>img.width-crop[0]||crop[3]>img.height-crop[1]){
          fputs("Crop rectangle is outside the original image\n",stderr);image_close(&img);return 1;
        }
        if(!preview) {
          double dpi_x=dpi,dpi_y=dpi;
          if(scale_percent) {
            if(tirage_tiff_get_ppi(img.tiff,&dpi_x,&dpi_y)) {
              fputs("--scaling/--scale-percent requires TIFF XResolution and YResolution in inches or centimeters; use --dpi to set the source pitch manually\n",stderr);
              image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 1;
            }
            double scale=scale_percent/100.0;
            dpi_x/=scale;dpi_y/=scale;
          }
          tirage_job_get_imageable_area(job,&l,&r,&b,&t);
          double x=clip&&!fit_page&&!left_set?NAN:left;
          double y=clip&&!fit_page&&!top_set?NAN:top;
          if(stretch_page) {
            double page_width,page_height;
            tirage_job_get_page_size(job,&page_width,&page_height);
            const double x0=fmax(l,0), y0=fmax(t,0);
            const double width=fmin(r,page_width)-x0, height=fmin(b,page_height)-y0;
            if(!(width>0 && height>0)) {
              fputs("virage-print: printable area is empty\n",stderr);
              image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 1;
            }
            placement=(tirage_placement){x0,y0,width,height,rotation};
          } else if(tirage_plan_placement(crop[2],crop[3],dpi_x,dpi_y,fit_page,rotation,x,y,l,r,b,t,clip,
                                   &placement,err,sizeof err)) {
            fprintf(stderr,"virage-print: %s\n",err);image_close(&img);
            if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 1;
          }
          if(view_coordinates) {
            double page_height;
            tirage_job_get_page_size(job,NULL,&page_height);
            placement.left=top_set?y:l;
            placement.top=(left_set?page_height-x:b)-placement.height;
            if(!isfinite(placement.top)) {
              fputs("virage-print: view position is out of range\n",stderr);
              image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 1;
            }
          }
          if(mirror_axis){
            flip_y=(mirror_axis==2)!=(placement.rotation%180!=0);
            flip_x=!flip_y;
          }
          if(clip&&!fit_page&&!layout_info) {
            int visible[4];
            if(tirage_clip_placement(&placement,crop[2],crop[3],flip_x,flip_y,l,r,b,t,visible)) {
              fputs("virage-print: no image pixels inside the printable area\n",stderr);
              image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 1;
            }
            crop[0]+=visible[0];crop[1]+=visible[1];
            crop[2]=visible[2];crop[3]=visible[3];
          }
          /* A half-turn reverses both source axes before the remaining quarter-turn. */
          if(placement.rotation>=180){flip_x=!flip_x;flip_y=!flip_y;}
        }
        int source_bits=img.maxval==65535?16:8;
        int output_bits=raster_depth?raster_depth:source_bits;
	memset(&src, 0, sizeof src);
	src.width = crop[2];
	src.height = crop[3];
	if (img.channels == 3)
	  src.type = output_bits == 8 ? TIRAGE_SRC_RGB8 : TIRAGE_SRC_RGB16;
	else if (as_k)
	  src.type = output_bits == 8 ? TIRAGE_SRC_K8 : TIRAGE_SRC_K16;
	else
	  src.type = output_bits == 8 ? TIRAGE_SRC_GRAY8 : TIRAGE_SRC_GRAY16;
	src.get_row = get_row;
	src.ctx = &rctx;
	rctx.img = &img;rctx.crop_x=crop[0];rctx.crop_y=crop[1];rctx.width=crop[2];rctx.height=crop[3];rctx.flip_x=flip_x;rctx.negative=negative;
	rctx.rowbytes = tirage_source_row_bytes(&src);
        rctx.stream=NULL;rctx.decode_row=NULL;rctx.raster_bits=output_bits;
        if(source_bits!=output_bits||crop[0]||crop[2]!=img.width) {
          if(img.rowbytes>8u*1024u*1024u){fputs("Working source row exceeds 8 MiB\n",stderr);image_close(&img);return 1;}
          rctx.decode_row=malloc(img.rowbytes);
          if(!rctx.decode_row){fputs("Cannot allocate raster conversion row\n",stderr);image_close(&img);return 1;}
        }
        fprintf(stderr,"RASTER source_bits=%d raster_bits=%d conversion_buffer_bytes=%zu\n",source_bits,output_bits,rctx.decode_row?img.rowbytes:0);

        if(preview) {
          int tw=0,th=0,failed=0;
          if(same_input_output(&img,preview)!=0){fputs("Input and thumbnail must differ\n",stderr);free(rctx.decode_row);image_close(&img);return 1;}
          FILE *thumbnail=fopen(preview,"wb");
          if(!thumbnail){snprintf(err,sizeof err,"Cannot create thumbnail");failed=1;}
          else {
            if(virage_write_thumbnail(thumbnail,&src,preview_max,&tw,&th,err,sizeof err))failed=1;
            if(fclose(thumbnail)&&!failed){snprintf(err,sizeof err,"Cannot close thumbnail");failed=1;}
          }
          if(failed)fprintf(stderr,"virage-print: %s\n",err);
          else printf("{\"source_width\":%d,\"source_height\":%d,\"source_bits\":%d,\"thumbnail_width\":%d,\"thumbnail_height\":%d}\n",src.width,src.height,source_bits,tw,th);
          free(rctx.decode_row);image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return failed?1:0;
        }
        if(layout_info) {
          double pw,ph;tirage_job_get_page_size(job,&pw,&ph);
          printf("{\"page_width_pt\":%.12g,\"page_height_pt\":%.12g,\"bounds\":[%.12g,%.12g,%.12g,%.12g],\"left_pt\":%.12g,\"top_pt\":%.12g,\"width_pt\":%.12g,\"height_pt\":%.12g,\"rotation\":%d,\"source_width\":%d,\"source_height\":%d,\"original_width\":%d,\"original_height\":%d,\"crop_x\":%d,\"crop_y\":%d}\n",pw,ph,l,t,r,b,placement.left,placement.top,placement.width,placement.height,placement.rotation,src.width,src.height,img.width,img.height,crop[0],crop[1]);
          free(rctx.decode_row);image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 0;
        }
        const int quarter_turn=placement.rotation%180!=0;
        if(quarter_turn||flip_y) {
          turned=tirage_rotation_create(&src,quarter_turn,flip_y,gui_cancel_requested,NULL,err,sizeof err);
          if(!turned) {
            const int cancelled=gui_cancel_requested(NULL);
            if(!cancelled)fprintf(stderr,"virage-print: %s\n",err);
            free(rctx.decode_row);image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);
            return cancelled?130:1;
          }
          oriented=tirage_rotation_source(turned);
        }
        wpt=placement.width;hpt=placement.height;
        tirage_job_set_placement(job,placement.left,placement.top,wpt,hpt);
        fprintf(stderr,"LAYOUT fit=%d rotation=%d source=%dx%d oriented=%dx%d bounds=%.6f,%.6f,%.6f,%.6f origin=%.6f,%.6f size=%.6f,%.6f rotation_buffer_bytes=%zu\n",
                fit_page,placement.rotation,img.width,img.height,oriented->width,oriented->height,
                l,t,r,b,placement.left,placement.top,wpt,hpt,tirage_rotation_buffer_bytes(turned));
        if(gui_cancel_requested(NULL)){tirage_rotation_free(turned);free(rctx.decode_row);image_close(&img);if(cs)tirage_curveset_free(cs);tirage_job_destroy(job);return 130;}
        tirage_job_set_cancel_callback(job,gui_cancel_requested,NULL);
        tirage_resampler_t *rs=NULL;
        const tirage_source_t *psrc=oriented;
        if(resample_method){
          int xd,yd;
          if(tirage_job_get_resolution(job,&xd,&yd)<0 || xd<=0 || yd<=0){
            snprintf(err,sizeof err,"Resampling requires a print resolution");
          }else{
            rs=tirage_resampler_create_for_print(oriented,wpt,hpt,xd,yd,filter,err,sizeof err);
          }
          if(!rs){
            fprintf(stderr,"virage-print: %s\n",err);
            tirage_rotation_free(turned);free(rctx.decode_row);image_close(&img);
            if(cs)tirage_curveset_free(cs);
            tirage_job_destroy(job);
            return 1;
          }
          psrc=tirage_resampler_source(rs);
          const char *axes[]={"none","x","y","xy"};
          fprintf(stderr,"RESAMPLE method=%s source=%dx%d output=%dx%d dpi=%dx%d lanczos_65=%s\n",
                  resample_method,oriented->width,oriented->height,psrc->width,psrc->height,xd,yd,
                  axes[tirage_resampler_lanczos65_axes(rs)]);
        }
        HANDLE direct_cancel_event=(host||usb)?cancel_event_handle:NULL;
        out=tirage_stream_open_named_cancelable(output,printer,host,usb,port,title?title:input,
                                               buffer_kib*1024,prefill,direct_cancel_event,err,sizeof err);
        if(!out) {
          fprintf(stderr,"virage-print: cannot open output: %s\n",err);
          tirage_resampler_free(rs);tirage_rotation_free(turned);free(rctx.decode_row);image_close(&img);
          if(cs)tirage_curveset_free(cs);
          tirage_job_destroy(job);
          return 1;
        }
        rctx.stream=out;
	fprintf(stderr, "virage-print: %s %dx%d %s, placed at (%.1f, %.1f) size %.1fx%.1f pt\n",
		input, img.width, img.height, img.channels == 3 ? "RGB" : "gray",
		placement.left,placement.top,wpt,hpt);
        for(int copy=0;copy<copies;copy++){
          rc=tirage_job_print(job,psrc,tirage_stream_write,out,err,sizeof err);
          if(rc!=0||tirage_stream_failed(out))break;
        }
        tirage_resampler_free(rs);
        {
          char transport_error[1024];
          if(tirage_stream_finish_error(out,rc>=0,transport_error,sizeof transport_error)<0) {
            if(transport_error[0])snprintf(err,sizeof err,"%s",transport_error);
            else if(rc>=0)snprintf(err,sizeof err,"Output stream was cancelled");
            rc=-1;
          }
        }
        tirage_rotation_free(turned);
        free(rctx.decode_row);image_close(&img);
        if(rc==1||(direct_cancel_event&&gui_cancel_requested(NULL))){
          fputs(direct_cancel_event?"CANCEL requested=1 direct_stream_closed=1\n":
                "CANCEL requested=1 page_stream_finished=1 (page termination transmitted according to feed policy; mechanical completion not confirmed)\n",stderr);
          if(cs)tirage_curveset_free(cs);
          tirage_job_destroy(job);return 130;
        }
	if (rc < 0)
	  {
	    fprintf(stderr, "virage-print: %s\n", err);
	    return 1;
	  }
	if (tirage_job_unmapped_pixels(job))
	  fprintf(stderr, "virage-print: warning: %lu chart pixels named an ink this printer does not have; nothing was printed there\n",
		  tirage_job_unmapped_pixels(job));
	if (tirage_job_nonneutral_pixels(job))
	  fprintf(stderr, "virage-print: warning: %lu non-neutral pixels in an RGB gray job\n",
		  tirage_job_nonneutral_pixels(job));
	if (dump)
	  {
	    FILE *fp = fopen(dump, "w");
	    if (fp)
	      {
		tirage_job_dump_luts(job, fp, 256);
		fclose(fp);
	      }
	  }
      }
    }
    if (cs)
      tirage_curveset_free(cs);
  }
  tirage_job_destroy(job);
  return 0;
}
