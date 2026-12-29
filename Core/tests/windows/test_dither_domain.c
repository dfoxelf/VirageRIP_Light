/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#include <tirage/tirage.h>
#include <gutenprint/dither.h>
#include <stdint.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);exit(1);}}while(0)
typedef struct {uint64_t hash;int encoded,channels,normalized;} fixture;
static int row(void *context,int y,unsigned char *out,size_t bytes) {
  fixture *f=context;
  if(f->encoded){unsigned short *p=(unsigned short *)out;for(size_t i=0;i<bytes/2;i++)p[i]=32767;}
  else for(size_t i=0;i<bytes;i++)out[i]=(unsigned char)((i*4+y*3)%256);
  return 0;
}
static void sink(void *context,const char *data,size_t bytes) {
  fixture *f=context;for(size_t i=0;i<bytes;i++){f->hash^=(unsigned char)data[i];f->hash*=UINT64_C(1099511628211);}
}
static void log_line(void *context,const char *message) {
  fixture *f=context;if(strstr(message,"conversion=drop-volume-and-coverage"))f->normalized++;
}
static uint64_t run(const char *algorithm,int encoded,const char *resolution) {
  fixture f={UINT64_C(14695981039346656037),encoded,0,0};char error[512]="";
  tirage_job_t *job=tirage_job_create("escp2-p600",error,sizeof error);CHECK(job);
  CHECK(tirage_job_set_option(job,"Resolution",resolution,error,sizeof error)==0);
  CHECK(tirage_job_set_option(job,"DitherAlgorithm",algorithm,error,sizeof error)==0);
  CHECK(tirage_job_set_option(job,"InputSlot","Standard",error,sizeof error)==0);
  CHECK(tirage_job_set_page(job,"A6",0,0,error,sizeof error)==0);
  if(!encoded)CHECK(tirage_job_set_calibration_slot(job,"K",error,sizeof error)==0);
  f.channels=tirage_job_head(job)->channels;
  tirage_job_set_log(job,log_line,&f);
  double left, top;
  tirage_job_get_imageable_area(job,&left,NULL,NULL,&top);
  tirage_job_set_placement(job,left,top,12.8,12.8);
  tirage_source_t source={0};source.width=64;source.height=64;source.channels=f.channels;
  source.type=encoded?TIRAGE_SRC_RAW16:TIRAGE_SRC_GRAY8;source.get_row=row;source.ctx=&f;
  int result=tirage_job_print(job,&source,sink,&f,error,sizeof error);
  if(result)fprintf(stderr,"%s\n",error);CHECK(result==0);
  CHECK(stp_get_boolean_parameter(tirage_job_vars(job),"RawTonalInput")==!encoded);
  CHECK(f.normalized==2*(!encoded&&(!strcmp(algorithm,"Segmented")||!strcmp(algorithm,"SegmentedNew"))));
  tirage_job_destroy(job);return f.hash;
}
static int image_width(stp_image_t *image){(void)image;return 256;}
static void check_volume(const char *algorithm,unsigned short demand) {
  stp_vars_t *v=stp_vars_create();stp_image_t image={0};image.width=image_width;
  stp_set_string_parameter(v,"ColorCorrection","Raw");stp_set_string_parameter(v,"DitherAlgorithm",algorithm);
  stp_set_boolean_parameter(v,"RawTonalInput",1);
  stp_dither_init(v,&image,256,720,720);
  const unsigned matrix[]={0,2,3,1};
  stp_dither_set_iterated_matrix(v,2,4,matrix,0,0,0);
  unsigned char output[64]={0};unsigned short input[256];
  const double volumes[]={0.125,0.375,1.0};unsigned counts[4]={0};
  stp_dither_add_channel(v,output,0,0);stp_dither_set_inks_simple(v,0,3,volumes,1,1);
  for(int x=0;x<256;x++)input[x]=demand;
  for(int y=0;y<256;y++) {
    stp_dither_internal(v,y,input,0,0,NULL);
    for(int x=0;x<256;x++) {
      unsigned mask=128u>>(x%8);
      int code=!!(output[x/8]&mask)+2*!!(output[32+x/8]&mask);
      counts[code]++;
    }
  }
  double actual=(counts[1]*volumes[0]+counts[2]*volumes[1]+counts[3]*volumes[2])/65536.0;
  double target=demand/65535.0;
  if(fabs(actual-target)>0.006)fprintf(stderr,"%s demand=%u target=%.6f actual=%.6f counts=%u,%u,%u,%u\n",algorithm,demand,target,actual,counts[0],counts[1],counts[2],counts[3]);
  CHECK(fabs(actual-target)<=0.006);
  /* Above the first drop Segmented selects one physical size, rather than
     calling Ordered to mix adjacent sizes. This detects a hidden alias. */
  if(demand>8191&&demand<=24575)CHECK(counts[1]==0&&counts[3]==0&&counts[2]>0);
  if(demand>24575)CHECK(counts[1]==0&&counts[2]==0&&counts[3]>0);
  if(!demand)CHECK(counts[0]==65536);
  stp_vars_destroy(v);
}

