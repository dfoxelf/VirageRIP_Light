/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Familiar argument names are resolved against the existing XML/core API.
 * No external model descriptors or new rendering algorithms are involved.
 */
#include "cli_aliases.h"
#include <ctype.h>
#include <stdio.h>
#include <string.h>
const char *tirage_alias_model(const char *name) {
 if(!name)return NULL;
 for(int i=0;i<stp_printer_model_count();i++) {
  const stp_printer_t *printer=stp_get_printer_by_index(i);
  const char *driver=stp_printer_get_driver(printer);
  if(!strcasecmp(name,driver))return driver;
  if(!strncasecmp(name,"Quad",4)&&!strncmp(driver,"escp2-",6)&&!strcasecmp(name+4,driver+6))return driver;
 }
 return NULL;
}
const char *tirage_alias_feed(const char *name) {
 return name&&!strcasecmp(name,"Sheet")?"Standard":name;
}
const char *tirage_alias_speed(const char *name) {
 if(!name)return NULL;
 if(!strcasecmp(name,"hispeed"))return "Bidirectional";
 if(!strcasecmp(name,"lospeed"))return "Unidirectional";
 return name;
}
int tirage_alias_boolean(const char *s) {
 if(!s)return -1;
 if(!strcasecmp(s,"yes")||!strcasecmp(s,"true")||!strcasecmp(s,"on")||!strcmp(s,"1"))return 1;
 if(!strcasecmp(s,"no")||!strcasecmp(s,"false")||!strcasecmp(s,"off")||!strcmp(s,"0"))return 0;
 return -1;
}
int tirage_alias_resolution(tirage_job_t *job,const char *value,char *out,size_t size,char *error,size_t error_size) {
 stp_parameter_t choices;char compact[64];size_t n=0;int wanted_x=0,wanted_y=0,used=0,matches=0;
 stp_vars_t *vars=tirage_job_vars(job),*probe=NULL;const char *reason="Resolution is not available in this model's XML; use --list-options";
 stp_describe_parameter(vars,"Resolution",&choices);
 if(choices.p_type!=STP_PARAMETER_TYPE_STRING_LIST||!choices.bounds.str)goto fail;
 for(size_t i=0;i<stp_string_list_count(choices.bounds.str);i++) {
  const char *name=stp_string_list_param(choices.bounds.str,i)->name;
  if(!strcasecmp(name,value)) {
   if(strlen(name)>=size){reason="Resolution identifier is too long";goto fail;}
   strcpy(out,name);stp_parameter_description_destroy(&choices);return 0;
  }
 }
 for(const unsigned char *p=(const unsigned char *)value;*p;p++) {
  if(isspace(*p))continue;
  if(n+1>=sizeof compact)goto fail;compact[n++]=(char)tolower(*p);
 }
 compact[n]=0;
 if(n>=3&&!strcmp(compact+n-3,"dpi"))compact[n-=3]=0;
 if(sscanf(compact,"%dx%d%n",&wanted_x,&wanted_y,&used)==2&&used==(int)n) {
  if(wanted_x<=0||wanted_y<=0)goto fail;
 } else {
  used=0;
  if(sscanf(compact,"%d%n",&wanted_x,&used)!=1||used!=(int)n)goto fail;
  switch(wanted_x) {
   case 360:case 720:wanted_y=wanted_x;break;
   case 1440:wanted_y=720;break;
   case 2880:case 5760:wanted_y=1440;break;
   default:goto fail;
  }
 }
 probe=stp_vars_create_copy(vars);
 for(size_t i=0;i<stp_string_list_count(choices.bounds.str);i++) {
  const char *name=stp_string_list_param(choices.bounds.str,i)->name;stp_resolution_t x,y;
  if(!strcmp(name,"None"))continue;
  stp_set_string_parameter(probe,"Resolution",name);stp_describe_resolution(probe,&x,&y);
  if(x!=wanted_x||y!=wanted_y)continue;
  if(strlen(name)>=size){reason="Resolution identifier is too long";goto fail;}
  strcpy(out,name);matches++;
 }
 if(matches!=1) {
  if(matches>1)reason="Resolution matches several XML modes; select an explicit name from --list-options";
  goto fail;
 }
 stp_vars_destroy(probe);stp_parameter_description_destroy(&choices);
 fprintf(stderr,"virage-print: Resolution=%s -> %s (%dx%d)\n",value,out,wanted_x,wanted_y);return 0;
fail:
 if(probe)stp_vars_destroy(probe);stp_parameter_description_destroy(&choices);
 snprintf(error,error_size,"%s: %s",value,reason);return -1;
}
