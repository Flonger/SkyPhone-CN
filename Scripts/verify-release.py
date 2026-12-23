#!/usr/bin/env python3
# Modified by the SkyPhone CN project for the public 113 release.
"""Validate a public, unsigned SkyPhone CN IPA and write checksums/build metadata."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import zipfile

root = Path(__file__).resolve().parents[1]
prefix = 'Payload/CellUseDemo.app/'
public_id = 'org.example.skyphone.cn'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify(archive):
    if archive.testzip() is not None:
        raise SystemExit('Archive integrity check failed')
    names = archive.namelist()
    require(len(set(names)) == len(names), 'Duplicate archive entries')
    if any('_CodeSignature/' in n or n.endswith('embedded.mobileprovision') for n in names):
        raise SystemExit('Release requires the generic unsigned archive')
    info = plistlib.loads(archive.read(prefix + 'Info.plist'))
    source = plistlib.loads((root / 'Config/Info.plist').read_bytes())
    require(info.get('CFBundleIdentifier') == public_id, 'Release requires the public sample bundle ID')
    for key in ('CFBundleDisplayName', 'CFBundleShortVersionString', 'CFBundleVersion'):
        require(info.get(key) == source[key], f'App metadata mismatch: {key}')
    require(info.get('BGTaskSchedulerPermittedIdentifiers') == [public_id + '.probe.*'],
            'Unexpected background task identifiers')
    links = info.get('CFBundleURLTypes', [])
    require(len(links) == 1 and links[0].get('CFBundleURLName') == public_id + '.reply' and
            links[0].get('CFBundleURLSchemes') == ['skyphone-cn'], 'Unexpected reply URL scheme')
    require(info.get('SkyPhoneFeedbackEnabled') == 'NO' and
            not any(info.get(key) for key in ('SkyPhoneFeedbackHost', 'SkyPhoneReviewCode', 'SkyPhoneMixpanelToken')),
            'Remove private feedback, review and analytics configuration before release')

    def check_binary(folder, metadata, expected):
        require(metadata.get('CFBundleExecutable') == expected, 'Unexpected executable name')
        with archive.open(folder + expected) as binary:
            require(binary.read(8) == struct.pack('<II', 0xFEEDFACF, 0x0100000C), 'Expected arm64 Mach-O')

    check_binary(prefix, info, 'CellUseDemo')
    for target, suffix, point in [('SkydiveActivity', '.activity', 'com.apple.widgetkit-extension'),
                                  ('SkyPhoneKeyboard', '.keyboard', 'com.apple.keyboard-service')]:
        folder = prefix + 'PlugIns/' + target + '.appex/'
        require(folder + 'Info.plist' in names, f'Missing {target}')
        component = plistlib.loads(archive.read(folder + 'Info.plist'))
        require(component.get('CFBundleIdentifier') == public_id + suffix, f'Unexpected {target} bundle ID')
        for key in ('CFBundleVersion', 'CFBundleShortVersionString'):
            require(component.get(key) == info[key], f'{target} version mismatch')
        ext = component.get('NSExtension', {})
        require(ext.get('NSExtensionPointIdentifier') == point, f'Unexpected {target} extension point')
        if target == 'SkyPhoneKeyboard':
            require(ext.get('NSExtensionAttributes', {}).get('RequestsOpenAccess') is False,
                    'Keyboard must not request full access')
        check_binary(folder, component, target)

    for name in ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md', 'DeviceHub-MIT.txt']:
        require(archive.read(prefix + name), f'Missing attribution: {name}')
    require(archive.read(prefix + 'webpki-roots-CDLA.txt') == (root / 'Licenses/webpki-roots-CDLA.txt').read_bytes(),
            'Unexpected webpki-roots license')
    require(any(n.startswith(prefix + 'Licenses/') and not n.endswith('/') for n in names),
            'Missing transitive licenses')
    return info


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifact', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--version', help='Release label, defaults to the app version')
    parser.add_argument('--ci-run', required=True, help='URL of the successful build workflow')
    args = parser.parse_args()
    with zipfile.ZipFile(args.artifact) as archive:
        info = verify(archive)

    digest = hashlib.sha256(args.artifact.read_bytes()).hexdigest()
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    dependency = json.loads((root / 'dependencies.json').read_text())['deviceHub']
    metadata = {
        'package': 'SkyPhone-CN', 'version': args.version or info['CFBundleShortVersionString'],
        'sourceRevision': revision, 'ciRun': args.ci_run, 'artifact': args.artifact.name, 'sha256': digest,
        'appBuild': info['CFBundleVersion'], 'appVersion': info['CFBundleShortVersionString'],
        'minimumOSVersion': info['MinimumOSVersion'], 'architecture': 'arm64',
        'signing': 'unsigned', 'agentAPIVersion': 1,
        'deviceHubRevision': dependency['revision'],
        'nativePatchSHA256': dependency['probePatch']['sha256'],
    }
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / 'build-info.json').write_text(json.dumps(metadata, indent=2) + '\n', encoding='utf-8')
    metadata_digest = hashlib.sha256((args.output / 'build-info.json').read_bytes()).hexdigest()
    (args.output / 'SHA256SUMS').write_text(
        f'{digest}  {args.artifact.name}\n{metadata_digest}  build-info.json\n', encoding='utf-8')
    print(json.dumps(metadata, indent=2))


if __name__ == '__main__':
    main()