/* In the XP-750 shadow midpoint, the original EvenTone modes alternated
   codes 2 and 3 in a checkerboard throughout the interior of a flat patch. */
static void check_even_tone_pattern(const char *algorithm, unsigned short demand)
{
  enum { width = 256, first = 24, last = 232 };
  stp_vars_t *v = stp_vars_create();
  stp_image_t image = {0};
  unsigned char bits[width / 4], rows[3][width] = {{0}};
  unsigned short input[width];
  const double volumes[] = {0.5, 0.6, 1.0};
  unsigned large = 0, repeats_x = 0, repeats_y = 0, samples = 0;
  const int midpoint = demand == 52428;

  image.width = image_width;
  stp_set_string_parameter(v, "ColorCorrection", "Raw");
  stp_set_string_parameter(v, "DitherAlgorithm", algorithm);
  stp_set_boolean_parameter(v, "RawTonalInput", 1);
  stp_dither_init(v, &image, width, 1440, 1440);
  stp_dither_add_channel(v, bits, 0, 0);
  stp_dither_set_inks_simple(v, 0, 3, volumes, 1, 1);
  for (int x = 0; x < width; x++)
    input[x] = demand;

  for (int y = 0; y < last; y++)
    {
      unsigned char *current = rows[y % 3];
      const unsigned char *previous = rows[(y + 1) % 3];
      memset(bits, 0, sizeof bits);
      stp_dither_internal(v, y, input, 0, 0, NULL);
      for (int x = 0; x < width; x++)
        {
          const unsigned mask = 128u >> (x % 8);
          const int code = !!(bits[x / 8] & mask) + 2 * !!(bits[width / 8 + x / 8] & mask);
          current[x] = (unsigned char) code;
          if (!midpoint)
            CHECK(code == (demand == 0 ? 0 : 3));
          else if (y >= first && x >= first && x < last)
            {
              CHECK(code == 2 || code == 3);
              large += code == 3;
              repeats_x += code == current[x - 2];
              repeats_y += code == previous[x];
              samples++;
            }
        }
    }

  if (midpoint)
    {
      CHECK(samples > 0);
      CHECK(48 * samples < 100 * large && 100 * large < 52 * samples);
      CHECK(4 * repeats_x < 3 * samples);
      CHECK(4 * repeats_y < 3 * samples);
    }
  stp_vars_destroy(v);
}

int main(void) {
  CHECK(tirage_init(NULL)==0);
  const char *even_tone_modes[] = {"EvenTone", "HybridEvenTone"};
  for (size_t i = 0; i < sizeof even_tone_modes / sizeof even_tone_modes[0]; i++)
    {
      check_even_tone_pattern(even_tone_modes[i], 0);
      check_even_tone_pattern(even_tone_modes[i], 52428);
      check_even_tone_pattern(even_tone_modes[i], 65535);
    }
  const char *modes[]={"720sw","1440x720sw","2880x1440sw"};int distinct=0;
  for(size_t i=0;i<3;i++) {
    distinct+=run("Segmented",0,modes[i])!=run("Ordered",0,modes[i]);
    distinct+=run("SegmentedNew",0,modes[i])!=run("OrderedNew",0,modes[i]);
  }
  CHECK(distinct>0);
  CHECK(run("Segmented",1,"720sw")!=run("Ordered",1,"720sw"));
  CHECK(run("SegmentedNew",1,"720sw")!=run("OrderedNew",1,"720sw"));
  const unsigned short tones[]={0,1,100,4096,8191,8192,8193,12000,16383,16384,24575,24576,32768,49152,65535};
  for(size_t i=0;i<sizeof tones/sizeof tones[0];i++) {
    check_volume("Segmented",tones[i]);check_volume("SegmentedNew",tones[i]);
  }
  puts("Segmented: volume conservation across code boundaries, real drop selection, three resolutions, encoded RAW16 preserved");return 0;
}
