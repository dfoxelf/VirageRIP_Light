# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Copy and verify the same portable payload used by the runtime ZIP."""
from pathlib import Path
import argparse, hashlib, json, re, shutil, subprocess
from package_windows import runtime_files, runtime_architecture, digest, GUI_LOCALES
from release_version import read_runtime_version

p=argparse.ArgumentParser();p.add_argument('--dist',type=Path,required=True);p.add_argument('--stage',type=Path,required=True)
p.add_argument('--version',help='Expected native runtime version')
a=p.parse_args();dist=a.dist.resolve();stage=a.stage.resolve()
if stage.exists():raise SystemExit('Installer staging directory must be new: '+str(stage))
paths=runtime_files(dist)
try:
    architecture=runtime_architecture(dist)
    release=read_runtime_version(dist,a.version)
except ValueError as exc:raise SystemExit(str(exc))
version=release['version'];numeric=release['numeric_version']
hashes={name:digest(dist/name) for name in paths};stage.mkdir(parents=True)
for name,expected in hashes.items():
    target=stage/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(dist/name,target)
    if digest(target)!=expected:raise SystemExit('Staged file hash mismatch: '+name)
(stage/'SHA256SUMS.txt').write_text(''.join(value+'  '+name+'\n' for name,value in hashes.items()),encoding='utf-8')
info={'product':'VirageRIP Light','version':version,'architecture':'Windows '+architecture,'kind':'installer payload','runtime_files':len(paths),'gui_default_language':'en-US','gui_languages':GUI_LOCALES}
(stage/'PACKAGE_INFO.json').write_text(json.dumps(info,indent=2)+'\n',encoding='utf-8')
print(json.dumps({'version':version,'numeric_version':numeric,'architecture':architecture,'files':len(paths),'stage':str(stage)}))
