// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import UserNotifications
import SafariServices
import UniformTypeIdentifiers

private struct ApprovalPage: Identifiable {
    let url: URL
    let id = UUID()
}

private struct ApprovalBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url:url)
    }
    func updateUIViewController(_ controller:SFSafariViewController,context:Context) {}
}

private struct PresentedReply: Identifiable {
    let id = UUID()
    let text: String
}

// Content stays on a quiet sky background. Reserve glass for controls so that
// text, including session replies, never sits on stacked refracting layers.
struct SkyBackdrop: View {
    var home = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let dark = scheme == .dark
        let colors = dark
            ? [Color(red:0.08,green:0.18,blue:0.30), Color(red:0.04,green:0.10,blue:0.18), Color(red:0.07,green:0.12,blue:0.22)]
            : [Color(red:0.81,green:0.91,blue:1), Color(red:0.97,green:0.99,blue:1), Color(red:0.87,green:0.94,blue:1)]
        ZStack {
            if opaque || contrast == .increased {
                Color(uiColor:.systemGroupedBackground)
            } else {
                LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing)
                if home {
                    RadialGradient(colors:[Color.cyan.opacity(dark ? 0.18 : 0.14), .clear],
                                   center:UnitPoint(x:0.18,y:0.33),startRadius:0,endRadius:260)
                    RadialGradient(colors:[Color.indigo.opacity(dark ? 0.19 : 0.10), .clear],
                                   center:UnitPoint(x:0.9,y:0.90),startRadius:0,endRadius:230)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func skyPanel() -> some View {
        scrollContentBackground(.hidden)
            .background { SkyBackdrop() }
            .multilineTextAlignment(.leading)
            .environment(\.defaultMinListRowHeight, 50)
            .tint(Color(uiColor:.systemBlue))
    }
}

// Reuse a single adaptive surface for grouped reading rows. System separators
// and row hit areas remain intact when a control is focused or swiped.
struct SkyReadingSurface: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var body: some View {
        Color(uiColor:.secondarySystemGroupedBackground)
            .opacity(opaque || contrast == .increased ? 1 : 0.77)
    }
}

private struct HomeToolIcon: View {
    let symbol: String
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let icon = Image(systemName:symbol)
            .font(.system(size:19,weight:.medium))
            .frame(width:44,height:44)
            .contentShape(Circle())
        if opaque {
            icon.background(Color(uiColor:.secondarySystemGroupedBackground),in:Circle())
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.18),lineWidth:1) }
        } else if reduceMotion {
            icon.glassEffect(.regular,in:Circle())
        } else {
            icon.glassEffect(.regular.interactive(),in:Circle())
        }
    }
}

private struct HomeGlassStyle: ButtonStyle {
    enum Kind { case primary, playback, stop }
    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    private var foreground: Color {
        if scheme == .dark {
            return kind == .stop ? Color(red:1,green:0.69,blue:0.70) : .white
        }
        if kind == .stop { return Color(red:0.67,green:0.10,blue:0.16) }
        return Color(red:0.055,green:0.16,blue:0.32)
    }

    // The page fades to white at the bottom. Place soft color behind the
    // material so the system glass has something to refract at its edges.
    private var light: some View {
        Capsule()
            .fill(LinearGradient(colors:[
                Color(red:0.27,green:0.72,blue:1),
                Color(red:0.78,green:0.95,blue:1),
                Color(red:0.51,green:0.65,blue:1)
            ],startPoint:.topLeading,endPoint:.bottomTrailing))
            .opacity(scheme == .dark ? 0.14 : (kind == .primary ? 0.32 : 0.19))
            .blur(radius:14)
            .offset(y:4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let primary = kind == .primary
        let label = configuration.label
            .foregroundStyle(foreground)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal:false,vertical:true)
            .padding(.horizontal,primary ? 22 : 14)
            .padding(.vertical,primary ? 15 : 12)
            .frame(maxWidth:.infinity,minHeight:primary ? 58 : 52)
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.58)
        if reduceTransparency || contrast == .increased {
            label
                .background(Color(uiColor:.secondarySystemGroupedBackground),in:Capsule())
                .opacity(configuration.isPressed ? 0.75 : 1)
                .overlay {
                    Capsule().strokeBorder(foreground.opacity(contrast == .increased ? 0.65 : 0.25),lineWidth:1)
                        .allowsHitTesting(false)
                }
        } else if reduceMotion || !enabled {
            label
                .opacity(configuration.isPressed ? 0.70 : 1)
                .glassEffect(.regular,in:Capsule())
                .background { light }
        } else {
            label
                .glassEffect(.regular.interactive(),in:Capsule())
                .background { light }
        }
    }
}

private struct HomeHelp: View {
    @Environment(\.dismiss) private var dismiss
    let live: GlideLive

    private func tip(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Label {
                Text(title).font(.headline)
            } icon: {
                Image(systemName:icon).foregroundStyle(Color.accentColor)
            }
            Text(detail).font(.body).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
        }
        .padding(.vertical,6)
        .accessibilityElement(children:.combine)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    tip("iphone",skyText("Pair your iPhone", "配对 iPhone"),
                        skyText("Connect ChatGPT and follow the setup steps. When iOS asks for your passcode, enter your iPhone unlock passcode. Use the SkyPhone code only when asked for a pairing code.",
                                "连接 ChatGPT 后，按提示设置手机控制。系统询问 iPhone 密码时，请输入锁屏密码。只有看到“配对码”提示时才输入 SkyPhone 显示的数字。"))
                    tip("waveform",skyText("Start talking", "开始对话"),
                        skyText("Start a session to share your screen and microphone with OpenAI. Wait for Listening, then say something like “Open Notes.” Tap Stop to end sharing.",
                                "轻点“开始会话”后，屏幕和麦克风会共享给 OpenAI。等到显示“正在聆听”，试着说“打开备忘录”。轻点“停止”即可结束共享。"))
                    tip("keyboard",skyText("WeChat by voice", "语音发微信"),
                        skyText("Enable the keyboard and opt in to voice sending under WeChat & Keyboard Input. Speak the exact recipient and message in Mandarin. Ambiguous matches stop the request. Check the chat before repeating.",
                                "首次在“微信与键盘输入”添加键盘并打开“微信语音直发”。会话中说“帮我给张三发微信说晚上七点到”。说出完整备注名和原话。核对失败会停下，重复口令前请先看聊天记录。"))
                    tip("mic",skyText("Local voice commands", "本机快捷口令"),
                        skyText("Enable Local voice commands in Settings. Say 停一下 to interrupt an action while sharing continues. Say 暂停会话 to pause sharing or 停止会话 to end it.",
                                "在设置中开启“本机快捷口令”。说「停一下」只打断操作，仍会共享。说「暂停会话」可暂停共享，说「停止会话」可结束共享。"))
                    tip("arrow.clockwise",skyText("If there’s no response", "没有回应时"),
                        skyText("Check the microphone and network in Settings. If you’re still sharing, tap Reconnect to start a new session, then repeat your request.",
                                "在设置中检查麦克风和网络。如果仍在共享，可轻点“重新连接”开始新会话，再说一遍你的请求。"))
                }
                .listRowBackground(SkyReadingSurface())
            }
            .skyPanel()
            .navigationTitle(skyText("SkyPhone help", "SkyPhone 使用帮助"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(skyText("Done", "完成")) { dismiss() } }
            .safeAreaInset(edge:.bottom) {
                if live.active {
                    Button(skyText("Stop session", "停止会话"),role:.destructive) {
                        live.stop()
                        dismiss()
                    }.buttonStyle(HomeGlassStyle(kind:.stop)).frame(maxWidth:320).padding()
                }
            }
        }
    }
}

struct GlideHome: View {
    @AppStorage(SkyLanguage.key) private var language = SkyLanguage.system.rawValue
    @State private var model = ProbeModel()
    @State private var account = GlideAccount()
    @State private var live = GlideLive()
    @State private var deepSeekOpen = false
    private var deepSeekVoice: DeepSeekVoice { .shared }
    @AppStorage("glide.connectedOnce") private var returning = false
    @State private var reconnect: Task<Void,Never>?
    @State private var confirmReconnect = false
    private var canStart: Bool { returning || model.phoneReady }
    @State private var showAccessConfirmation = false
    @State private var login: Task<Void,Never>?
    @State private var settings = false
    @State private var help = false
    @State private var showNotifications = false
    @State private var returnedFromSession = false
    @AppStorage(SessionNotifications.preference) private var alwaysNotify = true
    @State private var setup = false
    @State private var finishingSetup = false
    @State private var authorize = false
    @State private var confirmAccountSwitch = false
    @State private var page: ApprovalPage?
    @State private var usingCode = false
    @State private var copied = false
    @AppStorage("skydive.shareConsent.v2") private var shortcutConsent = false
    @State private var share = false
    @State private var explainNotifications = false
    @State private var resumeAfterNotifications = false
    @State private var problem = ""
    @State private var expandedReply: PresentedReply?
    @State private var inbox = ReplyInbox.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var orbSize = 164.0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var ink: Color {
        if contrast == .increased { return .primary }
        return scheme == .dark ? Color(red:0.94,green:0.97,blue:1) : Color(red:0.07,green:0.14,blue:0.25)
    }
    private var detailInk: Color { ink.opacity(contrast == .increased ? 1 : 0.82) }
    private var blue: Color {
        scheme == .dark ? Color(red:0.53,green:0.81,blue:1) : Color(red:0.06,green:0.31,blue:0.72)
    }
    private var needsInitialCheck: Bool {
        account.needsInitialCheck(returning:returning)
    }

    private func checkAccess(_ source: SkyPhoneAnalytics.AccessSource) async {
        if let result = await account.checkAccess() {
            if source == .retry { live.clearSessionMessage() }
            SkyPhoneAnalytics.accessChecked(result,source:source)
        }
    }

    private func recheckDeniedAccess() async {
        guard let result = await account.recheckDeniedAccess() else { return }
        if result == .available { live.clearSessionMessage() }
        SkyPhoneAnalytics.denialRechecked(result)
    }

    private var showVPNWarning: Bool {
        !model.localConnection.external && model.possibleVPNConflict && !account.needsAccessDecision && account.signedIn && !account.skydiveAccessDenied &&
        !live.active && !account.busy && reconnect == nil && canStart && problem.isEmpty
    }

