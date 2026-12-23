# SkyPhone CN · Build 113

本分支基于 [anandx/skydive-ios 的 6470130 版本](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254) 修改。相对于上游，本分支加入中英文界面、外部网络通道、连接恢复、本地普通话校验、中文键盘、实时活动与操作结果核验。此清单由公开版文件与固定上游快照逐一比对生成。

公开版不分发上游的第三方图标、标志、启动图与宣传图。保留文件路径以兼容工程引用。替代图案均由本仓库的 [生成脚本](Scripts/generate-brand.cjs) 独立绘制，图形网格也已重写。上游工作流改为手动构建，示例应用标识可由开发者自行替换。未包含个人签名、配对资料和本地构建历史。

## Modified or replaced files

- `CHANGELOG.md`
- `Config/Activity.plist`
- `Config/Info.plist`
- `Config/Local.xcconfig.example`
- `Config/Project.xcconfig`
- `Docs/README.md`
- `Docs/connection.md`
- `Docs/demo.md`
- `Docs/embedded-tunnel.md`
- `Docs/faq.md`
- `Docs/onboarding-analytics.md`
- `Docs/releasing.md`
- `Docs/runtime-integration.md`
- `Docs/setup.md`
- `Examples/CellUseDemo/AgentRunnerPanel.swift`
- `Examples/CellUseDemo/App.xcassets/AppIcon.appiconset/Skydive.png`
- `Examples/CellUseDemo/App.xcassets/LaunchBloom.imageset/bloom.png`
- `Examples/CellUseDemo/App.xcassets/LaunchSky.imageset/sky.png`
- `Examples/CellUseDemo/AudioHealth.swift`
- `Examples/CellUseDemo/GlideAccount.swift`
- `Examples/CellUseDemo/GlideDiagnostics.swift`
- `Examples/CellUseDemo/GlideHome.swift`
- `Examples/CellUseDemo/GlideLive.swift`
- `Examples/CellUseDemo/GlidePanel.swift`
- `Examples/CellUseDemo/MicrophoneCheck.swift`
- `Examples/CellUseDemo/PhoneProbeApp.swift`
- `Examples/CellUseDemo/PhoneSetup.swift`
- `Examples/CellUseDemo/ProbeModel.swift`
- `Examples/CellUseDemo/ProbeTargetControl.swift`
- `Examples/CellUseDemo/ReplyInbox.swift`
- `Examples/CellUseDemo/ReplyPipeline.swift`
- `Examples/CellUseDemo/ReviewerDemo.swift`
- `Examples/CellUseDemo/SendFeedback.swift`
- `Examples/CellUseDemo/SequencePanel.swift`
- `Examples/CellUseDemo/SessionActivity.swift`
- `Examples/CellUseDemo/SessionNotifications.swift`
- `Examples/CellUseDemo/SkydiveAudio.h`
- `Examples/CellUseDemo/SkydiveAudio.m`
- `Examples/CellUseDemo/SkydiveBridge.h`
- `Examples/CellUseDemo/SkydiveGlass.swift`
- `Examples/CellUseDemo/SkydiveHero.png`
- `Examples/CellUseDemo/SkydiveRenderer.swift`
- `Examples/CellUseDemo/TargetPicker.swift`
- `Examples/SharedBrand/Brand.xcassets/SkydiveIcon.imageset/Icon.png`
- `Examples/SharedBrand/Brand.xcassets/SkydiveMark.imageset/SkydiveMark.svg`
- `Examples/SharedBrand/SessionNote.swift`
- `Examples/SharedBrand/SkydiveAttributes.swift`
- `Examples/SharedBrand/SkydiveEmblem.swift`
- `Examples/SkydiveActivity/SkydiveWidget.swift`
- `NOTICE`
- `Patches/devicehub-media-diagnostics.patch`
- `Patches/png-input-loop.rs`
- `Patches/quick-launch.rs`
- `README.md`
- `Scripts/build-glide-pairing.sh`
- `Scripts/build-macos.sh`
- `Scripts/generate-probe-patch.py`
- `Scripts/package-unsigned.py`
- `Scripts/test-live.sh`
- `Scripts/test-renderer.sh`
- `Scripts/verify-release.py`
- `THIRD_PARTY_NOTICES.md`
- `Templates/EmbeddedTunnel/Info.plist`
- `dependencies.json`
- `project.yml`

## Added files

- `.github/ISSUE_TEMPLATE/service.yml`
- `.github/workflows/build.yml`
- `Config/Keyboard.plist`
- `Docs/SkyPhone-113-ZH.md`
- `Docs/SkyPhone-ZH.md`
- `Docs/external-only-zh.md`
- `Examples/CellUseDemo/KeyboardCheckView.swift`
- `Examples/CellUseDemo/SkyLanguage.swift`
- `Examples/CellUseDemo/SkyLoopCheck.c`
- `Examples/CellUseDemo/SkyLoopCheck.h`
- `Examples/CellUseDemo/SkyMessages.swift`
- `Examples/CellUseDemo/SkyNetworkView.swift`
- `Examples/CellUseDemo/SkyPhoneLink.swift`
- `Examples/CellUseDemo/WeChatRoute.swift`
- `Examples/CellUseDemo/WeChatSpeech.swift`
- `Examples/CellUseDemo/WeChatUtterance.swift`
- `Examples/CellUseDemo/WeChatVision.swift`
- `Examples/CellUseDemo/zh-Hans.lproj/AppShortcuts.strings`
- `Examples/CellUseDemo/zh-Hans.lproj/InfoPlist.strings`
- `Examples/CellUseDemo/zh-Hans.lproj/Localizable.strings`
- `Examples/KeyboardShared/KeyboardBridge.swift`
- `Examples/SkyPhoneKeyboard/KeyboardViewController.swift`
- `Scripts/generate-brand.cjs`
- `Scripts/prepare-external.py`
- `Scripts/test-local-loop.c`
- `Scripts/test-local-loop.py`
- `Scripts/test-public-release.py`
- `Scripts/test-skyphone.py`
- `Tests/HeartCheck.swift`
- `Tests/KeyboardCheck.swift`
- `Tests/TransportCheck.swift`
- `Tests/UtteranceCheck.swift`
- `Tests/WeChatRouteCheck.swift`
- `Tests/WeChatVisionCheck.swift`
