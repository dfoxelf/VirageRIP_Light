/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Original line/curve glyphs, 16 x 24 design units, rasterized at target DPI.
 * A bounded glyph cache holds masks, never a page. RGB selectors are handled
 * by the caller; this module returns coverage only. */
#include "testpattern-font.h"
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

static const char *paths[95]={
 ['!'-32]="M7,3 L7,14 M7,19 L7,20",
 ['"'-32]="M5,3 L5,8 M10,3 L10,8",
 ['#'-32]="M6,3 L4,20 M11,3 L9,20 M2,9 L13,9 M1,15 L12,15",
 ['$'-32]="M12,5 Q3,0 2,7 Q1,11 8,12 Q15,14 11,19 Q5,23 2,18 M7,0 L7,23",
 ['%'-32]="M2,20 L13,2 M4,2 Q0,2 1,6 Q1,10 5,8 Q8,4 4,2 M11,13 Q7,13 8,18 Q9,22 13,19 Q15,15 11,13",
 ['&'-32]="M13,20 L4,8 Q1,2 7,2 Q12,3 7,8 L3,12 Q0,17 4,20 Q10,23 13,12",
 ['\''-32]="M7,3 L6,8",
 ['('-32]="M10,1 Q2,11 10,23",
 [')'-32]="M4,1 Q12,11 4,23",
 ['*'-32]="M7,3 L7,13 M2,6 L12,11 M2,11 L12,6",
 ['+'-32]="M7,6 L7,18 M1,12 L13,12",
 [','-32]="M8,19 L6,23",
 ['-'-32]="M2,12 L12,12",
 ['.'-32]="M7,20 L7,20",
 ['/'-32]="M2,22 L12,1",
 ['0'-32]="M7,2 Q2,2 2,11 Q2,20 7,20 Q12,20 12,11 Q12,2 7,2 M4,16 L10,6",
 ['1'-32]="M3,6 L7,2 L7,20 M3,20 L12,20",
 ['2'-32]="M2,6 Q4,0 10,3 Q15,6 10,11 L2,20 L13,20",
 ['3'-32]="M2,4 Q13,0 12,7 Q12,11 6,11 Q14,11 12,17 Q9,23 2,18",
 ['4'-32]="M10,20 L10,2 L1,15 L14,15",
 ['5'-32]="M12,2 L3,2 L2,10 Q12,7 12,15 Q12,23 2,18",
 ['6'-32]="M11,3 Q2,0 2,13 Q1,22 9,20 Q16,15 10,10 Q6,7 2,12",
 ['7'-32]="M2,2 L13,2 L5,20",
 ['8'-32]="M7,2 Q0,2 3,8 Q5,11 10,11 Q15,15 11,19 Q7,23 3,19 Q-1,15 3,12 L10,8 Q15,3 7,2",
 ['9'-32]="M3,19 Q12,22 12,9 Q13,0 5,2 Q-1,7 4,12 Q8,15 12,10",
 [':'-32]="M7,8 L7,8 M7,19 L7,19",
 [';'-32]="M7,8 L7,8 M8,19 L6,23",
 ['<'-32]="M12,5 L2,12 L12,19",
 ['='-32]="M2,9 L12,9 M2,15 L12,15",
 ['>'-32]="M2,5 L12,12 L2,19",
 ['?'-32]="M2,6 Q4,0 10,3 Q15,6 9,11 Q7,12 7,15 M7,20 L7,20",
 ['@'-32]="M11,15 L11,7 Q4,3 3,12 Q3,20 10,14 Q11,20 14,14 Q18,2 7,2 Q-2,2 0,16 Q2,24 13,20",
 ['A'-32]="M1,20 L7,2 L13,20 M3,14 L11,14",
 ['B'-32]="M2,20 L2,2 L7,2 Q14,2 12,7 Q12,11 3,11 L8,11 Q15,11 12,17 Q11,20 2,20",
 ['C'-32]="M13,5 Q7,-1 3,5 Q0,11 3,18 Q8,23 13,17",
 ['D'-32]="M2,2 L2,20 L6,20 Q14,20 13,11 Q14,2 6,2 L2,2",
 ['E'-32]="M13,2 L2,2 L2,20 L13,20 M2,11 L11,11",
 ['F'-32]="M2,20 L2,2 L13,2 M2,10 L11,10",
 ['G'-32]="M13,5 Q7,-1 3,5 Q0,12 3,18 Q8,23 13,18 L13,12 L8,12",
 ['H'-32]="M2,2 L2,20 M12,2 L12,20 M2,11 L12,11",
 ['I'-32]="M3,2 L11,2 M7,2 L7,20 M3,20 L11,20",
 ['J'-32]="M3,2 L12,2 L12,15 Q12,24 3,19 L2,16",
 ['K'-32]="M2,2 L2,20 M13,2 L2,13 M6,9 L13,20",
 ['L'-32]="M2,2 L2,20 L13,20",
 ['M'-32]="M1,20 L1,2 L7,13 L13,2 L13,20",
 ['N'-32]="M2,20 L2,2 L12,20 L12,2",
 ['O'-32]="M7,2 Q2,2 2,11 Q2,20 7,20 Q12,20 12,11 Q12,2 7,2",
 ['P'-32]="M2,20 L2,2 L7,2 Q14,2 12,8 Q11,12 2,11",
 ['Q'-32]="M7,2 Q2,2 2,11 Q2,20 7,20 Q12,20 12,11 Q12,2 7,2 M8,16 L14,22",
 ['R'-32]="M2,20 L2,2 L7,2 Q14,2 12,8 Q11,12 2,11 M7,11 L13,20",
 ['S'-32]="M12,5 Q7,0 3,4 Q-1,9 7,11 Q15,13 11,18 Q6,23 2,17",
 ['T'-32]="M1,2 L13,2 M7,2 L7,20",
 ['U'-32]="M2,2 L2,15 Q2,20 7,20 Q12,20 12,15 L12,2",
 ['V'-32]="M1,2 L7,20 L13,2",
 ['W'-32]="M0,2 L3,20 L7,10 L11,20 L14,2",
 ['X'-32]="M2,2 L12,20 M12,2 L2,20",
 ['Y'-32]="M1,2 L7,11 L13,2 M7,11 L7,20",
 ['Z'-32]="M2,2 L12,2 L2,20 L13,20",
 ['['-32]="M10,1 L4,1 L4,23 L10,23",
 ['\\'-32]="M2,1 L12,22",
 [']'-32]="M4,1 L10,1 L10,23 L4,23",
 ['^'-32]="M2,10 L7,3 L12,10",
 ['_'-32]="M1,22 L14,22",
 ['`'-32]="M6,2 L8,6",
 ['a'-32]="M12,10 Q3,5 2,14 Q1,23 11,18 M12,9 L12,20",
 ['b'-32]="M2,2 L2,20 M2,11 Q12,4 12,14 Q12,24 2,18",
 ['c'-32]="M12,11 Q4,5 2,13 Q1,23 12,18",
 ['d'-32]="M12,2 L12,20 M12,11 Q2,4 2,14 Q2,24 12,18",
 ['e'-32]="M2,14 L12,14 Q12,5 5,9 Q-1,12 3,19 Q7,23 12,18",
 ['f'-32]="M5,20 L5,7 Q5,0 12,3 M2,10 L11,10",
 ['g'-32]="M12,9 L12,19 Q12,25 3,22 M12,11 Q2,4 2,13 Q2,22 12,17",
 ['h'-32]="M2,2 L2,20 M2,12 Q11,4 12,12 L12,20",
 ['i'-32]="M7,4 L7,4 M7,10 L7,20",
 ['j'-32]="M9,4 L9,4 M9,10 L9,19 Q9,25 3,22",
 ['k'-32]="M2,2 L2,20 M12,9 L2,17 M6,14 L12,20",
 ['l'-32]="M6,2 L6,17 Q6,21 11,20",
 ['m'-32]="M1,9 L1,20 M1,12 Q7,5 7,12 L7,20 M7,12 Q13,5 13,12 L13,20",
 ['n'-32]="M2,9 L2,20 M2,12 Q11,4 12,12 L12,20",
 ['o'-32]="M7,9 Q2,9 2,14 Q2,20 7,20 Q12,20 12,14 Q12,9 7,9",
 ['p'-32]="M2,9 L2,23 M2,11 Q12,4 12,14 Q12,23 2,18",
 ['q'-32]="M12,9 L12,23 M12,11 Q2,4 2,14 Q2,23 12,18",
 ['r'-32]="M3,9 L3,20 M3,12 Q8,7 12,10",
 ['s'-32]="M12,10 Q4,6 3,11 Q2,14 8,15 Q14,17 10,20 Q5,22 2,18",
 ['t'-32]="M6,4 L6,16 Q6,22 12,19 M2,10 L12,10",
 ['u'-32]="M2,9 L2,16 Q2,24 12,17 M12,9 L12,20",
 ['v'-32]="M2,9 L7,20 L12,9",
 ['w'-32]="M0,9 L3,20 L7,13 L11,20 L14,9",
 ['x'-32]="M2,9 L12,20 M12,9 L2,20",
 ['y'-32]="M2,9 L7,19 M12,9 L6,21 Q5,24 2,22",
 ['z'-32]="M2,9 L12,9 L2,20 L12,20",
 ['{'-32]="M11,1 Q5,1 6,8 Q7,11 2,12 Q7,13 6,16 Q5,23 11,23",
 ['|'-32]="M7,1 L7,23",
 ['}'-32]="M3,1 Q9,1 8,8 Q7,11 12,12 Q7,13 8,16 Q9,23 3,23",
 ['~'-32]="M1,13 Q4,7 7,12 Q10,17 14,11",
};
typedef struct {double x0,y0,x1,y1;} Segment;
typedef struct {int count;Segment edges[100];} Outline;
static Outline outlines[95];static int prepared;
typedef struct {int height;uint16_t *mask[95];} SizeCache;
static SizeCache caches[4];static size_t cache_bytes;
#define CACHE_LIMIT (8u*1024u*1024u)
static double number(const char **p){while(**p==' '||**p==',')(*p)++;int sign=1;if(**p=='-'){sign=-1;(*p)++;}int n=0;while(isdigit((unsigned char)**p)){n=n*10+*(*p)++-'0';}return sign*n;}
static void edge(Outline *o,double x0,double y0,double x1,double y1){if(o->count<100)o->edges[o->count++]=(Segment){x0,y0,x1,y1};}
static void prepare(void){
 if(prepared)return;
 for(int i=0;i<95;i++){
  const char *p=paths[i];double x=0,y=0;
  while(p&&*p){while(*p==' ')p++;if(!*p)break;char op=*p++;double a=number(&p),b=number(&p);
   if(op=='M'){x=a;y=b;}else if(op=='L'){edge(&outlines[i],x,y,a,b);x=a;y=b;}
   else if(op=='Q'){double c=number(&p),d=number(&p),px=x,py=y;
    for(int k=1;k<=12;k++){double t=k/12.0,s=1-t,nx=s*s*x+2*s*t*a+t*t*c,ny=s*s*y+2*s*t*b+t*t*d;edge(&outlines[i],px,py,nx,ny);px=nx;py=ny;}x=c;y=d;
   }
  }
 }
 prepared=1;
}
static double coverage(int index,double gx,double gy,int height){
 Outline *o=&outlines[index];double distance=1e30;
 for(int i=0;i<o->count;i++){
  Segment *e=&o->edges[i];double dx=e->x1-e->x0,dy=e->y1-e->y0,den=dx*dx+dy*dy,t=den?((gx-e->x0)*dx+(gy-e->y0)*dy)/den:0;
  if(t<0)t=0;if(t>1)t=1;double x=gx-e->x0-t*dx,y=gy-e->y0-t*dy,d=x*x+y*y;if(d<distance)distance=d;
 }
 double alpha=0.5+(0.8-sqrt(distance))*height/24.0;
 return alpha<0?0:alpha>1?1:alpha;
}
int tp_font_valid(const char *s){for(const unsigned char *p=(const unsigned char *)s;*p;p++)if(*p<32||*p>126)return 0;return 1;}
double tp_font_height(double points){return points*25.4/72.0;}
double tp_font_width(const char *s,double points){return strlen(s)*tp_font_height(points)*(16.0/24.0);}
double tp_font_coverage(const char *s,double points,int dpi,double x_mm,double y_mm){
 prepare();double h=tp_font_height(points),advance=h*16/24;
 if(x_mm<0||y_mm<0||y_mm>=h)return 0;size_t index=(size_t)(x_mm/advance);if(index>=strlen(s))return 0;
 int ch=(unsigned char)s[index]-32;if(ch<0||ch>=95||!outlines[ch].count)return 0;
 int height=(int)ceil(points*dpi/72.0),width=(int)ceil(height*16/24.0);
 double lx=x_mm-index*advance;int px=(int)floor(lx/advance*width),py=(int)floor(y_mm/h*height);
 if(px<0||px>=width||py<0||py>=height)return 0;
 SizeCache *slot=NULL;
 for(int i=0;i<4;i++)if(caches[i].height==height){slot=&caches[i];break;}
 if(!slot)for(int i=0;i<4;i++)if(!caches[i].height){slot=&caches[i];slot->height=height;break;}
 size_t size=(size_t)width*height*sizeof(uint16_t);
 if(slot&&!slot->mask[ch]&&size<=CACHE_LIMIT-cache_bytes){
  uint16_t *mask=malloc(size);
  if(mask){for(int y=0;y<height;y++)for(int x=0;x<width;x++)mask[y*width+x]=(uint16_t)floor(coverage(ch,(x+.5)*16/width,(y+.5)*24/height,height)*65535+.5);slot->mask[ch]=mask;cache_bytes+=size;}
 }
 if(slot&&slot->mask[ch])return slot->mask[ch][py*width+px]/65535.0;
 return coverage(ch,(px+.5)*16/width,(py+.5)*24/height,height);
}
size_t tp_font_cache_bytes(void){return cache_bytes;}
void tp_font_clear(void){for(int i=0;i<4;i++){for(int c=0;c<95;c++)free(caches[i].mask[c]);memset(&caches[i],0,sizeof caches[i]);}cache_bytes=0;}