    private var accessConfirmation: some View {
        Label(skyText("Skydive access confirmed", "已确认 Skydive 使用权限"),systemImage:"checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(scheme == .dark ? Color.mint : Color(red:0.02,green:0.43,blue:0.24))
            .fixedSize(horizontal:false,vertical:true)
    }

    private var skipArrival: Bool {
        account.checkingAccess || account.availability != nil ||
        reduceMotion || textSize.isAccessibilitySize || showsReply || live.active ||
        reconnect != nil || settings || help || setup || share || authorize || SkydiveLaunch.shared.pending != nil
    }

    private var title: String {
        if deepSeekVoice.running { return deepSeekPhaseTitle }
        if live.recovering { return skyText("Restoring connection…", "正在恢复连接…") }
        if reconnect != nil { return skyText("Getting ready…", "正在准备…") }
        if live.connected {
            if let issue = live.issue { return skyMessage(issue.title) }
            if live.paused { return skyText("Paused", "已暂停") }
            if live.transportWarning != nil && live.note == nil {
                return skyText("Check connection", "请检查连接")
            }
            if live.quietInput { return skyText("No sound detected", "未检测到声音") }
            if let note = live.note {
                switch note.kind {
                case .reply: return skyText("Reply", "回复")
                case .done: return skyText("Done", "完成")
                case .help: return skyText("Needs help", "需要你协助")
                case .progress: return skyText("Working", "正在处理")
                }
            }
            return live.audioReady ? skyText("Listening", "正在聆听") : skyText("Connecting…", "正在连接…")
        }
        if live.active { return skyText("Connecting…", "正在连接…") }
        if account.busy { return account.code.isEmpty ? skyText("Connecting…", "正在连接…") : skyText("Approve on OpenAI", "请在 OpenAI 页面确认授权") }
        if !account.signedIn { return skyText("Talk to your iPhone", "用语音操控 iPhone") }
        if account.checkingAccess || needsInitialCheck { return skyText("Checking Skydive access…", "正在检查 Skydive 使用权限…") }
        if account.skydiveAccessDenied { return skyText("Session declined", "会话请求被拒绝") }
        if account.availability == .unavailable { return skyText("Skydive unavailable", "Skydive 暂不可用") }
        if account.needsAccessDecision { return skyText("Couldn’t verify access", "无法验证使用权限") }
        if showVPNWarning { return skyText("Check your connection", "请检查网络连接") }
        if canStart && !live.message.isEmpty && (live.voiceResult == .transport || live.voiceResult == .handshake || live.voiceResult == .interrupted || live.voiceResult == .microphone) {
            return skyText("Voice didn’t start", "语音未能启动")
        }
        return canStart ? skyText("Ready to dive?", "准备好了吗？") : skyText("Connect this iPhone", "连接这台 iPhone")
    }
    private var subtitle: String {
        if deepSeekVoice.running { return deepSeekSubtitle }
        if live.recovering {
            return skyText("Reconnecting will resume screen and microphone sharing with OpenAI. Tap Stop to cancel.",
                           "连接恢复后会继续向 OpenAI 共享屏幕和麦克风。轻点“停止”可取消恢复。")
        }
        if reconnect != nil { return skyText("Keep your iPhone upright while SkyPhone connects.", "SkyPhone 连接期间，请保持 iPhone 竖屏。") }
        if let issue = live.issue { return skyMessage(issue.hint) }
        if live.active {
            if !live.quietInput && !live.paused, let note = live.note {
                return note.draft == true ? skyText("Draft ready", "回复草稿已备好") : note.text
            }
            if let warning = live.transportWarning { return warning }
            return skyMessage(live.message)
        }
        if account.busy {
            if account.code.isEmpty { return skyText("Finish signing in with OpenAI.", "请在 OpenAI 页面完成登录。") }
            return copied ? skyText("Paste the code on OpenAI’s page and approve. Tap Done to return.", "在 OpenAI 页面粘贴验证码并授权，再轻点“完成”返回。") : skyText("Copy the code and open OpenAI in one tap.", "轻点下方按钮，复制验证码并打开 OpenAI 页面。")
        }
        if !account.signedIn { return skyText("Use your voice to navigate apps.", "说出指令，在不同 App 中完成操作。") }
        if account.checkingAccess || needsInitialCheck { return skyText("Your screen and microphone are off.", "当前未共享屏幕和麦克风。") }
        if account.skydiveAccessDenied {
            switch account.denialCheck {
            case .unavailable: return skyText("Skydive isn’t available for this account right now. Switch accounts or check again later.", "此账号暂时无法使用 Skydive。请切换账号或稍后再试。")
            case .unknown: return skyText("Couldn’t verify Skydive access. Check your connection and try again.", "无法验证 Skydive 使用权限。请检查网络连接后重试。")
            case .saveFailed: return skyText("Couldn’t save the access check. Unlock your iPhone and try again.", "无法保存权限检查结果。请解锁 iPhone 后重试。")
            default: return skyText("ChatGPT declined this session (HTTP 403). Check Skydive access again or switch accounts.", "ChatGPT 拒绝了会话请求（HTTP 403）。请重新检查 Skydive 权限或切换账号。")
            }
        }
        if account.availability == .unavailable {
            return skyText("Skydive isn’t available for this ChatGPT account right now. Switch accounts or check again later.", "此 ChatGPT 账号暂时无法使用 Skydive。请切换账号或稍后再试。")
        }
        if account.requiresAccessRecheck {
            return skyText("ChatGPT refused the session (HTTP 403). Try a network where ChatGPT works, then check access again.", "ChatGPT 拒绝了会话请求（HTTP 403）。请切换到可访问 ChatGPT 的网络，再检查权限。")
        }
        if account.needsAccessDecision {
            return skyText("Check your connection and try again. If you continue, SkyPhone will verify access when you start a session.", "请检查网络连接后重试。如果选择继续，SkyPhone 会在会话开始时验证使用权限。")
        }
        if showVPNWarning {
            return skyText("ChatGPT stopped responding when SkyPhone’s local VPN connected. It may have replaced another VPN. Try a network where ChatGPT works without one.", "SkyPhone 的本地 VPN 连接后，ChatGPT 停止响应。原有的 VPN 可能已断开。请尝试无需 VPN 即可访问 ChatGPT 的网络。")
        }
        return canStart ? skyText("Starting a session shares your microphone and entire screen, including visible notifications, with OpenAI.", "开始会话后，OpenAI 将收到麦克风音频和完整屏幕画面，包括屏幕上显示的通知。") : skyText("Set up screen sharing and touch control.", "设置屏幕共享和触控功能。")
    }
    private var showsReply: Bool {
        if deepSeekVoice.running, deepSeekVoice.phase == .speaking, deepSeekVoice.lastAssistant != nil { return true }
        return live.active && !live.recovering && live.note != nil && live.issue == nil && !live.quietInput && !live.paused
    }

    private var deepSeekPhaseTitle: String {
        if deepSeekVoice.paused { return skyText("Paused", "已暂停") }
        switch deepSeekVoice.phase {
        case .listening, .recording: return skyText("Listening", "正在聆听")
        case .transcribing: return skyText("Transcribing…", "正在识别语音…")
        case .thinking: return skyText("Thinking…", "正在看屏幕…")
        case .acting: return skyText("Working…", "正在操作手机…")
        case .speaking: return skyText("Speaking…", "正在朗读…")
        case .idle: return skyText("DeepSeek voice", "DeepSeek 语音")
        }
    }

    private var deepSeekSubtitle: String {
        if deepSeekVoice.paused { return skyText("Paused. Tap Resume to keep listening.", "已暂停。点「继续」恢复聆听。") }
        if deepSeekVoice.phase == .speaking, let reply = deepSeekVoice.lastAssistant { return reply }
        return deepSeekVoice.status
    }

    private var actionTitle: String {
        if reconnect != nil { return skyText("Cancel", "取消") }
        if account.busy { return skyText("Cancel sign-in", "取消登录") }
        if !account.signedIn { return skyText("Connect ChatGPT", "连接 ChatGPT") }
        if account.checkingAccess || needsInitialCheck { return skyText("Checking access…", "正在检查权限…") }
        if account.skydiveAccessDenied { return skyText("Check access again", "重新检查权限") }
        if account.availability == .unavailable { return skyText("Switch ChatGPT account", "切换 ChatGPT 账号") }
        if account.needsAccessDecision { return skyText("Check again", "重新检查") }
        return canStart ? skyText("Start session", "开始会话") : skyText("Set up phone control", "设置手机控制")
    }

    private func handleShortcut() {
        guard phase == .active, SkydiveLaunch.shared.consume() else { return }
        guard !live.active, reconnect == nil, !account.busy, !setup, !authorize,
              !share, !help, !explainNotifications, !resumeAfterNotifications, !inbox.presented, page == nil else { return }
        account.restoreIfNeeded()
        guard !account.skydiveAccessDenied, !account.needsAccessDecision, !needsInitialCheck else { return }
        if settings {
            settings = false
            problem = skyText("Settings closed. Tap Start session when you’re ready.", "设置已关闭。准备好后，轻点“开始会话”。")
            return
        }
        beginSharing(fromShortcut:true)
    }

    private func beginSharing(fromShortcut: Bool) {
        if !account.signedIn { SkyPhoneAnalytics.gate(.signInPrompt); usingCode = false; authorize = true }
        else if account.checkingAccess || needsInitialCheck { return }
        else if account.skydiveAccessDenied {
            guard !fromShortcut else { return }
            Task { await recheckDeniedAccess() }
        }
        else if account.availability == .unavailable { confirmAccountSwitch = true }
        else if account.needsAccessDecision { Task { await checkAccess(.retry) } }
        else if !canStart { setup = true }
        else if fromShortcut && !shortcutConsent { SkyPhoneAnalytics.gate(.share); share = true }
        else { startSession() }
    }

    private func startSession(checkNotifications: Bool = true, resetPhone: Bool = false) {
        guard reconnect == nil, !live.active, account.signedIn, !account.skydiveAccessDenied, !account.needsAccessDecision, !needsInitialCheck else { return }
        problem = ""
        reconnect = Task { @MainActor in
            defer { reconnect = nil }
            if resetPhone {
                // Unlike Pause, wait for the previous device transport to close before opening another.
                if !model.closing { await model.stop() }
                guard !Task.isCancelled, phase == .active, !model.closing, !live.active,
                      account.signedIn, !account.skydiveAccessDenied, !account.needsAccessDecision else { return }
            }
            if checkNotifications && alwaysNotify {
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                guard !Task.isCancelled, phase == .active else { return }
                if settings.authorizationStatus == .notDetermined {
                    explainNotifications = true
                    return
                }
            }
            SkyPhoneAnalytics.gate(.start)
            let tap = ProcessInfo.processInfo.systemUptime
            do {
                guard !Task.isCancelled else { return }
                let meter = Task { await account.usage() }
                do { try await model.restorePhone() }
                catch { meter.cancel(); throw error }
                guard !Task.isCancelled, phase == .active, !model.backgrounded,
                      account.signedIn, !account.skydiveAccessDenied else {
                    meter.cancel()
                    if !model.closing { await model.stop() }
                    return
                }
                live.start(model,account,meter:meter,tappedAt:tap)
            } catch {
                guard !Task.isCancelled else { return }
                SkyPhoneAnalytics.gate(.blocked, reason:.restoreFailed)
                if let issue = error as? DiscoveryIssue {
                    problem = model.localConnection.guidance(issue)
                    return
                }
                switch error as? GlideReconnectError {
                case .pairing, .choose: setup = true
                case .tunnel: problem = model.localConnection.lastFailure?.message ?? skyText("SkyPhone couldn’t start its local VPN. Check for another active VPN and try again.", "SkyPhone 无法启动本地 VPN。请检查是否已有其他 VPN 正在运行，然后重试。")
                case .network: problem = skyText("Check Wi-Fi and SkyPhone’s Local Network permission, then try again.", "请检查 Wi-Fi 连接和 SkyPhone 的本地网络权限，然后重试。")
                case .busy: problem = skyText("Phone control is busy. Try again in a moment.", "手机控制正忙，请稍后再试。")
                default:
                    switch model.lastFailure {
                    case .needsPairing, .corruptPairingRecord, .peerAuthenticationFailed:
                        problem = skyText("SkyPhone couldn’t verify your pairing. Open Settings, then Phone control to pair again.", "SkyPhone 无法验证配对。请在“设置”中打开“手机控制”，重新配对。")
                    case .developerImageUnavailable, .developerImageIncompatible:
                        problem = skyText("Open Settings → Phone control → Reconnect → Prepare iPhone to install the developer image.", "请前往“设置 → 手机控制 → 重新连接 → 准备 iPhone”，安装开发者映像。")
                    case .developerModeDisabled: problem = skyText("Turn on Developer Mode in Settings under Privacy & Security.", "请在 iPhone 的“设置 → 隐私与安全性”中打开“开发者模式”。")
                    case .secureConnectionFailed: problem = skyText("SkyPhone couldn’t open a secure connection. Keep your iPhone unlocked with Wi-Fi on and tap Start to retry.", "SkyPhone 无法建立安全连接。请保持 iPhone 解锁并打开 Wi-Fi，然后轻点“开始会话”重试。")
                    case .deviceLocked: problem = skyText("Unlock this iPhone and try again.", "请解锁这台 iPhone 后重试。")
                    default: problem = skyText("SkyPhone couldn’t reach this iPhone. Check Wi-Fi and tap Start to retry.", "SkyPhone 无法连接这台 iPhone。请检查 Wi-Fi，然后轻点“开始会话”重试。")
                    }
                }
            }
        }
    }

    private func openLiveReply() {
        if !inbox.presented, let latest = live.unreadUpdate ?? live.note ?? inbox.items.first?.note, latest.draft == true {
            live.markUpdateRead()
            inbox.edit(latest,live:live)
            return
        }
        if let note = live.unreadUpdate ?? live.note {
            live.markUpdateRead()
            if let saved = inbox.items.first, saved.note == note { inbox.open(saved.id) }
            else { expandedReply = PresentedReply(text:note.text) }
        } else {
            inbox.open(inbox.items.first?.id)
        }
    }

    private func reconnectNow() {
        guard live.streaming, phase == .active, reconnect == nil, !model.closing,
              !account.busy, account.signedIn, !account.skydiveAccessDenied,
              !account.needsAccessDecision, !needsInitialCheck else { return }
        live.stop(forReconnect:true)
        // Isolate delayed callbacks, command receipts and pending gesture state from the new run.
        live = GlideLive()
        startSession(checkNotifications:false, resetPhone:true)
    }

    private var reconnectControl: some View {
        Button { confirmReconnect = true } label: {
            Label(skyText("Reconnect", "重新连接"), systemImage:"arrow.clockwise")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal,5)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
        .disabled(reconnect != nil || model.closing || account.busy)
        .accessibilityIdentifier("skyphone.reconnect")
        .alert(skyText("Start a new session?", "重新连接并开始新会话？"),isPresented:$confirmReconnect) {
            Button(skyText("Reconnect", "重新连接")) { reconnectNow() }
            Button(skyText("Cancel", "取消"), role:.cancel) {}
        } message: {
            Text(skyText("Ends this session and shares your screen and microphone again. Previous commands will not be replayed.",
                         "将结束当前会话，重新共享屏幕和麦克风。旧指令不会重发。"))
        }
    }

    private var sessionControls: some View {
        let stacked = textSize >= .xxLarge || live.needsUnmute
        let layout = stacked ? AnyLayout(VStackLayout(spacing:12)) : AnyLayout(HStackLayout(spacing:14))
        return GlassEffectContainer(spacing:4) {
            layout {
                if live.connected {
                    Button {
                        if live.paused { live.resumeFromButton(model) } else { live.pause() }
                    } label: {
                        Label(live.needsUnmute ? skyText("Unmute and resume", "取消静音并继续") : live.paused ? skyText("Resume", "继续") : skyText("Pause", "暂停"),
                              systemImage:live.paused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(HomeGlassStyle(kind:.playback))
                }
                Button {
                    live.stop()
                } label: {
                    Label(skyText("Stop", "停止"),systemImage:"stop.fill")
                }
                .buttonStyle(HomeGlassStyle(kind:.stop))
                .accessibilityLabel(skyText("Stop session", "停止会话"))
            }
        }
        .font(.headline)
        .frame(maxWidth:stacked ? 360 : (live.connected ? 288 : 192))
    }

    private var deepSeekSessionControls: some View {
        let stacked = textSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing:12)) : AnyLayout(HStackLayout(spacing:14))
        return GlassEffectContainer(spacing:4) {
            layout {
                Button {
                    if deepSeekVoice.paused { deepSeekVoice.resume(model: model) } else { deepSeekVoice.pause() }
                } label: {
                    Label(deepSeekVoice.paused ? skyText("Resume", "继续") : skyText("Pause", "暂停"),
                          systemImage: deepSeekVoice.paused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(HomeGlassStyle(kind:.playback))
                Button { deepSeekVoice.stop() } label: {
                    Label(skyText("Stop", "停止"), systemImage: "stop.fill")
                }
                .buttonStyle(HomeGlassStyle(kind:.stop))
                .accessibilityLabel(skyText("Stop session", "停止会话"))
            }
        }
        .font(.headline)
        .frame(maxWidth: stacked ? 360 : 288)
    }

    private var helpButton: some View {
        Button { help = true } label: { HomeToolIcon(symbol:"questionmark") }
            .accessibilityLabel(skyText("Help", "使用帮助"))
            .accessibilityIdentifier("skyphone.help")
            .disabled(account.busy || reconnect != nil)
    }

    private var homeHeader: some View {
        let mark = Image("SkydiveMark").resizable().frame(width:24,height:24)
        return ViewThatFits(in:.horizontal) {
            HStack(spacing:7) { mark; Text("SkyPhone").font(.title2.bold()) }.fixedSize()
            HStack(spacing:5) { mark; Text("SkyPhone").font(.headline) }.fixedSize()
            mark
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("SkyPhone")
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth:.infinity,minHeight:44)
        .padding(.horizontal,account.signedIn ? 100 : 48)
        .overlay(alignment:.leading) {
            if account.signedIn {
                Button { inbox.open() } label: { HomeToolIcon(symbol:"bubble.left.and.text.bubble.right") }
                    .accessibilityLabel(skyText("Replies", "回复记录"))
                    .disabled(reconnect != nil)
            } else {
                helpButton
            }
        }
        .overlay(alignment:.trailing) {
            HStack(spacing:8) {
                if account.signedIn { helpButton }
                Button { settings = true } label: { HomeToolIcon(symbol:"gearshape") }
                    .accessibilityLabel(skyText("Settings", "设置"))
                    .disabled(account.busy || account.checkingAccess || reconnect != nil)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented:$help) { HomeHelp(live:live) }
    }

    /// Secondary entry under the main button: DeepSeek voice (key saved on this iPhone).
    private var deepSeekEntryTitle: String {
        if deepSeekVoice.running { return skyText("DeepSeek voice is running · Open", "DeepSeek 语音进行中 · 打开") }
        if DeepSeekKey.read() == nil { return skyText("Connect DeepSeek (enter API key)", "连接 DeepSeek（填写 API key）") }
        if !model.hasSession { return skyText("DeepSeek voice · connect phone control first", "DeepSeek 语音 · 请先连接手机控制") }
        return skyText("Start DeepSeek voice", "开始 DeepSeek 语音")
    }

    private var deepSeekEntry: some View {
        Button {
            // A running session is shown on the home screen itself (same orb, status,
            // reply, pause/stop controls as the ChatGPT session). The panel is only
            // the transcript/key editor.
            if deepSeekVoice.running { deepSeekOpen = true; return }
            guard model.hasSession else { setup = true; return }
            if let key = DeepSeekKey.read(), !key.isEmpty {
                deepSeekVoice.start(model: model, key: key, voice: DeepSeekKey.savedVoice)
            } else {
                deepSeekOpen = true
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "waveform").foregroundStyle(blue)
                Text(deepSeekEntryTitle).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 14)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(blue.opacity(0.25), lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .padding(.top, 10)
    }

    private var primaryAction: some View {
        Button {
            if let reconnect { SkyPhoneAnalytics.gate(.blocked, reason:.restoreCancelled); reconnect.cancel() }
            else if account.busy { login?.cancel() }
            else { beginSharing(fromShortcut:false) }
        } label: {
            HStack(spacing:10) {
                if !textSize.isAccessibilitySize {
                    if account.skydiveAccessDenied {
                        Image(systemName:"arrow.clockwise")
                    } else if account.availability == .unavailable {
                        Image(systemName:"person.crop.circle")
                    } else if reconnect == nil && !account.busy && !account.needsAccessDecision && account.signedIn && canStart {
                        Image(systemName:"waveform").foregroundStyle(blue)
                    }
                }
                Text(actionTitle).font(.headline).fixedSize(horizontal:false,vertical:true)
            }
            .font(.title3.weight(.semibold))
        }
        .buttonStyle(HomeGlassStyle(kind:.primary))
        .frame(maxWidth:textSize >= .xxLarge ? 380 : 288)
        .accessibilityLabel(actionTitle)
        .disabled(account.checkingAccess || needsInitialCheck)
    }

    private var stateSymbol: String? {
        guard live.active else { return nil }
        if live.recovering { return "arrow.triangle.2.circlepath" }
        if live.issue != nil { return "exclamationmark.triangle" }
        if live.paused { return "pause.fill" }
        if live.quietInput { return "mic.slash" }
        if let note = live.note {
            switch note.kind {
            case .reply: return "bubble.left"
            case .done: return "checkmark.circle"
            case .help: return "hand.raised"
            case .progress: return "ellipsis.circle"
            }
        }
        if live.transportWarning != nil { return "wifi.exclamationmark" }
        return live.audioReady && live.connected ? "waveform" : "antenna.radiowaves.left.and.right"
    }

    private var sessionHeading: some View {
        HStack(spacing:9) {
            if let symbol = stateSymbol, !textSize.isAccessibilitySize {
                Image(systemName:symbol)
                    .font(.headline).foregroundStyle(blue)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(showsReply ? .headline : .title.bold())
                .fixedSize(horizontal:false,vertical:true)
                .contentTransition(.opacity)
        }
        .accessibilityElement(children:.combine)
        .accessibilityAddTraits(.isHeader)
        .frame(maxWidth:showsReply ? 320 : nil,alignment:showsReply ? .leading : .center)
        .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:title)
    }

    var body: some View {
        let _ = language // Refresh text without destroying the session or pairing model.
        GeometryReader { geo in
            let compact = geo.size.height < 690 || textSize >= .xxLarge
            let replySpacing = compact ? 10.0 : min(24,geo.size.height * 0.03)
            let content = VStack(spacing:0) {
                homeHeader.padding(.top,compact ? 8 : 14)
                if !showsReply {
                    Spacer(minLength:compact ? 12 : 30)
                }
                let d = min(orbSize,geo.size.width*0.46,geo.size.height*(showsReply ? 0.14 : compact ? 0.15 : 0.25))
                if showVPNWarning {
                    Image("LaunchBloom").resizable().frame(width:d * 0.8,height:d * 0.8)
                        .overlay(alignment:.bottomTrailing) {
                            Image(systemName:"network.slash").font(.title2.bold())
                                .foregroundStyle(Color(red:0.42,green:0.24,blue:0.03)).padding(10)
                                .background(Color(red:1,green:0.93,blue:0.78),in:Circle())
                                .overlay { Circle().strokeBorder(.white,lineWidth:2) }
                        }.accessibilityHidden(true)
                } else {
                    SkydiveBloom(size:d,listening:live.streaming || deepSeekVoice.isListening,
                                 visible:!setup && !settings && !help && page == nil && !share && !authorize && !confirmAccountSwitch)
                        .scaleEffect(reduceMotion ? 1 : (live.streaming || deepSeekVoice.isListening ? 1.055 : (live.active || reconnect != nil ? 0.96 : 1)))
                        .animation(reduceMotion ? nil : .spring(duration:0.45,bounce:0.19),value:live.streaming || deepSeekVoice.isListening)
                        .animation(reduceMotion ? nil : .easeInOut(duration:0.22),value:live.active || reconnect != nil)
                        .overlay(alignment:.bottomTrailing) {
                            if (account.skydiveAccessDenied || account.availability == .unavailable) && !live.active {
                                let badgeSize = d * 0.23
                                Image(systemName:"xmark")
                                    .font(.system(size:badgeSize * 0.39,weight:.bold))
                                    .foregroundStyle(Color(red:0.48,green:0.27,blue:0.05))
                                    .frame(width:badgeSize,height:badgeSize)
                                    .background(Color(red:1,green:0.93,blue:0.78),in:Circle())
                                    .overlay { Circle().strokeBorder(.white,lineWidth:2) }
                                    .padding([.trailing,.bottom],d * 0.05)
                                    .accessibilityHidden(true)
                            }
                        }
                        .modifier(SkydiveArrival(size:d, viewport:geo.size, insets:geo.safeAreaInsets, skip:skipArrival))
                        .zIndex(1)
                        .padding(.vertical,showsReply ? replySpacing : 0)
                }
                sessionHeading
                    .padding(.top,showsReply ? 0 : compact ? 16 : 36)
                let subtitleText = Text(verbatim:subtitle)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:subtitle)
                    .font(.body).lineSpacing(4).foregroundStyle(showsReply ? ink : detailInk)
                    .multilineTextAlignment(showsReply ? .leading : .center)
                    .frame(maxWidth:320,alignment:showsReply ? .leading : .center)
                    .fixedSize(horizontal:false,vertical:true)
                Group {
                    if showsReply {
                        let reply = subtitleText
                            .privacySensitive()
                            .accessibilityIdentifier("session-reply")
                        if textSize.isAccessibilitySize {
                            reply
                        } else {
                            ViewThatFits(in:.vertical) {
                                reply
                                ScrollView { reply }.frame(maxWidth:320)
                            }
                            .frame(maxHeight:geo.size.height * 0.26)
                        }
                    } else if !canStart && account.availability == .available && !account.skydiveAccessDenied &&
                                !live.active && reconnect == nil {
                        // Keep the setup button stationary as the confirmation fades.
                        ZStack {
                            subtitleText.opacity(showAccessConfirmation ? 0 : 1)
                                .accessibilityHidden(showAccessConfirmation)
                            accessConfirmation
                                .scaleEffect(reduceMotion || showAccessConfirmation ? 1 : 0.95)
                                .opacity(showAccessConfirmation ? 1 : 0)
                                .accessibilityHidden(!showAccessConfirmation)
                        }
                        .allowsHitTesting(false)
                    } else {
                        subtitleText
                    }
                }.padding(.top,12)
                if showsReply, let note = live.note, note.kind == .reply {
                    ReplyDraftControls(note:note,live:live).padding(.top,12)
                }
                if account.signedIn && account.skydiveAccessDenied && !account.busy &&
                    !live.active && reconnect == nil {
                    Link(
                        skyText("See who can use Skydive", "查看 Skydive 使用条件"),
                        destination: URL(string:"https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows")!
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight:44)
                }
                if let update = live.unreadUpdate {
                    Button(action:openLiveReply) {
                        Label(update.kind == .help ? skyText("Review help request", "查看协助请求") : skyText("Read latest reply", "阅读最新回复"),
                              systemImage:"envelope.badge.fill")
                    }.buttonStyle(.glass).padding(.top,10)
                }
                if live.active && returnedFromSession && (!alwaysNotify || !live.bannersAvailable) {
                    Button(skyText("Not seeing notifications?", "收不到通知？")) { showNotifications = true }
                        .font(.subheadline).padding(.top,8)
                }
                if !account.code.isEmpty {
                    Text(account.code).font(.title2.monospaced().bold()).privacySensitive().padding(.vertical,14)
                    Button {
                        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:account.code]],
                            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
                        copied = true
                        page = ApprovalPage(url:URL(string:"https://auth.openai.com/codex/device")!)
                    } label: {
                        Label(skyText("Copy code & open OpenAI", "复制验证码并打开 OpenAI"),systemImage:"doc.on.doc")
                    }.buttonStyle(.glassProminent)
                } else if account.busy || account.checkingAccess {
                    ProgressView().padding(.top,16)
                }
                if !live.active && !account.busy && reconnect == nil {
                    if !problem.isEmpty { Text(skyMessage(problem)).foregroundStyle(.red).padding(.top,16) }
                    else if showVPNWarning {
                        Button { model.checkVPNReachability() } label: {
                            Label(model.checkingVPN ? skyText("Checking…", "正在检查…") : skyText("Check again", "重新检查"),systemImage:"arrow.clockwise")
                                .font(.subheadline.weight(.semibold)).frame(minHeight:44)
                        }.disabled(model.checkingVPN).padding(.top,8)
                    }
                    else if !account.requiresAccessRecheck && !live.message.isEmpty && account.signedIn && !account.skydiveAccessDenied {
                        Text(skyMessage(live.message)).font(.subheadline).foregroundStyle(.secondary).padding(.top,14)
                        Button(skyText("Open settings", "打开设置")) { settings = true }
                            .font(.subheadline.weight(.semibold)).frame(minHeight:44)
                    }
                }
                Spacer(minLength:compact ? 16 : 40)
                if live.active {
                    sessionControls
                    if live.streaming && !live.recovering { reconnectControl.padding(.top,12) }
                } else if deepSeekVoice.running {
                    deepSeekSessionControls
                } else {
                    primaryAction
                    deepSeekEntry
                    if account.skydiveAccessDenied && !account.checkingAccess && !account.busy {
                        Button(skyText("Switch ChatGPT account", "切换 ChatGPT 账号")) {
                            SkyPhoneAnalytics.gate(.blocked, reason:.accessDenied)
                            confirmAccountSwitch = true
                        }.frame(minHeight:44)
                    } else if account.needsAccessDecision && !account.checkingAccess {
                        if account.availability == .unavailable {
                            Button(skyText("Check again", "重新检查")) { Task { await checkAccess(.retry) } }
                                .frame(minHeight:44)
                        } else if !account.requiresAccessRecheck {
                            Button(skyText("Continue without checking", "跳过检查并继续")) {
                                account.continueWithoutCheck()
                                if !canStart { setup = true }
                            }.frame(minHeight:44)
                        }
                    }
                }
                if !live.active && !account.busy && !account.signedIn {
                    Button(skyText("Sign in with a code instead", "改用验证码登录")) { SkyPhoneAnalytics.gate(.signInPrompt); usingCode = true; authorize = true }
                        .font(.subheadline).padding(.top,16)
                }
                if live.streaming && !live.recovering {
                    Label(skyText("Sharing screen and microphone with OpenAI", "正在与 OpenAI 共享屏幕和麦克风"),systemImage:"dot.radiowaves.left.and.right")
                        .font(.footnote).foregroundStyle(detailInk).padding(.top,18)
                } else if deepSeekVoice.running {
                    Label(skyText("Sharing screen and microphone with DeepSeek", "正在与 DeepSeek 共享屏幕和麦克风"),systemImage:"dot.radiowaves.left.and.right")
                        .font(.footnote).foregroundStyle(detailInk).padding(.top,18)
                } else if !live.active && account.signedIn && canStart && reconnect == nil && !account.skydiveAccessDenied && !account.needsAccessDecision {
                    if showAccessConfirmation && live.issue == nil && !showVPNWarning {
                        accessConfirmation.padding(.top,18).transition(.opacity)
                    } else {
                        Text(live.issue == nil && !showVPNWarning ? skyText("Pause or stop anytime", "可随时暂停或停止") : skyText("Starting a session shares your microphone and entire screen, including visible notifications, with OpenAI.", "开始会话后，OpenAI 将收到麦克风音频和完整屏幕画面，包括屏幕上显示的通知。")).font(.footnote).foregroundStyle(detailInk)
                            .padding(.top,18)
                    }
                }
                Color.clear.frame(height:compact ? 12 : 30).accessibilityHidden(true)
            }.padding(.horizontal,geo.size.width < 360 ? 16 : 24)
            ScrollView { content.frame(maxWidth:.infinity,minHeight:geo.size.height) }
                .scrollBounceBehavior(.basedOnSize)
        }
        .coordinateSpace(name:"home")
        .task(id:account.availability) {
            guard account.availability == .available else {
                showAccessConfirmation = false
                return
            }
            withAnimation(reduceMotion ? nil : .spring(duration:0.3,bounce:0.18)) {
                showAccessConfirmation = true
            }
            AccessibilityNotification.Announcement(skyText("Skydive access confirmed", "已确认 Skydive 使用权限")).post()
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration:0.25)) {
                showAccessConfirmation = false
            }
        }
        .multilineTextAlignment(.center).foregroundStyle(ink).tint(blue)
        .background { SkyBackdrop(home:true) }
        .sensoryFeedback(.impact(weight:.light,intensity:0.75),trigger:live.connected) { was, now in !was && now }
        .sensoryFeedback(.impact(weight:.medium,intensity:0.85),trigger:live.connected) { was, now in was && !now }
        .onOpenURL { url in
            if url == SkydiveAttributes.replyURL { openLiveReply() }
        }
        .onChange(of:live.active) { _, active in
            if !active { returnedFromSession = false; confirmReconnect = false }
        }
        .onChange(of:account.signedIn) { _, signedIn in
            if !signedIn {
                inbox.presented = false
                inbox.clear()
                live.clearSessionMessage()
            }
        }
        .sheet(isPresented:$inbox.presented) { ReplyHistory(live:live,inbox:inbox) }
        .sheet(item:$inbox.review) { item in ReplyDraftReview(note:item.note,live:live) }
        .sheet(item:$expandedReply) { reply in
            NavigationStack {
                ScrollView {
                    Text(verbatim:reply.text).privacySensitive().multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading).padding()
                }.skyPanel().navigationTitle("SkyPhone").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(skyText("Done", "完成")) { expandedReply = nil } }
                    .safeAreaInset(edge:.bottom) {
                        if live.active {
                            Button(skyText("Stop session", "停止会话")) {
                                live.stop()
                                expandedReply = nil
                            }.buttonStyle(HomeGlassStyle(kind:.stop)).frame(maxWidth:320).padding()
                        }
                    }
            }.presentationDetents([.medium,.large])
        }
        .sheet(isPresented:$showNotifications) {
            NavigationStack {
                SessionNotifications()
                    .toolbar { Button(skyText("Done", "完成")) { showNotifications = false } }
            }.presentationDetents([.medium,.large])
        }
        .sheet(isPresented:$settings) {
            SkydiveSettings(model:model,account:account,live:live)
                .onDisappear { if !account.signedIn { problem = "" } }
                .onChange(of: model.localConnection.external) { _,_ in
                    problem = ""
                    live.clearSessionMessage()
                }
        }
        .sheet(isPresented:$deepSeekOpen) {
            NavigationStack { DeepSeekVoicePanel(model: model) }
        }
        .sheet(isPresented:$setup,onDismiss:{ finishingSetup = false }) {
            NavigationStack {
                if finishingSetup {
                    NotificationSetup { setup = false }
                } else {
                    PhoneSetup(model:model,continueToNotifications:{ finishingSetup = true })
                }
            }
        }
        .onChange(of:account.browserURL) { _, url in
            page = url.map { ApprovalPage(url:$0) }
        }
        .onChange(of:account.busy) { _, busy in
            if !busy { page = nil }
        }
        .sheet(item:$page,onDismiss:{
            if account.browserURL != nil { login?.cancel() }
        }) { browser in
            ApprovalBrowser(url:browser.url).ignoresSafeArea()
        }
        .alert(skyText("Connect ChatGPT?", "连接 ChatGPT？"),isPresented:$authorize) {
            Button(skyText("Continue", "继续")) {
                problem = ""
                login = Task {
                    copied = false
                    SkyPhoneAnalytics.gate(.login, codeLogin:usingCode)
                    do {
                        if usingCode { try await account.login() }
                        else { try await account.browserLogin() }
                        SkyPhoneAnalytics.gate(.signedIn, codeLogin:usingCode)
                        await checkAccess(usingCode ? .code : .browser)
                    } catch {
                        SkyPhoneAnalytics.gate(.blocked, reason:Task.isCancelled ? .signInCancelled : .signInFailed, codeLogin:usingCode)
                        if !Task.isCancelled { problem = error.localizedDescription }
                    }
                }
            }
            Button(skyText("Cancel", "取消"),role:.cancel) { SkyPhoneAnalytics.gate(.blocked, reason:.signInCancelled) }
        } message: {
            Text(skyText("Sign in on OpenAI’s page. You may see Codex access. This client is unofficial and saves your sign-in in this iPhone’s Keychain until you sign out. SkyPhone checks Skydive availability after sign-in. Your screen and microphone stay off.", "请在 OpenAI 页面登录，页面可能提示授予 Codex 访问权限。SkyPhone 是非官方客户端，会将登录凭据保存在这台 iPhone 的钥匙串中，直至你退出登录。登录后会检查 Skydive 使用权限，期间不会共享屏幕和麦克风。"))
        }
        .alert(skyText("Switch ChatGPT account?", "切换 ChatGPT 账号？"),isPresented:$confirmAccountSwitch) {
            Button(skyText("Sign out", "退出登录"),role:.destructive) {
                do {
                    try account.logout()
                    shortcutConsent = false
                    problem = ""
                } catch {
                    problem = error.localizedDescription
                }
            }
            Button(skyText("Cancel", "取消"),role:.cancel) {}
        } message: {
            Text(skyText("Sign out, then connect an account with access to Skydive on ChatGPT.", "请先退出登录，再连接具备 Skydive 使用权限的 ChatGPT 账号。"))
        }
        .sheet(isPresented:$explainNotifications) {
            NavigationStack {
                NotificationSetup {
                    explainNotifications = false
                    resumeAfterNotifications = true
                }
            }
        }
        .alert(skyText("Allow sharing from the Start SkyPhone shortcut?", "允许“Start SkyPhone”快捷指令开启共享？"),isPresented:$share) {
            Button(skyText("Start listening", "开始聆听")) { SkyPhoneAnalytics.gate(.consent); shortcutConsent = true; startSession() }
            Button(skyText("Cancel", "取消"),role:.cancel) { SkyPhoneAnalytics.gate(.blocked, reason:.sharingCancelled) }
        } message: {
            Text(skyText("This and future shortcut runs will share your microphone and entire screen, including visible notifications, with OpenAI. Sharing continues when you return here until you tap Pause or Stop.", "本次和今后运行此快捷指令时，OpenAI 都将收到麦克风音频和完整屏幕画面，包括屏幕上显示的通知。返回此页面后共享仍会继续，直到你轻点“暂停”或“停止”。"))
        }
        .onChange(of:SkydiveLaunch.shared.pending,initial:true) { _,_ in handleShortcut() }
        .onChange(of:phase,initial:true) { _, phase in
            if phase == .active {
                live.returnedToApp()
                SkyPhoneAnalytics.recordAppOpened()
                account.restoreIfNeeded()
                if needsInitialCheck && !account.checkingAccess {
                    Task {
                        guard needsInitialCheck else { return }
                        await checkAccess(.restored)
                    }
                }
            }
        }
        .onChange(of:phase) { _, phase in
            if phase == .background {
                resumeAfterNotifications = false
                confirmReconnect = false
                returnedFromSession = live.streaming
                reconnect?.cancel()
                live.background(true)
            }
            if phase == .active {
                account.restoreIfNeeded()
                if model.possibleVPNConflict { model.checkVPNReachability() }
            }
            if phase == .inactive && model.pairing {
                model.prepareForSettings()
            } else {
                model.sceneChanged(isBackground:phase == .background, streamingAudio:live.streaming || DeepSeekVoice.shared.running)
            DeepSeekVoice.shared.setBackgrounded(phase == .background)
            }
            if phase == .active { handleShortcut() }
        }
        // iOS can return the permission result before the scene becomes active.
        .onChange(of:resumeAfterNotifications && phase == .active) { _, ready in
            guard ready else { return }
            resumeAfterNotifications = false
            startSession(checkNotifications:false)
        }
    }
}

