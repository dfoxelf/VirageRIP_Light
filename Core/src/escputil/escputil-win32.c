/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Windows transport only. Command dispatch and D4 sessions live in escputil.c. */
#include <windows.h>
#include <winioctl.h>
#include <usbprint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include "usb_devices.h"
#include "escputil-win32.h"
#include "stream_output.h"
#include "d4-win32.h"

static int transfer(HANDLE h,int writing,void *buffer,DWORD size,DWORD *done,DWORD timeout){
 OVERLAPPED ov={0};BOOL ok;DWORD err;
 ov.hEvent=CreateEventW(NULL,TRUE,FALSE,NULL);if(!ov.hEvent)return 0;
 *done=0;ok=writing?WriteFile(h,buffer,size,done,&ov):ReadFile(h,buffer,size,done,&ov);
 if(!ok){err=GetLastError();if(err!=ERROR_IO_PENDING){CloseHandle(ov.hEvent);return 0;}
  if(WaitForSingleObject(ov.hEvent,timeout)!=WAIT_OBJECT_0){
   CancelIoEx(h,&ov);
   /* OVERLAPPED and buffer must remain alive until cancellation completes. */
   GetOverlappedResult(h,&ov,done,TRUE);CloseHandle(ov.hEvent);SetLastError(ERROR_TIMEOUT);return 0;
  }
  ok=GetOverlappedResult(h,&ov,done,FALSE);
 }
 CloseHandle(ov.hEvent);return ok!=0;
}

static HANDLE active_usb=INVALID_HANDLE_VALUE;
static ULONGLONG io_deadline;
/* USBPRINT reads are transfers, not POSIX byte reads. Receive a complete
 * transfer before serving the six-byte D4 header and its payload separately. */
static unsigned char usb_rx[65536];
static DWORD usb_rx_position,usb_rx_length;
static FILE *io_trace;
static void trace_bytes(const char *direction,const void *data,DWORD count){
 if(!io_trace||!count)return;
 fprintf(io_trace,"%llu %s %lu ",GetTickCount64(),direction,(unsigned long)count);
 for(DWORD i=0;i<count;i++)fprintf(io_trace,"%02X",((const unsigned char *)data)[i]);
 fputc('\n',io_trace);fflush(io_trace);
}
/* d4lib owns framing and credits; these callbacks own only Windows I/O. */
int d4_platform_read(int fd,void *data,unsigned int count){
 DWORD done=0;ULONGLONG now=GetTickCount64();(void)fd;
 if(!count)return 0;
 if(usb_rx_position<usb_rx_length){
  DWORD available=usb_rx_length-usb_rx_position;if(count>available)count=available;
  memcpy(data,usb_rx+usb_rx_position,count);usb_rx_position+=count;return (int)count;
 }
 if(active_usb==INVALID_HANDLE_VALUE||now>=io_deadline){errno=ENODEV;return -1;}
 DWORD wait=(DWORD)(io_deadline-now);if(wait>100)wait=100;
 if(!transfer(active_usb,0,usb_rx,sizeof usb_rx,&done,wait)){
  DWORD failure=GetLastError();
  if(io_trace){fprintf(io_trace,"read_failed done=%lu error=%lu\n",(unsigned long)done,failure);fflush(io_trace);}
  if(failure==ERROR_TIMEOUT){errno=0;return 0;}errno=ENODEV;return -1;
 }
 trace_bytes("read",usb_rx,done);usb_rx_position=0;usb_rx_length=done;
 if(count>done)count=done;
 memcpy(data,usb_rx,count);usb_rx_position=count;return (int)count;
}
int d4_platform_write(int fd,const void *data,unsigned int count){
 DWORD done=0;ULONGLONG now=GetTickCount64();(void)fd;
 if(active_usb==INVALID_HANDLE_VALUE||now>=io_deadline){errno=ENODEV;return -1;}
 if(!transfer(active_usb,1,(void *)data,count,&done,(DWORD)(io_deadline-now))){errno=ENODEV;return -1;}
 trace_bytes("write",data,done);return (int)done;
}
int d4_platform_time(struct timeval *v,void *unused){ULONGLONG t=GetTickCount64();(void)unused;v->tv_sec=(long)(t/1000);v->tv_usec=(long)(t%1000)*1000;return 0;}
void d4_platform_sleep(long us){if(us>0)Sleep((DWORD)((us+999)/1000));}

