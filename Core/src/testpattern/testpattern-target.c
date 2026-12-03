/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Portable scene/row renderer. The RGB channels R/B are exact ink selectors;
 * only G encodes coverage. No font files, system font API or page raster. */
#include "testpattern-target.h"
#include "testpattern-font.h"
#include <tiffio.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <math.h>
#include <limits.h>
#include <time.h>
#ifdef _WIN32
#include <windows.h>
#endif

typedef struct {
 char type[32],title[128],printer[128],date[32],note[256];
 int enabled,dpi,channels,steps,sep,nums,labels,inverse,columns,header,crop,page_set;
 double patch,page_width,page_height,margin,channel_gap,patch_width,patch_height,gap,row_gap,font;
} Options;
typedef struct {double x,y,w,h,a,b;int kind,channel;char text[256];} Shape;
static Options opt;
static Shape shapes[2048];static int count;
static char error_text[256];
static int layout_columns,layout_rows;
static double patch_x,patch_y,patch_w,patch_h,row_pitch;
static int fail(const char *s){if(!error_text[0])snprintf(error_text,sizeof error_text,"%s",s);return -1;}
const char *tp_target_error(void){return error_text[0]?error_text:"Invalid target command";}
int tp_target_enabled(void){return opt.enabled;}
void tp_target_reset(void){
 tp_font_clear();memset(&opt,0,sizeof opt);count=0;error_text[0]=0;
 opt.dpi=360;opt.channels=8;opt.steps=51;opt.sep=opt.nums=opt.labels=opt.crop=1;
 opt.header=-1;opt.patch=10;opt.margin=2;opt.channel_gap=1.5;opt.patch_width=8;opt.patch_height=12;
 opt.gap=.5;opt.row_gap=2;opt.font=10;
 layout_columns=layout_rows=0;patch_x=patch_y=patch_w=patch_h=row_pitch=0;
 time_t now=time(NULL);struct tm *date=localtime(&now);if(date)strftime(opt.date,sizeof opt.date,"%Y-%m-%d",date);
}
int tp_target_select(const char *type){
 if(opt.enabled)return fail("Declare one target per job");
 if(strcmp(type,"calibration")&&strcmp(type,"linearization")&&strcmp(type,"test")&&strcmp(type,"custom_gray")&&strcmp(type,"custom_calibration"))return fail("Unknown target type");
 snprintf(opt.type,sizeof opt.type,"%s",type);opt.enabled=1;return 0;
}
static int custom(void){return !strcmp(opt.type,"custom_gray")||!strcmp(opt.type,"custom_calibration");}
static int valid_channel(int ch){return ch>=-1&&ch<opt.channels;}
static int dimension(double n,double lo,double hi){return isfinite(n)&&n>=lo&&n<=hi;}
int tp_target_option(const char *key,double value,double unit){
 if(!opt.enabled)return fail("Declare target before options");
 if(!isfinite(value))return fail("Target option must be finite");
 double *slot=NULL,min=0,max=100;
 if(!strcmp(key,"patch")){slot=&opt.patch;min=8;max=15;}
 else if(!strcmp(key,"margin")){slot=&opt.margin;max=25;}
 else if(!strcmp(key,"channel_gap")){slot=&opt.channel_gap;max=25;}
 else if(!strcmp(key,"patch_width")){slot=&opt.patch_width;min=4;max=25;}
 else if(!strcmp(key,"patch_height")){slot=&opt.patch_height;min=5;max=30;}
 else if(!strcmp(key,"gap")){slot=&opt.gap;min=.1;max=10;}
 else if(!strcmp(key,"row_gap")){slot=&opt.row_gap;max=25;}
 else if(!strcmp(key,"font_pt")){slot=&opt.font;min=6;max=14;unit=1;}
 if(slot){value*=unit;if(!dimension(value,min,max))return fail("Target length/font option is outside its range");*slot=value;return 0;}
 if(value!=floor(value)||value<INT_MIN||value>INT_MAX)return fail("Target option must be an integer");int n=(int)value;
 if(!strcmp(key,"dpi")){if(n!=360&&n!=720)return fail("DPI must be 360 or 720");opt.dpi=n;}
 else if(!strcmp(key,"channels")){if(n<1||n>10)return fail("Channels must be 1..10");opt.channels=n;}
 else if(!strcmp(key,"steps")){if(n!=21&&n!=51&&n!=101&&n!=128&&n!=256)return fail("Steps must be 21,51,101,128 or 256");opt.steps=n;}
 else if(!strcmp(key,"columns")){if(n<1||n>256)return fail("Columns must be 1..256");opt.columns=n;}
 else {
  if(n!=0&&n!=1)return fail("Switch must be 0 or 1");
  if(!strcmp(key,"separators"))opt.sep=n;else if(!strcmp(key,"numbers"))opt.nums=n;
  else if(!strcmp(key,"names"))opt.labels=n;else if(!strcmp(key,"inverse"))opt.inverse=n;
  else if(!strcmp(key,"header"))opt.header=n;else if(!strcmp(key,"crop"))opt.crop=n;
  else return fail("Unknown target option");
 }
 return 0;
}
int tp_target_info(const char *key,const char *value){
 if(!opt.enabled)return fail("Declare target before header information");
 if(!tp_font_valid(value))return fail("The embedded font supports Latin letters, numbers and ASCII punctuation; use Latin text");
 char *dest=NULL;size_t size=0;
 if(!strcmp(key,"title")){dest=opt.title;size=sizeof opt.title;}
 else if(!strcmp(key,"printer")){dest=opt.printer;size=sizeof opt.printer;}
 else if(!strcmp(key,"date")){dest=opt.date;size=sizeof opt.date;}
 else if(!strcmp(key,"note")){dest=opt.note;size=sizeof opt.note;}
 else return fail("Header field must be title, printer, date or note");
 if(strlen(value)>=size)return fail("Header field is too long");memcpy(dest,value,strlen(value)+1);return 0;
}
int tp_target_page(double w,double h,double unit){
 w*=unit;h*=unit;if(!opt.enabled||!dimension(w,1,5000)||!dimension(h,1,5000))return fail("Canvas dimensions must be 1..5000 mm");
 opt.page_width=w;opt.page_height=h;opt.page_set=1;return 0;
}
static void shape(double x,double y,double w,double h,int kind,int channel,double a,double b,const char *text){
 if(count>=2048){fail("Maximum 2048 shapes per target");return;}
 Shape *p=&shapes[count++];*p=(Shape){x,y,w,h,a,b,kind,channel,{0}};
 if(text)snprintf(p->text,sizeof p->text,"%s",text);
}
static void text(double x,double y,const char *value,int channel,double points){
 if(!value[0])return;
 shape(x,y,tp_font_width(value,points),tp_font_height(points),4,channel,points,0,value);
}
int tp_target_shape(int kind,int ch,double x,double y,double w,double h,double a,double b,double unit){
 if(!opt.enabled||!custom())return fail("Primitives require custom_gray or custom_calibration");
 if(!valid_channel(ch)||kind<0||kind>3||!isfinite(x)||!isfinite(y)||!isfinite(w)||!isfinite(h)||!isfinite(a)||!isfinite(b)||x<0||y<0||w<=0||h<=0)return fail("Invalid primitive geometry or channel");
 if(kind<3&&(!dimension(a,0,1)||!dimension(b,0,1)))return fail("Coverage must be 0..1");
 if(kind==3&&((a!=0&&a!=1)||(b!=0&&(b<2||b>1024||b!=floor(b)))))return fail("Radial black-center flag must be 0/1; rings 0 or 2..1024");
 shape(x*unit,y*unit,w*unit,h*unit,kind,ch,a,b,NULL);return error_text[0]?-1:0;
}
int tp_target_text(int ch,double x,double y,double points,const char *value,double unit){
 if(!opt.enabled||!custom()||!valid_channel(ch)||!isfinite(x)||!isfinite(y)||x<0||y<0||!dimension(points,3,72))return fail("Label requires valid coordinates/channel and 3..72 point size");
 if(!value[0]||strlen(value)>=256||!tp_font_valid(value))return fail("Labels require 1..255 printable ASCII characters; Cyrillic is not supported");
 text(x*unit,y*unit,value,ch,points);return error_text[0]?-1:0;
}
static const char *channel_names[]={"Black","Cyan","Magenta","Yellow","Light Cyan","Light Magenta","Light Black","Light Light Black","Ink 9","Ink 10"};
static void calibration(void){
 double sp=opt.sep?.42:0,label_h=opt.labels?tp_font_height(opt.font)+.5:0,num_h=opt.nums?tp_font_height(opt.font*.75)+.5:0;
 patch_x=sp;patch_y=label_h;patch_w=opt.patch_width;patch_h=opt.patch_height;
 row_pitch=label_h+patch_h+num_h+opt.channel_gap;layout_columns=21;layout_rows=opt.channels;
 for(int c=0;c<opt.channels;c++){
  double y=c*row_pitch+label_h;
  if(opt.labels){char line[64];snprintf(line,sizeof line,"Ink %d - %s",c+1,channel_names[c]);text(sp,c*row_pitch,line,c,opt.font);}
  if(opt.sep)shape(0,y,sp,patch_h,0,c,228.0/255,0,NULL);
  for(int p=0;p<21;p++){
   double x=sp+p*(patch_w+2*sp);shape(x,y,patch_w,patch_h,0,c,p/20.0,0,NULL);
   if(opt.sep){shape(x+patch_w,y,sp,patch_h,0,-1,0,0,NULL);shape(x+patch_w+sp,y,sp,patch_h,0,c,228.0/255,0,NULL);}
   if(opt.nums){char label[8];snprintf(label,sizeof label,"%d",p*5);double points=opt.font*.75;text(x+(patch_w-tp_font_width(label,points))/2,y+patch_h+.25,label,c,points);}
  }
 }
}
static void linearization(void){
 int columns=opt.columns?opt.columns:(opt.steps==21?21:opt.steps==51||opt.steps==101?17:16);if(columns>opt.steps)columns=opt.steps;
 int rows=(opt.steps+columns-1)/columns;double num_h=opt.nums?tp_font_height(opt.font*.8)+.5:0,label_w=opt.nums?tp_font_width("A",opt.font)+1:0;
 patch_x=label_w+1;patch_y=num_h;patch_w=patch_h=opt.patch;row_pitch=num_h+patch_h+opt.row_gap;layout_columns=columns;layout_rows=rows;
 for(int r=0;r<rows;r++){
  int n=opt.steps-r*columns;if(n>columns)n=columns;
  double y=r*row_pitch+num_h,end=patch_x+n*patch_w+(n-1)*opt.gap;
  shape(label_w,y,1,patch_h,0,-1,1,0,NULL);
  shape(end+opt.gap,y,1,patch_h,0,-1,1,0,NULL);
  if(opt.nums){char name[16];if(r<26)snprintf(name,sizeof name,"%c",'A'+r);else snprintf(name,sizeof name,"R%d",r+1);text(0,y+(patch_h-tp_font_height(opt.font))/2,name,-1,opt.font);}
  for(int c=0;c<n;c++){
   int i=r*columns+c;double ink=(double)i/(opt.steps-1);if(opt.inverse)ink=1-ink;
   double x=patch_x+c*(patch_w+opt.gap);shape(x,y,patch_w,patch_h,0,-1,ink,0,NULL);
   if(c<n-1){double next=(i+1.0)/(opt.steps-1);if(opt.inverse)next=1-next;shape(x+patch_w,y,opt.gap,patch_h,0,-1,(ink+next)/2<=75.0/255?195.0/255:0,0,NULL);}
   if(opt.nums){char label[8];snprintf(label,sizeof label,"%d",c+1);double points=opt.font*.8;text(x+(patch_w-tp_font_width(label,points))/2,r*row_pitch,label,-1,points);}
  }
 }
}
static void tonal_test(void){
 char label[32];
 shape(0,0,186,14,1,-1,1,0,NULL);shape(0,18,186,14,2,-1,0,1,NULL);
 shape(6,40,72,72,3,-1,1,0,NULL);shape(108,40,72,72,3,-1,1,21,NULL);
 shape(6,119,72,72,3,-1,0,0,NULL);shape(108,119,72,72,3,-1,0,21,NULL);
 text(8,114,"Continuous",-1,opt.font*.8);text(111,114,"21 rings",-1,opt.font*.8);
 for(int j=0;j<21;j++)shape(j*186.0/21,205,186.0/21,12,0,-1,1-j/20.0,0,NULL);
 shape(0,224,186,12,1,-1,1,0,NULL);
 for(int j=0;j<51;j++)shape(j*186.0/51,243,186.0/51,12,0,-1,1-j/50.0,0,NULL);
 for(int j=0;j<=10;j++){snprintf(label,sizeof label,"%d",10-j);text(j*18.3,218,label,-1,opt.font*.75);text(j*18.3,256,label,-1,opt.font*.75);}
}
static void bounds(double *left,double *top,double *right,double *bottom){
 *left=*top=1e30;*right=*bottom=-1e30;
 for(int i=0;i<count;i++){Shape *p=&shapes[i];if(p->x<*left)*left=p->x;if(p->y<*top)*top=p->y;if(p->x+p->w>*right)*right=p->x+p->w;if(p->y+p->h>*bottom)*bottom=p->y+p->h;}
}
static double header_line(double x,double y,double width,const char *value,double points){
 int length=(int)strlen(value),capacity=(int)floor(width/tp_font_width("M",points));if(capacity<10)capacity=10;
 const char *p=value;
 while(length>0){int n=length<capacity?length:capacity;if(n<length){int split=n;while(split>0&&p[split]!=' ')split--;if(split>0)n=split;}
  char line[256];if(n>255)n=255;memcpy(line,p,n);line[n]=0;text(x,y,line,-1,points);y+=tp_font_height(points)+.5;p+=n;length-=n;while(length>0&&*p==' '){p++;length--;}
 }
 return y;
}
static void add_header(void){
 if(!(opt.header<0?!custom():opt.header))return;
 double l,t,r,b;bounds(&l,&t,&r,&b);double width=fmax(r-l,55),y=t;int body_count=count;
 char line[512];const char *title=opt.title[0]?opt.title:!strcmp(opt.type,"calibration")?"Ink Separation":!strcmp(opt.type,"linearization")?"Linearization":!strcmp(opt.type,"test")?"Tonal Test":"Custom Target";
 snprintf(line,sizeof line,"VirageRIP Light - %s",title);y=header_line(l,y,width,line,opt.font*1.1);
 if(opt.printer[0]||opt.date[0]){snprintf(line,sizeof line,"%s%s%s",opt.printer,opt.printer[0]&&opt.date[0]?" | ":"",opt.date);y=header_line(l,y,width,line,opt.font*.8);}
 if(!strcmp(opt.type,"calibration"))snprintf(line,sizeof line,"%d %s | 21 steps | %d DPI",opt.channels,opt.channels==1?"channel":"channels",opt.dpi);
 else if(!strcmp(opt.type,"linearization")){
  const int patch_tenths=(int)floor(opt.patch*10+.5);
  snprintf(line,sizeof line,"%d patches | %dx%d | patch %d.%d mm | %d DPI",
           opt.steps,layout_columns,layout_rows,patch_tenths/10,patch_tenths%10,opt.dpi);
 }
 else snprintf(line,sizeof line,"16-bit %s | %d DPI",!strcmp(opt.type,"custom_calibration")?"ink selectors":"grayscale",opt.dpi);
 y=header_line(l,y,width,line,opt.font*.8);
 if(opt.note[0])y=header_line(l,y,width,opt.note,opt.font*.8);
 double shift=y-t+1.5;for(int i=0;i<body_count;i++)shapes[i].y+=shift;patch_y+=shift;
}
static int pixel(const Shape *p,double x,double y,double *ink){
 double u=(x-p->x)/p->w,v=(y-p->y)/p->h;if(u<0||v<0||u>=1||v>=1)return 0;
 switch(p->kind){
 case 0:*ink=p->a;break;case 1:*ink=p->a+(p->b-p->a)*u;break;case 2:*ink=p->a+(p->b-p->a)*v;break;
 case 3:{double r=sqrt((u-.5)*(u-.5)+(v-.5)*(v-.5))*2;if(r>1)return 0;if(p->b>0)r=fmin(p->b-1,floor(r*p->b))/(p->b-1);*ink=p->a?1-r:r;break;}
 case 4:*ink=tp_font_coverage(p->text,p->a,opt.dpi,x-p->x,y-p->y);return *ink>0;
 default:return 0;
 }return 1;
}
static TIFF *open_tiff(const char *path){
#ifdef _WIN32
 int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,NULL,0);if(!n)return NULL;
 wchar_t *w=malloc((size_t)n*sizeof *w);if(!w)return NULL;MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,w,n);TIFF *t=TIFFOpenW(w,"w");free(w);return t;
