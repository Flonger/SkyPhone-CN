// Fully DeepSeek-driven voice session (experimental): microphone -> DeepSeek ASR
// -> deepseek-flash (screen + text -> one action / spoken reply) -> DeepSeek TTS.
// It reuses the phone-control session that PhoneSetup/ProbeModel already opened.
import AVFoundation
import CellUse
import Foundation
import ImageIO
import Observation

@MainActor @Observable final class DeepSeekVoice {
    enum Phase: Equatable { case idle, listening, recording, transcribing, thinking, acting, speaking }
    struct Line: Identifiable, Equatable {
        enum Role { case user, assistant, system }
        let id = UUID()
        let role: Role
        let text: String
    }

    /// One session owns the microphone; the home screen reads `running` to keep
    /// the device session alive while the app is in the background.
    static let shared = DeepSeekVoice()

    private(set) var phase: Phase = .idle
    private(set) var status = ""
    private(set) var lines: [Line] = []
    private(set) var running = false
    private(set) var paused = false
    /// The latest spoken reply, shown in the home screen's reply presentation.
    private(set) var lastAssistant: String?
    private let activity = SessionActivity()

    private var task: Task<Void, Never>?
    private var recorder: AVAudioRecorder?
    private var keepAlive: AVAudioRecorder?
    private var keepAliveURL: URL?
    private var player: AVAudioPlayer?
    private let session = URLSession(configuration: .ephemeral)
    private var stopRequested = false

    var busy: Bool { running }
    var isListening: Bool { running && (phase == .listening || phase == .recording) }

    func start(model: ProbeModel, key: String, voice: String) {
        guard !running else { return }
        guard model.hasSession else { status = "请先在「设置 → 手机控制」里完成配对并保持连接。"; return }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { status = "请填写 DeepSeek API 密钥。"; return }
        running = true
        stopRequested = false
        paused = false
        lastAssistant = nil
        lines = []
        task = Task { [weak self] in
            await self?.run(model: model, key: trimmed, voice: voice)
        }
    }

    func stop() {
        stopRequested = true
        task?.cancel()
        task = nil
        running = false
        recorder?.stop()
        recorder = nil
        stopKeepAlive()
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        activity.end()
        paused = false
        phase = .idle
        if !status.isEmpty { status = "已停止" }
    }

    func pause() {
        guard running, !paused else { return }
        paused = true
        status = "已暂停"
        keepAlive?.stop()
        recorder?.stop()
        activity.update(.paused)
    }

    func resume(model: ProbeModel) {
        guard running, paused else { return }
        paused = false
        status = "在听…请直接说出你的要求（说完停顿约 1 秒）"
        activity.update(.sharing)
    }

    func setBackgrounded(_ value: Bool) {
        activity.setBackgrounded(value)
    }

    // MARK: - Session loop

