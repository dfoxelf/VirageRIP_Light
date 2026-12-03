# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Compatibility PPD contract, native mode validity, geometry and regression.

Only file generation and read-only backend queries. No printer destinations.
"""
from pathlib import Path
import argparse, os, re, subprocess, tempfile
import xml.etree.ElementTree as ET

def run(exe, *args, env, good=True):
    result = subprocess.run([str(exe), *map(str,args)], env=env,
        capture_output=True, text=True, encoding='utf-8', timeout=60)
    if good and result.returncode:
        raise AssertionError(result.stderr)
    return result

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--runtime',type=Path,required=True)
    parser.add_argument('--data',type=Path,required=True)
    a=parser.parse_args();env={**os.environ,'STP_DATA_PATH':str(a.data)}
    gen=a.runtime/'virage-genppd.exe'; printer=a.runtime/'virage-print.exe'
    root=ET.parse(a.data/'printers/escp2.xml').getroot()
    drivers=[n.get('driver') for n in root.iter() if n.tag.endswith('printer')]
    modes_checked=0
    with tempfile.TemporaryDirectory(prefix='virage-ppd-compat-') as tmp:
        tmp=Path(tmp)
        for driver in drivers:
            path=tmp/(driver+'.ppd')
            run(gen,'--datadir',a.data,'--driver',driver,'--format','qtr','--output',path,env=env)
            raw=path.read_bytes();assert b'\t' not in raw
            text=raw.decode('utf-8')
            choices={}
            for key,token in re.findall(r'^\*([^*\s:]+)\s+([^\s/:]+)(?:/[^:]*)?:',text,re.M):
                choices.setdefault(key,set()).add(token)
            for key,token in re.findall(r'^\*Default([^:]+):\s*(\S+)',text,re.M):
                if key in choices:assert token in choices[key],(driver,key,token)
            for key in ('PageSize','PageRegion','MediaType','ripFeed','Resolution','ripBlack','ripSpeed','stpDither','ColorModel','ripCurve1','ripCurve2','ripCurve3'):
                assert key in choices,(driver,key)
            assert set(choices['ripFeed']).isdisjoint({'Auto','Automatic','None'})
            assert choices['ColorModel']=={'QTRIP','QTRIP16','QTCAL'}
            assert '*VirageCompatibility: "qtr-options-v1"' in text
            mapping=dict(re.findall(r'^\*TirageResolutionMap:\s+(\S+)\s+(\S+)',text,re.M))
            passes=dict(re.findall(r'^\*VirageBandEnhancementMap:\s+(\S+)\s+(\d+)',text,re.M))
            assert choices['Resolution']==set(mapping)==set(passes)
            native=run(printer,'--datadir',a.data,'--driver',driver,'--list-options',env=env).stdout
            native_modes=re.search(r'^Resolution:\s*(.*)',native,re.M)[1].split()
            native_modes={x.rstrip('*') for x in native_modes}-{ 'None' }
            assert set(mapping.values())==native_modes,(driver,native_modes-set(mapping.values()))
            for token,mode in mapping.items():
                args=['--datadir',str(a.data),'--driver',driver,'--resolution',mode,'--mode-info']
                if int(passes[token]):args+=['--set','BandEnhancement='+passes[token]]
                run(printer,*args,env=env);modes_checked+=1
            for key in choices['ripBlack']:
                run(printer,'--datadir',a.data,'--driver',driver,'--black',key,'--list-options',env=env)
            if driver in ('escp2-p600','escp2-r2880','escp2-p900'):
                assert mapping['2880']=='2880x1440sw'
                assert mapping['1440dpi']=='1440x720sw'
                assert passes['2881super']=='1'
                assert 'A6' in choices['PageSize']
                if driver=='escp2-p900':assert choices['ripBlack']=={'Installed'}
            if driver=='escp2-p600':
                assert mapping['1442x1440dpi']=='1440x1440ov'
                area=re.search(r'^\*ImageableArea A4:\s*"([^"]+)"',text,re.M)
                assert list(map(float,area[1].split()))==[9,0,586,842]
        p1=tmp/'native-default.ppd';p2=tmp/'native-explicit.ppd'
        base=['--datadir',a.data,'--driver','escp2-p600']
        run(gen,*base,'--output',p1,env=env)
        run(gen,*base,'--format','native','--output',p2,env=env)
        assert p1.read_bytes()==p2.read_bytes()
        bad=run(gen,*base,'--format','unknown','--output',tmp/'bad.ppd',env=env,good=False)
        assert bad.returncode!=0 and not (tmp/'bad.ppd').exists()
    print(f'PPD compatibility: {len(drivers)} models, {modes_checked} native mode/pass mappings verified; no printer access.')

if __name__=='__main__':main()
