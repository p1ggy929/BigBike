"""Exercise the native players as separate processes with real ENet loopback traffic."""
import argparse
import json
import os
import re
from pathlib import Path
import socket
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

import compare_pair
from phase_probe import check_phase

parser = argparse.ArgumentParser()
parser.add_argument('--resume-only', action='store_true', help='Restart two isolated players and exchange hosts')
parser.add_argument('--campaign', action='store_true', help='Continue from forest to ridge with the same two players')
parser.add_argument('--transfer-only', action='store_true', help='Inject only the finish to exercise transfer rollback')
parser.add_argument('--app', type=Path, required=True)
parser.add_argument('--project', type=Path)
parser.add_argument('--server-release', type=Path, help='Extracted Linux server directory for standalone clients')
parser.add_argument('--server-engine', type=Path, help='Override Linux executable with matching Godot for PCK testing')
parser.add_argument('--secure', action='store_true', help='Use temporary localhost TLS credentials for --rooms')
parser.add_argument('--profile', action='store_true', help='Sample at most two ENet servers on local macOS or Linux')
parser.add_argument('--rooms', action='store_true', help='Check two private forest rooms on loopback')
parser.add_argument('--dedicated', action='store_true', help='Run a separate headless forest server and two remote clients')
parser.add_argument('--mailbox-only', action='store_true', help='Check that an empty command cannot consume a sequence number')
parser.add_argument('--foundation-only', action='store_true', help='Check ride statistics across packet loss, rejoin and replay')
parser.add_argument('--finish', action='store_true', help='Ride the full park with each host, including a fall and reset')
parser.add_argument('--retry-only', action='store_true', help='Vote, fail and replay the forest fork')
parser.add_argument('--experience-only', action='store_true', help='Exercise finish records and cooperative replay with a QA-only terminal fixture')
parser.add_argument('--recovery-only', action='store_true', help='Exercise a real 30 s seat expiry')
parser.add_argument('--phase-only', action='store_true', help='Stop each lap after the two warm-up strokes')
parser.add_argument('--phase-trace', type=Path, help='Append paired samples to a JSON Lines file')
parser.add_argument('--route', choices=('ridge','cut','mist','forest','forest-jump'), help='Ride a test fork or Forest Bridge with paired clients')
parser.add_argument('--signals-only', action='store_true', help='Exercise two-way requests, acknowledgment and expiry')
parser.add_argument('--gate-relay', action='store_true', help='Try the optional cooperative gate during --adventure')
parser.add_argument('--clean-ride', action='store_true', help='Forest timing run without scripted resets or disconnects')
parser.add_argument('--swap-legs', action='store_true', help='Host rides on the right during a clean timing run')
parser.add_argument('--quiet-ride', action='store_true', help='Turn off both signals and coaching before the ride')
parser.add_argument('--adventure', action='store_true', help='Reset at all six Forest checkpoints and reconnect twice')
parser.add_argument('--cycles', type=int, default=10)
parser.add_argument('--pair-dir', type=Path, help='Keep opt-in, filtered comparison logs for the two riders')
parser.add_argument('--mixed-quality',action='store_true',help='Mute both visible forest clients, low and high quality')
parser.add_argument('--capture-dir',type=Path,help='Run visible windows and save paired screenshots here')
parser.add_argument('--bench-dir', type=Path, help='New directory for rendered host metrics, park or forest campaign')
parser.add_argument('--bench-quality', type=int, choices=(0,1,2), default=1)
parser.add_argument('--previous-app',type=Path,help='Compare two local exports, including wrong course and swapped host')
parser.add_argument('--upgrade-from',type=Path,help='Rehearse install and rollback with a previous standalone build')
parser.add_argument('--soak-dir', type=Path, help='Run two visible persistent players, preserving CSV traces')
parser.add_argument('--soak-seconds', type=int, help='Minimum connected ride time, default 1800')
args = parser.parse_args()
if args.soak_dir:
    if any(value for key,value in vars(args).items() if key not in
           ('app','project','soak_dir','soak_seconds','bench_quality','cycles')) or (
           args.soak_seconds is not None and args.soak_seconds < 1):
        parser.error('--soak-dir accepts only --app, --project, --bench-quality and positive --soak-seconds')
    args.route = 'forest'
    args.soak_dir = args.soak_dir.resolve()
    args.soak_dir.mkdir(parents=True)
elif args.soak_seconds is not None:
    parser.error('--soak-seconds requires --soak-dir')
if args.upgrade_from:
    if any(value for key,value in vars(args).items() if key not in ('app','upgrade_from','bench_quality','cycles')):
        parser.error('--upgrade-from uses two standalone clients with no other modes')
    if args.upgrade_from.samefile(args.app):
        parser.error('Select two different builds')
if args.previous_app:
    if any(value for key,value in vars(args).items() if key not in ('app','previous_app','bench_quality','cycles')):
        parser.error('--previous-app uses two standalone clients with no other modes')
    if args.previous_app.samefile(args.app):
        parser.error('Select two different builds')
if args.bench_dir:
    if args.route not in (None, 'forest') or any(value for key,value in vars(args).items()
            if key not in ('app','project','bench_dir','bench_quality','route','cycles')):
        parser.error('--bench-dir accepts only --app, --project, --bench-quality and optional --route forest')
    args.campaign = bool(args.route)
    args.bench_dir = args.bench_dir.resolve()
    args.bench_dir.mkdir(parents=True)
if args.mixed_quality and (not args.capture_dir or args.route not in ('forest','forest-jump')
                           or args.rooms or args.dedicated or args.profile or args.adventure
                           or args.signals_only or args.experience_only or args.retry_only):
    parser.error('--mixed-quality requires --capture-dir and a two-client forest ride')
if args.resume_only:
    args.route = 'forest'
if args.transfer_only:
    if args.dedicated or args.rooms:
        parser.error('--transfer-only uses the LAN host fixture')
    args.route = 'forest'
    args.experience_only = True
if args.campaign and (args.route not in ('forest','forest-jump') or args.experience_only or (args.dedicated and not args.finish)):
    parser.error('--campaign requires a forest ride and --finish for dedicated')
if args.profile and (not args.project or args.route != 'forest' or sys.platform == 'win32'):
    parser.error('--profile requires macOS/Linux, --project native --route forest')
if args.secure and not args.rooms:
    parser.error('--secure requires --rooms')
if args.rooms and (args.adventure or args.clean_ride):
    parser.error('--rooms --finish uses its own joint reset and rejoin scenario')
if args.server_engine and not args.server_release:
    parser.error('--server-engine requires --server-release')
if args.server_release and (args.project or not (args.rooms or args.dedicated)):
    parser.error('--server-release requires --rooms or --dedicated without --project')
if args.rooms or args.dedicated:
    if args.rooms and args.dedicated or args.route != 'forest' or not (args.project or args.server_release):
        parser.error('choose --rooms or --dedicated with --route forest and --project or --server-release')
if args.swap_legs and not args.clean_ride:
    parser.error('--swap-legs requires --clean-ride')
if args.clean_ride and (args.route not in ('forest','forest-jump') or args.adventure or args.signals_only
                        or args.experience_only or args.retry_only):
    parser.error('--clean-ride requires a full forest or forest-jump ride without fixtures')
if args.retry_only:
    if args.route != 'forest':
        parser.error('--retry-only requires --route forest')
    args.experience_only = True
if args.gate_relay and not args.adventure:
    parser.error('--gate-relay requires --adventure')
if (args.signals_only or args.quiet_ride) and args.route not in ('forest', 'forest-jump'):
    parser.error('signals require --route forest or forest-jump')
if args.adventure and (args.route not in ('forest', 'forest-jump') or args.experience_only):
    parser.error('--adventure requires a full forest or forest-jump ride')
if args.pair_dir:
    args.pair_dir.mkdir(exist_ok=True,parents=True)
if args.capture_dir:
    args.capture_dir.mkdir(exist_ok=True,parents=True)
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
    s.bind(('127.0.0.1', 0))
    port = s.getsockname()[1]


def save_pairs(log):
    # A terminal save callback can follow the next opening. Route it by its
    # own ID. Only copy opt-in records, never the engine log or mailbox state.
    runs = {}
    for line in log.splitlines():
        if line.startswith('BB_RUN '):
            current = line[7:]
            assert re.fullmatch('[a-f0-9]{32}', current) and current not in runs, current
            runs[current] = [line]
        elif line.startswith('BB_PAIR '):
            runs[current].append(line)
        elif line.startswith('BB_FOUNDATION '):
            runs[json.loads(line.split(maxsplit=1)[1])['run_id']].append(line)
    for run_id, lines in runs.items():
        sample = next((json.loads(line[8:]) for line in lines if line.startswith('BB_PAIR ')), None)
        if sample is None:
            continue
        folder = args.pair_dir / run_id
        folder.mkdir(exist_ok=True)
        path = folder / ('host.log' if sample['slot'] == 0 else 'guest.log')
        with path.open('x', encoding='utf-8') as stream:
            stream.write('\n'.join(lines) + '\n')


