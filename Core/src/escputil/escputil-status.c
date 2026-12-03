/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Bounded ST2 decoding for native escputil clients; no OS or GUI dependency. */
#include "escputil-core.h"
#include <string.h>
static const char *ink_name(unsigned char kind,int matte){
 switch(kind){case 1:return matte?"PK":"K";case 3:return "C";case 4:return "M";case 5:return "Y";
 case 6:return "LC";case 7:return "LM";case 10:case 22:return "LK";case 11:return "MK";
 case 12:return "R";case 13:return "B";case 14:return "GO";case 15:return "LLK";case 16:return "OR";case 17:return "G";default:return NULL;}
}
int escputil_decode_bdc(const unsigned char *b,size_t len,escputil_status *s){
 size_t end,p;int matte=0;memset(s,0,sizeof(*s));s->state=-1;
 if(len<12||memcmp(b,"@BDC ST2\r\n",10))return -1;
 end=12+b[10]+256*(size_t)b[11];if(end>len)return -1;
 /* Validate the entire TLV stream before returning partial cartridge data. */
 for(p=12;p<end;){if(end-p<2||b[p+1]>end-p-2)return -1;p+=2+b[p+1];}
 for(p=12;p<end;){unsigned tag=b[p],n=b[p+1];const unsigned char *v=b+p+2;
  if(tag==15&&n>=1&&(v[0]==3||v[0]==4)&&(n-1)%v[0]==0)
   for(unsigned i=1;i+v[0]<=n;i+=v[0])if(v[i]==11)matte=1;
  p+=2+n;
 }
 for(p=12;p<end;){unsigned tag=b[p],n=b[p+1];const unsigned char *v=b+p+2;
  if(tag==1&&n)s->state=v[0];
  if(tag==15&&n>=1&&(v[0]==3||v[0]==4)&&(n-1)%v[0]==0){
   for(unsigned i=1;i+v[0]<=n&&s->count<32;i+=v[0]){
    escputil_ink *ink=&s->ink[s->count++];const char *name=ink_name(v[i],matte);
    if(name)snprintf(ink->name,sizeof ink->name,"%s",name);else snprintf(ink->name,sizeof ink->name,"Ink %02X",v[i]);
    ink->percent=v[i+2]=='i'?0:v[i+2]<=100?v[i+2]:-1;
   }
  }p+=2+n;
 }return 0;
}
static void quoted(FILE *f,const char *s){
 fputc('"',f);for(;*s;s++){unsigned char c=(unsigned char)*s;if(c=='"'||c=='\\')fputc('\\',f);if(c<32)fprintf(f,"\\u%04x",c);else fputc(c,f);}fputc('"',f);
}
void escputil_status_json(FILE *f,const escputil_status *s){
 fprintf(f,"{\"state\":%d,\"inks\":[",s->state);
 for(int i=0;i<s->count;i++){if(i)fputc(',',f);fputs("{\"name\":",f);quoted(f,s->ink[i].name);fprintf(f,",\"percent\":%d}",s->ink[i].percent);}fputs("]}\n",f);
}
