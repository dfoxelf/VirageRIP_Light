# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Version parsing and runtime/package agreement; no compilation or printing."""
import unittest
from types import SimpleNamespace
from unittest.mock import patch
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'packaging/windows'))
from release_version import validate_version,read_runtime_version

class VersionTests(unittest.TestCase):
    def test_versions_and_windows_metadata(self):
        for version,numeric in [('0.1.0-dev4','0.1.0.4'),('0.1.0-dev5','0.1.0.5'),('1.0.0','1.0.0.0'),('1.2.3-rc.12+local.7','1.2.3.12'),('2.0.0-preview','2.0.0.0'),('65535.0.1-dev65535','65535.0.1.65535')]:
            with self.subTest(version=version):
                self.assertEqual(validate_version(version),{'version':version,'numeric_version':numeric})
    def test_invalid_versions(self):
        for version in ['', '1.2', '01.2.3','1.2.3-01','1.2.3-rc.01','1.2.3 ','1.2.3\n','1.2.3/evil','1.2.3;evil','1.2.3"','65536.0.0','0.1.0-dev65536','1.2.3++local','1.2.3-','1.2.3+','1.2.3-'+'x'*101]:
            with self.subTest(version=version),self.assertRaises(ValueError):validate_version(version)
    def test_runtime_version_is_not_truncated(self):
        text='VirageRIP Light 1.2.3-rc.12+local.7; GPL-3.0-only; engine details\n'
        with patch('release_version.subprocess.run',return_value=SimpleNamespace(stdout=text)):
            self.assertEqual(read_runtime_version('unused','1.2.3-rc.12+local.7')['version'],'1.2.3-rc.12+local.7')
            with self.assertRaisesRegex(ValueError,'Rebuild with Build-Windows.ps1'):
                read_runtime_version('unused','1.2.3-rc.13')
    def test_malformed_native_version(self):
        for text in ['OtherRIP 1.2.3','VirageRIP 1.2.3.4;','VirageRIP 1.2.3/evil;','VirageRIP 1.2.3-dev65536;']:
            with self.subTest(text=text),patch('release_version.subprocess.run',return_value=SimpleNamespace(stdout=text)),self.assertRaises(ValueError):read_runtime_version('unused')

if __name__=='__main__':unittest.main()
