import AVFoundation
import Foundation
import Speech

// Optional local verifier. It never opens a second recording session, sends
// audio to a server, stores a transcript on disk or performs a phone action.
@MainActor final class WeChatSpeech {
    private weak var capture: SkydiveAudio?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var polling: Task<Void, Never>?
    private var leadIn: AVAudioPCMBuffer?
    private let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000,
                                       channels: 1, interleaved: false)
    private var turn = UUID()
    private var grant = WeChatVoiceGrant()
    private var follow: WeChatFollowUpGrant?
    var onFollow: (@MainActor (WeChatFollowUpGrant) -> Void)?
    var onShortcut: (@MainActor (SkyVoiceShortcut) -> Void)?
    var onCaption: (@MainActor (String?) -> Void)?
    private var verifyWeChat = false
    private var shortcutsEnabled = false
    private var captionsEnabled = false
    private var shortcut = SkyVoiceShortcutGate()
    private var preview = SkySpeechPreview()
    private var vetoShortcut = false
    private var tapping = false
    private var retryTapAt = -Double.infinity

    func matches(_ candidate: WeChatFollowUpGrant) -> Bool {
        drain()
        return follow == candidate
    }

    func finish(_ candidate: WeChatFollowUpGrant) {
        if follow == candidate { follow = nil }
    }
    private var lastAudio = -Double.infinity
    private var lastVoice = -Double.infinity
    private var began = -Double.infinity
    private var finishing = false
    private var waitForSilence = false
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    init() {}

    private static func localRecognizer() -> SFSpeechRecognizer? {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let candidate = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
              candidate.supportsOnDeviceRecognition, candidate.isAvailable else { return nil }
        return candidate
    }

    static var available: Bool { localRecognizer() != nil }

    static func authorize() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                SFSpeechRecognizer.requestAuthorization { @Sendable _ in done.resume() }
            }
        }
        return available
    }

    func start(_ capture: SkydiveAudio, weChat: Bool = true,
               shortcuts: Bool = false, captions: Bool = false) {
        stop()
        guard weChat || shortcuts || captions, format != nil,
              SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        verifyWeChat = weChat
        shortcutsEnabled = shortcuts
        captionsEnabled = captions
        self.capture = capture
        recognizer = Self.localRecognizer()
        tapping = recognizer != nil && capture.startSpeechTap()
        lastAudio = uptime
        polling = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.drain(deliverShortcut:true)
            }
        }
    }

    func stop() {
        polling?.cancel()
        polling = nil
        if tapping { capture?.stopSpeechTap() }
        tapping = false
        retryTapAt = -Double.infinity
        capture = nil
        recognizer = nil
        cancelTurn()
        grant.clear()
        follow = nil
        shortcut.clear()
        verifyWeChat = false
        shortcutsEnabled = false
        captionsEnabled = false
        clearPreview()
        waitForSilence = false
        lastVoice = -Double.infinity
        lastAudio = -Double.infinity
    }

    func invalidate() {
        follow = nil
        grant.clear()
        shortcut.clear()
        clearPreview()
        cancelTurn()
        waitForSilence = true
        lastVoice = uptime
    }

    func recognizedBefore(_ time:Double) -> Bool {
        drain()
        return grant.predates(time)
    }

    func current(_ text: String, consume:Bool = false) -> Bool {
        drain()
        if consume { return grant.consumeCurrent(text,now:uptime) }
        return grant.forCurrent(text,now:uptime)
    }

    func permitsRecipient(_ name: String) -> Bool {
        drain()
        return grant.permits(name, now: uptime)
    }

    func permits(name: String, text: String) -> Bool {
        drain()
        return grant.permits(name, text: text, now: uptime)
    }

    func consume(name: String, text: String) -> Bool {
        drain()
        return grant.consume(name, text: text, now: uptime)
    }

    private func cancelTurn() {
        turn = UUID()
        vetoShortcut = false
        recognition?.cancel()
        recognition = nil
        request = nil
        leadIn = nil
        finishing = false
    }

    private func clearPreview() {
        let wasVisible = preview.visible != nil
        preview = SkySpeechPreview()
        if wasVisible { onCaption?(nil) }
    }

    private func refreshPreview(now: Double) {
        if captionsEnabled, preview.refresh(now:now) { onCaption?(preview.visible) }
    }

    private func resetTap(_ capture: SkydiveAudio, now: Double) {
        // A lost ring or route interruption can cut off a negation. Drop the
        // whole utterance and wait for fresh silence after the tap recovers.
        if tapping { capture.stopSpeechTap() }
        tapping = false
        recognizer = nil
        retryTapAt = now + 0.4
        invalidate()
    }

    private func begin(_ recognizer: SFSpeechRecognizer, now: Double) {
        let id = UUID()
        turn = id
        began = now
        let next = SFSpeechAudioBufferRecognitionRequest()
        next.requiresOnDeviceRecognition = true
        let showPreview = captionsEnabled
        let checkShortcut = shortcutsEnabled
        next.shouldReportPartialResults = showPreview || checkShortcut
        next.addsPunctuation = true
        next.taskHint = .dictation
        request = next
        recognition = recognizer.recognitionTask(with: next) { @Sendable [weak self] result, error in
            // Do not transfer Speech framework objects across actors.
            let final = result?.isFinal == true || error != nil
            let phrase = result?.bestTranscription.formattedString
            let label = showPreview && error == nil ? phrase.map(SkySpeechPreview.summary) : nil
            let veto = checkShortcut && phrase.map(SkyVoiceShortcut.veto) == true
            guard final || label != nil || veto else { return }
            let candidates: [String]
            if error == nil, let result, result.isFinal,
               !result.bestTranscription.segments.isEmpty,
               result.bestTranscription.segments.allSatisfy({ $0.confidence.isFinite && $0.confidence >= 0.45 }) {
                candidates = result.transcriptions.map(\.formattedString)
            } else {
                candidates = []
            }
            Task { @MainActor [weak self] in
                guard let self, self.turn == id else { return }
                if veto { self.vetoShortcut = true }
                if let label, self.captionsEnabled, !self.waitForSilence {
                    self.preview.observe(summary:label, now:self.uptime)
                    self.refreshPreview(now:self.uptime)
                }
                guard final, self.turn == id else { return }
                let ready = self.finishing && !self.waitForSilence && !candidates.isEmpty
                let allowShortcut = self.shortcutsEnabled && !self.vetoShortcut
                self.cancelTurn()
                guard ready else { self.invalidate(); return }
                if allowShortcut {
                    self.shortcut.accept(candidates, began:self.began, voicedAt:self.lastVoice, now:self.uptime)
                }
                guard self.verifyWeChat else { return }
                self.grant.accept(candidates, voicedAt: self.lastVoice, now: self.uptime)
                if let next = WeChatFollowUpGrant(candidates,began:self.began,voicedAt:self.lastVoice,now:self.uptime) {
                    self.follow = next
                    self.onFollow?(next)
                }
            }
        }
    }

    // Detect activity in short windows, not individual clicks or an assistant
    // transcript. Any subsequent activity revokes the preceding permission
    // before asynchronous recognition even begins, including “取消” and “别发”.
    private static func active(_ samples: UnsafePointer<Int16>, count: Int) -> Bool {
        for start in stride(from: 0, to: count, by: 960) {
            let end = min(count, start + 960)
            var energy: Int64 = 0
            for index in start..<end {
                let value = Int64(samples[index])
                energy += value * value
            }
            if energy > Int64(end - start) * 150 * 150 { return true }
        }
        return false
    }

    private func drain(deliverShortcut: Bool = false) {
        let now = uptime
        refreshPreview(now:now)
        grant.expire(now: now)
        if let follow, now - follow.finished > 10 { self.follow = nil }
        guard let capture, let format,
              SFSpeechRecognizer.authorizationStatus() == .authorized else { stop(); return }
        guard now >= retryTapAt else { return }
        if !tapping {
            guard !AVAudioApplication.shared.isInputMuted,
                  let local = Self.localRecognizer(), capture.startSpeechTap() else {
                retryTapAt = now + 0.5
                return
            }
            tapping = true
            recognizer = local
            lastVoice = now
            lastAudio = now
            waitForSilence = true
        }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition,
              !AVAudioApplication.shared.isInputMuted,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24_000),
              let samples = pcm.int16ChannelData?[0] else { resetTap(capture,now:now); return }
        let count = capture.readSpeechFrames(samples, capacity: Int(pcm.frameCapacity))
        guard count >= 0, now - lastAudio <= 0.5 else { resetTap(capture,now:now); return }
        guard count > 0 else { return }
        lastAudio = now
        pcm.frameLength = AVAudioFrameCount(count)
        let speaking = Self.active(UnsafePointer(samples), count: count)
        if speaking {
            grant.clear()
            follow = nil
            shortcut.clear()
            if finishing { invalidate(); return }
            lastVoice = now
        }
        if waitForSilence {
            if now - lastVoice >= 0.85 { waitForSilence = false }
            return
        }
        if finishing {
            if now - lastVoice > 5 { invalidate() }
            return
        }
        if deliverShortcut, shortcutsEnabled, !speaking, request == nil,
           let action = shortcut.take(now:now) {
            onShortcut?(action)
            return
        }
        if request == nil {
            // Keep at most one quiet buffer to retain a soft first syllable
            // (especially "不" or "别"). Never bridge an audio interruption.
            guard speaking else {
                leadIn = count <= 9_600 ? pcm : nil
                return
            }
            begin(recognizer, now:now)
            if let leadIn { request?.append(leadIn) }
            leadIn = nil
        }
        guard let request else { return }
        guard now - began < 18 else { invalidate(); return }
        request.append(pcm)
        if now - lastVoice >= 0.85 {
            finishing = true
            request.endAudio()
        }
    }
}
