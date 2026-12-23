// Modified by the SkyPhone CN project for the public 113 release.
// Modified for bilingual setup, pairing safety and local recovery guidance.
import DeviceHubMedia
import SwiftUI
import DeviceHubClient
import DeviceHubCore
import NetworkExtension
import Network
import UIKit
import UserNotifications

struct PhoneSetup: View {
    @Bindable var model: ProbeModel
    var continueToNotifications: (() -> Void)? = nil
    @State private var offerNotifications = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("glide.connectedOnce") private var returning = false
    @State private var journey = SetupJourney(emit: SkyPhoneAnalytics.setup)
    @Environment(\.scenePhase) private var phase
    @State private var stage: Stage = .welcome
    @State private var work: Task<Void,Never>?
    @State private var missingImage: DeviceSummary?
    @State private var preparingImage = false
    @State private var showingFeedback = false
    @State private var connectionSource: SetupJourney.ConnectionSource?
    @State private var phoneCheck: PhoneCheck?
    @State private var preparationStep: PreparationStep?
    @State private var issue = ""
    @State private var openSettings = false
    @State private var retryPair = false
    private enum DiscoveryStatus {
        case checking, visibleLocally, unavailable, notVisible, denied, stopped

        var message: String {
            switch self {
            case .checking: skyText("Checking the local network…", "正在检查本地网络…")
            case .visibleLocally: skyText("SkyPhone is visible on the local network. Check Developer Mode in Settings.", "已在本地网络发现 SkyPhone。请到「设置」查看「开发者模式」。")
            case .unavailable: skyText("SkyPhone couldn’t start discovery. Check Wi-Fi and Local Network access before retrying.", "无法搜索设备。请检查无线局域网连接和本地网络权限后重试。")
            case .notVisible: skyText("SkyPhone couldn’t find its pairing service. Check Wi-Fi and Local Network access before retrying.", "未找到 SkyPhone 的配对服务。请检查无线局域网连接和本地网络权限后重试。")
            case .denied: skyText("Local Network access is blocked. Open SkyPhone settings, turn on Local Network, then return and try again.", "本地网络权限已关闭。请打开 SkyPhone 的系统设置，允许访问「本地网络」后返回重试。")
            case .stopped: skyText("Discovery stopped. If Developer Mode is still missing, try again.", "已停止搜索。如果仍找不到「开发者模式」，请重试。")
            }
        }
    }
    @State private var discoveryStatus: DiscoveryStatus = .checking
    @State private var retriedDiscovery = false
    @State private var helpExpanded = false
    @State private var returningFromNetworkSettings = false
    @State private var needsReplacementCode = false
    @State private var handoff = SetupJourney.Handoff()
    @State private var refreshedCode = false
    @State private var showModeHelp = false
    // Only the user can confirm the switch. A Bonjour result is not that confirmation.
    @State private var completedModeStep = false
    @State private var modeDisabled = false
    @State private var tools = false

    enum Stage {
        case welcome, starting, reveal, preparingPairing, pair, pairing, expired, choose, finding, ready, failed
        var progress: Int {
            switch self {
            case .welcome, .starting: 1
            case .reveal, .preparingPairing: 2
            default: 3
            }
        }
    }

    private var waitingForPeer: Bool {
        guard stage == .pairing, model.pairing, model.pairingCode != nil,
              let attempt = model.pairingAttempt else { return false }
        return attempt.phase == .codeShown && attempt.failure == nil && !attempt.expired()
    }

    private func recordHandoff(_ phase: ScenePhase) {
        if phase == .background {
            if let event = handoff.leave(waitingForPeer: waitingForPeer) {
                journey.record(.handoff(event))
            }
            journey.record(.background)
        } else if phase == .active {
            journey.record(.resumed)
            let attempt = model.pairingAttempt
            let reachedPeer = attempt?.phase == .peerConnected || attempt?.phase == .saving ||
                attempt?.phase == .saved || attempt?.phase == .ready
            let expired = attempt?.failure == .backgroundDenied || attempt?.failure == .backgroundExpired || attempt?.failure == .timedOut ||
                attempt?.expired() == true
            if let event = handoff.resume(waitingForPeer: waitingForPeer, reachedPeer: reachedPeer, expired: expired) {
                journey.record(.handoff(event))
            }
        }
    }

    private var needsModeCheck: Bool {
        modeDisabled || (!returning && !completedModeStep && model.devices.isEmpty && !model.hasSession)
    }

