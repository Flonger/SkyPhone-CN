// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import CellUse

struct GlidePanel: View {
    let model: ProbeModel
    @State private var vision = false
    @State private var command = "Scroll down"
    @State private var key = ""
    @State private var confirm = false
    @FocusState private var editing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(skyText("Control mode", "控制模式"), selection: $vision) {
                Text(skyText("Local", "本地")).tag(false)
                Text(skyText("OpenAI Vision", "OpenAI 视觉")).tag(true)
            }.pickerStyle(.segmented)
            Text(skyText("What should I do?", "想让我做什么？")).font(.title2.bold())
            TextField(skyText("Type or dictate a command", "输入或听写指令"), text: $command, axis: .vertical)
                .lineLimit(1...4).focused($editing).textFieldStyle(.roundedBorder)
            if vision {
                SecureField(skyText("OpenAI API key", "OpenAI API 密钥"), text: $key)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .textFieldStyle(.roundedBorder).privacySensitive().focused($editing)
                Text(skyText("Up to 3 actions. Each step sends your command and a full screenshot to OpenAI. API charges apply. Use only non-sensitive test screens. Taps can miss.", "最多执行 3 个操作。每一步都会将指令和完整截屏发送至 OpenAI，并产生 API 费用。请仅使用不含敏感信息的测试页面，点击位置可能有偏差。"))
            } else {
                HStack {
                    ForEach(["Scroll down", "Tap General", "Type Hello"], id: \.self) { sample in
                        let label = sample == "Scroll down" ? "向下滚动" : sample == "Tap General" ? "点击 General" : "输入 Hello"
                        Button(skyText(sample, label)) { command = sample }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
                Text(skyText("Dictate Scroll up or down, Tap followed by a unique visible label, or Type followed by text. Type accepts up to 32 printable ASCII characters. SkyPhone keeps screen images on this phone in Local mode.", "本地模式的截屏仅保存在本机。可用英文指令 Scroll up 或 Scroll down 滚动，Tap 加上屏幕上的唯一标签进行点击，Type 加上文字进行输入。Type 最多接受 32 个可打印的 ASCII 字符。"))
            }
            Text(skyText("Prepare the target app first. After starting, switch to it within 4 seconds. Return here to stop.", "请先打开目标 App。开始后，在 4 秒内切换到目标 App，返回这里即可停止。"))
                .font(.callout.bold())
            if let run = model.agentRun {
                Text(skyText("\(run.report.runner.status.rawValue.capitalized) · \(run.report.runner.acceptedInputCount) inputs accepted", "\(run.report.runner.status.rawValue.capitalized) · 已接受 \(run.report.runner.acceptedInputCount) 次输入")).bold()
                if let reason = run.report.runner.stopReason { Text(skyMessage(reason)) }
                Text(skyMessage(model.glideStatus))
                Text(skyText("Close this sheet and reconnect to run another task.", "请关闭此页面并重新连接，再执行其他任务。"))
            } else {
                Button {
                    editing = false
                    confirm = true
                } label: {
                    Label(skyText("Start task", "开始任务"), systemImage: "play.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!model.canArmControlDemo || (vision ? key.isEmpty || command.isEmpty : GlideCommand.local(command) == nil && LabelAgent.label(command) == nil))
                if !model.canArmControlDemo { Text(skyText("Return to phone setup to connect.", "请返回手机设置页面完成连接。")).foregroundStyle(.secondary) }
            }
        }
        .font(.subheadline)
        .padding().background(.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 22))
        .confirmationDialog(vision ? skyText("Send screenshots to OpenAI and allow up to 3 actions?", "允许向 OpenAI 发送截屏并执行最多 3 个操作？") : skyText("Allow one action in the next app?", "允许在下一个 App 中执行一次操作？"), isPresented: $confirm, titleVisibility: .visible) {
            Button(skyText("Start and switch apps", "开始并切换 App")) {
                model.armGlide(goal: command, key: vision ? key.trimmingCharacters(in: .whitespacesAndNewlines) : nil)
                key = ""
            }
        }
    }
}
