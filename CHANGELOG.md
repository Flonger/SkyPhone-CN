<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Changelog

Modified for [SkyPhone CN](https://github.com/yzc090718-eng/SkyPhone-CN). Upstream credits and license terms are preserved in [NOTICE](NOTICE), [LICENSE](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md).

## SkyPhone CN 0.32.0 · Build 113

This independent community edition builds on [anandx/skydive-ios 0.30.0, build 107](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254). The public source includes these changes from that baseline.

- Added Simplified Chinese, English and system language selection, with localized setup, diagnostics and session controls.
- Added a [build path without the embedded VPN extension](Docs/setup.md#build-from-source). Device control checks local loopback through the user's existing VPN. Optional reconnects are limited to eligible foreground sessions.
- Added optional on-device Mandarin commands, including distinct actions for interrupting work, pausing sharing and ending a session.
- Added short-lived caption summaries for Live Activities, with separate controls for captions and voice commands.
- Added a Chinese keyboard extension, manual draft insertion and optional WeChat voice actions with local checks. The keyboard requires a matching App Group and leaves Full Access off.
- Added offline checks for the local route, voice grammar, keyboard handoff and screen interpretation.
- Restored the upstream Skydive rendering code and icon reference. Personal builds verify the separately fetched artwork against pinned SHA-256 digests.

See [首次使用](Docs/SkyPhone-ZH.md), [113 使用指南](Docs/SkyPhone-113-ZH.md) and [English setup](Docs/setup.md).

## Upstream SDK history

The original cell-use developer previews introduced the Swift agent API, the native iPhone runtime, checksummed DeviceHub and idevice patches, and the optional `CellUseTunnel` package. The upstream integration examples remain available in the [SDK reference](Docs/README.md#sdk-reference).
