/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Windows queue status uses read-only BiDi independently of RAW job submission.
 * Microsoft: IBidiSpl::SendRecv, IBidiRequest::GetOutputData and the
 * Printer.Consumables schema. The installed monitor must support that schema. */
#define COBJMACROS
#include <windows.h>
#include <objbase.h>
#include <winspool.h>
#include <bidispl.h>
#include <wchar.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include "escputil-queue.h"

#define MAX_BIDI_VALUES 512
#define MAX_CONSUMABLES 64
typedef struct {
 wchar_t key[256];
 const wchar_t *color;
 int ink,installed,level,has_level;
} consumable;

static const wchar_t *bidi_string(const escputil_bidi_value *v) {
 const wchar_t *s=(const wchar_t *)v->data;
 if((v->type!=BIDI_STRING&&v->type!=BIDI_TEXT&&v->type!=BIDI_ENUM)||!s||
    v->size<sizeof(wchar_t)||v->size%sizeof(wchar_t))return NULL;
 if(s[v->size/sizeof(wchar_t)-1]!=0)return NULL;
 return s;
}

int escputil_decode_bidi(const escputil_bidi_value *values,size_t count,escputil_status *out) {
 const wchar_t prefix[]=L"\\Printer.Consumables.";
 consumable entries[MAX_CONSUMABLES]={0};size_t used=0;
 escputil_status result={0};result.state=-1;
 memset(out,0,sizeof(*out));out->state=-1;
 if(count>MAX_BIDI_VALUES)return -1;
 for(size_t i=0;i<count;i++) {
  const escputil_bidi_value *v=&values[i];const wchar_t *key,*property,*text;size_t n,j;
  if(!v->schema||_wcsnicmp(v->schema,prefix,wcslen(prefix)))continue;
  key=v->schema+wcslen(prefix);property=wcsrchr(key,L':');
  if(!property)continue;
  n=(size_t)(property-key);property++;
  if(_wcsicmp(property,L"Type")&&_wcsicmp(property,L"Color")&&
     _wcsicmp(property,L"Level")&&_wcsicmp(property,L"Installed"))continue;
  if(!n||n>=256)return -1;
  for(j=0;j<used;j++)if(wcslen(entries[j].key)==n&&!_wcsnicmp(entries[j].key,key,n))break;
  if(j==used) {
   if(used==MAX_CONSUMABLES)return -1;
   wmemcpy(entries[j].key,key,n);entries[j].key[n]=0;
   entries[j].installed=1;entries[j].level=-1;used++;
  }
  if(!_wcsicmp(property,L"Type")||!_wcsicmp(property,L"Color")) {
   text=bidi_string(v);if(!text)return -1;
   if(!_wcsicmp(property,L"Type"))entries[j].ink=!_wcsicmp(text,L"Ink");
   else entries[j].color=text;
  }else if(!_wcsicmp(property,L"Level")) {
   LONG level;
   if(v->type!=BIDI_INT||v->size!=sizeof(level)||!v->data)return -1;
   memcpy(&level,v->data,sizeof(level));
   entries[j].level=level>=0&&level<=100?(int)level:-1;entries[j].has_level=1;
  }else {
   BOOL installed;
   if(v->type!=BIDI_BOOL||v->size!=sizeof(installed)||!v->data)return -1;
   memcpy(&installed,v->data,sizeof(installed));entries[j].installed=!!installed;
  }
 }
 for(size_t j=0;j<used;j++) {
  consumable *c=&entries[j];escputil_ink *ink;
  if(!c->ink||!c->installed)continue;
  if(result.count==32)return -1;
  ink=&result.ink[result.count++];
  if(!WideCharToMultiByte(CP_UTF8,WC_ERR_INVALID_CHARS,c->color&&*c->color?c->color:c->key,
                         -1,ink->name,sizeof(ink->name),NULL,NULL))return -1;
  ink->percent=c->has_level?c->level:-1;
 }
 if(!result.count)return -1;
 *out=result;return 0;
}

