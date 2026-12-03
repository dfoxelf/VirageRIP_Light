/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#include <windows.h>
#include <winspool.h>
#include <stdio.h>
#include <string.h>
#include "escputil-queue.h"
#define CHECK(x) do {if(!(x)){fprintf(stderr,"line %d: %s\n",__LINE__,#x);return 1;}}while(0)
#define TEXT_VALUE(path,text) {L##path,BIDI_STRING,(const BYTE *)L##text,sizeof(L##text)}
#define INT_VALUE(path,value) {L##path,BIDI_INT,(const BYTE *)&value,sizeof(value)}
int main(void) {
 LONG black=0,cyan=84,unknown=-1,invalid=101;BOOL absent=FALSE;
 escputil_status s;
 escputil_bidi_value values[]={
  INT_VALUE("\\Printer.Consumables.Black:Level",black),
  TEXT_VALUE("\\Printer.Consumables.Cyan:Color","Cyan"),
  TEXT_VALUE("\\Printer.Consumables.Waste:Type","WasteInk"),
  INT_VALUE("\\Printer.Consumables.Cyan:Level",cyan),
  TEXT_VALUE("\\Printer.Consumables.Black:Type","Ink"),
  TEXT_VALUE("\\Printer.Consumables.Cyan:Type","Ink"),
  TEXT_VALUE("\\Printer.Consumables.Black:Color","PhotoBlack"),
  TEXT_VALUE("\\Printer.Consumables.Gray:Type","Ink"),
  INT_VALUE("\\Printer.Consumables.Gray:Level",unknown),
  TEXT_VALUE("\\Printer.Consumables.Absent:Type","Ink"),
  {L"\\Printer.Consumables.Absent:Installed",BIDI_BOOL,(const BYTE *)&absent,sizeof(absent)},
  INT_VALUE("\\Printer.Consumables.Waste:Level",cyan),
  TEXT_VALUE("\\Printer.Consumables.Toner:Type","Toner"),
  INT_VALUE("\\Printer.Consumables.Toner:Level",cyan),
 };
 CHECK(!escputil_decode_bidi(values,sizeof(values)/sizeof(values[0]),&s));
 CHECK(s.count==3&&s.state==-1);
 CHECK(!strcmp(s.ink[0].name,"PhotoBlack")&&s.ink[0].percent==0);
 CHECK(!strcmp(s.ink[1].name,"Cyan")&&s.ink[1].percent==84);
 CHECK(!strcmp(s.ink[2].name,"Gray")&&s.ink[2].percent==-1);
 /* Missing Level is unknown, never an empty cartridge. */
 CHECK(!escputil_decode_bidi(&values[4],1,&s));
 CHECK(s.count==1&&s.ink[0].percent==-1);
 values[0].data=(const BYTE *)&invalid;
 CHECK(!escputil_decode_bidi(values,sizeof(values)/sizeof(values[0]),&s));
 CHECK(s.ink[0].percent==-1);
 /* A malformed field invalidates the entire reply, without partial levels. */
 values[0].size=1;
 CHECK(escputil_decode_bidi(values,sizeof(values)/sizeof(values[0]),&s)!=0&&s.count==0);
 values[0].size=sizeof(LONG);values[0].type=BIDI_STRING;
 CHECK(escputil_decode_bidi(values,sizeof(values)/sizeof(values[0]),&s)!=0&&s.count==0);
 values[0].type=BIDI_INT;
 values[1].size-=sizeof(wchar_t);
 CHECK(escputil_decode_bidi(values,sizeof(values)/sizeof(values[0]),&s)!=0&&s.count==0);
 CHECK(escputil_decode_bidi(NULL,0,&s)!=0&&s.count==0);
 CHECK(escputil_decode_bidi(NULL,513,&s)!=0&&s.count==0);
 {
  /* Synthetic ST2 data; no device identifiers or captured vendor payloads. */
  BYTE one[]={'@','B','D','C',' ','S','T','2','\r','\n',9,0,15,7,3,1,0,42,3,0,110};
  BYTE stream[sizeof(one)*2+4];
  memcpy(stream,one,sizeof(one));one[17]=73;
  memcpy(stream+sizeof(one),one,sizeof(one));memcpy(stream+2*sizeof(one),"@BDC",4);
  CHECK(!escputil_decode_queue_bdc(stream,sizeof(stream),&s));
  CHECK(s.count==2&&s.ink[0].percent==73&&s.ink[1].percent==-1);
  for(size_t cut=0;cut<sizeof(one);cut++)CHECK(escputil_decode_queue_bdc(one,cut,&s)!=0);
  CHECK(escputil_decode_queue_bdc(NULL,0,&s)!=0);
  one[13]=255;CHECK(escputil_decode_queue_bdc(one,sizeof(one),&s)!=0&&s.count==0);
 }
 {
  BYTE command[4];size_t count=999;
  CHECK(!escputil_parse_driver_bytes(L"1B, 40,00,aF",command,4,&count));
  CHECK(count==4&&command[0]==27&&command[2]==0&&command[3]==175);
  CHECK(escputil_parse_driver_bytes(L"1B,",command,4,&count)!=0&&count==0);
  CHECK(escputil_parse_driver_bytes(L"1B;40",command,4,&count)!=0);
  CHECK(escputil_parse_driver_bytes(L"1B,40",command,1,&count)!=0);
  CHECK(escputil_parse_driver_bytes(L"GG",command,4,&count)!=0);
 }
 {
  const BYTE status[]={0x1b,0x40,0x1b,0x40,0x1b,'(', 'R',8,0,0,
    'R','E','M','O','T','E','1','S','T',2,0,0,0x11,'S','M',2,0,0,1,0x1b,0,0,0};
  BYTE changed[sizeof(status)];
  CHECK(escputil_is_status_command(status,sizeof(status)));
  CHECK(escputil_is_status_command((const BYTE *)"st\1\0\1",5));
  memcpy(changed,status,sizeof(status));changed[17]='C';changed[18]='H';
  CHECK(!escputil_is_status_command(changed,sizeof(changed)));
  CHECK(!escputil_is_status_command(status,sizeof(status)-1));
  CHECK(!escputil_is_status_command(NULL,0));
 }
 {
  BYTE descriptor[64];DWORD lengths[6];size_t size;
  size=escputil_bidi_termination(1,descriptor,sizeof(descriptor));
  CHECK(size==53);memcpy(lengths,descriptor,sizeof(lengths));
  CHECK(lengths[0]==1&&lengths[1]==0&&lengths[2]==10&&lengths[3]==5&&lengths[4]==12&&lengths[5]==0);
  CHECK(descriptor[24]==12&&!memcmp(descriptor+25,"@BDC ST2\r\n",10)&&descriptor[52]==0);
  CHECK(escputil_bidi_termination(0,descriptor,sizeof(descriptor))==43);
  CHECK(escputil_bidi_termination(1,descriptor,52)==0);
 }
 {
  const BYTE iq[]="@BDC ST\r\nST:04;IQ:6400FF32;";
  CHECK(!escputil_decode_queue_bdc(iq,sizeof(iq)-1,&s));
  CHECK(s.count==4&&s.ink[0].percent==100&&s.ink[1].percent==0&&
        s.ink[2].percent==-1&&s.ink[3].percent==50);
  CHECK(escputil_decode_queue_bdc(iq,sizeof(iq)-2,&s)!=0);
  CHECK(escputil_decode_queue_bdc((const BYTE *)"@BDC ST\r\nIQ:640;",16,&s)!=0);
 }
 {
  escputil_bidi_value unicode[]={
   TEXT_VALUE("\\Printer.Consumables.Ink1:Type","Ink"),
   TEXT_VALUE("\\Printer.Consumables.Ink1:Color","\u0427\u0451\u0440\u043d\u044b\u0439")
  };
  CHECK(!escputil_decode_bidi(unicode,2,&s));
  CHECK(!strcmp(s.ink[0].name,"\xD0\xA7\xD1\x91\xD1\x80\xD0\xBD\xD1\x8B\xD0\xB9"));
 }
 puts("Queue BiDi: reordered fields, empty/unknown levels, ink filtering, malformed data, Unicode passed.");
 return 0;
}
