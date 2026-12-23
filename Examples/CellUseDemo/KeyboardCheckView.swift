import SwiftUI

/// Local manual-insert test. Only the fixed sample can go to the keyboard.
struct KeyboardCheckView: View {
    let live: GlideLive

    private enum Result: Equatable { case idle, waiting, inserted, failed, expired }
    @AppStorage(WeChatRoute.preference) private var direct = false
    @State private var authorizing = false
    @State private var speechUnavailable = false
    private let sample = "键盘已连接"
    private let bridge = KeyboardBridge()
    @State private var field = ""
    @State private var result = Result.idle
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize

    private func offerSample() {
        guard !live.active, phase == .active, focused, field.isEmpty, result != .waiting,
              bridge.available else { return }
        result = bridge.offer(text:sample, code:nil) ? .waiting : .failed
    }

    private func reset() {
        // Never remove a live session's offer when only viewing the instructions.
        if !live.active || result == .waiting { bridge.clear() }
        field = ""
        result = .idle
    }

    private func received(_ value: String) {
        guard result == .waiting, !value.isEmpty, !live.active else { return }
        bridge.clear()
        result = value == sample ? .inserted : .failed
    }

    @ViewBuilder private var testStatus: some View {
        if result == .inserted && field == sample {
            Label(skyText("Test text inserted. Manual entry works.", "测试文字已填入，手动填入正常。"),
                  systemImage:"checkmark.circle.fill").foregroundStyle(.primary)
        } else if result == .failed {
            Label(skyText("Test incomplete. Clear the field, switch to SkyPhone and try again.",
                          "测试未完成。请清空输入框，切到 SkyPhone 键盘后重试。"),
                  systemImage:"exclamationmark.triangle").foregroundStyle(.primary)
        } else if result == .waiting {
            Text(skyText("Tap 填入 on the SkyPhone keyboard.", "现在轻点 SkyPhone 键盘上的“填入”。"))
        } else if result == .expired {
            Text(skyText("Test expired. Check that SkyPhone 中文输入 is selected, then tap Try again.",
                         "测试已过期。请确认当前键盘是“SkyPhone 中文输入”，再点“试填”。"))
        }
    }

