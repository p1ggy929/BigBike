"""Long-lived rendered LAN pair. Only interactive riding intervals count toward the target."""
import argparse
import csv
import json
from pathlib import Path
import statistics
import subprocess
import sys
import time

from desktop_report import distribution, sample_memory


def both(pair, command):
    for player in pair:
        player.send(command)


def running(pair, course, attempt):
    states = [p.wait(state=4, course=course, attempt=attempt, min_tick=2, paused=False,
                     authority=i == 0, trails=1, done=False, loading=False, silent=False)
              for i, p in enumerate(pair)]
    assert states[0]['run_id'] and states[0]['run_id'] == states[1]['run_id']
    return states[0]['run_id']


def cycle(pair, record):
    host, guest = pair
    host.send('host')
    host.wait(state=2)
    guest.send('join 127.0.0.1')
    guest.wait(state=2, paired=True)
    for side, player in enumerate(pair, 1):
        player.send(f'seat {side}')
    for player in pair:
        player.wait(role=[1, 2])
    both(pair, 'ready')
    forest, ridge = 'forest_bridge', 'mist_ridge'
    first = running(pair, forest, 1)
    record('start')
    both(pair, 'drive')
    start = time.monotonic()
    for player in pair:
        player.wait(timeout=40, cp=1)
    active = time.monotonic()-start
    guest.send('drop')
    guest.wait(state=0)
    host.wait(paused=True, guest=0)
    guest.send('retry')
    guest.wait(paused=True, cp=1)
    both(pair, 'ready')
    resumed = running(pair, forest, 2)
    assert resumed == first
    record('rejoined')
    both(pair, 'drive')
    start = time.monotonic()
    for player in pair:
        player.wait(timeout=45, cp=2)
    active += time.monotonic()-start
    both(pair, 'coast')
    for attempt, target in ((3, forest), (4, ridge), (5, forest)):
        host.send('finish_course')
        ends = [p.wait(done=True, settled=attempt-2) for p in pair]
        assert ends[0]['experience'] == ends[1]['experience']
        both(pair, 'rematch' if attempt == 3 else 'next')
        run_id = running(pair, target, attempt)
        assert run_id != ends[0]['run_id']
        record('rematch' if attempt == 3 else 'switch')
        if attempt == 4:
            both(pair, 'drive')
            start = time.monotonic()
            for player in pair:
                player.wait(timeout=45, cp=1)
            active += time.monotonic()-start
            both(pair, 'coast')
    both(pair, 'leave')
    for player in pair:
        player.wait(state=0, authority=False, trails=1)
    time.sleep(.3)
    record('home')
    return active


def summary(path):
    rss = []
    if (path/'memory.csv').is_file():
        with (path/'memory.csv').open() as stream:
            rss = [float(r['rss_mib']) for r in csv.DictReader(stream)]
    phases = {}
    with (path/'frames.csv').open() as stream:
        for row in csv.DictReader(stream):
            phases.setdefault(row['phase'], []).append(int(row['frame_us'])/1000)
    return dict(rss_samples=len(rss),
                rss_first_last_30_samples_median=[statistics.median(rss[:30]), statistics.median(rss[-30:])] if rss else None,
                device=json.loads((path/'device.json').read_bytes()),
                rss_mib=[rss[0], max(rss), rss[-1]] if rss else None,
                frames_ms={k: distribution(v) for k,v in phases.items()})


def udp_totals(path):
    """Poll-based process counters. Socket closure can lose the last fraction of a sample."""
    if not path.is_file():
        return None
    previous = {}
    counters = {}
    with path.open() as stream:
        for row in csv.reader(stream):
            if len(row) < 3 or not row[0] or not all(n.isdecimal() for n in row[1:3]):
                continue
            pid = row[0]
            counts = tuple(map(int, row[1:3]))
            data = counters.setdefault(pid, dict(in_bytes=0, out_bytes=0, samples=0, resets=0))
            data['samples'] += 1
            old = previous.get(pid, (0, 0))
            if any(x < y for x, y in zip(counts, old)):
                data['resets'] += 1
            for key, new, last in zip(('in_bytes', 'out_bytes'), counts, old):
                data[key] += new-last if new >= last else new
            previous[pid] = counts
    # Omit local PID and application names from shareable reports.
    return list(counters.values()) or None


