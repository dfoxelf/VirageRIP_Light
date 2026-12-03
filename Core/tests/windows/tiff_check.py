# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

"""Native TIFF precision/integration/memory checks, no printer access.

Fixture generation requires numpy, tifffile and imagecodecs (test-only).
GPL-3.0-only.
"""
from pathlib import Path
import argparse,ctypes,hashlib,json,os,struct,subprocess,time
import numpy as np
import tifffile
from ctypes import wintypes
p=argparse.ArgumentParser();p.add_argument('--build',required=True,type=Path);a=p.parse_args()
b=a.build.resolve();work=b/'tiff-results';work.mkdir(exist_ok=True)
exe=b/'windows/Release/virage-print.exe';reader=b/'windows/Release/test-tiff-reader.exe'
base=[str(exe),'--datadir',str(b/'xml'),'--driver','escp2-p600','--resolution','720sw',
      '--page','A4','--dpi','720','--cal-slot','K','--buffer-kib','4']
results=[]
def run(args,ok=True):
 r=subprocess.run(args,capture_output=True,timeout=180)
 if ok:assert r.returncode==0,(args,r.returncode,r.stderr.decode(errors='replace'))
 else:assert r.returncode!=0,(args,r.stderr)
 return r
def check(name,array,expected=None,**kw):
 path=work/(name+'.tif');out=work/(name+'.raw')
 tifffile.imwrite(path,array,metadata=None,**kw)
 run([str(reader),str(path),str(out)])
 if expected is None:expected=array
 if kw.get('planarconfig')=='separate':expected=np.moveaxis(expected,0,-1)
 header,data=out.read_bytes().split(b'\n',1)
 channels=1 if expected.ndim==2 else expected.shape[-1]
 assert header==f'{expected.shape[1]} {expected.shape[0]} {channels} {np.iinfo(expected.dtype).max}'.encode(),name
 assert data==expected.astype(expected.dtype.newbyteorder('<')).tobytes(),name
 out.unlink()
 results.append({'test':name,'normalized_samples_exact':True})
 return path,expected