    private var sampleField: some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing:8)) : AnyLayout(HStackLayout(spacing:12))
        return layout {
            TextField(skyText("Test field", "空白测试框"), text:$field)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .privacySensitive()
                .onChange(of:field) { _, value in received(value) }
            if field.isEmpty && (result == .idle || result == .expired) {
                Button(skyText("Try", "试填"), action:offerSample)
                    .disabled(!focused || phase != .active)
            } else {
                Button(skyText("Clear", "清空"), action:reset)
            }
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
    }

    private var manualCheck: some View {
        Section {
            if live.active {
                Label(skyText("End the current session before testing.", "请先结束当前会话，再使用自检。"),
                      systemImage:"pause.circle")
            } else if !bridge.available {
                Label(skyText("Shared storage is unavailable. Check that the app and keyboard were signed with the same App Group and that the keyboard extension is installed.",
                              "共享容器不可用。请检查签名时是否为主 App 和键盘配置了同一个 App 群组，并保留键盘扩展。"),
                      systemImage:"exclamationmark.triangle")
            } else {
                Text(skyText("Tap the empty field, switch to SkyPhone 中文输入 with the globe key, then tap Try. Tap 填入 on the keyboard.",
                             "轻点空白框，用地球键切到“SkyPhone 中文输入”，再点“试填”。最后点键盘上的“填入”。"))
                sampleField
                testStatus
            }
        } header: {
            Text(skyText("Local keyboard test", "本机键盘自检"))
        } footer: {
            Text(skyText("This only tests manual insertion of “键盘已连接”. It doesn’t start a session, record audio or send a message.",
                         "仅测试手动填入“键盘已连接”，不测试语音控制。自检不会启动会话、录音或发送消息。"))
        }
        .listRowBackground(SkyReadingSurface())
    }

    private var directSection: some View {
        Section {
            Toggle(isOn: Binding(get: { direct }, set: { requested in
                if !requested { direct = false; speechUnavailable = false; return }
                guard !authorizing, !live.active, bridge.available else { return }
                authorizing = true
                Task { @MainActor in
                    let granted = await WeChatSpeech.authorize()
                    direct = !live.active && granted
                    speechUnavailable = !granted
                    authorizing = false
                }
            })) {
                Label(skyText("Send WeChat messages by voice", "微信语音直发"),systemImage:"paperplane").font(.body.weight(.medium))
            }
            .disabled(live.active || authorizing || (!bridge.available && !direct))
            if authorizing { ProgressView(skyText("Checking speech recognition…", "正在检查语音识别…")) }
            if live.active {
                Text(skyText("Stop the session to change this setting.", "停止会话后可修改。"))
            } else if speechUnavailable || (direct && !WeChatSpeech.available) {
                Text(skyText("On-device Mandarin recognition is unavailable. Check Speech Recognition in Settings → Privacy & Security. Direct sending needs local recognition.",
                             "本机中文语音识别不可用。请检查系统设置 → 隐私与安全性 → 语音识别。无法在本机识别时不会直发。"))
                    .font(.subheadline).foregroundStyle(.primary)
            }
            Text(skyText("Use a unique name and say the complete message in Mandarin. Start with File Transfer Assistant.",
                         "先说「帮我给文件传输助手发微信说测试成功」。在已打开的微信单聊里，也可以说「在当前微信聊天发送我到了」。"))
                .font(.subheadline)
            if direct {
                VStack(alignment:.leading,spacing:14) {
                    Label(skyText("Send the current draft · 发送这条","发送这条"),systemImage:"paperplane")
                    Label(skyText("Clear unchanged draft · 撤销草稿","撤销草稿"),systemImage:"arrow.uturn.backward")
                    Label(skyText("Recall the last verified message · 撤回刚才那条","撤回刚才那条"),systemImage:"arrowshape.turn.up.left")
                }
                .font(.subheadline.weight(.medium))
                .padding(.vertical,6)
                Text(skyText("Drafts last up to 60 seconds. Recall needs the most recent matching outgoing bubble, within 75 seconds of verification. Check the result in WeChat.",
                             "60 秒内可处理本次填入、未改动的草稿。只在本次操作后看到对应消息的 75 秒内尝试撤回。请以微信实际状态为准。"))
                    .font(.footnote)
            }
        } header: {
            Text(skyText("One spoken request", "一句话发微信"))
        } footer: {
            Text(skyText("Nearby speech may trigger a send or recall. The keyboard checks the current field locally and never sends field context back. Live sessions share the screen and microphone with OpenAI.",
                         "开启后，口令可直接发送或撤回。旁人说话也可能触发。键盘只在本机核对当前输入框，实时会话仍会向 OpenAI 共享屏幕和麦克风。"))
        }
        .listRowBackground(SkyReadingSurface())
    }

    var body: some View {
        Form {
            Section(skyText("First-time setup", "首次设置")) {
                Label(skyText("On iPhone, go to Settings → General → Keyboard → Keyboards → Add New Keyboard → SkyPhone 中文输入.",
                             "在 iPhone 上打开“设置”→“通用”→“键盘”→“键盘”→“添加新键盘”→“SkyPhone 中文输入”。"),systemImage:"keyboard")
                    .fixedSize(horizontal:false,vertical:true).padding(.vertical,4)
                Label(skyText("Leave Allow Full Access off.", "不用开启“允许完全访问”。"), systemImage:"lock.shield")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .listRowBackground(SkyReadingSurface())
            directSection
            manualCheck
            Section(skyText("Drafts and manual entry", "仅拟稿或手动填入")) {
                Text(skyText("During a SkyPhone session, check the chat, tap the empty message field and choose SkyPhone 中文输入 with the globe key.",
                             "在 SkyPhone 会话中，核对微信聊天对象，轻点空白输入框，用地球键选“SkyPhone 中文输入”。"))
                Text(skyText("When SKY and four digits appear, don’t type or read the digits aloud. Say “Reply that I’ll arrive at seven tonight.”",
                             "看到 SKY 和四位数字后，不要输入或念出数字。直接说“帮我回复，晚上七点到”。"))
                Text(skyText("Review the text in WeChat, edit if needed and tap Send yourself.",
                             "核对微信输入框中的文字，按需修改，再由你轻点“发送”。"))
            }
            .listRowBackground(SkyReadingSurface())
        }
        .skyPanel()
        .navigationTitle(skyText("WeChat & Keyboard Input", "微信与键盘输入"))
        .navigationBarTitleDisplayMode(.inline)
        .multilineTextAlignment(.leading)
        .task(id:result) {
            guard result == .waiting else { return }
            do { try await Task.sleep(for:.seconds(KeyboardPacket.lifetime)) } catch { return }
            guard !Task.isCancelled, !live.active, result == .waiting else { return }
            bridge.clear()
            result = .expired
        }
        .onChange(of:live.active) { _, active in if active { reset() } }
        .onChange(of:phase) { _, phase in if phase == .background { reset() } }
        .onDisappear { reset() }
    }
}