def analyze(directory):
    rows = [json.loads(line) for line in (directory/'samples.jsonl').read_text().splitlines()]
    expected = [('start', 'forest_bridge'), ('rejoined', 'forest_bridge'), ('rematch', 'forest_bridge'),
                ('switch', 'mist_ridge'), ('switch', 'forest_bridge'), ('home', 'forest_bridge')]
    assert rows and len(rows) % (len(expected)*2) == 0, 'incomplete cycle'
    for offset in range(0, len(rows), 2):
        lap, phase = divmod(offset//2, len(expected))
        pair = rows[offset:offset+2]
        assert [r['player'] for r in pair] == ['one','two'], pair
        for r in pair:
            assert r['cycle'] == lap+1 and (r['phase'],r['course']) == expected[phase], r
            assert r['riders'] == 1 and r['authority'] == (phase != 5 and r['player'] == ('two' if lap%2 else 'one')), r
    result = dict(udp=udp_totals(directory/'udp.csv'), clients={})
    for name in ('one', 'two'):
        player = [r for r in rows if r['player'] == name]
        data = summary(directory/name)
        nodes = [r['nodes'] for r in player if r['phase'] == 'home']
        data['home_nodes'] = nodes
        data['switch_build_ms'] = {course:distribution(r['load_us']/1000 for r in player
                                   if r['phase'] == 'switch' and r['course'] == course)
                                   for course in ('forest_bridge','mist_ridge')}
        result['clients'][name] = data
    return result


def run(client, directory, seconds):
    players = []
    monitor = None
    start = time.monotonic()
    active = 0
    lap = 0

    def record(phase):
        for player in players:
            state = player.wait(trails=1)
            data = {k:state[k] for k in ('course', 'nodes', 'riders', 'authority', 'tick', 'load_us', 'attempt')}
            row = dict(seconds=round(time.monotonic()-start, 3), cycle=lap, phase=phase,
                       player=player.path.name, **data)
            with (directory/'samples.jsonl').open('a', encoding='utf-8') as stream:
                print(json.dumps(row), file=stream)
        print('SAMPLE', lap, phase, row['seconds'], flush=True)

    try:
        for name in ('one','two'):
            player = client(directory, name)
            players.append(player)
            sample_memory(player.p, player.path)
        if sys.platform == 'darwin':
            with (directory/'udp.csv').open('x') as stream:
                monitor = subprocess.Popen(['nettop','-m','udp','-n','-P','-x','-L','0',
                                            '-p',str(players[0].p.pid),'-p',str(players[1].p.pid),
                                            '-J','bytes_in,bytes_out'], stdout=stream)
        while active < seconds:
            lap += 1
            active += cycle(players if lap % 2 else players[::-1], record)
            print('CYCLE', lap, 'active_s', round(active, 2), flush=True)
    finally:
        if monitor is not None:
            monitor.terminate()
            try:
                monitor.wait(timeout=10)
            except subprocess.TimeoutExpired:
                monitor.kill()
                monitor.wait()
        results = [p.close() for p in players]
        if not all(results):
            raise RuntimeError('Client error during soak, check both logs')
    result = dict(cycles=lap, active_s=round(active, 3), elapsed_s=round(time.monotonic()-start, 3),
                  **analyze(directory))
    (directory/'report.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
    for data in result['clients'].values():
        assert len(data['home_nodes']) == lap and len(set(data['home_nodes'])) == 1, data['home_nodes']
        assert all(data['switch_build_ms'].values()), 'missing course build measurements'
    print('PASS soak', lap, result['active_s'], flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Recompute metrics from a completed LAN soak directory')
    parser.add_argument('directory', type=Path)
    args = parser.parse_args()
    saved = json.loads((args.directory/'report.json').read_bytes())
    saved.update(analyze(args.directory))
    print(json.dumps(saved, indent=2))
