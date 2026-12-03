# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Check streaming crop against independently cropped TIFF/PNM, without printers."""
import argparse, json, math, os, subprocess, tempfile
from pathlib import Path
try:
    import numpy as np
    import tifffile
except ImportError:
    print("TIFF crop checks need numpy and tifffile (same as -VerifyTiff)")
    raise SystemExit(77)

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--runtime',type=Path,required=True);ap.add_argument('--data',type=Path);a=ap.parse_args()
    env={**os.environ,'STP_DATA_PATH':str(a.data or a.runtime/'xml')}
    checks=0
    with tempfile.TemporaryDirectory(prefix='virage-crop-check-') as work:
        work=Path(work)
        def run(input,*args,good=True,dpi=360):
            result=subprocess.run([str(a.runtime/'virage-print.exe'),'--driver','escp2-p600','--resolution','720sw','--page','A6',*([] if dpi is None else ['--dpi',str(dpi)]),'--input',str(input),*map(str,args)],env=env,capture_output=True,timeout=45)
            if good and result.returncode:raise AssertionError(result.stderr.decode('utf-8',errors='replace'))
            return result
        for bits in (8,16):
            for channels in (1,3):
                shape=(24,32) if channels==1 else (24,32,3)
                image=((np.arange(np.prod(shape),dtype=np.uint32)*977+35)%(1<<bits)).astype('uint'+str(bits)).reshape(shape)
                crop=image[5:17,9:25]
                for fmt in ('tif','pnm'):
                    source=work/('source.'+fmt);physical=work/('crop.'+fmt)
                    for f,data in ((source,image),(physical,crop)):
                        if fmt=='tif':tifffile.imwrite(f,data,photometric='minisblack' if channels==1 else 'rgb')
                        else:f.write_bytes(f'P{5 if channels==1 else 6}\n{data.shape[1]} {data.shape[0]}\n{(1<<bits)-1}\n'.encode()+data.astype('>u2' if bits==16 else 'u1').tobytes())
                    for depth in ('auto','8','16'):
                        for rotate in ('0','90'):
                            mode=['--cal-slot','K'] if channels==1 else ['--cal-image']
                            common=[*mode,'--raster-depth',depth,'--rotate',rotate]
                            for f,args,out in ((source,['--crop-pixels','9,5,16,12'],work/'a.bmp'),(physical,[],work/'b.bmp')):
                                run(f,*common,*args,'--preview',out)
                            assert (work/'a.bmp').read_bytes()==(work/'b.bmp').read_bytes(),(bits,channels,fmt,depth,rotate,'thumbnail')
                            for f,args,out in ((source,['--crop-pixels','9,5,16,12'],work/'a.prn'),(physical,[],work/'b.prn')):
                                run(f,*common,*args,'--output',out)
                            assert (work/'a.prn').read_bytes()==(work/'b.prn').read_bytes(),(bits,channels,fmt,depth,rotate,'print stream')
                            checks+=2
                    layout=json.loads(run(source,*mode,'--crop-pixels','9,5,16,12','--layout-info').stdout)
                    assert (layout['source_width'],layout['source_height'],layout['crop_x'],layout['crop_y'])==(16,12,9,5)
                    for invalid in ('-1,0,5,5','0,0,0,5','31,0,2,5','0,24,1,1','1,2,3','1,2,3,4x','0,0,9999999999999999999999,2'):
                        assert run(source,*mode,'--crop-pixels',invalid,'--output',work/'invalid.prn',good=False).returncode!=0
                        assert not (work/'invalid.prn').exists()
                        checks+=1
        # Mirror the selected window, preserving channels and 8/16-bit precision.
        for bits in (8,16):
            for channels in (1,3):
                shape=(24,32) if channels==1 else (24,32,3)
                image=((np.arange(np.prod(shape),dtype=np.uint32)*977+35)%(1<<bits)).astype('uint'+str(bits)).reshape(shape)
                for fmt in ('tif','pnm'):
                    source=work/('flip-source.'+fmt);physical=work/('flip-physical.'+fmt)
                    for f,data in ((source,image),(physical,image[5:17,9:25][:,::-1])):
                        if fmt=='tif':tifffile.imwrite(f,data,photometric='minisblack' if channels==1 else 'rgb')
                        else:f.write_bytes(f'P{5 if channels==1 else 6}\n{data.shape[1]} {data.shape[0]}\n{(1<<bits)-1}\n'.encode()+data.astype('>u2' if bits==16 else 'u1').tobytes())
                    mode=['--cal-slot','K'] if channels==1 else ['--cal-image']
                    for depth in ('auto','8','16'):
                        for rotation in ('0','90'):
                            common=[*mode,'--raster-depth',depth,'--rotate',rotation]
                            run(source,*common,'--crop-pixels','9,5,16,12','--flip','--output',work/'a.prn')
                            run(physical,*common,'--output',work/'b.prn')
                            assert (work/'a.prn').read_bytes()==(work/'b.prn').read_bytes(),('mirror',bits,channels,fmt,depth,rotation)
                            checks+=1
                    run(source,*mode,'--crop-pixels','9,5,16,12','--flip','--preview',work/'a.bmp')
                    run(physical,*mode,'--preview',work/'b.bmp')
                    assert (work/'a.bmp').read_bytes()==(work/'b.bmp').read_bytes();checks+=1
        # A vertical-only crop takes the direct row path; full-width buffers remain valid.
        image=np.arange(768,dtype=np.uint16).reshape(24,32);source=work/'vertical.tif';physical=work/'vertical-crop.tif'
        tifffile.imwrite(source,image);tifffile.imwrite(physical,image[5:17])
        run(source,'--cal-slot','K','--crop-pixels','0,5,32,12','--output',work/'a.prn')
        run(physical,'--cal-slot','K','--output',work/'b.prn')
        assert (work/'a.prn').read_bytes()==(work/'b.prn').read_bytes();checks+=1

        # Automatic placement starts at the displayed printable corner.
        common=['--cal-slot','K','--rotate','90','--clip-to-printable']
        feed=json.loads(run(source,*common,'--layout-info').stdout)
        view=json.loads(run(source,*common,'--view-coordinates','--layout-info').stdout)
        left, top, right, _ = feed['bounds']
        assert abs(feed['left_pt'] - left) < 1e-6 and abs(feed['top_pt'] - top) < 1e-6
        assert abs(view['left_pt'] + view['width_pt'] - right) < 1e-6
        assert abs(view['top_pt'] - top) < 1e-6
        explicit=['--left',top,'--top',view['page_width_pt']-right]
        assert view==json.loads(run(source,*common,'--view-coordinates',*explicit,'--layout-info').stdout)
        run(source,*common,'--view-coordinates','--output',work/'a.prn')
        run(source,*common,'--view-coordinates',*explicit,'--output',work/'b.prn')
        assert (work/'a.prn').read_bytes()==(work/'b.prn').read_bytes()
        checks+=2
        # Physical TIFF dimensions use separate pitches for each source axis.
        inch = work / 'physical-inch.tif'
        cm = work / 'physical-cm.tif'
        unitless = work / 'physical-unitless.tif'
        tifffile.imwrite(inch, image, resolution=(180, 120), resolutionunit='INCH')
        tifffile.imwrite(cm, image, resolution=(100, 50), resolutionunit='CENTIMETER')
        tifffile.imwrite(unitless, image, resolution=(180, 120), resolutionunit='NONE')
        def check_size(file, options, expected_width, expected_height):
            result = run(file, '--cal-slot', 'K', '--layout-info', *options, dpi=None)
            layout = json.loads(result.stdout)
            assert math.isclose(layout['width_pt'], expected_width, abs_tol=1e-8), layout
            assert math.isclose(layout['height_pt'], expected_height, abs_tol=1e-8), layout
            return layout

        check_size(inch, ['--scaling', '100', '--rotate', '0'], 12.8, 14.4)
        check_size(inch, ['--scaling', '100', '--rotate', '90', '--clip-to-printable'], 14.4, 12.8)
        check_size(cm, ['--scaling', '100', '--crop-pixels', '9,5,16,12'], 16 * 72 / 254, 12 * 72 / 127)
        scaled = check_size(inch, ['--scaling', '75.5'], 12.8 * .755, 14.4 * .755)
        assert scaled == check_size(inch, ['--scale-percent', '75.5'], 12.8 * .755, 14.4 * .755)
        checks += 5

        for file, opts, error in (
            (inch, ['--scaling', '0'], b'positive finite percentage'),
            (inch, ['--scaling', 'nan'], b'positive finite percentage'),
            (inch, ['--scale-percent', '50x'], b'positive finite percentage'),
            (inch, ['--scaling', '75', '--dpi', '360'], b'cannot be combined'),
            (inch, ['--scaling', '75', '--scale-to-fit', 'yes'], b'cannot be combined'),
            (unitless, ['--scaling', '100'], b'requires TIFF XResolution and YResolution'),
        ):
            result = run(file, '--cal-slot', 'K', '--layout-info', *opts, good=False, dpi=None)
            assert result.returncode != 0 and error in result.stderr, result.stderr
            checks += 1
    print(json.dumps({'checks':checks,'bits':[8,16],'channels':[1,3],'physical_print_jobs':0}))
if __name__=='__main__':main()
