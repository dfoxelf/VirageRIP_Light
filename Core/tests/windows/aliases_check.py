# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Check familiar argument aliases against the existing native CLI, file output only."""
from pathlib import Path
import argparse,hashlib,json,subprocess
p=argparse.ArgumentParser();p.add_argument('--build',type=Path,required=True);a=p.parse_args()
b=a.build.resolve();exe=b/'windows/Release/virage-print.exe';work=b/'aliases-results';work.mkdir(exist_ok=True)
src=work/'gray.pgm';src.write_bytes(b'P5\n128 64\n255\n'+bytes(range(128))*64)
prefix=[str(exe),'--datadir',str(b/'xml')];results=[]
def run(args,ok=True):
 r=subprocess.run(prefix+args,capture_output=True,timeout=120)
 assert (r.returncode==0)==ok,(args,r.returncode,r.stderr.decode(errors='replace'))
 return r
for driver,model,resolution in [('escp2-p600','QuadP600','2880x1440sw'),('escp2-3880','Quad3880','2880x1440mw')]:
 canonical=['--driver',driver,'--resolution',resolution,'--page','A6','--slot','Standard','--black','Installed',
            '--dither','Ordered','--direction','Unidirectional','--dpi','360','--cal-slot','K']
 familiar=['--PRINTER',model,'--Resolution','2880','--Pagesize','A6','--ripFeed','Sheet','--RipBlack','Installed',
           '--stpDither','Ordered','--RipSpeed','lospeed','--dpi','360','--cal-slot','K']
 expected=work/(driver+'-canonical.prn');out=work/(driver+'-aliases.prn')
 run(canonical+['--input',str(src),'--output',str(expected)])
 r=run(familiar+['--input',str(src),'--output',str(out)])
 assert out.read_bytes()==expected.read_bytes() and resolution.encode() in r.stderr
 results.append({'test':model+'-same-PRN','native_mode':resolution,'sha256':hashlib.sha256(out.read_bytes()).hexdigest()})
 c=run(['--driver',driver,'--list-options']);r=run(['--PRINTER',model,'--list-options'])
 assert c.stdout==r.stdout
 results.append({'test':model+'-same-XML-capabilities'})
 eq=[v for pair in zip(familiar[::2],familiar[1::2]) for v in [pair[0]+'='+pair[1]]]
 r=run(eq+['--input',str(src),'--output',str(out)])
 assert out.read_bytes()==expected.read_bytes()
 results.append({'test':model+'-equals-argument-syntax'})
 for value in ('2880dpi','2880 dpi','2880x1440'):
  r=run(['--PRINTER',model,'--Resolution',value,'--mode-info'])
  assert b'dpi=2880x1440' in r.stdout
  results.append({'test':model+'-resolution-'+value})
 for old,new in [('1440dpi','1440x720'),('720','720x720')]:
  r=run(['--PRINTER',model,'--Resolution',old,'--mode-info']);assert ('dpi='+new).encode() in r.stdout
  results.append({'test':model+'-resolution-'+old})

# One ready-made profile is routed to the same existing curve-set loader.
curve=work/'Test profile.quad'
inks=['K','LK','LLK','C','LC','M','LM','Y']
curve.write_text('## QuadToneRIP '+','.join(inks)+'\n'+''.join('# '+name+' Curve\n'+''.join(str(i*257 if name=='K' else 0)+'\n' for i in range(256)) for name in inks))
base=['--driver','escp2-p600','--resolution','2880x1440sw','--page','A6','--input',str(src)]
expected=work/'curve-native.prn';out=work/'curve-alias.prn'
run(base+['--curveset',str(curve),'--output',str(expected)])
run(base+['--ripCurve1',str(curve),'--output',str(out)])
assert out.read_bytes()==expected.read_bytes()
results.append({'test':'ripCurve1-reuses-existing-loader-byte-exact'})

base=['--driver','escp2-p600','--resolution','720sw','--page','A6','--cal-slot','K','--input',str(src)]
expected=work/'fit-native.prn';out=work/'fit-alias.prn'
run(base+['--fit-page','--output',str(expected)])
for boolean in ('yes','true','1','on'):
 run(base+['--scale-to-fit',boolean,'--output',str(out)])
 assert out.read_bytes()==expected.read_bytes()
 results.append({'test':'scale-to-fit-'+boolean+'-same-renderer'})
expected=work/'no-fit-native.prn';run(base+['--output',str(expected)])
run(base+['--fit-page','--scale-to-fit','no','--output',str(out)])
assert out.read_bytes()==expected.read_bytes()
results.append({'test':'scale-to-fit-no-last-option-wins'})

for options in (['--scale-to-fit','maybe'],['--Resolution','2881super'],['--ripCurve2','unused'],
                ['--ripGamma','16'],['--PRINTER','QuadDoesNotExist'],['--ripFeed','Auto']):
 output=work/'must-not-open.prn'
 run(base+options+['--output',str(output)],ok=False);assert not output.exists()
 results.append({'test':'reject-'+options[0]+'-'+options[1]})
run(base+['--output',str(out),'Resolution=2880'],ok=False)
results.append({'test':'reject-bare-positional-setting-instead-of-ignoring'})
(work/'results.json').write_text(json.dumps(results,indent=2)+'\n',encoding='utf-8')
print('Argument alias checks passed:',len(results),flush=True)
