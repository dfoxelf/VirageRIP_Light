/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Read-only status plus a separate, explicitly invoked Epson cancel command. */
#include "escputil-core.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <ctype.h>
#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#define close_socket closesocket
#else
#include <sys/socket.h>
#include <netdb.h>
#include <unistd.h>
#define SOCKET int
#define INVALID_SOCKET (-1)
#define close_socket close
#endif
typedef struct {unsigned char b[8192];size_t n;} ber;
typedef struct {const unsigned char *b;size_t n,p;} reader;
typedef struct {unsigned tag;const unsigned char *b;size_t n;} item;
typedef struct {char oid[256];item value;} binding;
static unsigned long long now_ms(void){
#ifdef _WIN32
 return GetTickCount64();
#else
 struct timespec ts;clock_gettime(CLOCK_MONOTONIC,&ts);return (unsigned long long)ts.tv_sec*1000+ts.tv_nsec/1000000;
#endif
}
static int tlv(ber *out,unsigned tag,const void *v,size_t n){
 size_t h=n<128?2:n<256?3:4;if(n>8192||out->n+h+n>sizeof(out->b))return -1;
 out->b[out->n++]=(unsigned char)tag;
 if(n<128)out->b[out->n++]=(unsigned char)n;
 else{out->b[out->n++]=n<256?0x81:0x82;if(n>=256)out->b[out->n++]=(unsigned char)(n>>8);out->b[out->n++]=(unsigned char)n;}
 if(n)memcpy(out->b+out->n,v,n);out->n+=n;return 0;
}
static int number(ber *out,uint32_t value){
 unsigned char b[5]={0,(unsigned char)(value>>24),(unsigned char)(value>>16),(unsigned char)(value>>8),(unsigned char)value};
 size_t start=0;while(start<4&&b[start]==0&&!(b[start+1]&128))start++;return tlv(out,2,b+start,5-start);
}
static int oid(ber *out,const char *text){
 unsigned char data[256];size_t n=0;const char *p=text;
 if(strncmp(p,"1.3.",4))return -1;p+=4;data[n++]=43;
 while(*p){char *end;unsigned long x=strtoul(p,&end,10);unsigned char tmp[5];size_t k=0;
  if(end==p||x>UINT32_MAX||(*end&&*end!='.'))return -1;
  do{tmp[k++]=(unsigned char)(x&127);x>>=7;}while(x&&k<5);
  if(n+k>sizeof(data))return -1;while(k){--k;data[n++]=(unsigned char)(tmp[k]|(k?128:0));}
  p=*end?end+1:end;
 }return tlv(out,6,data,n);
}
static int next(reader *r,item *v){
 size_t len,count;if(r->p>r->n||r->n-r->p<2)return -1;
 v->tag=r->b[r->p++];len=r->b[r->p++];
 if(len&128){count=len&127;if(!count||count>2||count>r->n-r->p)return -1;len=0;while(count--)len=(len<<8)|r->b[r->p++];}
 if(len>r->n-r->p)return -1;v->b=r->b+r->p;v->n=len;r->p+=len;return 0;
}
static int64_t integer(item v,int *valid){
 uint64_t x=0;*valid=0;if((v.tag!=2&&v.tag!=0x41&&v.tag!=0x42)||!v.n||v.n>4)return 0;
 for(size_t i=0;i<v.n;i++)x=(x<<8)|v.b[i];*valid=1;
 return v.tag==2&&(v.b[0]&128)?(int64_t)x-(int64_t)(1ULL<<(8*v.n)):(int64_t)x;
}
static int oid_text(item v,char *out,size_t capacity){
 size_t p=0,used=0;unsigned index=0;uint32_t part=0;
 if(v.tag!=6||!v.n)return -1;
 while(p<v.n){unsigned char c=v.b[p++];int n;if(part>(UINT32_MAX>>7))return -1;part=(part<<7)|(c&127);if(c&128)continue;
  if(!index){unsigned first=part<40?0:part<80?1:2;n=snprintf(out+used,capacity-used,"%u.%u",first,part-first*40);}
  else n=snprintf(out+used,capacity-used,".%u",part);
  if(n<0||(size_t)n>=capacity-used)return -1;used+=(size_t)n;part=0;index++;
 }return (v.b[v.n-1]&128)?-1:0;
}
enum { SNMP_REQUEST_NOT_SENT=-3, SNMP_REQUEST_REJECTED=-2, SNMP_REQUEST_NO_REPLY=-1 };