    private var busy: Bool { [.starting,.reveal,.preparingPairing,.pairing,.finding].contains(stage) }
    private var pairingStep: Bool { stage == .pair || stage == .pairing }
    private var showingMode: Bool { stage == .reveal || (stage == .welcome && modeDisabled) }
    private var compactHeader: Bool { pairingStep || showingMode }
    private var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    private var appName: String { Bundle.main.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String ?? "SkyPhone" }
    private var title: String {
        switch stage {
        case .welcome:
            if modeDisabled { skyText("Turn on Developer Mode", "开启开发者模式") }
            else { returning ? skyText("Reconnect your iPhone", "重新连接 iPhone") : skyText("Give SkyPhone control", "允许 SkyPhone 控制手机") }
        case .reveal: discoveryStatus == .denied ? skyText("Allow Local Network", "允许访问本地网络") : skyText("Turn on Developer Mode", "开启开发者模式")
        case .preparingPairing: skyText("Preparing to pair", "正在准备配对")
        case .starting: skyText("Setting up SkyPhone", "正在设置 SkyPhone")
        case .pair: UIDevice.current.userInterfaceIdiom == .pad ? skyText("Pair this iPad", "与这台 iPad 配对") : skyText("Pair this iPhone", "与这台 iPhone 配对")
        case .pairing:
            model.pairingAttempt?.phase == .saving ? skyText("Saving pairing", "正在保存配对") :
                (model.pairingCode != nil ? (refreshedCode ? skyText("Your new pairing code", "新配对码") : skyText("Your pairing code", "配对码")) : skyText("Preparing your code", "正在生成配对码"))
        case .expired: skyText("Your code expired", "配对码已过期")
        case .choose: skyText("Which iPhone is this?", "你正在使用哪台 iPhone？")
        case .finding: preparingImage ? skyText("Preparing your iPhone", "正在准备 iPhone") : skyText("Checking your iPhone", "正在检查 iPhone")
        case .ready: skyText("You’re all set", "设置完成")
        case .failed: missingImage == nil ? skyText("Let’s try again", "请重试") : (preparationStep == nil ? skyText("Prepare phone control", "准备手机控制") : skyText("Preparation stopped", "准备已中断"))
        }
    }
    private var modeDetail: String { skyText("\(appName) needs this to control your \(deviceName).", "\(appName) 需要开启此选项才能控制你的 \(deviceName)。") }
    private var detail: String? {
        switch stage {
        case .welcome:
            if modeDisabled { return modeDetail }
            return returning ? skyText("SkyPhone will use your saved pairing. Keep your iPhone unlocked and Wi-Fi on.", "SkyPhone 将使用已保存的配对。请保持 iPhone 解锁并开启无线局域网。") : skyText("SkyPhone needs a local connection to see your screen and tap for you. You choose when to share with OpenAI.", "SkyPhone 通过本机连接读取屏幕并代你轻点。你可以决定何时开始与 OpenAI 共享屏幕。")
        case .reveal:
            return discoveryStatus == .denied ? skyText("SkyPhone needs access to find this iPhone.", "SkyPhone 需要此权限才能发现这台 iPhone。") : modeDetail
        case .preparingPairing: return nil
        case .starting:
            if model.localConnection.external {
                return skyText("Checking the current VPN. Keep this iPhone unlocked.", "正在检查当前 VPN，请保持 iPhone 解锁。")
            }
            return skyText("Allow the requests from iOS. You may need to enter your iPhone passcode.", "请按 iOS 提示授权。若系统要求输入设备密码，请输入 iPhone 的锁屏密码。")
        case .pair: return nil
        case .pairing:
            if model.pairingAttempt?.phase == .saving { return skyText("Finishing the connection. Keep this iPhone unlocked.", "正在完成连接，请保持 iPhone 解锁。") }
            return model.pairingCode == nil ? skyText("Stay here until your six-digit code appears.", "请停留在此页，等待六位配对码出现。") : nil
        case .expired: return skyText("The old code no longer works. You’ll need to pair again.", "旧配对码已失效，请重新配对。")
        case .choose: return skyText("Choose only the iPhone you’re holding.", "只选择你手中的这台 iPhone。")
        case .finding:
            if let phoneCheck { return phoneCheck.setupActivity + skyText("… Keep SkyPhone open and your iPhone unlocked.", "…请让 SkyPhone 留在前台，保持 iPhone 解锁。") }
            return preparingImage ? (preparationStep?.setupActivity ?? skyText("Connecting to your iPhone", "正在连接 iPhone")) + skyText("… Keep this screen open and your iPhone unlocked.", "…请停留在此页，保持 iPhone 解锁。") : skyText("Keep Wi-Fi on. SkyPhone is checking the screen and touch controls.", "请保持无线局域网开启。SkyPhone 正在检查屏幕和触控功能。")
        case .ready: return skyText("Your iPhone is connected. Screen sharing with OpenAI starts only when you start a live session.", "iPhone 已连接。只有在你开始实时会话后，屏幕才会与 OpenAI 共享。")
        case .failed: return issue
        }
    }
    private var symbol: String {
        switch stage {
        case .reveal where discoveryStatus == .denied: "network"
        case .welcome, .starting, .reveal: "lock.shield.fill"
        case .pair, .pairing: "gearshape.fill"
        case .ready: "checkmark"
        case .expired: "clock.arrow.circlepath"
        case .failed: "arrow.clockwise"
        default: "iphone"
        }
    }

    private var setupReport: String {
        let device = UIDevice.current
        let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "unknown"
        let vpn = model.localConnection.status == .connected ? "connected" : "not connected"
        let network = (stage == .reveal && discoveryStatus == .denied) || model.lastFailure == .localNetworkDenied ? "denied" : "unknown"
        return [
            "SkyPhone \(build), \(device.model), \(device.systemName) \(device.systemVersion)",
            "VPN now: \(vpn), local network permission: \(network)",
            connectionSource.map { "Connection source: " + $0.rawValue },
            phoneCheck.map { "Last check: " + $0.rawValue }, model.pairingSummary, journey.summary
        ].compactMap { $0 }.joined(separator:"\n")
    }

