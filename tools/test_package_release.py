"""Negative tests for the release archive boundary. No engine required."""
import stat
import tempfile
import unittest
from pathlib import Path
import zipfile

import package_release as release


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
