# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Opt-in per-user install/upgrade/uninstall test with isolated AppId/shortcuts."""
from pathlib import Path
import argparse, ctypes, hashlib, json, os, subprocess, tempfile, time, uuid, winreg

p=argparse.ArgumentParser()
for name in ('compiler','iss','project','runtime','version','numeric'):
    p.add_argument('--'+name,required=True)
p.add_argument('--architecture',choices=('x64','arm64'),default='x64')
a=p.parse_args();project=Path(a.project);runtime=Path(a.runtime)
work=Path(tempfile.mkdtemp(prefix='VirageRIP-install-test-')).resolve()
app=work/'Application with spaces';identifier=str(uuid.uuid4()).upper()
shortcut='VirageRIP Test '+identifier[:8];group=shortcut
registry=r'Software\Microsoft\Windows\CurrentVersion\Uninstall\{'+identifier+'}_is1'
def digest(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def known_folder(number):
    buf=ctypes.create_unicode_buffer(32768)
    if ctypes.windll.shell32.SHGetFolderPathW(None,number,None,0,buf):raise RuntimeError('Known-folder lookup failed')
    return Path(buf.value)
desktop=known_folder(0x10)/(shortcut+'.lnk');menu=known_folder(2)/group/(shortcut+'.lnk')
assert not desktop.exists() and not menu.exists()
prefs=Path(os.environ['LOCALAPPDATA'])/'VirageRIP/gui.json';prefs_before=digest(prefs) if prefs.exists() else None
setup=work/'TestSetup.exe';report={'physical_print_jobs':0,'isolated_app_id':True,'work':str(work)}
defines=['/Q','/O'+str(work),'/FTestSetup','/DRuntimeDir='+str(runtime),'/DProjectDir='+str(project),
         '/DPackageVersion='+a.version,'/DNumericVersion='+a.numeric,'/DPackageArchitecture='+a.architecture,
         '/DAppIdOverride={{'+identifier+'}','/DShortcutName='+shortcut,a.iss]
compiled=subprocess.run([a.compiler]+defines,capture_output=True,text=True,timeout=120)
assert compiled.returncode==0,(compiled.stdout,compiled.stderr)
install_args=['/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-','/LANG=english',
              '/DIR='+str(app),'/GROUP='+group,'/TASKS=desktopicon']
uninstaller=app/'unins000.exe'
try:
    for phase in ('install','upgrade'):
        result=subprocess.run([str(setup)]+install_args+['/LOG='+str(work/(phase+'.log'))],capture_output=True,timeout=120)
        assert result.returncode==0,(phase,result.returncode)
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,registry) as key:
            assert winreg.QueryValueEx(key,'DisplayName')[0].startswith('VirageRIP Light ')
        for line in (runtime/'SHA256SUMS.txt').read_text().splitlines():
            expected,name=line.split('  ',1);assert digest(app/name)==expected,name
        assert desktop.is_file() and menu.is_file() and uninstaller.is_file()
        obsolete=('Virage.Device.Client.cs','Virage.Device.Snmp.cs','Virage.Device.Bdc.cs')
        if phase=='install':
            (app/'user-preserved.txt').write_text('User files survive uninstall')
            for name in obsolete:(app/'Gui'/name).write_text('Obsolete application-owned protocol source')
            (app/'virage-device.exe').write_text('Obsolete application-owned helper')
            (app/'virage-pattern.exe').write_text('Obsolete application-owned generator')
        else:
            assert all(not (app/'Gui'/name).exists() for name in obsolete),'Obsolete C# sources survived upgrade'
            assert not (app/'virage-device.exe').exists(),'Obsolete helper survived upgrade'
            assert (app/'escputil.exe').is_file(),'escputil was not installed'
            assert not (app/'virage-pattern.exe').exists(),'Old generator survived upgrade'
            assert (app/'testpattern.exe').is_file(),'testpattern was not installed'
            assert (app/'user-preserved.txt').read_text()=='User files survive uninstall'
        report[phase]='passed'
    # Read both links and launch the same target/arguments with hidden test flags.
    # No interactive application window and no printer data are sent.
    script=work/'test-links.ps1'
    script.write_text('''param($DesktopLink,$MenuLink,$ExpectedDirectory,$Report,$Work)
$ErrorActionPreference='Stop'
$shell=New-Object -ComObject WScript.Shell
foreach($path in @($DesktopLink,$MenuLink)){
  $link=$shell.CreateShortcut($path)
  if($link.TargetPath -ne (Join-Path $ExpectedDirectory 'VirageRIP.exe')){throw 'Unexpected shortcut target'}
  if($link.WorkingDirectory -ne $ExpectedDirectory -or $link.Arguments){throw 'Shortcut arguments or working directory mismatch'}
  if($link.IconLocation -notlike ($ExpectedDirectory+'*VirageRIP.exe*')){throw 'Shortcut icon mismatch'}
}
$launchArguments='--wait -PreviewSelfTest -ReportPath "'+$Report+'" -TestWorkDirectory "'+$Work+'"'
$process=Start-Process -FilePath $link.TargetPath -ArgumentList $launchArguments -WindowStyle Hidden -PassThru
if(-not $process.WaitForExit(240000)){$process.Kill();throw 'Installed GUI test timeout'}
if($process.ExitCode -ne 0){throw 'Installed GUI test failed'}
''',encoding='utf-8-sig')
    tested=subprocess.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',str(script),
                           '-DesktopLink',str(desktop),'-MenuLink',str(menu),'-ExpectedDirectory',str(app),
                           '-Report',str(work/'gui.json'),'-Work',str(work/'GUI tests')],capture_output=True,text=True,timeout=250)
    assert tested.returncode==0,(tested.stdout,tested.stderr)
    gui=json.loads((work/'gui.json').read_text())
    assert gui['nativePreviewRuntimeTested'] and gui['languageSwitchPreservesIds'] and gui['nativeDragRoundTrip']
    report['shortcuts_and_installed_gui']='passed'
finally:
    # Execute only the owned uninstaller inside this unique system-temp test root.
    if uninstaller.exists():
        assert app.resolve().is_relative_to(work) and work.is_relative_to(Path(tempfile.gettempdir()).resolve())
        result=subprocess.run([str(uninstaller),'/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/LOG='+str(work/'uninstall.log')],capture_output=True,timeout=120)
        if result.returncode:raise RuntimeError('Test uninstall failed: '+str(result.returncode))
    for _ in range(40):
        if not desktop.exists() and not menu.exists() and not (app/'virage-print.exe').exists():break
        time.sleep(.1)
    assert not desktop.exists() and not menu.exists() and not (app/'virage-print.exe').exists()
    try:winreg.OpenKey(winreg.HKEY_CURRENT_USER,registry)
    except FileNotFoundError:pass
    else:raise AssertionError('Test uninstall registration remains')
    assert (digest(prefs) if prefs.exists() else None)==prefs_before,'User settings changed'
if (app/'user-preserved.txt').exists():
    assert (app/'user-preserved.txt').read_text()=='User files survive uninstall'
    report['user_files_preserved']=True
report['uninstall']='passed';report['user_settings_preserved']=True
(work/'results.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
