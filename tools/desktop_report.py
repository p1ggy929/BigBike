"""Opt-in BigBike desktop traces. Values are host-only, in milliseconds unless noted."""
import argparse
import csv
import json
import math
from pathlib import Path
import statistics
import subprocess
import sys
import threading
import time


def sample_memory(process, folder):
    """Poll working set outside the engine. An unavailable OS counter stays absent."""
    def sample():
        start = time.monotonic()
        with (folder / 'memory.csv').open('x', encoding='utf-8') as stream:
            print('elapsed_s,rss_mib', file=stream)
            while process.poll() is None:
                try:
                    if sys.platform == 'win32':
                        raw = subprocess.check_output(['powershell.exe', '-NoProfile', '-Command',
                            f'(Get-Process -Id {process.pid}).WorkingSet64'], stderr=subprocess.DEVNULL, timeout=3)
                        mib = int(raw) / 1048576
                    else:
                        raw = subprocess.check_output(['ps', '-p', str(process.pid), '-o', 'rss='],
                                                      stderr=subprocess.DEVNULL, timeout=3)
                        mib = int(raw) / 1024
                except (OSError, subprocess.SubprocessError, ValueError):
                    return
                print(f'{time.monotonic()-start:.3f},{mib:.2f}', file=stream, flush=True)
                time.sleep(1)
    threading.Thread(target=sample, daemon=True).start()


def distribution(values):
    ordered = sorted(values)
    if not ordered or ordered[-1] <= 0:
        return None
    return dict(median=round(statistics.median(ordered), 4),
                p95=ordered[math.ceil(len(ordered)*.95)-1],
                p99=ordered[math.ceil(len(ordered)*.99)-1], peak=ordered[-1])


def report(folder, route, quality):
    meta = json.loads((folder/'device.json').read_text(encoding='utf-8'))
    assert meta['physics_hz'] == 60 and meta['quality'] == quality, meta
    groups = {}
    last = None
    with (folder/'frames.csv').open(encoding='utf-8') as stream:
        for row in csv.DictReader(stream):
            now, dt = int(row['t_us']), int(row['frame_us'])
            assert dt > 0 and (last is None or now-last == dt), row
            last = now
            groups.setdefault(row['phase'], []).append(row)
    required = ['forest_bridge','rejoin','switch','new_countdown','mist_ridge'] if route else ['park']
    phases = {}
    for phase in required:
        rows = groups.get(phase, [])
        assert len(rows) > 1, (phase, list(groups))
        intervals = [int(row['frame_us'])/1000 for row in rows]
        metrics = {k: distribution(float(row[k]) for row in rows)
                   for k in ('cpu_ms','gpu_ms','physics_ms','draws','static_bytes')}
        metrics.update(samples=len(rows), seconds=round(sum(intervals)/1000, 3),
                       frame_ms=distribution(intervals), over_33ms=sum(t > 1000/30 for t in intervals),
                       build_ms=max(int(row['build_us']) for row in rows)/1000 if phase=='switch' else None)
        phases[phase] = metrics
        print('BENCH', phase, metrics['samples'], metrics['seconds'], metrics['frame_ms'])
    with (folder/'memory.csv').open(encoding='utf-8') as stream:
        rss = [float(row['rss_mib']) for row in csv.DictReader(stream)]
    summary = dict(device=meta, phases=phases, rss_mib=distribution(rss), rss_samples=len(rss))
    (folder/'summary.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
    return summary


def compare(before, after):
    """Refuse a mixed machine, editor/Release, resolution or scenario comparison."""
    for key in ('system','cpu','gpu','driver','scale','dpi','window','logical','quality',
                'engine','protocol','physics_hz','debug'):
        if before['device'][key] != after['device'][key]:
            raise ValueError(f'incompatible desktop field {key}')
    if before['phases'].keys() != after['phases'].keys():
        raise ValueError('different scenarios')

    def delta(a, b):
        if a is None or b is None:
            return None
        return {key:round(b[key]-a[key], 4) for key in a}

    changes = {'rss_mib':delta(before['rss_mib'], after['rss_mib']),
               'startup_ms':round(after['device']['startup_ms']-before['device']['startup_ms'], 4)}
    for phase, original in before['phases'].items():
        current = after['phases'][phase]
        changes[phase] = {key:delta(original[key],current[key])
                          for key in ('frame_ms','cpu_ms','gpu_ms','physics_ms','draws')}
        if original['build_ms'] is not None:
            changes[phase]['build_ms'] = round(current['build_ms']-original['build_ms'],4)
    return changes


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--forest', action='store_true', help='Require both courses, reconnect and transfer')
    parser.add_argument('--compare', type=Path, help='Baseline trace directory, print current minus baseline')
    args = parser.parse_args()
    device = json.loads((args.directory/'device.json').read_text(encoding='utf-8'))
    current = report(args.directory, 'forest' if args.forest else None, device['quality'])
    if args.compare:
        baseline = json.loads((args.compare/'summary.json').read_text(encoding='utf-8'))
        print(json.dumps(compare(baseline,current), indent=2))
