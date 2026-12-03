# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""File-only integration checks to run after the user's native rebuild."""
from pathlib import Path
import argparse,json,struct,subprocess
p=argparse.ArgumentParser();p.add_argument('--build',required=True,type=Path);a=p.parse_args();b=a.build.resolve()
w=b/'raster-precision-results';w.mkdir(exist_ok=True)
base=[str(b/'windows/Release/virage-print.exe'),'--datadir',str(b/'xml'),'--driver','escp2-p600',
      '--resolution','720sw','--page','A6','--cal-slot','K','--dpi','360']
results=[]
def image(name,depth,channels,values):
    f=w/name
    data=bytes(values) if depth==8 else b''.join(struct.pack('>H',v) for v in values)
    f.write_bytes(('P6' if channels==3 else 'P5').encode()+f'\n64 32\n{255 if depth==8 else 65535}\n'.encode()+data)
    return f
def render(src,opts,name,ok=True):
    out=w/name
    r=subprocess.run(base+['--input',str(src),'--output',str(out)]+opts,capture_output=True,timeout=120)
    assert (r.returncode==0)==ok,(opts,r.stderr.decode(errors='replace'))
    if not ok:assert not out.exists()
    return out,r
for channels in (1,3):
    values8=[(i*13)%256 for i in range(64*32*channels)]
    values16=[(i*191+17)%65536 for i in range(64*32*channels)]
    src8=image(f'source{channels}-8.pnm',8,channels,values8)
    src16=image(f'source{channels}-16.pnm',16,channels,values16)
    expanded=image(f'expanded{channels}.pnm',16,channels,[v*257 for v in values8])
    reduced=image(f'reduced{channels}.pnm',8,channels,[(v+128)//257 for v in values16])
    for src,reference,depth in ((src8,expanded,'16'),(src16,reduced,'8'),(src8,src8,'8'),(src16,src16,'16')):
        for rotation in ('0','90'):
            out,r=render(src,['--raster-depth',depth,'--rotate',rotation],'selected.prn')
            expected,_=render(reference,['--rotate',rotation],'reference.prn')
            assert out.read_bytes()==expected.read_bytes()
            assert f'raster_bits={depth}'.encode() in r.stderr
            results.append({'channels':channels,'depth':int(depth),'rotation':int(rotation),'byte_exact':True})
    out,_=render(src8,['--ColorModel','QTRIP16'],'alias16.prn')
    expected,_=render(expanded,[],'alias-reference.prn')
    assert out.read_bytes()==expected.read_bytes();results.append({'test':'QTRIP16-real-expansion','channels':channels})
    out,_=render(src16,['--ColorModel','QTRIP'],'alias8.prn')
    expected,_=render(reduced,[],'alias-reference.prn')
    assert out.read_bytes()==expected.read_bytes();results.append({'test':'QTRIP-real-reduction','channels':channels})
for opts in (['--raster-depth','15'],['--raster-depth','8','--ColorModel','QTRIP16']):
    render(src8,opts,'must-not-open.prn',ok=False);results.append({'test':'invalid-depth-preflight','options':opts})
(w/'results.json').write_text(json.dumps(results,indent=2)+'\n')
print('Raster precision checks passed:',len(results))
