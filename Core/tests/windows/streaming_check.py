# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

"""No-printer Windows streaming checks: byte order, backpressure and memory.

GPL-3.0-only. TCP traffic is confined to a local test receiver.
"""
from pathlib import Path
import argparse, ctypes, hashlib, json, os, random, re, socket, struct, subprocess, threading, time
from ctypes import wintypes

p=argparse.ArgumentParser();p.add_argument('--build',type=Path,required=True);a=p.parse_args()
build=a.build.resolve();exe=build/'windows/Release/virage-print.exe'
work=build/'streaming-results-p600';work.mkdir(exist_ok=True)
base=[str(exe),'--datadir',str(build/'xml'),'--driver','escp2-p600','--resolution','720sw',
      '--page','A4','--dpi','720','--cal-slot','K','--buffer-kib','4']
results=[]
def run(arguments,ok=True,timeout=120):
 r=subprocess.run(arguments,capture_output=True,timeout=timeout)
 if ok:assert r.returncode==0,(arguments,r.returncode,r.stderr.decode('utf-8',errors='replace'))
 return r
def stats(log):
 s=re.search(rb'STREAM (.*)',log);assert s,log[-1000:]
 return {k.decode():int(v) for k,v in re.findall(rb'(\w+)=(-?\d+)',s[1])}
def image(path,width,height,depth=8,crlf=False):
 row=bytes([32])+random.Random(543).randbytes(width-1)
 if depth==16:row=b''.join(struct.pack('>H',v*257) for v in row)
 nl=b'\r\n' if crlf else b'\n'
 with path.open('wb') as f:
  f.write(b'P5'+nl+f'{width} {height}'.encode()+nl+str((1<<depth)-1).encode()+nl)
  for _ in range(height):f.write(row)

input8=work/'gray8.pgm';image(input8,1200,1800)
reference=work/'reference.prn'
r=run(base+['--input',str(input8),'--output',str(reference)])
expected=reference.read_bytes();assert len(expected)>8192
s=stats(r.stderr);assert s['output_capacity']==8192 and s['produced']==s['sent']==len(expected)
results.append({'test':'file_generation_two_fixed_buffers','bytes':len(expected),'stats':s})
for depth,crlf in [(8,True),(16,False)]:
 path=work/f'gray{depth}-{crlf}.pgm';image(path,1200,1800,depth,crlf)
 output=work/f'gray{depth}-{crlf}.prn'
 r=run(base+['--input',str(path),'--output',str(output),'--prefill-buffers','2'])
 assert output.read_bytes()==expected
 results.append({'test':f'PNM_{depth}_CRLF_{crlf}_prefill_2_byte_exact'})
r=run(base+['--input',str(input8),'--output','-'])
assert r.stdout==expected
results.append({'test':'binary_stdout_byte_exact'})

# Exercise UTF-8 input, output and explicit data-directory paths.
unicode_dir=work/'Unicode-\u0422\u0435\u0441\u0442-\u00fc';unicode_dir.mkdir(exist_ok=True)
uinput=unicode_dir/'\u0418\u0437\u043e\u0431\u0440\u0430\u0436\u0435\u043d\u0438\u0435.pgm';uinput.write_bytes(input8.read_bytes())
uoutput=unicode_dir/'\u041f\u0435\u0447\u0430\u0442\u044c.prn'
r=run(base+['--input',str(uinput),'--output',str(uoutput)])
assert uoutput.read_bytes()==expected
results.append({'test':'Unicode_input_output_byte_exact'})

received=bytearray();first_raster_at=None;receiver_error=[]
server=socket.socket();server.bind(('127.0.0.1',0));server.listen(1);server.settimeout(30)
port=server.getsockname()[1]
def receive():
 global first_raster_at
 try:
  c,_=server.accept()
  with c:
   c.settimeout(30)
   while True:
    b=c.recv(1024)
    if not b:break
    received.extend(b)
    if first_raster_at is None and b'\x1bi' in received:first_raster_at=time.monotonic()
    time.sleep(.003)
 except Exception as e:receiver_error.append(repr(e))
 finally:server.close()
