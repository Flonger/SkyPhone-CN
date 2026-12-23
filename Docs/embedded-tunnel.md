<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Embed the connection in your app

Updated for SkyPhone CN from the upstream cell-use SDK guide. These instructions apply to a **separate host app** that embeds a packet tunnel. The [public SkyPhone CN build](setup.md) uses an external VPN. Starting an embedded tunnel can interrupt an existing VPN connection.

## Add the package and extension

Add the root Swift package from your checkout and select the `CellUseTunnel`
product for both your iOS app and a **Network Extension / Packet Tunnel** target. The tunnel component targets
iOS 17+; the current phone-control runtime targets iOS 27.

1. Give the extension an identifier below your app's identifier, for example
   `com.example.myagent.tunnel` for `com.example.myagent`.
2. Add the files in [Templates/EmbeddedTunnel](../Templates/EmbeddedTunnel) to
   your project. `PacketTunnelProvider.swift` and `Info.plist` belong to the
   extension target. The principal-class entry must remain
   `$(PRODUCT_MODULE_NAME).PacketTunnelProvider`.
3. Enable **Network Extensions → Packet Tunnel** for the app and extension.
   Merge the supplied `Host.entitlements` and `Tunnel.entitlements` into their
   respective entitlement files and preserve your existing entitlements.
4. Select the same Apple Developer Program team for both targets, with matching
   provisioning profiles authorized for the capability.
5. Embed the extension in the host's **Embed App Extensions** build phase.
   This tunnel passes configuration through the VPN profile. Keyboard sharing has separate [App Group requirements](setup.md#enable-chinese-keyboard-sharing).

The host uses `NETunnelProviderManager` for the custom packet tunnel; it does not
require the separate Personal VPN entitlement used for built-in IKEv2/IPsec.
See Apple's [Network Extension configuration](https://developer.apple.com/documentation/xcode/configuring-network-extensions/).

## Start from your host app

For tunnel startup through to a ready agent session, use
[CellUseConnection](connection.md). It reuses saved pairings and provides setup
states for your app's UI. The controller below is the lower-level tunnel API.

Retain a controller for the lifetime of your connection:

```swift
import CellUseTunnel

// On MainActor, e.g. as a property of your host coordinator:
let tunnel = CellUseTunnelController(
    providerBundleIdentifier: "com.example.myagent.tunnel"
)

// From an explicit user Connect action:
try await tunnel.connect()
// Now pair/open the native runtime through 10.7.0.1, using port 49152
// for the initial developer-service endpoint in the tested configuration.

// On explicit user Disconnect (close the native session first):
tunnel.disconnect()
```

iOS asks the user to approve the VPN configuration. `connect()` reloads the saved
profile, starts its provider, and waits up to 15 seconds for the connected state
after profile setup. It touches only the matching provider's profile. Use one
controller for that identifier and read its `status` when updating your UI.
Concurrent `connect()` calls on the same controller are rejected.

Tunnel readiness and developer-service readiness are separate: after connection,
perform the native route check, authenticated pairing and session creation shown
in [runtime integration](runtime-integration.md). Keep Developer Mode and
developer-service preparation in your onboarding. The extension supplies routing;
the host supplies the agent and its OS background-task lifecycle.

## Routing

Defaults match the tested external-tunnel setup:

| Setting | Address |
| --- | --- |
| Tunnel interface | `10.7.1.1/32` |
| Developer-service peer | `10.7.0.1/32` |

Only traffic for that peer is included. The provider reflects IPv4 TCP/UDP
packets between the configured addresses on the same phone, preserving transport
checksums and payloads. It sets no DNS servers, IPv6 route or remote VPN server.
Malformed packets and packets for other addresses are discarded.

To use different addresses, pass two distinct private IPv4 addresses without
subnet suffixes. Stop the connection before changing them:

```swift
let configuration = try TunnelConfiguration(
    interfaceAddress: "10.7.1.1", deviceAddress: "10.7.0.1"
)
try await tunnel.connect(configuration: configuration, displayName: "My Agent")
```

## Build the host example

The [EmbeddedTunnelHost example](../Examples/EmbeddedTunnelHost) demonstrates the
complete app/extension packaging independently of the native control dependency.
On a Mac with Xcode and XcodeGen, run these commands in the source checkout.

```sh
bash Scripts/build-embedded-tunnel.sh
open Examples/EmbeddedTunnelHost/EmbeddedTunnelHost.xcodeproj
```

Set `CELL_USE_BUNDLE_ID` to your app's identifier and select a team with packet-tunnel support
for both targets. The extension identifier follows the host automatically. Build
and run on a physical iPhone, approve the VPN prompt and check **Connect**.
The example exposes the tunnel. Add `CellUseRuntime` and your agent for phone control. Verify the connection, pairing and input on your test device and check that your original network configuration is restored when you finish.
