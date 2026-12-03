# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Package the portable runtime and selected sources; no compilation or printer access."""
from pathlib import Path
from datetime import datetime, timezone
import argparse, hashlib, json, os, re, subprocess, sys, tempfile, zipfile
from release_version import read_runtime_version

EXECUTABLES = [f'virage-{name}.exe' for name in
               ('print', 'submit', 'curves', 'genppd', 'models', 'options', 'unprint')] + ['testpattern.exe', 'escputil.exe', 'VirageRIP.exe']
ROOT_FILES = ['AUTHORS', 'LICENSE', 'LICENSE_WINDOWS.txt', 'heads.json',
              'README_WINDOWS_EN.txt', 'README_WINDOWS_RU.txt', 'GUI_README_EN.txt', 'GUI_README_RU.txt', 'TESTPATTERN_RU.txt']
GUI_FILES = ['Start-VirageRIP.ps1', 'Virage.Gui.Core.psm1', 'Virage.Gui.Forms.ps1',
             'Virage.Gui.Preview.ps1', 'Virage.Gui.Localization.psm1', 'Virage.Gui.Splash.ps1', 'Virage.Gui.Theme.ps1', 'english.json',
             'Assets/VirageRIP-logo-v2.png', 'Assets/VirageRIP-logo-v2.png.license']

GUI_FILES += ['Virage.Gui.Tools.ps1']

GUI_LOCALES = ['en-US', 'ru-RU', 'bg-BG', 'cs-CZ', 'da-DK', 'de-DE', 'el-GR', 'en-GB', 'es-ES', 'et-EE', 'fi-FI', 'fr-FR', 'ga-IE', 'hr-HR', 'hu-HU', 'it-IT', 'lt-LT', 'lv-LV', 'mt-MT', 'nl-NL', 'pl-PL', 'pt-PT', 'ro-RO', 'sk-SK', 'sl-SI', 'sv-SE', 'uk-UA']
GUI_FILES += ['Locales/catalog.json', 'Locales/messages.json'] + ['Locales/'+code+'.json' for code in GUI_LOCALES]


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def runtime_architecture(dist):
    machines = {0x8664: 'x64', 0xAA64: 'arm64'}
    architecture = None
    for name in EXECUTABLES:
        with (dist / name).open('rb') as stream:
            dos_header = stream.read(64)
            if len(dos_header) < 64 or dos_header[:2] != b'MZ':
                raise ValueError(f'{name} has no DOS executable header')
            stream.seek(int.from_bytes(dos_header[60:64], 'little'))
            pe_header = stream.read(6)
            machine = int.from_bytes(pe_header[4:6], 'little')
            if pe_header[:4] != b'PE\x00\x00' or machine not in machines:
                raise ValueError(f'{name} is not a supported x64 or ARM64 executable')
        if architecture is not None and architecture != machines[machine]:
            raise ValueError(f'{name} has a different architecture from the rest of the runtime')
        architecture = machines[machine]
    return architecture


def source_files(project):
    manifest_path=project/'Core/packaging/windows/source-package-files.json'
    manifest=json.loads(manifest_path.read_text(encoding='utf-8-sig'))
    selected=set(manifest['root_files'])
    excluded=set(manifest['exclude_directories'])
    excluded_names=set(manifest['exclude_names'])
    excluded_suffixes=set(manifest['exclude_suffixes'])
    for name in manifest['directories']:
        folder=project/name
        if not folder.is_dir():raise RuntimeError('Missing source directory: '+name)
        for current,dirs,files in os.walk(folder,followlinks=False):
            dirs[:]=sorted(d for d in dirs if d not in excluded)
            for item in dirs:
                child=Path(current)/item
                if child.is_symlink() or child.is_junction():raise RuntimeError('Linked source directory: '+str(child))
            for item in files:
                path=Path(current)/item
                if item in excluded_names or path.suffix.lower() in excluded_suffixes:continue
                selected.add(path.relative_to(project).as_posix())
    for name in manifest['required_files']:
        if name not in selected:raise RuntimeError('Required source is excluded: '+name)
    for name in sorted(selected):
        path=project/name
        if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(project):
            raise RuntimeError('Missing or linked source file: '+name)
    return sorted(selected)


