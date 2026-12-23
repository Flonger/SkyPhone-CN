// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import UserNotifications

struct NotificationSetup: View {
    let finish: () -> Void
    @State private var requesting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bannerArrived = false

    var body: some View {
        ScrollView {
            VStack(spacing:24) {
                example
                VStack(spacing:12) {
                    Text(skyText("A little help? 👋", "需要你协助时提醒你 👋"))
                        .font(.largeTitle.bold()).tracking(-0.7).accessibilityAddTraits(.isHeader)
                    Text(skyText("Get replies and help requests while you’re in another app.", "使用其他 App 时也能收到回复和协助请求。"))
                        .foregroundStyle(.secondary).lineSpacing(3)
                        .fixedSize(horizontal:false,vertical:true)
                }
                .multilineTextAlignment(.center).padding(.horizontal,12)
            }.frame(maxWidth:480).padding(24).frame(maxWidth:.infinity)
        }
        .safeAreaInset(edge:.bottom) {
            Button {
                requesting = true
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
                    finish()
                }
            } label: {
                Text(skyText("Continue", "继续")).font(.headline).frame(maxWidth:.infinity,minHeight:56)
                    .foregroundStyle(.white).background(Color(red:0.14,green:0.35,blue:0.88),in:RoundedRectangle(cornerRadius:20))
            }
            .disabled(requesting).frame(maxWidth:480).padding(.horizontal,24).padding(.vertical,12)
        }
        .navigationTitle(skyText("Notifications", "通知")).navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(requesting)
    }

    private var example: some View {
        let visible = reduceMotion || bannerArrived
        return VStack(spacing:14) {
            HStack(spacing:12) {
                Image("SkydiveIcon").resizable().frame(width:42,height:42)
                    .clipShape(RoundedRectangle(cornerRadius:10)).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    HStack(alignment:.firstTextBaseline) {
                        Text(skyText(SessionActivity.alertTitle(for:.help), "SkyPhone 需要协助")).font(.subheadline.bold())
                        Spacer(minLength:4)
                        Text(skyText("now", "现在")).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(skyText("I’m stuck! Can you sign in to the app so I can keep going?", "请先登录这个 App，我就可以继续了。"))
                        .font(.subheadline)
                }.fixedSize(horizontal:false,vertical:true)
            }
            .padding(14).background(.regularMaterial,in:RoundedRectangle(cornerRadius:24))
            .shadow(color:.blue.opacity(0.16),radius:10,y:5)
            .accessibilityElement(children:.combine)
            .visualEffect { content, geometry in
                content.offset(y:visible ? 0 : -geometry.size.height - 64)
            }
            Text(skyText("Example notification", "通知示例")).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
        }
        .padding(.horizontal,12).padding(.vertical,42)
        .background { Image("LaunchSky").resizable().scaledToFill() }
        .clipShape(RoundedRectangle(cornerRadius:32))
        .task {
            guard !bannerArrived else { return }
            if reduceMotion { bannerArrived = true; return }
            // Let the setup screen settle before the example arrives.
            do { try await Task.sleep(for:.milliseconds(550)) } catch { return }
            withAnimation(.spring(duration:0.55,bounce:0.2)) { bannerArrived = true }
        }
    }
}

extension View {
    func notificationExplanation(isPresented: Binding<Bool>, onContinue: @escaping () -> Void) -> some View {
        alert(skyText("Know when SkyPhone needs your help", "在 SkyPhone 需要协助时收到提醒"), isPresented:isPresented) {
            Button(skyText("Continue", "继续"), action:onContinue)
        } message: {
            Text(skyText("If SkyPhone can’t finish a task or needs you to step in, it can notify you right away, even when you’re in another app.", "如果 SkyPhone 无法完成任务或需要你操作，即使你正在使用其他 App，也能立即收到通知。"))
        }
    }
}

struct SessionNotifications: View {
    static let preference = "skyphone.alwaysNotify"
    static let islandPreference = "skyphone.preferIsland"
    static var prefersIsland: Bool { UserDefaults.standard.object(forKey:islandPreference) as? Bool ?? true }
    @AppStorage(Self.islandPreference) private var islandFirst = true
    private static let testNotificationID = "skyphone-test"
    static var preferred: Bool { UserDefaults.standard.object(forKey:preference) as? Bool ?? true }

    static func canShowBanner(_ settings: UNNotificationSettings) -> Bool {
        settings.authorizationStatus == .authorized && settings.alertSetting == .enabled && settings.alertStyle != .none
    }

    @AppStorage(Self.preference) private var enabled = true
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var explainNotifications = false
    @State private var pendingTest = false
    @State private var blocked = false
    @State private var requestID: UUID?
    @State private var message = ""
    @State private var testNeedsCheck = false

