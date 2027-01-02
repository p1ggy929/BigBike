"""Negative tests for the release archive boundary. No engine required."""
import copy
import json
import stat
import tempfile
import unittest
from pathlib import Path
import zipfile

from check_windows_release import verify_frozen
import package_release as release


class WindowsRebuildTest(unittest.TestCase):
    def setUp(self):
        folder = release.FIXTURES
        self.frozen = json.loads((folder/'0.9.0-desktop5.json').read_bytes())
        self.actual = copy.deepcopy(self.frozen)
        pin = json.loads((folder/'0.9.0-desktop5-windows-rebuild.json').read_bytes())
        self.actual['payloads']['windows/BigBike.pck'] = pin['windows_pck_sha256']

    def test_exact_candidate_on_both_hosts(self):
        for platform in ('darwin', 'win32'):
            self.assertEqual(verify_frozen(self.frozen, self.frozen, platform), 'frozen candidate')

    def test_reviewed_rebuild_only_on_windows(self):
        self.assertEqual(verify_frozen(self.actual, self.frozen, 'win32'), 'reviewed Windows rebuild')
        with self.assertRaisesRegex(ValueError, 'unrecognized Windows PCK'):
            verify_frozen(self.actual, self.frozen, 'darwin')

    def test_unknown_pack_or_executable(self):
        for name in ('windows/BigBike.pck', 'windows/BigBike.exe'):
            with self.subTest(name=name), self.assertRaises(ValueError):
                modified = copy.deepcopy(self.actual)
                modified['payloads'][name] = '0'*64
                verify_frozen(modified, self.frozen, 'win32')

    def test_wrong_metadata(self):
        for key in ('build', 'engine', 'source_sha256', 'protocol', 'assets'):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, 'mismatch '+key):
                verify_frozen(dict(self.actual, **{key: None}), self.frozen, 'win32')

    def test_pin_cannot_follow_a_refreeze(self):
        refrozen = copy.deepcopy(self.frozen)
        refrozen['payloads']['windows/BigBike.pck'] = '1'*64
        with self.assertRaisesRegex(ValueError, 'does not belong'):
            verify_frozen(self.actual, refrozen, 'win32')
        self.frozen['source_sha256'] = self.actual['source_sha256'] = '2'*64
        with self.assertRaisesRegex(ValueError, 'does not belong'):
            verify_frozen(self.actual, self.frozen, 'win32')


class ArchiveTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.items = {k: k.encode() for k in release.META}
        self.items.update({'BigBike.exe': b'MZ'+bytes(58)+b'@\0\0\0PE\0\0\x64\x86', 'BigBike.pck': b'pack'})
        checks = {}
        for name in release.files('windows'):
            path = self.root/name
            path.write_bytes(self.items[name])
            checks['windows/'+name] = release.candidate.checksum(path)
        self.report = dict(build='test', payloads=checks)

    def extract(self, mode=stat.S_IFREG | 0o755):
        archive = self.root/'client.zip'
        with zipfile.ZipFile(archive, 'x') as z:
            for name, data in self.items.items():
                info = zipfile.ZipInfo(name)
                info.external_attr = (mode if name == 'BigBike.exe' else stat.S_IFREG | 0o644) << 16
                z.writestr(info, data)
        release.extract(archive, self.root/'new', 'windows', self.report, self.items)

    def test_valid(self):
        self.extract()
        self.assertEqual((self.root/'new/BigBike.pck').read_bytes(), b'pack')

    def test_changed_payload(self):
        self.items['BigBike.pck'] = b'changed'
        with self.assertRaisesRegex(ValueError, 'changed payload'):
            self.extract()

    def test_permissions(self):
        with self.assertRaisesRegex(ValueError, 'bad ZIP mode'):
            self.extract(stat.S_IFREG | 0o644)

    def test_symlink(self):
        with self.assertRaisesRegex(ValueError, 'bad ZIP mode'):
            self.extract(stat.S_IFLNK | 0o777)

    def test_extra(self):
        self.items['../private.cfg'] = b''
        with self.assertRaisesRegex(ValueError, 'unexpected ZIP'):
            self.extract()
        self.assertFalse((self.root/'private.cfg').exists())

    def test_missing(self):
        del self.items['THIRD_PARTY.txt']
        with self.assertRaisesRegex(ValueError, 'unexpected ZIP'):
            self.extract()


if __name__ == '__main__':
    unittest.main()
