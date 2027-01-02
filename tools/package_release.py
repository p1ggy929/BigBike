"""Assemble internal candidates from a frozen export. No signing or publishing."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import stat
import struct
import subprocess
import tempfile
import zipfile

import build
import candidate

ROOT = candidate.ROOT
FIXTURES = ROOT/'docs/qa/fixtures/desktop'
MAC = 'BigBike.app/Contents/'
BIN = {'macos': MAC+'MacOS/BigBike', 'windows': 'BigBike.exe', 'linux': 'BigBikeServer.x86_64'}
PLATFORMS = {'macos': 'macOS-Universal2', 'windows': 'Windows-x86_64', 'linux': 'Linux-server-x86_64'}
META = ('manifest.json', 'inventory.json', 'README.txt', 'THIRD_PARTY.txt')
MAC_FILES = {MAC+n for n in ('Info.plist', 'MacOS/BigBike', 'PkgInfo', 'Resources/BigBike.pck',
                             'Resources/PrivacyInfo.xcprivacy', 'Resources/icon.icns',
                             '_CodeSignature/CodeResources')}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def encode(data):
    return (json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False)+'\n').encode()


def files(target):
    if target == 'macos':
        return MAC_FILES
    return set(candidate.TARGETS[target][1])


def check_binary(base, target, version):
    path = base/BIN[target]
    with path.open('rb') as stream:
        header = stream.read(4096)
    if target == 'windows':
        offset = struct.unpack_from('<I', header, 60)[0]
        require(header[:2] == b'MZ' and header[offset:offset+6] == b'PE\0\0\x64\x86', 'expected PE x64')
    elif target == 'linux':
        require(header[:6] == b'\x7fELF\x02\x01' and header[18:20] == b'\x3e\x00', 'expected ELF x64')
    else:
        magic, count = struct.unpack_from('>II', header)
        require(magic == 0xcafebabe and count == 2 and
                {struct.unpack_from('>I', header, i)[0] for i in (8, 28)} == {0x1000007, 0x100000c},
                'expected arm64 + x86_64 Mach-O')
        info = plistlib.loads((base/MAC/'Info.plist').read_bytes())
        require(info['CFBundleExecutable'] == path.name and
                info['CFBundleShortVersionString'] == version.split('-')[0], 'macOS bundle mismatch')
    if target != 'windows' and os.name != 'nt':
        require(os.access(path, os.X_OK), f'not executable: {path.name}')


def pack_files(path):
    """Read only the unencrypted Godot 4.5 v3 directory, never extract PCK entries."""
    entries = {}
    with path.open('rb') as stream:
        magic, fmt, major, minor, patch, flags, base, directory = struct.unpack('<4s5I2Q', stream.read(40))
        require((magic, fmt, major, minor, patch, flags) == (b'GDPC', 3, 4, 5, 1, 2), 'unsupported pack')
        stream.seek(directory)
        count, = struct.unpack('<I', stream.read(4))
        require(0 < count < 10000, 'unexpected resource count')
        for _ in range(count):
            length, = struct.unpack('<I', stream.read(4))
            require(0 < length <= 1024, 'bad pack path length')
            name = stream.read(length).rstrip(b'\0').decode()
            offset, size, _, flags = struct.unpack('<QQ16sI', stream.read(36))
            require(not flags and base+offset+size <= directory and name not in entries, 'invalid resource')
            require(not any(p in ('', '.', '..') for p in name.split('/')) and '\\' not in name,
                    'bad resource path')
            if name not in ('project.binary', '.godot/uid_cache.bin', '.godot/global_script_class_cache.cfg'):
                if name.startswith('.godot/imported/'):
                    valid = name.endswith(('.sample', '.ctex'))
                elif name.startswith('.godot/exported/'):
                    valid = name.endswith(('.scn', '.res'))
                else:
                    src = name.removesuffix('.remap').removesuffix('.import')
                    if src.endswith('.gdc'):
                        src = src[:-1]
                    valid = (not name.startswith('.') and src.endswith(('.gd', '.svg', '.wav', '.tscn',
                             '.tres', '.gdshader', '.json')) and (ROOT/'native'/src).is_file())
                require(valid, 'unexpected pack entry '+name)
            entries[name] = size
    require('project.binary' in entries and 'build_info.gdc' in entries, 'incomplete pack')
    return entries


def rollback_index(folder):
    data = json.loads((FIXTURES/'rollback.json').read_bytes())
    for name, sha in data['archives'].items():
        require(candidate.checksum(folder/name) == sha, 'rollback mismatch '+name)
    return data


def notices():
    exe, _ = build.locate()
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)/'licenses.txt'
        subprocess.run([exe, '--headless', '--path', ROOT/'native', '--script',
                        ROOT/'tools/notices.gd', '--', path], check=True, timeout=45)
        body = path.read_bytes()
        for label in (b'Godot Engine contributors', b'ENet', b'Jolt Physics', b'FreeType', b'OFL-1.1'):
            require(label in body, 'missing engine attribution')
        return body


def metadata(folder, target, report, licenses):
    version = report['build']
    checks = {}
    for rel in sorted(files(target)):
        src = folder/target/rel
        require(not src.is_symlink() and src.is_file(), 'unexpected payload '+rel)
        checks[rel] = report['payloads'][target+'/'+rel]
        if rel.endswith('.pck'):
            entries = pack_files(src)
            require(not any(name.startswith('tests/') for name in entries), 'test fixtures in pack')
    check_binary(folder/target, target, version)
    manifest = (folder/target/'manifest.json').read_bytes()
    inventory = dict(build=version, protocol=report['protocol'], platform=PLATFORMS[target],
                     source_sha256=report['source_sha256'], assets=report['assets'],
                     files=checks, pack_entries=entries)
    readme = f"""BigBike {version} / {PLATFORMS[target]} / 协议 {report['protocol']}