    var body: some View {
        List {
            Section {
                Toggle(skyText("Prefer Dynamic Island", "优先在灵动岛显示"), isOn:$islandFirst)
                Toggle(skyText("Session notifications", "会话通知"), isOn: Binding(
                    get: { enabled },
                    set: { value in
                        if value { request(test:false) }
                        else { enabled = false }
                    }
                ))
                Button(skyText("Send test notification", "发送测试通知")) { request(test:true) }
                if !message.isEmpty { Text(message).font(.subheadline) }
            } footer: {
                Text(skyText("With Dynamic Island preferred, notifications are a fallback when Live Activities are unavailable. iOS decides when to expand a reply. Previews may appear on the Lock Screen.", "优先使用灵动岛时，实时活动不可用才会用已开启的会话通知。是否展开由系统决定。锁屏上可能显示回复预览。"))
            }
            .disabled(requestID != nil)
            .task(id:requestID) {
                guard let id = requestID else { return }
                do { try await Task.sleep(for:.seconds(15)) } catch { return }
                guard requestID == id else { return }
                requestID = nil
                message = skyText("Still waiting for iOS. Check notification permissions in Settings, then try again.", "仍在等待 iOS 响应。请在“设置”中检查通知权限后重试。")
                blocked = true
            }
            if blocked {
                Section {
                    Button(skyText("Open notification settings", "打开通知设置")) {
                        if let url = URL(string:UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    }
                } header: {
                    Text(skyText("Allow notifications and turn on Banners in Settings.", "请在“设置”中允许通知并打开“横幅”。"))
                }
            }
        }
        .notificationExplanation(isPresented:$explainNotifications) {
            request(test:pendingTest, explained:true)
        }
        .navigationTitle(skyText("Notifications", "通知"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id:phase) {
            guard phase == .active else { return }
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard !Task.isCancelled else { return }
            blocked = settings.authorizationStatus != .notDetermined && !Self.canShowBanner(settings)
            guard testNeedsCheck else { return }
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled, !pending.contains(where: { $0.identifier == Self.testNotificationID }) else { return }
            let delivered = await center.deliveredNotifications()
            guard !Task.isCancelled, requestID == nil else { return }
            testNeedsCheck = false
            if delivered.contains(where: { $0.request.identifier == Self.testNotificationID }) {
                message = skyText("The test reached Notification Center. If you didn’t see a banner and Focus is on, allow SkyPhone in Settings → Focus → your active Focus → Apps.", "测试通知已送达通知中心。如果专注模式已打开且未看到横幅，请前往“设置 → 专注模式 → 当前专注模式 → App”，允许 SkyPhone 发送通知。")
            } else {
                message = skyText("The test wasn’t found in Notification Center. You can turn off Session notifications to use Live Activity alerts.", "通知中心里没有找到测试通知。可关闭“会话通知”，改用实时活动提醒。")
            }
        }
    }

    private func request(test: Bool, explained: Bool = false) {
        let id = UUID()
        requestID = id
        message = ""
        testNeedsCheck = false
        Task {
            defer { if requestID == id { requestID = nil } }
            let center = UNUserNotificationCenter.current()
            do {
                if !explained {
                    let current = await center.notificationSettings()
                    guard requestID == id else { return }
                    if current.authorizationStatus == .notDetermined {
                        pendingTest = test
                        explainNotifications = true
                        return
                    }
                }
                let allowed = try await center.requestAuthorization(options:[.alert,.sound])
                let settings = await center.notificationSettings()
                guard requestID == id else { return }
                blocked = !allowed || !Self.canShowBanner(settings)
                guard !blocked else { return }
                guard test else { enabled = true; return }
                let content = UNMutableNotificationContent()
                #if !SKY_EXTERNAL_ONLY
                content.interruptionLevel = .timeSensitive
                #endif
                content.title = "SkyPhone"
                content.body = skyText("Your test notification arrived.", "你已收到测试通知。")
                content.sound = .default
                center.removeDeliveredNotifications(withIdentifiers:[Self.testNotificationID])
                try await center.add(UNNotificationRequest(
                    identifier:Self.testNotificationID, content:content,
                    trigger:UNTimeIntervalNotificationTrigger(timeInterval:5,repeats:false)
                ))
                guard requestID == id else { return }
                testNeedsCheck = true
                message = skyText("Switch to another app now. The test is scheduled for 5 seconds from now.", "请立即切换到其他 App。测试通知将在 5 秒后发出。")
            } catch {
                guard requestID == id else { return }
                message = skyText("Couldn’t set up notifications. Try again.", "无法设置通知，请重试。")
            }
        }
    }
}