class Client:
    def __init__(self, folder, name, udp=port, restart=False, route=None, app=None):
        self.path = Path(folder) / name
        self.path.mkdir(exist_ok=restart)
        if restart:
            # Retain only the game's persistent files across process launches.
            for path in [*self.path.glob('*.cmd'),self.path/'state.json',self.path/'state.tmp']:
                path.unlink(missing_ok=True)
        if args.mixed_quality and name in ('one','two'):
            quality = 0 if name == 'one' else 2
            (self.path/'presentation.cfg').write_text(f'[display]\nquality={quality}\n[audio]\nmute=true\n',encoding='utf-8')
        self.n = 0
        cmd = [(app or args.app).resolve(), '--log-file', self.path / 'godot.log']
        if args.bench_dir and name == 'one':
            cmd.extend(['--resolution','1920x1080','--disable-vsync'])
            (self.path/'presentation.cfg').write_text(f'[display]\nquality={args.bench_quality}\n[audio]\nmute=true\n',encoding='utf-8')
        elif args.soak_dir:
            cmd.extend(['--resolution','1280x720','--max-fps','60'])
            (self.path/'presentation.cfg').write_text(f'[display]\nquality={args.bench_quality}\n[audio]\nmute=false\n',encoding='utf-8')
        elif not args.capture_dir or name in ['spare', 'wrong']:
            cmd.append('--headless')
        if args.project:
            cmd.extend(['--path', args.project.resolve()])
        route = route or args.route
        if route == 'mist':
            cmd.append('res://levels/mist_ridge.tscn')
        if route in ('forest', 'forest-jump'):
            cmd.append('res://levels/forest_bridge/forest_bridge.tscn')
        cmd.extend(['--', '--bb-test'])
        if args.soak_dir or (args.bench_dir and name == 'one'):
            cmd.append('--bb-desktop-trace')
        if args.gate_relay:
            cmd.append('--bb-try-gate')
        if args.route == 'forest-jump':
            cmd.append('--bb-jump')
        if args.route in ('ridge', 'cut'):
            cmd.append('--bb-route=' + args.route)
        if args.pair_dir and name in ('one','two'):
            cmd.append('--bb-observe')
        self.p = subprocess.Popen(cmd, cwd=self.path, env=dict(os.environ, BB_QA_DIR=str(self.path),
                                  BB_QA_PORT=str(udp)), stdout=subprocess.DEVNULL)
        if args.bench_dir and name == 'one':
            from desktop_report import sample_memory
            sample_memory(self.p, args.bench_dir)
        try:
            self.wait(timeout=30,state=0)
        except Exception:
            self.close()
            raise

    def send(self, message):
        tmp = self.path / 'tmp'
        tmp.write_text(message, encoding='utf-8')
        tmp.rename(self.path / f'{self.n}.cmd')
        self.n += 1

    def wait(self, timeout=10, *, min_tick=None, min_deferred_reads=0, **expected):
        deadline = time.monotonic()+timeout
        state = None
        while time.monotonic() < deadline and self.p.poll() is None:
            try:
                state = json.loads((self.path / 'state.json').read_text(encoding='utf-8'))
            except (OSError, ValueError):
                time.sleep(.01)
                continue
            if min_tick is not None and state['tick'] < min_tick:
                time.sleep(.01)
                continue
            if state.get('deferred_reads', 0) < min_deferred_reads:
                time.sleep(.01)
                continue
            if state['seq'] == self.n and all(state[k] == v for k,v in expected.items()):
                assert state['riders'] == 1, state
                return state
            time.sleep(.01)
        raise AssertionError((self.path.name, {'seq': self.n, **expected}, state, self.p.poll()))

    def close(self):
        if self.p.poll() is None:
            self.send('quit')
            try:
                self.p.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.p.kill()
                self.p.wait()
        log = (self.path/'godot.log').read_text(encoding='utf-8',errors='replace')
        if args.bench_dir and self.path.name == 'one':
            for filename in ('frames.csv','device.json','godot.log'):
                if (self.path/filename).exists():
                    shutil.copyfile(self.path/filename,args.bench_dir/filename)
        if args.pair_dir and self.path.name in ('one','two'):
            save_pairs(log)
            # Preserve the field-tool format as well as the per-run archive evidence.
            output = args.pair_dir / (self.path.name + '.log')
            with output.open('x', encoding='utf-8') as stream:
                for line in log.splitlines():
                    if line.startswith('BB_PAIR '):
                        print(line, file=stream)
        if 'ERROR:' in log or 'above the MTU' in log or self.p.returncode:
            print(log[-2200:])
            return False
        return True


finished = {}


def saved_archive(player, run_id, host, settlements):
    state = player.wait(run_id=run_id, ride_status='finished', done=True, settled=settlements)
    revision = state['profile_revision']
    state = player.wait(run_id=run_id, ride_status='finished', profile_revision=revision,
                        saved_revision=revision, settled=settlements)
    root = player.path / 'ride-foundation'
    history = root / 'ride-history'
    profile = json.loads((root / 'player-profile.json').read_text(encoding='utf-8'))
    index = json.loads((history / 'index.json').read_text(encoding='utf-8'))['runs']
    row = index[run_id]
    summary = row['summary']
    cursor = profile['cursor']
    assert cursor['run_id'] == profile['last_closed'] == row['run_id'] == run_id
    assert cursor['status'] == summary['status'] == 'finished'
    assert cursor['seq'] == state['confirmed_seq'] == summary['seq']
    assert row['revision'] == profile['revision'] == revision and row['profile'] == profile['checksum']
    assert all(summary[k] == state['ride'][k] for k in compare_pair.TEAM)
    leg = cursor['local_leg']
    assert state['slot'] == int(not host)
    assert leg == row['local_leg'] == state['role'][0 if host else 1] - 1
    totals, base = profile['totals'], state['initial_totals']
    personal = {k: totals[k] - base[k] for k in ('ticks','mm','valid','rescues')}
    assert all(cursor[k] == value for k, value in personal.items())
    assert totals['best'] == max(base['best'], summary['best'])
    events, track = [], []
    for name in row['blocks']:
        items = json.loads((history / run_id / name).read_text(encoding='utf-8'))
        assert all(item['run_id'] == run_id for item in items)
        (events if name.startswith('events-') else track).extend(items)
    assert [e['seq'] for e in events] == list(range(1, int(summary['seq']) + 1))
    assert sum(e['kind'] == 'finish' for e in events) == 1
    ticks = [int(point['tick']) for point in track]
    for gap in row['gaps']:
        assert gap['track'], gap
        ticks.extend(range(int(gap['first']), int(gap['last']) + 1, 12))
    assert sorted(ticks) == list(range(12, int(summary['tick']) + 1, 12)), (run_id, row['gaps'])
    evidence = {k: summary[k] for k in compare_pair.TEAM}
    evidence.update(host=host and not (args.dedicated or args.rooms), seat=leg+1, revision=revision, config=summary['meta']['config'],
                    personal=personal, finishes=totals['finishes']-base['finishes'],
                    archives=sum(r['run_id'] == run_id for r in index.values()), track_gaps=len(row['gaps']))
    metrics = state['metrics']
    assert metrics['writes'] and metrics['frames'] and (not host or args.dedicated or args.rooms or 0 < metrics['ride_max_bytes'] <= 1000)
    print('MEASURE', run_id, player.path.name, metrics)
    return evidence


def archive_pair(a, b, run_id, host_settlements=1,guest_settlements=1):
    host = saved_archive(a, run_id, True, host_settlements)
    guest = saved_archive(b, run_id, False, guest_settlements)
    compare_pair.assert_foundation_pair(host, guest, args.dedicated or args.rooms)
    assert run_id not in finished
    finished[run_id] = host, guest
    print('PASS foundation archive', run_id, 'seat', host['seat'], host['personal'], guest['personal'])
    return host, guest


def check_observations():
    for run_id, (host, guest) in finished.items():
        folder = args.pair_dir / run_id
        samples = []
        for name, archived in (('host.log',host), ('guest.log',guest)):
            path = folder / name
            rows = compare_pair.read(path, archived['host'], archived['seat'])
            observed = compare_pair.read_foundation(path, rows)
            assert observed == archived, (observed, archived)
            samples.append(rows)
        result = compare_pair.compare(*samples)
        assert result['matching_finish'], result
        print('PASS observed pair', folder, 'host-leg', 'left' if host['seat'] == 1 else 'right')


