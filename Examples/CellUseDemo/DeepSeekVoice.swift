// Fully DeepSeek-driven voice session (experimental): microphone -> DeepSeek ASR
// -> deepseek-flash (screen + text -> one action / spoken reply) -> DeepSeek TTS.
// It reuses the phone-control session that PhoneSetup/ProbeModel already opened.
//
// The microphone stays on for the whole session. While DeepSeek thinks, acts or
// speaks, the same recording is still watched for speech: saying something
// interrupts the current turn (stopping the spoken reply / pending actions) and
// the new sentence becomes the next request.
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

    private var monitorTask: Task<Void, Never>?
    private var turnTask: Task<Void, Never>?
    private var turn: UUID?
    private var model: ProbeModel?
    private var key = ""
    private var voice = "stella"
    private var conversation: [String] = []

    private var recorder: AVAudioRecorder?
    private var recorderURL: URL?
    private var segmentStartedAt = Date()
    private var speaking = false          // VAD state inside the current segment
    private var speechStart = Date()
    private var lastVoice = Date()
    private var lastLevelShown = Date.distantPast
    private var player: AVAudioPlayer?
    private let session = URLSession(configuration: .ephemeral)
    private var stopRequested = false

    var busy: Bool { running }
    var isListening: Bool { running && !paused && (phase == .listening || phase == .recording) }

    // MARK: - Start / stop / pause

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
        conversation = []
        turn = nil
        self.model = model
        self.key = trimmed
        self.voice = voice
        monitorTask = Task { [weak self] in
            await self?.run(model: model)
        }
    }

    func stop() {
        stopRequested = true
        status = "已停止"
        monitorTask?.cancel()
        interruptTurn()
        player?.stop(); player = nil
    }

    func pause() {
        guard running, !paused else { return }
        paused = true
        status = "已暂停"
        interruptTurn()
        _ = stopSegment(discard: true)
        activity.update(.paused)
    }

    func resume(model: ProbeModel) {
        guard running, paused else { return }
        paused = false
        phase = .listening
        status = "在听…请直接说出你的要求（说完停顿约 1 秒）"
        activity.update(.sharing)
    }

    func setBackgrounded(_ value: Bool) {
        activity.setBackgrounded(value)
    }

    // MARK: - Session monitor (microphone is on for the whole session)

    private func run(model: ProbeModel) async {
        defer { cleanup() }
        do {
            let audio = AVAudioSession.sharedInstance()
            // voiceChat enables the system echo canceller so the microphone can
            // stay open while DeepSeek's spoken reply plays through the speaker.
            try audio.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            guard await AVAudioApplication.requestRecordPermission() else {
                status = "需要麦克风权限：请在系统设置中允许 SkyPhone 使用麦克风。"
                return
            }
            activity.setBackgrounded(model.backgrounded)
            activity.start()
            activity.update(.ready)
            phase = .listening
            status = "在听…请直接说出你的要求（说完停顿约 1 秒）"
            activity.update(.sharing)
            startSegment()

            while !Task.isCancelled && !stopRequested {
                try await Task.sleep(for: .milliseconds(60))
                if paused {
                    if recorder != nil { _ = stopSegment(discard: true) }
                    if phase != .idle { phase = .idle }
                    continue
                }
                if recorder == nil {
                    startSegment()
                    if turn == nil { phase = .listening }
                }
                guard let rec = recorder else { continue }
                rec.updateMeters()
                let power = rec.averagePower(forChannel: 0) // dBFS, -160 ... 0
                let now = Date()
                let activeTurn = turn != nil
                // Stricter threshold while a turn is active (and stricter still
                // while speaking) so residual echo / room noise does not cut in.
                let threshold: Float = activeTurn ? (phase == .speaking ? -24 : -32) : -38
                let moving = power > threshold

                if !activeTurn {
                    // Listening: capture a full utterance (speech start .. 1 s silence).
                    if moving {
                        if !speaking { speaking = true; speechStart = now }
                        lastVoice = now
                        if phase != .recording { phase = .recording }
                    } else if now.timeIntervalSince(lastLevelShown) > 0.5 {
                        lastLevelShown = now
                        status = "在听…（麦克风 \(Int(power)) dB）"
                    }
                    if speaking {
                        if now.timeIntervalSince(lastVoice) > 1.0 || now.timeIntervalSince(speechStart) > 12 {
                            if let wav = finishSegment(), wav.count > 44 { beginTurn(wav: wav) }
                        }
                    } else if now.timeIntervalSince(segmentStartedAt) > 30 {
                        _ = finishSegment() // silence only: rotate the temp file
                    }
                } else {
                    // Turn in flight: keep watching for the user interrupting.
                    if moving {
                        if !speaking { speaking = true; speechStart = now }
                        lastVoice = now
                        if now.timeIntervalSince(speechStart) > 0.25 {
                            // Barge-in: stop TTS / cancel pending decision or action;
                            // keep recording this new utterance in the current segment.
                            interruptTurn()
                            phase = .recording
                            status = "在听…"
                        }
                    } else if !speaking {
                        // Long silence during a turn: rotate the temp file.
                        if now.timeIntervalSince(segmentStartedAt) > 20 { _ = finishSegment() }
                    } else if now.timeIntervalSince(lastVoice) > 0.5 {
                        speaking = false // short blip, not an interruption
                    }
                }
            }
        } catch is CancellationError {
            status = "已停止"
        } catch {
            status = (error as? LocalizedError)?.errorDescription ?? "出错了：\(error.localizedDescription)"
        }
    }

    private func cleanup() {
        interruptTurn()
        _ = stopSegment(discard: true)
        player?.stop(); player = nil
        running = false
        paused = false
        phase = .idle
        monitorTask = nil
        self.model = nil
        activity.end()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Recording segments (one AVAudioRecorder at a time, always on)

    private static let recordSettings: [String: Any] = [
        AVFormatIDKey: Int(kAudioFormatLinearPCM),
        AVSampleRateKey: 16_000.0,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsNonInterleaved: false,
    ]

    private func startSegment() {
        stopSegment(discard: true)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyphone-deepseek-voice-\(UUID().uuidString).wav")
        guard let rec = try? AVAudioRecorder(url: url, settings: Self.recordSettings) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        rec.isMeteringEnabled = true
        guard rec.record() else {
            try? FileManager.default.removeItem(at: url)
            status = "无法开始录音。请检查麦克风是否被其他 App 占用。"
            return
        }
        recorder = rec
        recorderURL = url
        segmentStartedAt = Date()
        speaking = false
    }

    @discardableResult
    private func stopSegment(discard: Bool) -> Data? {
        recorder?.stop()
        recorder = nil
        var data: Data?
        if let url = recorderURL {
            if !discard { data = try? Data(contentsOf: url) }
            try? FileManager.default.removeItem(at: url)
        }
        recorderURL = nil
        return data
    }

    /// Ends the current segment, returns its WAV, and immediately starts a new
    /// segment so the microphone stays live while the utterance is processed.
    private func finishSegment() -> Data? {
        let data = stopSegment(discard: false)
        startSegment()
        return data
    }

    // MARK: - Turn (ASR -> vision decisions / actions / TTS), cancellable

    private func beginTurn(wav: Data) {
        let id = UUID()
        turn = id
        turnTask?.cancel()
        turnTask = Task { [weak self] in
            await self?.performTurn(id: id, wav: wav)
        }
    }

    private func interruptTurn() {
        guard turn != nil else { return }
        turn = nil
        turnTask?.cancel()
        turnTask = nil
        player?.stop(); player = nil
        activity.setProgress(nil)
        activity.update(.sharing)
    }

    private func performTurn(id: UUID, wav: Data) async {
        defer {
            if turn == id {
                turn = nil
                turnTask = nil
                phase = .listening
                status = "在听…请直接说出你的要求（说完停顿约 1 秒）"
                activity.setProgress(nil)
                activity.update(.sharing)
            }
        }
        do {
            guard let model = self.model else { return }
            phase = .transcribing
            status = "DeepSeek 正在识别语音…"
            activity.setProgress("正在识别语音…")
            let heard = try await DeepSeekVoiceAPI.asr(wav: wav, key: key, session: session)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            try Task.checkCancellation()
            guard !heard.isEmpty else {
                add(.system, "没有听清，请再说一次。")
                return
            }
            add(.user, heard)
            conversation.append("User: " + heard)

            var history: [String] = []
            var steps = 0
            var spoken = false
            while !Task.isCancelled && steps < 8 {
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
                try Task.checkCancellation()
                if decision.action.isFinish {
                    if let say = decision.say {
                        add(.assistant, say)
                        conversation.append("Assistant: " + say)
                        await speak(say)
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
            try Task.checkCancellation()
            if steps >= 8 && !spoken {
                let say = "这个任务步骤比较多，我先停在这里。"
                add(.assistant, say)
                conversation.append("Assistant: " + say)
                await speak(say)
            }
            if conversation.count > 12 { conversation = Array(conversation.suffix(12)) }
        } catch is CancellationError {
            // Interrupted by the user starting to speak again; the monitor loop
            // keeps recording that new utterance in the current segment.
        } catch {
            status = (error as? LocalizedError)?.errorDescription ?? "出错了：\(error.localizedDescription)"
        }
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

    // MARK: - Speaking (cancellable: barge-in stops the player immediately)

    private func speak(_ text: String) async {
        guard !Task.isCancelled else { return }
        phase = .speaking
        status = "DeepSeek 正在朗读…"
        activity.setProgress(nil)
        if let note = SessionNote(.reply, text) { _ = activity.requestReply(note) }
        do {
            let audio = try await DeepSeekVoiceAPI.tts(text: text, key: key, voice: voice, session: session)
            try Task.checkCancellation()
            let p = try AVAudioPlayer(data: audio)
            player = p
            p.prepareToPlay()
            p.play()
            let end = Date().addingTimeInterval(p.duration + 0.25)
            while Date() < end && !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(60))
            }
            p.stop()
            if player === p { player = nil }
        } catch {
            player?.stop(); player = nil
            if Task.isCancelled { return }
            // Keep the text on screen; a TTS failure must not end the session.
            try? await Task.sleep(for: .milliseconds(600))
        }
        if !Task.isCancelled { activity.update(.sharing) }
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
