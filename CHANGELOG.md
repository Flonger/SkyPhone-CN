<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Changelog

Modified for [SkyPhone CN](https://github.com/yzc090718-eng/SkyPhone-CN). Upstream credits and license terms are preserved in [NOTICE](NOTICE), [LICENSE](LICENSE) and [third-party notices](THIRD_PARTY_NOTICES.md).

## Fork: switchable vision model panel

- Replaced the demo-only OpenAI Vision panel with a vision-model decision layer backed by DeepSeek (`deepseek-flash`, chat completions with image input) or any OpenAI-compatible chat completions endpoint.
- The panel can switch provider, model, endpoint and JSON mode; only the DeepSeek preset sends `thinking: {"type": "disabled"}`.
- Screenshots are downscaled locally to JPEG (longest side 1600 px) before upload; keys stay in memory and are cleared when a run starts.
- The decision contract, safety rules and device transport are unchanged. The ChatGPT live-session code path is untouched.
- See [视觉模型面板](Docs/vision-models-zh.md).
- Added an experimental DeepSeek voice session: microphone recording → DeepSeek ASR → `deepseek-flash` (screen + text → one action or a spoken reply) → DeepSeek TTS, executed over the existing CellUse/DeviceHub phone control transport. No ChatGPT login or OpenAI endpoint is used.
- The home screen keeps “Connect ChatGPT / Start session” as the primary button and adds a secondary DeepSeek voice entry below it; the DeepSeek API key is saved in the local Keychain (WhenUnlockedThisDeviceOnly) and the entry starts a session directly when phone control is connected. The Settings entries remain.
- The DeepSeek session now drives the same home-screen session UI as the ChatGPT session: listening orb, phase titles, big reply text, Pause/Resume and Stop controls, the sharing footnote, and Live Activity / Dynamic Island updates through SessionActivity. The DeepSeek entry starts the session directly on the home screen; the sheet is only a transcript/key editor and closing it no longer stops the session.
- Microphone stays on for the whole DeepSeek session and supports barge-in: while ASR, vision decisions, actions or TTS run, sustained speech (stricter VAD threshold, `.voiceChat` echo cancellation) cancels the current turn, stops playback and turns the new utterance into the next request.
- See [DeepSeek 语音会话](Docs/deepseek-voice-zh.md).
- The DeepSeek voice session can now control the whole phone: added `home` and `open` (installed app by display name) actions, a keep-alive microphone recording that holds the audio background mode while DeepSeek and the phone-control loop work, and the home screen now keeps the device session alive while the DeepSeek voice session runs.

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