#else
 return TIFFOpen(path,"w");
#endif
}
static int write_target(const char *output,FILE *info){
 if(!output||!output[0]||!strcmp(output,"-")||output[0]=='|')return fail("TIFF requires an output filename");
 if(error_text[0])return -1;
 if(!custom()){
  count=0;if(!strcmp(opt.type,"calibration"))calibration();else if(!strcmp(opt.type,"linearization"))linearization();else if(!strcmp(opt.type,"test"))tonal_test();else return fail("Unknown target type");
 }
 if(!count)return fail("Custom target contains no shapes");
 add_header();if(error_text[0])return -1;
 double l,t,r,b;bounds(&l,&t,&r,&b);
 for(int i=0;i<count;i++){Shape *p=&shapes[i];if(!isfinite(p->x)||!isfinite(p->y)||!isfinite(p->w)||!isfinite(p->h)||p->x<0||p->y<0||p->w<=0||p->h<=0)return fail("Invalid target bounds");}
 if(opt.page_set&&(r>opt.page_width+1e-8||b>opt.page_height+1e-8))return fail("Target shape lies outside the declared canvas");
 double ox=opt.crop?l-opt.margin:0,oy=opt.crop?t-opt.margin:0;
 double width=opt.crop?r-l+2*opt.margin:opt.page_set?opt.page_width:r+opt.margin;
 double height=opt.crop?b-t+2*opt.margin:opt.page_set?opt.page_height:b+opt.margin;
 if(!dimension(width,.1,5000)||!dimension(height,.1,5000))return fail("Rendered extent must be 0.1..5000 mm");
 int rgb=!strcmp(opt.type,"calibration")||!strcmp(opt.type,"custom_calibration");
 uint32_t w=(uint32_t)floor(width*opt.dpi/25.4+.5),h=(uint32_t)floor(height*opt.dpi/25.4+.5);size_t bytes=(size_t)w*(rgb?3:1)*2;
 if(!w||!h||bytes>4u*1024u*1024u)return fail("Target row exceeds the 4 MiB bound");
 uint16_t *row=malloc(bytes);if(!row)return 1;TIFF *tif=open_tiff(output);if(!tif){free(row);return 1;}
 TIFFSetField(tif,TIFFTAG_IMAGEWIDTH,w);TIFFSetField(tif,TIFFTAG_IMAGELENGTH,h);TIFFSetField(tif,TIFFTAG_BITSPERSAMPLE,16);TIFFSetField(tif,TIFFTAG_SAMPLESPERPIXEL,rgb?3:1);
 TIFFSetField(tif,TIFFTAG_PHOTOMETRIC,rgb?PHOTOMETRIC_RGB:PHOTOMETRIC_MINISBLACK);TIFFSetField(tif,TIFFTAG_PLANARCONFIG,PLANARCONFIG_CONTIG);TIFFSetField(tif,TIFFTAG_ORIENTATION,ORIENTATION_TOPLEFT);
 TIFFSetField(tif,TIFFTAG_COMPRESSION,COMPRESSION_LZW);TIFFSetField(tif,TIFFTAG_PREDICTOR,PREDICTOR_HORIZONTAL);TIFFSetField(tif,TIFFTAG_ROWSPERSTRIP,16);
 TIFFSetField(tif,TIFFTAG_RESOLUTIONUNIT,RESUNIT_INCH);TIFFSetField(tif,TIFFTAG_XRESOLUTION,(double)opt.dpi);TIFFSetField(tif,TIFFTAG_YRESOLUTION,(double)opt.dpi);
 TIFFSetField(tif,TIFFTAG_SOFTWARE,"VirageRIP Light");TIFFSetField(tif,TIFFTAG_IMAGEDESCRIPTION,rgb?"RGB ink selectors; R/B exact; G is 16-bit inverse ink amount; no color management":"16-bit grayscale; dimensions derived from content; font embedded in code");
 for(uint32_t y=0;y<h;y++){
  double my=oy+(y+.5)*25.4/opt.dpi;
  if(rgb)for(uint32_t x=0;x<w;x++){row[3*x]=127*257;row[3*x+1]=65535;row[3*x+2]=65535;}else memset(row,255,bytes);
  for(int j=0;j<count;j++){
   Shape *p=&shapes[j];if(my<p->y||my>=p->y+p->h)continue;
   int x0=(int)ceil((p->x-ox)*opt.dpi/25.4-.5),x1=(int)ceil((p->x+p->w-ox)*opt.dpi/25.4-.5);if(x0<0)x0=0;if(x1>(int)w)x1=(int)w;
   for(int x=x0;x<x1;x++){
    double ink;if(!pixel(p,ox+(x+.5)*25.4/opt.dpi,my,&ink))continue;
    uint16_t amount=(uint16_t)floor((1-ink)*65535+.5);
    if(rgb){int ch=p->channel<0?0:p->channel;uint16_t red=(uint16_t)((ch<8?255-(128>>ch):255)*257),blue=(uint16_t)((ch<8?255:255-(128>>(ch-8)))*257);
     if(p->kind==4&&row[3*x]==red&&row[3*x+2]==blue)amount=(uint16_t)floor(row[3*x+1]*(1-ink)+.5);
     row[3*x]=red;row[3*x+1]=amount;row[3*x+2]=blue;
    }else{if(p->kind==4)amount=(uint16_t)floor(row[x]*(1-ink)+.5);row[x]=amount;}
   }
  }
  if(TIFFWriteScanline(tif,row,y,0)<0){TIFFClose(tif);free(row);fputs("TIFF write failed\n",stderr);return 1;}
 }
 if(!TIFFFlush(tif)){TIFFClose(tif);free(row);return 1;}TIFFClose(tif);free(row);
 fprintf(info,"{\"width\":%u,\"height\":%u,\"dpi\":%d,\"bits\":16,\"channels\":%d,\"scanline_bytes\":%zu,\"columns\":%d,\"rows\":%d,\"patch_width_um\":%ld,\"patch_height_um\":%ld,\"first_patch_x_um\":%ld,\"first_patch_y_um\":%ld,\"row_pitch_um\":%ld,\"crop\":%d,\"font_cache_bytes\":%zu}\n",w,h,opt.dpi,rgb?3:1,bytes,layout_columns,layout_rows,lround(patch_w*1000),lround(patch_h*1000),lround((patch_x-ox)*1000),lround((patch_y-oy)*1000),lround(row_pitch*1000),opt.crop,tp_font_cache_bytes());
 return 0;
}
int tp_target_finish(const char *output){int result=write_target(output,stderr);if(result&&error_text[0])fprintf(stderr,"testpattern: %s\n",error_text);return result?2:0;}
int tp_target_cli(int argc,char **argv){
 const char *output=NULL,*type=NULL;tp_target_reset();
 for(int i=1;i<argc;i++){
  if(!strcmp(argv[i],"--help")){
   puts("testpattern --script FILE.tp\n"
        "testpattern --type calibration|linearization|test --output FILE.tif\n"
        " [--dpi 360|720] [--channels 1..10] [--steps 21|51|101|128|256] [--patch-mm 8..15]\n"
        " [--separators 0|1] [--numbers 0|1] [--names 0|1] [--inverse 0|1] [--columns N]\n"
        " [--header 0|1] [--title TEXT] [--printer-label TEXT] [--date TEXT] [--note TEXT]\n"
        " [--crop 0|1] [--margin-mm N] [--channel-gap-mm N] [--patch-width-mm N] [--patch-height-mm N]\n"
        " [--gap-mm N] [--row-gap-mm N] [--font-pt 6..14]\n"
        "Without --type/--script reads original Gutenprint scenarios from stdin.\n"
        "TIFF scenarios: target, target_option, target_info, target_page, target_rect, target_ramp,\n"
        "target_vramp, target_radial, target_label. See TESTPATTERN_RU.txt for worked examples.");return 0;
  }
  if(i+1>=argc){fputs("Missing option value\n",stderr);return 2;}
  const char *key=argv[i],*value=argv[++i],*option=NULL;opt.enabled=1;
  if(!strcmp(key,"--output")){output=value;continue;}if(!strcmp(key,"--type")){type=value;continue;}
  const char *field=!strcmp(key,"--title")?"title":!strcmp(key,"--printer-label")?"printer":!strcmp(key,"--date")?"date":!strcmp(key,"--note")?"note":NULL;
  if(field){if(tp_target_info(field,value)){fprintf(stderr,"%s\n",tp_target_error());return 2;}continue;}
  static const char *keys[]={"--dpi","--channels","--steps","--separators","--numbers","--names","--inverse","--patch-mm","--columns","--header","--crop","--margin-mm","--channel-gap-mm","--patch-width-mm","--patch-height-mm","--gap-mm","--row-gap-mm","--font-pt"};
  static const char *values[]={"dpi","channels","steps","separators","numbers","names","inverse","patch","columns","header","crop","margin","channel_gap","patch_width","patch_height","gap","row_gap","font_pt"};
  for(size_t k=0;k<sizeof keys/sizeof *keys;k++)if(!strcmp(key,keys[k])){option=values[k];break;}
  if(!option){fprintf(stderr,"Unknown option: %s\n",key);return 2;}
  char *end=NULL;double n=strtod(value,&end);if(end==value||*end||!isfinite(n)||tp_target_option(option,n,1)){fprintf(stderr,"Invalid %s: %s\n",key,tp_target_error());return 2;}
 }
 opt.enabled=0;if(!type||tp_target_select(type)){fprintf(stderr,"%s\n",tp_target_error());return 2;}
 int result=write_target(output,stdout);if(result&&error_text[0])fprintf(stderr,"testpattern: %s\n",error_text);return result<0?2:result;
}
