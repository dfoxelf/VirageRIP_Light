# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Compare auto-fit/rotation with independently transposed TIFFs; no printers."""
from pathlib import Path
import argparse,ctypes,hashlib,json,re,subprocess,time
from ctypes import wintypes
import numpy as np
import tifffile
p=argparse.ArgumentParser();p.add_argument('--build',type=Path,required=True);a=p.parse_args()
b=a.build.resolve();exe=b/'windows/Release/virage-print.exe';work=b/'page-layout-results';work.mkdir(exist_ok=True)
base=[str(exe),'--datadir',str(b/'xml'),'--driver','escp2-p600','--resolution','720sw',
      '--page','A6','--slot','Standard','--black','Installed','--cal-slot','K']
results=[]
def run(args,ok=True):
 r=subprocess.run(args,capture_output=True,timeout=180)
 assert (r.returncode==0)==ok,(args,r.returncode,r.stderr.decode(errors='replace'))
 return r
def placement(log):
 match=re.search(rb'LAYOUT (.*)',log);assert match,log
 fields={k.decode():v.decode() for k,v in re.findall(rb'(\w+)=([^ ]+)',match[1])}
 l,t,r,b=map(float,fields['bounds'].split(','));x,y=map(float,fields['origin'].split(','));w,h=map(float,fields['size'].split(','))
 assert l<=x+1e-6 and t<=y+1e-6 and x+w<=r+2e-6 and y+h<=b+2e-6,fields
 assert int(fields['rotation_buffer_bytes'])<=16*1024*1024
 return fields
rng=np.random.default_rng(666)
for depth in (8,16):
 for channels in (1,3):
  shape=(372,560) if channels==1 else (372,560,3)
  data=rng.integers(0,1<<depth,shape,dtype='uint'+str(depth))
  # Make orientation visible and ensure low 16-bit values are exercised.
  data[:16,:32]=0;data[-16:,-32:]=(1<<depth)-1
  photo='minisblack' if channels==1 else 'rgb'
  src=work/f'source-{channels}-{depth}.tif';reference=work/f'rotated-{channels}-{depth}.tif'
  tifffile.imwrite(src,data,photometric=photo,metadata=None,compression='deflate',rowsperstrip=31,byteorder='>')
  tifffile.imwrite(reference,np.rot90(data,k=-1),photometric=photo,metadata=None,compression='lzw',tile=(32,32))
  expected=work/f'manual-{channels}-{depth}.prn'
  run(base+['--dpi','96','--input',str(reference),'--output',str(expected)])
  expected_data=expected.read_bytes()
  pnm=src.with_suffix('.pgm' if channels==1 else '.ppm')
  pnm.write_bytes(f'P{5 if channels==1 else 6}\n560 372\n{(1<<depth)-1}\n'.encode()+data.astype('>u2' if depth==16 else 'u1').tobytes())
  for input_path in (src,pnm):
   out=work/(input_path.name+'.prn')
   r=run(base+['--fit-page','--input',str(input_path),'--output',str(out)])
   plan=placement(r.stderr)
   assert plan['rotation']=='90' and plan['oriented']=='372x560'
   assert out.read_bytes()==expected_data,input_path
   results.append({'test':input_path.name+'-auto-equals-independent-rotation','layout':plan,
                   'sha256':hashlib.sha256(expected_data).hexdigest()})
  legacy=work/f'fit-resample-{channels}-{depth}.prn'
  r=run(base+['--fit-page','--resample','--input',str(src),'--output',str(legacy)])
  assert legacy.read_bytes()==expected_data and b'legacy --resample is not applied' in r.stderr
  results.append({'test':f'fit-plus-legacy-resample-{channels}-{depth}'})
  out=work/f'fit-no-rotate-{channels}-{depth}.prn'
  r=run(base+['--fit-page','--rotate','0','--input',str(src),'--output',str(out)])
  assert placement(r.stderr)['rotation']=='0'
  results.append({'test':f'fit-forced-unrotated-{channels}-{depth}'})
  out=work/f'force90-{channels}-{depth}.prn'
  run(base+['--rotate','90','--dpi','96','--input',str(src),'--output',str(out)])
  assert out.read_bytes()==expected_data
  results.append({'test':f'force90-native-size-{channels}-{depth}'})

