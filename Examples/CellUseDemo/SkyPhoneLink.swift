// Local modification: let an existing iOS VPN provide the local route.
// A failed check must never install, enable, stop or replace another VPN.
import Foundation
import Observation
@preconcurrency import NetworkExtension
import CellUseTunnel
import PhoneProbeCore

enum SkyLinkFailure: Error, Equatable, Sendable {
    case builtInActive, noRoute, noReflection, unavailable, changed

    var message: String {
        switch self {
        case .builtInActive:
            skyText("The built-in VPN is still active. Connect Shadowrocket to your usual node first, then retry.",
                    "内置 VPN 还在运行。请先用小火箭连上原来的节点，再回来重试。")
        case .noRoute:
            skyText("No VPN route to 10.7.0.1. Check Wi-Fi and enable Include Route 10.7.0.1/32 in Shadowrocket → Settings → Other. Reconnect and retry.",
                    "没有通往 10.7.0.1 的 VPN 路由。请连上 Wi‑Fi，在小火箭的「设置 → 其它」打开「包含路由 10.7.0.1/32」，重连原节点再试。")
        case .noReflection:
            skyText("The VPN did not return the local test connection. Check the 10.7.0.1/32 option, reconnect, and allow Local Network. A normal internet connection alone is insufficient.",
                    "VPN 未把测试连接送回本机。请检查小火箭的「包含路由 10.7.0.1/32」，重连原节点，并允许本地网络访问。能上网不代表能控制手机。")
        case .unavailable:
            skyText("Couldn’t verify the local route. Check Local Network permission and retry. Your VPN was left unchanged.",
                    "无法检查本机回环。请确认本地网络权限后重试。当前 VPN 未被更改。")
        case .changed:
            skyText("The network changed. Check your VPN again.", "网络已变化，请重新检查 VPN。")
        }
    }
}

@MainActor @Observable
final class SkyPhoneLink {
    static let key = "skyphone.localRoute.v1"
    private let bundleID: String
    #if !SKY_EXTERNAL_ONLY
    @ObservationIgnored private let builtIn: CellUseTunnelController
    #endif
    private(set) var external: Bool
    private(set) var lastFailure: SkyLinkFailure?
    private var verified = false
    private var generation: UInt64 = 0

    init(providerBundleIdentifier: String) {
        bundleID = providerBundleIdentifier
        #if SKY_EXTERNAL_ONLY
        external = true
        #else
        builtIn = CellUseTunnelController(providerBundleIdentifier:providerBundleIdentifier)
        // Fresh installs and unknown preferences never take over the device VPN.
        external = UserDefaults.standard.string(forKey: Self.key) != "builtIn"
        #endif
    }

    private static func usesTunnel() -> Bool {
        guard let route = try? ConnectionRoute(mode:.localVPN,peer:TunnelConfiguration.standard.deviceAddress)
        else { return false }
        return VPNRouteCheck.status(for:route) == .tunnel
    }
    var status: NEVPNStatus {
        #if !SKY_EXTERNAL_ONLY
        if !external { return builtIn.status }
        #endif
        return verified && Self.usesTunnel() ? .connected : .disconnected
    }

    #if !SKY_EXTERNAL_ONLY
    func selectExternal(_ newValue: Bool) {
        guard newValue != external else { return }
        // Changing this preference never starts or stops a system VPN.
        generation &+= 1
        verified = false
        lastFailure = nil
        external = newValue
        UserDefaults.standard.set(newValue ? "shared" : "builtIn", forKey:Self.key)
    }
    #endif

    // Only called by an explicit user action. Proof is a connection accepted
    // on our own utun interface. No ping to an internet service proves this.
    func checkShared() async throws {
        guard external else { throw SkyLinkFailure.changed }
        generation &+= 1
        let attempt = generation
        verified = false
        lastFailure = nil
        do {
            try Task.checkCancellation()
            #if !SKY_EXTERNAL_ONLY
            // On a cold launch, the manager object might not have been loaded.
            let profiles = try await NETunnelProviderManager.loadAllFromPreferences()
            if profiles.contains(where: { profile in
                let proto = profile.protocolConfiguration as? NETunnelProviderProtocol
                let status = profile.connection.status
                return proto?.providerBundleIdentifier == bundleID &&
                    status != .disconnected && status != .invalid
            }) { throw SkyLinkFailure.builtInActive }
            #endif
            try Task.checkCancellation()
            guard external, attempt == generation else { throw SkyLinkFailure.changed }
            guard Self.usesTunnel() else { throw SkyLinkFailure.noRoute }
            let result = await Task.detached(priority:.userInitiated) { SkyLoopCheck() }.value
            try Task.checkCancellation()
            guard external, attempt == generation, Self.usesTunnel() else { throw SkyLinkFailure.changed }
            switch result {
            case 0: verified = true
            case 1: throw SkyLinkFailure.noRoute
            case 2: throw SkyLinkFailure.noReflection
            default: throw SkyLinkFailure.unavailable
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let reason = error as? SkyLinkFailure ?? .unavailable
            if attempt == generation { lastFailure = reason }
            throw reason
        }
    }

    func connect(displayName: String) async throws {
        if external { try await checkShared(); return }
        #if SKY_EXTERNAL_ONLY
        throw SkyLinkFailure.changed
        #else
        lastFailure = nil
        try await builtIn.connect(displayName:displayName)
        #endif
    }

    func disconnect() {
        generation &+= 1
        verified = false
        lastFailure = nil
        #if !SKY_EXTERNAL_ONLY
        if !external { builtIn.disconnect() }
        #endif
    }

    func guidance(_ issue: DiscoveryIssue) -> String {
        if external && issue == .vpnDisconnected {
            return SkyLinkFailure.noRoute.message
        }
        return issue.guidance
    }
}
