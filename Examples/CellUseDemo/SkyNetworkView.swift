// Local modification: a user-initiated device check, plus a separate,
// credential-free HTTPS check. Neither check starts screen or audio capture.
import SwiftUI
import Foundation

enum SkyVoiceResult: Equatable {
    case idle, starting, microphone, handshake, transport, refused(Int)
    case interrupted, dropped, screen, connected, flowing, audioStopped, other
    var detail: String {
        switch self {
        case .idle: skyText("No session yet. Start a session on the home screen.", "本次打开 App 后还未尝试。请从首页开始会话。")
        case .starting: skyText("Starting…", "正在启动…")
        case .microphone: skyText("Check microphone permission, then run Test microphone.", "请检查麦克风权限，再到设置里测试麦克风。")
        case .handshake: skyText("The session request failed. Check the current network and ChatGPT access.", "未能建立会话。请检查当前网络和 ChatGPT 使用权限。")
        case .transport: skyText("The service answered, but WebRTC did not connect. Check UDP support on the active network and node.", "服务器已响应，但实时通道没连上。请检查当前网络和节点是否支持 UDP。")
        case .refused(let code): skyText("The service returned HTTP \(code). Check account access or service availability.", "服务返回 HTTP \(code)。请检查账号权限或服务可用性。")
        case .interrupted: skyText("Stay in SkyPhone until Listening appears.", "连接时应用被切到后台。请留在 SkyPhone，等到显示「正在聆听」。")
        case .dropped: skyText("The live channel closed after connecting.", "实时通道建立后断开了。")
        case .screen: skyText("Screen sharing stopped. Check phone control.", "屏幕传输中断，请测试手机控制。")
        case .connected: skyText("Connected. Audio not confirmed.", "实时通道已连接，尚未确认音频。")
        case .flowing: skyText("Audio started in the last session.", "上次会话已开始发送音频。")
        case .audioStopped: skyText("Audio stopped after connecting. Test the microphone before retrying.", "连接后音频流已停止。请先测试麦克风，再重新开始。")
        case .other: skyText("Check the last run under Usage & history.", "请在「用量与历史记录」查看最近一次会话。")
        }
    }
    @MainActor static func failure(_ trace: SessionConnection, connected: Bool) -> Self {
        if let code = trace.httpStatus, code >= 400 { return .refused(code) }
        switch trace.stage {
        case .microphonePermission, .audioSession: return .microphone
        case .audioStream: return connected ? .audioStopped : .microphone
        case .videoStream: return .screen
        case .authentication, .realtimeRequest, .sessionAnswer: return .handshake
        case .remoteDescription: return .other
        case .channelOpen: return connected ? .dropped : .transport
        default: return .other
        }
    }
}

private enum SkyProbeState: Equatable {
    case waiting, checking, passed, failed(String)
    var name: String {
        switch self {
        case .waiting: skyText("Not tested", "未检测")
        case .checking: skyText("Checking…", "检测中…")
        case .passed: skyText("Passed", "已通过")
        case .failed: skyText("Check needed", "需检查")
        }
    }
}

struct SkyNetworkView: View {
    let model: ProbeModel
    let live: GlideLive
    @Environment(\.scenePhase) private var phase
    @AppStorage("skyphone.autoRecover.v1") private var autoRecover = false
    @State private var route: SkyProbeState = .waiting
    @State private var website: SkyProbeState = .waiting
    @State private var task: Task<Void,Never>?
    @State private var confirmBuiltIn = false
    private var shared: Bool { model.localConnection.external }
    private var occupied: Bool {
        live.active || model.hasSession || model.closing || model.connecting || model.pairing || task != nil
    }