def lap(a, b, side):
    a.send('click 创建房间')
    a.wait(state=2)
    b.send('click 加入房间')
    b.wait(state=2)
    a.send(f'seat {side}')
    b.send(f'seat {side}')
    time.sleep(.2)
    roles = b.wait()['role']
    assert roles in ([side,0],[0,side]), roles
    if roles[1]:
        b.send('seat 0')
        a.wait(role=[0,0])
        a.send(f'seat {side}')
    b.send(f'seat {3-side}')
    for c in [a,b]:
        c.wait(role=[side,3-side])
    a.send('ready')
    a.send('ready')
    b.wait(flags=[True,False])
    b.send('click 准备')
    for c in (a, b):
        started = c.wait(state=4, seconds=0)
        assert started['countdown_trace'] == [3, 2, 1], (c.path.name, side, started)
        print('COUNTDOWN', c.path.name, 'host', a.path.name, 'side', side, started['countdown_trace'])
    before = a.wait()['angle'], b.wait()['angle']
    a.send('rotate')
    time.sleep(.15)
    after = a.wait()["angle"], b.wait()["angle"]
    assert after[0] != before[0] and after[1] == before[1], (before, after)
    assert a.wait()['authority'] and not b.wait()['authority']
    run_id = a.wait()['run_id']
    assert run_id and b.wait()['run_id'] == run_id
    legs = [a,b] if side == 1 else [b,a]
    for n,player in enumerate(legs,1):
        for c in [a,b]:
            c.wait(active=-1, next=n-1)
        player.send('key 1')
        for c in [a,b]:
            c.wait(count=n,side=side if player==a else 3-side,down=[player==a,player==b])
        time.sleep(.42)
        player.send('blur' if side == 1 else 'key 0')
        for c in [a,b]:
            c.wait(down=[False,False])
    if not args.phase_only:
        # Stop before the relay warning while preserving the 850 ms phase probe.
        for c in (a, b):
            c.send('brake 1')
    check_phase(a, b, side, args.phase_trace)
    if args.phase_only:
        a.send('leave')
        a.wait(state=0)
        b.wait(state=0)
        # A mid-ride host disconnect preserves the guest's reconnect ticket.
        # End that session explicitly before joining a new room at the same IP.
        b.send('leave')
        b.wait(state=0)
        return
    for c in [a,b]:
        r = c.wait(valid=[1,1])
        assert r['meters'] > .5, r
    assert abs(a.wait()['meters']-b.wait()['meters']) < .6
    if args.capture_dir:
        for player in [a,b]:
            player.send('capture')
            player.wait()
            dst = args.capture_dir / f'{a.path.name}-side{side}-{player.path.name}.png'
            shutil.copyfile(player.path/'ride.png', dst)
    # Isolate the straight-line timing replay from warm-up coasting. Otherwise
    # a slower machine can cross the missed-gate boundary before the last edge.
    for c in (a, b):
        c.wait(attempt=1, braking=2, stopped=True, count=2)
    for c in (a, b):
        c.send('brake 0')
    for c in (a, b):
        c.wait(attempt=1, braking=0, down=[False, False])
    start = int(a.wait()['stamp']) + 300
    for c in [a,b]:
        c.send(f'timed {start}')
    for c in [a,b]:
        c.wait(attempt=1, count=10, down=[False,False])
    time.sleep(.45)
    left,right = a.wait(),b.wait()
    assert left['valid']==right['valid'] and max(left['valid'])<=5 and min(left['valid'])>1
    print('FAIR',a.path.name,side,'valid_with_warmup',left['valid'],right['valid'],'RTT_ms',left['rtt'],right['rtt'])
    if args.finish and side == (1 if a.path.name == 'one' else 2):
        a.send('reset')
        for c in [a,b]:
            c.wait(attempt=1, votes=1)
        b.send('reset')
        for c in [a,b]:
            c.wait(attempt=2, votes=0, count=0)
        b.send('stale')
        b.wait()
        time.sleep(.3)
        for c in [a,b]:
            c.wait(attempt=2, count=0, down=[False,False], valid=[0,0])
        print('PASS joint reset and stale guest packet', a.path.name)
        for c in [a,b]:
            c.send('drive')
        if args.capture_dir:
            b.wait(timeout=25, gate=5)
            b.send('capture')
            b.wait()
            shutil.copyfile(b.path/'ride.png', args.capture_dir / f'{a.path.name}-turn.png')
        for cp in range(1,5):
            for c in [a,b]:
                s = c.wait(timeout=45, cp=cp)
                print('CP', cp, c.path.name, 'attempt', s['attempt'], 'gate', s['gate'], 'falls', s['falls'])
            if cp == 3:
                for c in [a,b]:
                    c.wait(cp=3,attempt=3,falls=1,wet=True)
        runs = [c.wait(done=True) for c in [a,b]]
        for c,s in zip([a,b],runs):
            print('FINISH', c.path.name, {k:s[k] for k in ('cp','attempt','falls','gate','wet','jumps','valid','events')})
            assert s['gate']==24 and s['landed'] and s['jumps']>=1 and s['wet'] and s['falls']==1
            assert s['attempt']==3 and s['cp']==4 and min(s['valid'])>1
        assert runs[0]['valid']==runs[1]['valid']
        team = runs[0]['team']
        assert team == runs[1]['team'] and team['retries'] == 2 and team['best'] > 1, runs
        assert team['left'] > runs[0]['valid'][0] and team['right'] > runs[0]['valid'][1], runs
        assert runs[0]['experience'] == runs[1]['experience'], runs
        print('PASS shared totals across reset and fall', team)
        a.send('finish_again')
        a.wait(settled=1)
        time.sleep(.2)
        b.wait(settled=1)
        print('PASS exactly one settlement', a.path.name)
        host, guest = archive_pair(a,b,run_id)
        assert host['retries'] == 2 and host['falls'] == 1 and host['seat'] == side
    if a.path.name=='one' and side==2:
        # Start the outage from rest so coasting past the missed-gate boundary
        # cannot introduce an unrelated respawn during the silence interval.
        for c in [a,b]:
            c.send('reset')
        for c in [a,b]:
            c.wait(attempt=2, count=0, valid=[0,0])
        b.send('key 1')
        b.wait(local=True)
        a.wait(down=[False,True])
        b.send('mute 1')
        a.wait(timeout=1.3, state=4, down=[False,False])
        for c in [a,b]:
            c.wait(state=2, paused=True, flags=[False,False])
        b.send('mute 0')
        b.send('drop')
        b.wait(state=0)
        old = a.wait(guest=0,state=2,paused=True)
        outsider = Client(a.path.parent, 'outsider')
        try:
            outsider.send('join 127.0.0.1')
            assert '满' in outsider.wait(state=0)['notice']
        finally:
            assert outsider.close()
        b.send('config road')
        b.send('retry')
        assert '配置不一致' in b.wait(state=0)['notice']
        a.wait(guest=0, state=2, paused=True, role=[2,1])
        b.send('config restore')
        b.send('retry')
        new = b.wait(state=2,paused=True,role=[2,1],attempt=2)
        assert old['valid']==new['valid'] and old['cp']==new['cp'] and old['meters']==new['meters']
        b.send('seat 2')
        b.send('reset')
        b.wait(role=[2,1], votes=0, paused=True)
        for c in (a, b):
            c.send('ready')
        b.wait(state=3, attempt=2, valid=old['valid'], cp=old['cp'])
        b.send('drop')
        b.wait(state=0)
        a.wait(guest=0, state=2, paused=True, seconds=0, flags=[False, False])
        b.send('retry')
        b.wait(state=2, attempt=2, valid=old['valid'], cp=old['cp'])
        for c in (a, b):
            c.send('ready')
        for c in [a,b]:
            c.wait(state=4,attempt=3,role=[2,1],down=[False,False],local=False)
        b.send('stale')
        time.sleep(.15)
        for c in (a, b):
            c.wait(state=4, attempt=3, count=0, down=[False,False], votes=0)
        a.send('leave')
        a.wait(state=0)
        b.wait(state=0)
        for c in [a,b]:
            progress = json.loads((c.path/'last-ride.json').read_text())
            assert progress['attempt']==3
        print('PASS unload, pause, reconnect, roles, full state, ready again, saved progress')
        return
    if a.path.name == 'two' and side == 1:
        b.send('escape')
        b.wait(state=4)
        time.sleep(.15)
        b.wait(state=4)
        b.send('escape')
    else:
        b.send('click 离开房间')
    b.wait(state=0)
    a.wait(guest=0,state=2,count=0)
    a.send('leave')
    a.wait(state=0)
    print('PASS', a.path.name, 'host side',side,'countdown, collision, independent camera, pedals, reset')


def practice(player):
    def capture(name):
        if args.capture_dir:
            time.sleep(.3)
            player.send('capture')
            player.wait()
            shutil.copyfile(player.path/'ride.png', args.capture_dir / f'practice-{name}.png')

    capture('home')
    player.send('click 单人练习')
    player.wait(state=2, role=[1,2], guest=0)
    player.send('click AI')
    player.wait(role=[2,1], flags=[False,True])
    capture('lobby')
    player.send('click 开始练习')
    player.wait(state=4, authority=True, guest=0, next=1, valid=[1,0])
    capture('ride')
    player.send('key 1')
    player.wait(valid=[1,1])
    player.send('key 0')
    player.wait(valid=[2,1])
    player.send('brake 1')
    player.wait(braking=2)
    player.send('reset')
    player.wait(attempt=2, votes=0, braking=0)
    player.send('blur')
    player.wait(state=2, paused=True, down=[False,False])
    capture('pause')
    player.send('click 继续练习')
    player.wait(state=4, paused=False, attempt=3, role=[2,1])
    player.send('click 退出练习')
    player.wait(state=0, role=[0,0], authority=False)
    player.send('click 单人练习')
    player.wait(state=2, drill=0)
    player.send('click ‹')
    player.wait(drill=4)
    player.send('click ›')
    player.wait(drill=0)
    player.send('click ›')
    player.wait(drill=1)
    capture('drill')
    player.send('click 开始练习')
    player.wait(state=4, role=[1,2])
    for n in (1,2):
        player.send('key 1')
        player.wait(valid=[n,n])
        player.send('key 0')
        player.wait(active=-1, next=0)
    player.wait(done=True, passed=True, settled=1)
    capture('complete')
    player.send('click 再练一次')
    player.wait(state=2, drill=1, settled=0)
    capture('personal-best')
    records = json.loads((player.path/'practice-v1.json').read_text(encoding='utf-8'))
    row, = records['records'].values()
    assert row['best'] == row['first'] == row['last'] > 0 and row['wins'] == 1, row
    player.send('click 退出练习')
    player.wait(state=0, drill=0, authority=False)
    print('PASS drill selector, relay, single result, retry, personal best')
    assert not (player.path/'progress.json').exists()
    assert not (player.path/'last-ride.json').exists()
    print('PASS practice, swap, AI relay, brakes, vote, pause, resume, separate progress')


