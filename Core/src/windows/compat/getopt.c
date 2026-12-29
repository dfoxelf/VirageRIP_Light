/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Minimal CLI parser for this port; GPL-3.0-only. */
#include "getopt.h"
#include <stdio.h>
#include <string.h>
char *optarg;
int optind=1, opterr=1, optopt;
static const char *next_short;
int getopt_long(int argc, char *const argv[], const char *shorts,
                const struct option *longs, int *index)
{
 const char *a, *p;
 optarg=NULL;
 if (next_short && *next_short) {
  int c=(unsigned char)*next_short++;
  p=strchr(shorts,c);
  if (!p) { optopt=c; return '?'; }
  if (p[1]==':') {
   if (*next_short) { optarg=(char *)next_short; next_short=NULL; }
   else if (optind<argc) { optarg=argv[optind++]; next_short=NULL; }
   else return '?';
  }
  return c;
 }
 next_short=NULL;
 if (optind>=argc) return -1;
 a=argv[optind];
 if (a[0]!='-' || !a[1]) return -1;
 optind++;
 if (!strcmp(a,"--")) return -1;
 if (a[1]=='-' && longs) {
  const char *eq=strchr(a+2,'=');
  size_t n=eq?(size_t)(eq-(a+2)):strlen(a+2);
  for (int i=0;longs[i].name;i++) {
   if (strlen(longs[i].name)!=n || strncmp(a+2,longs[i].name,n)) continue;
   if (index) *index=i;
   if (longs[i].has_arg==1) {
    if (eq) optarg=(char *)eq+1;
    else if (optind<argc) optarg=argv[optind++];
    else return '?';
   } else if (longs[i].has_arg==2 && eq) {
    optarg=(char *)eq+1;
   } else if (eq && !longs[i].has_arg) return '?';
   if (longs[i].flag) { *longs[i].flag=longs[i].val; return 0; }
   return longs[i].val;
  }
  if (opterr) fprintf(stderr,"Unknown option: %s\n",a);
  return '?';
 }
 next_short=a+1;
 return getopt_long(argc,argv,shorts,longs,index);
}
int getopt(int argc, char *const argv[], const char *shorts)
{ return getopt_long(argc,argv,shorts,NULL,NULL); }
