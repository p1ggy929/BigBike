"""Check the packaged Mac launcher and anonymous timing consent in a fresh directory."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import os
import zipfile


def launch(folder, consent):
    data = folder/'PlaytestData'
    log = data/'local.log'
    before = log.stat().st_mtime_ns if log.exists() else -1
    # Read only after normal exit. Release builds may buffer log lines for the entire run.
    subprocess.run([folder/'Start.command'],cwd=folder,input=consent+'\n',text=True,
                   env=dict(os.environ,BB_PLAYTEST_SMOKE='1'),check=True,timeout=45)
    contents = log.read_text(encoding='utf-8',errors='replace')
    assert log.stat().st_mtime_ns != before and 'BIGBIKE scene ready' in contents, contents[-600:]
    assert 'ERROR:' not in contents, contents[-600:]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('package',type=Path,help='Local output of tools/package_playtest.py')
    parser.add_argument('destination',type=Path,help='New QA directory')
    args = parser.parse_args()
    windows, = args.package.glob('*-windows-playtest.zip')
    mac, = args.package.glob('*-macos-playtest.zip')
    for path in (windows,mac):
        with zipfile.ZipFile(path) as archive:
            assert not any('PlaytestData' in name or name.endswith(('.log','.cfg','.key')) for name in archive.namelist())
            if path == windows:
                assert {Path(name).name for name in archive.namelist()} == {
                    'Start.cmd','BigBike.exe','BigBike.pck','试玩说明.txt','manifest.json'}
    if sys.platform!='darwin':
        print('Static structure passed. Mac startup untested.')
        return
    dest = args.destination.resolve()
    dest.mkdir(parents=True)
    subprocess.run(['ditto','-x','-k',mac,dest],check=True)
    folder = dest/mac.stem
    data = folder/'PlaytestData'
    assert not data.exists()
    launch(folder,'')
    assert data.is_dir() and not list(data.glob('timing-*.json'))
    launch(folder,'Y')
    timing = data/'timing-1.json'
    saved = timing.read_bytes()
    doc = json.loads(saved)
    assert set(doc)=={'platform','build','elapsed_ms'} and set(doc['elapsed_ms'])=={'home'}
    launch(folder,'N')
    assert timing.read_bytes()==saved and len(list(data.glob('timing-*.json')))==1
    print('PASS packaged Mac menu, no timing by default, opt-in and opt-out',doc)


if __name__ == '__main__':
    main()
