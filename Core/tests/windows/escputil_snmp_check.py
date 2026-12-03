# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Local SNMP fixtures: unknown BDC inks, complete supplies and colorant names.

The unknown ink code is synthetic, not a claimed P700/P900 wire identifier.
No printer is contacted; the UDP server binds loopback only.
"""
from pathlib import Path
import argparse, errno, json, os, socket, struct, subprocess, sys, threading

p=argparse.ArgumentParser()
p.add_argument('--runtime',type=Path,required=True)
p.add_argument('--data',type=Path)
a=p.parse_args()
names=['Photo Black','Matte Black','Cyan','Light Cyan','Vivid Magenta',
       'Vivid Light Magenta','Yellow','Gray','Light Gray','Violet']
supplies='1.3.6.1.2.1.43.11.1.1.'
colors='1.3.6.1.2.1.43.12.1.1.4.1'
bdcbase='1.3.6.1.4.1.1248.1.2.2.1.1.1.4'

def tlv(tag,b):
    n=len(b)
    length=bytes([n]) if n<128 else bytes([0x81,n]) if n<256 else b'\x82'+n.to_bytes(2,'big')
    return bytes([tag])+length+b

def read(b,pos=0):
    tag,n=b[pos:pos+2];start=pos+2
    if n&128:
        count=n&127;n=int.from_bytes(b[start:start+count],'big');start+=count
    return tag,b[start:start+n],start+n

def oid(text):
    out=bytearray([43])
    for value in map(int,text.split('.')[2:]):
        parts=[value&127];value>>=7
        while value:parts.append((value&127)|128);value>>=7
        out.extend(reversed(parts))
    return bytes(out)

def oid_text(b):
    parts=[1,3];value=0
    for c in b[1:]:
        value=(value<<7)|(c&127)
        if not c&128:parts.append(value);value=0
    return '.'.join(map(str,parts))

def integer(n):
    raw=n.to_bytes(4,'big',signed=True)
    while len(raw)>1 and raw[0]==0 and raw[1]<128:raw=raw[1:]
    return tlv(2,raw)

def fixture(mode):
    server=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
    try:server.bind(('127.0.0.1',161))
    except OSError as exc:
        server.close()
        if exc.errno in (errno.EADDRINUSE,errno.EACCES) or getattr(exc,'winerror',None) in (10013,10048):
            print('SNMP fixture skipped: loopback UDP 161 is occupied or unavailable');sys.exit(77)
        raise
    server.settimeout(.1);stop=threading.Event();failures=[];calls=[]
    count=1 if mode=='incomplete' else 10
    def respond():
        try:
            while not stop.is_set():
                try:b,address=server.recvfrom(8192)
                except socket.timeout:continue
                _,msg,_=read(b);_,version,pos=read(msg);_,community,pos=read(msg,pos)
                _,pdu,_=read(msg,pos);_,rid,pos=read(pdu);_,_,pos=read(pdu,pos);_,_,pos=read(pdu,pos)
                _,bindings,_=read(pdu,pos);pos=0;requested=[]
                while pos<len(bindings):
                    _,row,pos=read(bindings,pos);_,key,_=read(row);requested.append(oid_text(key))
                calls.append(requested);rows=[];status=0
                for key in requested:
                    if key==bdcbase:
                        data=bytes([3,0,23])
                        if mode!='known_short':data+=bytes([0x7e,7,45])
                        body=bytes([1,1,4,15,len(data)+1,3])+data
                        value=tlv(4,b'@BDC ST2\r\n'+struct.pack('<H',len(body))+body)
                        result=key+'.0'
                    elif key.startswith(supplies):
                        suffix=key[len(supplies):].split('.');column=int(suffix[0]);index=int(suffix[-1])+1 if len(suffix)>1 else 1
                        if mode=='essential' and column==3:status=2
                        if index>count:result=supplies+str(column+1)+'.1.1';value=tlv(5,b'')
                        else:
                            result=supplies+str(column)+'.1.'+str(index)
                            if column==3:value=integer(index)
                            elif column==5:value=integer(5)
                            elif column==6:value=tlv(4,(names[index-1] if mode=='essential' else 'Ink Cartridge').encode())
                            elif column==8:value=integer(100)
                            elif column==9:value=integer(80-index)
                            else:raise AssertionError(column)
                    elif key==colors or key.startswith(colors+'.'):
                        index=int(key.rsplit('.',1)[1])+1 if key!=colors else 1
                        if index>count:result='1.3.6.1.2.1.43.13.1';value=tlv(5,b'')
                        else:result=colors+'.'+str(index);value=tlv(4,names[index-1].encode())
                    else:raise AssertionError(key)
                    rows.append(tlv(48,tlv(6,oid(result))+value))
                reply=tlv(48,tlv(2,version)+tlv(4,community)+tlv(0xa2,tlv(2,rid)+integer(status)+integer(0)+tlv(48,b''.join(rows))))
                server.sendto(reply,address)
        except BaseException as exc:failures.append(str(exc))
    thread=threading.Thread(target=respond);thread.start()
    env=dict(os.environ,STP_DATA_PATH=str(a.data or a.runtime/'xml'))
    try:
        result=subprocess.run([str(a.runtime/'escputil.exe'),'--status-tcp','127.0.0.1','--model','escp2-p900'],env=env,capture_output=True,text=True,timeout=15)
    finally:stop.set();thread.join(2);server.close()
    assert not failures,failures
    assert result.returncode==0,(mode,result.returncode,result.stdout,result.stderr)
    snapshot=json.loads(result.stdout)
    assert snapshot['state']==4,'Supply fallback lost the reported device state'
    if mode=='incomplete':
        assert [x['name'] for x in snapshot['inks']]==['C','Ink 7E'],snapshot
        assert [x['percent'] for x in snapshot['inks']]==[23,45],snapshot
    else:
        assert [x['name'] for x in snapshot['inks']]==names,snapshot
        assert snapshot['inks'][-1]['percent']==70,snapshot
        if mode!='essential':assert any(x[0].startswith(colors) for x in calls)
    print(mode+': passed; local queries='+str(len(calls)))

for mode in ['unknown_bdc','known_short','incomplete','essential']:fixture(mode)
print('SNMP supply/colorant fallback, Violet names, expected channel count and BDC preservation passed; physical printer jobs=0')


# An explicit Initialize GET is separate from telemetry. Require a positive,
# correctly framed acknowledgement and never retry a command after timeout.
def cancel_fixture(mode):
    server=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
    try:server.bind(('127.0.0.1',161))
    except OSError as exc:
        if exc.errno in (errno.EACCES,errno.EADDRINUSE):sys.exit(77)
        raise
    server.settimeout(.1);stop=threading.Event();calls=[];failures=[]
    command='1.3.6.1.4.1.1248.1.2.2.44.1.1.2.1.114.115.1.0.1'
    def respond():
        try:
            while not stop.is_set():
                try:packet,address=server.recvfrom(8192)
                except socket.timeout:continue
                _,message,_=read(packet);_,version,pos=read(message);_,community,pos=read(message,pos)
                operation,pdu,_=read(message,pos);_,rid,pos=read(pdu)
                _,_,pos=read(pdu,pos);_,_,pos=read(pdu,pos);_,bindings,_=read(pdu,pos)
                _,row,_=read(bindings);_,key,pos=read(row)
                calls.append((operation,int.from_bytes(version,'big'),oid_text(key)))
                assert calls[-1]==(0xa0,0,command),calls[-1]
                value=b'\0rs:01:OK;\x0c'
                if mode=='refused':value=b'\0rs:01:NA;\x0c'
                if mode=='truncated':value=b'\0rs:01:OK'
                if mode=='without_nul':value=value[1:]
                returned=command if mode!='wrong_oid' else command+'.0'
                if mode=='wrong_id':rid=(int.from_bytes(rid,'big')+1).to_bytes(4,'big')
                row=tlv(48,tlv(6,oid(returned))+tlv(4,value))
                reply=tlv(48,tlv(2,version)+tlv(4,community)+tlv(0xa2,tlv(2,rid)+integer(0)+integer(0)+tlv(48,row)))
                server.sendto(reply,address)
        except BaseException as error:failures.append(str(error))
    thread=threading.Thread(target=respond);thread.start()
    try:
        env=dict(os.environ,STP_DATA_PATH=str(a.data or a.runtime/'xml'))
        result=subprocess.run([str(a.runtime/'escputil.exe'),'-q','--cancel-print','--host','127.0.0.1'],env=env,capture_output=True,text=True,timeout=10)
    finally:stop.set();thread.join(2);server.close()
    assert not failures,failures
    assert len(calls)==1,('Cancellation was repeated',calls)
    accepted=mode in ('accepted','without_nul')
    assert (result.returncode==0)==accepted,(mode,result.stdout,result.stderr)
    assert ('network_control=accepted' in result.stderr)==accepted,(mode,result.stderr)
    print('Cancel '+mode+': passed')
for mode in ('accepted','without_nul','refused','truncated','wrong_oid','wrong_id'):cancel_fixture(mode)
