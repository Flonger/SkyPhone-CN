#!/usr/bin/env python3
"""Offline release checks use synthetic ZIP entries and never install an app."""
from io import BytesIO
from pathlib import Path
import plistlib
import runpy
import struct
import unittest
import zipfile


root = Path(__file__).resolve().parents[1]
release = runpy.run_path(str(root / 'Scripts/verify-release.py'))
prefix = release['prefix']
public_id = release['public_id']


class PublicRelease(unittest.TestCase):
    def test_source_defaults(self):
        project = (root / 'Config/Project.xcconfig').read_text(encoding='utf-8')
        settings = dict(tuple(part.strip() for part in line.split('=', 1))
                        for line in project.splitlines() if '=' in line and not line.startswith('//'))
        self.assertIn('#include? "Local.xcconfig"', project)
        self.assertEqual(settings['PROBE_BUNDLE_ID'], public_id)
        self.assertEqual(settings['SKYPHONE_FEEDBACK_ENABLED'], 'NO')
        for key in ('PROBE_TEAM', 'SKYPHONE_FEEDBACK_HOST', 'SKYPHONE_REVIEW_CODE', 'SKYPHONE_MIXPANEL_TOKEN'):
            self.assertFalse(settings[key], key)
        swift = root / 'Examples/CellUseDemo'
        self.assertIn('https://github.com/yzc090718-eng/SkyPhone-CN/issues',
                      (swift / 'SendFeedback.swift').read_text(encoding='utf-8'))
        for page in ('GlideHome.swift', 'PhoneSetup.swift'):
            self.assertIn('SendFeedback.issuesURL', (swift / page).read_text(encoding='utf-8'))
        link = (root / 'Examples/SharedBrand/SkydiveAttributes.swift').read_text(encoding='utf-8')
        self.assertIn('skyphone-cn://read-reply', link)

    def check(self, *, app_changes=None, keyboard_changes=None, signed=False):
        data = BytesIO()
        with zipfile.ZipFile(data, 'w') as archive:
            for name, target, suffix in [('Info', 'CellUseDemo', ''),
                                         ('Activity', 'SkydiveActivity', '.activity'),
                                         ('Keyboard', 'SkyPhoneKeyboard', '.keyboard')]:
                folder = prefix + (f'PlugIns/{target}.appex/' if suffix else '')
                raw = (root / f'Config/{name}.plist').read_bytes()
                settings = {'PRODUCT_BUNDLE_IDENTIFIER': public_id + suffix,
                            'EXECUTABLE_NAME': target, 'SKYPHONE_FEEDBACK_ENABLED': 'NO',
                            'SKYPHONE_FEEDBACK_HOST': '', 'SKYPHONE_REVIEW_CODE': '', 'SKYPHONE_MIXPANEL_TOKEN': ''}
                for key, value in settings.items():
                    raw = raw.replace(f'$({key})'.encode(), value.encode())
                info = plistlib.loads(raw)
                if name == 'Info':
                    info.update(app_changes or {})
                if name == 'Keyboard':
                    info.update(keyboard_changes or {})
                archive.writestr(folder + 'Info.plist', plistlib.dumps(info))
                archive.writestr(folder + target, struct.pack('<II', 0xFEEDFACF, 0x0100000C))
            for name in ('LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md', 'DeviceHub-MIT.txt', 'Licenses/Example'):
                archive.writestr(prefix + name, b'fixture')
            archive.writestr(prefix + 'webpki-roots-CDLA.txt', (root / 'Licenses/webpki-roots-CDLA.txt').read_bytes())
            if signed:
                archive.writestr(prefix + 'embedded.mobileprovision', b'fixture')
        with zipfile.ZipFile(data) as archive:
            return release['verify'](archive)

    def test_public_package(self):
        self.assertEqual(self.check()['CFBundleIdentifier'], public_id)

    def test_reject_private_or_mismatched_package(self):
        for key, value in [('CFBundleIdentifier', 'org.example.private'),
                           ('BGTaskSchedulerPermittedIdentifiers', ['invalid']),
                           ('CFBundleURLTypes', []), ('SkyPhoneFeedbackEnabled', 'YES'),
                           ('SkyPhoneFeedbackHost', 'example.invalid'), ('SkyPhoneMixpanelToken', 'fixture'),
                           ('SkyPhoneReviewCode', 'fixture')]:
            with self.subTest(key=key), self.assertRaises(SystemExit):
                self.check(app_changes={key: value})
        with self.assertRaises(SystemExit):
            self.check(keyboard_changes={'CFBundleIdentifier': 'org.example.other.keyboard'})
        with self.assertRaises(SystemExit):
            self.check(signed=True)


if __name__ == '__main__':
    unittest.main()
