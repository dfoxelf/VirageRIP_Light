# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Shared validation for native builds, installer metadata and ZIP names."""
from pathlib import Path
import argparse,json,re,subprocess

def validate_version(value):
    if not isinstance(value,str) or len(value)>100:
        raise ValueError('Version must be a SemVer string of at most 100 characters')
    match=re.fullmatch(r'(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?',value)
    if not match:
        raise ValueError('Invalid version: '+value+'; use e.g. 0.1.0-dev5, 1.0.0-rc.1 or 1.0.0')
    base=[int(match[i]) for i in (1,2,3)]
    prerelease=match[4] or ''
    if any(part.isdigit() and len(part)>1 and part[0]=='0' for part in prerelease.split('.')):
        raise ValueError('Numeric prerelease identifiers must not have leading zeroes')
    tail=re.search(r'([0-9]+)$',prerelease)
    revision=int(tail[1]) if tail else 0
    if any(n>65535 for n in base+[revision]):
        raise ValueError('Windows version components must be in 0..65535')
    return {'version':value,'numeric_version':'.'.join(str(n) for n in base+[revision])}

def read_runtime_version(dist,expected=None):
    if expected is not None:validate_version(expected)
    result=subprocess.run([str(Path(dist)/'virage-print.exe'),'--version'],capture_output=True,text=True,encoding='utf-8',timeout=15,check=True)
    match=re.match(r'^VirageRIP(?: Light)? ([^\s;]+)(?:;|\s|$)',result.stdout)
    if not match:raise ValueError('Cannot read VirageRIP Light version: '+result.stdout)
    info=validate_version(match[1])
    if expected is not None and info['version']!=expected:
        raise ValueError('Requested version '+expected+' differs from virage-print.exe '+info['version']+'. Rebuild with Build-Windows.ps1 -Version '+expected+' before packaging.')
    return info

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--version',required=True)
    args=parser.parse_args()
    try:print(json.dumps(validate_version(args.version)))
    except ValueError as exc:parser.error(str(exc))
