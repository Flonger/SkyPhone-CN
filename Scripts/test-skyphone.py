#!/usr/bin/env python3
"""Offline source invariants. iOS integration still requires a signed device build."""
from pathlib import Path
import json
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT/'Examples/CellUseDemo'
def app(name):
    return (APP/(name+'.swift')).read_text(encoding='utf-8-sig')

class Changes(unittest.TestCase):
    def test_external_default(self):
        link=app('SkyPhoneLink')
        self.assertIn('!= "builtIn"',link)
        self.assertIn('if external { try await checkShared(); return }',link)
        self.assertIn('if !external { builtIn.disconnect() }',link)
        self.assertNotIn('startVPNTunnel',link)
        self.assertNotIn('saveToPreferences',link)
        self.assertIn('guard external, attempt == generation, Self.usesTunnel()',link)
    def test_external_only(self):
        # Only remove explicitly scoped alternative build branches.
        link=app('SkyPhoneLink')
        non_embedded=re.sub(r'#if !SKY_EXTERNAL_ONLY.*?#endif','',link,flags=re.S)
        non_embedded=re.sub(r'#if SKY_EXTERNAL_ONLY(.*?)#else.*?#endif',r'\1',non_embedded,flags=re.S)
        for term in ('NETunnelProviderManager','CellUseTunnelController','builtIn.connect','builtIn.disconnect'):
            self.assertNotIn(term,non_embedded)
        self.assertIn('external = true',non_embedded)
        self.assertIn('SkyLoopCheck()',non_embedded)
    def test_control_and_permissions(self):
        active=app('ProbeModel')
        self.assertIn('let localConnection = SkyPhoneLink(',active)
        self.assertIn('if localConnection.external {',active)
        self.assertIn('remoteTargetPolicy: .authenticatedDevices',active)
        self.assertIn('try await connectLocalVPN()',app('GlideReconnect'))
        self.assertIn('try await model.connectLocalVPN()',app('PhoneSetup'))
        self.assertIn('requestRecordPermission()',app('GlideLive'))
        self.assertIn('SkyLoopCheck.h',(APP/'SkydiveBridge.h').read_text())
    def test_language_and_pairing(self):
        language=app('SkyLanguage')
        for label in ('简体中文','跟随系统','English','zh-Hans'): self.assertIn(label,language)
        self.assertIn('SkyLanguagePicker(selection:$language)',app('GlideHome'))
        self.assertIn('Network & VPN',app('GlideHome'))
        pair=app('PhoneSetup')
        self.assertIn('请勿在此处输入配对码',pair)
        self.assertIn('仅当系统要求「配对码」',pair)
        self.assertNotIn('skyMessage(note.text)',app('GlideHome'))
        self.assertIn('Text(verbatim:note.text)', (ROOT/'Examples/SkydiveActivity/SkydiveWidget.swift').read_text(encoding='utf8'))
        self.assertIn('仅用于配对',app('ProbeModel'))
    def test_literal_maps(self):
        text=app('SkyMessages')
        pairs=re.findall(r'^\s*("(?:[^"\\]|\\.)*"):\s*("(?:[^"\\]|\\.)*")',text,re.M)
        self.assertGreater(len(pairs),225)
        self.assertEqual(len(pairs),len(set(k for k,v in pairs)))
        for k,v in pairs:
            self.assertTrue(json.loads(k).strip())
            self.assertTrue(json.loads(v).strip())
    def test_separate_checks(self):
        net=app('SkyNetworkView')
        self.assertIn('checkShared()',net)
        self.assertIn('ChatGPTReachability.check()',net)
        for text in ('startSession(','.restorePhone(','.startVPNTunnel(', 'requestRecordPermission('):
            self.assertNotIn(text,net)
        self.assertIn('case .channelOpen:',net)
        self.assertIn('voiceResult = .flowing',app('GlideLive'))
        self.assertIn('case .setupInterrupted: voiceResult = .interrupted',app('GlideLive'))
        self.assertNotIn('startVPNTunnel(',app('GlideLive'))
    def test_app_resources(self):
        for name in ['InfoPlist','AppShortcuts','Localizable']:
            content=(APP/'zh-Hans.lproj'/(name+'.strings')).read_text(encoding='utf8')
            for line in content.splitlines():
                if line.strip(): self.assertRegex(line,r'^"[^"]+" = "[^"]+";$')
        self.assertEqual((APP/'zh-Hans.lproj/AppShortcuts.strings').read_text(encoding='utf8').count('$'+'{applicationName}'),4)
if __name__=='__main__':
    unittest.main()