static int response(const unsigned char *b,size_t n,uint32_t id,int version,binding *out,int limit){
 reader root={b,n,0},r;item x,pdu,list;int ok,count=0;
 if(next(&root,&x)||x.tag!=48||root.p!=n)return -1;r=(reader){x.b,x.n,0};
 if(next(&r,&x)||integer(x,&ok)!=version||!ok)return -1;
 if(next(&r,&x)||x.tag!=4||x.n!=6||memcmp(x.b,"public",6))return -1;
 if(next(&r,&pdu)||pdu.tag!=0xa2||r.p!=r.n)return -1;r=(reader){pdu.b,pdu.n,0};
 if(next(&r,&x)||integer(x,&ok)!=id||!ok)return -1;
 if(next(&r,&x))return -1;
 int64_t status=integer(x,&ok);
 if(!ok||status<0)return -1;
 if(next(&r,&x))return -1;
 int64_t error_index=integer(x,&ok);
 if(!ok||error_index<0||(!status&&error_index))return -1;
 if(next(&r,&list)||list.tag!=48||r.p!=r.n)return -1;r=(reader){list.b,list.n,0};
 while(r.p<r.n){reader row;item key;if(count==limit||next(&r,&x)||x.tag!=48)return -1;row=(reader){x.b,x.n,0};
  if(next(&row,&key)||oid_text(key,out[count].oid,sizeof(out[count].oid))||next(&row,&out[count].value)||row.p!=row.n)return -1;count++;
 }return status>0?SNMP_REQUEST_REJECTED:count;
}
static int request(SOCKET sock,int version,unsigned operation,uint32_t id,const char **oids,int n,unsigned char *reply,size_t size,binding *values,int cap,unsigned long long deadline,unsigned reply_timeout_ms){
 ber bindings={0},pdu={0},packet={0},message={0};int received;struct timeval wait;fd_set set;
 for(int i=0;i<n;i++){ber row={0};if(oid(&row,oids[i])||tlv(&row,5,NULL,0)||tlv(&bindings,48,row.b,row.n))return SNMP_REQUEST_NOT_SENT;}
 if(number(&pdu,id)||number(&pdu,0)||number(&pdu,0)||tlv(&pdu,48,bindings.b,bindings.n))return SNMP_REQUEST_NOT_SENT;
 if(number(&message,version)||tlv(&message,4,"public",6)||tlv(&message,operation,pdu.b,pdu.n)||tlv(&packet,48,message.b,message.n))return SNMP_REQUEST_NOT_SENT;
 if(now_ms()>=deadline||send(sock,(const char *)packet.b,(int)packet.n,0)!=(int)packet.n)return SNMP_REQUEST_NOT_SENT;
 for(;;){unsigned long long now=now_ms(),remaining;if(now>=deadline)return SNMP_REQUEST_NO_REPLY;remaining=deadline-now;if(remaining>reply_timeout_ms)remaining=reply_timeout_ms;
  wait.tv_sec=(long)(remaining/1000);wait.tv_usec=(long)(remaining%1000)*1000;FD_ZERO(&set);FD_SET(sock,&set);
  if(select((int)sock+1,&set,NULL,NULL,&wait)<=0)return SNMP_REQUEST_NO_REPLY;
  received=recv(sock,(char *)reply,(int)size,0);if(received<=0)return SNMP_REQUEST_NO_REPLY;
  int count=response(reply,(size_t)received,id,version,values,cap);if(count!=SNMP_REQUEST_NO_REPLY)return count;
 }
}