static int query_standard(const char *queue,escputil_status *out,char *error,size_t capacity) {
 IBidiSpl *spl=NULL;IBidiRequest *request=NULL;
 escputil_bidi_value *values=NULL;DWORD count=0;wchar_t *name=NULL;
 HRESULT hr,request_result=S_OK;int initialized=0,bound=0,rc=-1,n;
 memset(out,0,sizeof(*out));out->state=-1;
 n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,queue,-1,NULL,0);
 if(n<=1){snprintf(error,capacity,"Specify a valid Windows print queue name.");return -1;}
 name=calloc((size_t)n,sizeof(*name));
 if(!name){snprintf(error,capacity,"Out of memory reading queue status.");return -1;}
 MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,queue,-1,name,n);
 hr=CoInitializeEx(NULL,COINIT_MULTITHREADED);
 if(FAILED(hr))goto done;
 initialized=1;
 hr=CoCreateInstance(&CLSID_BidiSpl,NULL,CLSCTX_INPROC_SERVER,&IID_IBidiSpl,(void **)&spl);
 if(FAILED(hr))goto done;
 hr=IBidiSpl_BindDevice(spl,name,BIDI_ACCESS_USER);
 if(FAILED(hr))goto done;
 bound=1;
 hr=CoCreateInstance(&CLSID_BidiRequest,NULL,CLSCTX_INPROC_SERVER,&IID_IBidiRequest,(void **)&request);
 if(FAILED(hr))goto done;
 hr=IBidiRequest_SetSchema(request,L"\\Printer.Consumables");
 if(FAILED(hr))goto done;
 hr=IBidiSpl_SendRecv(spl,BIDI_ACTION_GET_ALL,request);
 if(hr!=S_OK)goto done;
 hr=IBidiRequest_GetResult(request,&request_result);
 if(FAILED(hr))goto done;
 if(request_result!=S_OK){hr=request_result;goto done;}
 hr=IBidiRequest_GetEnumCount(request,&count);
 if(FAILED(hr))goto done;
 if(!count||count>MAX_BIDI_VALUES){hr=HRESULT_FROM_WIN32(ERROR_INVALID_DATA);goto done;}
 values=calloc(count,sizeof(*values));
 if(!values){hr=E_OUTOFMEMORY;goto done;}
 for(DWORD i=0;i<count;i++) {
  LPWSTR schema=NULL;BYTE *data=NULL;
  hr=IBidiRequest_GetOutputData(request,i,&schema,&values[i].type,&data,&values[i].size);
  values[i].schema=schema;values[i].data=data;
  if(FAILED(hr))goto done;
  if(!schema||wcslen(schema)>2048||values[i].size>65536){hr=HRESULT_FROM_WIN32(ERROR_INVALID_DATA);goto done;}
 }
 if(escputil_decode_bidi(values,count,out)) {hr=HRESULT_FROM_WIN32(ERROR_INVALID_DATA);goto done;}
 rc=0;
done:
 if(rc)snprintf(error,capacity,
  "Cannot read ink levels through the Windows queue (BiDi 0x%08lX). "
  "Check that the printer is available and its installed driver supports the consumables schema. "
  "Direct USB or TCP/IP status can also be used.",(unsigned long)hr);
 if(values)for(DWORD i=0;i<count;i++) {
  CoTaskMemFree((void *)values[i].schema);CoTaskMemFree((void *)values[i].data);
 }
 free(values);
 if(request)IBidiRequest_Release(request);
 if(bound)IBidiSpl_UnbindDevice(spl);
 if(spl)IBidiSpl_Release(spl);
 if(initialized)CoUninitialize();
 free(name);return rc;
}

/* A monitor can return several ST2 frames, plus a partially received tail.
 * Decode the latest complete frame; never return a truncated or empty reply. */
static int legacy_status(const BYTE *data,size_t size,escputil_status *out) {
 escputil_status result={0};result.state=-1;
 /* Older escputil devices report IQ as two hexadecimal digits per channel.
  * Keep the reported order. The caller may label it with catalog ChannelNames. */
 for(size_t p=9;p+3<size;p++) {
  size_t n=0;const BYTE *start;size_t end;
  if((p>9&&data[p-1]!=';')||toupper(data[p])!='I'||toupper(data[p+1])!='Q'||data[p+2]!=':')continue;
  start=data+p+3;end=p+3;
  while(end<size&&data[end]!=';')end++;
  if(end==size||end==p+3||(end-p-3)%2||(end-p-3)>64)return -1;
  for(size_t i=0;i<end-p-3;i+=2) {
   int a,b;BYTE x=start[i],y=start[i+1];
   if(!isxdigit(x)||!isxdigit(y))return -1;
   a=x<='9'?x-'0':toupper(x)-'A'+10;b=y<='9'?y-'0':toupper(y)-'A'+10;
   snprintf(result.ink[n].name,sizeof(result.ink[n].name),"Channel %u",(unsigned)n+1);
   result.ink[n].percent=16*a+b<=100?16*a+b:-1;n++;
  }
  result.count=(int)n;*out=result;return 0;
 }
 return -1;
}
int escputil_decode_queue_bdc(const BYTE *data,size_t size,escputil_status *out) {
 escputil_status last={0};int found=0;size_t p=0;
 memset(out,0,sizeof(*out));out->state=-1;
 if(!data||size>65536)return -1;
 if(size>=9&&!memcmp(data,"@BDC ST\r\n",9))return legacy_status(data,size,out);
 while(size-p>=12) {
  size_t length;
  if(memcmp(data+p,"@BDC ST2\r\n",10)){p++;continue;}
  length=12+data[p+10]+256*(size_t)data[p+11];
  if(length>size-p)break;
  if(escputil_decode_bdc(data+p,length,&last))return -1;
  found=last.count>0;p+=length;
 }
 if(!found)return -1;
 *out=last;return 0;
}

