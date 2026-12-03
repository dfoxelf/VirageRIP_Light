/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Model-gated maintenance framing. Protocol is independent of the output port.
 * ReferenceDriver uses a job session and a model-specific NC/CH argument.
 * Keep unsupported models explicit; do not substitute a guessed command. */
#include "escputil-core.h"
#include <string.h>
int escputil_make_command(const char *model,const char *action,unsigned char *out,size_t capacity,size_t *used){
 static const unsigned char start[]={0,0,0,27,1,'@','E','J','L',' ','1','2','8','4','.','4',10,'@','E','J','L',' ',' ',' ',' ',' ',10,
  27,'(','R',8,0,0,'R','E','M','O','T','E','1','J','S',4,0,0,0,0,0};
 static const unsigned char finish[]={27,'(','R',8,0,0,'R','E','M','O','T','E','1','L','D',0,0,'J','E',1,0,0,27,0,0,0};
 static const unsigned char exit_remote[]={27,0,0,0};
 unsigned char command[6]={0};int nozzle;
 if(!used||!out||!model||!action)return -1;
 *used=0;
 if(!strcmp(model,"escp2-xp760")){
  /* XP-760 uses the standalone REMOTE1 session. */
  static const unsigned char header[]={
   0,0,0,27,1,'@','E','J','L',' ','1','2','8','4','.','4',10,'@','E','J','L',' ',' ',' ',' ',' ',10,
   27,'@',27,'(','R',8,0,0,'R','E','M','O','T','E','1'
  };
  static const unsigned char check[]={'V','I',2,0,0,0,'N','C',2,0,0,0x10,'N','C',2,0,0,0};
  static const unsigned char clean[]={'C','H',2,0,0,0};
  static const unsigned char trailer[]={27,0,0,0,27,0,12,27,0,27,0};
  const unsigned char *records;
  size_t records_size;
  if(!strcmp(action,"nozzle")){records=check;records_size=sizeof check;}
  else if(!strcmp(action,"clean")){records=clean;records_size=sizeof clean;}
  else return -2;
  if(capacity<sizeof header+records_size+sizeof trailer)return -1;
  memcpy(out,header,sizeof header);*used=sizeof header;
  memcpy(out+*used,records,records_size);*used+=records_size;
  memcpy(out+*used,trailer,sizeof trailer);*used+=sizeof trailer;
  return 0;
 }
 if(strcmp(model,"escp2-p600"))return -2;
 if(!strcmp(action,"nozzle")){command[0]='N';command[1]='C';nozzle=1;}
 else if(!strcmp(action,"clean")){command[0]='C';command[1]='H';nozzle=0;}else return -2;
 command[2]=2;/* P600 Control.Param[0] = 0. */
 size_t length=sizeof start+sizeof command+sizeof exit_remote+(size_t)nozzle+sizeof finish;
 if(length>capacity)return -1;
 memcpy(out,start,sizeof start);*used=sizeof start;
 memcpy(out+*used,command,sizeof command);*used+=sizeof command;
 memcpy(out+*used,exit_remote,sizeof exit_remote);*used+=sizeof exit_remote;
 if(nozzle)out[(*used)++]=12;
 memcpy(out+*used,finish,sizeof finish);*used+=sizeof finish;return 0;
}