/* Telemetry retains GETNEXT; cancellation alone uses the EPSON-CTRL GET. */
static int query(SOCKET sock,int version,uint32_t id,const char **oids,int n,unsigned char *reply,size_t size,binding *values,int cap,unsigned long long deadline){
 return request(sock,version,0xa1,id,oids,n,reply,size,values,cap,deadline,700);
}

escputil_cancel_result escputil_cancel_snmp(const char *host,char *error,size_t capacity){
 struct addrinfo hints={0},*addresses=NULL,*a;SOCKET sock=INVALID_SOCKET;
 escputil_cancel_result result=ESCPUTIL_CANCEL_FAILED;
 unsigned char reply[4096];binding value;unsigned long long deadline=now_ms()+3000;
 uint32_t id=(uint32_t)(now_ms()&0x3fffffff)+1;
 const char *command="1.3.6.1.4.1.1248.1.2.2.44.1.1.2.1.114.115.1.0.1";
#ifdef _WIN32
 WSADATA w;if(WSAStartup(MAKEWORD(2,2),&w)){snprintf(error,capacity,"Network cancellation: WSAStartup failed");return result;}
#endif
 snprintf(error,capacity,"Network cancellation request could not be sent (SNMP v1, UDP 161).");
 hints.ai_socktype=SOCK_DGRAM;hints.ai_family=AF_UNSPEC;
 if(getaddrinfo(host,"161",&hints,&addresses)){snprintf(error,capacity,"Network cancellation: cannot resolve printer address");goto done;}
 for(a=addresses;a;a=a->ai_next){
  sock=socket(a->ai_family,a->ai_socktype,a->ai_protocol);if(sock==INVALID_SOCKET)continue;
  if(!connect(sock,a->ai_addr,(int)a->ai_addrlen))break;
  close_socket(sock);sock=INVALID_SOCKET;
 }
 if(sock==INVALID_SOCKET)goto done;
 /* This GET has a documented command side effect: rs / initialize. It is
  * never sent from telemetry and never automatically retried after timeout. */
 int count=request(sock,0,0xa0,id,&command,1,reply,sizeof reply,&value,1,deadline,3000);
 if(count==SNMP_REQUEST_NOT_SENT)goto done;
 if(count==SNMP_REQUEST_REJECTED){
  snprintf(error,capacity,"The printer rejected the network cancellation request (SNMP v1, UDP 161).");
  goto done;
 }
 result=ESCPUTIL_CANCEL_UNCONFIRMED;
 snprintf(error,capacity,"Network cancellation request sent. The printer did not confirm receipt (SNMP v1, UDP 161).");
 if(count==1&&!strcmp(value.oid,command)&&value.value.tag==4){
  size_t skip=value.value.n&&value.value.b[0]==0?1:0;
  if(value.value.n==skip+10&&!memcmp(value.value.b+skip,"rs:01:OK;\f",10))result=ESCPUTIL_CANCEL_ACCEPTED;
 }
done:
 if(addresses)freeaddrinfo(addresses);if(sock!=INVALID_SOCKET)close_socket(sock);
#ifdef _WIN32
 WSACleanup();
#endif
 return result;
}