private struct LocalSpeechPreferences: View {
    let live: GlideLive
    @AppStorage("skyphone.localCommands.v1") private var commands = false
    @AppStorage("skyphone.islandTranscript.v1") private var transcript = false
    private enum Option: Hashable { case commands, transcript }
    @State private var pending: Option?
    @State private var unavailable = false

    // Ask for permission only after a specific opt-in. A single successful
    // request must never enable the other preference or WeChat voice sending.
    private func binding(_ option: Option) -> Binding<Bool> {
        Binding(get: { option == .commands ? commands : transcript }, set: { requested in
            guard !live.active, pending == nil else { return }
            unavailable = false
            guard requested else {
                if option == .commands { commands = false } else { transcript = false }
                return
            }
            pending = option
            Task { @MainActor in
                let granted = await WeChatSpeech.authorize()
                guard pending == option else { return }
                pending = nil
                unavailable = !granted
                guard granted, !live.active else { return }
                if option == .commands { commands = true } else { transcript = true }
            }
        })
    }

    private func preference(_ option: Option, _ title: String, _ icon: String, _ explanation: String) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Toggle(isOn:binding(option)) {
                Label(title,systemImage:icon).font(.body.weight(.medium))
            }
            .disabled(live.active || pending != nil)
            .accessibilityHint(explanation)
            .accessibilityIdentifier(option == .commands ? "skyphone.localCommands" : "skyphone.islandTranscript")
            Text(explanation)
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal:false,vertical:true)
            if pending == option {
                ProgressView(skyText("Checking speech recognition…", "正在检查语音识别…"))
                    .font(.footnote)
            }
        }
        .padding(.vertical,6)
    }

    var body: some View {
        Section {
            preference(.commands,skyText("Local voice commands", "本机快捷口令"),"waveform",
                       skyText("Say a full Mandarin command, such as 点赞, 取消点赞, 下一条视频 or 上一条视频. Nearby speech may trigger an action.",
                               "请单独说一句「点赞」「取消点赞」「下一条视频」或「上一条视频」。旁人说话也可能触发操作。"))
            if commands {
                Text(skyText("停一下 interrupts the action but keeps sharing. 暂停会话 pauses sharing until you resume. 停止会话 ends the session.",
                             "「停一下」仅打断操作，仍在共享。「暂停会话」会暂停共享，需手动继续。「停止会话」会结束共享。"))
                    .font(.subheadline)
            }
            preference(.transcript,skyText("Dynamic Island captions", "灵动岛实时文字"),"captions.bubble",
                       skyText("Off by default. Recognized command summaries and short questions may appear on the Lock Screen and Dynamic Island where others can read them.",
                               "默认不显示。开启后，识别到的口令摘要和部分简短问题可能实时出现在锁屏和灵动岛上，旁人也能看到。"))
            if unavailable || ((commands || transcript) && !WeChatSpeech.available) {
                Label(skyText("On-device Mandarin recognition is unavailable. Check Settings → Privacy & Security → Speech Recognition.",
                              "本机中文识别不可用。请检查 iPhone 设置 → 隐私与安全性 → 语音识别。"),
                      systemImage:"exclamationmark.triangle")
                    .font(.subheadline)
            }
        } header: {
            Text(skyText("On-device speech", "本机语音"))
        } footer: {
            VStack(alignment:.leading,spacing:6) {
                if live.active { Text(skyText("Stop the session to change these settings.", "请先停止会话再修改。")) }
                Text(skyText("Each option uses on-device Mandarin recognition and needs Speech Recognition permission. Neither enables WeChat sending. Sessions still share your screen and microphone with OpenAI.",
                             "两项功能独立使用本机中文识别，需允许语音识别。无需打开微信直发，也不会自动开启它。会话仍会向 OpenAI 共享屏幕和麦克风。"))
            }
        }
        .listRowBackground(SkyReadingSurface())
    }
}