int escputil_is_status_command(const BYTE *data,size_t size) {
 size_t p=0;int status=0;
 if(!data)return 0;
 if(size==5&&!memcmp(data,"st\1\0\1",5))return 1;
 while(size-p>=2&&data[p]==0x1b&&data[p+1]=='@')p+=2;
 if(size-p<13||memcmp(data+p,"\033(R\10\0\0REMOTE1",13))return 0;
 p+=13;
 while(p<size) {
  size_t length;
  if(size-p==4&&!memcmp(data+p,"\033\0\0\0",4))return status;
  if(size-p<4)return 0;
  length=data[p+2]+256*(size_t)data[p+3];
  if(length>size-p-4)return 0;
  if(data[p]=='S'&&data[p+1]=='T') {
   if(!((length==1&&data[p+4]==1)||
        (length==2&&data[p+4]==0&&(data[p+5]==1||data[p+5]==0x11))))return 0;
   status=1;
  }else if(data[p]=='S'&&data[p+1]=='M') {
   if(length!=2||data[p+4]!=0||data[p+5]>1)return 0;
  }else return 0; /* Never submit cleaning, nozzle or arbitrary profile records. */
  p+=4+length;
 }
 return status;
}

static int hex_digit(wchar_t c) {
 if(c>=L'0'&&c<=L'9')return c-L'0';
 if(c>=L'A'&&c<=L'F')return c-L'A'+10;
 if(c>=L'a'&&c<=L'f')return c-L'a'+10;
 return -1;
}
int escputil_parse_driver_bytes(const wchar_t *text,BYTE *out,size_t capacity,size_t *count) {
 size_t n=0;*count=0;
 if(!text||!*text)return -1;
 for(;;) {
  int a,b;
  while(*text==L' '||*text==L'\t')text++;
  a=hex_digit(*text);if(a<0)return -1;text++;
  b=hex_digit(*text);if(b<0||n==capacity)return -1;text++;
  out[n++]=(BYTE)(16*a+b);
  while(*text==L' '||*text==L'\t')text++;
  if(!*text)break;
  if(*text++!=L',')return -1;
 }
 *count=n;return 0;
}

/* Epson's SetTerminateInf is a receive-framing descriptor, not a PRN trailer.
 * Six little-endian lengths precede the delimiter/match strings and a NUL. */
size_t escputil_bidi_termination(int modern,BYTE *out,size_t capacity) {
 DWORD lengths[6]={1,0,modern?10:0,5,12,0};size_t n=sizeof(lengths);
 if(capacity<(modern?53:43))return 0;
 memcpy(out,lengths,n);out[n++]=0x0c;
 if(modern){memcpy(out+n,"@BDC ST2\r\n",10);n+=10;}
 memcpy(out+n,"ST\1\0\1",5);n+=5;
 memcpy(out+n,"@BDC PS\r\nST:",12);n+=12;out[n++]=0;
 return n;
}