def expiry(a, b):
    a.send('host')
    a.wait(state=2)
    b.send('join 127.0.0.1')
    b.wait(state=2)
    for side, player in enumerate((a, b), 1):
        player.send(f'seat {side}')
    for player in (a, b):
        player.wait(role=[1, 2])
        player.send('ready')
    b.wait(state=4, attempt=1)
    b.send('drop')
    b.wait(state=0)
    a.wait(state=2, paused=True, guest=0)
    start = time.monotonic()
    a.wait(timeout=35, state=2, guest=0, paused=False, role=[0, 0], authority=False)
    elapsed = time.monotonic()-start
    assert 29 <= elapsed <= 32, elapsed
    b.send('retry')
    assert '失效' in b.wait(state=0)['notice']
    b.send('join 127.0.0.1')
    b.wait(state=2, role=[0,0], attempt=0)
    a.send('leave')
    b.wait(state=0)
    print('PASS seat expired after', round(elapsed, 3), 's, stale ticket rejected, fresh join')


def gate_trace(player):
    trace = {}
    for row in (player.path / 'godot.log').read_text(encoding='utf-8', errors='replace').splitlines():
        if row.startswith('TIMBER '):
            attempt, tick, phase, shown = map(int, row.split()[1:])
            assert phase == shown, (player.path.name, row)
            trace[attempt, tick] = phase
    return trace


def check_gate_pair(a, b):
    # Release builds buffer logs. Read complete records only after both clients exit.
    host, guest = gate_trace(a), gate_trace(b)
    common = host.keys() & guest.keys()
    assert len(common) >= 120, (len(host), len(guest), len(common))
    assert all(host[k] == guest[k] for k in common)
    phases = [host[k] for k in common]
    assert min(phases) < 300 and max(phases) >= 600
    print('PASS gate signals on shared ticks', len(common))


def adventure(a, b, path):
    """Follow normal control, vote and reconnection paths, without teleporting."""
    attempt = 1
    for cp in range(1, 7):
        branch = path[:cp + 1]
        for player in (a, b):
            player.wait(timeout=90, state=4, cp=cp, attempt=attempt, branch=branch)
        for player in (a, b):
            player.send('reset')
        attempt += 1
        for player in (a, b):
            player.wait(state=4, cp=cp, attempt=attempt, branch=branch, reason='reset')
        print('RESET', cp, branch[-1], attempt)
        if cp not in (4, 6):
            continue
        deadline = time.monotonic() + 60
        while True:
            f = a.wait(state=4, cp=cp, attempt=attempt, done=False)
            if (cp == 4 and f['segment_m'] >= 42) or (cp == 6 and f['remaining'] <= 18):
                break
            assert time.monotonic() < deadline, f
            time.sleep(.05)
        b.send('drop')
        b.wait(state=0)
        frozen = a.wait(paused=True, guest=0, cp=cp, attempt=attempt)
        b.send('retry')
        restored = b.wait(paused=True, cp=cp, branch=branch, role=[1, 2])
        assert frozen['experience'] == restored['experience'], (frozen, restored)
        assert abs(frozen['segment_m'] - restored['segment_m']) < .01
        assert frozen['timber'] == restored['timber']
        if cp == 4 and args.gate_relay:
            assert frozen['coop'] == restored['coop'] and restored['coop'][:2] == [2, 4], restored
            print('PASS gate relay restored', restored['coop'])
        print('RESTORE', cp, round(frozen['segment_m'], 2), 'm, remaining', round(frozen['remaining'], 2))
        for player in (a, b):
            player.send('ready')
        attempt += 1
        for player in (a, b):
            player.wait(state=4, attempt=attempt, cp=cp, reason='resume')
            player.send('drive')
    return attempt


def verify_review(a, b, ends):
    reviews = [player.wait(done=True)['review'] for player in (a, b)]
    assert reviews[0] == reviews[1] and reviews[0]['first_pair'] > 0, reviews
    rows = reviews[0]['segments']
    assert len(rows) == 7
    if args.gate_relay:
        assert rows[4]['windows'] == rows[4]['unlocks'] == 1, rows[4]
    ticks = 0
    for i, row in enumerate(rows):
        ticks += row['ticks']
        assert ticks == ends[i + 1], (rows, ends)
        retry = i > 0 if args.adventure else (i == 1 and not args.clean_ride)
        assert row['retries'] == int(retry) and row['causes'] == ({'reset': 1} if retry else {}), row
    for player in (a, b):
        records = json.loads((player.path / 'course-results-v1.json').read_text(encoding='utf-8'))['records']
        assert len(records) == 1
        record = next(iter(records.values()))
        assert record['wins'] == 1 and record['best'] == ticks, record
    print('PASS matched reviews and single record', json.dumps(reviews[0], sort_keys=True))


def signals(a, b):
    a.send('call 0')
    b.send('pad_call 1')
    for player in (a, b):
        state = player.wait(min_tick=30)
        assert [c['kind'] for c in state['calls']] == [1, 2], state
    posted = state['calls']
    a.send('call 0')
    b.send('pad_call 1')
    b.send('pad_call 3')
    a.send('call 3')
    acknowledged = [dict(c, ack=True) for c in posted]
    for player in (a, b):
        player.wait(calls=acknowledged, count=0, valid=[0, 0])
    b.send('pad_call 4')
    b.wait(signals=False)
    b.send('pad_call 2')
    b.wait(calls=acknowledged)
    for player in (a, b):
        player.wait(calls=[{}, {}], valid=[0, 0], min_tick=max(c['until'] for c in posted))
    b.send('call 4')
    b.wait(signals=True)
    b.send('pad_call 2')
    time.sleep(.25)
    sent = b.wait()['calls']
    assert sent[1]['kind'] == 3
    a.wait(calls=sent)
    b.send('drop')
    b.wait(state=0)
    a.wait(paused=True, guest=0, calls=[{}, {}])
    b.send('retry')
    b.wait(paused=True, calls=[{}, {}])
    for player in (a, b):
        player.send('ready')
    for player in (a, b):
        player.wait(state=4, attempt=2, calls=[{}, {}], valid=[0, 0])
    print('PASS simultaneous signals, no refresh, replies, expiry, keyboard, pad, hidden, pause and resume')


def mountain(a, b):
    forest = args.route in ('forest', 'forest-jump')
    branch = 'jump' if args.route == 'forest-jump' else 'creek'
    path = (['camp', 'rise', 'bends', 'logs', 'gate', branch, 'summit'] if forest
            else ['approach', args.route, 'runout'])
    if args.route == 'mist':
        path = ['lookout','scree','boardwalk','refuge']
    a.send('host')
    a.wait(state=2)
    b.send('join 127.0.0.1')
    b.wait(state=2)
    roles = [2,1] if args.swap_legs else [1,2]
    for side, player in zip(roles, (a,b)):
        player.send(f'seat {side}')
    for player in (a,b):
        player.wait(role=roles)
        player.send('ready')
    for player in (a, b):
        player.wait(state=4, attempt=1)
    if args.bench_dir and not args.route:
        for p in (a,b):
            p.send('drive')
        runs = [p.wait(timeout=110, done=True, settled=1, cp=4, gate=24, falls=1) for p in (a,b)]
        assert runs[0]['experience'] == runs[1]['experience'] and runs[0]['valid']==runs[1]['valid']
        print('PASS two laps', runs[0]['experience'])
        return
    if args.signals_only:
        signals(a, b)
        return
    for player in (a, b):
        if args.quiet_ride:
            player.send('call 4')
            player.send('no_hints')
            player.wait(signals=False, hints=False)
        player.send('drive')
    run_id = a.wait()['run_id']
    assert run_id and b.wait()['run_id'] == run_id
    if args.clean_ride:
        attempt = 1
    elif args.adventure:
        attempt = adventure(a, b, path)
    else:
        attempt = 3
        for player in (a,b):
            player.wait(timeout=25, cp=1, branch=path[:2])
            player.send('reset')
        for player in (a,b):
            player.wait(attempt=2, cp=1, branch=path[:2])
        b.send('drop')
        b.wait(state=0)
        a.wait(paused=True,guest=0)
        b.send('retry')
        b.wait(paused=True,cp=1,branch=path[:2])
        for player in (a,b):
            player.send('ready')
        for player in (a,b):
            player.wait(state=4,attempt=3,cp=1)
            player.send('drive')
    if args.mixed_quality:
        for cp in (2,5,6):
            for player in (a,b):
                player.wait(timeout=180,cp=cp,silent=True,quality=0 if player is a else 2)
            for player in (a,b):
                player.send('capture')
            for player in (a,b):
                player.wait()
                shutil.copyfile(player.path/'ride.png',args.capture_dir/f'cp{cp}-{player.path.name}.png')
            print('PASS muted low/high presentation at CP',cp)
    for player in (a,b):
        player.wait(timeout=300 if forest else (90 if args.route=='mist' else 35), done=True, settled=1, cp=len(path)-1,
                    attempt=attempt, branch=path)
    a.send('finish_again')
    time.sleep(.2)
    for player in (a,b):
        player.wait(settled=1)
    if forest and branch == 'jump':
        for player in (a, b):
            assert player.wait(done=True)['jumps'] > 0
    ends = [player.wait(done=True)['experience'] for player in (a,b)]
    teams = [player.wait(done=True)['team'] for player in (a,b)]
    retries = 6 if args.adventure else int(not args.clean_ride)
    assert teams[0] == teams[1] and teams[0]['retries'] == retries and teams[0]['best'] > 1, teams
    print('PASS shared route totals, reconnect excluded', teams[0])
    assert ends[0] == ends[1] and len(ends[0]) == len(path)+1, ends
    assert ends[0][0] == ends[0][-1] and all(x < y for x,y in zip(ends[0][1:],ends[0][2:])), ends
    if args.clean_ride:
        for player in (a,b):
            result = player.wait(done=True,role=roles,falls=0)
            if args.quiet_ride:
                assert not result['hints'] and not result['signals'], result
        if branch == 'creek':
            assert 180*60 <= ends[0][0] <= 300*60, ends
        print('PASS clean ride', roles, 'quiet', args.quiet_ride, ends[0][0]/60)
    print('PASS native route',args.route,'checkpoints, single finish, synchronized splits',ends[0])
    host, guest = archive_pair(a,b,run_id)
    assert host["retries"] == retries and host["tick"] == ends[0][0] and host["splits"] == ends[0][1:]
    if forest:
        verify_review(a, b, ends[0])
    if args.campaign:
        continue_course(a,b,attempt,roles)
        return
    rematch(a, b, attempt + 1, roles)


