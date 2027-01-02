"""Check completeness and traffic sampling without launching game processes."""
import json
from pathlib import Path
import tempfile
import unittest

import soak


class SoakReportTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.samples = self.root/'samples.jsonl'
        self.rows = []
        for name in ('one','two'):
            folder = self.root/name
            folder.mkdir()
            (folder/'frames.csv').write_text('phase,frame_us\nswitch,20000\nswitch,40000\n')
            (folder/'device.json').write_text('{}')
        for i, phase in enumerate(('start','rejoined','rematch','switch','switch','home')):
            for name in ('one','two'):
                self.rows.append(dict(phase=phase, course='mist_ridge' if i == 3 else 'forest_bridge',
                                      authority=name == 'one' and i != 5, nodes=98, riders=1,
                                      load_us=12000, player=name, cycle=1))

    def read(self):
        self.samples.write_text('\n'.join(json.dumps(r) for r in self.rows))
        return soak.analyze(self.root)

    def test_missing_counters_are_unknown(self):
        report = self.read()
        self.assertIsNone(report['udp'])
        data = report['clients']['two']
        self.assertIsNone(data['rss_mib'])
        self.assertEqual(data['frames_ms']['switch']['peak'], 40)
        self.assertEqual(data['switch_build_ms']['forest_bridge']['median'], 12)
        self.assertEqual(data['home_nodes'], [98])

    def test_traffic(self):
        (self.root/'udp.csv').write_text(',bytes_in,bytes_out,\na,10,20,\nb,20,10,\na,11,30,\na,2,3,\nb,20,')
        self.assertEqual(self.read()['udp'], [dict(in_bytes=13, out_bytes=33, samples=3, resets=1),
                                             dict(in_bytes=20, out_bytes=10, samples=1, resets=0)])

    def test_truncated_cycle(self):
        self.rows.pop()
        with self.assertRaisesRegex(AssertionError, 'incomplete cycle'):
            self.read()

    def test_secondary_authority(self):
        self.rows[1]['authority'] = True
        with self.assertRaises(AssertionError):
            self.read()

    def test_wrong_course(self):
        self.rows[6]['course'] = 'forest_bridge'
        with self.assertRaises(AssertionError):
            self.read()


if __name__ == '__main__':
    unittest.main()