private struct SkydiveSettings: View {
    @AppStorage(SkyLanguage.key) private var language = SkyLanguage.system.rawValue
    let model: ProbeModel
    let account: GlideAccount
    let live: GlideLive
    @Environment(\.dismiss) private var dismiss
    @AppStorage("skydive.shareConsent.v2") private var shortcutConsent = false
    @State private var checkingPhone = false
    @State private var screenCheck = ""
    @State private var confirmSignOut = false
    @State private var enteringReviewCode = false
    @State private var incorrectReviewCode = false
    @State private var reviewCode = ""
    private let configuredReviewCode = Bundle.main.object(forInfoDictionaryKey: "SkyPhoneReviewCode") as? String ?? ""

    private func runPhoneCheck() async {
        defer { checkingPhone = false }
        screenCheck = skyText("Checking screen capture…", "正在检查屏幕捕捉…")
        do {
            try await model.restorePhone()
            try Task.checkCancellation()
            screenCheck = skyText("Screen capture is working.", "屏幕捕捉正常。")
        } catch {
            screenCheck = model.localConnection.lastFailure?.message ?? skyText("Couldn’t connect. Check Phone control and try again.", "无法连接。请检查“手机控制”设置后重试。")
        }
        if !model.closing && (model.hasSession || model.connecting) { await model.stop() }
    }
    @State private var logoutError = false
    @State private var destination: Destination?
    @AppStorage("glide.connectedOnce") private var returning = false
    private enum Destination: String, Identifiable {
        case phone, usage, reviewerDemo
        var id: String { rawValue }
    }

