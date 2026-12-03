# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Read-only native thumbnail/layout checks after the user's rebuild."""
from pathlib import Path
import argparse,json,struct,subprocess
p=argparse.ArgumentParser();p.add_argument('--build',required=True,type=Path);a=p.parse_args();b=a.build.resolve()
w=b/'preview-results';w.mkdir(exist_ok=True)
exe=b/'windows/Release/virage-print.exe'
base=[str(exe),'--datadir',str(b/'xml'),'--driver','escp2-p600','--resolution','720sw','--page','A6','--slot','Standard','--black','Installed','--cal-slot','K']
source=w/'preview.pgm';source.write_bytes(b'P5\n64 32\n255\n'+bytes((y*7+x)%256 for y in range(32) for x in range(64)))
def run(options,ok=True):
    r=subprocess.run(base+['--input',str(source)]+options,capture_output=True,timeout=60)
    assert (r.returncode==0)==ok,r.stderr
    return r
results=[]
thumb=w/'thumb.bmp';r=run(['--preview',str(thumb),'--preview-max','32']);meta=json.loads(r.stdout)
data=thumb.read_bytes();width,height=struct.unpack_from('<ii',data,18)
assert width==32 and height==-16 and len(data)==54+96*16 and meta['source_width']==64
for y in range(16):
    for x in range(32):
        value=((y*31//15)*7+x*63//31)%256
        assert data[54+y*96+x*3:54+y*96+x*3+3]==bytes([value]*3)
results.append({'test':'bounded-top-down-thumbnail','source_rows':32,'thumbnail_rows':16,'bytes':len(data)})
r=run(['--layout-info','--fit-page']);layout=json.loads(r.stdout)
assert layout['bounds']==[9,0,288,420] and layout['rotation']==90,layout
assert all(abs(layout[k]-v)<1e-6 for k,v in {'left_pt':43.5,'top_pt':0,'width_pt':210,'height_pt':420}.items()),layout
assert b'STREAM ' not in r.stderr
results.append({'test':'native-layout-without-output','layout':layout})
for options in (['--layout-info','--host','127.0.0.1'],['--preview',str(thumb),'--printer','unused'],['--layout-info','--output',str(w/'must-not-open.prn')]):
    run(options,ok=False);results.append({'test':'reject-print-transport','options':options})
assert not (w/'must-not-open.prn').exists()
run(['--preview',str(source)],ok=False)
results.append({'test':'input-file-overwrite-rejected'})
(w/'results.json').write_text(json.dumps(results,indent=2)+'\n')
print('Native read-only preview checks passed:',len(results))
