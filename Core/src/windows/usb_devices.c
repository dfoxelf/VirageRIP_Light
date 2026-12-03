/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Native USBPRINT discovery. GPL-3.0-only.
 * Discovery only queries SetupAPI properties; it opens no printer handles.
 */
#include "compat/windows_compat.h"
#include <windows.h>
#include <setupapi.h>
#include <winspool.h>
#include <initguid.h>
#include <devpkey.h>
#include "usb_devices.h"
static const GUID usbprint_guid={0x28d78fad,0x5a12,0x11d1,{0xae,0x5b,0x00,0x00,0xf8,0x03,0xa8,0xc2}};
typedef struct {const char *selector;const wchar_t *queue_port;char *path;int matches;int list;} query;

int tirage_usb_instance_matches_port(const wchar_t *instance,const wchar_t *port) {
 size_t length=wcslen(instance),port_length=wcslen(port);
 if(_wcsnicmp(instance,L"USBPRINT\\EPSON",14)||length<=port_length)return 0;
 const wchar_t *suffix=instance+length-port_length;
 return (suffix[-1]==L'&'||suffix[-1]==L'\\')&&!_wcsicmp(suffix,port);
}
static int enumerate(query *q) {
 HDEVINFO set=SetupDiGetClassDevsW(&usbprint_guid,NULL,NULL,DIGCF_PRESENT|DIGCF_DEVICEINTERFACE);
 if(set==INVALID_HANDLE_VALUE)return -1;
 for(DWORD index=0;;index++) {
  SP_DEVICE_INTERFACE_DATA iface={0};SP_DEVINFO_DATA device={0};DWORD required=0;
  iface.cbSize=sizeof iface;device.cbSize=sizeof device;
  if(!SetupDiEnumDeviceInterfaces(set,NULL,&usbprint_guid,index,&iface)) {
   DWORD e=GetLastError();SetupDiDestroyDeviceInfoList(set);return e==ERROR_NO_MORE_ITEMS?0:-1;
  }
  SetupDiGetDeviceInterfaceDetailW(set,&iface,NULL,0,&required,NULL);
  if(!required||required>1024*1024)continue;
  SP_DEVICE_INTERFACE_DETAIL_DATA_W *detail=malloc(required);if(!detail){SetupDiDestroyDeviceInfoList(set);return -1;}
  detail->cbSize=sizeof *detail;
  if(!SetupDiGetDeviceInterfaceDetailW(set,&iface,detail,required,NULL,&device)){free(detail);continue;}
  wchar_t instance[2048]=L"",description[2048]=L"";DEVPROPTYPE type=0;
  SetupDiGetDeviceInstanceIdW(set,&device,instance,2048,NULL);
  if(!SetupDiGetDevicePropertyW(set,&device,&DEVPKEY_Device_BusReportedDeviceDesc,&type,(BYTE *)description,sizeof description,NULL,0))
   SetupDiGetDeviceRegistryPropertyW(set,&device,SPDRP_FRIENDLYNAME,NULL,(BYTE *)description,sizeof description,NULL);
  if(!*description)SetupDiGetDeviceRegistryPropertyW(set,&device,SPDRP_DEVICEDESC,NULL,(BYTE *)description,sizeof description,NULL);
  char *path=tirage_utf8(detail->DevicePath),*id=tirage_utf8(instance),*name=tirage_utf8(description);free(detail);
  if(path&&id&&name) {
   if(q->list)printf("%s\n  instance: %s\n  path: %s\n",name,id,path);
   if((q->selector&&(strcasestr(path,q->selector)||strcasestr(id,q->selector)||strcasestr(name,q->selector)))||
      (q->queue_port&&tirage_usb_instance_matches_port(instance,q->queue_port))) {
    q->matches++;if(!q->path)q->path=strdup(path);
   }
  }
  free(path);free(id);free(name);
 }
}
int tirage_list_usb(void) {query q={0};q.list=1;if(enumerate(&q)<0){fprintf(stderr,"USB discovery failed: %lu\n",GetLastError());return 1;}return 0;}
static int queue_uses_port(const wchar_t *ports,const wchar_t *port) {
 size_t length=wcslen(port);
 while(ports&&*ports) {
  while(*ports==L' ')ports++;
  size_t end=wcscspn(ports,L","),token=end;
  while(token&&ports[token-1]==L' ')token--;
  if(token==length&&!_wcsnicmp(ports,port,length))return 1;
  ports+=end;
  if(*ports==L',')ports++;
 }
 return 0;
}

char *tirage_resolve_queue_usb(const char *queue,char *error,size_t capacity) {
 DWORD needed=0,count=0;
 wchar_t *name=tirage_wide(queue);
 if(!name)return NULL;
 EnumPrintersW(PRINTER_ENUM_LOCAL,NULL,2,NULL,0,&needed,&count);
 PRINTER_INFO_2W *queues=needed?malloc(needed):NULL;
 query q={0};
 if(!queues||!EnumPrintersW(PRINTER_ENUM_LOCAL,NULL,2,(BYTE *)queues,needed,&needed,&count))goto done;
 for(DWORD i=0;i<count;i++) {
  if(queues[i].pPrinterName&&!_wcsicmp(queues[i].pPrinterName,name)&&
     !(queues[i].Attributes&PRINTER_ATTRIBUTE_NETWORK)){
   q.queue_port=queues[i].pPortName;
   break;
  }
 }
 const wchar_t *port=q.queue_port;
 if(!port||_wcsnicmp(port,L"USB",3)||!port[3]||
    port[3+wcsspn(port+3,L"0123456789")])goto done;
 for(DWORD i=0;i<count;i++) {
  if(queue_uses_port(queues[i].pPortName,port)&&
     (queues[i].cJobs||(queues[i].Status&(PRINTER_STATUS_PRINTING|PRINTER_STATUS_PROCESSING)))) {
   snprintf(error,capacity,"Wait until the Windows queues on this USB port are idle before reading ink levels.");
   goto done;
  }
 }
 if(enumerate(&q)<0||q.matches!=1||!q.path){
  free(q.path);q.path=NULL;
  snprintf(error,capacity,"Could not identify exactly one connected Epson USB printer for the Windows queue.");
 }
done:
 free(name);free(queues);return q.path;
}

char *tirage_resolve_usb(const char *selector,char *error,size_t capacity) {
 query q={0};q.selector=selector;
 if(!selector||!*selector||enumerate(&q)<0){free(q.path);snprintf(error,capacity,"USB discovery failed");return NULL;}
 if(q.matches!=1){free(q.path);snprintf(error,capacity,"USB selector matched %d devices; use an exact path from --list-usb",q.matches);return NULL;}
 return q.path;
}