    @ViewBuilder private var reportButton: some View {
        if SendFeedback.endpoint != nil {
            Button(skyText("Report setup issue", "反馈设置问题")) { showingFeedback = true }
        } else {
            Link(skyText("Public GitHub issues", "查看 GitHub 公开反馈"), destination:SendFeedback.issuesURL)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing:20) {
                if stage != .ready && stage != .failed && !returning {
                    HStack(spacing:6) {
                        ForEach(1...3,id:\.self) { i in
                            Capsule().fill(i <= stage.progress ? Color.blue : Color.blue.opacity(0.14)).frame(height:5)
                        }
                    }.frame(width:116).accessibilityLabel(skyText("Step \(stage.progress) of 3", "第 \(stage.progress) 步，共 3 步"))
                }
                if stage != .pairing || model.pairingCode == nil {
                    Image(systemName:symbol).font(.system(size:compactHeader ? 25 : 36,weight:.medium))
                        .foregroundStyle(.white).frame(width:compactHeader ? 58 : 86,height:compactHeader ? 58 : 86)
                        .background(LinearGradient(colors:[.cyan,.blue,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing),in:Circle())
                        .shadow(color:.blue.opacity(0.2),radius:14,y:7).accessibilityHidden(true)
                }
                VStack(spacing:10) {
                    Text(title).font(.title.bold()).tracking(-0.6).accessibilityAddTraits(.isHeader)
                    if let detail {
                        Text(detail).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                }.multilineTextAlignment(.center)
                if busy && stage != .reveal && !(stage == .pairing && model.pairingCode != nil) { ProgressView().accessibilityLabel(title) }
                instructions
                if showingMode { buttons }
            }.padding(.horizontal,24).padding(.vertical,20).frame(maxWidth:.infinity)
        }
        // Start the code screen at the top even if the instructions were scrolled.
        .id(stage == .pairing)
        .background(LinearGradient(
            colors:[colorScheme == .dark ? Color.blue.opacity(0.15) : Color(red:0.9,green:0.95,blue:1),
                    Color(uiColor:.systemBackground)],
            startPoint:.top,endPoint:.bottom
        ).ignoresSafeArea())
        .safeAreaInset(edge:.bottom) {
            if !busy && !showingMode && stage != .choose && stage != .pair {
                VStack(spacing:12) { buttons }.frame(maxWidth:.infinity)
                    .padding(.horizontal,24).padding(.vertical,12)
            }
        }
        .navigationTitle(skyText("Phone setup", "手机设置")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.cancellationAction) {
                Button((busy && stage != .reveal) || stage == .choose ? skyText("Cancel", "取消") : skyText("Close", "关闭")) {
                    journey.record(.exited)
                    if stage == .reveal { endDiscovery() }
                    else if busy || stage == .choose { disconnect() }
                    dismiss()
                }
            }
            if !busy && (model.hasSession || !model.devices.isEmpty || model.localConnection.status == .connected) {
                ToolbarItem(placement:.primaryAction) {
                    Menu {
                        if model.hasSession || model.agentRun != nil {
                            Button(skyText("Other controls", "其他控制选项"),systemImage:"slider.horizontal.3") { tools = true }
                        }
                        if model.hasSession || model.localConnection.status == .connected {
                            Button(model.localConnection.external ? skyText("Stop phone control", "停止手机控制") : skyText("Disconnect", "断开连接"),systemImage:"power",role:.destructive) { disconnect() }
                        }
                        if !model.devices.isEmpty {
                            Button(skyText("Pair again", "重新配对"),systemImage:"arrow.clockwise") { journey.record(.recovery(.pairAgain)); begin(forcePair:true) }
                        }
                    } label: { Image(systemName:"ellipsis.circle") }.accessibilityLabel(skyText("More options", "更多选项"))
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .onChange(of: phase) { _, phase in
            recordHandoff(phase)
            if phase == .active && returningFromNetworkSettings && stage == .reveal && discoveryStatus == .denied {
                returningFromNetworkSettings = false
                retryDiscovery(.discoveryRetry)
            }
        }
        .onDisappear {
            if !showModeHelp && !tools && !showingFeedback { journey.record(.exited) }
            if stage == .reveal { endDiscovery() }
        }
        .task {
            guard continueToNotifications != nil, !returning, SessionNotifications.preferred else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            offerNotifications = settings.authorizationStatus == .notDetermined
        }
        .onAppear {
            journey.start(returning:returning)
            guard stage == .welcome else { return }
            guard !modeDisabled else { return }
            if model.phoneReady { journey.record(.step(.ready)); stage = .ready }
            else if model.localConnection.status == .connected && model.initialized && !model.hasSession {
                if model.devices.isEmpty { showUnpairedSetup() }
                else if model.devices.count > 1 || (UserDefaults.standard.string(forKey:"glide.lastPhone").map { saved in
                    !model.devices.contains { $0.id.rawValue == saved }
                } ?? false) { journey.record(.step(.choose)); stage = .choose }
            }
            else if model.agentRun != nil { tools = true }
        }
        .onChange(of:model.phoneReady) { _, ready in
            if stage == .ready && !ready && !tools { stage = .welcome }
        }
        .sheet(isPresented:$showingFeedback) {
            if let endpoint = SendFeedback.endpoint {
                NavigationStack {
                    SendFeedback(endpoint:endpoint, pairingSummary:setupReport, diagnostics:true)
                        .toolbar {
                            ToolbarItem(placement:.cancellationAction) {
                                Button(skyText("Close", "关闭")) { showingFeedback = false }
                            }
                        }
                }
            }
        }
        .sheet(isPresented:$showModeHelp) {
            NavigationStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:16) {
                        Text(skyText("Check this \(deviceName) first", "先检查这台 \(deviceName)")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        item("wifi", skyText("Check Wi-Fi", "检查无线局域网"),
                             skyText("In Settings → Wi-Fi, turn on Wi-Fi and join a network.",
                                     "在「设置 → 无线局域网」中打开无线局域网并接入网络。"))
                        item("network", skyText("Allow Local Network access", "允许访问本地网络"),
                             skyText("In Settings → Privacy & Security → Local Network, turn on \(appName).",
                                     "进入「设置 → 隐私与安全性 → 本地网络」，打开 \(appName) 的开关。"))
                        primary(skyText("Try again on this \(deviceName)", "在这台 \(deviceName) 上重试")) {
                            showModeHelp = false
                            retryDiscovery(.retryAfterHelp)
                        }
                        Divider()
                        Text(skyText("Optional Mac setup", "也可以借助 Mac 设置")).font(.title.bold()).accessibilityAddTraits(.isHeader)
                        item("1.circle.fill", skyText("Connect your \(deviceName)", "连接 \(deviceName)"),
                             skyText("Connect by cable to a trusted Mac with Xcode installed. Tap Trust if prompted.",
                                     "用数据线连接已安装 Xcode 且你信任的 Mac。若系统提示，请轻点「信任」。"))
                        item("2.circle.fill", skyText("Start pairing in Xcode", "在 Xcode 中开始配对"),
                             skyText("Choose Xcode → Open Developer Tool → Device Hub. Select your \(deviceName) and click Pair if shown.",
                                     "打开 Xcode → Open Developer Tool → Device Hub，选择你的 \(deviceName)。如有 Pair 按钮，点按它。"))
                        item("3.circle.fill", skyText("Check Settings again", "再次检查设置"),
                             skyText("On your \(deviceName), reopen Settings → Privacy & Security and look for Developer Mode.",
                                     "在 \(deviceName) 上重新打开「设置 → 隐私与安全性」，查看是否出现「开发者模式」。"))
                        Link(skyText("Apple’s Developer Mode guide", "Apple 开发者模式指南"),destination:URL(string:"https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device")!)
                            .font(.subheadline.weight(.semibold)).frame(minHeight:44)
                    }.padding(24)
                }
                .navigationTitle(skyText("Developer Mode missing?", "找不到开发者模式？")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(skyText("Done", "完成")) { showModeHelp = false } }
            }.presentationDetents([.large])
        }
        .sheet(isPresented:$tools,onDismiss:{ stage = model.phoneReady ? .ready : .welcome }) {
            NavigationStack {
                ScrollView { GlidePanel(model:model).padding() }
                    .navigationTitle(skyText("Other controls", "其他控制选项")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button(skyText("Done", "完成")) { tools = false } }
            }
        }
    }

    @ViewBuilder private var instructions: some View {
        switch stage {
        case .welcome where modeDisabled:
            developerModeInstructions
        case .welcome, .starting:
            VStack(spacing:18) {
                if model.localConnection.external {
                    item("shield", skyText("Keep your current VPN", "沿用当前 VPN"),
                         skyText("In Shadowrocket, turn on Include Route 10.7.0.1/32 under Settings → Other and reconnect. Continue to check the local route without starting a second VPN.",
                                 "在小火箭的「设置 → 其它」开启「包含路由 10.7.0.1/32」后重连原节点。点「继续」会检查本机回环，不会启动第二个 VPN。"))
                } else {
                item("shield", skyText("VPN configuration", "VPN 配置"),
                     skyText("Tap Allow for local phone control. SkyPhone can replace your current VPN. If you need it for ChatGPT, live sessions may fail. Use a network where ChatGPT works without another VPN. Other internet traffic stays outside SkyPhone.",
                             "轻点「允许」以启用本机控制。SkyPhone 的本地 VPN 只用于控制设备，可能会断开原有 VPN。如果 ChatGPT 依赖原有 VPN，实时会话可能无法连接。"))
                }
                item("network", skyText("Local network", "本地网络"),
                     skyText("Tap Allow so SkyPhone can find this iPhone.",
                             "轻点「允许」，让 SkyPhone 能发现这台 iPhone。"))
            }.card()
        case .reveal where discoveryStatus == .denied:
            VStack(alignment:.leading,spacing:16) {
                item("1.circle.fill", skyText("Turn on Local Network", "开启本地网络权限"),
                     skyText("Use the button below to open SkyPhone’s settings.",
                             "轻点下方按钮，打开 SkyPhone 的系统设置。"))
                Divider()
                item("2.circle.fill", skyText("Come back to SkyPhone", "返回 SkyPhone"),
                     skyText("We’ll check again when you return.",
                             "返回后会自动重新检查。"))
            }.card()
        case .reveal:
            developerModeInstructions
        case .expired:
            VStack(alignment:.leading,spacing:14) {
                item("1.circle.fill", skyText("Get a new code", "获取新配对码"),
                     skyText("Tap the button below and wait for your new six-digit code.",
                             "轻点下方按钮，等待新的六位配对码出现。"))
                item("2.circle.fill", skyText("Return to Settings", "返回系统设置"),
                     skyText("Tap “Pair with SkyPhone” under Other Devices in Developer Mode. Use the new code only when asked for a pairing code.",
                             "在「开发者模式」底部的「其他设备」中，再次轻点带有 SkyPhone 的配对选项。只有系统要求输入配对码时，才输入新码。"))
            }.card()
        case .pair, .pairing:
            if let code = model.pairingCode, stage == .pairing {
                VStack(spacing:8) {
                    item("lock.fill", skyText("If you see “Enter Passcode”", "看到「输入密码」时"),
                         skyText("Use your \(deviceName) unlock passcode. Entering the pairing code here could lock your device.",
                                 "只输入 \(deviceName) 的锁屏密码。请勿在此处输入配对码，以免设备被锁定。"))
                    Divider()
                    Text(skyText("Only when asked for a pairing code", "仅当系统要求「配对码」时，输入下方六位数字"))
                        .font(.headline).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                    Text(verbatim:code)
                        .font(.system(size:40,weight:.bold,design:.monospaced))
                        .tracking(4).minimumScaleFactor(0.65).lineLimit(1)
                        .foregroundStyle(.blue)
                    if model.pairingAttempt?.phase == .peerConnected {
                        Text(skyText("Settings connected. Return here when pairing is complete.", "已连接到系统设置。配对完成后请返回这里。"))
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else if handoff.offerHelp && waitingForPeer {
                        Text(skyText("Still waiting for Settings. Reopen Developer Mode and scroll down to “Pair with SkyPhone”. If SkyPhone isn’t listed, restart pairing below for a new code.", "正在等待系统设置。重新打开「开发者模式」，在底部「其他设备」中轻点带有 SkyPhone 的配对选项。若未找到，请在下方重新开始配对。"))
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    } else if refreshedCode {
                        Text(skyText("In Settings, select “Pair with SkyPhone” again.", "返回「开发者模式」，在「其他设备」中再次轻点 SkyPhone。"))
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }.card()
            }
            if stage == .pair {
                VStack(alignment:.leading,spacing:16) {
                    item("1.circle.fill", skyText("Get Settings ready", "先打开系统设置"),
                         skyText("Open Settings → Privacy & Security → Developer Mode, then come back here.",
                                 "进入「设置 → 隐私与安全性 → 开发者模式」，再切回这里。"))
                    Divider()
                    item("2.circle.fill", skyText("Start pairing", "开始配对"),
                         skyText("Remember the six digits. In Settings, scroll to the bottom of Developer Mode and tap “Pair with SkyPhone” under Other Devices.",
                                 "记住六位配对码。切回「开发者模式」，滑到页面底部，在「其他设备」中轻点带有 SkyPhone 的配对选项。"))
                }.card()
                Label {
                    Text(skyText("“Enter Passcode” means your usual \(deviceName) unlock passcode.", "看到「输入密码」时，请使用 \(deviceName) 的锁屏密码。仅在明确要求输入配对码时，才使用六位配对码。")).font(.subheadline.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                } icon: { Image(systemName:"lock.fill").foregroundStyle(.orange) }
                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12)
                primary(skyText("Start pairing", "开始配对")) { pair() }
                Button(skyText("Developer Mode missing?", "找不到开发者模式？")) { retryDiscovery(.pairingModeMissing) }
                    .font(.subheadline.weight(.medium)).tint(.secondary).frame(minHeight:44)
            } else if model.pairingCode != nil {
                VStack(alignment:.leading,spacing:12) {
                    item("gearshape.fill", skyText("Switch to Settings now", "现在切回系统设置"),
                         skyText("Scroll to Other Devices at the bottom of Developer Mode. Tap “Pair with SkyPhone”.",
                                 "滑到「开发者模式」底部，在「其他设备」中轻点「Pair with SkyPhone」（与 SkyPhone 配对）。"))
                    Button(skyText("Developer Mode missing?", "找不到开发者模式？")) { retryDiscovery(.pairingModeMissing) }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight:44).padding(.leading,38)
                        .accessibilityHint(skyText("Tries to make Developer Mode appear in Settings.", "尝试在系统设置中显示开发者模式。"))
                }.card()

                Button(skyText("Restart pairing", "重新开始配对")) {
                    Task { @MainActor in
                        // Recheck at cancellation time. Saving may have started since the tap.
                        guard stage == .pairing, model.pairing, !model.pairedNow,
                              model.pairingAttempt?.canRetryDeveloperMode == true else { return }
                        journey.record(.recovery(.restartPairing))
                        work?.cancel()
                        stage = .starting
                        // Let the old host release its listener before advertising again.
                        await model.cancelPairing()
                        guard stage == .starting, !Task.isCancelled else { return }
                        pair(refreshed:true)
                    }
                }.buttonStyle(.bordered)
            }
        case .choose:
            ForEach(model.devices) { device in
                Button(device.name) { work = Task { await find(device) } }.buttonStyle(.bordered)
            }
        case .ready:
            VStack(spacing:16) {
                item("checkmark.circle.fill", skyText("Screen connected", "屏幕已连接"),
                     skyText("SkyPhone can see this iPhone locally.",
                             "SkyPhone 已能通过本机连接读取这台 iPhone 的屏幕。"))
                item("hand.tap.fill", skyText("Touch controls ready", "触控已就绪"),
                     skyText("Return to SkyPhone during a live session to stop it.",
                             "如需停止实时会话，请返回 SkyPhone 结束会话。"))
            }.card()
        default: EmptyView()
        }
    }

    private var developerModeInstructions: some View {
        VStack(alignment:.leading,spacing:12) {
            if retriedDiscovery {
                item("1.circle.fill", skyText("Check Settings again", "再次检查设置"),
                     skyText("Back out to the main Settings screen. Reopen Settings → Privacy & Security → Developer Mode. Turn it on and follow the prompts.",
                             "退回系统「设置」首页，重新进入「隐私与安全性 → 开发者模式」，打开开关并按提示操作。"))
            } else {
                item("1.circle.fill", skyText("Open Settings", "打开系统设置"),
                     skyText("Go to Privacy & Security → Developer Mode. Turn it on and follow the prompts.",
                             "进入「隐私与安全性 → 开发者模式」，打开开关并按提示操作。"))
            }
            if !modeDisabled {
                Button {
                    withAnimation { helpExpanded.toggle() }
                    if helpExpanded { retryDiscovery(.discoveryHelpExpanded) }
                } label: {
                    HStack {
                        Text(skyText("Developer Mode not showing?", "设置里没有开发者模式？"))
                        Spacer(minLength:4)
                        Image(systemName:"chevron.right")
                            .rotationEffect(.degrees(helpExpanded ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight:44)
                    .contentShape(Rectangle())
                }
                .font(.subheadline.weight(.semibold))
                .padding(.leading,38)
                .accessibilityValue(helpExpanded ? skyText("Expanded", "已展开") : skyText("Collapsed", "已收起"))
                .accessibilityHint(helpExpanded ? skyText("Hides help.", "隐藏帮助。") : skyText("Shows help and tries to reveal Developer Mode in Settings.", "显示帮助并尝试让系统设置显示开发者模式。"))
                if helpExpanded {
                    VStack(spacing:8) {
                        HStack {
                            if discoveryStatus == .checking { ProgressView().controlSize(.small) }
                            Text(discoveryStatus.message)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        Button(skyText("Still missing?", "仍然找不到？")) {
                            journey.record(.recovery(.macHelp))
                            showModeHelp = true
                        }
                        .frame(minHeight:44)
                        .accessibilityHint(skyText("Shows Wi-Fi, Local Network and optional Mac steps.", "查看无线局域网、本地网络和借助 Mac 设置的步骤。"))
                        Button(action:{ retryDiscovery(.discoveryRetry) }) {
                            Label(skyText("Try showing Developer Mode again", "再次尝试显示开发者模式"),systemImage:"arrow.clockwise")
                                .multilineTextAlignment(.center)
                                .frame(maxWidth:.infinity,minHeight:36)
                        }
                        .buttonStyle(.bordered)
                        .disabled(discoveryStatus == .checking)
                        reportButton
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            Divider()
            item("2.circle.fill",skyText("Return to \(appName)", "返回 \(appName)"), needsReplacementCode
                 ? skyText("Your previous code expired. Once Developer Mode is on, tap Get a new code.", "原配对码已失效。开启开发者模式后，轻点「获取新配对码」。")
                 : skyText("Tap Continue once Developer Mode is on.", "开启开发者模式后，轻点「继续」。"))
            if modeDisabled { reportButton }
        }.card()
    }

    private var appSettingsButton: some View {
        Button(skyText("Open SkyPhone settings", "打开 SkyPhone 的系统设置")) {
            journey.record(.recovery(.openSettings))
            UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!)
        }
    }

    private func retryDiscovery(_ source: SetupJourney.Recovery) {
        if stage == .pairing {
            guard model.pairing, !model.pairedNow, model.pairingCode != nil,
                  model.pairingAttempt?.canRetryDeveloperMode == true else { return }
            // A fresh pairing host owns a different challenge. Do not count
            // deliberate Developer Mode recovery as abandoning setup.
            model.pairingFailed(.developerModeRetry)
            needsReplacementCode = true
        }
        journey.record(.recovery(source))
        retriedDiscovery = true
        helpExpanded = true
        reveal()
    }

    private func item(_ icon:String,_ name:String,_ body:String) -> some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:icon).font(.title3).foregroundStyle(.blue).frame(width:26)
            VStack(alignment:.leading,spacing:4) {
                Text(name).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    @ViewBuilder private var buttons: some View {
        switch stage {
        case .welcome where modeDisabled:
            primary(skyText("Continue", "继续")) { journey.record(.step(.continued)); continueAfterModeCheck() }
        case .reveal where discoveryStatus == .denied:
            primary(skyText("Open SkyPhone Settings", "打开 SkyPhone 的系统设置")) {
                returningFromNetworkSettings = true
                journey.record(.recovery(.openSettings))
                UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) { opened in
                    if !opened { returningFromNetworkSettings = false }
                }
            }
            Menu {
                Button(skyText("Try again", "重试")) { retryDiscovery(.discoveryRetry) }
                Button(skyText("Developer Mode help", "开发者模式帮助")) { journey.record(.recovery(.macHelp)); showModeHelp = true }
                reportButton
            } label: {
                Label(skyText("Need help?", "需要帮助？"),systemImage:"questionmark.circle").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).frame(minHeight:44)
            }.tint(.secondary)
        case .reveal:
            primary(needsReplacementCode ? skyText("Get a new code", "获取新配对码") : skyText("Continue", "继续")) {
                journey.record(.step(.continued))
                if needsReplacementCode { journey.record(.recovery(.newCodeRequested)) }
                endDiscovery(continueSetup:true)
            }
        case .welcome:
            primary(returning ? skyText("Reconnect", "重新连接") : skyText("Continue", "继续")) { begin() }
        case .expired:
            primary(skyText("Get a new code", "获取新配对码")) {
                guard stage == .expired, !model.pairedNow else { return }
                journey.record(.recovery(.newCodeRequested))
                pair(refreshed:true)
            }
        case .ready:
            if offerNotifications, let continueToNotifications {
                primary(skyText("Continue", "继续"), action:continueToNotifications)
            } else {
                primary(skyText("Done", "完成")) { dismiss() }
            }
        case .failed:
            if let phone = missingImage {
                primary(preparationStep == nil ? skyText("Prepare iPhone", "准备 iPhone") : skyText("Retry preparation", "重新准备")) {
                    journey.record(.recovery(.preparePhone))
                    work = Task { await find(phone, prepareImage:true) }
                }
                Button(skyText("Check again without downloading", "仅重新检查，暂不下载")) { journey.record(.recovery(.checkWithoutDownload)); begin() }
            } else {
                if openSettings { appSettingsButton }
                if phoneCheck == .discovery && connectionSource == .saved && !retryPair {
                    Button(skyText("Pair again", "重新配对")) {
                        journey.record(.recovery(.pairAgain))
                        begin(forcePair:true)
                    }.frame(minHeight:44)
                }
                primary(retryPair ? (connectionSource == .saved ? skyText("Pair again", "重新配对") : skyText("Get a new code", "获取新配对码")) : skyText("Try again", "重试")) {
                    journey.record(.recovery(retryPair ? .pairAgain : .retry))
                    begin(forcePair:retryPair)
                }
            }
            reportButton
        default: EmptyView()
        }
    }

    private func primary(_ text:String, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(text).font(.headline).frame(maxWidth:.infinity,minHeight:56)
                .foregroundStyle(.white).background(Color(red:0.14,green:0.35,blue:0.88),in:RoundedRectangle(cornerRadius:20))
        }.disabled(model.closing)
    }

    private func showUnpairedSetup() {
        if needsModeCheck {
            helpExpanded = false
            retriedDiscovery = false
            reveal()
        } else {
            journey.record(.step(.pair))
            stage = .pair
        }
    }

    // Publication alone doesn't
    // confirm local visibility, and neither signal tells us the iOS switch state.
    private func reveal() {
        let previous = work
        previous?.cancel()
        discoveryStatus = .checking
        journey.record(.step(.mode))
        stage = .reveal
        work = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await model.cancelPairing()
            guard !Task.isCancelled else { return }
            await model.prepare()
            guard !Task.isCancelled else { return }
            // Saved devices can load asynchronously during first preparation.
            if !retriedDiscovery && !needsModeCheck {
                stage = .welcome
                return
            }
            guard model.canStart, let name = try? await model.pairingServiceName(),
                  !Task.isCancelled, model.canStart else {
                if !Task.isCancelled {
                    journey.record(.blocked(.discoveryUnavailable))
                    discoveryStatus = .unavailable
                    helpExpanded = true
                }
                return
            }
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-simulateDiscoveryDenied") {
                showDiscoveryDenial()
                return
            }
            #endif
            let parameters = NWParameters.tcp
            parameters.includePeerToPeer = true
            let browser = NWBrowser(for: .bonjour(type:"_remotepairing-pairable-host._tcp", domain:"local."), using:parameters)
            browser.start(queue:.main)
            defer { browser.cancel() }
            model.startPairing(discoveryOnly:true)
            var visibleLocally = false
            let start = ContinuousClock.now
            while model.pairing && !Task.isCancelled {
                // An empty browse alone says nothing about permission.
                switch browser.state {
                case .waiting(.dns(-65570)), .failed(.dns(-65570)):
                    showDiscoveryDenial()
                    await model.cancelPairing()
                    return
                default: break
                }
                if !visibleLocally && model.advertising && browser.browseResults.contains(where: {
                    guard case let .service(found, _, _, _) = $0.endpoint else { return false }
                    return found == name
                }) {
                    discoveryStatus = .visibleLocally
                    visibleLocally = true
                    journey.record(.step(.visible))
                }
                if start.duration(to:.now) > .seconds(visibleLocally ? 120 : 20) { break }
                do { try await Task.sleep(for:.milliseconds(200)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            let denied = model.lastFailure == .localNetworkDenied
            await model.cancelPairing()
            guard !Task.isCancelled else { return }
            if denied {
                showDiscoveryDenial()
            } else if visibleLocally {
                discoveryStatus = .stopped
            } else {
                journey.record(.blocked(.discoveryNotVisible))
                discoveryStatus = .notVisible
                helpExpanded = true
            }
        }
    }

    private func showDiscoveryDenial() {
        journey.record(.blocked(.localNetworkDenied))
        discoveryStatus = .denied
        helpExpanded = true
    }

    private func continueAfterModeCheck() {
        retriedDiscovery = false
        if needsReplacementCode {
            needsReplacementCode = false
            begin(forcePair:true, refreshed:true)
        } else if modeDisabled {
            modeDisabled = false
            begin()
        } else {
            completedModeStep = true
            if (simulatedVPN || model.localConnection.status == .connected) && model.initialized && model.devices.isEmpty {
                showUnpairedSetup()
            } else {
                // Recheck the tunnel if Settings interrupted the connection.
                begin()
            }
        }
    }

    private func endDiscovery(continueSetup:Bool = false) {
        let previous = work
        previous?.cancel()
        stage = .preparingPairing
        work = Task {
            await previous?.value
            await model.cancelPairing()
            guard !Task.isCancelled else { return }
            if continueSetup { continueAfterModeCheck() } else { stage = .welcome }
        }
    }

    private func disconnect() {
        work?.cancel()
        model.clearVPNWarning()
        model.localConnection.disconnect()
        stage = .welcome
        work = Task { await model.stop() }
    }

    private var simulatedVPN: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-simulateSetupVPN") { return true }
        #endif
        return false
    }

    private func begin(forcePair:Bool = false, refreshed:Bool = false) {
        phoneCheck = nil
        connectionSource = nil
        preparationStep = nil
        missingImage = nil
        stage = .starting
        openSettings = false
        retryPair = false
        // A timeout is shown immediately. Serialize a subsequent retry with
        // the previous transport shutdown, even when disconnect takes time.
        let previous = work
        work = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            if model.hasSession || model.agentRun != nil || model.initialized { await model.stop() }
            guard !Task.isCancelled else { return }
            journey.record(.step(.vpn))
            do {
                if !simulatedVPN { try await model.connectLocalVPN() }
            }
            catch {
                if !Task.isCancelled { journey.record(.blocked(.vpnFailed)); fail(model.localConnection.lastFailure?.message ?? skyText("Allow SkyPhone to add a VPN configuration. If another VPN is active, pause it first.", "请允许 SkyPhone 添加 VPN 配置。若其他 VPN 正在运行，请先确认可以断开它，再暂停并重试。")) }
                return
            }
            guard !Task.isCancelled else { return }
            journey.record(.step(.connected))
            await model.prepare()
            guard !Task.isCancelled else { return }
            guard model.initialized else { journey.record(.blocked(.networkUnavailable)); fail(skyText("Turn on Wi-Fi and allow Local Network in SkyPhone’s settings.", "请打开无线局域网，并在 SkyPhone 的系统设置中允许访问「本地网络」。"),settings:true); return }
            model.startDiscovery()
            if forcePair {
                // Only an explicit request for a replacement code may skip the walkthrough.
                if refreshed { pair(refreshed:true) }
                else { journey.record(.step(.pair)); stage = .pair }
            }
            else if model.devices.isEmpty { showUnpairedSetup() }
            else if model.devices.count == 1 { await find(model.devices[0]) }
            else { journey.record(.step(.choose)); stage = .choose }
        }
    }

    private func pair(refreshed: Bool = false) {
        handoff = SetupJourney.Handoff()
        refreshedCode = refreshed
        journey.record(.step(.pairing))
        stage = .pairing
        guard model.canStart else { journey.record(.blocked(.busy)); fail(skyText("Please wait a moment and try again.", "请稍等片刻后重试。"),pair:true); return }
        model.startPairing(journey:journey)
        work = Task {
            while model.pairing {
                guard !Task.isCancelled else { return }
                if model.pairingAttempt?.expired() == true {
                    model.pairingFailed(.timedOut)
                    await model.cancelPairing()
                    break
                }
                do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            guard model.pairedNow, let selected = model.justPairedDevice else {
                // A lost acknowledgement can leave a usable record. Re-enter normal
                // discovery first instead of forcing a second pairing over it.
                if model.needsPairingSaveRecovery {
                    journey.record(.blocked(.pairingRejected))
                    fail(skyText("SkyPhone couldn’t confirm the pairing was saved. Keep this iPhone unlocked and tap Try again to check for a saved pairing.", "暂时无法确认配对是否已保存。请保持 iPhone 解锁，轻点「重试」检查已有的配对。"))
                    return
                }
                switch model.pairingAttempt?.failure {
                case .backgroundDenied, .backgroundExpired:
                    let denied = model.pairingAttempt?.failure == .backgroundDenied
                    journey.record(.blocked(denied ? .backgroundDenied : .backgroundExpired))
                    // Only replace an issued challenge, never a pending keychain write.
                    guard model.pairingAttempt?.canRefreshCode == true else {
                        fail(skyText("Pairing was interrupted. Try pairing again.", "配对已中断，请重新配对。"),pair:true)
                        return
                    }
                    stage = .expired
                case .timedOut:
                    journey.record(.blocked(model.pairingAttempt?.phase == .starting ? .codeTimeout : .pairingTimeout))
                    if model.pairingAttempt?.canRefreshCode == true { stage = .expired; return }
                    fail(model.pairingAttempt?.phase == .starting
                         ? skyText("SkyPhone couldn’t start pairing. Check Wi-Fi and Local Network access, then try again.", "无法开始配对。请检查无线局域网连接和本地网络权限后重试。")
                         : skyText("Pairing timed out. Get a new code, then select SkyPhone again in Developer Mode.", "配对超时。请获取新配对码，再到「开发者模式」中选择 SkyPhone。"),pair:true)
                case .connectionLost, .secureConnectionFailed:
                    journey.record(.blocked(model.pairingAttempt?.failure == .connectionLost ? .connectionLost : .secureConnectionFailed))
                    fail(skyText("The connection closed before pairing finished. Keep Wi-Fi on and select SkyPhone again with a new code.", "配对完成前连接已断开。请保持无线局域网开启，获取新配对码后再次选择 SkyPhone。"),pair:true)
                case .incorrectCode:
                    journey.record(.blocked(.incorrectCode))
                    fail(skyText("That code didn’t match. Select SkyPhone again. Use the new six digits only when asked for a pairing code.", "配对码不匹配。请重新选择 SkyPhone，仅在系统提示输入配对码时输入新的六位数字。"),pair:true)
                default:
                    explain(skyText("Pairing didn’t finish. Get a new code and select SkyPhone again in Developer Mode.", "配对未完成。请获取新配对码，再到「开发者模式」中选择 SkyPhone。"),pair:true)
                }
                return
            }
            await find(selected, justPaired:true)
        }
    }

    private func find(_ selected: DeviceSummary, prepareImage: Bool = false, justPaired: Bool = false) async {
        preparationStep = nil
        missingImage = nil
        phoneCheck = nil
        let source: SetupJourney.ConnectionSource = prepareImage ? .preparation : (justPaired ? .newPairing : .saved)
        connectionSource = source
        preparingImage = prepareImage
        defer {
            preparingImage = false
        }
        journey.record(.step(.finding))
        if prepareImage { journey.record(.step(.prepare)) }
        while model.backgrounded {
            do { try await Task.sleep(for:.milliseconds(200)) } catch { return }
        }
        stage = .finding
        do {
            try Task.checkCancellation()
            try await model.waitForPhone(selected, preparingImage:prepareImage, savedPairing:source == .saved, check: { check in
                phoneCheck = check
                journey.record(.step(check.diagnosticStep))
            }) { step in
                phoneCheck = nil
                preparationStep = step
                journey.record(.step(step.diagnosticStep))
            }
            guard !Task.isCancelled else { return }
            if justPaired { model.pairingAdvanced(.ready) }
            journey.record(.step(.ready))
            returning = true
            stage = .ready
            return
        } catch let issue as DiscoveryIssue {
            guard !Task.isCancelled else { return }
            if justPaired { model.pairingFailed(.connectionFailed) }
            let reason: SetupJourney.Reason = switch issue {
            case .localNetworkDenied: .localNetworkDenied
            case .vpnDisconnected: .vpnFailed
            case .verificationRejected: .authenticationFailed
            case .verificationFailed: .secureConnectionFailed
            case .browserStopped: .discoveryUnavailable
            case .noResponse: source.discoveryFailure
            }
            journey.record(.blocked(reason))
            fail(skyMessage(model.localConnection.guidance(issue)), settings:issue == .localNetworkDenied || issue == .noResponse,
                 pair:issue == .verificationRejected)
            return
        } catch GlideReconnectError.busy {
            if justPaired { model.pairingFailed(.connectionFailed) }
            journey.record(.blocked(.busy))
            // The active preparation owns its connection and consent.
            fail(skyText("Phone control is busy. Wait for preparation to finish and try again.", "手机控制正忙，请等准备完成后重试。"))
            return
        } catch {
            guard !Task.isCancelled else { return }
        }
        let failure = model.lastFailure
        if failure == nil, let check = phoneCheck, check != .discovery {
            if justPaired { model.pairingFailed(.connectionFailed) }
            journey.record(.blocked(check.failure))
            fail(check.setupActivity + skyText(" timed out. ", "超时。") + check.setupRecovery, settings:true)
            if model.hasSession || model.connecting { await model.stop() }
            return
        }
        if model.hasSession || model.connecting { await model.stop() }
        guard !Task.isCancelled else { return }
        let disclosure = skyText("SkyPhone downloads Apple’s developer image (21 MB) from GitHub or jsDelivr, verifies it, and sends device identifiers to Apple for signing. If an old image is registered but no longer mounted, SkyPhone replaces it.", "SkyPhone 将从 GitHub 或 jsDelivr 下载 Apple 开发者镜像（21 MB），校验文件并将设备标识符发送给 Apple 以申请签名。如果旧镜像已注册但不再挂载，SkyPhone 会将其替换。")
        // Discovery precedes connect(), which resets lastFailure. An earlier
        // attempt's transport error cannot explain this discovery timeout.
        if phoneCheck == .discovery {
            if justPaired { model.pairingFailed(.connectionFailed) }
            journey.record(.blocked(source.discoveryFailure))
            let hint = source == .saved ? skyText("If you removed SkyPhone in Developer Mode, tap Pair again for a new code. Otherwise, check Wi-Fi and Local Network access and try again.", "如果你在「开发者模式」中移除了 SkyPhone，请轻点「重新配对」获取新码。否则，请检查无线局域网连接和本地网络权限后重试。") : PhoneCheck.discovery.setupRecovery
            fail(skyText("SkyPhone couldn’t find your paired iPhone. ", "未找到已配对的 iPhone。") + hint, settings:true)
            return
        }
        if let step = preparationStep,
           offersPhonePreparation(failure) ||
           failure == .connectionLost || failure == .deviceOffline || failure == nil {
            missingImage = selected
            journey.record(.blocked(step.diagnosticFailure))
            fail(step.setupActivity + "\n" + step.setupRecovery + "\n\n" + disclosure)
            return
        }
        if offersPhonePreparation(failure) {
            if justPaired { model.pairingFailed(.developerImage) }
            journey.record(.blocked(failure == .developerImageIncompatible ? .imageIncompatible : .imageRequired))
            missingImage = selected
            let reason = failure == .developerImageIncompatible
                ? skyText("SkyPhone couldn’t start screen and touch control. Tap Prepare iPhone to check for an existing image first.", "无法启动屏幕和触控功能。请轻点「准备 iPhone」，先检查是否已有可用的开发者镜像。")
                : skyText("Prepare “\(selected.name)” for screen and touch control.", "为「\(selected.name)」准备屏幕和触控功能。")
            fail(reason + "\n\n" + disclosure)
            return
        }
        if justPaired { model.pairingFailed(.connectionFailed) }
        explain(skyText("SkyPhone couldn’t reach this iPhone. Keep Wi-Fi on, unlock your phone and check Local Network in SkyPhone’s settings.", "无法连接这台 iPhone。请保持无线局域网开启，解锁手机，并检查 SkyPhone 的本地网络权限。"),settings:true)
    }

    private func fail(_ text:String,settings:Bool = false,pair:Bool = false) {
        issue = text; openSettings = settings; retryPair = pair; stage = .failed
    }

    private func explain(_ fallback:String,settings:Bool = false,pair:Bool = false) {
        let reason: SetupJourney.Reason = switch model.lastFailure {
        case .localNetworkDenied: .localNetworkDenied
        case .developerModeDisabled: .developerModeDisabled
        case .connectionLost: .connectionLost
        case .secureConnectionFailed: .secureConnectionFailed
        case .deviceOffline: .deviceOffline
        case .deviceLocked: .deviceLocked
        case .deviceBusy: .busy
        case .developerImageUnavailable: .imageRequired
        case .developerImageIncompatible: .imageIncompatible
        case .needsPairing: .needsPairing
        case .pairingTimedOut: .pairingTimeout
        case .pairingRejected: .pairingRejected
        case .incorrectPairingCode: .incorrectCode
        case .corruptPairingRecord: .corruptRecord
        case .peerAuthenticationFailed: .authenticationFailed
        case .decoderFailed, .mediaStalled: .mediaFailed
        default: pair ? .pairingFailed : .phoneUnreachable
        }
        journey.record(.blocked(reason))
        switch model.lastFailure {
        case .localNetworkDenied: fail(skyText("Turn on Local Network for SkyPhone, then come back and try again.", "请允许 SkyPhone 访问本地网络，然后返回重试。"),settings:true)
        case .developerModeDisabled:
            modeDisabled = true
            stage = .welcome
        case .deviceLocked: fail(skyText("Unlock this iPhone and try again.", "请解锁这台 iPhone 后重试。"))
        case .deviceBusy: fail(skyText("End any other phone control session, then try again.", "请结束其他手机控制会话后重试。"))
        case .secureConnectionFailed where phoneCheck == .firstFrame && connectionSource == .saved:
            fail(skyText("SkyPhone found your paired iPhone but couldn’t open a secure screen connection. Keep it unlocked with Wi-Fi on and tap Try again.", "已找到配对的 iPhone，但无法建立安全的屏幕连接。请保持手机解锁并开启无线局域网，然后轻点「重试」。"))
        case .developerImageUnavailable,.developerImageIncompatible:
            fail(skyText("Your pairing is saved. Reopen Phone control and tap Reconnect to check this iPhone’s developer image.", "配对已保存。请重新打开「手机控制」，轻点「重新连接」检查开发者镜像。"))
        case .needsPairing,.pairingTimedOut,.pairingRejected,.incorrectPairingCode,.corruptPairingRecord,.peerAuthenticationFailed:
            fail(skyText("Start pairing again. Select SkyPhone in Developer Mode. Use the latest code only when asked for a pairing code.", "请重新开始配对，在「开发者模式」中选择 SkyPhone。只有系统要求输入配对码时，才使用最新的配对码。"),pair:true)
        case .decoderFailed,.mediaStalled: fail(skyText("Hold this iPhone upright, unlock it and try again.", "请将 iPhone 保持竖屏并解锁后重试。"))
        default: fail(fallback,settings:settings,pair:pair)
        }
    }
}

private extension View {
    func card() -> some View {
        padding(20).frame(maxWidth:.infinity).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:24))
            .shadow(color:.blue.opacity(0.07),radius:16,y:6)
    }
}

private extension PreparationStep {
    var setupActivity: String {
        let chinese: String = switch self {
        case .connecting: "正在连接 iPhone"
        case .checking: "正在检查开发者镜像"
        case .download: "正在下载开发者镜像"
        case .verify: "正在校验下载的文件"
        case .identifiers: "正在读取设备信息"
        case .signing: "正在向 Apple 申请签名"
        case .transfer: "正在安装已签名的镜像"
        case .confirm: "正在确认安装结果"
        case .controls: "正在检查屏幕和触控功能"
        }
        return skyText(activity, chinese)
    }

    var setupRecovery: String {
        let chinese: String = switch self {
        case .connecting:
            "请保持无线局域网开启并解锁 iPhone。在系统设置中为 SkyPhone 开启本地网络权限后重试。"
        case .checking, .identifiers:
            "请保持 iPhone 解锁并开启无线局域网，确认开发者模式已开启后重试。"
        case .download:
            "部分文件下载失败。请换一个无线局域网或个人热点重试。"
        case .verify:
            "文件校验失败，已在安装前停止。请换个网络或检查 SkyPhone 是否有更新。"
        case .signing:
            "未能获取 Apple 签名。请换个网络或稍后重试。"
        case .transfer, .confirm:
            "请保持 iPhone 解锁，停留在 SkyPhone 中。重试时将先检查镜像是否已安装，再决定是否需要重新下载。"
        case .controls:
            "请解锁 iPhone 并重试。若触控仍无响应，请重启 iPhone 后再试。"
        }
        return skyText(recovery, chinese)
    }

    var diagnosticStep: SetupJourney.Step {
        switch self {
        case .connecting: .connectingImage
        case .checking: .checkingImage
        case .download: .download
        case .verify: .verify
        case .identifiers: .identifiers
        case .signing: .signing
        case .transfer: .transfer
        case .confirm: .confirm
        case .controls: .controls
        }
    }

    // The last observed phase localizes the failure, not necessarily its root cause.
    var diagnosticFailure: SetupJourney.Reason {
        switch self {
        case .connecting: .phoneUnreachable
        case .checking: .imageCheckFailed
        case .download: .downloadFailed
        case .verify: .verificationFailed
        case .identifiers: .deviceCheckFailed
        case .signing: .signingFailed
        case .transfer: .transferFailed
        case .confirm: .confirmationFailed
        case .controls: .controlsFailed
        }
    }
}

private extension PhoneCheck {
    var setupActivity: String {
        let chinese: String = switch self {
        case .discovery: "正在查找已配对的 iPhone"
        case .connection: "正在连接已配对的 iPhone"
        case .firstFrame: "正在等待首次屏幕截图"
        case .freshFrame: "正在等待屏幕画面更新"
        case .touch: "正在等待触控就绪"
        case .controls: "正在检查屏幕布局与触控功能"
        }
        return skyText(rawValue, chinese)
    }

    var setupRecovery: String {
        let chinese: String = switch self {
        case .discovery, .connection:
            "请开启无线局域网，允许访问本地网络，并检查所选 VPN 的本机回环是否可用。"
        case .firstFrame, .freshFrame:
            "请解锁 iPhone 并保持 SkyPhone 在前台。如果屏幕仍未更新，请重启 iPhone。"
        case .touch, .controls:
            "请解锁 iPhone，确认开发者模式已开启。如果触控仍无响应，请重启 iPhone。"
        }
        return skyText(recovery, chinese)
    }

    var diagnosticStep: SetupJourney.Step {
        switch self {
        case .discovery: .locating
        case .connection: .opening
        case .firstFrame: .firstFrame
        case .freshFrame: .freshFrame
        case .touch: .touch
        case .controls: .controlGate
        }
    }

    var failure: SetupJourney.Reason {
        switch self {
        case .discovery: .discoveryStalled
        case .connection: .connectionStalled
        case .firstFrame: .firstFrameStalled
        case .freshFrame: .staleFrame
        case .touch: .touchStalled
        case .controls: .controlsStalled
        }
    }
}