内部验证，未发布。Windows 未发行签名，Mac 仅本地临时签名，未公证。
更新内容包括手柄校准、骑行提示选项、静音退出修复、林间桥植被复用、专服停机和私房退房修复。
请在空目录完整解压。Windows 运行 BigBike.exe 并保留同目录 PCK。Mac 打开 BigBike.app。
如系统阻止启动，请停止并向测试负责人反馈。无需安装编辑器。
双方和房间服务必须使用同一构建。先备份完整用户数据，回退时用旧程序和升级前的备份。
Linux 专服仅供隔离测试，在独立运行目录设置 BB_SERVER_DIR 和 BB_SERVER_PORT，
执行 ./BigBikeServer.x86_64 --headless。目录服务使用 Python 3，先查看 room_service.py --help。
inventory.json 记录源码资源摘要和实际 PCK 条目。项目包含程序生成车模、音效和项目图形。
引擎与组件声明见 THIRD_PARTY.txt。项目资源对外分发许可仍待复核。
"""
    return {'manifest.json': manifest, 'inventory.json': encode(inventory),
            'README.txt': readme.encode(), 'THIRD_PARTY.txt': licenses}


def extract(archive, dest, target, report, extra):
    expected = {name: report['payloads'][target+'/'+name] for name in files(target)}
    dest.mkdir(parents=True)
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        require(len(names) == len(set(names)) and set(names) == set(expected) | set(META),
                'unexpected ZIP contents')
        for info in z.infolist():
            name = info.filename
            mode = info.external_attr >> 16
            require(stat.S_ISREG(mode) and bool(mode & 0o111) == (name == BIN[target]), 'bad ZIP mode')
            path = dest/name
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open('xb') as output:
                output.write(z.read(info))
            path.chmod(0o755 if name == BIN[target] else 0o644)
            if name in expected:
                require(candidate.checksum(path) == expected[name], 'changed payload '+name)
            else:
                require(path.read_bytes() == extra[name], 'changed metadata '+name)
    check_binary(dest, target, report['build'])


def archive_target(folder, target, report, licenses, output, dest):
    extra = metadata(folder, target, report, licenses)
    path = output/f"BigBike-{report['build']}-{PLATFORMS[target]}.zip"
    with zipfile.ZipFile(path, 'x') as z:
        for name in sorted(files(target) | set(extra)):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (stat.S_IFREG | (0o755 if name == BIN[target] else 0o644)) << 16
            data = extra[name] if name in extra else (folder/target/name).read_bytes()
            z.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=5)
    extract(path, dest, target, report, extra)
    return path


def package(folder, rollback, output, clean, freeze):
    report = candidate.inventory(folder)
    require(report == json.loads(freeze.read_bytes()), 'exports differ from frozen inventory')
    require(set(report['payloads']) == {t+'/'+n for t in BIN for n in files(t)}, 'unexpected app files')
    require(report['payloads']['windows/BigBike.pck'] == report['payloads']['macos/'+MAC+'Resources/BigBike.pck'],
            'desktop packs differ')
    index = dict(build=report['build'], protocol=report['protocol'], source_sha256=report['source_sha256'],
                 rollback=rollback_index(rollback), packages={}, published=False, notarized=False,
                 distribution_signed=False)
    licenses = notices()
    output.mkdir(parents=True)
    clean.mkdir(parents=True)
    for target, label in PLATFORMS.items():
        path = archive_target(folder, target, report, licenses, output, clean/target)
        index['packages'][path.name] = dict(bytes=path.stat().st_size, sha256=candidate.checksum(path))
        print('PASS', label, path.stat().st_size, flush=True)
    (output/'release.json').write_bytes(encode(index))
    (output/'SHA256SUMS').write_text(''.join(v['sha256']+'  '+k+'\n' for k, v in index['packages'].items()),
                                    encoding='ascii')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for key in ('release', 'rollback', 'output', 'clean', 'freeze'):
        parser.add_argument(key, type=Path)
    args = parser.parse_args()
    package(args.release, args.rollback, args.output, args.clean, args.freeze)
