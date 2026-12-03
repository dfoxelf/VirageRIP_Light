# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Check physical patch geometry, 16-bit selectors and content cropping. No printer I/O."""
from pathlib import Path
import argparse,json,subprocess
import numpy as np,tifffile
p=argparse.ArgumentParser();p.add_argument('--exe',type=Path,required=True);p.add_argument('--work',type=Path,required=True)
o=p.parse_args();work=o.work/'pattern-tests';work.mkdir(parents=True,exist_ok=True);checks=[]
def run(kind,dpi=360,**options):
    out=work/(kind+'-'+str(dpi)+'-'+str(options.get('channels',options.get('steps','')))+'.tif')
    args=[str(o.exe),'--type',kind,'--dpi',str(dpi),'--output',str(out),'--date','2026-11-16']
    for k,v in options.items():args+=['--'+k.replace('_','-'),str(v)]
    r=subprocess.run(args,capture_output=True,text=True,check=True);m=json.loads(r.stdout)
    with tifffile.TiffFile(out) as t:
        a=t.asarray();assert t.pages[0].bitspersample==16
        assert t.pages[0].tags['XResolution'].value==(dpi,1)
    assert a.shape[:2]==(m['height'],m['width'])
    assert m['scanline_bytes']==m['width']*m['channels']*2 and m['font_cache_bytes']<=8*1024*1024
    checks.append(dict(type=kind,dpi=dpi,**options));return a,m
def sample(a,x,y,dpi):return a[int(y*dpi/25.4),int(x*dpi/25.4)]
for dpi in (360,720):
    for channels in range(1,11):
        a,m=run('calibration',dpi,channels=channels)
        assert m['rows']==channels and m['columns']==21 and m['channels']==3
        x,y=m['first_patch_x_um']/1000,m['first_patch_y_um']/1000
        assert tuple(a[0,0])==(127*257,65535,65535),'RGB background'
        assert m['patch_width_um']==8000 and m['patch_height_um']==12000
        assert m['row_pitch_um']<25000,'Excessive channel spacing'
        for c in range(channels):
            yy=y+c*m['row_pitch_um']/1000+6
            expected_r=(255-(128>>c) if c<8 else 255)*257
            expected_b=(255 if c<8 else 255-(128>>(c-8)))*257
            for j in range(21):
                rgb=sample(a,x+j*8.84+4,yy,dpi)
                assert (rgb[0],rgb[2])==(expected_r,expected_b)
                assert abs(int(rgb[1])-round((1-j/20)*65535))<=1
            leading=sample(a,x-.21,yy,dpi)
            assert leading[1]==27*257 and leading[0]==expected_r and leading[2]==expected_b
            # The last patch needs the same light/dark separator as interior patches.
            end=x+20*8.84+8
            light=sample(a,end+.21,yy,dpi)
            closing=sample(a,end+.63,yy,dpi)
            assert light[1]==65535,'No light gap after the last calibration patch'
            assert tuple(closing)==(expected_r,27*257,expected_b),'No closing calibration separator'
            # Measurement areas of the white and solid patches remain untouched.
            row=int(yy*dpi/25.4)
            for position,value in ((0,65535),(20,0)):
                left=int((x+position*8.84+.2)*dpi/25.4)
                right=int((x+position*8.84+7.8)*dpi/25.4)
                assert np.all(a[row,left:right,1]==value),'Separator overlaps a measurement patch'

        del a
for steps in (21,51,101,128,256):
    a,m=run('linearization',steps=steps)
    columns=m['columns'];x,y=m['first_patch_x_um']/1000,m['first_patch_y_um']/1000
    assert columns==(21 if steps==21 else 17 if steps in (51,101) else 16)
    assert m['rows']==(steps+columns-1)//columns
    for j in range(steps):
        v=int(sample(a,x+(j%columns)*10.5+5,y+(j//columns)*m['row_pitch_um']/1000+5,360))
        assert abs(v-round((1-j/(steps-1))*65535))<=1
    assert sample(a,x-.5,y+5,360)==0,'No leading mark at patch zero'
    for row in range(m['rows']):
        count=min(columns,steps-row*columns)
        end=x+count*10+(count-1)*.5
        yy=y+row*m['row_pitch_um']/1000+5
        assert sample(a,end+1,yy,360)==0,'No closing marker on linearization row'

    if steps==21:assert m['rows']==1 and m['height']*25.4/360<40
    del a
a,m=run('linearization',steps=21,inverse=1,header=0,numbers=0,patch_mm=15)
x,y=m['first_patch_x_um']/1000,m['first_patch_y_um']/1000
assert sample(a,x+7,y+7,360)==0 and sample(a,x+20*15.5+7,y+7,360)==65535
a,m=run('calibration',channels=4,header=0,numbers=0,names=0)
assert m['row_pitch_um']==13500 and m['first_patch_y_um']==2000
a,m=run('calibration',channels=4,header=0,numbers=0,names=0,separators=0)
assert m['width']==round((21*8+4)*360/25.4),'Disabled separators leave extra width'
a,m=run('test',header=0)
# Bottom scales, continuous and stepped, all go dark to light.
for yy in (213,232,251):
    values=[int(sample(a,2+(i+.5)*186/101,yy,360)) for i in range(101)]
    assert all(x<=y for x,y in zip(values,values[1:]))
    assert values[0]<2500 and values[-1]>63000
report={'cases':checks,'passed':len(checks),'physical_print_jobs':0}
(o.work/'pattern-report.json').write_text(json.dumps(report,indent=2)+'\n')
print('Pattern checks:',len(checks),'passed; exact selectors, leading/closing separators, compact crop, physical patch sizes')
