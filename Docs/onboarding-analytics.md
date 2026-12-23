<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Data flows and optional analytics

Updated for the public SkyPhone CN build from the upstream onboarding notes. Review the code and your build settings before distributing a customized app.

## What leaves the phone

- **Sign-in and live sessions.** Account and access checks contact the online service. Starting a live session shares microphone input and screen content with OpenAI. Screen content may include conversations, notifications, account data and keyboard text. Close private views before starting.
- **Developer services.** If preparation is needed, the app can fetch a pinned developer image and contact Apple to personalize it for the device. See [setup](setup.md#prepare-developer-services).
- **Your network provider.** The external build relies on the network and VPN selected on the phone. It provides no remote exit of its own.

## Local controls and storage

Short Mandarin commands, optional caption summaries and WeChat speech checks use on-device recognition. They share the existing microphone capture during a live session. Local evaluation adds no separate speech upload. The live session continues to share audio and the screen.

Dynamic Island and Lock Screen captions use a small set of fixed labels and common questions. Other speech receives a generic indicator. Captions are transient and distinct from saved assistant replies. Review reply history in the app and disable captions if someone else may see the screen.

The main app writes short-lived draft data to its App Group. The keyboard reads that data without Full Access. For a pending operation it compares the focused field with the original text locally. It does not send the field context back to the app. An interrupted session can leave text in the host app. Check the field before leaving the chat.

## Optional telemetry

The source includes the Mixpanel SDK and upstream event definitions for setup, connection and failure categories. The public build configuration leaves the analytics token empty and feedback disabled. Check `Config/Project.xcconfig`, your local overrides, and `Examples/CellUseDemo/SkyPhoneAnalytics.swift` when assessing a custom build. Dependency licenses appear in [third-party notices](../THIRD_PARTY_NOTICES.md).

A maintainer enabling telemetry should document the destination, event fields, retention and user controls for that build. Keep transcripts, message text, screenshots, pairing records, credentials and raw service responses out of public issue reports.
