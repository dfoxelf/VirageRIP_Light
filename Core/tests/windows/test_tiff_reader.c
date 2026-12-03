/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Test-only lossless row dump; not installed. GPL-3.0-only. */
#include "tiff_input.h"
#include <stdio.h>
#include <stdlib.h>
int main(int argc,char **argv) {
 int w,h,c,max;char error[512];
 if(argc!=3)return 2;
 tirage_tiff *im=tirage_tiff_open(argv[1],&w,&h,&c,&max,error,sizeof error);
 if(!im){fprintf(stderr,"%s\n",error);return 1;}
 size_t n=(size_t)w*c*(max==65535?2:1);
 unsigned char *row=malloc(n);FILE *out=fopen(argv[2],"wb");
 if(!row||!out){free(row);if(out)fclose(out);tirage_tiff_close(im);return 1;}
 fprintf(out,"%d %d %d %d\n",w,h,c,max);
 int rc=0;
 for(int y=0;y<h;y++)if(tirage_tiff_row(im,y,row,n)||fwrite(row,1,n,out)!=n){rc=1;break;}
 free(row);if(fclose(out))rc=1;tirage_tiff_close(im);return rc;
}
