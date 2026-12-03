/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
/* Exercise Windows overlapped I/O and the D4 receive adapter on a local pipe. */
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "../../src/escputil/escputil-win32.c"
#include <assert.h>
int main(void){
 assert(tirage_usb_instance_matches_port(L"USBPRINT\\EPSONXP-760\\7&1234&0&USB001",L"USB001"));
 assert(tirage_usb_instance_matches_port(L"usbprint\\epsonxp-760\\USB001",L"usb001"));
 assert(!tirage_usb_instance_matches_port(L"USBPRINT\\EPSONXP-760\\7&1234&0&USB010",L"USB001"));
 assert(!tirage_usb_instance_matches_port(L"USBPRINT\\HP\\7&1234&0&USB001",L"USB001"));
 assert(!tirage_usb_instance_matches_port(L"USBPRINT\\EPSONXP-760\\7&1234&0&XUSB001",L"USB001"));
 assert(!tirage_usb_instance_matches_port(L"USBPRINT\\EPSONXP-760\\7&1234&0&USB001&x",L"USB001"));
 char path[128],buffer[64]={0};DWORD done=0,written;HANDLE server,client;ULONGLONG begin;
 snprintf(path,sizeof(path),"\\\\.\\pipe\\VirageStatusTest-%lu",GetCurrentProcessId());
 server=CreateNamedPipeA(path,PIPE_ACCESS_DUPLEX,PIPE_TYPE_BYTE|PIPE_READMODE_BYTE|PIPE_WAIT,1,256,256,0,NULL);
 assert(server!=INVALID_HANDLE_VALUE);
 client=CreateFileA(path,GENERIC_READ|GENERIC_WRITE,0,NULL,OPEN_EXISTING,FILE_FLAG_OVERLAPPED,NULL);
 assert(client!=INVALID_HANDLE_VALUE);
 assert(ConnectNamedPipe(server,NULL)||GetLastError()==ERROR_PIPE_CONNECTED);
 assert(WriteFile(server,"ABC",3,&written,NULL)&&written==3);
 assert(transfer(client,0,buffer,sizeof(buffer),&done,500)&&done==3&&!memcmp(buffer,"ABC",3));
 begin=GetTickCount64();assert(!transfer(client,0,buffer,sizeof(buffer),&done,40));
 assert(GetTickCount64()-begin<2000);
 assert(WriteFile(server,"DE",2,&written,NULL)&&written==2);
 assert(transfer(client,0,buffer,sizeof(buffer),&done,500)&&done==2&&!memcmp(buffer,"DE",2));
 /* A single USB transfer must survive separate D4 header/payload reads. */
 active_usb=client;io_deadline=GetTickCount64()+2000;usb_rx_position=usb_rx_length=0;
 assert(WriteFile(server,"HEADERpayload",13,&written,NULL)&&written==13);
 assert(d4_platform_read(0,buffer,6)==6&&!memcmp(buffer,"HEADER",6));
 assert(usb_rx_length==13&&usb_rx_position==6);
 assert(d4_platform_read(0,buffer,7)==7&&!memcmp(buffer,"payload",7));
 assert(d4_platform_read(0,buffer,7)==0); /* bounded idle read */
 assert(WriteFile(server,"NEXT",4,&written,NULL)&&written==4);
 assert(d4_platform_read(0,buffer,4)==4&&!memcmp(buffer,"NEXT",4));
 active_usb=INVALID_HANDLE_VALUE;
 CloseHandle(client);CloseHandle(server);
 puts("USB I/O: timeout cancellation, recovery and buffered D4 header/payload reads passed");return 0;
}