def rematch(a,b,attempt,roles=(1,2)):
    initial = a.wait()['run_id']
    a.send('rematch')
    for player in (a,b):
        player.wait(done=True, flags=[True,False])
    a.send('rematch')
    b.wait(done=True, flags=[False,False])
    b.send('rematch')
    a.wait(done=True, flags=[False,True])
    a.send('rematch')
    for player in (a,b):
        player.wait(state=3, role=list(roles))
    for player in (a,b):
        state = player.wait(state=4, attempt=attempt, cp=0, done=False)
        assert state['experience'][0] < 180, state
        assert not state['team'], state
        assert initial and state['run_id'] and state['run_id'] != initial and state['ride_status'] == 'active'
    assert a.wait()['run_id'] == b.wait()['run_id']
    print('PASS two-party rematch, same seats, new timer')


def retry_trials(a, b):
    def files():
        return {p: p.read_bytes() for player in (a,b) for p in player.path.glob('*.json')
                if p.name != 'state.json'}

    baseline = files()
    a.send('section')
    b.wait(done=True, choices=[2,0])
    b.send('rematch')
    for player in (a,b):
        player.wait(done=True, choices=[2,1], settled=1)
    b.send('rematch')
    a.wait(done=True, choices=[2,0])
    a.send('section')
    b.wait(done=True, choices=[0,0])
    for attempt, branch in [(2,'jump'),(3,'creek')]:
        for player in (a,b):
            player.send('section')
        for player in (a,b):
            player.wait(state=3, trial=True, choices=[0,0])
        for player in (a,b):
            state = player.wait(state=4, trial=True, cp=4, attempt=attempt, done=False)
            assert len(state['experience']) == 1 and state['branch'][-1] == 'gate', state
            player.send('drive ' + branch)
        for player in (a,b):
            state = player.wait(timeout=50, cp=5)
            assert state['branch'][-1] == branch, state
            if branch == 'jump':
                player.send('coast')
        failed = branch == 'jump'
        states = [p.wait(timeout=65, done=True, trial=True, cp=5 if failed else 6,
                         failure='relay' if failed else '', settled=attempt) for p in (a,b)]
        for key in ('team','review','experience','branch'):
            assert states[0][key] == states[1][key], states
        total, gate, finish = states[0]['experience']
        rows = states[0]['review']['segments']
        assert 0 < gate < finish == total and [r['ticks'] for r in rows] == [0]*4+[gate,total-gate], states
        assert states[0]['team']['left'] > 0 and states[0]['team']['right'] > 0, states
        assert baseline == files(), 'trial overwrote persistent scores'
        print('PASS section', branch, states[0]['failure'] or 'completed', total, gate)
    rematch(a,b,4)
    a.send('test_finish')
    for player in (a,b):
        player.wait(done=True, trial=False, settled=4)
        player.send('section')
    b.wait(state=3,trial=True)
    b.send('drop')
    b.wait(state=0)
    a.wait(state=2,guest=0,trial=False,choices=[0,0],flags=[False,False])
    b.send('retry')
    b.wait(state=2,trial=False,role=[1,0])
    print('PASS conflict, cancellation, isolated scores, full replay, countdown drop and clean lobby')


def continue_course(a,b,attempt,roles,fixture=False):
    pair = (a,b)
    previous = a.wait(done=True,settled=1)['run_id']
    assert previous and b.wait(done=True)['run_id'] == previous
    if not args.dedicated and not args.rooms:
        a.send('remember_course')
    a.send('next')
    b.send('rematch')
    for p in pair:
        p.wait(choices=[3,1],done=True,loading=False)
    if fixture and args.capture_dir:
        a.send('capture')
        a.wait()
        shutil.copyfile(a.path/'ride.png',args.capture_dir/'course-selection.png')
    if fixture:
        for delay,reason in ((-1,'关卡版本不一致或加载失败'), (1800,'已取消换关'), (16000,'换关超时，请重试')):
            b.send(f'load_ms {delay}')
            if delay != -1:
                a.send('next')
            b.send('next')
            if delay == 1800:
                a.wait(loading=True,built=True)
                b.send('escape')
            for p in pair:
                s = p.wait(timeout=20,load_notice=reason,loading=False,done=True,course='forest_bridge',
                           choices=[0,0],run_id=previous,settled=1,trails=1)
            print('PASS rollback',reason)
        a.send('next')
    b.send('load_ms 1250')
    b.send('next')
    a.wait(loading=True,built=True,done=True)
    time.sleep(.45)
    for p in pair:
        p.wait(state=4,loading=True,done=True,settled=1,attempt=attempt)
    for p in pair:
        s = p.wait(state=3,course='mist_ridge',role=roles,loading=False,trails=1,authority=False)
        print('LOAD',p.path.name,s['load_us'],s['epoch'])
    for p in pair:
        s = p.wait(state=4,course='mist_ridge',cp=0,branch=['lookout'],done=False,
                   role=roles,attempt=attempt+1,settled=1,min_tick=2)
        assert s['countdown_trace'] == [3,2,1] and s['experience'][0] < 90 and not s['team'], s
        assert s['run_id'] and s['run_id'] != previous and s['authority'] == (p is a and not (args.dedicated or args.rooms))
    assert a.wait()['run_id'] == b.wait()['run_id']
    if not args.dedicated and not args.rooms:
        a.send('old_course')
        time.sleep(.2)
        b.wait(state=4,course='mist_ridge',settled=1,done=False,role=roles)
    if fixture and args.capture_dir:
        b.send('capture')
        b.wait()
        shutil.copyfile(b.path/'ride.png',args.capture_dir/'after-transfer.png')
    if fixture:
        a.send('finish_course')
    else:
        for p in pair:
            p.send('drive')
    ends = [p.wait(timeout=85,done=True,settled=2,cp=3,attempt=attempt+1,
                   branch=['lookout','scree','boardwalk','refuge']) for p in pair]
    assert ends[0]['experience'] == ends[1]['experience'] and ends[0]['team'] == ends[1]['team']
    archive_pair(a,b,ends[0]['run_id'],2,2)
    print('PASS consecutive courses and unique archives',ends[0]['experience'])
    if fixture:
        b.send('load_ms 3000')
        for p in pair:
            p.send('next')
        a.wait(loading=True)
        b.send('drop')
        b.wait(state=0)
        a.wait(state=2,paired=False,loading=False,course='mist_ridge',trails=1)
        print('PASS disconnect while loading')
        # This scene starts directly in mist, unlike the authority that switched in place.
        replacement = Client(a.path.parent,'replacement',route='mist')
        try:
            replacement.send('join 127.0.0.1')
            replacement.wait(state=2,paired=True,course='mist_ridge')
            a.wait(state=2,paired=True,course='mist_ridge')
            print('PASS fresh ridge player connected to transitioned room')
        finally:
            assert replacement.close()


def experience_only(a,b):
    a.send('host')
    a.wait(state=2)
    b.send('join 127.0.0.1')
    b.wait(state=2)
    for side, player in enumerate((a,b),1):
        player.send(f'seat {side}')
    for player in (a,b):
        player.wait(role=[1,2])
        player.send('ready')
    # Exercise records after both peers have started riding. The same-tick
    # start/finish ordering is covered deterministically by transport.gd.
    for player in (a,b):
        player.wait(state=4, attempt=1, min_tick=1)
    if args.transfer_only:
        a.send('finish_course')
        continue_course(a,b,1,[1,2],True)
        return
    a.send('test_finish')
    for player in (a,b):
        state = player.wait(done=True,settled=1)
        assert state['experience'] == [600,600], state
        assert state['team'] == dict(left=0, right=0, best=0, retries=0), state
    a.send('finish_again')
    time.sleep(.2)
    for player in (a,b):
        player.wait(done=True,settled=1)
        rows = json.loads((player.path/'course-results-v1.json').read_text(encoding='utf-8'))['records']
        assert len(rows)==1 and list(rows.values())[0]['best']==600 and list(rows.values())[0]['wins']==1, rows
    archive_pair(a,b,a.wait()['run_id'])
    if args.retry_only:
        retry_trials(a,b)
        return
    rematch(a,b,2)
    print('PASS actual ENet finish, local records and replay with terminal fixture')


