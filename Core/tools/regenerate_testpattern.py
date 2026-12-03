# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Regenerate the checked-in pattern parser; normal builds do not need these tools."""
from pathlib import Path
import argparse, json, shutil, subprocess, tempfile

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--bison',default='bison')
    parser.add_argument('--flex',default='flex')
    parser.add_argument('--check',action='store_true')
    options=parser.parse_args()
    source=Path(__file__).resolve().parents[1]/'src/testpattern'
    tools=[]
    for name in (options.bison,options.flex):
        located=shutil.which(name)
        if not located:raise SystemExit('Tool not found: '+name)
        tools.append(str(Path(located).resolve()))
    with tempfile.TemporaryDirectory(prefix='Virage-pattern-parser-') as directory:
        work=Path(directory).resolve()
        assert work.is_relative_to(Path(tempfile.gettempdir()).resolve())
        for name in ('testpatterny.y','testpatternl.l'):shutil.copyfile(source/name,work/name)
        subprocess.run([tools[0],'--defines=testpatterny.h','--output=testpatterny.c','testpatterny.y'],cwd=work,check=True)
        flex=[tools[1]]
        if Path(tools[1]).name.lower().startswith('win_flex'):flex.append('--wincompat')
        subprocess.run([*flex,'--outfile=testpatternl.c','testpatternl.l'],cwd=work,check=True)
        different=[]
        for name in ('testpatterny.c','testpatterny.h','testpatternl.c'):
            generated=(work/name).read_bytes()
            if (source/name).read_bytes()!=generated:
                different.append(name)
                if not options.check:(source/name).write_bytes(generated)
    print(json.dumps({'checked':options.check,'different':different}))
    return int(options.check and bool(different))

if __name__=='__main__':raise SystemExit(main())
