// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import AVFoundation
import Accelerate

// Input-only recording belongs to this standalone test. Live sessions need
// duplex audio on start, resume and retry, with the user's current route.
private enum PhoneMic {
    static func activate() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode:.measurement)
        try? audio.setPreferredSampleRate(48000)
        try? audio.setPreferredIOBufferDuration(0.01)
        try audio.setActive(true)
        if let mic = audio.availableInputs?.first(where:{ $0.portType == .builtInMic }) {
            try audio.setPreferredInput(mic)
        }
    }
}

// A standalone check with no WebRTC, screen capture or file output.
struct MicrophoneCheck: View {
    @Environment(\.scenePhase) private var phase
    @State private var running = false
    @State private var muted = false
    @State private var result = skyText("Say a few words during the five-second test.", "测试持续 5 秒，请对着麦克风说几句话。")
    @State private var peak: Float = 0
    var body: some View {
        VStack(spacing:24) {
            Image(systemName:running ? "waveform" : "mic").font(.system(size:52)).foregroundStyle(.blue)
            Text(result).font(.title3.weight(.medium)).multilineTextAlignment(.center)
            ProgressView(value:min(1,peak * 8)).accessibilityLabel(skyText("Peak microphone level", "麦克风峰值电平"))
            Button(muted ? skyText("Unmute and test", "取消静音并测试") : running ? skyText("Stop test", "停止测试") : skyText("Test microphone", "测试麦克风")) {
                if muted {
                    do { try AVAudioApplication.shared.setInputMuted(false); muted = false }
                    catch { result = skyText("Couldn’t unmute this app.", "无法取消此 App 的静音。"); return }
                }
                running.toggle()
            }.buttonStyle(.borderedProminent)
            Text(skyText("Only on this iPhone. No audio is saved or sent. Other audio may pause.", "测试仅在这台 iPhone 上进行，不会保存或发送音频。其他音频可能会暂停播放。"))
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32).navigationTitle(skyText("Microphone", "麦克风"))
        .onChange(of:phase) { _, next in if next == .background { running = false } }
        .task(id:running) { if running { await check() } }
    }

    private func check() async {
        defer { running = false }
        peak = 0
        guard await AVAudioApplication.requestRecordPermission() else {
            result = skyText("Allow microphone access for SkyPhone in Settings.", "请在“设置”中允许 SkyPhone 使用麦克风。"); return
        }
        guard !Task.isCancelled, phase == .active else { return }
        muted = AVAudioApplication.shared.isInputMuted
        guard !muted else { result = skyText("SkyPhone’s microphone is muted.", "SkyPhone 的麦克风已静音。"); return }
        let engine = AVAudioEngine()
        let session = AVAudioSession.sharedInstance()
        defer {
            engine.stop()
            try? session.setPreferredInput(nil)
            try? session.setActive(false,options:.notifyOthersOnDeactivation)
        }
        do {
            try PhoneMic.activate()
            let node = engine.inputNode
            let format = node.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                result = skyText("No microphone available.", "没有可用的麦克风。"); return
            }
            let (levels, sink) = AsyncStream<Float>.makeStream(bufferingPolicy:.bufferingNewest(1))
            node.installTap(onBus:0,bufferSize:2048,format:format,block:Self.meter(sink))
            defer { node.removeTap(onBus:0); sink.finish() }
            try engine.start()
            result = skyText("Speak now…", "请开始说话…")
            let timeout = Task {
                try await Task.sleep(for:.seconds(5))
                sink.finish()
            }
            defer { timeout.cancel() }
            var received = false
            for await level in levels {
                received = true
                peak = max(peak,level)
            }
            if Task.isCancelled { result = skyText("Test stopped.", "测试已停止。") }
            else if !received { result = skyText("The microphone didn’t start.", "麦克风未启动。") }
            else { result = peak > 3.0/32768 ? skyText("Sound detected", "已检测到声音") : skyText("The iPhone returned silence.", "iPhone 未录到声音。") }
        } catch { result = skyText("Couldn’t start the mic. \(error.localizedDescription)", "无法启动麦克风。\(error.localizedDescription)") }
    }

    nonisolated private static func meter(_ sink: AsyncStream<Float>.Continuation) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let samples = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            var value: Float = 0
            vDSP_maxmgv(samples[0],1,&value,vDSP_Length(buffer.frameLength))
            sink.yield(value)
        }
    }
}