def write_source_archive(project,paths,out,version):
    hashes={name:digest(project/name) for name in paths}
    sums=''.join(value+'  '+name+'\n' for name,value in hashes.items())
    info={'product':'VirageRIP Light','version':version,'kind':'source',
          'created_utc':datetime.now(timezone.utc).isoformat(),'source_files':len(paths),
          'selection_manifest':'Core/packaging/windows/source-package-files.json',
          'excluded_root_directories':['.venv','dist','packages']}
    target=out/f'VirageRIP-Light-source-{version}.zip'
    handle,temp_name=tempfile.mkstemp(prefix='.VirageRIP-Light-source-',suffix='.partial',dir=out)
    os.close(handle);temp=Path(temp_name)
    try:
        with zipfile.ZipFile(temp,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as archive:
            for name in paths:archive.write(project/name,'VirageRIP-Light-source/'+name)
            archive.writestr('VirageRIP-Light-source/SHA256SUMS.txt',sums)
            archive.writestr('VirageRIP-Light-source/SOURCE_PACKAGE_INFO.json',json.dumps(info,indent=2)+'\n')
        with zipfile.ZipFile(temp) as archive:
            if len(archive.namelist())!=len(paths)+2:raise RuntimeError('Source archive entry count mismatch')
            for name,expected in hashes.items():
                with archive.open('VirageRIP-Light-source/'+name) as stream:
                    if hashlib.file_digest(stream,'sha256').hexdigest()!=expected:raise RuntimeError('Source archive hash mismatch: '+name)
        zip_hash=digest(temp);os.replace(temp,target)
        target.with_suffix('.zip.sha256').write_text(zip_hash+'  '+target.name+'\n',encoding='ascii')
        return {'zip':str(target),'bytes':target.stat().st_size,'sha256':zip_hash,'verified_source_files':len(paths)}
    finally:
        if temp.exists():temp.unlink()


def verify_gui_text(path):
    raw=path.read_bytes()
    text=raw.decode('utf-8-sig')
    if path.suffix.lower() in ('.ps1','.psm1') and not raw.startswith(b'\xef\xbb\xbf'):
        raise RuntimeError('PowerShell GUI script must use UTF-8 BOM: '+str(path))
    if '\ufffd' in text or re.search(r'\?{3,}',text):
        raise RuntimeError('Possible corrupted GUI text: '+str(path))


def runtime_files(dist):
    subprocess.run([sys.executable, str(Path(__file__).resolve().parents[2]/'tests/windows/localization_check.py'),
                    '--gui', str(dist/'Gui')], check=True, capture_output=True, text=True)
    required = EXECUTABLES + ROOT_FILES + ['Gui/'+name for name in GUI_FILES]
    for name in required:
        if not (dist/name).is_file():
            raise SystemExit('Missing runtime file: '+str(dist/name))
    for name in ('xml', 'licenses'):
        if not (dist/name).is_dir():
            raise SystemExit('Missing runtime directory: '+str(dist/name))
    required += ['patterns/'+name for name in ['01-gray-patch.tp', '02-gray-gradients.tp', '03-rgb-separation-10.tp', '04-linearization-21.tp', '05-tonal-test.tp', '06-custom-test-page.tp', '07-p600-raw8.tp']]
    for name in required:
        if not (dist/name).is_file():raise RuntimeError("Missing runtime file: "+name)
    payload = set(required)
    payload.update(x.relative_to(dist).as_posix() for x in (dist/'xml').rglob('*.xml') if x.is_file())
    payload.update(x.relative_to(dist).as_posix() for x in (dist/'licenses').rglob('*')
                   if x.is_file() and x.suffix.lower() in ('.txt', '.md', '.json'))
    for name in ('gray-ramp-8.tif', 'gray-ramp-16.tif', 'gray-ramp.pgm'):
        if (dist/'samples'/name).is_file():
            payload.add('samples/'+name)
    for name in GUI_FILES:
        if Path(name).suffix.lower() in ('.ps1','.psm1','.json'):
            verify_gui_text(dist/'Gui'/name)
    for name in ('GUI_README_EN.txt','GUI_README_RU.txt','README_WINDOWS_EN.txt','README_WINDOWS_RU.txt'):
        verify_gui_text(dist/name)
    paths = sorted(payload)
    for name in paths:
        path = dist/name
        if path.is_symlink() or not path.resolve().is_relative_to(dist):
            raise SystemExit('Runtime file escapes dist: '+name)
    return paths


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--project', type=Path, default=Path(__file__).resolve().parents[3])
    p.add_argument('--dist', type=Path, required=True)
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--version',help='Expected native runtime version; mismatch requires rebuilding')
    a = p.parse_args()
    dist, out = a.dist.resolve(), a.out.resolve()
    project=a.project.resolve();sources=source_files(project)
    try:version=read_runtime_version(dist,a.version)['version']
    except ValueError as exc:raise SystemExit(str(exc))
    paths=runtime_files(dist)
    try:architecture=runtime_architecture(dist)
    except ValueError as exc:raise SystemExit(str(exc)) from exc
    hashes = {name: digest(dist/name) for name in paths}
    sums = ''.join(value+'  '+name+'\n' for name, value in hashes.items())
    info = {'product': 'VirageRIP Light', 'version': version, 'architecture': 'Windows '+architecture,
            'created_utc': datetime.now(timezone.utc).isoformat(), 'runtime_files': len(paths),
            'gui_default_language': 'en-US', 'gui_languages': GUI_LOCALES}
    out.mkdir(parents=True, exist_ok=True)
    target = out/f'VirageRIP-Light-Windows-{architecture}-{version}.zip'
    handle, temp_name = tempfile.mkstemp(prefix='.VirageRIP-', suffix='.partial', dir=out)
    os.close(handle)
    temp = Path(temp_name)
    try:
        with zipfile.ZipFile(temp, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
            for name in paths:
                archive.write(dist/name, 'VirageRIP-Light/'+name)
            archive.writestr('VirageRIP-Light/SHA256SUMS.txt', sums)
            archive.writestr('VirageRIP-Light/PACKAGE_INFO.json', json.dumps(info, indent=2)+'\n')
        # Compare archived bytes, including all EXEs, GUI scripts and XML,
        # with their source hashes before replacing an existing same-version ZIP.
        with zipfile.ZipFile(temp) as archive:
            assert len(archive.namelist()) == len(paths)+2
            for name, expected in hashes.items():
                with archive.open('VirageRIP-Light/'+name) as stream:
                    actual = hashlib.file_digest(stream, 'sha256').hexdigest()
                if actual != expected:
                    raise RuntimeError('Archive hash mismatch: '+name)
        zip_hash = digest(temp)
        os.replace(temp, target)
        target.with_suffix('.zip.sha256').write_text(zip_hash+'  '+target.name+'\n', encoding='ascii')
        # This manifest lists the selected portable runtime payload only.
        (dist/'SHA256SUMS.txt').write_text(sums, encoding='utf-8')
        source_archive=write_source_archive(project,sources,out,version)
        print(json.dumps({'zip': str(target), 'bytes': target.stat().st_size, 'sha256': zip_hash,
                          'verified_runtime_files': len(paths),'source_zip':source_archive}, indent=2))
    finally:
        if temp.exists():
            temp.unlink()


if __name__ == '__main__':
    main()