    private func run(model: ProbeModel, key: String, voice: String) async {
        defer {
            recorder?.stop(); recorder = nil
            stopKeepAlive()
            player?.stop(); player = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            running = false
            task = nil
            paused = false
            phase = .idle
            activity.end()
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .default,
                                  options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            guard await AVAudioApplication.requestRecordPermission() else {
                status = "需要麦克风权限：请在系统设置中允许 SkyPhone 使用麦克风。"
                return
            }
            activity.setBackgrounded(model.backgrounded)
            activity.start()
            activity.update(.ready)
            var conversation: [String] = []
            while !Task.isCancelled && !stopRequested {
                while paused && !Task.isCancelled && !stopRequested {
                    try await Task.sleep(for: .milliseconds(150))
                }
                guard model.hasSession, model.latestFrame != nil else {
                    status = "手机控制连接已断开。请回到「设置 → 手机控制」重新连接。"
                    return
                }
                phase = .listening
                status = "在听…请直接说出你的要求（说完停顿约 1 秒）"
                activity.update(.sharing)
                activity.setProgress(nil)
                guard let wav = try await listen() else { continue }
                try Task.checkCancellation()
                // Hold the audio background mode while DeepSeek and the phone
                // control loop work, so the session survives leaving SkyPhone.
                startKeepAlive()
                phase = .transcribing
                status = "DeepSeek 正在识别语音…"
                activity.setProgress("正在识别语音…")
                let heard = try await DeepSeekVoiceAPI.asr(wav: wav, key: key, session: session)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !heard.isEmpty else {
                    add(.system, "没有听清，请再说一次。")
                    continue
                }
                add(.user, heard)
                conversation.append("User: " + heard)

                var history: [String] = []
                var steps = 0
                var spoken = false
                while !Task.isCancelled && !stopRequested && steps < 8 {
                    guard model.hasSession else { throw DeepSeekVoiceError.invalid }
                    guard model.inputReady, let frame = model.latestFrame else {
                        try await Task.sleep(for: .milliseconds(250))
                        continue
                    }
                    phase = .thinking
                    status = "DeepSeek 正在看屏幕…（第 \(steps + 1) 步）"
                    activity.setProgress("正在看屏幕…")
                    guard let png = Self.pngData(frame.image) else { throw DeepSeekVoiceError.invalid }
                    let decision = try await DeepSeekVoiceAPI.decide(
                        goal: heard, image: VisionAgent.imageDataURL(for: png),
                        width: frame.image.width, height: frame.image.height,
                        conversation: conversation, history: history, key: key, session: session)
                    if decision.action.isFinish {
                        if let say = decision.say {
                            add(.assistant, say)
                            conversation.append("Assistant: " + say)
                            await speak(say, key: key, voice: voice)
                            spoken = true
                        }
                        break
                    }
                    phase = .acting
                    status = "正在执行：\(decision.action.kind)（第 \(steps + 1) 步）"
                    activity.setProgress("正在操作手机…")
                    history.append(decision.action.kind)
                    let before = frame.metadata.receivedAt
                    try await execute(decision.action, model: model)
                    steps += 1
                    await waitForFreshFrame(model: model, after: before)
                }
                guard !Task.isCancelled else { break }
                if steps >= 8 && !spoken {
                    let say = "这个任务步骤比较多，我先停在这里。"
                    add(.assistant, say)
                    conversation.append("Assistant: " + say)
                    await speak(say, key: key, voice: voice)
                }
                if conversation.count > 12 { conversation = Array(conversation.suffix(12)) }
            }
        } catch is CancellationError {
            status = "已停止"
        } catch {
            status = (error as? LocalizedError)?.errorDescription ?? "出错了：\(error.localizedDescription)"
        }
    }

    // MARK: - Listening (16 kHz mono 16-bit WAV, energy VAD via metering)

