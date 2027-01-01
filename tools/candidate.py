"""Validate a matched local Release tree against this checkout and inventory it. Never publish."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import zipfile

import build
import package_playtest

ROOT = Path(__file__).resolve().parents[1]
TARGETS = {'macos':('macOS',('BigBike.app',)),
           'windows':('Windows Desktop',('BigBike.exe','BigBike.pck')),
           'linux':('Linux Server',('BigBikeServer.x86_64','BigBikeServer.pck','room_service.py'))}


def digest(file):
    h = hashlib.sha256()
    for block in iter(lambda:file.read(1024*1024),b''):
        h.update(block)
    return h.hexdigest()


def checksum(path):
    with path.open('rb') as f:
        return digest(f)


def source(version):
    # Reconstruct build.py's staging tree, including its temporary build ID.
    src = ROOT/'native'
    h = hashlib.sha256()
    assets = {}
    for entry in sorted(src.rglob('*'),key=lambda p:p.as_posix()):
        rel = entry.relative_to(src)
        if not entry.is_file() or any(part in ('.godot','.DS_Store') or part.endswith('.log') for part in rel.parts):
            continue
        data = entry.read_bytes()
        if rel.as_posix()=='build_info.gd':
            data = data.replace(b'"dev"',json.dumps(version).encode())
        sha = hashlib.sha256(data)
        h.update(rel.as_posix().encode()+b'\0')
        h.update(sha.digest())
        if entry.suffix in ('.wav','.svg','.gdshader','.tres','.json','.tscn'):
            assets[rel.as_posix()] = sha.hexdigest()
    return h.hexdigest(),assets


def inventory(folder):
    version = package_playtest.validate(folder)
    if version != (ROOT/'tools/desktop-version.txt').read_text().strip():
        raise ValueError('desktop-version.txt differs')
    src_hash,assets = source(version)
    info = (ROOT/'native/build_info.gd').read_text()
    protocol = int(re.search(r'const PROTOCOL := (\d+)',info)[1])
    payloads = {}
    for target,(name,required) in TARGETS.items():
        base = folder/target
        spec = json.loads((base/'manifest.json').read_text(encoding='utf-8'))
        expected = dict(build=version,engine=build.ENGINE,mode='Release',protocol=protocol,
                        target=name,source_sha256=src_hash,files=list(required))
        if spec != expected:
            raise ValueError(f'{target} manifest differs from frozen source or target')
        for rel in required:
            item = base/rel
            for path in sorted(item.rglob('*')) if item.is_dir() else [item]:
                if path.is_symlink():
                    raise ValueError('unexpected symlink in release payload')
                if path.is_file():
                    payloads[path.relative_to(folder).as_posix()] = checksum(path)
                elif not path.is_dir():
                    raise ValueError(f'missing {rel}')
    for path in ('macos/BigBike.app/Contents/MacOS/BigBike',
                 'macos/BigBike.app/Contents/Resources/BigBike.pck'):
        if path not in payloads:
            raise ValueError('incomplete macOS app')
    if payloads['linux/room_service.py'] != checksum(ROOT/'tools/room_service.py'):
        raise ValueError('room service differs')
    exe,templates = build.locate()
    hashes = {}
    for template in ('macos.zip','windows_release_x86_64.exe','linux_release.x86_64'):
        file = templates/template
        if file.exists():
            hashes[template] = checksum(file)
        else:
            with zipfile.ZipFile(ROOT/'.tools/templates.tpz') as archive, archive.open('templates/'+template) as f:
                hashes[template] = digest(f)
    return dict(build=version,source_sha256=src_hash,protocol=protocol,engine=build.ENGINE,
                engine_binary_sha256=checksum(exe),templates=hashes,payloads=payloads,assets=assets)


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release',type=Path)
    parser.add_argument('output',type=Path)
    args = parser.parse_args()
    report = inventory(args.release)
    with args.output.open('x',encoding='utf-8') as stream:
        json.dump(report,stream,indent=2,sort_keys=True)
    print('PASS',report['build'],report['source_sha256'],len(report['assets']),'assets')
