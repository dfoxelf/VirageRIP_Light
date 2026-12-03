# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""File-only proof: post-LUT mode scaling equals pre-scaled endpoint curves."""
from pathlib import Path
import argparse, json, re, shutil, subprocess

p=argparse.ArgumentParser();p.add_argument('--build',required=True,type=Path)
b=p.parse_args().build.resolve();w=b/'mode-density-results';w.mkdir(exist_ok=True)
xml=w/'xml';shutil.copytree(b/'xml',xml,dirs_exist_ok=True)
model=xml/'escp2/model/model_115.xml';original=model.read_bytes()
source=w/'black.pgm';source.write_bytes(b'P5\n128 64\n255\n'+bytes(128*64))
exe=b/'windows/Release/virage-print.exe'
base=[str(exe),'--datadir',str(xml),'--driver','escp2-p600','--page','A6',
      '--slot','Standard','--black','Installed','--dither','Ordered','--dpi','720']
results=[]

def profile(name,value):
    path=w/(name+'.quad')
    path.write_text('## QuadToneRIP K,C,M,Y\n'+''.join(
        '# '+ink+' Curve\n'+''.join(str(value if ink=='K' and i else 0)+'\n' for i in range(256))
        for ink in ('K','C','M','Y')))
    return path

def density_override(res,value):
    block=re.search(rb'<resolution[^>]*name="'+res.encode()+rb'".*?</resolution>',original,re.S).group()
    replacement=re.sub(rb'(name="escp2_density">)[^<]+',lambda m:m[1]+str(value).encode(),block)
    model.write_bytes(original.replace(block,replacement))

def run(args):
    r=subprocess.run(base+args,capture_output=True,timeout=90)
    assert r.returncode==0,r.stderr
    return r

def render(name,res,mode_args):
    out=w/(name+'.prn')
    r=run(['--resolution',res,'--input',str(source),'--output',str(out)]+mode_args)
    (w/(name+'.log')).write_bytes(r.stderr)
    return out.read_bytes(),r.stderr

normal=profile('normal',20000)
try:
    for res,factor in [('1440x720sw',.775),('2880x1440sw',.1848),('2880x2880sw',.092545)]:
        model.write_bytes(original)
        actual,log=render(res+'-actual',res,['--ripCurve1',str(normal)])
        assert b'INK mode_density=' in log and b'applied_once=1' in log
        scaled=profile(res+'-scaled',int(20000*factor+.5))
        density_override(res,1)
        expected,_=render(res+'-expected',res,['--ripCurve1',str(scaled)])
        assert actual==expected,res
        unscaled,_=render(res+'-unscaled',res,['--ripCurve1',str(normal)])
        assert actual!=unscaled,res
        results.append({'test':'QUAD post-LUT coefficient exactly once','resolution':res,'factor':factor})
    res='2880x1440sw'
    for limit in (100,50):
        model.write_bytes(original)
        actual,_=render('cal-'+str(limit),res,['--cal-slot','K','--ripCalLimit',str(limit)])
        endpoint=int((65535*limit//100)*.1848+.5)
        scaled=profile('cal-scaled-'+str(limit),endpoint)
        density_override(res,1)
        expected,_=render('cal-expected-'+str(limit),res,['--ripCurve1',str(scaled)])
        assert actual==expected,limit
        results.append({'test':'calibration limit then mode density','limit':limit,'endpoint':endpoint})
    # Native calibrated profiles retain raw device units.
    export=w/'native.tiragecurves'
    run(['--ripCurve1',str(normal),'--export-profile',str(export)])
    content=export.read_text().replace('sourceFormat="quad"','sourceFormat="native"').replace('calibrated="false"','calibrated="true"')
    assert 'sourceFormat="native"' in content
    export.write_text(content)
    density_override(res,1)
    first,log=render('native-one',res,['--curveset',str(export)])
    density_override(res,.01848)
    second,_=render('native-low',res,['--curveset',str(export)])
    assert first==second and b'INK mode_density=' not in log
    results.append({'test':'native calibrated profile remains in raw device units'})
finally:
    model.write_bytes(original)
(w/'results.json').write_text(json.dumps(results,indent=2)+'\n')
print('Mode density file-only checks passed:',len(results))