    private func settingLabel(_ title: String, icon: String, color: Color, disclosure: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 0)
            if disclosure {
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    var body: some View {
        NavigationStack {
            Form {
                if live.streaming {
                    Section {
                        Label(skyText("Sharing screen and microphone with OpenAI", "正在与 OpenAI 共享屏幕和麦克风"),systemImage:"dot.radiowaves.left.and.right")
                    }
                }
                Section {
                    SkyLanguagePicker(selection:$language)
                } footer: {
                    Text(skyText("Applies to the interface now and to replies from your next session.",
                                 "界面立即切换。新会话的回复、草稿和协助提示使用所选语言。"))
                }
                .listRowBackground(SkyReadingSurface())
                Section {
                    NavigationLink {
                        SkyNetworkView(model:model,live:live)
                    } label: {
                        settingLabel(skyText("Network & VPN", "网络与 VPN"), icon:"network", color:.indigo)
                    }
                    .disabled(live.active || checkingPhone || model.connecting || model.pairing || account.busy)
                    NavigationLink {
                        KeyboardCheckView(live:live)
                    } label: {
                        settingLabel(skyText("WeChat & Keyboard Input", "微信与键盘输入"), icon:"keyboard", color:.green)
                    }
                    NavigationLink {
                        ScrollView { GlidePanel(model:model).padding() }
                            .navigationTitle(skyText("Vision model", "视觉模型"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        settingLabel(skyText("Vision model · DeepSeek / custom", "视觉模型 · DeepSeek / 自定义"), icon: "eye", color: .purple)
                    }
                    .disabled(live.active)
                    NavigationLink {
                        DeepSeekVoicePanel(model:model)
                    } label: {
                        settingLabel(skyText("DeepSeek voice session (experimental)", "DeepSeek 语音会话（实验）"), icon: "waveform", color: .orange)
                    }
                    .disabled(live.active)
                    Button { destination = .phone } label: {
                        settingLabel(skyText("Phone control", "手机控制"), icon: "iphone", color: .blue, disclosure: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(live.active || account.skydiveAccessDenied || account.needsAccessDecision ||
                              account.needsInitialCheck(returning:returning))
                    NavigationLink {
                        Form {
                            Section(skyText("Set up the Action Button", "设置操作按钮")) {
                                Text(skyText("1. Open iPhone Settings and choose Action Button.", "1. 打开 iPhone 的“设置”，选择“操作按钮”。"))
                                Text(skyText("2. Swipe to Shortcut, then tap Choose a Shortcut.", "2. 滑动到“快捷指令”，轻点“选取快捷指令”。"))
                                Text(skyText("3. Search for Start SkyPhone and select it.", "3. 搜索并选中“Start SkyPhone”。"))
                            }
                            Section {
                                Text(skyText("Press and hold the Action Button to open SkyPhone. Unlock your iPhone if asked.", "按住操作按钮即可打开 SkyPhone。如有提示，请先解锁 iPhone。"))
                                Text(skyText("Once set up, this starts sharing your screen and microphone with OpenAI. The shortcut asks for confirmation the first time.", "设置完成后，运行快捷指令会与 OpenAI 共享屏幕和麦克风。首次运行时会请你确认。"))
                            }
                        }.skyPanel().navigationTitle(skyText("Action Button", "操作按钮"))
                    } label: {
                        settingLabel(skyText("Action Button", "操作按钮"), icon: "button.vertical.left.press", color: .indigo)
                    }
                    Button { destination = .usage } label: {
                        settingLabel(skyText("Usage & history", "用量与历史记录"), icon: "chart.bar.fill", color: .teal, disclosure: true)
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text(skyText("Controls & connections", "控制与连接"))
                } footer: {
                    if live.active {
                        Text(skyText("Stop the session to use phone control, run device tests, or sign out.", "请先停止会话，再使用手机控制、运行设备测试或退出登录。"))
                    }
                }
                .listRowBackground(SkyReadingSurface())
                LocalSpeechPreferences(live:live)
                Section {
                    NavigationLink { SessionNotifications() } label: {
                        settingLabel(skyText("Notifications", "通知"), icon: "bell.fill", color: .red)
                    }
                    NavigationLink { MicrophoneCheck() } label: {
                        settingLabel(skyText("Test microphone", "测试麦克风"), icon: "mic.fill", color: .pink)
                    }
                    .disabled(live.active)
                    Button { checkingPhone = true } label: {
                        HStack {
                            settingLabel(skyText("Test phone control", "测试手机控制"), icon: "iphone.gen3.radiowaves.left.and.right", color: .blue)
                            if checkingPhone {
                                ProgressView()
                            } else {
                                Image(systemName: "play.fill").font(.footnote).foregroundStyle(.blue)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(live.active)
                    if !screenCheck.isEmpty {
                        Label(screenCheck,systemImage:"iphone").font(.subheadline)
                    }
                } header: {
                    Text(skyText("Device checks", "设备检查"))
                } footer: {
                    Text(skyText("Test phone control checks screen capture over the local VPN without starting a ChatGPT session.", "测试通过本地 VPN 检查屏幕捕捉功能，期间不会启动 ChatGPT 会话。"))
                }
                .listRowBackground(SkyReadingSurface())
                if account.signedIn {
                    if shortcutConsent {
                        Section {
                            Button(skyText("Ask next time I use the shortcut", "下次使用快捷指令时再次询问")) { shortcutConsent = false }
                        } footer: {
                            Text(skyText("This only affects the Start SkyPhone shortcut. Tapping Start session still starts sharing immediately.", "仅适用于“Start SkyPhone”快捷指令。轻点“开始会话”仍会立即开始共享。"))
                        }
                    }
                    Section {
                        Button(skyText("Sign out", "退出登录"),role:.destructive) { confirmSignOut = true }
                            .disabled(live.active)
                    }
                }
                if !configuredReviewCode.isEmpty && !account.signedIn {
                    Section(skyText("Help", "帮助")) {
                        Button(skyText("Enter review code", "输入审核码")) {
                            reviewCode = ""
                            enteringReviewCode = true
                        }
                    }
                }
                if let endpoint = SendFeedback.endpoint {
                    Section {
                        NavigationLink {
                            SendFeedback(endpoint: endpoint, pairingSummary: model.pairingSummary)
                        } label: {
                            settingLabel(skyText("Send Feedback", "发送反馈"), icon: "bubble.left.fill", color: .indigo)
                        }
                    }
                }
                Section {
                    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
                    let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
                    VStack(spacing: 5) {
                        Link(destination: SendFeedback.issuesURL) {
                            HStack(spacing: 6) {
                                Image("SkydiveMark").resizable().frame(width: 18, height: 18)
                                Text(skyText("GitHub Issues", "在 GitHub 反馈问题")).fontWeight(.semibold)
                                Image(systemName: "arrow.up.right").font(.caption2.bold())
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(skyText("Open public GitHub issues", "打开 GitHub 公开反馈页面"))
                        Text(skyText("Version \(version) · Build \(build)", "版本 \(version) · 构建号 \(build)"))
                        Text(skyText("Unofficial build · Language & shared VPN", "非官方版本 · 中英双语与单 VPN"))
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .skyPanel()
            .disabled(checkingPhone)
            .interactiveDismissDisabled(checkingPhone)
            .task(id:checkingPhone) { if checkingPhone { await runPhoneCheck() } }
            .id(language)
            .navigationTitle(skyText("Settings", "设置"))
            .toolbar { Button(skyText("Done", "完成")) { dismiss() }.disabled(checkingPhone) }
            .sheet(item:$destination) { item in
                switch item {
                case .phone: NavigationStack { PhoneSetup(model:model) }
                case .usage: RunDetails(diagnostics:live.diagnostics,account:account)
                case .reviewerDemo: ReviewerDemo(model:model)
                }
            }
            .alert(skyText("Enter review code", "输入审核码"),isPresented:$enteringReviewCode) {
                SecureField(skyText("Review code", "审核码"),text:$reviewCode)
                    .keyboardType(.asciiCapable)
                Button(skyText("Open demo", "打开演示")) {
                    if reviewCode.trimmingCharacters(in:.whitespacesAndNewlines) == configuredReviewCode {
                        destination = .reviewerDemo
                    } else {
                        incorrectReviewCode = true
                    }
                    reviewCode = ""
                }
                Button(skyText("Cancel", "取消"),role:.cancel) { reviewCode = "" }
            }
            .alert(skyText("Incorrect review code", "审核码错误"),isPresented:$incorrectReviewCode) {
                Button(skyText("OK", "好"),role:.cancel) {}
            }
            .confirmationDialog(skyText("Sign out of SkyPhone?", "退出 SkyPhone 登录？"),isPresented:$confirmSignOut,titleVisibility:.visible) {
                Button(skyText("Sign out", "退出登录"),role:.destructive) {
                    do { try account.logout(); shortcutConsent = false; dismiss() }
                    catch { logoutError = true }
                }
            }
            .alert(skyText("Couldn’t sign out", "无法退出登录"),isPresented:$logoutError) {
                Button(skyText("OK", "好"),role:.cancel) {}
            } message: { Text(skyText("Unlock your iPhone and try again.", "请解锁 iPhone 后重试。")) }
        }
        .multilineTextAlignment(.leading)
    }
}

private struct RunDetails: View {
    let diagnostics: GlideDiagnostics
    let account: GlideAccount
    @State private var usage: AccountUsage?
    @State private var loading = true
    @State private var measuring = true
    @State private var history: [GlideReport] = []
    @State private var selected = 0
    @State private var confirmDelete = false

    private func label(_ index: Int) -> String {
        let stamp = history[index].startedAt?.formatted(date:.abbreviated,time:.standard) ?? skyText("Earlier run", "较早的会话")
        return index == 0 ? skyText("Latest · ", "最近一次 · ") + stamp : stamp
    }
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if account.signedIn {
                    Section(skyText("Account usage", "账号用量")) {
                        if let usage {
                            ForEach(usage.windows.indices,id:\.self) { i in
                                let window = usage.windows[i]
                                VStack(alignment:.leading,spacing:5) {
                                    LabeledContent(usageWindowLabel(window.limit_window_seconds, english: window.label),
                                                   value: skyText(window.remaining + " left", "剩余 " + window.remaining))
                                    ProgressView(value:100-window.used_percent,total:100)
                                    Text(skyText("Resets ", "重置时间 ") + Date(timeIntervalSince1970:Double(window.reset_at)).formatted(date:.abbreviated,time:.shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } else if loading { ProgressView() }
                        else { Text(skyText("Account limits unavailable. Pull down to retry.", "暂时无法获取账号限额。请下拉重试。")) }
                    }
                }
                if history.indices.contains(selected) {
                    let run = history[selected]
                    Section(skyText("Session history", "会话历史")) {
                        Picker(skyText("Run", "会话记录"),selection:$selected) {
                            ForEach(history.indices,id:\.self) { i in Text(label(i)).tag(i) }
                        }.pickerStyle(.navigationLink)
                        if let build = run.build { LabeledContent(skyText("Build", "构建号"),value:build) }
                        LabeledContent(skyText("Actions delivered", "已执行操作"),value:String(run.accepted))
                        LabeledContent(skyText("Commands declined", "被拒指令"),value:String(run.declined))
                        let helps = run.actions.filter { $0.notice == .help }
                        if let last = helps.last {
                            let resumed = run.actions.contains { $0.atMs > last.atMs && $0.result == .accepted }
                            LabeledContent(skyText("Help shown", "协助请求次数"),value:String(helps.count))
                            LabeledContent(skyText("Input after last Help", "上次请求协助后有输入"),value:resumed ? skyText("Yes", "是") : skyText("None", "无"))
                        }
                        if let last = run.performance?.lastInputMs {
                            LabeledContent(skyText("Time after last input", "上次输入后经过的时间"),value:String(format:"%.1f s",Double(max(0,run.durationMs-last))/1000))
                        }
                        if let timeouts = run.performance?.navigationTimeouts {
                            LabeledContent(skyText("Screen update timeouts", "屏幕更新超时次数"),value:String(timeouts))
                        }
                    }

                    Section {
                        LabeledContent(skyText("Time sharing", "共享时长"),value:"\(run.sharingMs/1000) s")
                        if let changes = run.usageChange, !changes.isEmpty {
                            ForEach(changes.indices,id:\.self) { i in
                                let change = changes[i]
                                let english = change.seconds == 604800 ? "Weekly" : "\(change.seconds/3600) hour"
                                let label = usageWindowLabel(change.seconds, english: english)
                                LabeledContent(label,value:change.points == 0 ? skyText("No visible change", "无明显变化") : String(format:skyText("%.2f%% used", "已使用 %.2f%%"),change.points))
                            }
                        } else if measuring && selected == 0 { Text(skyText("Checking account change…", "正在检查账号用量变化…")).foregroundStyle(.secondary) }
                        else { Text(skyText("No comparable usage readings yet.", "暂无可对比的用量数据。")).foregroundStyle(.secondary) }
                    } header: {
                        Text(skyText("Estimated usage", "估算用量"))
                    } footer: {
                        Text(skyText("Based on account changes during the run. Other sessions, rounding and delayed updates can affect this estimate.", "根据本次会话期间的账号用量变化估算。其他会话、四舍五入和更新延迟都可能影响结果。"))
                    }

                    if let perf = run.performance {
                        Section {
                            if let span = perf.inputSpanMs {
                                LabeledContent(skyText("First to last input", "首次至末次输入用时"),value:String(format:"%.2f s",Double(span)/1000))
                            }
                            if let frames = perf.navigationFrames, frames > 0 {
                                LabeledContent(skyText("Screen update after navigation", "导航后屏幕更新"),value:skyText("\((perf.navigationDelayMs ?? 0)/frames) ms avg", "平均 \((perf.navigationDelayMs ?? 0)/frames) ms"))
                            }
                            if let packets = perf.audioPackets {
                                LabeledContent(skyText("Audio packets sent", "已发送音频包"),value:String(packets))
                                LabeledContent(skyText("Video packets sent", "已发送视频包"),value:String(perf.videoPackets ?? 0))
                                if let signal = perf.signalDetected {
                                    LabeledContent(skyText("WebRTC signal", "WebRTC 信号"),value:signal ? skyText("Detected", "已检测到") : skyText("Silent", "无声"))
                                }
                                if let signal = perf.microphoneSignal {
                                    LabeledContent(skyText("Microphone signal", "麦克风信号"),value:signal ? skyText("Detected", "已检测到") : skyText("Silent", "无声"))
                                }
                                if let count = perf.audioRestarts {
                                    LabeledContent(skyText("Microphone retries", "麦克风重试次数"),value:String(count))
                                }
                            }
                            if let taps = perf.tapFrames, taps > 0 {
                                LabeledContent(skyText("Screen update after tap", "点击后屏幕更新"),value:skyText("\((perf.tapDelayMs ?? 0)/taps) ms avg", "平均 \((perf.tapDelayMs ?? 0)/taps) ms"))
                            }
                            if let moving = perf.movingFrames {
                                LabeledContent(skyText("Moving frames held back", "暂缓发送的动态帧"),value:String(moving))
                            }
                            if let hits = perf.settleLimitHits {
                                LabeledContent(skyText("Scroll waits reaching 2 seconds", "滚动等待达到 2 秒的次数"),value:String(hits))
                            }
                            LabeledContent(skyText("Stale commands blocked", "已拦截过期指令"),value:String(run.actions.filter { $0.result == .oldView }.count))
                            LabeledContent(skyText("Command batches", "指令批次"),value:String(perf.batches))
                            LabeledContent(skyText("Waiting for frames", "等待画面用时"),value:"\(perf.frameWaitMs) ms")
                            LabeledContent(skyText("Wait commands", "等待指令用时"),value:String(format:"%.2f s",Double(perf.sleepMs)/1000))
                            LabeledContent(skyText("Average frame processing", "平均每帧处理时间"),value:"\(perf.renderMs/max(1,perf.rendered)) ms")
                            LabeledContent(skyText("Duplicate frames skipped", "已跳过重复帧"),value:String(perf.skipped))
                        } header: {
                            Text(skyText("Performance", "性能"))
                        } footer: {
                            Text(skyText("Frame processing includes resizing and duplicate checks. Input timing excludes startup and the final voice reply.", "帧处理时间包含调整画面大小和检查重复帧。输入用时不计启动和最后一次语音回复。"))
                        }
                    }
                    Section(skyText("Session", "会话")) {
                        RunLinkSummary(run:run, current:diagnostics.isCurrent(run))
                        if let code = run.serviceCode {
                            LabeledContent(skyText("Service error", "服务错误"),value:code)
                            if let matched = run.errorReferencesLastReply {
                                LabeledContent(skyText("Error references last reply", "错误涉及上次回复"),value:matched ? skyText("Yes", "是") : skyText("No", "否"))
                            }
                            if let ms = run.errorAfterReplyMs {
                                LabeledContent(ms < 0 ? skyText("Error before reply", "回复前出错") : skyText("Error after reply", "回复后出错"),value:"\(abs(ms)) ms")
                            }
                            if let ms = run.errorQueueMs { LabeledContent(skyText("Error queued", "错误排队时间"),value:"\(ms) ms") }
                        }
                        LabeledContent(skyText("Duration", "持续时间"),value:"\(run.durationMs/1000) s")
                        if let ms = run.phoneSetupMs { LabeledContent(skyText("Phone setup", "手机准备耗时"),value:"\(ms) ms") }
                        if let ms = run.firstSoundMs { LabeledContent(skyText("Start to first sound", "启动至首次检测到声音"),value:"\(ms) ms") }
                        if let ms = run.connectionMs { LabeledContent(skyText("Live connection", "实时连接耗时"),value:"\(ms) ms") }
                        LabeledContent(skyText("Audio interruptions", "音频中断次数"),value:String(run.interruptions))
                        LabeledContent(skyText("Screen frames per second", "屏幕帧率"),value:String(format:"%.1f",run.fps))
                        LabeledContent(skyText("Average frame age", "画面平均延迟"),value:"\(run.meanFrameAgeMs) ms")
                        LabeledContent(skyText("Control stalls", "控制停滞次数"),value:String(run.stalls))
                    }
                    Section(skyText("Timeline · newest first", "时间线 · 最新在前")) {
                        if run.omitted > 0 { Text(skyText("\(run.omitted) earlier events omitted", "已省略较早的 \(run.omitted) 条记录")) }
                        ForEach(run.actions.indices.reversed(),id:\.self) { i in
                            let action = run.actions[i]
                            RunEventRow(action:action)
                        }
                    }
                    Section {
                        Button(skyText("Delete history", "删除历史记录"),role:.destructive) { confirmDelete = true }
                            .confirmationDialog(skyText("Delete all local session reports?", "删除本机所有会话报告？"),isPresented:$confirmDelete,titleVisibility:.visible) {
                                Button(skyText("Delete all reports", "删除所有报告"),role:.destructive) {
                                    do { try diagnostics.delete(); dismiss() } catch { failed = true }
                                }
                            }
                        if failed { Text(skyText("Couldn’t delete the report.", "无法删除报告。")) }
                    } footer: {
                        Text(skyText("The last 20 runs stay on this iPhone. Reports contain timing and action categories, never screenshots, audio, typed text or replies.", "最近 20 次会话报告保存在这台 iPhone 上。报告只记录时间和操作类别，不包含截屏、音频、输入的文字或回复。"))
                    }
                } else {
                    Text(skyText("No report yet. Your next live session will save a report here.", "暂无报告。下次启动实时会话后，报告会保存在这里。"))
                }
            }
            .skyPanel()
            .navigationTitle(skyText("Usage & history", "用量与历史记录"))
            .task {
                history = diagnostics.history()
                usage = await account.usage()
                loading = false
                await diagnostics.waitForUsage()
                history = diagnostics.history()
                measuring = false
            }
            .refreshable {
                history = diagnostics.history()
                usage = await account.usage()
            }
            .toolbar { Button(skyText("Done", "完成")) { dismiss() } }
        }
    }
}


// Keep the stored event names stable. Include raw end codes so support can compare reports.
private struct RunLinkSummary: View {
    let run: GlideReport
    let current: Bool
    private var state: String {
        if current { return skyText("In progress", "会话进行中") }
        if run.reconnectedByUser == true { return skyText("Manual reconnect", "手动重新连接") }
        return sessionEndLabel(run.end)
    }
    var body: some View {
        LabeledContent(skyText("End reason", "结束原因"), value:state)
        if let count = run.transportWarnings {
            LabeledContent(skyText("Live link warnings", "实时连接异常次数"), value:String(count))
        }
        if let ms = run.lastRoundTripMs {
            LabeledContent(skyText("Last network round trip", "最近网络往返延迟"), value:"\(ms) ms")
        }
        if let ms = run.actions.last(where: { $0.notice == .reply && $0.queueMs != nil })?.queueMs {
            LabeledContent(skyText("Last reply queue time", "上次回复在手机内排队"), value:"\(ms) ms")
        }
        if run.transportWarningAtLastSample == true {
            Text(skyText("The live link showed a warning at the last check.", "最后一次检测时实时连接存在异常。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private func sessionEndLabel(_ reason: GlideReport.End?) -> String {
    guard let reason else { return skyText("Incomplete report", "报告不完整") }
    let zh: String = switch reason {
    case .stopped: "手动停止"
    case .setupInterrupted: "准备中断"
    case .connectionFailed: "连接失败"
    case .phoneDisconnected: "手机已断开"
    case .channelClosed: "通道已关闭"
    case .serviceEnded: "服务端结束会话"
    case .serviceError: "服务出错"
    case .confirmation: "需要确认"
    case .safetyBlocked: "安全检查已拦截"
    case .hangup: "已挂断"
    case .invalidEvent: "无效事件"
    case .replyFailed: "回复失败"
    }
    return skyText(reason.rawValue, "\(zh) · \(reason.rawValue)")
}

private func usageWindowLabel(_ seconds: Int, english: String) -> String {
    if seconds == 604800 { return skyText(english, "每周") }
    return skyText(english, seconds % 3600 == 0 ? "\(seconds / 3600) 小时" : "\(seconds / 60) 分钟")
}

private enum ReportTerms {
    private static let labels: [String: String] = [
        "launch": "启动", "shortcut": "快捷指令", "home": "主屏幕", "move": "移动",
        "click": "点击", "drag": "拖动", "hold": "按住", "scroll": "滚动",
        "hotkey": "快捷键", "press": "按键", "text": "输入文字", "release": "松开",
        "wait": "等待", "sleep": "暂停等待", "inspect": "检查", "confirm": "确认",
        "hangup": "挂断", "feedback": "反馈", "unknown": "未知",
        "help": "请求协助", "progress": "进度", "done": "完成", "reply": "回复", "cleared": "已清除",
        "fineUp": "小幅上滚", "fineDown": "小幅下滚", "normalUp": "向上滚动",
        "normalDown": "向下滚动", "largeUp": "大幅上滚", "largeDown": "大幅下滚", "horizontal": "水平滚动",
        "accepted": "已接受", "processed": "已处理", "ended": "已结束", "paused": "已暂停",
        "oldView": "旧画面", "frameTimeout": "等待画面超时", "noVisibleChange": "无可见变化",
        "screenChanged": "画面已变化", "safetyCheck": "安全检查", "controlChanged": "控件已变化",
        "unreadable": "无法读取", "inputUnavailable": "无法输入", "invalidAction": "无效操作",
        "unsupported": "不支持", "deliveryFailed": "发送失败", "contextChanged": "上下文已变化",
        "alarmShortcut": "闹钟快捷指令", "paired": "配对启动请求已接受",
        "serviceUnavailable": "App 服务不可用", "launchRejected": "App 服务拒绝或未确认启动",
        "launchTimeout": "App 服务超时", "launchExpired": "启动请求已过期",
        "appNotMatched": "无法按名称匹配唯一的已安装 App",
        "foreground": "前台 · 已注册链接", "background": "后台 · 已注册链接",
        "foregroundUnknown": "前台 · 未识别的链接", "backgroundUnknown": "后台 · 未识别的链接",
        "foregroundUniversal": "前台 · 已改用通用链接", "backgroundUniversal": "后台 · 已改用通用链接"
    ]

    static func label(_ key: String, english: String? = nil) -> String {
        skyText(english ?? key, labels[key] ?? english ?? key)
    }
}

private struct RunEventRow: View {
    let action: GlideReport.Action
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                let kind = action.notice?.rawValue ?? action.kind.rawValue
                Text(ReportTerms.label(kind, english: kind.capitalized))
                    .font(.subheadline.weight(.medium))
                if let scroll = action.scroll { Text(ReportTerms.label(scroll.rawValue)).font(.caption) }
                Spacer()
                Text(String(format:"%.2f s",Double(action.atMs)/1000)).monospacedDigit()
            }
            if action.notice == nil {
                Text("\(ReportTerms.label(action.result.rawValue)) · \(action.durationMs) ms")
                if let link = action.link { Text(ReportTerms.label(link.rawValue, english: link.label)) }
                if let pickup = action.pickupMs, let service = action.serviceMs {
                    Text(skyText("Pickup \(pickup) ms · App service \(service) ms", "接收请求 \(pickup) ms · App 服务 \(service) ms"))
                }
                if let ms = action.screenMs { Text(skyText("Screen updated in \(ms) ms", "屏幕在 \(ms) ms 后更新")) }
                if action.timedOut == true { Text(skyText("Screen update timed out", "屏幕更新超时")).foregroundStyle(.orange) }
                if let delay = action.queueMs, delay > 0 { Text(skyText("Queued for \(delay) ms", "排队等待 \(delay) ms")) }
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
}