def relay_pair(host, guest):
    # Host is already in a fresh lobby. The remote player must rescue the bike.
    guest.send('join 127.0.0.1')
    guest.wait(state=2)
    pair = host, guest
    for side, player in enumerate(pair, 1):
        player.send(f'seat {side}')
    for player in pair:
        player.wait(role=[1, 2])
        player.send('ready')
    for player in pair:
        player.wait(state=4, attempt=1, relay=-1)
    host.send('key 1')
    for player in pair:
        warning = player.wait(danger=True, next=1, valid=[1, 0])
        assert 90 <= warning['relay'] < 132, warning
    guest.send('key 1')
    for player in pair:
        player.wait(attempt=1, valid=[1, 1], danger=False, falls=0)
    for player in pair:
        player.wait(danger=True, next=0, valid=[1, 1])
    for player in pair:
        player.wait(attempt=2, reason='relay', falls=1, valid=[0, 0], relay=-1, settled=0)
        player.send('key 0')
    for player in pair:
        ride = player.wait()['ride']
        assert ride['rescues'] == [0,1] and ride['retries'] == ride['falls'] == 1, ride
    print('PASS ENet relay warning, guest rescue, held keys, shared fall and reset')


def test_foundation_pair(host, guest):
    assert hasattr(compare_pair, 'assert_foundation_pair'), 'missing assert_foundation_pair'
    changed = dict(guest, retries=guest['retries'] + 1)
    try:
        compare_pair.assert_foundation_pair(host, changed)
    except ValueError as error:
        assert 'retries' in str(error), error
    else:
        raise AssertionError('forged guest retries accepted')
    compare_pair.assert_foundation_pair(host, guest)
    assert host['rescues'] == guest['rescues'] == [0,1]
    assert host['retries'] == guest['retries'] == host['falls'] == guest['falls'] == 1
    assert host['finishes'] == guest['finishes'] == 1
    assert host['personal']['rescues'] == 0 and guest['personal']['rescues'] == 1


def foundation_only(a,b):
    pair = a,b
    a.send('host')
    a.wait(state=2)
    b.send('join 127.0.0.1')
    b.wait(state=2)
    for side, player in enumerate(pair, 1):
        player.send(f'seat {side}')
    for player in pair:
        player.wait(role=[1,2])
        player.send('ready')
    for player in pair:
        player.wait(state=4, attempt=1, min_tick=1)
    first = b.wait()['ride']
    assert first.get('run_id'), ('missing authoritative ride statistics', first)
    assert a.wait()['ride']['run_id'] == first['run_id']
    a.send('skip_batches')
    a.wait()
    a.send('key 1')
    a.wait(valid=[1,0])
    a.send('key 0')
    b.wait(missing=True, track_gap=True, min_tick=54)
    issued = a.wait()['ride']
    assert issued['seq'] > 1 and issued['valid'] == [1,0], issued
    b.wait(accepted=issued['seq'], confirmed_seq=issued['seq'], row_gap=False)
    print('PASS ordinary update before disconnect', issued['seq'])
    b.wait(danger=True, next=1, valid=[1,0])
    b.send('key 1')
    a.wait(valid=[1,1], down=[False,True])
    b.send('drop')
    b.wait(state=0)
    frozen = a.wait(guest=0,state=2,paused=True)['ride']
    assert frozen['valid'] == [1,1] and frozen['best'] == 2 and frozen['rescues'] == [0,1], frozen
    b.send('retry')
    state = b.wait(state=2,paused=True,attempt=1,ride=frozen)
    assert state['accepted'] == frozen['seq'] and not state['row_gap'], state
    print('PASS skipped batch, sparse trace and resume', frozen)
    for player in pair:
        player.send('ready')
    for player in pair:
        player.wait(state=4,attempt=2,min_tick=2)
    for player in pair:
        player.wait(attempt=3, reason='relay', falls=1, valid=[0,0], relay=-1, settled=0)
    for player in pair:
        player.wait(attempt=3, min_tick=2)
    a.send('test_finish')
    terminal = a.wait(done=True,closed=1)['ride']
    assert terminal['run_id'] == first['run_id'] and terminal['status'] == 'finished', terminal
    b.wait(done=True,ride=terminal,closed=1,accepted=terminal['seq'],row_gap=False)
    a.send('finish_again')
    a.wait(settled=1)
    host, guest = archive_pair(a,b,first['run_id'])
    test_foundation_pair(host, guest)
    assert guest['track_gaps'] > 0
    rematch(a,b,4)
    second = a.wait()['ride']
    assert second['run_id'] != first['run_id']
    a.send('old_ride')
    a.wait()
    time.sleep(.2)
    for player in pair:
        state = player.wait(closed=1,settled=1)
        assert state['ride']['run_id'] == second['run_id'] and state['ride']['valid'] == [0,0], state
    # The host keeps two session settlements. The rejoined guest starts
    # counting again from zero. The observer must report one on each side.
    b.send('drop')
    b.wait(state=0)
    a.wait(guest=0, state=2, paused=True)
    b.send('retry')
    b.wait(state=2, paused=True, run_id=second['run_id'])
    for player in pair:
        player.send('ready')
    for player in pair:
        player.wait(state=4, attempt=5, min_tick=3, run_id=second['run_id'])
    a.send('test_finish')
    replay, _ = archive_pair(a, b, second['run_id'], host_settlements=2)
    assert replay['rescues'] == [0,0] and replay['retries'] == 0
    print('PASS rematch rejoin', replay['run_id'])
    print('PASS foundation sync', terminal)


def suite(a,b,c=None):
    if args.foundation_only:
        foundation_only(a,b)
        return
    if args.mailbox_only:
        b.send('repeat')
        b.send('leave')
        b.wait(state=0)
        # Fault injection: expose the file before its contents are readable.
        path = b.path / f'{b.n}.cmd'
        path.touch()
        b.wait(state=0, min_deferred_reads=1)
        path.write_text('host', encoding='utf-8')
        b.n += 1
        b.wait(state=2, command='host')
        relay_pair(b, a)
        print('PASS delayed mailbox command, host and guest joined')
        return
    if args.experience_only:
        experience_only(a,b)
        return
    if args.route or args.bench_dir:
        mountain(a,b)
        return
    if args.recovery_only:
        expiry(a,b)
        return
    if args.phase_only:
        for host, guest in ((a, b), (b, a)):
            for side in (1, 2):
                lap(host, guest, side)
        return
    practice(a)
    a.send('host')
    a.wait(state=2)
    c.send('bad')
    c.send('join 127.0.0.1')
    assert '版本' in c.wait(state=0)['notice']
    for config in ('road', 'power'):
        b.send('config ' + config)
        b.send('join 127.0.0.1')
        assert '配置不一致' in b.wait(state=0)['notice']
        a.wait(guest=0, authority=False)
        b.send('config restore')
        b.wait()
    b.send('join 127.0.0.1')
    b.wait(state=2)
    b.send('seat 2')
    a.wait(role=[0, 2])
    a.send('assist 1')
    b.wait(assist=1)
    b.send('ready')
    a.wait(flags=[False, True])
    a.send('assist 2')
    b.wait(assist=2, flags=[False, False])
    b.send('config power')
    b.send('ready')
    assert '配置不一致' in b.wait(state=0)['notice']
    a.wait(guest=0, authority=False)
    b.send('config restore')
    b.wait()
    print('PASS config: reject course, force, changed lobby, reset ready on assist')
    times,nodes = [],[]
    for i in range(args.cycles):
        b.send('join 127.0.0.1')
        state = b.wait(state=2)
        times.append(state['ms'])
        nodes.append(state['nodes'])
        assert state['guest']
        if i == 0:
            # Host and guest already occupy the two available seats.
            fourth = Client(a.path.parent, 'spare')
            try:
                fourth.send('join 127.0.0.1')
                assert '满' in fourth.wait(state=0)['notice']
            finally:
                assert fourth.close()
        b.send('leave')
        b.wait(state=0)
        a.wait(guest=0)
    print('PASS version, full, cycles',len(times),'join_ms',times,'median',statistics.median(times),'nodes',nodes)
    a.send('leave')
    a.wait(state=0)
    for host,guest in ((a,b),(b,a)):
        for side in (1,2):
            lap(host,guest,side)
    b.send('join invalid')
    assert 'IPv4' in b.wait(state=0)['notice']
    b.send('repeat')
    b.wait(state=1)
    timeout_hint = b.wait(state=0)['notice']
    assert '超时' in timeout_hint and 'UDP' in timeout_hint and f"两端协议均为 {b.wait()['protocol']}" in timeout_hint, timeout_hint
    a.send('host')
    a.wait(state=2)
    b.send('retry')
    b.wait(state=2)
    a.send('leave')
    assert '房主' in b.wait(state=0)['notice']
    b.send('repeat')
    b.send('leave')
    b.wait(state=0)
    b.send('host')
    b.wait(state=2)
    print('PASS invalid address, timeout, retry, host exit, cancellation, repeated input, focus loss')
    relay_pair(b, a)


