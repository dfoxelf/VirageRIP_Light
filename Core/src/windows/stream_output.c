/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Native Windows streaming adapter. GPL-3.0-only.
 * Two fixed buffers; one render thread and one owning transport thread.
 * No page spool and no dynamically growing output queue.
 */
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <winspool.h>
#include "stream_output.h"
#include "usb_devices.h"
#include "compat/windows_compat.h"

enum { TCP_SEND_TIMEOUT_MS = 60000 };

struct tirage_stream {
 CRITICAL_SECTION lock;CONDITION_VARIABLE changed;HANDLE thread,cancel_event;
 unsigned char *buffers[2];size_t lengths[2],capacity,used;
 int states[2],producer,consumer,done,prefill;
 volatile LONG abort,error,source_row;
 const char *error_operation;
 char *file,*printer,*host,*port,*usb,*title;
 ULONGLONG last_publish,produced,sent,wait_ms,underflows;
 LONG first_send_row;int sent_once;
};
static tirage_stream *active_stream;
static BOOL WINAPI console_cancel(DWORD kind) {
 if(kind!=CTRL_C_EVENT && kind!=CTRL_BREAK_EVENT && kind!=CTRL_CLOSE_EVENT)return FALSE;
 tirage_stream *s=active_stream;
 if(s){InterlockedExchange(&s->abort,1);WakeAllConditionVariable(&s->changed);return TRUE;}
 return FALSE;
}
static void fail_at(tirage_stream *s,DWORD error,const char *operation) {
 EnterCriticalSection(&s->lock);
 if(!s->error){s->error=(LONG)(error?error:ERROR_WRITE_FAULT);s->error_operation=operation;}
 LeaveCriticalSection(&s->lock);
 InterlockedExchange(&s->abort,1);WakeAllConditionVariable(&s->changed);
}
static void fail(tirage_stream *s,DWORD error) {fail_at(s,error,"output");}
static int describe_error(tirage_stream *s,char *message,size_t capacity) {
 DWORD code;const char *operation;
 EnterCriticalSection(&s->lock);code=(DWORD)s->error;operation=s->error_operation;LeaveCriticalSection(&s->lock);
 if(!code){if(capacity)message[0]=0;return 0;}
 wchar_t wide[512];char *detail=NULL;
 if(FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM|FORMAT_MESSAGE_IGNORE_INSERTS,NULL,code,0,wide,512,NULL)) {
  detail=tirage_utf8(wide);
  if(detail){size_t n=strlen(detail);while(n&&(detail[n-1]=='\r'||detail[n-1]=='\n'))detail[--n]=0;}
 }
 if(s->host)snprintf(message,capacity,"TCP %s:%s %s failed (error %lu)%s%s",s->host,s->port,operation?operation:"output",(unsigned long)code,detail?": ":"",detail?detail:"");
 else snprintf(message,capacity,"%s output failed (error %lu)%s%s",s->usb?"USB":s->printer?"Windows RAW":"File",(unsigned long)code,detail?": ":"",detail?detail:"");
 free(detail);return 1;
}
static int cancellation_requested(tirage_stream *s) {
 return s->cancel_event && WaitForSingleObject(s->cancel_event,0)==WAIT_OBJECT_0;
}
int tirage_stream_failed(tirage_stream *s) {
 return cancellation_requested(s)||InterlockedCompareExchange(&s->abort,0,0)||InterlockedCompareExchange(&s->error,0,0);
}
void tirage_stream_source_row(tirage_stream *s,int row) {
 LONG old=InterlockedCompareExchange(&s->source_row,0,0);
 while(row>old){LONG result=InterlockedCompareExchange(&s->source_row,row,old);if(result==old)break;old=result;}
}
static int publish(tirage_stream *s) {
 if(!s->used)return 0;
 EnterCriticalSection(&s->lock);
 s->lengths[s->producer]=s->used;s->states[s->producer]=1;
 s->producer^=1;s->used=0;s->last_publish=GetTickCount64();
 WakeAllConditionVariable(&s->changed);LeaveCriticalSection(&s->lock);return 0;
}
void tirage_stream_write(void *context,const char *bytes,size_t length) {
 tirage_stream *s=context;
 while(length && !tirage_stream_failed(s)) {
  if(!s->used) {
   ULONGLONG start=GetTickCount64();
   EnterCriticalSection(&s->lock);
   while(s->states[s->producer] && !tirage_stream_failed(s))
    SleepConditionVariableCS(&s->changed,&s->lock,100);
   if(tirage_stream_failed(s)){LeaveCriticalSection(&s->lock);return;}
   s->states[s->producer]=3;LeaveCriticalSection(&s->lock);
   s->wait_ms+=GetTickCount64()-start;
  }
  size_t n=s->capacity-s->used;if(n>length)n=length;
  memcpy(s->buffers[s->producer]+s->used,bytes,n);
  s->used+=n;s->produced+=n;bytes+=n;length-=n;
  if(s->used==s->capacity)publish(s);
 }
 if(s->used && GetTickCount64()-s->last_publish>=20)publish(s);
}
typedef struct { FILE *file;int own_file;HANDLE printer,usb,usb_event;DWORD job;SOCKET socket;int wsa; } transport;
static int wait_tcp_writable(tirage_stream *s,SOCKET socket,ULONGLONG deadline) {
 while(!tirage_stream_failed(s)) {
  ULONGLONG now=GetTickCount64();
  if(now>=deadline)return WSAETIMEDOUT;
  long delay=(long)(deadline-now);
  if(delay>50)delay=50;
  struct timeval timeout={0,delay*1000};
  fd_set writable,exception;
  FD_ZERO(&writable);FD_SET(socket,&writable);
  FD_ZERO(&exception);FD_SET(socket,&exception);
  int ready=select(0,NULL,&writable,&exception,&timeout);
  if(ready==SOCKET_ERROR)return WSAGetLastError();
  if(ready>0){
   int error=0,len=sizeof error;
   if(getsockopt(socket,SOL_SOCKET,SO_ERROR,(char *)&error,&len)==SOCKET_ERROR)return WSAGetLastError();
   return error;
  }
 }
 return WSAEINTR;
}
static int transport_open(tirage_stream *s,transport *t) {
 memset(t,0,sizeof *t);t->socket=INVALID_SOCKET;
 if(s->file) {
  if(!strcmp(s->file,"-")){_setmode(_fileno(stdout),_O_BINARY);t->file=stdout;}
  else {t->file=fopen(s->file,"wb");t->own_file=1;}
  if(!t->file){fail(s,ERROR_OPEN_FAILED);return -1;}
 } else if(s->printer) {
  wchar_t *p=tirage_wide(s->printer),*title=tirage_wide(s->title);DOC_INFO_1W doc={title,NULL,L"RAW"};
  if(!p||!title){free(p);free(title);fail(s,ERROR_INVALID_NAME);return -1;}
  BOOL ok=OpenPrinterW(p,&t->printer,NULL);free(p);
  if(!ok){DWORD e=GetLastError();free(title);fail(s,e);return -1;}
  t->job=StartDocPrinterW(t->printer,1,(BYTE *)&doc);free(title);
  if(!t->job){fail(s,GetLastError());return -1;}
  /* Report the exact spooler identity to the owning GUI before transmission. */
  fprintf(stderr,"VIRAGE_SPOOL_JOB %lu\n",(unsigned long)t->job);fflush(stderr);
  if(!StartPagePrinter(t->printer)){fail(s,GetLastError());return -1;}
 } else if(s->usb) {
  wchar_t *path=tirage_wide(s->usb);
  if(!path){fail(s,ERROR_INVALID_NAME);return -1;}
  t->usb=CreateFileW(path,GENERIC_WRITE,FILE_SHARE_READ|FILE_SHARE_WRITE,NULL,OPEN_EXISTING,FILE_FLAG_OVERLAPPED,NULL);
  free(path);
  if(t->usb==INVALID_HANDLE_VALUE){t->usb=NULL;fail(s,GetLastError());return -1;}
  t->usb_event=CreateEventW(NULL,TRUE,FALSE,NULL);
  if(!t->usb_event){fail(s,GetLastError());return -1;}
 } else {
  WSADATA wsa;struct addrinfo hints={0},*addresses=NULL,*a;
  int error=WSAStartup(MAKEWORD(2,2),&wsa);if(error){fail_at(s,error,"startup");return -1;}t->wsa=1;
  hints.ai_family=AF_UNSPEC;hints.ai_socktype=SOCK_STREAM;hints.ai_protocol=IPPROTO_TCP;
  error=getaddrinfo(s->host,s->port,&hints,&addresses);if(error){fail_at(s,error,"name lookup");return -1;}
  DWORD connection_error=WSAEHOSTUNREACH;
  for(a=addresses;a&&!tirage_stream_failed(s);a=a->ai_next) {
   t->socket=socket(a->ai_family,a->ai_socktype,a->ai_protocol);
   if(t->socket==INVALID_SOCKET){connection_error=WSAGetLastError();continue;}
   u_long nonblocking=1;
   if(s->cancel_event && ioctlsocket(t->socket,FIONBIO,&nonblocking)==SOCKET_ERROR)
    connection_error=WSAGetLastError();
   else {
    if(connect(t->socket,a->ai_addr,(int)a->ai_addrlen)==0)break;
    connection_error=WSAGetLastError();
    if(s->cancel_event && connection_error==WSAEWOULDBLOCK) {
     connection_error=wait_tcp_writable(s,t->socket,GetTickCount64()+30000);
     if(!connection_error)break;
    }
   }
   closesocket(t->socket);t->socket=INVALID_SOCKET;
  }
  freeaddrinfo(addresses);
  if(t->socket==INVALID_SOCKET){if(!tirage_stream_failed(s))fail_at(s,connection_error,"connect");return -1;}
  DWORD timeout=TCP_SEND_TIMEOUT_MS;setsockopt(t->socket,SOL_SOCKET,SO_SNDTIMEO,(char *)&timeout,sizeof timeout);
 }
 return 0;
}
static int transport_write(tirage_stream *s,transport *t,const unsigned char *p,size_t bytes) {
 ULONGLONG deadline=GetTickCount64()+TCP_SEND_TIMEOUT_MS;
 while(bytes && !tirage_stream_failed(s)) {
  size_t n=bytes>65536?65536:bytes;DWORD written=0;
  if(t->file) {
   written=(DWORD)fwrite(p,1,n,t->file);
   if(written!=n){fail(s,ERROR_WRITE_FAULT);return -1;}
  } else if(t->printer) {
   if(!WritePrinter(t->printer,(void *)p,(DWORD)n,&written)){fail(s,GetLastError());return -1;}
  } else if(t->usb) {
   OVERLAPPED operation={0};operation.hEvent=t->usb_event;ResetEvent(t->usb_event);
   if(!WriteFile(t->usb,p,(DWORD)n,&written,&operation)) {
    DWORD error=GetLastError();
    if(error!=ERROR_IO_PENDING){fail(s,error);return -1;}
    ULONGLONG deadline=GetTickCount64()+30000;DWORD wait;
    do {wait=WaitForSingleObject(t->usb_event,100);} while(wait==WAIT_TIMEOUT && !tirage_stream_failed(s) && GetTickCount64()<deadline);
    if(wait!=WAIT_OBJECT_0||tirage_stream_failed(s)) {
     DWORD reason=tirage_stream_failed(s)?ERROR_OPERATION_ABORTED:ERROR_TIMEOUT;
     CancelIoEx(t->usb,&operation);
     if(GetOverlappedResult(t->usb,&operation,&written,TRUE)&&written<=n)s->sent+=written;
     if(!cancellation_requested(s))fail(s,reason);
     return -1;
    }
    if(!GetOverlappedResult(t->usb,&operation,&written,FALSE)){fail(s,GetLastError());return -1;}
   }
  } else {
   int result=send(t->socket,(const char *)p,(int)n,0);
   if(result<=0){
    DWORD error=result<0?WSAGetLastError():WSAECONNRESET;
    if(s->cancel_event && error==WSAEWOULDBLOCK){
     error=wait_tcp_writable(s,t->socket,deadline);
     if(!error)continue;
    }
    if(!tirage_stream_failed(s))fail_at(s,error,"send");
    return -1;
   }
   written=(DWORD)result;
   deadline=GetTickCount64()+TCP_SEND_TIMEOUT_MS;
  }
  if(!written||written>n){fail(s,ERROR_WRITE_FAULT);return -1;}
  p+=written;bytes-=written;s->sent+=written;
 }
 return tirage_stream_failed(s)?-1:0;
}
static void transport_close(tirage_stream *s,transport *t,int success) {
 if(t->file) {
  if(fflush(t->file))fail(s,ERROR_WRITE_FAULT);
  if(t->own_file && fclose(t->file))fail(s,ERROR_WRITE_FAULT);
 }
 if(t->printer) {
  if(success && !tirage_stream_failed(s)) {
   if(!EndPagePrinter(t->printer)||!EndDocPrinter(t->printer)){fail(s,GetLastError());AbortPrinter(t->printer);}
  } else if(t->job)AbortPrinter(t->printer);
  ClosePrinter(t->printer);
 }
 if(t->socket!=INVALID_SOCKET){
  if(cancellation_requested(s)){
   const struct linger discard={1,0};
   setsockopt(t->socket,SOL_SOCKET,SO_LINGER,(const char *)&discard,sizeof discard);
  }else shutdown(t->socket,SD_SEND);
  closesocket(t->socket);
 }
 if(t->usb)CloseHandle(t->usb);
 if(t->usb_event)CloseHandle(t->usb_event);
 if(t->wsa)WSACleanup();
}
static DWORD WINAPI sender(void *context) {
 tirage_stream *s=context;transport t;int opened=0;
 memset(&t,0,sizeof t);t.socket=INVALID_SOCKET;
 EnterCriticalSection(&s->lock);
 while(!tirage_stream_failed(s) && !s->done && ((s->states[0]==1)+(s->states[1]==1))<s->prefill)
  SleepConditionVariableCS(&s->changed,&s->lock,100);
 LeaveCriticalSection(&s->lock);
 while(!tirage_stream_failed(s)) {
  EnterCriticalSection(&s->lock);
  int waited=0;
  while(s->states[s->consumer]!=1 && !s->done && !tirage_stream_failed(s)) {
   if(!waited){s->underflows++;waited=1;}
   SleepConditionVariableCS(&s->changed,&s->lock,100);
  }
  if(tirage_stream_failed(s)||s->states[s->consumer]!=1){LeaveCriticalSection(&s->lock);break;}
  int index=s->consumer;size_t length=s->lengths[index];s->states[index]=2;
  LeaveCriticalSection(&s->lock);
  if(!opened){if(transport_open(s,&t)<0)break;opened=1;}
  if(!s->sent_once){s->first_send_row=InterlockedCompareExchange(&s->source_row,0,0);s->sent_once=1;}
  if(transport_write(s,&t,s->buffers[index],length)<0)break;
  EnterCriticalSection(&s->lock);s->states[index]=0;s->consumer^=1;
  WakeAllConditionVariable(&s->changed);LeaveCriticalSection(&s->lock);
 }
 transport_close(s,&t,!tirage_stream_failed(s));return 0;
}
tirage_stream *tirage_stream_open_named_cancelable(const char *file,const char *printer,const char *host,const char *usb,
 const char *port,const char *title,size_t buffer_bytes,int prefill,void *cancel_event,char *err,size_t errlen) {
 if((!!file+!!printer+!!host+!!usb)!=1 || buffer_bytes<4096 || buffer_bytes>16*1024*1024 || prefill<1 || prefill>2){snprintf(err,errlen,"Choose exactly one output and valid buffer policy");return NULL;}
 char *end;long pn=strtol(port?port:"9100",&end,10);
 if(*end||pn<1||pn>65535){snprintf(err,errlen,"Invalid TCP port");return NULL;}
 tirage_stream *s=calloc(1,sizeof *s);if(!s)return NULL;
 s->buffers[0]=malloc(buffer_bytes);s->buffers[1]=malloc(buffer_bytes);
 s->file=file?strdup(file):NULL;s->printer=printer?strdup(printer):NULL;
 s->host=host?strdup(host):NULL;s->port=strdup(port?port:"9100");
 s->usb=usb?tirage_resolve_usb(usb,err,errlen):NULL;
 s->title=strdup(title?title:"VirageRIP Light streaming");
 s->capacity=buffer_bytes;s->prefill=prefill;s->source_row=-1;s->first_send_row=-1;s->last_publish=GetTickCount64();
 s->cancel_event=cancel_event;
 if(!s->buffers[0]||!s->buffers[1]||!s->title||!s->port||(file&&!s->file)||(printer&&!s->printer)||(host&&!s->host)||(usb&&!s->usb)) {
  free(s->buffers[0]);free(s->buffers[1]);free(s->file);free(s->printer);free(s->host);free(s->port);free(s->usb);free(s->title);free(s);return NULL;
 }
 InitializeCriticalSection(&s->lock);InitializeConditionVariable(&s->changed);
 active_stream=s;SetConsoleCtrlHandler(console_cancel,TRUE);
 s->thread=CreateThread(NULL,0,sender,s,0,NULL);
 if(!s->thread){snprintf(err,errlen,"Cannot create sender thread");active_stream=NULL;SetConsoleCtrlHandler(console_cancel,FALSE);DeleteCriticalSection(&s->lock);free(s->buffers[0]);free(s->buffers[1]);free(s->file);free(s->printer);free(s->host);free(s->port);free(s->usb);free(s->title);free(s);return NULL;}
 return s;
}
int tirage_stream_finish_error(tirage_stream *s,int success,char *error,size_t error_size) {
 if(error&&error_size)error[0]=0;
 if(success && !tirage_stream_failed(s))publish(s);else InterlockedExchange(&s->abort,1);
 EnterCriticalSection(&s->lock);s->done=1;WakeAllConditionVariable(&s->changed);LeaveCriticalSection(&s->lock);
 if(InterlockedCompareExchange(&s->abort,0,0))CancelSynchronousIo(s->thread);
 WaitForSingleObject(s->thread,INFINITE);CloseHandle(s->thread);
 SetConsoleCtrlHandler(console_cancel,FALSE);active_stream=NULL;
 int failed=tirage_stream_failed(s);
 if(failed) {
  char message[1024];int have_error=describe_error(s,message,sizeof message);
  if(error&&error_size)snprintf(error,error_size,"%s",have_error?message:"");
  else if(have_error)fprintf(stderr,"stream: %s\n",message);
 }
 fprintf(stderr,"STREAM buffers=2 buffer_bytes=%zu output_capacity=%zu produced=%llu sent=%llu producer_wait_ms=%llu underflows=%llu first_send_source_row=%ld error=%ld cancelled=%ld\n",s->capacity,2*s->capacity,s->produced,s->sent,s->wait_ms,s->underflows,s->first_send_row,s->error,cancellation_requested(s)?1L:s->abort);
 DeleteCriticalSection(&s->lock);free(s->buffers[0]);free(s->buffers[1]);free(s->file);free(s->printer);free(s->host);free(s->port);free(s->usb);free(s->title);free(s);
 return failed?-1:0;
}

tirage_stream *tirage_stream_open_named(const char *file,const char *printer,const char *host,const char *usb,
 const char *port,const char *title,size_t buffer_bytes,int prefill,char *err,size_t errlen) {
 return tirage_stream_open_named_cancelable(file,printer,host,usb,port,title,buffer_bytes,prefill,NULL,err,errlen);
}

tirage_stream *tirage_stream_open(const char *file,const char *printer,const char *host,const char *usb,
 const char *port,size_t bytes,int prefill,char *err,size_t errlen) {
 return tirage_stream_open_named(file,printer,host,usb,port,NULL,bytes,prefill,err,errlen);
}

int tirage_stream_finish(tirage_stream *s,int success) {
 return tirage_stream_finish_error(s,success,NULL,0);
}
