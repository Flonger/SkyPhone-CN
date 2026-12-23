<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# SkyPhone CN FAQ

Updated for SkyPhone CN from the upstream cell-use FAQ. See [installation](setup.md) and [first session](demo.md).

## Is the app free?

The source is available under [Apache-2.0](../LICENSE), with [separate dependency notices](../THIRD_PARTY_NOTICES.md). Access to the online service, Apple developer capabilities, build runners and any VPN service remain subject to their own terms and availability. This community project has no official affiliation with those providers.

## Why does the native runtime require iOS 27?

The pinned DeviceHub transport and compiled native adapter target iOS 27. The portable `CellUse` and `CellUseTunnel` packages can declare a lower minimum because they do not provide the entire screenshot and input stack. Changing a deployment target alone cannot add the required services to an older system.

## Do I need a Mac connected while I use it?

The phone runs the control loop. The documented local build needs macOS and Xcode 27. A manual Actions build in your fork can produce an unsigned package. Installation and signing are separate steps. A trusted Mac with Xcode can also help with initial developer-mode setup.

## What happens to my existing VPN?

The [external build](setup.md#build-from-source) includes the Live Activity and Chinese keyboard extensions. Your existing VPN app manages the route. Phone control needs a working local loopback path. A successful web request does not test that path, and neither check guarantees a live WebRTC connection.

If phone control fails, check the local route, Local Network permission and saved pairing. For repeated voice connection failures, keep SkyPhone in the foreground while connecting and check WebRTC and UDP connectivity. Account access is checked separately.

## Why is the Chinese keyboard missing or disconnected?

The keyboard extension must survive signing and installation. Add it in Settings. If the keyboard appears but the self-test fails, verify that both the keyboard and main app have the exact [App Group associated with their final bundle identifiers](setup.md#enable-chinese-keyboard-sharing). Full Access is unnecessary. Third-party keyboards can be blocked by a host app or a protected field.

## Which features are local?

Shortcuts and caption summaries use on-device recognition when enabled. A live assistant session still shares the screen and microphone with OpenAI. See [data flows](onboarding-analytics.md) before using the app in a private setting.

## Can I build a different agent?

The [Swift API](api.md) accepts a `PhoneAgent` provider. Its implementation determines where inference runs. The [runtime guide](runtime-integration.md) covers the native adapter. For a separate app with its own tunnel and signing capabilities, see the [optional embedded tunnel](embedded-tunnel.md).
