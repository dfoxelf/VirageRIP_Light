/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#include <tirage/tirage.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);exit(1);}}while(0)
typedef struct {int rows,stop_after,fail_after,ejects,resets;size_t bytes;} fixture;
static int cancelled(void *context) {
  fixture *f=context;return f->stop_after>=0&&f->rows>=f->stop_after;
}
static int source_row(void *context,int row,unsigned char *out,size_t bytes) {
  fixture *f=context;(void)row;
  CHECK(!cancelled(f));
  if(f->fail_after>=0&&f->rows>=f->fail_after)return -1;
  f->rows++;memset(out,0,bytes);return 0;
}
static void sink(void *context,const char *data,size_t bytes) {
  fixture *f=context;f->bytes+=bytes;
  /* Command writes are separate from compressed raster payload writes. */
  if(bytes==1&&data[0]=='\f')f->ejects++;
  if(bytes==2&&data[0]=='\033'&&data[1]=='@')f->resets++;
}
static void run(int stop_after,int fail_after) {
  fixture f={0};f.stop_after=stop_after;f.fail_after=fail_after;
  char error[512]="";tirage_job_t *job=tirage_job_create("escp2-p600",error,sizeof error);CHECK(job);
  CHECK(tirage_job_set_option(job,"Resolution","720sw",error,sizeof error)==0);
  CHECK(tirage_job_set_option(job,"InputSlot","Standard",error,sizeof error)==0);
  CHECK(tirage_job_set_page(job,"A6",0,0,error,sizeof error)==0);
  CHECK(tirage_job_set_calibration_slot(job,"K",error,sizeof error)==0);
  double left, top;
  tirage_job_get_imageable_area(job,&left,NULL,NULL,&top);
  tirage_job_set_placement(job,left,top,6.4,25.6);
  tirage_job_set_cancel_callback(job,cancelled,&f);
  tirage_source_t src={0};src.width=64;src.height=256;src.type=TIRAGE_SRC_GRAY8;src.get_row=source_row;src.ctx=&f;
  int result=tirage_job_print(job,&src,sink,&f,error,sizeof error);
  if(stop_after>=0){CHECK(result==1);CHECK(f.rows==stop_after);}
  else if(fail_after>=0){CHECK(result<0);CHECK(strstr(error,"source row read failed"));}
  else CHECK(result==0);
  CHECK(f.ejects==1);CHECK(f.resets>=2);CHECK(f.bytes>0);
  tirage_job_destroy(job);
}
int main(void) {
  CHECK(tirage_init(NULL)==0);
  run(0,-1);run(8,-1);run(-1,-1);run(-1,8);
  puts("Cooperative cancel: source stops, page ejects, errors stay errors");return 0;
}