typedef struct {char index[96],name[96];int64_t type,capacity,level,colorant;} supply;
typedef struct {int index;char name[96];} colorant;
static int generic_name(const char *name){
 char key[32];size_t used=0;
 for(;*name;name++)if(!isspace((unsigned char)*name)){
  if(used+1>=sizeof key)return 0;key[used++]=(char)tolower((unsigned char)*name);
 }
 key[used]=0;return !used||!strcmp(key,"ink")||!strcmp(key,"inkcartridge");
}
static int read_colorants(SOCKET sock,int version,uint32_t *id,colorant *colors,int cap,unsigned long long deadline){
 const char *base="1.3.6.1.2.1.43.12.1.1.4.1",*prefix="1.3.6.1.2.1.43.12.1.1.4.1.";
 char cursor[256];int used=0;snprintf(cursor,sizeof cursor,"%s",base);
 for(int step=0;step<65&&used<cap&&now_ms()<deadline;step++){
  unsigned char reply[8192];binding value;const char *oidv=cursor;
  int count=query(sock,version,++*id,&oidv,1,reply,sizeof reply,&value,1,deadline);
  if(count!=1||strncmp(value.oid,prefix,strlen(prefix))||!strcmp(value.oid,cursor))break;
  snprintf(cursor,sizeof cursor,"%s",value.oid);
  if(value.value.tag==4&&value.value.n){
   const char *suffix=strrchr(value.oid,'.');char *end;long index=strtol(suffix+1,&end,10);
   if(*end||index<0||index>INT32_MAX)continue;
   size_t n=value.value.n;if(n>=sizeof colors[used].name)n=sizeof colors[used].name-1;
   colors[used].index=(int)index;memcpy(colors[used].name,value.value.b,n);colors[used].name[n]=0;used++;
  }
 }
 return used;
}
static int generic_supplies(SOCKET sock,int version,uint32_t *id,escputil_status *s,unsigned long long deadline){
 static const int allcols[]={3,5,6,8,9};
 for(int plan=0;plan<2&&now_ms()<deadline;plan++){
  supply rows[64];colorant colors[64];int used=0,color_count=0,ncols=plan?4:5;
  const int *cols=allcols+(plan?1:0);char cursors[5][256];memset(rows,0,sizeof rows);
  for(int j=0;j<ncols;j++)snprintf(cursors[j],sizeof cursors[j],"1.3.6.1.2.1.43.11.1.1.%d",cols[j]);
  for(int step=0;step<33&&now_ms()<deadline;step++){
   unsigned char reply[8192];binding values[5];const char *oids[5];int advanced=0;
   for(int j=0;j<ncols;j++)oids[j]=cursors[j];
   int count=query(sock,version,++*id,oids,ncols,reply,sizeof reply,values,5,deadline);
   if(count!=ncols)break;
   for(int j=0;j<ncols;j++){
    char prefix[64];snprintf(prefix,sizeof prefix,"1.3.6.1.2.1.43.11.1.1.%d.",cols[j]);size_t plen=strlen(prefix);
    if(strncmp(values[j].oid,prefix,plen)||!strcmp(values[j].oid,cursors[j]))continue;
    const char *index=values[j].oid+plen;int row=0,ok=0;while(row<used&&strcmp(rows[row].index,index))row++;
    if(row==used){
     if(used==64||strlen(index)>=sizeof rows[row].index)continue;
     strcpy(rows[row].index,index);rows[row].capacity=rows[row].level=rows[row].colorant=-1;used++;
    }
    int64_t v=integer(values[j].value,&ok);
    if(cols[j]==3&&ok)rows[row].colorant=v;
    if(cols[j]==5&&ok)rows[row].type=v;
    if(cols[j]==6&&values[j].value.tag==4){
     size_t n=values[j].value.n;if(n>=sizeof rows[row].name)n=sizeof rows[row].name-1;
     memcpy(rows[row].name,values[j].value.b,n);rows[row].name[n]=0;
    }
    if(cols[j]==8&&ok)rows[row].capacity=v;if(cols[j]==9&&ok)rows[row].level=v;
    strcpy(cursors[j],values[j].oid);advanced++;
   }if(!advanced)break;
  }
  int needs_colors=0;
  for(int i=0;i<used;i++)if((rows[i].type==5||rows[i].type==6)&&rows[i].colorant>=0&&generic_name(rows[i].name))needs_colors=1;
  if(needs_colors){
   color_count=read_colorants(sock,version,id,colors,64,deadline);
   if(!color_count)color_count=read_colorants(sock,1-version,id,colors,64,deadline);
  }
  s->count=0;s->state=-1;
  for(int i=0;i<used&&s->count<32;i++)if(rows[i].type==5||rows[i].type==6){
   escputil_ink *ink=&s->ink[s->count++];const char *name=rows[i].name;
   if(generic_name(name))for(int j=0;j<color_count;j++)if(rows[i].colorant==colors[j].index){name=colors[j].name;break;}
   if(*name)snprintf(ink->name,sizeof ink->name,"%s",name);else snprintf(ink->name,sizeof ink->name,"Ink %s",rows[i].index);
   ink->percent=rows[i].capacity>0&&rows[i].level>=0?(int)((100*rows[i].level+rows[i].capacity/2)/rows[i].capacity):-1;
   if(ink->percent>100)ink->percent=100;
  }
  if(s->count)return s->count;
 }
 return 0;
}
static int named_inks(const escputil_status *s){
 int n=0;for(int i=0;i<s->count;i++)if(strncmp(s->ink[i].name,"Ink ",4)&&!generic_name(s->ink[i].name))n++;return n;
}
static int measured_inks(const escputil_status *s){
 int n=0;for(int i=0;i<s->count;i++)if(s->ink[i].percent>=0)n++;return n;
}
int escputil_query_snmp_expected(const char *host,escputil_status *s,int expected,char *err,size_t errlen){
 escputil_status epson={0},candidate={0};
 struct addrinfo hints={0},*addresses=NULL,*a;SOCKET sock=INVALID_SOCKET;unsigned long long deadline=now_ms()+8000;uint32_t id=101;int result=-1;
#ifdef _WIN32
 WSADATA w;if(WSAStartup(MAKEWORD(2,2),&w)){snprintf(err,errlen,"SNMP: WSAStartup failed");return -1;}
#endif
 hints.ai_socktype=SOCK_DGRAM;hints.ai_family=AF_UNSPEC;
 if(getaddrinfo(host,"161",&hints,&addresses)){snprintf(err,errlen,"SNMP: cannot resolve printer address");goto done;}
 for(a=addresses;a;a=a->ai_next){sock=socket(a->ai_family,a->ai_socktype,a->ai_protocol);if(sock==INVALID_SOCKET)continue;if(!connect(sock,a->ai_addr,(int)a->ai_addrlen))break;close_socket(sock);sock=INVALID_SOCKET;}
 if(sock==INVALID_SOCKET){snprintf(err,errlen,"SNMP: cannot open UDP endpoint");goto done;}
 for(int version=0;version<=1;version++){
  unsigned char reply[8192];binding value;const char *oidv="1.3.6.1.4.1.1248.1.2.2.1.1.1.4";
  int count=query(sock,version,++id,&oidv,1,reply,sizeof reply,&value,1,deadline);
  const char *prefix="1.3.6.1.4.1.1248.1.2.2.1.1.1.4.";
  if(count==1&&value.value.tag==4&&!strncmp(value.oid,prefix,strlen(prefix))&&
     !escputil_decode_bdc(value.value.b,value.value.n,&epson)&&epson.count){
   if(epson.count>=expected&&named_inks(&epson)==epson.count){*s=epson;result=0;goto done;}
   break;
  }
 }
 /* Use the device's own supply/colorant names for new BDC kinds, as in the
  * network implementation already used by this project's companion frontend.
  * Preserve BDC levels if a generic table is incomplete or loses information. */
 for(int version=0;version<=1&&now_ms()<deadline;version++){
  if(generic_supplies(sock,version,&id,&candidate,deadline)&&
     (!epson.count||(candidate.count>=epson.count&&named_inks(&candidate)>=named_inks(&epson)&&measured_inks(&candidate)>=measured_inks(&epson)))){
   if(epson.count&&epson.state>=0)candidate.state=epson.state;
   *s=candidate;result=0;goto done;
  }
 }
 if(epson.count){*s=epson;result=0;goto done;}
 snprintf(err,errlen,"SNMP: no usable ink levels returned; check public read access on UDP 161");
done:
 if(addresses)freeaddrinfo(addresses);if(sock!=INVALID_SOCKET)close_socket(sock);
#ifdef _WIN32
 WSACleanup();
#endif
 return result;
}

int escputil_query_snmp(const char *host,escputil_status *s,char *err,size_t errlen){
 return escputil_query_snmp_expected(host,s,0,err,errlen);
}
