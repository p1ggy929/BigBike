"""No Godot or display needed for the trace reader regression."""
import copy
import json
from pathlib import Path
import tempfile
import unittest

from desktop_report import compare, distribution, report


class TraceTests(unittest.TestCase):
    def test_quantiles(self):
        self.assertEqual(distribution(range(1,101)), dict(median=50.5,p95=95,p99=99,peak=100))
        self.assertIsNone(distribution([]))
        self.assertIsNone(distribution([0,0]))

    def test_coverage(self):
        with tempfile.TemporaryDirectory() as location:
            root = Path(location)
            device = dict(physics_hz=60, quality=1, system='test', cpu='', gpu='', driver='',
                          scale=2, dpi=256, window='1920x1080', logical='1280x720', engine='4.5.1',
                          protocol=14, debug=False, startup_ms=1500)
            (root/'device.json').write_text(json.dumps(device))
            (root/'memory.csv').write_text('elapsed_s,rss_mib\n1,512\n')
            trace = root/'frames.csv'
            trace.write_text('phase,t_us,frame_us,cpu_ms,gpu_ms,physics_ms,draws,static_bytes,tick,build_us\n'
                             'park,10000,9000,2,0,0,700,0,1,0\npark,50000,40000,3,0,0,800,0,2,0\n')
            base = report(root,None,1)
            park = base['phases']['park']
            self.assertEqual(park['over_33ms'],1)
            self.assertIsNone(park['gpu_ms'])
            self.assertEqual(park['seconds'],.049)
            self.assertEqual(compare(base,base)['park']['frame_ms']['p95'],0)
            changed = copy.deepcopy(base)
            changed['device']['quality'] = 2
            with self.assertRaisesRegex(ValueError,'quality'):
                compare(base,changed)
            with self.assertRaises(AssertionError):
                report(root,'forest',1)
            trace.write_text(trace.read_text().replace('50000','52000'))
            with self.assertRaises(AssertionError):
                report(root,None,1)


if __name__ == '__main__':
    unittest.main()
