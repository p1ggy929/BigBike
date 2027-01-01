"""Package isolated opt-in playtests from two matching desktop exports."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import stat
import zipfile

ASSETS = Path(__file__).with_name('playtest')
TARGETS = {'macos': ('BigBike.app',), 'windows': ('BigBike.exe','BigBike.pck')}


def validate(folder):
    manifests = {}
    for platform, required in TARGETS.items():
        root = folder/platform
        data = json.loads((root/'manifest.json').read_text(encoding='utf-8'))
        if data['mode'] != 'Release' or tuple(data['files']) != required:
            raise ValueError(f'unexpected {platform} Release layout')
        if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]{0,47}', data['build']):
            raise ValueError('bad build name')
        for name in required:
            if not (root/name).exists():
                raise FileNotFoundError(name)
        manifests[platform] = data
    for key in ('build','engine','protocol','source_sha256'):
        if len({data[key] for data in manifests.values()}) != 1:
            raise ValueError(f'different {key} in client manifests')
    return manifests['macos']['build']


def package(folder, out):
    build = validate(folder)
    out.mkdir(mode=0o700,parents=True)
    checks = []
    for platform, required in TARGETS.items():
        root = folder/platform
        name = f'BigBike-{build}-{platform}-playtest'
        path = out/(name+'.zip')
        launcher = 'Start.command' if platform=='macos' else 'Start.cmd'
        with zipfile.ZipFile(path,'x',zipfile.ZIP_DEFLATED,compresslevel=5) as archive:
            for item in (*required,'manifest.json'):
                src = root/item
                for file in sorted(src.rglob('*')) if src.is_dir() else [src]:
                    if file.is_symlink():
                        raise ValueError(f'Unexpected symlink in app: {file.name}')
                    if file.is_file() and file.name!='.DS_Store':
                        archive.write(file,name+'/'+file.relative_to(root).as_posix())
            archive.write(ASSETS/'试玩说明.txt',name+'/试玩说明.txt')
            code = (ASSETS/launcher).read_text(encoding='utf-8')
            if platform == 'windows':
                code = code.replace('\n','\r\n')
            info = zipfile.ZipInfo(name+'/'+launcher)
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | 0o755) << 16
            archive.writestr(info,code.encode('utf-8'))
        with zipfile.ZipFile(path) as archive:
            if archive.testzip() is not None:
                raise ValueError('archive failed CRC validation')
            if platform=='macos':
                for rel in (launcher,'BigBike.app/Contents/MacOS/BigBike'):
                    if not archive.getinfo(name+'/'+rel).external_attr >> 16 & stat.S_IXUSR:
                        raise ValueError(f'missing execute permission: {rel}')
        digest = hashlib.sha256()
        with path.open('rb') as stream:
            for block in iter(lambda: stream.read(1024*1024), b''):
                digest.update(block)
        checks.append(f'{digest.hexdigest()}  {path.name}\n')
        print('OK',path)
    (out/'SHA256SUMS').write_text(''.join(checks), encoding='ascii')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release',type=Path,help='Release directory from tools/build.sh VERSION Release both')
    parser.add_argument('output',type=Path,help='A new local directory')
    args = parser.parse_args()
    package(args.release,args.output)