    var body: some View {
        Form {
            Section {
                choice(true, skyText("Keep my VPN", "沿用手机代理"),
                       skyText("Use one VPN for the local route and your existing internet connection.",
                               "保留原来的节点，用同一个 VPN 处理手机控制和上网。"))
                #if !SKY_EXTERNAL_ONLY
                choice(false, skyText("Built-in local VPN", "SkyPhone 内置 VPN"),
                       skyText("For networks that can reach ChatGPT without a proxy. This may disconnect another VPN.",
                               "适用于无需代理即可使用 ChatGPT 的网络。启动后可能断开其他 VPN。"))
                #endif
            } header: {
                Text(skyText("Phone control", "手机控制方式"))
            } footer: {
                if model.hasSession {
                    Text(skyText("To switch modes, first stop phone control from its More menu.",
                                 "如需切换，请先到「手机控制」右上角的更多菜单停止手机控制。"))
                }
            }
            .listRowBackground(SkyReadingSurface())
            if shared {
                Section {
                    Label(skyText("In Shadowrocket, go to Settings → Other and turn on Include Route 10.7.0.1/32.",
                                  "打开小火箭 → 设置 → 其它，开启「包含路由 10.7.0.1/32」。"),systemImage:"1.circle")
                    Label(skyText("Reconnect your usual node, keep Wi-Fi on and return here.",
                                  "重连原来的节点，保持 Wi‑Fi 开启，然后返回这里。"),systemImage:"2.circle")
                } header: { Text(skyText("One-time setup", "首次设置")) } footer: {
                    Text(skyText("If the switch is missing, check the installed version. No subscription URL, password or exported profile is needed.",
                                 "如找不到开关，请检查小火箭版本。无需填写订阅链接、密码或导出节点。"))
                }
                .listRowBackground(SkyReadingSurface())
            }
            Section {
                Toggle(isOn:$autoRecover) {
                    Label(skyText("Reconnect automatically", "断线后自动重连"),systemImage:"arrow.triangle.2.circlepath")
                }
                .disabled(live.active || task != nil)
                .accessibilityIdentifier("skyphone.autoRecover")
            } header: {
                Text(skyText("Voice connection", "语音连接"))
            } footer: {
                Text(skyText("Off by default. If a session you started loses its connection while SkyPhone is in front, it can retry a limited number of times. This resumes screen and microphone sharing with OpenAI. Previous context may be lost. Sharing won’t restart automatically after you pause, stop or switch apps.",
                             "默认关闭。你主动开始会话后，若 SkyPhone 在前台时断线，开启此项可限次重连。恢复后将继续向 OpenAI 共享屏幕和麦克风，可能丢失之前的对话内容。暂停、停止或切换到其他 App 后不会自动重新开启共享。"))
            }
            .listRowBackground(SkyReadingSurface())
            Section {
                if shared {
                    result(skyText("Local loopback", "本机回环"), route)
                }
                result(skyText("ChatGPT website", "ChatGPT 网站"),website)
                Button {
                    runChecks()
                } label: {
                    Label(skyText("Check connection", "检测连接"), systemImage:"network")
                        .font(.body.weight(.semibold)).frame(maxWidth:.infinity,minHeight:32)
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule)
                .disabled(occupied).accessibilityIdentifier("skyphone.checkConnection")
            } header: { Text(skyText("Connection checks", "连接检测")) } footer: {
                Text(skyText("Checks use no sign-in, screen or microphone data. A website response does not verify account access or live audio.",
                             "检测不使用登录凭据，不共享屏幕或声音。网站有响应不代表已取得账号权限或语音已经连通。"))
            }
            .listRowBackground(SkyReadingSurface())
            Section {
                Label(live.transportWarning ?? live.voiceResult.detail,systemImage:"waveform")
                    .fixedSize(horizontal:false,vertical:true).padding(.vertical,4)
            } header: { Text(skyText("Last voice attempt in this app session", "本次打开 App 后的最近一次语音连接")) }
            .listRowBackground(SkyReadingSurface())
        }
        .skyPanel()
        .navigationTitle(skyText("Network & VPN", "网络与 VPN"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { reset() }
        .onChange(of: phase) { _, next in if next == .background { reset() } }
        #if !SKY_EXTERNAL_ONLY
        .confirmationDialog(skyText("Use the built-in VPN?", "切换到内置 VPN？"),isPresented:$confirmBuiltIn,titleVisibility:.visible) {
            Button(skyText("Use built-in VPN", "使用内置 VPN"),role:.destructive) { change(false) }
            Button(skyText("Cancel", "取消"),role:.cancel) {}
        } message: {
            Text(skyText("The next phone connection may disconnect Shadowrocket. SkyPhone does not provide an internet proxy.",
                         "下次连接手机时可能会断开小火箭。内置 VPN 只用于手机控制，不提供上网代理。"))
        }
        #endif
    }

    private func choice(_ external: Bool, _ name: String, _ detail: String) -> some View {
        Button {
            #if !SKY_EXTERNAL_ONLY
            if external { change(true) } else { confirmBuiltIn = true }
            #endif
        } label: {
            HStack(alignment:.firstTextBaseline,spacing:12) {
                VStack(alignment:.leading,spacing:6) {
                    Text(name).foregroundStyle(.primary).font(.body.weight(.medium))
                    Text(detail).foregroundStyle(.secondary).font(.subheadline)
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:0)
                Image(systemName:shared == external ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(shared == external ? Color.accentColor : Color.secondary)
            }.contentShape(Rectangle()).padding(.vertical,7)
        }
        .buttonStyle(.plain).disabled(occupied || shared == external)
        .accessibilityAddTraits(shared == external ? .isSelected : [])
    }

    private func result(_ title:String, _ value:SkyProbeState) -> some View {
        VStack(alignment:.leading,spacing:4) {
            LabeledContent(title) {
                switch value {
                case .checking: ProgressView().accessibilityLabel(value.name)
                case .passed: Label(value.name,systemImage:"checkmark.circle.fill")
                case .failed: Label(value.name,systemImage:"exclamationmark.triangle")
                case .waiting: Text(value.name)
                }
            }
            if case .failed(let hint) = value { Text(hint).font(.footnote).foregroundStyle(.secondary) }
        }
    }
    private func reset() {
        task?.cancel()
        task = nil
        route = .waiting
        website = .waiting
    }

    #if !SKY_EXTERNAL_ONLY
    private func change(_ external: Bool) {
        guard !occupied else { return }
        reset()
        model.clearVPNWarning()
        model.localConnection.selectExternal(external)
    }
    #endif

    private func runChecks() {
        guard !occupied else { return }
        reset()
        task = Task { @MainActor in
            if shared {
                route = .checking
                do {
                    try await model.localConnection.checkShared()
                    guard !Task.isCancelled else { return }
                    route = .passed
                } catch {
                    guard !Task.isCancelled else { return }
                    route = .failed(((error as? SkyLinkFailure) ?? .unavailable).message)
                }
            }
            guard !Task.isCancelled else { return }
            website = .checking
            let response = await ChatGPTReachability.check()
            guard !Task.isCancelled else { return }
            switch response {
            case .reachable: website = .passed
            case .unknown, .unreachable:
                website = .failed(skyText("No HTTPS response. Check Wi-Fi and the active node.",
                                          "未收到 HTTPS 响应。请检查 Wi‑Fi 和当前节点。"))
            }
            task = nil
        }
    }
}
