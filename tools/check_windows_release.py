"""Exercise the Windows archive on a single-platform CI runner. No uploads."""
import argparse
import json
from pathlib import Path

import build
import candidate
import package_release as release


def check(folder, output):
    target = 'windows'
    base = folder/target
    spec = json.loads((base/'manifest.json').read_bytes())
    version = (candidate.ROOT/'tools/desktop-version.txt').read_text().strip()
    source, assets = candidate.source(version)
    release.require(spec['build'] == version and spec['engine'] == build.ENGINE
                    and spec['mode'] == 'Release' and spec['source_sha256'] == source
                    and spec['target'] == 'Windows Desktop'
                    and spec['files'] == list(candidate.TARGETS[target][1]), 'incorrect Windows manifest')
    hashes = {target+'/'+name: candidate.checksum(base/name) for name in release.files(target)}
    report = dict(build=version, source_sha256=source, protocol=spec['protocol'], assets=assets, payloads=hashes)
    output.mkdir(parents=True)
    archive = release.archive_target(folder, target, report, release.notices(), output, output/'clean')
    print('PASS Windows archive extracted', candidate.checksum(archive), flush=True)
    frozen = release.FIXTURES/(version+'.json')
    if not frozen.exists():
        print('No frozen candidate for this build')
        return
    expected = json.loads(frozen.read_bytes())
    if expected['source_sha256'] != source:
        print('New source revision, independent smoke only', source)
        return
    release.require(expected['protocol'] == spec['protocol'] and expected['assets'] == assets,
                    'different protocol or assets for the same source')
    for name, sha in hashes.items():
        release.require(sha == expected['payloads'][name], 'frozen Windows payload mismatch '+name)
    print('PASS Windows executable and PCK match frozen candidate', source)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    check(args.release, args.output)
