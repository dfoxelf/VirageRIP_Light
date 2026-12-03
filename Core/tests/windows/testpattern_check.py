# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Scenario, 16-bit selector, geometry and binary transport checks. No printer access."""
from pathlib import Path
import argparse, hashlib, json, os, struct, subprocess

def main():
    parser=argparse.ArgumentParser();parser.add_argument('--build',type=Path,required=True)
    args=parser.parse_args();build=args.build.resolve()
    runtime=build/'windows/Release';exe=runtime/'testpattern.exe';reader=runtime/'test-tiff-reader.exe'
    work=build/'testpattern-results';work.mkdir(exist_ok=True)
    env={**os.environ,'STP_DATA_PATH':str(build/'xml')}
    checks=[]
    def run(command,success=True,cwd=runtime):
        result=subprocess.run(list(map(str,command)),env=env,cwd=cwd,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=120)
        assert (result.returncode==0)==success,(command,result.returncode,result.stderr.decode('utf-8',errors='replace')[-1600:])
        return result
    def scenario(name,commands,success=True,bom=False,keep_existing=False):
        source=work/(name+'.tp');out=work/(name+'.tif')
        if out.exists() and not keep_existing:out.unlink()
        source.write_text('output "'+out.as_posix()+'";\n'+commands,encoding='utf-8-sig' if bom else 'utf-8')
        result=run([exe,'--script',source],success)
        if not keep_existing:assert out.exists()==success,name
        checks.append(name)
        return out,result
    def decode(path):
        out=path.with_suffix('.samples')
        run([reader,path,out]);data=out.read_bytes();header,payload=data.split(b'\n',1)
        w,h,c,maximum=map(int,header.split());assert maximum==65535
        assert len(payload)==w*h*c*2
        return w,h,c,payload
    def sample(image,xmm,ymm,dpi=360):
        w,h,c,data=image;x=int(xmm*dpi/25.4);y=int(ymm*dpi/25.4)
        return struct.unpack_from('<'+'H'*c,data,(y*w+x)*c*2)
    # CLI and the actual grammar reach the same renderer.
    direct=work/'direct-calibration.tif';run([exe,'--type','calibration','--channels','8','--date','2026-11-16','--output',direct])
    scripted,_=scenario('builtin-calibration','target calibration; target_option channels 8; target_info date "2026-11-16"; end;')
    assert scripted.read_bytes()==direct.read_bytes()
    gray,_=scenario('custom-mm','''target custom_gray;
size_mode mm; target_option crop 0; target_page 50 50;
target_rect -1 10 10 10 10 1;
target_label -1 12 24 10 "A1";
end;''',bom=True)
    decoded=decode(gray)
    assert sample(decoded,15,15)==(0,) and sample(decoded,5,5)==(65535,)
    inch,_=scenario('custom-inches',f'''target custom_gray;
size_mode in; target_option crop 0; target_page {50/25.4:.17g} {50/25.4:.17g};
target_rect -1 {10/25.4:.17g} {10/25.4:.17g} {10/25.4:.17g} {10/25.4:.17g} 1;
target_label -1 {12/25.4:.17g} {24/25.4:.17g} 10 "A1";
end;''')
    assert decode(inch)==decoded,'Physical millimetre/inch geometry differs'
    lower,_=scenario('lowercase-label','target custom_gray; target_option crop 0; target_page 50 50; target_rect -1 10 10 10 10 1; target_label -1 12 24 10 "a1"; end;')
    assert decode(lower)!=decoded,'Lowercase glyphs must retain their own shapes'
    selectors='target custom_calibration; target_option channels 10; target_option crop 0; target_page 100 30;\n'
    for channel in range(10):selectors+=f'target_rect {channel} {4+channel*9} 10 7 7 0.5;\n'
    color,_=scenario('десять-каналов',selectors+'end;');decoded_color=decode(color)
    for ch in range(10):
        r=(255-(128>>ch) if ch<8 else 255)*257
        b=(255 if ch<8 else 255-(128>>(ch-8)))*257
        assert sample(decoded_color,7+ch*9,13)==(r,32768,b),('Selector/coverage',ch)
    shapes,_=scenario('custom-gradients','''target custom_gray; target_option crop 0; target_page 100 100;
target_ramp -1 10 10 30 10 1 0;
target_vramp -1 10 30 10 30 0 1;
target_radial -1 40 40 40 40 1 21;
end;''')
    shape_image=decode(shapes)
    assert sample(shape_image,12,15)[0]<sample(shape_image,38,15)[0]
    assert sample(shape_image,15,32)[0]>sample(shape_image,15,58)[0]
    assert sample(shape_image,60,60)[0]<sample(shape_image,42,60)[0]
    invalid={
      'outside':'target custom_gray; target_option crop 0; target_page 50 50; target_rect -1 45 10 10 10 1;',
      'coverage':'target custom_gray; target_rect -1 10 10 10 10 2;',
      'channel':'target custom_calibration; target_rect 10 10 10 10 10 1;',
      'option':'target test; target_option dpi 999;',
      'token':'target test; @;',
      'empty':'target custom_gray;',
      'mixed':'target test; mode RGB 8; grid 4;',
      'label':'target custom_gray; target_label -1 10 10 10 "Кириллица";',
    }
    for name,commands in invalid.items():scenario('bad-'+name,commands+' end;',False)
    preserved=work/'preserved.tif';preserved.write_bytes(b'Existing file remains intact')
    scenario('preserved',invalid['outside']+' end;',False,keep_existing=True)
    assert preserved.read_bytes()==b'Existing file remains intact'
    scenario('steps-keyword','target linearization; target_option steps 21; end;')
    white,result=scenario('retain-white-zero','target custom_gray; target_option margin 0; target_rect -1 100 100 20 10 0; end;')
    w,h,c,payload=decode(white)
    assert w==round(20*360/25.4) and h==round(10*360/25.4) and set(payload)=={255}
    # Font size stays in points while physical coordinates change units.
    point,_=scenario('custom-points',f'''target custom_gray; size_mode pt; target_option crop 0;
target_page {50*72/25.4:.17g} {50*72/25.4:.17g};
target_rect -1 {10*72/25.4:.17g} {10*72/25.4:.17g} {10*72/25.4:.17g} {10*72/25.4:.17g} 1;
target_label -1 {12*72/25.4:.17g} {24*72/25.4:.17g} 10 "A1"; end;''')
    assert decode(point)==decoded,'Point/mm physical geometry differs'
    # Original RGB keywords are case-insensitive, including CRLF scripts.
    source=work/'uppercase.tp';source.write_text('printer escp2-p600; mode RGB 8; parameter PageSize A4; hsize 0.1; vsize 0.1; steps 16; grid 4;\n',encoding='utf-8')
    assert run([exe,'--script',source]).stdout
    checks.append('legacy-uppercase-rgb-crlf')
    raw='''printer escp2-p600; mode extended 8 16;
parameter PageSize A4; parameter InputSlot Standard; parameter ColorCorrection Raw;
hsize 0.2; vsize 0.2; left 0.0; top 0.0; blackline 0; steps 16;
xpattern 0 1 1  0 0 1  0 0 1  0 0 1  0 0 1  0 0 1  0 0 1  0 0 1;
'''
    direct_script=work/'raw-direct.tp';direct_script.write_text(raw,encoding='utf-8')
    expected=run([exe,'--script',direct_script]).stdout;assert expected
    received=work/'binary-pipe.prn'
    pipe_script=work/'raw-pipe.tp'
    pipe_script.write_text('output \'|virage-submit.exe --input - --output "'+received.as_posix()+'"\';\n'+raw,encoding='utf-8')
    run([exe,'--script',pipe_script])
    assert received.read_bytes()==expected,'Windows pipe altered binary printer commands'
    checks.append('binary-pipe-two-buffer-receiver')
    failed=work/'raw-failed-pipe.tp';failed.write_text('output "|exit /b 7";\n'+raw,encoding='utf-8')
    run([exe,'--script',failed],False);checks.append('receiver-error-propagates')
    for source in sorted((Path(__file__).resolve().parents[2]/'src/testpattern/samples').glob('*.tp')):
        run([exe,'--script',source],cwd=work);checks.append('sample-'+source.name)
    report={'checks':checks,'passed':len(checks),'physical_print_jobs':0,
            'raw_stream_sha256':hashlib.sha256(expected).hexdigest()}
    (work/'results.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(report,ensure_ascii=False,indent=2))

if __name__=='__main__':main()
