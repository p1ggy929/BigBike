"""Exercise directory restart, replacement and rollback using two real server builds."""
import argparse
from contextlib import contextmanager
from http.client import HTTPConnection
import json
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

SERVICE = Path(__file__).with_name('room_service.py').resolve()


@contextmanager
def launch(app, port, root, source, service):
    work = root/'runtime'
    command = [sys.executable, service, '--runtime',work,'--port',str(port),'--app',app]
    if source:
        command += ['--pack' if source.is_file() else '--project',source]
    process = subprocess.Popen(command, stdout=subprocess.PIPE, text=True)
    try:
        assert process.stdout.readline().startswith('BB_DIRECTORY ready')
        yield work
    finally:
        if work.exists():
            (work/'stop').touch()
        assert process.wait(timeout=10) == 0
        for path in work.glob('forest-*/health.json'):
            assert not json.loads(path.read_text())['alive']


def post(port, **payload):
    client = HTTPConnection('127.0.0.1',port,timeout=10)
    try:
        client.request('POST','/rooms',json.dumps(payload),{'Content-Type':'application/json'})
        response = client.getresponse()
        assert response.status == 200
        return json.loads(response.read())
    finally:
        client.close()


def released(folder):
    base = folder.resolve(strict=True)
    spec = json.loads((base/'manifest.json').read_bytes())
    assert spec['mode'] == 'Release' and spec['target'] == 'Linux Server', spec
    return base/'BigBikeServer.x86_64', None, base/'room_service.py', spec


def run(previous, current):
    with socket.socket() as sock:
        sock.bind(('127.0.0.1',0))
        port = sock.getsockname()[1]
    last_code = None
    versions = []
    for app, source, service, spec in (previous, current, previous):
        with tempfile.TemporaryDirectory() as folder:
            with launch(app,port,Path(folder),source,service) as runtime:
                if last_code:
                    assert post(port,action='join',code=last_code) == {'error':'EXPIRED'}
                assert post(port,action='create',build='obsolete') == {'error':'VERSION'}
                state = json.loads(next(runtime.glob('forest-*/health.json')).read_text())
                version = {k:state[k] for k in ('protocol','config','build')}
                if spec:
                    for key in ('protocol','build'):
                        assert version[key] == spec[key], (version, spec)
                versions.append(version['build'])
                reply = post(port,action='create',**version)
                last_code = reply['code']
                assert post(port,action='join',code=last_code,**dict(version,protocol=0)) == {'error':'VERSION'}
                assert post(port,action='join',code=last_code,**dict(version,config='other')) == {'error':'VERSION'}
                assert post(port,action='join',code='f'*600) == {'error':'INVALID'}
                for _ in range(25):
                    response = post(port,action='join',code='invalid')
                assert response == {'error':'BUSY'}
            logs = ''.join(p.read_text(errors='replace') for p in runtime.rglob('*.log'))
            assert 'ERROR:' not in logs and last_code not in logs and reply['grant'] not in logs
            try:
                post(port,action='join',code=last_code)
            except ConnectionRefusedError:
                pass
            else:
                raise AssertionError('directory still listening')
    assert versions[0] == versions[-1] and versions[0] != versions[1], versions
    print('PASS stop, invalidation, version, configuration, payload, quota, rollback', versions)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    for option in ('app','project','pack','release','rollback'):
        parser.add_argument('--'+option, type=Path)
    args = parser.parse_args()
    source = (args.app, args.project, args.pack)
    if all(source) and not args.release and not args.rollback:
        app, project, pack = (path.resolve(strict=True) for path in source)
        run((app, project, SERVICE, None), (app, pack, SERVICE, None))
    elif args.release and args.rollback and not any(source):
        run(released(args.rollback), released(args.release))
    else:
        parser.error('provide --app --project --pack or --rollback --release')
