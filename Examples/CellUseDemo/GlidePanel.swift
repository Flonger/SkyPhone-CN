// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
// Modified: switchable vision model (DeepSeek official or a custom OpenAI-compatible endpoint).
import SwiftUI
import CellUse

struct GlidePanel: View {
    let model: ProbeModel
    @State private var vision = false
    @State private var command = "Scroll down"
    @State private var key = ""
    @State private var confirm = false
    @AppStorage("skyphone.vision.v1.provider") private var providerRaw = VisionModelChoice.Provider.deepseek.rawValue
    @AppStorage("skyphone.vision.v1.model") private var modelName = VisionModelChoice.deepSeekModel
    @AppStorage("skyphone.vision.v1.endpoint") private var endpoint = VisionModelChoice.deepSeekEndpoint
    @AppStorage("skyphone.vision.v1.jsonMode") private var jsonMode = true
    @FocusState private var editing: Bool

    private var provider: VisionModelChoice.Provider {
        VisionModelChoice.Provider(rawValue: providerRaw) ?? .deepseek
    }

    private var choice: VisionModelChoice {
        VisionModelChoice(provider: provider, model: modelName,
                          endpoint: provider == .deepseek ? VisionModelChoice.deepSeekEndpoint : endpoint,
                          jsonMode: provider == .deepseek ? true : jsonMode)
    }

    private var canStart: Bool {
        guard vision else { return GlideCommand.local(command) != nil || LabelAgent.label(command) != nil }
        return choice.isValid
            && !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(skyText("Control mode", "控制模式"), selection: $vision) {
                Text(skyText("Local", "本地")).tag(false)
                Text(skyText("Vision model", "视觉模型")).tag(true)
            }.pickerStyle(.segmented)
            Text(skyText("What should I do?", "想让我做什么？")).font(.title2.bold())
            TextField(skyText("Type or dictate a command", "输入或听写指令"), text: $command, axis: .vertical)
                .lineLimit(1...4).focused($editing).textFieldStyle(.roundedBorder)
            if vision {
                Picker(skyText("Provider", "服务商"), selection: $providerRaw) {
                    Text("DeepSeek").tag(VisionModelChoice.Provider.deepseek.rawValue)
                    Text(skyText("Custom (OpenAI-compatible)", "自定义（OpenAI 兼容）"))
                        .tag(VisionModelChoice.Provider.custom.rawValue)
                }.pickerStyle(.segmented)
                TextField(skyText("Model", "模型"), text: $modelName)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .textFieldStyle(.roundedBorder)
                if provider == .custom {
                    TextField(skyText("Chat completions URL", "接口地址（完整 …/chat/completions）"), text: $endpoint)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .keyboardType(.URL).textFieldStyle(.roundedBorder)
                    Toggle(skyText("JSON mode (turn off if the provider rejects response_format)", "JSON 模式（服务商不支持 response_format 时关闭）"),
                           isOn: $jsonMode)
                        .font(.footnote)
                }
                SecureField(skyText("API key", "API 密钥"), text: $key)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .textFieldStyle(.roundedBorder).privacySensitive().focused($editing)
                if provider == .deepseek {
                    Text(skyText("Up to 6 actions. Each step sends your command and a screenshot to DeepSeek at api.deepseek.com. DeepSeek API charges apply. Keep test screens non-sensitive. Taps can miss.", "最多执行 6 个操作。每一步都会将指令和截屏发送至 DeepSeek（api.deepseek.com），并产生 DeepSeek API 费用。请仅使用不含敏感信息的测试页面，点击位置可能有偏差。"))
                } else {
                    Text(skyText("Up to 6 actions. Each step sends your command and a screenshot to the endpoint above. The provider's API charges apply. Keep test screens non-sensitive. Taps can miss.", "最多执行 6 个操作。每一步都会将指令和截屏发送至上面的接口地址，并产生该服务商的 API 费用。请仅使用不含敏感信息的测试页面，点击位置可能有偏差。"))
                }
                if !choice.isValid {
                    Text(skyText("Enter a model and a valid http(s) chat completions URL.", "请输入模型名和有效的 http(s) 接口地址。"))
                        .font(.footnote).foregroundStyle(.orange)
                }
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
                .disabled(!model.canArmControlDemo || !canStart)
                if !model.canArmControlDemo { Text(skyText("Return to phone setup to connect.", "请返回手机设置页面完成连接。")).foregroundStyle(.secondary) }
            }
        }
        .font(.subheadline)
        .padding().background(.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 22))
        .confirmationDialog(vision ? skyText("Send screenshots to the selected service and allow up to 6 actions?", "允许向所选服务发送截屏并执行最多 6 个操作？") : skyText("Allow one action in the next app?", "允许在下一个 App 中执行一次操作？"), isPresented: $confirm, titleVisibility: .visible) {
            Button(skyText("Start and switch apps", "开始并切换 App")) {
                model.armGlide(goal: command, key: vision ? key.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                               choice: choice)
                key = ""
            }
        }
    }
}
