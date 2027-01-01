"""Exercise old -> candidate -> old using only disposable paired profiles."""
from contextlib import contextmanager
import json
from pathlib import Path
import shutil


def files(root):
    return {f.relative_to(root):f.read_bytes() for f in root.rglob('*') if f.is_file()}


@contextmanager
def launched(client, folder, app):
    pair = []
    try:
        for name in ('left','right'):
            pair.append(client(folder,name,restart=True,route='forest',app=app))
        yield pair
    finally:
        results = [p.close() for p in pair]
        assert all(results), results


def start(host, guest, resume=False):
    host.send('host')
    host.wait(state=2)
    guest.send('join 127.0.0.1')
    guest.wait(state=2)
    for leg,p in enumerate((host,guest),1):
        p.send(f'seat {leg}')
    for p in (host,guest):
        state = p.wait(role=[1,2])
        if resume:
            assert state['proposal']['id']=='mist_ridge' and state['proposal']['cp']==0, state
            p.send('continue 1')
    for p in (host,guest):
        if resume:
            p.wait(continue_votes=[True,True])
        p.send('ready')
    for p in (host,guest):
        p.wait(state=4,course='mist_ridge' if resume else 'forest_bridge',cp=0,min_tick=2)


def run(client, root, old, current):
    root = Path(root)
    initial, backup, upgraded, restored = [root/name for name in ('old','backup','upgrade','restore')]
    protected = {}
    for name in ('left','right'):
        folder = initial/name
        folder.mkdir(parents=True)
        samples = {
            'practice-v1.json': json.dumps(dict(version=1,records={'prior-course/1/1/1':
                dict(first=321,best=234,last=269,wins=3)})),
            'keyboard.cfg': '[keys]\npedal=32\nbrake=83\ncrouch=87\nleft=65\nright=68\nreset=70\n',
            'presentation.cfg': '[display]\nquality=2\n[audio]\nride=0.35\nenvironment=0.6\nmute=true\n',
            'progress.json': '{"cp":4,"finished":true}'}
        for item,data in samples.items():
            (folder/item).write_bytes(data.encode())
            protected[Path(name)/item] = data.encode()
    with launched(client,initial,old) as (a,b):
        for p in (a,b):
            p.wait(progress_revision=0,proposal={})
        start(a,b)
        a.send('finish_course')
        for p in (a,b):
            p.wait(done=True,progress_revision=1,settled=1)
    # Snapshot only persisted files, never transport commands, log files or live locks.
    for name in ('left','right'):
        shutil.copytree(initial/name,backup/name,ignore=shutil.ignore_patterns(
            '*.cmd','state.*','*.log','*.lock','tmp'))
    original = files(backup)
    assert all(original[key]==value for key,value in protected.items())
    shutil.copytree(backup,upgraded)
    with launched(client,upgraded,current) as (a,b):
        for p in (a,b):
            p.wait(progress_revision=1)
        start(b,a,True)
        for p in (a,b):
            p.send('drive')
        for p in (a,b):
            p.wait(timeout=30,cp=1,progress_revision=2)
    after = files(upgraded)
    assert all(after[key]==value for key,value in protected.items())
    for name in ('left','right'):
        assert after[Path(name)/'coop-v1.json.bak']==original[Path(name)/'coop-v1.json']
    print('PASS upgraded pair, swapped host, CP01, backup bytes and personal settings')
    # An unknown future version must block writes even when a valid older backup exists.
    future = root/'future'
    shutil.copytree(backup,future)
    for name in ('left','right'):
        path = future/name/'coop-v1.json'
        path.rename(path.with_suffix('.json.bak'))
        path.write_bytes(b'{"version":2}')
    with launched(client,future,old) as pair:
        for p in pair:
            assert '不兼容' in p.wait(progress_revision=0,proposal={})['progress_notice']
            assert (p.path/'coop-v1.json').read_bytes()==b'{"version":2}'
    print('PASS old client protects future format')
    shutil.copytree(backup,restored)
    assert files(restored)==original==files(backup)
    with launched(client,restored,old) as (a,b):
        start(a,b,True)
        for p in (a,b):
            p.send('drive')
        for p in (a,b):
            p.wait(timeout=30,cp=1,progress_revision=2)
    assert files(backup)==original
    assert all((restored/k).read_bytes()==v for k,v in protected.items())
    print('PASS byte-identical restore, old clients rejoined and rode to CP01')
