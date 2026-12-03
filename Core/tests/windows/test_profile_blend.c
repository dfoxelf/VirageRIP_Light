/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#include "profile_blend.h"
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <string.h>
#include <math.h>
static tirage_curveset_t *profile(int full) {
  double values[256];for(int i=0;i<256;i++)values[i]=full&&i?65535:0;
  tirage_curveset_t *p=tirage_curveset_create("test","escp2-3000",4);
  tirage_input_t *in=tirage_curveset_add_input(p,"Gray");
  stp_curve_t *c=tirage_curve_from_values(values,256);assert(c);
  assert(tirage_input_add_slot(in,"K",c,1)==0);stp_curve_destroy(c);return p;
}
int main(void) {
  char err[512];size_t n;virage_blend_options o;
  for(int region=0;region<3;region++) {
    tirage_curveset_t *p[3]={profile(1),profile(0),profile(0)};
    virage_blend_defaults(&o);
    for(int r=0;r<3;r++){o.weights[0][r]=r==region?100:0;o.weights[1][r]=r==region?0:100;}
    assert(virage_blend_profiles(p,&o,err,sizeof err)==0);
    const double *v=stp_curve_get_data(p[0]->inputs[0].slots[0].curve,&n);assert(n==256);
    for(int i=0;i<256;i++) {
      int factor=region==0?(i<128?128-i:0):region==1?(i<128?i:255-i):(i>=128?i-127:0);
      assert(v[i]==(i?65535*factor/128:0));
    }
    for(int k=0;k<3;k++)tirage_curveset_free(p[k]);
  }
  for(int gamma=-15;gamma<=15;gamma+=30)for(int limit=-50;limit<=50;limit+=100) {
    tirage_curveset_t *p[3]={profile(1),NULL,NULL};virage_blend_defaults(&o);o.gamma=gamma;o.limit=limit;
    assert(virage_blend_profiles(p,&o,err,sizeof err)==0);
    const double *v=stp_curve_get_data(p[0]->inputs[0].slots[0].curve,&n);
    assert(v[0]==0&&v[255]==(limit==50?65535:32767));
    tirage_curveset_free(p[0]);
  }
  tirage_curveset_t *p[3]={profile(1),profile(0),NULL};virage_blend_defaults(&o);
  o.weights[0][1]=99;assert(virage_blend_profiles(p,&o,err,sizeof err)<0);
  virage_blend_defaults(&o);o.gamma=16;assert(virage_blend_profiles(p,&o,err,sizeof err)<0);
  o.gamma=0;o.limit=-51;assert(virage_blend_profiles(p,&o,err,sizeof err)<0);
  o.limit=0;p[1]->inputs[0].slots[0].darkness=.5;assert(virage_blend_profiles(p,&o,err,sizeof err)<0);
  tirage_curveset_free(p[0]);tirage_curveset_free(p[1]);return 0;
}
