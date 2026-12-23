// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI

struct ReviewerDemo: View {
    @Bindable var model: ProbeModel
    @Environment(\.dismiss) private var dismiss
    @State private var phoneSetup = false
    @State private var stopping = false

    var body: some View {
        NavigationStack {
            List {
                Section(skyText("Practice session", "练习会话")) {
                    NavigationLink(skyText("Try a sample voice command", "试用示例语音指令")) {
                        ReviewerPracticeSession()
                    }
                    Text(skyText("See how a session listens, acts, and shows a reply with a scripted calculator example. This walkthrough uses sample data.", "通过计算器示例，了解 SkyPhone 如何接收指令、执行操作并显示回复。演示使用预设脚本和示例数据。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(skyText("Live checks on this iPhone", "在这台 iPhone 上测试")) {
                    NavigationLink(skyText("Test microphone", "测试麦克风")) {
                        MicrophoneCheck()
                    }
                    NavigationLink(skyText("Test screen and touch", "测试屏幕和触控")) {
                        ReviewerPhoneCheck(model: model) {
                            phoneSetup = true
                        }
                    }
                    .accessibilityIdentifier("reviewer.phoneCheck")
                    Text(skyText("The microphone check runs on this device. The screen and touch check requires a paired physical iPhone in Developer Mode and taps only a target inside this app.", "麦克风测试在本机运行。屏幕和触控测试需要一台已配对并开启开发者模式的 iPhone 真机，测试只会点击本 App 中的目标。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(skyText("Full SkyPhone session", "完整的 SkyPhone 会话")) {
                    Text(skyText("From the home screen, connect an account with access to Skydive on ChatGPT to test live AI, streaming, and control across apps.", "请在首页连接具备 Skydive 使用权限的 ChatGPT 账号，测试实时 AI 交互、音视频传输和跨 App 控制。"))
                }
            }
            .navigationTitle(skyText("Reviewer demo", "审核演示"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(skyText("Done", "完成"), action: close).disabled(stopping)
                }
            }
            .sheet(isPresented: $phoneSetup) {
                NavigationStack { PhoneSetup(model: model) }
            }
        }
        .interactiveDismissDisabled()
    }

    private func close() {
        guard !stopping else { return }
        stopping = true
        Task {
            if model.initialized || model.hasSession || model.localConnection.status == .connected {
                await model.stop()
                model.localConnection.disconnect()
            }
            dismiss()
        }
    }
}

private struct ReviewerPhoneCheck: View {
    @Bindable var model: ProbeModel
    let openSetup: () -> Void
    @State private var target = ProbeTargetControl()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                #if targetEnvironment(simulator)
                ContentUnavailableView {
                    Label(skyText("Physical iPhone required", "需要 iPhone 真机"), systemImage: "iphone")
                } description: {
                    Text(skyText("Try the sample voice command in the simulator. Pairing, screen capture, and touch need a real iPhone.", "模拟器中可试用示例语音指令。配对、屏幕捕捉和触控功能需要 iPhone 真机。"))
                }
                #else
                if model.phoneReady {
                    Text(model.challenge)
                        .font(.system(size: 30, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .accessibilityLabel(skyText("Screen verification marker: \(model.challenge)", "屏幕验证标记 \(model.challenge)"))
                    ProbeTargetButton(control: target, activated: model.evidence.targetActivated) {
                        model.testTargetActivated()
                    }.frame(height: 54)
                    Button(skyText("Run screen and touch check", "开始屏幕和触控测试")) { model.runSelfTap(target: target) }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.testing)
                    Text(skyText("Keep this page in view and let the app tap the target.", "请停留在此页面，让 App 自动点击目标。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(skyMessage(model.message)).accessibilityIdentifier("reviewer.phoneResult")
                } else {
                    Text(skyText("Follow Phone setup to connect this iPhone, then return here.", "请先前往“手机控制”连接这台 iPhone，然后返回此处。"))
                    Button(skyText("Open phone setup", "打开手机控制"), action: openSetup).buttonStyle(.borderedProminent)
                }
                #endif
            }.padding(24).frame(maxWidth: .infinity)
        }
        .multilineTextAlignment(.center)
        .navigationTitle(skyText("Screen and touch", "屏幕和触控"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReviewerPracticeSession: View {
    @State private var state = Phase.idle

    private enum Phase {
        case idle, listening, paused, reply, finished
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Label(skyText("Scripted practice session", "模拟会话练习"), systemImage: "play.rectangle")
                    .font(.headline).foregroundStyle(.secondary)
                switch state {
                case .idle:
                    Text(skyText("Practice the session controls without signing in or sharing your screen or microphone.", "练习会话操作无需登录，也不会共享屏幕或麦克风。"))
                    Button(skyText("Start practice session", "开始练习")) { state = .listening }.buttonStyle(.borderedProminent)
                case .listening:
                    Text(skyText("Listening", "正在聆听")).font(.title.bold())
                    Button(skyText("Play sample request: Enter seven in Calculator", "播放示例指令“在计算器中输入 7”")) { state = .reply }
                        .buttonStyle(.borderedProminent)
                    Button(skyText("Pause practice", "暂停练习")) { state = .paused }
                case .paused:
                    Text(skyText("Paused", "已暂停")).font(.title.bold())
                    Button(skyText("Resume practice", "继续练习")) { state = .listening }.buttonStyle(.borderedProminent)
                case .reply:
                    Text("7").font(.system(size: 72, weight: .light, design: .monospaced))
                        .accessibilityLabel(skyText("Sample calculator result: seven", "示例计算器结果为 7"))
                    Text(skyText("Sample reply: I entered seven in Calculator.", "示例回复“已在计算器中输入 7。”"))
                    Button(skyText("Try sample again", "再试一次")) { state = .listening }
                case .finished:
                    Text(skyText("Practice session ended", "练习已结束")).font(.title.bold())
                    Button(skyText("Start over", "重新开始")) { state = .idle }
                }
                if state == .listening || state == .paused || state == .reply {
                    Button(skyText("End practice", "结束练习"), role: .destructive) { state = .finished }
                }
            }.padding(24).frame(maxWidth: .infinity)
        }
        .multilineTextAlignment(.center)
        .navigationTitle(skyText("Sample voice command", "示例语音指令"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
