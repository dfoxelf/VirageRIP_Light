# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

"""Windows runner for the original test/golden/run-golden.sh cases.

Original test definitions by Richard Boutwell; GPL-2.0-or-later.
Expected checksums are read unmodified from test/golden/sums.txt.
"""
from pathlib import Path
import argparse, hashlib, json, os, re, subprocess

p=argparse.ArgumentParser()
p.add_argument('--build',type=Path,required=True)
a=p.parse_args()
source=Path(__file__).resolve().parents[2]
folder=a.build/'golden-results';folder.mkdir(exist_ok=True)
env={**os.environ,'STP_DATA_PATH':str(a.build/'xml')};env.pop('STP_DEBUG',None)
expected={r.split()[0]:r.split()[1:] for r in (source/'test/golden/sums.txt').read_text().splitlines() if r.strip()}
results=[]
for line in (source/'test/golden/cases.txt').read_text().splitlines():
 if not line.strip() or line.lstrip().startswith('#'):continue
 name,driver,channels,res=line.split()
 if channels=='rgb':
  pattern=(source/'src/testpattern/testpattern.sample').read_text()
  pattern=re.sub(r'^printer .*',f'printer {driver};',pattern,flags=re.M)
  pattern=re.sub(r'^parameter Resolution .*',f'parameter Resolution {res};' if res!='-' else '',pattern,flags=re.M)
  pattern=re.sub(r'^parameter MediaType .*','',pattern,flags=re.M)
  pattern=re.sub(r'^hsize .*','hsize 0.2;',pattern,flags=re.M)
  pattern=re.sub(r'^vsize .*','vsize 0.2;',pattern,flags=re.M)
 else:
  n=int(channels)
  pattern=f'printer {driver};\nmode extended {n} 16;\n'
  if res!='-':pattern+=f'parameter Resolution {res};\n'
  pattern+='parameter PageSize Letter;\nparameter DitherAlgorithm Adaptive;\nparameter ColorCorrection Raw;\n'
  pattern+='hsize 0.2;\nvsize 0.2;\nleft 0.0;\ntop 0.0;\ngamma 1.0;\nink_limit 1.0;\ndensity 1.0;\nblackline 0;\nsteps 16;\n'
  for active in range(n):pattern+='xpattern' + ''.join(' 0.0 1.0 1.0' if k==active else ' 0.0 0.0 1.0' for k in range(n))+';\n'
 run=subprocess.run([str(a.build/'windows/Release/testpattern.exe')],input=pattern.encode(),capture_output=True,env=env,timeout=120)
 (folder/(name+'.log')).write_bytes(run.stderr)
 digest=hashlib.sha256(run.stdout).hexdigest()
 match=run.returncode==0 and expected[name]==[digest,str(len(run.stdout))]
 results.append(dict(name=name,exit=run.returncode,sha256=digest,bytes=len(run.stdout),matches_original=match))
 print(name,'MATCH' if match else 'DIFFERENT',len(run.stdout),flush=True)
(folder/'results.json').write_text(json.dumps(results,indent=2)+'\n',encoding='utf-8')
print('Original golden matches',sum(r['matches_original'] for r in results),'/',len(results),flush=True)
raise SystemExit(0 if all(r['matches_original'] for r in results) else 1)
