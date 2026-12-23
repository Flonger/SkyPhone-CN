<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Third-party components

Modified for [SkyPhone CN](https://github.com/yzc090718-eng/SkyPhone-CN) to document the public build and its personal-use artwork preparation step.

This independent community fork is based on [anandx/skydive-ios at 6470130](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254). The upstream [NOTICE](NOTICE) credits **Raynan Wuyep and cell-use contributors, copyright 2026**. Its [Apache License, Version 2.0](LICENSE) and the following dependency notices are retained. This fork has no official affiliation with the upstream project, OpenAI, Apple or the other platforms mentioned here.

## Device Hub and native dependencies

cell-use uses Device Hub iOS, copyright its contributors, under its [MIT license](Licenses/DeviceHub-MIT.txt). The [pinned source revision](https://github.com/JaviSoto/device-hub-ios/tree/1fcdfb0a6799b62f05625d0cbb359bec57256b94) identifies the version used by the build.

The dependency is fetched at an immutable revision. Its unmodified LICENSE,
Licenses directory, and transitive notices are preserved in that checkout; the
app bundles that license as DeviceHub-MIT.txt and its Licenses directory. A copy
of the pinned upstream license is also in this repository's Licenses directory.
Device Hub includes a patched
MIT-licensed idevice library, copyright Jackson Coxson and contributors.

`Patches/idevice-cryptex.patch` adapts the Cryptex1, RemoteXPC and TSS code
from [idevice 49e9584](https://github.com/jkcoxson/idevice/tree/49e95846aede47a819177fcd51fcfbf92f1087a1)
under the same MIT license. SkyPhone uses HTTPS for Apple personalization.
The optional setup flow fetches the [27C47 assets](https://github.com/doronz88/DeveloperDiskImage/tree/69c05aa371c3b85178bd293eea030a4bfb40b847/PersonalizedImages/Xcode_iOS_DDI_Cryptex)
at runtime. No Apple disk image is bundled.

The TLS trust anchors from [webpki-roots 1.0.12](https://crates.io/crates/webpki-roots/1.0.12)
are distributed under [CDLA-Permissive-2.0](Licenses/webpki-roots-CDLA.txt).

The checksum-pinned `Patches/devicehub-media-diagnostics.patch` adapts the Swift, C and Rust transport code for decoder diagnostics and selection, PNG capture, authenticated input and worker cleanup. The native PNG session includes tap, swipe, keyboard and release-all handling. `Scripts/bootstrap.py` checks the patch and source hashes. `Scripts/generate-probe-patch.py` uses `Patches/png-input-loop.rs` as a source fragment. Historical “Phone Probe” comments refer to the cell-use development prototype.

No StikPair or StikDebug source is incorporated. Their documentation informed
the feasibility investigation. There is no claimed affiliation with Apple or
the upstream projects.

The Apache-2.0 license for the original code does not replace dependency licenses.

## SkyPhone iOS client

The client adds the [WebRTC Swift package](https://github.com/stasel/WebRTC)
pinned in project.yml. Its upstream third-party notices apply.

The upstream project credited its Skydive icon, mark and visual references to Skydive as bundled with the ChatGPT macOS app. The [upstream notices](https://github.com/anandx/skydive-ios/blob/6470130451b2d5246e930a66ccf7bd1a53e8a254/THIRD_PARTY_NOTICES.md) apply to those visuals. This fork links to the original icon and retains upstream rendering code. The artwork files are excluded from this source tree. Personal builds obtain them separately from the pinned upstream commit and check each SHA-256 digest. Keep these assets and the resulting IPA for personal use. The repository's code license does not grant rights to third-party artwork or trademarks.

## Mixpanel

SkyPhone uses the [Mixpanel Swift SDK](https://github.com/mixpanel/mixpanel-swift)
and [MixpanelSwiftCommon](https://github.com/mixpanel/mixpanel-swift-common),
copyright Mixpanel, Inc., under the Apache License 2.0 bundled as `LICENSE`.
MixpanelSwiftCommon includes code from `json-logic-swift` under the MIT License.

```
MIT License

Copyright (c) 2019 Advantage FSE

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
