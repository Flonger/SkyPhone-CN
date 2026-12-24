// Experimental "everything DeepSeek" voice panel: ASR + vision decision + TTS.
import SwiftUI
import CellUse

struct DeepSeekVoicePanel: View {
    let model: ProbeModel
    @State private var key = ""
    @State private var voice = "stella"
    private var controller: DeepSeekVoice { .shared }
    @FocusState private var editing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(skyText("DeepSeek voice session (experimental)", "DeepSeek 语音会话（实验）"))
                    .font(.title2.bold())
                Text(skyText("Everything goes to DeepSeek: microphone audio → DeepSeek ASR → deepseek-flash sees the screen → one action or an answer → DeepSeek TTS speaks the reply. No ChatGPT / OpenAI endpoint is called.",
                             "整条链路都走 DeepSeek：麦克风录音 → DeepSeek ASR 转文字 → deepseek-flash 看屏幕并给出动作或回答 → DeepSeek TTS 朗读。不调用 ChatGPT / OpenAI。"))
                    .font(.subheadline)
                Text(skyText("This panel replaces the voice loop only inside itself. The home-screen “Start session” button still uses the original OpenAI path — do not use it if you want DeepSeek only.",
                             "这个面板自己替代语音会话；首页的「开始会话」仍是原来的 OpenAI 链路，不想用就别点它。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if !model.hasSession {
                    Label(skyText("Connect the iPhone first: Settings → Phone control (pairing, developer mode), then come back. Keep the app in the foreground.",
                                  "请先在「设置 → 手机控制」里完成配对并保持连接，再回到这里；App 需要保持前台。"),
                          systemImage: "iphone")
                        .font(.footnote).foregroundStyle(.orange)
                }
                SecureField(skyText("DeepSeek API key", "DeepSeek API 密钥"), text: $key)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .textFieldStyle(.roundedBorder).privacySensitive().focused($editing)
                Picker(skyText("Voice", "朗读声音"), selection: $voice) {
                    Text(skyText("Stella (female)", "Stella（女）")).tag("stella")
                    Text(skyText("Tide (male)", "Tide（男）")).tag("tide")
                }.pickerStyle(.segmented)
                HStack {
                    Button {
                        editing = false
                        controller.start(model: model, key: key, voice: voice)
                    } label: {
                        Label(skyText("Start voice session", "开始语音会话"), systemImage: "waveform")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(controller.busy || key.trimmingCharacters(in: .whitespaces).isEmpty || !model.hasSession)
                    if controller.busy {
                        Button(role: .destructive) { controller.stop() } label: {
                            Label(skyText("Stop", "停止"), systemImage: "stop.fill")
                        }.buttonStyle(.bordered).controlSize(.large)
                    }
                }
                if !controller.status.isEmpty {
                    Text(controller.status).font(.footnote)
                        .foregroundStyle(controller.phase == .listening ? .secondary : .primary)
                }
                ForEach(controller.lines) { line in
                    HStack(alignment: .top, spacing: 8) {
                        Text(line.role == .user ? skyText("You", "你")
                             : line.role == .assistant ? "DeepSeek" : "·")
                            .font(.caption.bold())
                            .foregroundStyle(line.role == .user ? Color.secondary
                                             : line.role == .assistant ? Color.accentColor : Color.secondary)
                            .frame(width: 62, alignment: .leading)
                        Text(line.text).font(.subheadline).textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
                Text(skyText("Speak one request, then pause about 1 second. After a reply it listens again automatically. Each step sends the recording and the full screenshot to DeepSeek — avoid sensitive screens. Speech recognition can make mistakes; watch what it does.",
                             "说一句后停顿约 1 秒；回复后会自动继续听。每一步都会把录音和整屏截图发给 DeepSeek，请避开敏感界面；语音识别可能出错，请留意执行结果。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(skyText("DeepSeek voice", "DeepSeek 语音会话"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { controller.stop() }
    }
}