def server_command(directory):
    if not args.server_release:
        if directory:
            return [sys.executable, Path(__file__).with_name('room_service.py').resolve(),
                    '--app', args.app.resolve(), '--project', args.project.resolve()]
        return [args.app.resolve(), '--headless', '--path', args.project.resolve(),
                'res://server/forest_server.tscn']
    base = args.server_release.resolve(strict=True)
    manifest = json.loads((base/'manifest.json').read_bytes())
    if manifest['mode'] != 'Release' or manifest['target'] != 'Linux Server':
        raise ValueError('expected Linux server Release')
    binary = (args.server_engine or base/'BigBikeServer.x86_64').resolve(strict=True)
    if directory:
        command = [sys.executable, base/'room_service.py', '--app', binary]
    else:
        command = [binary, '--headless']
    if args.server_engine:
        command += ['--pack' if directory else '--main-pack', base/'BigBikeServer.pck']
    print('SERVER', 'PCK' if args.server_engine else 'Linux executable', manifest['build'])
    return command


class Server:
    def __init__(self, folder, udp):
        self.path = Path(folder)
        self.path.mkdir()
        self.log = self.path/'server.log'
        command = server_command(False) + ['--log-file', self.log]
        self.p = subprocess.Popen(command, cwd=self.path, stdout=subprocess.DEVNULL,
                                  env=dict(os.environ, BB_SERVER_DIR=str(self.path), BB_SERVER_PORT=str(udp)))

    def health(self, **expected):
        deadline = time.monotonic() + 10
        state = None
        while time.monotonic() < deadline and self.p.poll() is None:
            try:
                state = json.loads((self.path/'health.json').read_text())
            except (OSError, ValueError):
                time.sleep(.03)
                continue
            if (state['alive'] and state['pid'] == self.p.pid and time.time()-state['updated'] < 2
                    and all(state[k] == v for k,v in expected.items())):
                return state
            time.sleep(.05)
        raise AssertionError((expected, state, self.log.read_text()[-900:]))

    def close(self):
        (self.path/'stop').touch()
        try:
            self.p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.wait()
        log = self.log.read_text(encoding='utf-8',errors='replace')
        if self.p.returncode or 'ERROR:' in log or 'above the MTU' in log or 'BB_SERVER stopped' not in log:
            print(log[-1800:])
            return False
        return not json.loads((self.path/'health.json').read_text())['alive']


def dedicated(server, a, b, spare):
    for index, client in enumerate((a,b)):
        client.send('join 127.0.0.1')
        client.wait(state=2,slot=index,paired=bool(index),authority=False)
    spare.send('join 127.0.0.1')
    spare.wait(state=0,notice='房间已满')
    for index, client in enumerate((a,b)):
        client.wait(state=2,paired=True)
        client.send(f'seat {2-index}')
    for client in (a,b):
        client.wait(role=[2,1])
        client.send('ready')
    for client in (a,b):
        client.wait(state=4, min_tick=1, authority=False)
    server.health(players=2,bikes=1,state=4)
    a.send('call 0')
    for client in (a,b):
        state = client.wait(min_tick=60)
        assert state['calls'][0]['kind'] == 1, state
    b.send('call 3')
    a.wait(calls=[dict(state['calls'][0],ack=True),{}])
    for attempt, client in enumerate((a,b),1):
        other = b if client is a else a
        client.send('drop')
        client.wait(state=0)
        frozen = other.wait(paused=True,paired=False,attempt=attempt)
        server.health(players=1,bikes=1,paused=True)
        spare.send('join 127.0.0.1')
        spare.wait(state=0,notice='房间已满')
        client.send('retry')
        restored = client.wait(paused=True,paired=True,role=[2,1],slot=attempt-1)
        assert frozen['experience'] == restored['experience']
        for p in (a,b):
            p.send('ready')
        for p in (a,b):
            p.wait(state=4,attempt=attempt+1,role=[2,1],authority=False)
    for p in (a,b):
        p.send('drive')
    for p in (a,b):
        state = p.wait(timeout=30,attempt=3,cp=1)
        assert min(state['valid']) > 0, state
        p.send('reset')
    for p in (a,b):
        p.wait(attempt=4,cp=1,reason='reset',authority=False)
    print('PASS dedicated two remote seats, third rejected, signal, both rejoined, CP01 joint reset')
    if args.finish:
        ends = [p.wait(timeout=300,attempt=4,done=True,settled=1,cp=6) for p in (a,b)]
        assert ends[0]['team'] == ends[1]['team'] and ends[0]['experience'] == ends[1]['experience']
        archive_pair(a,b,ends[0]['run_id'])
        verify_review(a,b,ends[0]['experience'])
        if args.campaign:
            continue_course(a,b,4,[2,1])
            return
        rematch(a,b,5,[2,1])
        print('PASS dedicated full ride and replay', ends[0]['experience'])


def private_rooms(root):
    work = Path(root)/'directory'
    with socket.socket() as listener:
        listener.bind(('127.0.0.1',0))
        endpoint = listener.getsockname()[1]
    for key in ('BB_ROOM_HOST','BB_ROOM_CA'):
        os.environ.pop(key, None)  # QA never contacts the configured field service.
    os.environ['BB_DIRECTORY_PORT'] = str(endpoint)
    command = server_command(True) + ['--runtime',work,'--port',str(endpoint),
                                      '--ttl','600' if args.finish else '16']
    if args.secure:
        cert, key = Path(root)/'localhost.crt', Path(root)/'localhost.key'
        subprocess.run(['openssl','req','-x509','-newkey','rsa:2048','-nodes','-days','1',
                        '-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost',
                        '-keyout',key,'-out',cert],check=True,stderr=subprocess.DEVNULL)
        os.environ['BB_ROOM_CA'] = str(cert)
        os.environ['BB_ROOM_HOST'] = 'localhost'
        first = 28400 if endpoint not in range(28400,28416) else 28500
        command += ['--cert',cert,'--key',key,'--room-ports',str(first),str(first+15)]
    directory = subprocess.Popen(command, stdout=subprocess.PIPE, text=True)
    clients = []
    codes = []
    try:
        assert directory.stdout.readline().startswith('BB_DIRECTORY ready')
        if args.secure:
            import ssl
            context = ssl.create_default_context(cafile=str(cert))
            try:
                with socket.create_connection(('127.0.0.1',endpoint),timeout=3) as raw:
                    with context.wrap_socket(raw,server_hostname='wrong.invalid'):
                        raise AssertionError('accepted incorrect localhost identity')
            except ssl.SSLCertVerificationError:
                print('PASS rejected incorrect directory hostname')
        for name in ('one','two','third','fourth','spare'):
            clients.append(Client(root,name))
        a,b,c,d,spare = clients
        spare.send('bad')
        spare.send('private')
        spare.wait(state=0, notice='版本、赛道或配置不一致')
        spare.send('private xyz')
        spare.wait(state=0,notice='请输入 8 位房间码')
        spare.send('private 00000000')
        spare.wait(state=0,notice='房间码不存在或已过期')
        prior = set(work.glob('forest-*/health.json'))
        assert len(prior) == 1 and not json.loads(next(iter(prior)).read_text())['alive']
        for owner in (a,c):
            owner.send('click 创建私房')
        for owner in (a,c):
            owner.wait(timeout=15,state=2,slot=0,paired=False)
            codes.append((owner.path/'invite').read_text())
        assert codes[0] != codes[1]
        if args.secure:
            ports = {json.loads(path.read_text())['port'] for path in work.glob('forest-*/health.json')
                     if path not in prior}
            assert len(ports) == 2 and all(first <= port < first+16 for port in ports), ports
            print('PASS distinct fixed-range WSS ports')
        for code,peer in zip(codes,(b,d)):
            peer.send('private ' + code)
            peer.wait(state=2,slot=1,paired=True)
        spare.send('good')
        spare.send('private '+codes[0])
        spare.wait(state=0,notice='房间已满或保留原座位')
        for p,side in zip((a,b,c,d),[1,2,2,1]):
            p.send(f'seat {side}')
        for p in (a,b,c,d):
            p.wait(role=[1,2] if p in (a,b) else [2,1])
            p.send('ready')
        for p in (a,b,c,d):
            p.wait(state=4,attempt=1,authority=False)
        a.send('call 1')
        d.send('call 2')
        for p in (a,b,c,d):
            calls = p.wait(min_tick=65)['calls']
            assert [item.get('kind') for item in calls] == ([2,None] if p in (a,b) else [None,3]), calls
        for p in (a,b):
            p.send('drive')
        a.wait(min_tick=160)
        b.send('drop')
        b.wait(state=0)
        frozen = a.wait(paused=True,paired=False)
        assert min(frozen['valid']) > 0
        d.wait(state=4,paused=False,valid=[0,0],attempt=1)
        b.send('retry')
        b.wait(paused=True,paired=True,slot=1,role=[1,2],experience=frozen['experience'])
        for p in (a,b):
            p.send('ready')
        for p in (a,b):
            p.wait(state=4,attempt=2,paused=False,role=[1,2])
        print('PASS two private rooms: disjoint signals, inputs, pause, resume and slot assignment')
        if args.finish:
            for p in (a,b):
                p.send('drive')
            for p in (a,b):
                p.wait(timeout=35,attempt=2,cp=1)
                p.send('reset')
            for p in (a,b):
                p.wait(attempt=3,cp=1,reason='reset',authority=False)
            d.send('drop')
            d.wait(state=0)
            c.wait(paused=True,paired=False)
            c.wait(timeout=36,state=2,paired=False,paused=False)
            d.send('retry')
            d.wait(state=0,notice='原座位已失效，请重新加入并选腿')
            d.send('private '+codes[1])
            d.wait(state=2,slot=1,paired=True)
            print('PASS expired reservation rejected, fresh invitation accepted')
            ends = [p.wait(timeout=300,attempt=3,done=True,settled=1,cp=6) for p in (a,b)]
            assert ends[0]['team'] == ends[1]['team'] and ends[0]['experience'] == ends[1]['experience']
            verify_review(a,b,ends[0]['experience'])
            archive_pair(a,b,ends[0]['run_id'])
            print('PASS private full ride after rejoin',ends[0]['experience'])
            if args.campaign:
                continue_course(a,b,3,[1,2])
            return
        # Both seats remain connected after the invitation expires.
        time.sleep(16)
        for p in (a,b,c,d):
            p.wait(state=4,paired=True)
        spare.send('private '+codes[1])
        spare.wait(state=0,notice='房间码不存在或已过期')
        for p in (a,b,c,d):
            p.send('leave')
            p.wait(state=0)
        # Both disconnected riders retain their reservations for 30 seconds.
        started = time.monotonic()
        deadline = started+38
        held = False
        while time.monotonic() < deadline:
            health = [json.loads(path.read_text()) for path in work.glob('forest-*/health.json')
                      if path not in prior]
            if len(health) == 2 and all(r['paused'] and not r['players'] and r['alive'] for r in health):
                held = True
            if len(health) == 2 and all(not r['alive'] for r in health):
                assert held and time.monotonic() - started >= 29, 'lost original seat reservations'
                break
            time.sleep(.25)
        else:
            raise AssertionError('room was not retired')
        print('PASS expired invitations, running room survives, empty room retired')
    finally:
        results = [client.close() for client in clients]
        if work.is_dir():
            (work/'stop').touch()
        try:
            directory.wait(timeout=10)
        except subprocess.TimeoutExpired:
            directory.terminate()
            directory.wait()
        logs = directory.stdout.read()
        for path in Path(root).glob('**/*.log'):
            logs += path.read_text(encoding='utf-8',errors='replace')
        assert not any(code in logs for code in codes), 'logged a room code'
        assert directory.returncode == 0 and all(results) and 'ERROR:' not in logs, logs[-800:]