portrait=work/'portrait.tif'
tifffile.imwrite(portrait,np.zeros((560,372),np.uint16),photometric='minisblack',metadata=None)
r=run(base+['--fit-page','--input',str(portrait),'--output','NUL'])
assert placement(r.stderr)['rotation']=='0'
results.append({'test':'portrait-auto-keeps-orientation'})
for args,name in [(['--dpi','72'],'oversize'),(['--rotate','auto'],'auto-without-fit'),
                  (['--fit-page','--left','500'],'invalid-anchor'),(['--fit-page','--dpi','nan'],'invalid-dpi')]:
 out=work/(name+'.prn')
 r=run(base+args+['--input',str(src),'--output',str(out)],ok=False)
 assert not out.exists(),name
 assert b'Output stream failed or was cancelled' not in r.stderr
 results.append({'test':name+'-rejected-before-opening-output'})

# Exercise the user's failing dimensions on the actual printer mode.
user_shape=work/'3508x2480.tif'
mapped=tifffile.memmap(user_shape,shape=(2480,3508),dtype=np.uint8,photometric='minisblack',metadata=None)
row=np.arange(3508,dtype=np.uint16).astype(np.uint8)
for y in range(2480):mapped[y]=row
mapped.flush();del mapped
args=[x for x in base];args[args.index('720sw')]='2880x1440sw'
r=run(args+['--fit-page','--resample','--input',str(user_shape),'--output','NUL'])
plan=placement(r.stderr);assert plan['rotation']=='90'
assert abs(float(plan['size'].split(',')[0])-279)<1e-6
assert abs(float(plan['size'].split(',')[1])-394.65)<1e-6
results.append({'test':'P600-A6-3508x2480-at-2880x1440','layout':plan})

class PMC(ctypes.Structure):
 _fields_=[('cb',wintypes.DWORD),('PageFaultCount',wintypes.DWORD)]+[(n,ctypes.c_size_t) for n in
  ('PeakWorkingSetSize','WorkingSetSize','QuotaPeakPagedPoolUsage','QuotaPagedPoolUsage','QuotaPeakNonPagedPoolUsage','QuotaNonPagedPoolUsage','PagefileUsage','PeakPagefileUsage','PrivateUsage')]
getmem=ctypes.WinDLL('psapi').GetProcessMemoryInfo
getmem.argtypes=[wintypes.HANDLE,ctypes.POINTER(PMC),wintypes.DWORD];getmem.restype=wintypes.BOOL
# Wide source, rotated to portrait; 80 MB input must not turn into a page-sized buffer.
large=work/'large-rotated.tif'
mapped=tifffile.memmap(large,shape=(4000,10000),dtype=np.uint16,photometric='minisblack',metadata=None)
for y in range(4000):mapped[y]=np.arange(10000,dtype=np.uint16)
mapped.flush();del mapped
with (work/'memory.log').open('wb') as log:
 child=subprocess.Popen(base+['--fit-page','--input',str(large),'--output','NUL'],stderr=log,stdout=subprocess.DEVNULL)
 peak=private=0;started=time.monotonic()
 while child.poll() is None:
  counters=PMC();counters.cb=ctypes.sizeof(counters)
  if getmem(int(child._handle),ctypes.byref(counters),ctypes.sizeof(counters)):
   peak=max(peak,counters.PeakWorkingSetSize);private=max(private,counters.PrivateUsage)
  if time.monotonic()-started>180:child.kill();raise AssertionError('Rotation memory test timed out')
  time.sleep(.005)
 assert child.returncode==0,(work/'memory.log').read_text(errors='replace')
 assert peak<80*1024*1024
plan=placement((work/'memory.log').read_bytes());assert plan['rotation']=='90'
results.append({'test':'bounded-full-pipeline-rotation-memory','source_bytes':large.stat().st_size,
                'peak_working_set_bytes':peak,'peak_private_bytes':private,'layout':plan,
                'seconds':round(time.monotonic()-started,3)})
(work/'results.json').write_text(json.dumps(results,indent=2)+'\n',encoding='utf-8')
print('Page layout checks passed:',len(results),results[-1],flush=True)
