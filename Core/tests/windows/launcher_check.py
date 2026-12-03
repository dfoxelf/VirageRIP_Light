# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Exercise the GUI-subsystem launcher with a private script, never a printer."""
from pathlib import Path
import argparse,json,os,shutil,struct,subprocess,tempfile
p=argparse.ArgumentParser();p.add_argument('--exe',type=Path,required=True);args=p.parse_args()
binary=args.exe.read_bytes();pe=struct.unpack_from('<I',binary,0x3c)[0]
assert binary[pe:pe+4]==b'PE\0\0'
assert struct.unpack_from('<H',binary,pe+24+68)[0]==2,'Launcher must use the Windows GUI subsystem'
with tempfile.TemporaryDirectory(prefix='Virage launcher ') as folder:
    work=Path(folder)/'GUI тест with spaces';(work/'Gui').mkdir(parents=True)
    launcher=work/'VirageRIP.exe';shutil.copy2(args.exe,launcher)
    script=work/'Gui/Start-VirageRIP.ps1'
    script.write_text('''param([string]$RuntimeDirectory,[string]$ReportPath,[string]$Text,[int]$ExitCode=0)
Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class ConsoleProbe { [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow(); }'
$info=@{ConsoleWindow=([ConsoleProbe]::GetConsoleWindow().ToInt64());Runtime=$RuntimeDirectory;Working=[Environment]::CurrentDirectory;Text=$Text;Apartment=[Threading.Thread]::CurrentThread.ApartmentState.ToString()}
[IO.File]::WriteAllText($ReportPath,($info|ConvertTo-Json),(New-Object Text.UTF8Encoding($false)))
exit $ExitCode
''',encoding='utf-8-sig')
    for code in (0,7):
        report=work/f'report-{code}.json';text='Latin / тест "quoted" \\ tail\\'
        run=subprocess.run([str(launcher),'--wait','-ReportPath',str(report),'-Text',text,'-ExitCode',str(code)],cwd=tempfile.gettempdir(),timeout=60)
        assert run.returncode==code,run.returncode
        info=json.loads(report.read_text(encoding='utf-8-sig'))
        assert info['ConsoleWindow']==0,'PowerShell acquired a console window'
        # Windows can report the same temporary directory through an 8.3 alias.
        for field in ('Runtime','Working'):
            assert os.path.samefile(info[field],work),(field,info[field],str(work))
        assert info['Text']==text and info['Apartment']=='STA'
print('Launcher: GUI subsystem, no console, Unicode/space paths, argument quoting, STA and exit status passed')
