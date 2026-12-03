/*
 * SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 */

/* Windows RAW/USB/TCP submission of completed ESC/P2; GPL-3.0-only. */
#include <windows.h>
#include <winspool.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>
#include <io.h>
#include <fcntl.h>
#include "compat/windows_compat.h"
#include "stream_output.h"
#include "usb_devices.h"
static int winerror(const char *op,DWORD e) {fprintf(stderr,"%s failed: %lu\n",op,e);return 1;}
static int usage(void) {
 fputs("virage-submit --list-printers | --list-usb\n"
       "virage-submit --input FILE.prn|- (--printer QUEUE | --usb SELECTOR | --host HOST [--port 9100] | --output FILE|-) [--title TEXT] [--dry-run]\n",stderr);return 2;
}
static int list_printers(void) {
 DWORD bytes=0,count=0;BYTE *buf;
 EnumPrintersW(PRINTER_ENUM_LOCAL|PRINTER_ENUM_CONNECTIONS,NULL,4,NULL,0,&bytes,&count);
 if(!bytes) { DWORD e=GetLastError();return e==ERROR_INSUFFICIENT_BUFFER||e==ERROR_SUCCESS?0:winerror("EnumPrinters",e); }
 buf=malloc(bytes);if(!buf)return 1;
 if(!EnumPrintersW(PRINTER_ENUM_LOCAL|PRINTER_ENUM_CONNECTIONS,NULL,4,buf,bytes,&bytes,&count)){free(buf);return winerror("EnumPrinters",GetLastError());}
 for(DWORD i=0;i<count;i++) {
  char *name=tirage_utf8(((PRINTER_INFO_4W *)buf)[i].pPrinterName);
  if(name){puts(name);free(name);}
 }
 free(buf);return 0;
}

static int same_file(FILE *input,const wchar_t *output) {
 if(!wcscmp(output,L"-"))return 0;
 HANDLE target=CreateFileW(output,0,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,NULL,OPEN_EXISTING,0,NULL);
 if(target==INVALID_HANDLE_VALUE)return 0;
 BY_HANDLE_FILE_INFORMATION a,b;int same=GetFileInformationByHandle((HANDLE)_get_osfhandle(_fileno(input)),&a)&&GetFileInformationByHandle(target,&b)&&
 a.dwVolumeSerialNumber==b.dwVolumeSerialNumber&&a.nFileIndexHigh==b.nFileIndexHigh&&a.nFileIndexLow==b.nFileIndexLow;
 CloseHandle(target);return same;
}
int wmain(int argc,wchar_t **argv) {
 const wchar_t *input=NULL,*printer=NULL,*host=NULL,*usb=NULL,*output=NULL,*title=L"VirageRIP Light",*port=L"9100";
 int dry=0,list=0,standard_input=0;FILE *in;__int64 bytes;char error[512]="";
 SetConsoleOutputCP(CP_UTF8);
 for(int i=1;i<argc;i++) {
  if(!wcscmp(argv[i],L"--list-printers")){list=1;continue;}
  if(!wcscmp(argv[i],L"--list-usb")){list=2;continue;}
  if(!wcscmp(argv[i],L"--dry-run")){dry=1;continue;}
  if(i+1>=argc)return usage();
  if(!wcscmp(argv[i],L"--input"))input=argv[++i];
  else if(!wcscmp(argv[i],L"--printer"))printer=argv[++i];
  else if(!wcscmp(argv[i],L"--host"))host=argv[++i];
  else if(!wcscmp(argv[i],L"--usb"))usb=argv[++i];
  else if(!wcscmp(argv[i],L"--output"))output=argv[++i];
  else if(!wcscmp(argv[i],L"--title"))title=argv[++i];
  else if(!wcscmp(argv[i],L"--port"))port=argv[++i];
  else return usage();
 }
 if(list)return argc==2?(list==1?list_printers():tirage_list_usb()):usage();
 if(!input || (!!printer+!!host+!!usb+!!output)!=1)return usage();
 standard_input=!wcscmp(input,L"-");
 if(standard_input){in=stdin;_setmode(_fileno(stdin),_O_BINARY);}
 else in=_wfopen(input,L"rb");if(!in){fputs("Cannot read input file\n",stderr);return 1;}
 if(!standard_input&&(_fseeki64(in,0,SEEK_END)||(bytes=_ftelli64(in))<=0||_fseeki64(in,0,SEEK_SET))){fclose(in);return 1;}
 if(output&&!standard_input&&same_file(in,output)){fputs("Input and output must differ\n",stderr);fclose(in);return 2;}
 if(dry&&standard_input){fputs("Dry run of stdin requires a named input file\n",stderr);return 2;}
 if(dry){printf("Dry run: %lld input bytes; no printer or network opened\n",bytes);fclose(in);return 0;}
 char *p=printer?tirage_utf8(printer):NULL,*h=host?tirage_utf8(host):NULL;
 char *u=usb?tirage_utf8(usb):NULL,*po=tirage_utf8(port),*o=output?tirage_utf8(output):NULL,*t=tirage_utf8(title);
 if((printer&&!p)||(host&&!h)||(usb&&!u)||(output&&!o)||!t||!po){free(p);free(h);free(u);free(po);free(o);free(t);fclose(in);return 1;}
 tirage_stream *stream=tirage_stream_open_named(o,p,h,u,po,t,256*1024,1,error,sizeof error);
 free(p);free(h);free(u);free(po);free(o);free(t);
 if(!stream){fprintf(stderr,"%s\n",error);fclose(in);return 1;}
 unsigned char block[65536];size_t got;
 while(!tirage_stream_failed(stream)&&(got=fread(block,1,sizeof block,in))>0)
  tirage_stream_write(stream,(const char *)block,got);
 int read_error=ferror(in);fclose(in);
 return tirage_stream_finish(stream,!read_error)==0?0:1;
}