int escputil_win32_open(const char *selector,int exclusive,char *error,size_t capacity){
 char *path;wchar_t *wide;int n;
 if(active_usb!=INVALID_HANDLE_VALUE)return 0;
 path=tirage_resolve_usb(selector,error,capacity);if(!path)return -1;
 n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,NULL,0);
 wide=calloc(n?n:1,sizeof(wchar_t));
 if(!wide||!n){free(path);free(wide);snprintf(error,capacity,"Invalid USB path");return -1;}
 MultiByteToWideChar(CP_UTF8,0,path,-1,wide,n);free(path);
 active_usb=CreateFileW(wide,GENERIC_READ|GENERIC_WRITE,exclusive?0:FILE_SHARE_READ|FILE_SHARE_WRITE,
                      NULL,OPEN_EXISTING,FILE_FLAG_OVERLAPPED,NULL);free(wide);
 if(active_usb==INVALID_HANDLE_VALUE){snprintf(error,capacity,"Cannot open USBPRINT (Windows error %lu)",GetLastError());return -1;}
 {const char *path=getenv("VIRAGE_DEVICE_TRACE");if(path&&*path)io_trace=fopen(path,"wb");}
 usb_rx_position=usb_rx_length=0;io_deadline=GetTickCount64()+8000;
 return 0;
}
/* A USB class control transfer clears the device receive buffer; writing ESC/P2
 * reset bytes alone is only an ordinary bulk transfer behind the print data. */
int escputil_win32_cancel_usb(const char *selector,char *error,size_t capacity){
 OVERLAPPED operation={0};DWORD done=0,failure=0;BOOL ok;
 if(escputil_win32_open(selector,0,error,capacity))return -1;
 operation.hEvent=CreateEventW(NULL,TRUE,FALSE,NULL);
 if(!operation.hEvent){failure=GetLastError();goto done;}
 ok=DeviceIoControl(active_usb,IOCTL_USBPRINT_SOFT_RESET,NULL,0,NULL,0,&done,&operation);
 if(!ok){
  failure=GetLastError();
  if(failure==ERROR_IO_PENDING){
   if(WaitForSingleObject(operation.hEvent,5000)!=WAIT_OBJECT_0){
    CancelIoEx(active_usb,&operation);
    GetOverlappedResult(active_usb,&operation,&done,TRUE);failure=ERROR_TIMEOUT;
   }else if(GetOverlappedResult(active_usb,&operation,&done,FALSE))failure=0;
   else failure=GetLastError();
  }
 }
done:
 if(operation.hEvent)CloseHandle(operation.hEvent);
 escputil_win32_close();
 if(failure){snprintf(error,capacity,"USB print cancellation control failed (Windows error %lu)",(unsigned long)failure);return -1;}
 return 0;
}
void escputil_win32_close(void){
 if(active_usb!=INVALID_HANDLE_VALUE)CloseHandle(active_usb);
 active_usb=INVALID_HANDLE_VALUE;usb_rx_position=usb_rx_length=0;
 if(io_trace){fclose(io_trace);io_trace=NULL;}
}
int escputil_win32_submit(const unsigned char *data,size_t length,const char *usb,
                        const char *queue,const char *host,const char *port,
                        const char *file,char *error,size_t capacity){
 tirage_stream *stream=tirage_stream_open_named(file,queue,host,usb,port,
                         "VirageRIP Light escputil",262144,1,error,capacity);
 if(!stream)return -1;
 tirage_stream_write(stream,(const char *)data,length);
 return tirage_stream_finish_error(stream,1,error,capacity);
}

int escputil_win32_list_usb(void){return tirage_list_usb();}
