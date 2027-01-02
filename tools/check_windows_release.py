"""Exercise the Windows archive on a single-platform CI runner. No uploads."""
import argparse
import json
from pathlib import Path
import sys

import build
import candidate
import package_release as release


def verify_frozen(report, expected, platform):
    """Keep the release freeze intact. Only a reviewed Windows re-export may differ."""
    for key in ('build', 'engine', 'source_sha256', 'protocol', 'assets'):
        release.require(report[key] == expected[key], 'frozen Windows mismatch '+key)
    exe, pack = 'windows/BigBike.exe', 'windows/BigBike.pck'
    actual, frozen = report['payloads'], expected['payloads']
    release.require(actual[exe] == frozen[exe], 'frozen Windows payload mismatch '+exe)
    if actual[pack] == frozen[pack]:
        return 'frozen candidate'

    # Godot rasterizes the two SVGs on the export host. This pin applies to
    # this exact source and candidate, never to arbitrary texture changes.
    pin = release.FIXTURES/(report['build']+'-windows-rebuild.json')
    if platform == 'win32' and pin.is_file():
        reviewed = json.loads(pin.read_bytes())
        release.require(reviewed['source_sha256'] == report['source_sha256']
                        and reviewed['candidate_pck_sha256'] == frozen[pack],
                        'Windows rebuild reference does not belong to this candidate')
        if actual[pack] == reviewed['windows_pck_sha256']:
            return 'reviewed Windows rebuild'
    raise ValueError(f"unrecognized Windows PCK for {platform}: got {actual[pack]}, "
                     f"frozen candidate {frozen[pack]}")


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
    report = dict(build=version, engine=build.ENGINE, source_sha256=source,
                  protocol=spec['protocol'], assets=assets, payloads=hashes)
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
    identity = verify_frozen(report, expected, sys.platform)
    print('PASS Windows executable and PCK match', identity, 'PCK SHA-256', hashes['windows/BigBike.pck'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('release', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    check(args.release, args.output)