static HRESULT driver_commands(const wchar_t *queue,BYTE *command,size_t *command_size,
                               int *packet_mode) {
 HANDLE printer=NULL;PRINTER_DEFAULTSW defaults={0};BYTE *info=NULL;
 DWORD needed=0,returned=0;HRESULT hr=E_FAIL;wchar_t value[4096];int matches=0;
 defaults.DesiredAccess=PRINTER_ACCESS_USE;
 if(!OpenPrinterW((LPWSTR)queue,&printer,&defaults))return HRESULT_FROM_WIN32(GetLastError());
 /* REMOTE1 status must not interrupt an existing job on the selected queue. */
 /* Enumerate actual jobs instead of relying on a cached cJobs counter. */
 if(!EnumJobsW(printer,0,1,1,NULL,0,&needed,&returned)) {
  DWORD failure=GetLastError();
  hr=HRESULT_FROM_WIN32(failure==ERROR_INSUFFICIENT_BUFFER&&needed?ERROR_BUSY:failure);
  goto done;
 }
 if(returned||needed){hr=HRESULT_FROM_WIN32(ERROR_BUSY);goto done;}
 needed=0;
 GetPrinterDriverW(printer,NULL,3,NULL,0,&needed);
 if(!needed||needed>1024*1024)goto done;
 info=malloc(needed);if(!info){hr=E_OUTOFMEMORY;goto done;}
 if(!GetPrinterDriverW(printer,NULL,3,info,needed,&needed))goto done;
 {
  DRIVER_INFO_3W *driver=(DRIVER_INFO_3W *)info;const wchar_t *file=driver->pDependentFiles;
  if(!driver->pMonitorName||!*driver->pMonitorName||!file)goto done;
  /* Read only the installed driver's status profile. Do not infer a USB port,
   * load a vendor DLL, or invent commands for a model without this profile. */
  for(;*file;file+=wcslen(file)+1) {
   size_t len=wcslen(file),csize=0;
   if(len<4||_wcsicmp(file+len-4,L".LMD"))continue;
   if(!GetPrivateProfileStringW(L"ProfileInf",L"LPT_ChnlStsCmd00",L"",value,4096,file)||
      escputil_parse_driver_bytes(value,command,256,&csize))continue;
   /* Accept read-status records across generations, never a printer-name list. */
   if(!escputil_is_status_command(command,csize))continue;
   *command_size=csize;
   *packet_mode=GetPrivateProfileIntW(L"ProfileInf",L"LPT_D4AIDMode",0,file)!=0;
   matches++;
  }
 }
 hr=matches==1?S_OK:HRESULT_FROM_WIN32(ERROR_NOT_SUPPORTED);
done:
 free(info);ClosePrinter(printer);return hr;
}

static HRESULT make_request(const wchar_t *schema,const BYTE *data,ULONG size,IBidiRequest **out) {
 HRESULT hr=CoCreateInstance(&CLSID_BidiRequest,NULL,CLSCTX_INPROC_SERVER,
                             &IID_IBidiRequest,(void **)out);
 if(FAILED(hr))return hr;
 hr=IBidiRequest_SetSchema(*out,schema);
 if(SUCCEEDED(hr))hr=IBidiRequest_SetInputData(*out,BIDI_BLOB,data,size);
 return hr;
}