rng=np.random.default_rng(98765)
fixtures=[]
for depth in (8,16):
 dtype=np.dtype('uint'+str(depth));maximum=(1<<depth)-1
 gray=rng.integers(0,maximum+1,(57,113),dtype=dtype)
 rgb=rng.integers(0,maximum+1,(57,113,3),dtype=dtype)
 for channels,arr,photo in [('gray',gray,'minisblack'),('rgb',rgb,'rgb')]:
  for compression in (None,'lzw','deflate','packbits'):
   path,expected=check(f'{channels}{depth}-{compression}',arr,photometric=photo,compression=compression,rowsperstrip=13)
   if compression=='deflate':fixtures.append((path,expected))
  for endian in ('<','>'):
   check(f'{channels}{depth}-tile-{endian==">"}',arr,photometric=photo,byteorder=endian,tile=(16,32),compression='lzw',predictor=True)
  check(f'{channels}{depth}-single-strip',arr,photometric=photo,compression='deflate',rowsperstrip=57,predictor=True)
  for orientation in (2,3,4):
   expected=arr[:,::-1] if orientation==2 else arr[::-1,::-1] if orientation==3 else arr[::-1]
   check(f'{channels}{depth}-orient{orientation}',arr,expected=expected,photometric=photo,
         compression='lzw',rowsperstrip=19,extratags=[(274,'H',1,orientation,False)])
 check(f'gray{depth}-whitezero',maximum-gray,expected=gray,photometric='miniswhite',compression='deflate')
 for tiled in (False,True):
  check(f'rgb{depth}-planar-{tiled}',np.moveaxis(rgb,-1,0),photometric='rgb',planarconfig='separate',
        compression='deflate',**({'tile':(16,32)} if tiled else {'rowsperstrip':13}))
 for channels,arr,photo in [('gray',gray,'minisblack'),('rgb',rgb,'rgb')]:
  arr3=arr[...,None] if channels=='gray' else arr
  alpha=rng.integers(0,maximum+1,(57,113,1),dtype=dtype)
  for associated in (False,True):
   values=(arr3.astype('uint64')*alpha//maximum).astype(dtype) if associated else arr3
   image=np.concatenate([values,alpha],axis=-1)
   if associated:expect=np.minimum(values.astype('uint64')+maximum-alpha,maximum).astype(dtype)
   else:expect=((values.astype('uint64')*alpha+np.uint64(maximum)*(maximum-alpha)+maximum//2)//maximum).astype(dtype)
   if channels=='gray':expect=expect[...,0]
   check(f'{channels}{depth}-alpha-{associated}',image,expected=expect,photometric=photo,
         extrasamples=['assocalpha' if associated else 'unassalpha'],compression='lzw')
 # Explicitly include low-byte differences: 16-bit preservation cannot pass by upscaling 8-bit.
 if depth==16:
  low=np.arange(113*57,dtype=np.uint16).reshape(57,113)
  check('gray16-low-bits',low,photometric='minisblack',compression='deflate',predictor=True,byteorder='>')
  assert np.any(low%257)
 # Unicode path is opened through TIFFOpenWExt.
 check('Unicode-\u0422\u0435\u0441\u0442-'+str(depth),gray,photometric='minisblack',compression='lzw')
 check('BigTIFF-'+str(depth),gray,photometric='minisblack',compression='deflate',bigtiff=True)

# Compare actual P600 PRN bytes against the established PGM/PPM input path.
for path,arr in fixtures:
 channels=1 if arr.ndim==2 else 3;maximum=np.iinfo(arr.dtype).max
 pnm=path.with_suffix('.pgm' if channels==1 else '.ppm')
 pnm.write_bytes(f'P{5 if channels==1 else 6}\n{arr.shape[1]} {arr.shape[0]}\n{maximum}\n'.encode()+arr.astype('>u2' if maximum==65535 else 'u1').tobytes())
 outs=[]
 for src in (path,pnm):
  out=src.with_suffix(src.suffix+'.prn');run(base+['--input',str(src),'--output',str(out)])
  outs.append(out.read_bytes())
 assert outs[0]==outs[1],path
 results.append({'test':path.stem+'-P600-stream-equals-PNM','sha256':hashlib.sha256(outs[0]).hexdigest()})

# Invalid/unsupported inputs must fail with an explanation, never silently downconvert.
invalid=[('float',np.zeros((20,20),np.float32),dict(photometric='minisblack')),
         ('cmyk',np.zeros((20,20,4),np.uint8),dict(photometric='separated')),
         ('rotate90',np.zeros((20,20),np.uint8),dict(photometric='minisblack',extratags=[(274,'H',1,6,False)]))]
for name,arr,kw in invalid:
 src=work/(name+'.tif');tifffile.imwrite(src,arr,metadata=None,**kw)
 out=src.with_suffix('.prn');run(base+['--input',str(src),'--output',str(out)],ok=False)
 assert not out.exists()
 results.append({'test':'reject-'+name+'-before-output'})
src=work/'multipage.tif'
with tifffile.TiffWriter(src) as writer:
 for _ in range(2):writer.write(np.zeros((20,20),np.uint8),photometric='minisblack',metadata=None)
run(base+['--input',str(src),'--output',str(work/'multipage.prn')],ok=False)
results.append({'test':'reject-multipage'})
src=work/'truncated.tif';data=fixtures[0][0].read_bytes();src.write_bytes(data[:len(data)//2])
run(base+['--input',str(src),'--output',str(work/'truncated.prn')],ok=False)
results.append({'test':'reject-truncated-compressed-data'})
src=fixtures[0][0];before=hashlib.sha256(src.read_bytes()).hexdigest()
run(base+['--input',str(src),'--output',str(src)],ok=False)
assert hashlib.sha256(src.read_bytes()).hexdigest()==before
results.append({'test':'same-TIFF-input-output-preserved'})

class PMC(ctypes.Structure):
 _fields_=[('cb',wintypes.DWORD),('PageFaultCount',wintypes.DWORD)]+[(n,ctypes.c_size_t) for n in
  ('PeakWorkingSetSize','WorkingSetSize','QuotaPeakPagedPoolUsage','QuotaPagedPoolUsage','QuotaPeakNonPagedPoolUsage','QuotaNonPagedPoolUsage','PagefileUsage','PeakPagefileUsage','PrivateUsage')]
getmem=ctypes.WinDLL('psapi').GetProcessMemoryInfo
getmem.argtypes=[wintypes.HANDLE,ctypes.POINTER(PMC),wintypes.DWORD];getmem.restype=wintypes.BOOL
measurements=[]
for height in (2000,60000):
 src=work/f'memory-{height}.tif'
 # A single uncompressed strip spanning 240 MB must not become a 240 MB allocation.
 mapped=tifffile.memmap(src,shape=(height,2000),dtype=np.uint16,photometric='minisblack',rowsperstrip=height,metadata=None)
 row=np.arange(2000,dtype=np.uint16)*31
 for y in range(height):mapped[y]=row
 mapped.flush();del mapped
 with (work/f'memory-{height}.log').open('wb') as log:
  child=subprocess.Popen([str(reader),str(src),'NUL'],stdout=subprocess.DEVNULL,stderr=log)
  peak=private=0
  while child.poll() is None:
   counters=PMC();counters.cb=ctypes.sizeof(counters)
   if getmem(int(child._handle),ctypes.byref(counters),ctypes.sizeof(counters)):
    peak=max(peak,counters.PeakWorkingSetSize);private=max(private,counters.PrivateUsage)
   time.sleep(.002)
  assert child.returncode==0
 measurements.append(dict(source_bytes=src.stat().st_size,height=height,peak_working_set_bytes=peak,peak_private_bytes=private))
 assert peak<80*1024*1024,measurements
assert measurements[-1]['peak_private_bytes']<measurements[0]['peak_private_bytes']+16*1024*1024,measurements
results.append({'test':'bounded-TIFF-memory-single-strip-240MB','measurements':measurements})

# Include the complete renderer/sender path, rather than only the TIFF reader.
with (work/'memory-P600-pipeline.log').open('wb') as log:
 child=subprocess.Popen(base+['--dpi','5760','--buffer-kib','256','--input',str(src),'--output','NUL'],
                        stdout=subprocess.DEVNULL,stderr=log)
 peak=private=0;started=time.monotonic()
 while child.poll() is None:
  counters=PMC();counters.cb=ctypes.sizeof(counters)
  if getmem(int(child._handle),ctypes.byref(counters),ctypes.sizeof(counters)):
   peak=max(peak,counters.PeakWorkingSetSize);private=max(private,counters.PrivateUsage)
  if time.monotonic()-started>180:child.kill();raise AssertionError('P600 TIFF memory test timeout')
  time.sleep(.005)
 assert child.returncode==0,(work/'memory-P600-pipeline.log').read_text(errors='replace')
 assert peak<120*1024*1024
results.append({'test':'P600-TIFF-240MB-complete-pipeline-memory','source_bytes':src.stat().st_size,
                'peak_working_set_bytes':peak,'peak_private_bytes':private})

# Defeat whole-compressed-strip buffering as well: incompressible data makes
# one Deflate strip larger than the decoder's 32 MiB allocation budget.
raw=work/'random-source.dat'
mapped=np.memmap(raw,mode='w+',dtype=np.uint16,shape=(12000,2000))
for start in range(0,12000,1000):mapped[start:start+1000]=rng.integers(0,65536,(1000,2000),dtype=np.uint16)
mapped.flush();src=work/'large-compressed-strip.tif'
tifffile.imwrite(src,mapped,photometric='minisblack',metadata=None,compression='deflate',rowsperstrip=12000)
del mapped
assert src.stat().st_size>32*1024*1024
run([str(reader),str(src),str(work/'large-compressed-strip.raw')])
with (work/'large-compressed-strip.raw').open('rb') as decoded,raw.open('rb') as expected:
 assert decoded.readline()==b'2000 12000 1 65535\n'
 while True:
  chunk=expected.read(1024*1024)
  if not chunk:break
  assert decoded.read(len(chunk))==chunk
 assert decoded.read(1)==b''
results.append({'test':'large-compressed-single-strip-chunked-and-byte-exact','source_bytes':src.stat().st_size})
(work/'results.json').write_text(json.dumps(results,indent=2)+'\n')
print(f'{len(results)} TIFF checks passed; 16-bit samples and P600 streams exact; memory:',measurements,flush=True)