def compatibility(root):
    for index,(host_app,guest_app,route,error) in enumerate((
            (args.app,args.previous_app,'forest','版本不匹配'),
            (args.previous_app,args.app,'forest','版本不匹配'),
            (args.app,args.app,'mist','配置不一致'),
            (args.app,args.app,'forest',''))):
        clients = []
        try:
            host = Client(root,f'host-{index}',route='forest',app=host_app)
            clients.append(host)
            guest = Client(root,f'guest-{index}',route=route,app=guest_app)
            clients.append(guest)
            host.send('host')
            host.wait(state=2)
            guest.send('join 127.0.0.1')
            if error:
                notice = guest.wait(state=0)['notice']
                assert error in notice, notice
                host.wait(state=2,guest=0,authority=False)
                print('PASS incompatible pair',index,notice)
            else:
                guest.wait(state=2)
                for i,client in enumerate(clients,1):
                    client.send(f'seat {i}')
                for client in clients:
                    client.wait(role=[1,2])
                    client.send('ready')
                for client in clients:
                    client.wait(state=4,course='forest_bridge',min_tick=3)
                print('PASS matching exports')
        finally:
            assert all([client.close() for client in clients])


def restart_pair(root):
    players = []
    protected = ('progress.json','practice-v1.json','keyboard.cfg','presentation.cfg')
    def launch():
        for name in ('first','second'):
            players.append(Client(root,name,restart=True))
    def stop():
        results = [p.close() for p in players]
        players.clear()
        assert all(results)
    def connect(host,guest):
        host.send('host')
        host.wait(state=2)
        guest.send('join 127.0.0.1')
        guest.wait(state=2)
        for leg,p in enumerate((host,guest),1):
            p.send(f'seat {leg}')
        for p in players:
            p.wait(role=[1,2])
    def progress(p):
        return json.loads((p.path/'coop-v1.json').read_text())
    def confirm(host,guest):
        host.send('continue 1')
        guest.wait(continue_votes=[True,False])
        guest.send('ready')
        guest.wait(flags=[False,False],state=2)
        host.send('continue 0')
        guest.wait(continue_votes=[False,False])
        for p in players:
            p.send('continue 1')
        for p in players:
            p.wait(continue_votes=[True,True])
            p.send('ready')
    for name in ('first','second'):
        path = Path(root)/name
        path.mkdir()
        for file in protected:
            (path/file).write_text('{"cp":6,"finished":true,"owner":"'+name+'"}' if file.endswith('.json')
                                   else '[test]\nname="'+name+'"\n')
    try:
        launch()
        a,b = players
        connect(a,b)
        for p in players:
            p.wait(proposal={},progress_revision=0)
            p.send('ready')
        for p in players:
            p.wait(state=4,min_tick=2)
        a.send('finish_course')
        for p in players:
            p.wait(done=True,progress_revision=1,settled=1)
            data = progress(p)
            assert data['version']==1 and data['levels']['forest_bridge']['done']
        a.send('finish_again')
        b.wait(settled=1,progress_revision=1)
        stop()
        print('PASS fresh, legacy summary untouched, one unlock after duplicate finish')
        launch()
        a,b = players
        connect(b,a)
        for p in players:
            s = p.wait(progress_revision=1)
            assert s['proposal']['id']=='mist_ridge' and s['proposal']['cp']==0, s
        confirm(b,a)
        for p in players:
            p.wait(state=4,course='mist_ridge',cp=0,attempt=1)
            p.send('drive')
        for p in players:
            p.wait(timeout=30,cp=1,progress_revision=2)
            p.send('coast')
        # Kill only this test's own two processes after the checkpoint writes.
        for p in players:
            p.p.kill()
            p.p.wait(timeout=5)
        players.clear()
        print('PASS swapped host, explicit refusal and agreement, ridge CP01 persisted')
        (Path(root)/'first'/'coop-v1.json').write_text('{',encoding='utf-8')
        launch()
        a,b = players
        connect(a,b)
        # The host recovered the previous snapshot. The guest offers the farther checkpoint.
        expected = progress(b)['levels']['mist_ridge']
        for p in players:
            s = p.wait(progress_revision=1 if p is a else 2,proposal=expected)
            assert s['proposal']['path']==['lookout','scree'],s
            assert ('备份' in s['progress_notice']) == (p is a)
        print('PASS crash recovery, host backup revision 1, guest revision 2, common proposal',expected)
        confirm(a,b)
        for p in players:
            s = p.wait(state=4,course='mist_ridge',cp=1,resumed=1,min_tick=1)
            assert s['experience'][0]<90 and s['branch']==['lookout','scree'] and not s['team']
        b.send('drop')
        b.wait(state=0)
        frozen = a.wait(paused=True,cp=1,resumed=1)
        b.send('retry')
        b.wait(paused=True,cp=1,resumed=1,branch=frozen['branch'],experience=frozen['experience'])
        for p in players:
            p.send('ready')
        for p in players:
            p.wait(state=4,cp=1,attempt=2,resumed=1)
            p.send('drive')
        for p in players:
            p.wait(timeout=60,done=True,settled=1,cp=3,progress_revision=4 if p is a else 5)
            doc = progress(p)
            assert all(row['done'] for row in doc['levels'].values()), doc
            if p is a:
                assert any(copy.read_text()=='{' for copy in p.path.glob('coop-v1.json.replaced-*'))
            scores = json.loads((p.path/'course-results-v1.json').read_text())['records']
            assert len(scores)==1 and next(iter(scores.values()))['wins']==1, scores
            for file in protected:
                assert p.path.name in (p.path/file).read_text(),file
        print('PASS checkpoint continuation, no partial personal best, isolated settings and records',doc)
    finally:
        if players:
            stop()


with tempfile.TemporaryDirectory() as root:
    if args.soak_dir:
        from soak import run
        run(Client, args.soak_dir, args.soak_seconds or 1800)
        sys.exit(0)
    if args.upgrade_from:
        from upgrade_probe import run
        run(Client,root,args.upgrade_from,args.app)
        sys.exit(0)
    if args.previous_app:
        compatibility(root)
        sys.exit(0)
    if args.resume_only:
        restart_pair(root)
        sys.exit(0)
    if args.profile:
        from profile_rooms import profile
        profile(Path(root), Server, Client)
        sys.exit(0)
    if args.rooms:
        private_rooms(root)
        if args.pair_dir:
            check_observations()
        sys.exit(0)
    clients = []
    server = Server(Path(root)/'server', port) if args.dedicated else None
    try:
        if server:
            server.health(players=0,bikes=0,port=port)
        for name in (['one','two'] if args.foundation_only or args.bench_dir else ['one','two','wrong']):
            clients.append(Client(root,name))
        if server:
            dedicated(server, *clients)
        else:
            suite(*clients)
    except Exception:
        if server:
            print(server.log.read_text(encoding='utf-8',errors='replace')[-1300:])
        for client in clients:
            print((client.path/'godot.log').read_text(encoding='utf-8',errors='replace')[-1300:])
        raise
    finally:
        results = [client.close() for client in clients]
        if server:
            results.append(server.close())
        if not all(results):
            raise RuntimeError('Native clients logged errors or failed to exit')
    if (not server or args.finish) and not args.experience_only and not args.signals_only and args.route in ('forest', 'forest-jump'):
        check_gate_pair(clients[0], clients[1])
    if args.bench_dir:
        from desktop_report import report
        report(args.bench_dir, args.route, args.bench_quality)
    if args.pair_dir:
        check_observations()
