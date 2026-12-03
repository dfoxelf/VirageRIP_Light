# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Independent numeric vectors, native rendering and preflight; no physical printer."""
from pathlib import Path
import argparse,hashlib,json,subprocess,xml.etree.ElementTree as ET,struct
p=argparse.ArgumentParser();p.add_argument('--build',required=True,type=Path);a=p.parse_args();b=a.build.resolve()
exe=b/'windows/Release/virage-print.exe';submit=b/'windows/Release/virage-submit.exe';w=b/'profile-blend-results';w.mkdir(exist_ok=True)
for name in ('linear','square','on','off'):
 values=[i*257 if name=='linear' else int(65535*(i/255)**2+.5) if name=='square' else 65535 if name=='on' and i else 0 for i in range(256)]
 (w/(name+'.quad')).write_text('## QuadToneRIP K,C,M,Y\n'+''.join('# '+ink+' Curve\n'+''.join(str(v if ink=='K' else 0)+'\n' for v in values) for ink in ('K','C','M','Y')))
base=[str(exe),'--datadir',str(b/'xml'),'--driver','escp2-p600'];results=[]
def run(args,ok=True):
 r=subprocess.run(base+args,capture_output=True,timeout=120)
 assert (r.returncode==0)==ok,(args,r.returncode,r.stderr.decode(errors='replace'))
 return r
vectors=json.loads(Path(__file__).with_name('profile_blend_vectors.json').read_text())['cases']
for vector in vectors:
 names=['linear','square','on'] if vector['source']=='mixed' else [vector['source'],'off','off'];args=[]
 for k,name in enumerate(names):
  args+=['--ripCurve'+str(k+1),str(w/(name+'.quad'))]
  for j,region in enumerate('HMS'):args+=['--ripBlend'+str(k+1)+region,str(vector['weights'][k][j])]
 args+=['--ripGamma',str(vector['gamma']),'--ripLimit',str(vector['limit'])]
 export=w/'effective.tiragecurves';run(args+['--export-profile',str(export)])
 values=[int(float(v)) for v in ET.parse(export).getroot().find('.//sequence').text.split()]
 digest=hashlib.sha256(b''.join(v.to_bytes(2,'little') for v in values)).hexdigest()
 assert digest==vector['table_sha256'],(vector,digest)
 results.append({'test':'numeric-vector','case':vector,'match':True})
# A blended job must use exactly the same renderer as the exported profile.
src=w/'gray.pgm';src.write_bytes(b'P5\n128 64\n255\n'+bytes(range(128))*64)
common=['--resolution','720sw','--page','A6','--input',str(src)]
run(args+common+['--output',str(w/'blend.prn')]);run(['--curveset',str(export)]+common+['--output',str(w/'export.prn')])
assert (w/'blend.prn').read_bytes()==(w/'export.prn').read_bytes();results.append({'test':'blended-and-exported-profile-same-renderer'})
# Copies reread the seekable source; no growing page buffer or spool.
run(common+['--cal-slot','K','--output',str(w/'once.prn')])
run(common+['--cal-slot','K','--copies','2','--title','Virage test','--output',str(w/'twice.prn')])
assert (w/'twice.prn').read_bytes()==(w/'once.prn').read_bytes()*2;results.append({'test':'two-copies-stream-concatenation'})
# Full-precision calibration limit agrees with independently reduced ink demand.
for name,value in [('full',0),('half',32768)]:
 (w/(name+'.pgm')).write_bytes(b'P5\n128 64\n65535\n'+struct.pack('>H',value)*8192)
run(['--resolution','720sw','--page','A6','--cal-slot','K','--ripCalLimit','50','--input',str(w/'full.pgm'),'--output',str(w/'cal50.prn')])
run(['--resolution','720sw','--page','A6','--cal-slot','K','--input',str(w/'half.pgm'),'--output',str(w/'cal100.prn')])
assert (w/'cal50.prn').read_bytes()==(w/'cal100.prn').read_bytes();results.append({'test':'calibration-limit-16-bit'})
# Binary stdin is consumed directly, including all byte values.
payload=bytes(range(256))*4097
r=subprocess.run([str(submit),'--input','-','--output','-'],input=payload,capture_output=True,timeout=60)
assert r.returncode==0 and r.stdout==payload,r.stderr;results.append({'test':'binary-stdin-to-stdout-stream'})
for opts in (['--ripGamma','16'],['--ripGamma','-16'],['--ripGamma','1.5'],['--ripLimit','51'],['--ripLimit','-51'],['--ripBlend2M','1'],['--ripBlend1H','99'],['--copies','0'],['--copies','2x'],['--ripCalLimit','101'],['--ColorModel','unsupported']):
 out=w/'must-not-open.prn';out.unlink(missing_ok=True)
 run(common+['--ripCurve1',str(w/'linear.quad')]+opts+['--output',str(out)],ok=False)
 assert not out.exists();results.append({'test':'preflight-reject','options':opts})
run(['--profile-dir',str(w),'--ripCurve1','linear','--ripGamma','0','--export-profile',str(export)])
results.append({'test':'profile-basename-search'})
(w/'results.json').write_text(json.dumps(results,indent=2)+'\n')
print('Profile and job checks passed:',len(results))