    private static let recordSettings: [String: Any] = [
        AVFormatIDKey: Int(kAudioFormatLinearPCM),
        AVSampleRateKey: 16_000.0,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    /// Keeps the microphone (and therefore the audio background mode) active
    /// between utterances. Its audio is discarded.
    private func startKeepAlive() {
        stopKeepAlive()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyphone-deepseek-keepalive-\(UUID().uuidString).wav")
        guard let rec = try? AVAudioRecorder(url: url, settings: Self.recordSettings), rec.record() else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        keepAlive = rec
        keepAliveURL = url
    }

    private func stopKeepAlive() {
        keepAlive?.stop()
        keepAlive = nil
        if let url = keepAliveURL { try? FileManager.default.removeItem(at: url) }
        keepAliveURL = nil
    }

    private func listen() async throws -> Data? {
        stopKeepAlive()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyphone-deepseek-voice-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let rec = try AVAudioRecorder(url: url, settings: Self.recordSettings)
        rec.isMeteringEnabled = true
        guard rec.record() else {
            status = "无法开始录音。"
            return nil
        }
        recorder = rec
        phase = .recording
        defer {
            rec.stop()
            if recorder === rec { recorder = nil }
        }
        let start = Date()
        var speaking = false
        var speechStart = Date()
        var lastVoice = Date()
        while !Task.isCancelled && !stopRequested {
            try await Task.sleep(for: .milliseconds(60))
            if paused { return nil }
            rec.updateMeters()
            let power = rec.averagePower(forChannel: 0) // dBFS, -160 ... 0
            let now = Date()
            if power > -38 {
                if !speaking { speaking = true; speechStart = now }
                lastVoice = now
            }
            if speaking {
                if now.timeIntervalSince(lastVoice) > 1.0 || now.timeIntervalSince(speechStart) > 12 { break }
            } else if now.timeIntervalSince(start) > 45 {
                // Nobody spoke for 45 s: start a fresh recording.
                return nil
            }
        }
        rec.stop()
        if Task.isCancelled || stopRequested { return nil }
        guard speaking else { return nil }
        let data = try Data(contentsOf: url)
        return data.isEmpty ? nil : data
    }

    // MARK: - Acting on the phone through the existing CellUse runtime

    private func execute(_ action: DeepSeekVoiceAction, model: ProbeModel) async throws {
        switch action {
        case .home:
            guard let device = model.session else { throw DeepSeekVoiceError.invalid }
            try await device.command(.buttonTap(.home))
        case .openApp(let name):
            guard let device = model.session, skydive_launch_available() else {
                throw DeepSeekVoiceError.invalid
            }
            let sessionID = device.id
            let launcher = PairedLauncher()
            let (opened, path) = try await launcher.openApp(.installedApp(name.lowercased())) {
                model.session?.id == sessionID && !Task.isCancelled
            }
            // If the app service could not bring it forward, go Home so the
            // next screenshot lets the model tap the icon or use Search.
            if !opened && !path.needsVerification {
                try await device.command(.buttonTap(.home))
            }
        case .phone(let phoneAction):
            switch phoneAction {
            case .wait(let seconds):
                try await Task.sleep(for: .seconds(seconds))
            case .finish:
                return
            case .tap, .swipe, .typeText:
                guard let device = model.session, let frame = model.latestFrame else {
                    throw DeepSeekVoiceError.invalid
                }
                let geometry = GlideScreenGeometry(nativePixels: frame.metadata.pixelSize,
                                                   orientation: frame.metadata.orientation)
                let sessionID = device.id
                try await PhoneInputDelivery.deliver(phoneAction, settleVertical: false,
                                                     acknowledgesKeyRelease: true, contextIsValid: {
                    guard model.session?.id == sessionID, model.inputReady,
                          let latest = model.latestFrame else { return false }
                    let current = GlideScreenGeometry(nativePixels: latest.metadata.pixelSize,
                                                      orientation: latest.metadata.orientation)
                    return current == geometry
                }, send: { event in
                    try await device.command(geometry.command(for: event))
                })
            }
        }
    }

    private func waitForFreshFrame(model: ProbeModel, after: Date) async {
        try? await Task.sleep(for: .milliseconds(420))
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline && !Task.isCancelled {
            if let latest = model.latestFrame, latest.metadata.receivedAt > after, model.inputReady {
                try? await Task.sleep(for: .milliseconds(350))
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Speaking

    private func speak(_ text: String, key: String, voice: String) async {
        phase = .speaking
        status = "DeepSeek 正在朗读…"
        activity.setProgress(nil)
        if let note = SessionNote(.reply, text) { _ = activity.requestReply(note) }
        do {
            let audio = try await DeepSeekVoiceAPI.tts(text: text, key: key, voice: voice, session: session)
            let p = try AVAudioPlayer(data: audio)
            player = p
            p.prepareToPlay()
            p.play()
            let duration = p.duration
            try await Task.sleep(for: .seconds(duration + 0.25))
            p.stop()
            player = nil
        } catch is CancellationError {
            player?.stop(); player = nil
        } catch {
            // Keep the text on screen; a TTS failure must not end the session.
            try? await Task.sleep(for: .seconds(1))
        }
        activity.update(.sharing)
    }

    private func add(_ role: Line.Role, _ text: String) {
        lines.append(Line(role: role, text: text))
        if role == .assistant { lastAssistant = text }
        if lines.count > 40 { lines.removeFirst(lines.count - 40) }
    }

    private nonisolated static func pngData(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
