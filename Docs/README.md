<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# SkyPhone CN documentation

Updated for the independent [SkyPhone CN fork](https://github.com/yzc090718-eng/SkyPhone-CN) from the upstream cell-use documentation. The app and its optional SDK examples use different build configurations.

## 使用指南

- [首次连接、配对与故障排查](SkyPhone-ZH.md)
- [构建无内置 VPN 的应用、签名和键盘自检](external-only-zh.md)
- [113 版语音口令、临时字幕与微信输入](SkyPhone-113-ZH.md)

## Build and use the app

- [Build, sign and pair an iPhone](setup.md)
- [Run a first session and try voice commands](demo.md)
- [Network, privacy and signing FAQ](faq.md)
- [Data flows and optional analytics](onboarding-analytics.md)
- [Build and distribution checklist](releasing.md)

## SDK reference

The following guides describe the upstream Swift packages retained for developers. The documented SkyPhone CN build uses an existing external VPN and leaves the packet-tunnel extension out of the app.

- [CellUse API](api.md)
- [Native iOS runtime](runtime-integration.md)
- [Connection lifecycle](connection.md)
- [Optional embedded tunnel for a separate host app](embedded-tunnel.md)

## Project

[Repository](https://github.com/yzc090718-eng/SkyPhone-CN) · [Changelog](../CHANGELOG.md) · [Contributing](../CONTRIBUTING.md) · [License](../LICENSE) · [Attribution](../NOTICE) · [Third-party notices](../THIRD_PARTY_NOTICES.md)
