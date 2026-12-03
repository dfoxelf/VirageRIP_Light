/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifdef NDEBUG
#undef NDEBUG
#endif
/* Test the actual library's internal packet reader, not a duplicate parser. */
#include "d4lib.c"
#include <assert.h>
static unsigned char input[1024],output[1024];static int pos,size,used,zero_writes;
static int emulate,entry,packets,bad_opcode;static unsigned char pending[1024];static int pending_size;
static void queue_reply(unsigned cmd,const unsigned char *extra,int len){
 unsigned char h[]={0,0,0,(unsigned char)(8+len),1,0,(unsigned char)(cmd|128),0};
 if(bad_opcode)h[6]=0x88;
 assert(size+8+len<=sizeof input);memcpy(input+size,h,8);size+=8;if(len){memcpy(input+size,extra,len);size+=len;}
}
static void exchange(void){
 static const unsigned char entry_cmd[]={0,0,0,27,1,'@','E','J','L',' ','1','2','8','4','.','4',10,'@','E','J','L',10,'@','E','J','L',10};
 if(!entry){if(pending_size<sizeof entry_cmd)return;assert(pending_size==sizeof entry_cmd&&!memcmp(pending,entry_cmd,sizeof entry_cmd));
  {const unsigned char ack[]={0,0,0,8,1,0,127,0};memcpy(input,ack,sizeof ack);size=sizeof ack;pos=0;}entry=1;pending_size=0;packets++;return;}
 if(pending_size<6)return;int n=pending[2]*256+pending[3];assert(n>=6&&n<=sizeof pending);if(pending_size<n)return;
 assert(pending_size==n);packets++;
 if(!pending[0]&&!pending[1]){switch(pending[6]){
  case 0:{const unsigned char extra[]={16};assert(n==8&&pending[7]==16);queue_reply(0,extra,1);break;}
  case 9:{unsigned char extra[11]={2,'E','P','S','O','N','-','C','T','R','L'};assert(n==17&&!memcmp(pending+7,"EPSON-CTRL",10));queue_reply(9,extra,11);break;}
  case 1:{const unsigned char extra[]={2,2,16,0,16,0,0,0};assert(n==17&&pending[7]==2&&pending[8]==2);queue_reply(1,extra,8);break;}
  case 4:{const unsigned char extra[]={2,2,0,1};assert(n==13);queue_reply(4,extra,4);break;}
  case 3:case 2:{const unsigned char extra[]={2,2};queue_reply(pending[6],extra,2);break;}
  case 8:queue_reply(8,NULL,0);break;
  default:assert(0);
 }}else{
  const unsigned char status[]={'@','B','D','C',' ','S','T','2',13,10,12,0,15,10,3,1,0,23,3,0,55,4,0,110};
  const unsigned char header[]={2,2,0,30,0,1};const unsigned char request[]={'s','t',1,0,1};
  assert(n==11&&pending[0]==2&&pending[1]==2&&pending[5]==1&&!memcmp(pending+6,request,5));
  assert(size+30<=sizeof input);memcpy(input+size,header,6);size+=6;memcpy(input+size,status,sizeof status);size+=sizeof status;
 }pending_size=0;
}
int d4_platform_read(int fd,void *data,unsigned int count){(void)fd;if(pos==size)return 0;if(count>2)count=2;if((int)count>size-pos)count=size-pos;memcpy(data,input+pos,count);pos+=(int)count;return (int)count;}
int d4_platform_write(int fd,const void *data,unsigned int count){(void)fd;if(zero_writes)return 0;if(count>2)count=2;assert(used+(int)count<=sizeof output);memcpy(output+used,data,count);used+=(int)count;if(emulate){assert(pending_size+(int)count<=sizeof pending);memcpy(pending+pending_size,data,count);pending_size+=(int)count;exchange();}return (int)count;}
int d4_platform_time(struct timeval *v,void *u){static long tick;(void)u;tick+=10;v->tv_sec=tick/1000;v->tv_usec=(tick%1000)*1000;return 0;}
void d4_platform_sleep(long us){(void)us;}
static int is_status(const unsigned char *data){return !memcmp(data,"@BDC ST2\r\n",10);}
int main(void){
 unsigned char result[10];const unsigned char value[]={1,2,3,4,5,6,7};setDebug(0);
 assert(SafeWrite(0,value,sizeof value)==sizeof value);assert(used==sizeof value&&!memcmp(output,value,sizeof value));
 zero_writes=1;assert(SafeWrite(0,value,sizeof value)==-1);zero_writes=0;
 {const unsigned char packet[]={2,2,0,9,0,1,10,20,30};memcpy(input,packet,sizeof packet);size=sizeof packet;pos=0;
  assert(_readData(0,2,result,sizeof result)==3&&!memcmp(result,packet+6,3));}
 {const unsigned char packet[]={2,2,0xff,0xff,0,1};memcpy(input,packet,sizeof packet);size=sizeof packet;pos=0;memset(result,0x55,sizeof result);
  assert(_readData(0,2,result,sizeof result)==-1);for(int i=0;i<sizeof result;i++)assert(result[i]==0x55);}
 {const unsigned char packet[]={3,3,0,9,0,1,10,20,30};memcpy(input,packet,sizeof packet);size=sizeof packet;pos=0;assert(_readData(0,2,result,sizeof result)==-1);}
 assert(GetSocketID(0,"012345678901234567890123456789012345678901")==0);
 {unsigned char reply[100]={0};const unsigned char cmd[]={'s','t',1,0,1};int snd=4096,rcv=4096;
  pos=size=used=0;emulate=1;assert(EnterIEEE(0)==1);assert(Init(0)==1);assert(GetSocketID(0,"EPSON-CTRL")==2);
  assert(OpenChannel(0,2,&snd,&rcv)==1);assert(writeAndReadData(0,2,cmd,sizeof cmd,1,reply,sizeof reply,&snd,&rcv,is_status)==24);
  assert(!memcmp(reply,"@BDC ST2\r\n",10)&&reply[17]==23);assert(CloseChannel(0,2)==1);assert(Exit(0)==1);assert(packets==9&&pending_size==0);
  bad_opcode=1;assert(CloseChannel(0,2)==-1);bad_opcode=0;
 }
 puts("d4lib: partial writes, packet bounds, channel checks and complete EPSON-CTRL session passed");return 0;
}