thread=threading.Thread(target=receive);thread.start()
r=run(base+['--input',str(input8),'--host','127.0.0.1','--port',str(port)],timeout=120)
process_finished=time.monotonic();thread.join(60)
assert not thread.is_alive() and not receiver_error,receiver_error
assert received==expected and first_raster_at is not None and first_raster_at<process_finished
s=stats(r.stderr);assert s['producer_wait_ms']>0 and s['output_capacity']==8192 and s['sent']==len(expected)
results.append({'test':'slow_loopback_TCP_byte_exact_with_backpressure','stats':s,
                'raster_received_before_process_exit':True,'sha256':hashlib.sha256(received).hexdigest()})

# No printer is opened in this test. A closed local TCP port must propagate
# failure through the sender to the producer and terminate without deadlock.
dead=socket.socket();dead.bind(('127.0.0.1',0));port=dead.getsockname()[1];dead.close()
r=run(base+['--input',str(input8),'--host','127.0.0.1','--port',str(port)],ok=False,timeout=40)
assert r.returncode!=0 and stats(r.stderr)['error']!=0
results.append({'test':'connection_failure_aborts_producer_without_deadlock'})
r=run(base+['--input',str(input8),'--output',str(input8)],ok=False)
assert r.returncode!=0 and input8.stat().st_size>1200*1800
results.append({'test':'same_input_output_rejected'})
bad=work/'truncated.pgm';bad.write_bytes(b'P5\n100 100\n255\nabc')
r=run(base+['--input',str(bad),'--output',str(work/'bad.prn')],ok=False)
assert r.returncode!=0
results.append({'test':'truncated_source_rejected_before_output'})

class Counters(ctypes.Structure):
 _fields_=[('cb',wintypes.DWORD),('PageFaultCount',wintypes.DWORD)]+[(n,ctypes.c_size_t) for n in (
 'PeakWorkingSetSize','WorkingSetSize','QuotaPeakPagedPoolUsage','QuotaPagedPoolUsage',
 'QuotaPeakNonPagedPoolUsage','QuotaNonPagedPoolUsage','PagefileUsage','PeakPagefileUsage','PrivateUsage')]
kernel=ctypes.WinDLL('kernel32',use_last_error=True);psapi=ctypes.WinDLL('psapi',use_last_error=True)
kernel.OpenProcess.argtypes=[wintypes.DWORD,wintypes.BOOL,wintypes.DWORD];kernel.OpenProcess.restype=wintypes.HANDLE
kernel.CloseHandle.argtypes=[wintypes.HANDLE]
psapi.GetProcessMemoryInfo.argtypes=[wintypes.HANDLE,ctypes.POINTER(Counters),wintypes.DWORD]
memory=[]
for height in (1000,30000):
 path=work/f'memory-{height}.pgm';image(path,8000,height)
 args=[str(exe),'--datadir',str(build/'xml'),'--driver','escp2-p600','--resolution','720sw',
       '--page','A4','--dpi','2880','--cal-slot','K','--input',str(path),'--output','NUL']
 with (work/f'memory-{height}.log').open('wb') as log:
  process=subprocess.Popen(args,stdout=subprocess.DEVNULL,stderr=log)
  handle=kernel.OpenProcess(0x0410,False,process.pid);assert handle,ctypes.get_last_error()
  private=peak=0;start=time.monotonic()
  try:
   while process.poll() is None:
    counters=Counters();counters.cb=ctypes.sizeof(counters)
    if psapi.GetProcessMemoryInfo(handle,ctypes.byref(counters),counters.cb):
     private=max(private,counters.PrivateUsage);peak=max(peak,counters.PeakWorkingSetSize)
    if time.monotonic()-start>180:process.kill();raise AssertionError('Memory test timed out')
    time.sleep(.01)
  finally:kernel.CloseHandle(handle)
  assert process.returncode==0,(work/f'memory-{height}.log').read_text(errors='replace')
 memory.append({'height':height,'source_bytes':path.stat().st_size,'peak_private_bytes':private,
                'peak_working_set_bytes':peak,'stats':stats((work/f'memory-{height}.log').read_bytes())})
 print('Memory',memory[-1],flush=True)
assert memory[1]['peak_private_bytes']<160*1024*1024,memory
assert memory[1]['peak_private_bytes']-memory[0]['peak_private_bytes']<32*1024*1024,memory
assert memory[1]['stats']['output_capacity']==memory[0]['stats']['output_capacity']==512*1024
results.append({'test':'memory_independent_of_full_source_page','measurements':memory})
(work/'results.json').write_text(json.dumps(results,indent=2)+'\n',encoding='utf-8')
print('Windows streaming checks passed',len(results),flush=True)
