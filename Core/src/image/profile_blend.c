/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#include "profile_blend.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define FAIL(...) do {snprintf(err,errlen,__VA_ARGS__);return -1;} while(0)
void virage_blend_defaults(virage_blend_options *o) {
  memset(o,0,sizeof *o);o->weights[0][0]=o->weights[0][1]=o->weights[0][2]=100;
}
double virage_blend_weight(double demand,const double w[3]) {
  double i=demand*255.0;
  double h=fmax(0,128-i)/128.0;
  double m=fmax(0,fmin(127,fmin(i,255-i)))/128.0;
  double s=fmax(0,i-127)/128.0;
  return (w[0]*h+w[1]*m+w[2]*s)/100.0;
}
static int same(const char *a,const char *b) {return !strcmp(a?a:"",b?b:"");}
static int compatible(const tirage_curveset_t *a,const tirage_curveset_t *b) {
#define FIELD(n) if(!same(a->n,b->n)) return 0
  FIELD(driver);FIELD(inkset);FIELD(slot_order);FIELD(resolution);FIELD(drop_sizes);
  FIELD(black_position);FIELD(media_type);FIELD(input_slot);FIELD(dither);FIELD(direction);
  if(a->raw_channels!=b->raw_channels || a->bits!=b->bits || a->ink_type!=b->ink_type ||
     a->n_inputs!=b->n_inputs || a->n_channels!=b->n_channels || a->darkness_known!=b->darkness_known) return 0;
  for(int i=0;i<a->n_channels;i++) {
    const tirage_channel_t *c=tirage_curveset_find_channel(b,a->channels[i].slot);
    if(!c||!same(c->ink,a->channels[i].ink)||fabs(c->darkness-a->channels[i].darkness)>1e-9) return 0;
  }
  for(int i=0;i<a->n_inputs;i++) {
    const tirage_input_t *in=tirage_curveset_find_input(b,a->inputs[i].name);
    if(!in||in->n_slots!=a->inputs[i].n_slots)return 0;
    for(int j=0;j<a->inputs[i].n_slots;j++) {
      const tirage_slot_curve_t *s=tirage_input_find_slot(in,a->inputs[i].slots[j].name);
      if(!s||fabs(s->darkness-a->inputs[i].slots[j].darkness)>1e-9)return 0;
    }
  }
  return 1;
#undef FIELD
}
int virage_blend_profiles(tirage_curveset_t *p[3],const virage_blend_options *o,char *err,size_t errlen) {
  int active=0;
  if(!p[0])FAIL("Curve 1 is required for profile adjustments");
  if(o->gamma < -15 || o->gamma > 15)FAIL("ripGamma must be an integer from -15 to 15");
  if(o->limit < -50 || o->limit > 50)FAIL("ripLimit must be an integer from -50 to 50");
  for(int r=0;r<3;r++) {
    double sum=0;
    for(int k=0;k<3;k++) {
      double v=o->weights[k][r];
      if(!isfinite(v)||v<0||v>100)FAIL("Blend weights must be between 0 and 100");
      if(!p[k]&&v!=0)FAIL("Curve %d has a nonzero blend weight but no profile",k+1);
      sum+=v;
    }
    if(fabs(sum-100)>1e-6)FAIL("Blend weights in region %d must total 100 (got %.9g)",r+1,sum);
  }
  for(int k=0;k<3;k++)if(p[k]) {
    if(k&&!compatible(p[0],p[k]))FAIL("Curve %d differs in head mapping, calibration or ink darkness",k+1);
    if(o->weights[k][0]||o->weights[k][1]||o->weights[k][2])active++;
  }
  if(active==1 && o->weights[0][0]==100 && o->weights[0][1]==100 &&
     o->weights[0][2]==100 && o->gamma==0 && o->limit==0) return 0;
  /* Keep native profile resolution: legacy tables have 256 nodes, while
     high precision profiles can use up to 65536. Never reduce precision. */
  size_t nodes=256;
  for(int k=0;k<3;k++)if(p[k])for(int i=0;i<p[k]->n_inputs;i++)
    for(int j=0;j<p[k]->inputs[i].n_slots;j++) {
      size_t n=stp_curve_count_points(p[k]->inputs[i].slots[j].curve);
      if(n>nodes)nodes=n;
    }
  if(nodes>65536)FAIL("Profile curves exceed 65536 samples");
  double *values=malloc(nodes*sizeof *values);
  if(!values)FAIL("Cannot allocate profile blend table");
  for(int i=0;i<p[0]->n_inputs;i++)for(int j=0;j<p[0]->inputs[i].n_slots;j++) {
    stp_curve_t *curves[3]={0};const double *data[3]={0};size_t n;
    tirage_slot_curve_t *target=&p[0]->inputs[i].slots[j];
    int bad=0;
    for(int k=0;k<3;k++)if(p[k]) {
      const tirage_input_t *in=tirage_curveset_find_input(p[k],p[0]->inputs[i].name);
      const tirage_slot_curve_t *slot=tirage_input_find_slot(in,target->name);
      curves[k]=stp_curve_create_copy(slot->curve);
      if(!curves[k]||!stp_curve_resample(curves[k],nodes)||!(data[k]=stp_curve_get_data(curves[k],&n))||n!=nodes){bad=1;break;}
    }
    if(!bad)for(size_t v=0;v<nodes;v++) {
      double demand=(double)v/(nodes-1),index=demand*255.0,result=0;
      for(int k=0;k<3;k++)if(data[k]) {
        double coefficient=o->weights[k][0]*fmax(0,128-index)
          +o->weights[k][1]*fmax(0,fmin(127,fmin(index,255-index)))
          +o->weights[k][2]*fmax(0,index-127);
        result+=data[k][v]*coefficient;
      }
      result=floor(result/12800.0);
      result=floor(result*(1+(double)o->limit/100));
      values[v]=fmin(65535,fmax(0,result));
    }
    if(!bad&&o->gamma) {
      double *original=malloc(nodes*sizeof *original);
      if(!original)bad=1;
      else {
        memcpy(original,values,nodes*sizeof *original);
        for(size_t v=0;v<nodes;v++) {
          double demand=(double)v/(nodes-1);
          unsigned x16=(unsigned)floor(65535*(1-pow(1-demand,pow(2,(double)o->gamma/25)))+.5);
          if(nodes==256) {
            unsigned lo=x16/257,rem=x16%257;
            long difference=rem?(long)(original[lo+1]-original[lo]):0;
            /* Signed division truncates toward zero, including falling curves. */
            values[v]=original[lo]+(difference*(long)rem+128)/257;
          } else {
            double position=(double)x16*(nodes-1)/65535;
            size_t lo=(size_t)position,hi=lo+1<nodes?lo+1:lo;
            values[v]=floor(original[lo]+(original[hi]-original[lo])*(position-lo)+.5);
          }
        }
        free(original);
      }
    }
    for(int k=0;k<3;k++)if(curves[k])stp_curve_destroy(curves[k]);
    if(bad){free(values);FAIL("Cannot sample profile curves");}
    stp_curve_t *result=tirage_curve_from_values(values,nodes);
    if(!result){free(values);FAIL("Cannot create composed profile curve");}
    stp_curve_destroy(target->curve);target->curve=result;
  }
  free(values);return 0;
}