static HRESULT query_epson(const char *queue,escputil_status *out) {
 wchar_t name[2048];BYTE command[512],ending[64];size_t csize=0,esize=0;
 IBidiSpl *spl=NULL;IBidiRequestContainer *container=NULL;
 IBidiRequest *requests[3]={NULL,NULL,NULL};HRESULT hr,result=E_FAIL;
 int initialized=0,bound=0,packet_mode=0,modern=0;DWORD count=0;
 if(!MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,queue,-1,name,2048))return E_INVALIDARG;
 hr=driver_commands(name,command,&csize,&packet_mode);if(FAILED(hr))return hr;
 modern=csize==5&&!memcmp(command,"st\1\0\1",5);
 for(size_t i=0;i+6<=csize;i++)if(!memcmp(command+i,"ST\2\0\0\21",6))modern=1;
 esize=escputil_bidi_termination(modern,ending,sizeof(ending));
 if(packet_mode&&!(csize==5&&!memcmp(command,"st\1\0\1",5))) {
  /* The receive-only driver query must initialize a printer left in D4 mode,
   * rather than depending on a previous application's print job to do so. */
  static const BYTE exit_packet[]="\0\0\0\033\1@EJL 1284.4\n@EJL     \n";
  size_t prefix=sizeof(exit_packet)-1;
  memmove(command+prefix,command,csize);memcpy(command,exit_packet,prefix);csize+=prefix;
 }
 hr=CoInitializeEx(NULL,COINIT_MULTITHREADED);if(FAILED(hr))return hr;initialized=1;
 hr=CoCreateInstance(&CLSID_BidiSpl,NULL,CLSCTX_INPROC_SERVER,&IID_IBidiSpl,(void **)&spl);
 if(FAILED(hr))goto done;
 hr=IBidiSpl_BindDevice(spl,name,BIDI_ACCESS_USER);if(FAILED(hr))goto done;bound=1;
 hr=CoCreateInstance(&CLSID_BidiRequestContainer,NULL,CLSCTX_INPROC_SERVER,
                     &IID_IBidiRequestContainer,(void **)&container);if(FAILED(hr))goto done;
 hr=make_request(L"\\Printer.EPSON_SCHEMA:SetPrinterName",(BYTE *)name,
                 (ULONG)((wcslen(name)+1)*sizeof(wchar_t)),&requests[0]);if(FAILED(hr))goto done;
 hr=make_request(L"\\Printer.EPSON_SCHEMA:GetStatus",command,(ULONG)csize,&requests[1]);if(FAILED(hr))goto done;
 hr=make_request(L"\\Printer.EPSON_SCHEMA:SetTerminateInf",ending,(ULONG)esize,&requests[2]);if(FAILED(hr))goto done;
 for(int i=0;i<3;i++) {
  hr=IBidiRequestContainer_AddRequest(container,requests[i]);if(FAILED(hr))goto done;
 }
 /* These Epson-named metadata schemas are all sent with GET, as in the
  * installed monitor's client. No BIDI_ACTION_SET or print job is issued. */
 hr=IBidiSpl_MultiSendRecv(spl,BIDI_ACTION_GET,container);if(hr!=S_OK)goto done;
 /* Name and receive-framing entries are metadata with no output contract.
  * The Epson client checks GetResult only for the actual status request. */
 hr=IBidiRequest_GetResult(requests[1],&result);if(FAILED(hr))goto done;
 if(result!=S_OK){hr=result;goto done;}
 hr=IBidiRequest_GetEnumCount(requests[1],&count);if(FAILED(hr))goto done;
 if(count!=1){hr=HRESULT_FROM_WIN32(ERROR_INVALID_DATA);goto done;}
 {
  LPWSTR schema=NULL;BYTE *data=NULL;DWORD type=0;ULONG size=0;
  hr=IBidiRequest_GetOutputData(requests[1],0,&schema,&type,&data,&size);
  if(SUCCEEDED(hr)&&(!schema||_wcsicmp(schema,L"\\Printer.EPSON_SCHEMA:GetStatus")||
     type!=BIDI_BLOB||escputil_decode_queue_bdc(data,size,out)))hr=HRESULT_FROM_WIN32(ERROR_INVALID_DATA);
  CoTaskMemFree(schema);CoTaskMemFree(data);
 }
done:
 if(container)IBidiRequestContainer_Release(container);
 for(int i=0;i<3;i++)if(requests[i])IBidiRequest_Release(requests[i]);
 if(bound)IBidiSpl_UnbindDevice(spl);
 if(spl)IBidiSpl_Release(spl);
 if(initialized)CoUninitialize();return hr;
}

int escputil_query_queue(const char *queue,escputil_status *out,char *error,size_t capacity) {
 HRESULT hr;
 if(!query_standard(queue,out,error,capacity))return 0;
 /* The first monitor request after idle may initialize the status channel
  * without returning a complete reply. Retry once, with a fresh binding and
  * another queue-empty check; never turn a missing response into ink levels. */
 for(int attempt=0;attempt<2;attempt++) {
  hr=query_epson(queue,out);
  if(hr==S_OK)return 0;
  if(attempt || !(hr==HRESULT_FROM_WIN32(ERROR_INVALID_DATA) ||
                 hr==HRESULT_FROM_WIN32(ERROR_NOT_READY) ||
                 hr==HRESULT_FROM_WIN32(ERROR_TIMEOUT) ||
                 hr==HRESULT_FROM_WIN32(WAIT_TIMEOUT) ||
                 hr==HRESULT_FROM_WIN32(ERROR_BIDI_DEVICE_OFFLINE) || hr==ERROR_BIDI_DEVICE_OFFLINE))break;
  Sleep(750);
 }
 memset(out,0,sizeof(*out));out->state=-1;
 if(hr==HRESULT_FROM_WIN32(ERROR_BUSY))snprintf(error,capacity,
  "Wait until the selected Windows print queue is empty before reading Epson ink levels.");
 else snprintf(error,capacity,
  "The Windows queue could not return ink levels (Epson BiDi 0x%08lX). "
  "Wait until the printer has finished starting. The installed driver must support "
  "consumables or an Epson status profile; empty replies are not cartridge levels.",(unsigned long)hr);
 return -1;
}
