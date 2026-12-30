/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */
#include "page_layout.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);exit(1);}}while(0)
#define NEAR(a,b) CHECK(fabs((a)-(b))<1e-7)
typedef struct {int width,height,channels,depth,fail_row,calls;} pattern;
static unsigned sample(int x,int y,int c,int depth){return (unsigned)(x*31+y*101+c*7919)&(depth==16?65535:255);}
static int pattern_row(void *ctx,int row,unsigned char *out,size_t bytes){
 pattern *p=ctx;p->calls++;
 if(row==p->fail_row||row<0||row>=p->height||bytes!=(size_t)p->width*p->channels*(p->depth/8))return -1;
 for(int x=0;x<p->width;x++)for(int c=0;c<p->channels;c++){
  unsigned v=sample(x,row,c,p->depth);size_t i=(size_t)x*p->channels+c;
  if(p->depth==16)((uint16_t*)out)[i]=(uint16_t)v;else out[i]=(unsigned char)v;
 }
 return 0;
}
static int cancel_rotation(void *ctx){
 return ((pattern *)ctx)->calls>=5;
}
static void pixels(int width,int height,int channels,int depth,int mirror_y){
 pattern p={width,height,channels,depth,-1,0};char error[256];
 tirage_source_t src={0};src.width=p.width;src.height=p.height;src.ctx=&p;src.get_row=pattern_row;
 src.type=channels==3?(depth==16?TIRAGE_SRC_RGB16:TIRAGE_SRC_RGB8):(depth==16?TIRAGE_SRC_GRAY16:TIRAGE_SRC_GRAY8);
 tirage_rotation *rot=tirage_rotation_create(&src,1,mirror_y,NULL,NULL,error,sizeof error);CHECK(rot);
 const tirage_source_t *r=tirage_rotation_source(rot);CHECK(r->width==height&&r->height==width&&r->type==src.type);
 size_t bytes=tirage_source_row_bytes(r);unsigned char *out=malloc(bytes);CHECK(out);
 int order[]={0,1,255,256,257,r->height-1,r->height,-1,0,r->height/2};
 for(unsigned k=0;k<sizeof order/sizeof *order;k++){
  int y=order[k];int rc=r->get_row(r->ctx,y,out,bytes);
  if(y<0||y>=r->height){CHECK(rc<0);continue;}CHECK(rc==0);
  for(int x=0;x<r->width;x++)for(int c=0;c<channels;c++){
   unsigned expected=sample(p.width-1-y,mirror_y?p.height-1-x:x,c,depth);size_t i=(size_t)x*channels+c;
   CHECK((depth==16?((uint16_t*)out)[i]:out[i])==expected);
  }
 }
 CHECK(p.calls==height);
 CHECK(tirage_rotation_buffer_bytes(rot)<=16u*1024u*1024u);
 free(out);tirage_rotation_free(rot);
 p.fail_row=10;p.calls=0;
 CHECK(!tirage_rotation_create(&src,1,0,NULL,NULL,error,sizeof error));CHECK(p.calls==11);
 p.fail_row=-1;p.calls=0;
 CHECK(!tirage_rotation_create(&src,1,0,cancel_rotation,&p,error,sizeof error));CHECK(p.calls==5);
}
int main(void){
 tirage_placement p;char err[256];
 CHECK(!tirage_plan_placement(3508,2480,360,360,1,-1,-1,-1,9,288,420,0,0,&p,err,sizeof err));
 CHECK(p.rotation==90);NEAR(p.left,9);NEAR(p.width,279);NEAR(p.height,394.65);NEAR(p.top,12.675);
 CHECK(!tirage_plan_placement(2480,3508,360,360,1,-1,-1,-1,9,288,420,0,0,&p,err,sizeof err));CHECK(p.rotation==0);
 CHECK(!tirage_plan_placement(100,100,360,360,1,-1,-1,-1,9,288,420,0,0,&p,err,sizeof err));CHECK(p.rotation==0);
 NEAR(p.width,279);NEAR(p.height,279);NEAR(p.top,70.5);
 CHECK(!tirage_plan_placement(3508,2480,360,360,1,0,20,30,9,288,420,0,0,&p,err,sizeof err));
 CHECK(p.rotation==0);NEAR(p.left,20);NEAR(p.top,30);NEAR(p.width,268);
 CHECK(tirage_plan_placement(3508,2480,360,360,0,0,-1,-1,9,288,420,0,0,&p,err,sizeof err)<0);
 CHECK(tirage_plan_placement(100,100,360,360,0,-1,-1,-1,9,288,420,0,0,&p,err,sizeof err)<0);
 CHECK(tirage_plan_placement(100,100,0,0,1,-1,-1,-1,9,288,420,0,0,&p,err,sizeof err)<0);
 CHECK(tirage_plan_placement(100,100,NAN,NAN,1,-1,-1,-1,9,288,420,0,0,&p,err,sizeof err)<0);
 CHECK(tirage_plan_placement(100,100,360,360,1,-1,300,-1,9,288,420,0,0,&p,err,sizeof err)<0);
 CHECK(!tirage_plan_placement(100,50,360,360,0,90,-1,-1,9,288,420,0,0,&p,err,sizeof err));
 NEAR(p.width,10);NEAR(p.height,20);NEAR(p.left,9);NEAR(p.top,0);
 {
  int crop[4];
  CHECK(!tirage_plan_placement(100,80,72,72,0,90,-10,5,0,60,55,0,1,&p,err,sizeof err));
  CHECK(p.left==-10&&p.top==5&&p.width==80&&p.height==100&&p.rotation==90);
  CHECK(!tirage_clip_placement(&p,100,80,1,0,0,60,55,0,crop));
  CHECK(crop[0]==0&&crop[1]==10&&crop[2]==50&&crop[3]==60);
  CHECK(p.left==0&&p.top==5&&p.width==60&&p.height==50);
  CHECK(!tirage_plan_placement(100,80,72,72,0,0,300,400,0,60,55,0,1,&p,err,sizeof err));
  CHECK(tirage_clip_placement(&p,100,80,0,0,0,60,55,0,crop)<0);
 }

 for(int c=1;c<=3;c+=2)for(int depth=8;depth<=16;depth+=8){
  pixels(519,37,c,depth,0);
  pixels(519,37,c,depth,1);
 }
 /* RGB16 exceeds the in-memory band limit, with partial stripes and bands. */
 pixels(2061,809,3,16,0);
 pixels(2061,809,3,16,1);
 puts("Page fitting, centering, bounds, auto-rotation and lossless band rotation: OK");return 0;
}
