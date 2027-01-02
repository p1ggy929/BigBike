"""Replay the native desktop fixtures with a fixed physics step on both desktops."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT', 'godot')


def run(folder, name, fps=60):
    log = folder / f'{name}{fps}.log'
    cmd = [GODOT, '--path', ROOT / 'native', '--log-file', log,
           '--fixed-fps', str(fps), '--quit-after', '80000', '--script', f'res://tests/{name}.gd']
    if name in ('desktop_input','desktop_options','level_catalog'):
        cmd += ['--', '--bb-field']
    if name == 'playtest_check':
        cmd += ['--','--bb-field','--bb-playtest']
    if name in ('rejoin','closing_peer'):
        cmd += ['--', '--bb-test']
    if name == 'rates' and os.environ.get('BB_DRAW') == '1':
        cmd += ['--disable-vsync', '--resolution', '480x270']
    else:
        cmd.insert(1, '--headless')
    qa = tempfile.mkdtemp(prefix=f'{name}{fps}-', dir=folder.resolve())
    result = subprocess.run(cmd, env=dict(os.environ, BB_QA_DIR=qa, BB_CSV=str(folder / 'contact.csv')),
                            stdout=subprocess.DEVNULL, timeout=120)
    data = log.read_text(encoding='utf-8', errors='replace')
    if result.returncode or 'ERROR:' in data or 'FAIL ' in data:
        raise RuntimeError(data[-2400:])
    markers = {
        'b_identity': 'PASS b_identity',
        'b_inputs': 'PASS b_inputs',
        'b_history': 'PASS b_history',
        'b_sync': 'PASS b_sync',
        'b_lifecycle': 'PASS b_lifecycle',
        'b_receiver': 'PASS b_receiver',
        'b_profile': 'PASS b_profile',
        'b_storage': 'PASS b_storage',
        'b_retention': 'PASS b_retention',
        'relay': 'relay checks finished',
        'closing_peer': 'PASS closing WebSocket excluded before disconnect callback',
        'woodland': 'PASS woodland',
        'playtest_check': 'PASS playtest milestones',
        'desktop_options': 'desktop options checks finished',
        'desktop_input': 'desktop input checks finished',
        'turn_guide': 'guide checks finished',
        'ride_config': 'ride config checks finished',
        'rejoin': 'rejoin checks finished',
        'guide_latency': 'latency checks finished',
        'trail_segments': 'trail segment checks finished',
        'trail_road': 'trail road checks finished',
        'branches': 'branch checks finished',
        'trail_ride': 'trail riding checks finished',
        'forest_bridge': 'forest bridge checks finished',
        'forest_obstacles': 'forest obstacle checks finished',
        'fork_balance': 'fork balance checks finished',
        'forest_environment': 'forest environment checks finished',
        'forest_gameplay': 'forest gameplay checks finished',
        'ride_experience': 'ride experience checks finished',
        'level_catalog': 'level catalog checks finished',
        'coop_progress': 'coop progress checks finished',
        'rider_asset': 'GLB meshes=34 materials=8 embedded=true',
        'rider_rig': 'RIDER samples=6819 ',
        'ride_presentation': 'ride presentation checks finished',
    }
    if name in markers and markers[name] not in data:
        raise RuntimeError(f'{name} replay did not reach its final check')
    if name in ('forest_environment', 'forest_gameplay', 'forest_bridge'):
        for line in data.splitlines():
            if line.startswith(('FOREST ART ', 'FOREST GAMEPLAY ', 'CHALLENGES ')):
                print(line)
    if name == 'forest_obstacles':
        for line in data.splitlines():
            if line.startswith(('FOREST CONFIG ', 'GATE ', 'CROSS ', 'RETRY ')):
                print(line)
    if name == 'guide_latency':
        rows = [json.loads(line[5:]) for line in data.splitlines() if line.startswith('HINT ')]
        assert len(rows) == 24 and all(r['ok'] and r['opposite'] == 0 for r in rows), rows
        print('Guide flips', sum(r['flips'] for r in rows), 'handoff', sum(r['handoff'] for r in rows),
              'worst P95', max(r['p95'] for r in rows))
    if name == 'network':
        rows = (folder / 'contact.csv').read_text().splitlines()
        assert len(rows)==61 and all(row.split(',')[9]=='0' for row in rows[1:])
        print('Network worst conditions', rows[-5], rows[-1])
    if name != 'rates':
        print('PASS', name)
        if name in ('turn', 'brake', 'recovery', 'comfort', 'clock_sync', 'transport', 'feedback', 'network', 'practice', 'ride_config'):
            print(data.strip())
    if name == 'b_history':
        traces = [json.loads(line[8:]) for line in data.splitlines() if line.startswith('B_TRACE ')]
        assert len(traces) == 1 and traces[0]['samples'] == 300 and traces[0]['events'], traces
        return traces[0]
    return [json.loads(line[5:]) for line in data.splitlines() if line.startswith('RATE ')]


def compare_history(folder):
    traces = [run(folder, 'b_history', fps) for fps in (30, 60, 144)]
    assert traces[0] == traces[1] == traces[2], traces
    print('PASS b_history 30/60/144 FPS', traces[0])


def compare(folder):
    results = {}
    for fps in (60, 30, 144):
        records = run(folder, 'rates', fps)
        assert len(records) == 8, records
        for row in records:
            key = row['grade'], row['leg'], fps
            assert key not in results
            results[key] = row
    print('grade,host_leg,fps,frames,meters,mean_rad_s,peak_rad_s,left,right,delta_m,delta_mean,delta_peak')
    for (grade, leg, fps), row in sorted(results.items()):
        ref = results[grade, 1, 60]
        values = [row[k] for k in ('meters', 'omega', 'peak')]
        errors = [row[k]-ref[k] for k in ('meters', 'omega', 'peak')]
        print(grade, leg, fps, row['frames'], *[round(x, 7) for x in values], *row['valid'],
              *[round(x, 8) for x in errors], sep=',')
        assert row['ticks'] == 600 and abs(row['frames'] - 10 * fps) <= 3, row
        assert row['held_ticks'] == 584, row
        assert row['valid'] == [9, 8] and row['meters'] > 0, row
        assert all(abs(x) <= limit for x, limit in zip(errors, (.01, .001, .01))), row


if __name__ == '__main__':
    # Windows CI redirects stdout to a pipe that can default to cp1252.
    sys.stdout.reconfigure(encoding='utf-8')
    with tempfile.TemporaryDirectory() as work:
        # course_modules instantiates the HUD. Export builds import only their staging copy.
        subprocess.run([GODOT, '--headless', '--path', ROOT / 'native', '--import',
                        '--log-file', Path(work) / 'import.log'], check=True, timeout=120)
        for test in ('bench', 'drive', 'replay', 'window', 'turn', 'brake', 'recovery',
                     'comfort', 'clock_sync', 'transport', 'feedback', 'network',
                     'course_modules', 'ride_config', 'rejoin', 'relay', 'b_identity', 'b_inputs', 'b_receiver', 'b_sync', 'b_profile', 'b_storage', 'b_retention', 'b_lifecycle', 'practice', 'practice_records',
                     'desktop_input', 'desktop_options', 'closing_peer', 'playtest_check', 'turn_guide', 'guide_latency', 'trail_segments', 'trail_road', 'branches', 'trail_ride', 'forest_bridge', 'forest_obstacles', 'fork_balance', 'forest_environment', 'forest_gameplay', 'ride_experience',
                     'level_catalog', 'coop_progress', 'woodland', 'rider_asset', 'rider_rig', 'ride_presentation'):
            run(Path(work), test)
        compare_history(Path(work))
        compare(Path(work))
