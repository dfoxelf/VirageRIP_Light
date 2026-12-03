/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#include "mode_density.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(x) do {if(!(x)){fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);exit(1);}}while(0)
int main(void) {
  unsigned short row[]={0,1,1000,32768,65535};
  virage_scale_mode_density(row,5,0.1848);
  CHECK(row[0]==0&&row[1]==0&&row[2]==185&&row[3]==6056&&row[4]==12111);
  unsigned short low[]={10000,65535};virage_scale_mode_density(low,2,1.55);
  CHECK(low[0]==15500&&low[1]==65535);
  for(int raw=0;raw<2;raw++)for(int mode=0;mode<=4;mode++) {
    CHECK(virage_needs_mode_density(raw,mode,"quad")==(!raw&&(mode==1||mode==2||mode==4)));
    CHECK(virage_needs_mode_density(raw,mode,"tcp")==(!raw&&(mode==2||mode==4)));
    CHECK(virage_needs_mode_density(raw,mode,NULL)==(!raw&&(mode==2||mode==4)));
  }
  puts("Resolution density: post-LUT scaling, saturation and profile domains checked");return 0;
}
