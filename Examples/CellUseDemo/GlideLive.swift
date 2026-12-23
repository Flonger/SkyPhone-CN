// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import AVFoundation
import UIKit
import UserNotifications
import CellUse
import DeviceHubClient
import DeviceHubCore
import DeviceHubMedia
import Foundation
@preconcurrency import WebRTC

extension RemoteDisplayFrame {
    var glideGeometry: GlideScreenGeometry? {
        let geometry = GlideScreenGeometry(nativePixels: metadata.pixelSize, orientation: metadata.orientation)
        return geometry.matchesScreenshot(width: image.width, height: image.height) ? geometry : nil
    }
}

private struct IncomingEvent: Sendable {
    let data: Data
    let arrival: Double
}

private struct IncomingFeedback: Sendable {
    let feedback: FastFeedback
    let arrival: Double
}

private final class Events: NSObject, RTCDataChannelDelegate {
    let messageBarrier = WeChatBarrier()
    let stream: AsyncStream<IncomingEvent>
    let feedbackStream: AsyncStream<IncomingFeedback>
    private let sink: AsyncStream<IncomingEvent>.Continuation
    private let feedbackSink: AsyncStream<IncomingFeedback>.Continuation
    override init() {
        (stream,sink) = AsyncStream.makeStream(of:IncomingEvent.self,bufferingPolicy:.bufferingOldest(128))
        (feedbackStream,feedbackSink) = AsyncStream.makeStream(of:IncomingFeedback.self,bufferingPolicy:.bufferingOldest(256))
        super.init()
    }
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .closed {
            messageBarrier.block(at:.infinity)
            sink.finish()
            feedbackSink.finish()
        }
    }
    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let arrival = ProcessInfo.processInfo.systemUptime
        if let fast = ReplyPipeline.extractFastFeedback(from:buffer.data) {
            if case .ignore = fast { return }
            if case .dropped = feedbackSink.yield(IncomingFeedback(feedback:fast,arrival:arrival)) {
                if case .inkBatch = fast {
                    if case .dropped = sink.yield(IncomingEvent(data:buffer.data,arrival:arrival)) { sink.finish() }
                }
            }
            return
        }
        messageBarrier.observe(buffer.data,at:arrival)
        if case .dropped = sink.yield(IncomingEvent(data:buffer.data,arrival:arrival)) {
            messageBarrier.block(at:.infinity)
            sink.finish()
        }
    }
    func finish() {
        messageBarrier.block(at:.infinity)
        sink.finish()
        feedbackSink.finish()
    }
}

@MainActor @Observable final class GlideLive {
    private static let ssl: Void = { RTCInitializeSSL() }()
    @ObservationIgnored private var capture: SkydiveAudio?
    @ObservationIgnored private var callFactory: RTCPeerConnectionFactory?
    private(set) var active = false
    private(set) var connected = false
    private(set) var recovering = false
    @ObservationIgnored private var reconnectPolicy = SkyReconnectPolicy()
    private var optedInToRecovery: Bool {
        UserDefaults.standard.bool(forKey:"skyphone.autoRecover.v1")
    }
    private func canRestore(_ model: ProbeModel, _ account: GlideAccount) -> Bool {
        optedInToRecovery && !leftApp && !model.backgrounded && UIApplication.shared.applicationState == .active &&
        account.signedIn && !account.skydiveAccessDenied && !account.requiresAccessRecheck &&
        !account.needsAccessDecision && !model.closing && model.readyToStream && model.inputReady &&
        device != nil && model.session?.id == device?.id &&
        AVAudioApplication.shared.recordPermission == .granted && !AVAudioApplication.shared.isInputMuted
    }

    // Only an interrupted, already-sharing foreground session can reopen.
    // Keep the paired device, discard the old media channels and every input.
    private func recoverIfAllowed(_ reason: String, _ end: GlideReport.End) -> Bool {
        guard streaming, !paused, !checking, !recovering, !touching, !actionInFlight,
              !wechatBusy, !localBusy, !quietInput, issue == nil, feedback.pending == nil,
              let model = frameModel, let account = usageAccount,
              let delay = reconnectPolicy.nextDelay(enabled:optedInToRecovery,
                  foreground:!leftApp && !model.backgrounded,ready:canRestore(model,account)) else { return false }
        stop(reason,end,forReconnect:true)
        start(model,account,meter:Task { nil },tappedAt:ProcessInfo.processInfo.systemUptime,autoDelay:delay)
        return true
    }

    @ObservationIgnored private var recordedFirstPhoneAction = false
    private(set) var message = ""
    private(set) var note: SessionNote?
    private(set) var unreadUpdate: SessionNote?

    private var alertID = UUID()

    func markUpdateRead() {
        alertID = UUID()
        unreadUpdate = nil
        activity.setMissedUpdate(false)
    }

    private var recovery = ScreenRecovery()
    private var lastHelp: (text:String, time:Double)?
    private var lastServerReplyAt = -Double.infinity
    private var noteExpiry: Task<Void,Never>?
    private var noteRevision: UInt64 = 0
    private var acceptingNotesSince = Double.infinity
    @ObservationIgnored private let replyKeyboard = KeyboardBridge()
    @ObservationIgnored private let wechatSpeech = WeChatSpeech()
    @ObservationIgnored private var wechatRoute = WeChatRoute()
    @ObservationIgnored private var wechatEnabled = false
    @ObservationIgnored private var wechatBusy = false

    @ObservationIgnored private var shortcutsEnabled = false
    @ObservationIgnored private var captionsEnabled = false
    @ObservationIgnored private var shortcutTask: Task<Void,Never>?
    @ObservationIgnored private var queuedShortcuts: [(action:SkyVoiceShortcut,arrival:Double)] = []
    @ObservationIgnored private var commandEpoch = UUID()
    @ObservationIgnored private var remoteAfter = 0.0
    private var localBusy: Bool { shortcutTask != nil }

    private func startVoiceHelpers() {
        guard let capture, wechatEnabled || shortcutsEnabled || captionsEnabled else { return }
        wechatSpeech.start(capture,weChat:wechatEnabled,shortcuts:shortcutsEnabled,captions:captionsEnabled)
    }

    private func cancelShortcuts() {
        commandEpoch = UUID()
        queuedShortcuts.removeAll()
        shortcutTask?.cancel()
        shortcutTask = nil
        activity.setCaption(nil)
        activity.setProgress(nil)
    }

    private func handleShortcut(_ action: SkyVoiceShortcut) {
        guard streaming, shortcutsEnabled, UserDefaults.standard.bool(forKey:"skyphone.localCommands.v1") else { return }
        let now = ProcessInfo.processInfo.systemUptime
        switch action {
        case .pause: pause(); return
        case .stop: stop(); return
        case .interrupt:
            cancelShortcuts()
            launcher.cancelLaunch()
            closeWeChatRoute()
            transition = UUID()
            cancelContact()
            events?.messageBarrier.block(at:now)
            remoteAfter = now + 1.1
            acceptingNotesSince = remoteAfter
            clearObservation()
            shareAfter = Date()
            frameTime = .distantPast
            frameGate.signal()
            if !checking {
                display(nil)
                display(SessionNote(.progress,skyText("Stopped pending steps. Still listening.","已停止后续操作，继续聆听。")))
            }
            return
        default: break
        }
        guard leftApp, let model = frameModel, model.backgrounded, streaming, audioReady,
              !checking, !quietInput, !touching, !actionInFlight, !wechatBusy, issue == nil,
              feedback.pending == nil, cursor.dragStart == nil, model.inputReady,
              let geometry = screenGeometry, model.latestFrame.map(valid) == true,
              transportState == .normal, channel?.readyState == .open else {
            if !checking && issue == nil {
                display(SessionNote(.progress,skyText("Wait for a clear video feed.","请在短视频首页画面稳定后再说。")))
            }
            return
        }
        guard queuedShortcuts.count < 2 else {
            display(SessionNote(.progress,skyText("Queue full. Skipped this step.","正在处理前面的口令，本条未加入。")))
            return
        }
        queuedShortcuts.append((action,now))
        guard !localBusy else { return }
        let epoch = commandEpoch
        let state = transition
        let session = generation
        let revision = model.inputRevision
        shortcutTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.commandEpoch == epoch {
                    self.queuedShortcuts.removeAll()
                    self.shortcutTask = nil
                    if self.generation == session, self.transition == state {
                        self.remoteAfter = ProcessInfo.processInfo.systemUptime + 0.85
                        self.shareAfter = Date()
                        self.inputSince = .infinity
                        self.frameTime = .distantPast
                        self.frameGate.signal()
                    }
                }
            }
            while !self.queuedShortcuts.isEmpty && !Task.isCancelled {
                guard self.commandEpoch == epoch, self.generation == session, self.transition == state,
                      model.inputRevision == revision, self.screenGeometry == geometry else { return }
                let step = self.queuedShortcuts.removeFirst()
                guard ProcessInfo.processInfo.systemUptime - step.arrival <= 3.5 else {
                    self.display(SessionNote(.progress,skyText("Command expired.","口令已过期，已停止后续操作。")))
                    return
                }
                let ok = await self.videoStep(step.action,arrival:step.arrival,model:model,geometry:geometry)
                if !ok { return }
            }
        }
    }

    // OCR and color/shape evidence must come from the very same portrait
    // capture. No coordinates, names, frames or utterances are saved here.
    private func videoStep(_ action: SkyVoiceShortcut, arrival: Double, model: ProbeModel,
                           geometry: GlideScreenGeometry) async -> Bool {
        guard let device, let events, let channel else { return false }
        let session = generation
        let state = transition
        let revision = model.inputRevision
        let toggle = action == .like || action == .unlike
        let wanted = action == .like
        let start = ContinuousClock.now
        var previous = Date.distantPast
        let blocked = GlideError("Video screen changed.")
        var attempted = false
        @MainActor func eligible() -> Bool {
            !Task.isCancelled && generation == session && transition == state &&
            streaming && leftApp && model.backgrounded && !touching && !checking &&
            !wechatBusy && !actionInFlight && issue == nil && !quietInput && audioReady &&
            channel.readyState == .open && events.messageBarrier.allows(arrival) &&
            transportState == .normal && model.inputReady && model.inputRevision == revision &&
            model.session?.id == device.id && model.latestFrame.map(valid) == true &&
            screenGeometry == geometry && UserDefaults.standard.bool(forKey:"skyphone.localCommands.v1")
        }
        typealias Evidence = (marker:String,heart:ScreenSample.VideoHeart?)
        @MainActor func read(after: Date, until end: ContinuousClock.Instant) async throws -> Evidence {
            while eligible(), ContinuousClock.now < end {
                if let frame = model.latestFrame, valid(frame),
                   frame.metadata.receivedAt > max(previous.addingTimeInterval(0.095),after) {
                    previous = frame.metadata.receivedAt
                    guard let screen = await WeChatVision.read(frame.image), eligible(),
                          let marker = screen.feedMarker, ContinuousClock.now < end,
                          GlideControlState.captureIsFresh(previous,now:Date()) else { throw blocked }
                    if !toggle { return (marker,nil) }
                    guard let heart = ScreenSample.videoHeart(in:frame.image),
                          screen.supportsVideoHeart(at:heart.point), eligible() else { throw blocked }
                    return (marker,heart)
                }
                try await Task.sleep(for:.milliseconds(45))
            }
            throw blocked
        }

        guard eligible() else { return false }
        display(SessionNote(.progress,toggle ? skyText("Checking the heart…","正在核对点赞状态…")
                                             : skyText("Checking the feed…","正在核对视频画面…")))
        do {
            let earliest = max(shareAfter,lastAction)
            let limit = start.advanced(by:.milliseconds(2600))
            let a = try await read(after:earliest,until:limit)
            let b = try await read(after:earliest,until:limit)
            guard a.marker == b.marker, eligible(), Date().timeIntervalSince(previous) <= 0.85,
                  ProcessInfo.processInfo.systemUptime - arrival <= 4.5 else { throw blocked }
            if toggle {
                guard let first = a.heart, let heart = b.heart,
                      first.samePosition(as:heart), first.liked == heart.liked else { throw blocked }
                if heart.liked == wanted {
                    display(SessionNote(.progress,wanted ? skyText("Already liked.","已经点过赞了。")
                                                           : skyText("Already unliked.","当前未点赞。")))
                    return true
                }
                attempted = true
                try await device.command(geometry.command(for:.tap(x:heart.point.x,y:heart.point.y)))
            } else {
                guard action == .nextVideo || action == .previousVideo else { throw blocked }
                let next = action == .nextVideo
                attempted = true
                try await PhoneInputDelivery.deliver(
                    .swipe(fromX:0.48,fromY:next ? 0.70 : 0.30,toX:0.48,toY:next ? 0.30 : 0.70,duration:0.27),
                    settleVertical:true,contextIsValid:{ eligible() },
                    send:{ event in try await device.command(geometry.command(for:event)) })
            }
            guard eligible() else { throw blocked }
            inputs += 1
            lastAction = Date()
            let after = lastAction.addingTimeInterval(toggle ? 0.36 : 0.50)
            let end = ContinuousClock.now.advanced(by:.milliseconds(3200))
            let c = try await read(after:after,until:end)
            let d = try await read(after:after,until:end)
            guard eligible(), c.marker == d.marker else { throw blocked }
            if toggle {
                guard let base = b.heart, let one = c.heart, let two = d.heart,
                      one.samePosition(as:base), two.samePosition(as:base),
                      one.liked == wanted, two.liked == wanted,
                      b.marker.hasPrefix("@") ? b.marker == d.marker :
                        (!d.marker.hasPrefix("@") && b.marker.split(separator:"/").dropFirst().elementsEqual(d.marker.split(separator:"/").dropFirst()))
                else { throw blocked }
                display(SessionNote(.progress,wanted ? skyText("Heart is on.","已确认红心点亮。")
                                                       : skyText("Heart is off.","已确认取消点赞。")))
            } else {
                guard b.marker != d.marker, b.marker.hasPrefix("@") == d.marker.hasPrefix("@") else { throw blocked }
                display(SessionNote(.progress,skyText("Video details changed.","已滑动，视频信息已变化。")))
            }
            return true
        } catch {
            if eligible() {
                let msg = attempted ? skyText("Result unclear. No retry.","没看清结果，已停止，未重复点击或滑动。")
                                    : skyText("Feed controls unclear. Skipped.","未识别到稳定的视频控件，未操作。")
                display(SessionNote(.progress,msg))
            }
            return false
        }
    }

    private func closeWeChatRoute() {
        forgetWeChat()
        wechatRoute = WeChatRoute()
        wechatSpeech.invalidate()
        replyKeyboard.clear()
    }

    private func handleReply(_ reply: SessionNote, arrival: Double) {
        guard streaming, arrival >= acceptingNotesSince, arrival >= remoteAfter, !localBusy,
              !recovery.suppresses(reply,at:arrival) else { return }
        let visible = reply.forDisplay
        if reply.draft == true && reply.kind == .reply && !wechatBusy {
            // The keyboard checks the active document again at insertion. A
            // stale screen, interrupted command or expired reply stays in-app.
            replyKeyboard.clear()
            let age = ProcessInfo.processInfo.systemUptime - arrival
            if leftApp, frameModel?.backgrounded == true, !checking, issue == nil,
               frameModel?.inputReady == true, frameModel?.latestFrame.map(valid) == true,
               !touching, !actionInFlight, feedback.pending == nil,
               frameTime > max(lastAction,shareAfter), (0...2).contains(age),
               GlideControlState.captureIsFresh(frameTime,now:Date()),
               arrival >= inputSince {
                if replyKeyboard.offer(text:reply.text,code:reply.inputCode,created:Date().addingTimeInterval(-age)),
                   let current = replyKeyboard.read(), let image = frameModel?.latestFrame {
                    rememberDraft(current,frame:image)
                }
            }
        }
        display(visible,arrival:arrival)
        ReplyInbox.shared.receive(SavedReply(id:UUID(),date:Date(),note:visible))
    }

    private func display(_ next: SessionNote?, arrival: Double? = nil) {
        guard streaming else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if ReplyPipeline.shouldIgnoreDisplay(
            incoming:next,
            current:note,
            isLocal:arrival == nil,
            sinceLastServerReply:now - lastServerReplyAt
        ) { return }
        if let next, next.kind == .help, arrival == nil {
            if let lastHelp, lastHelp.text == next.text, now - lastHelp.time < 15 { return }
            lastHelp = (next.text,now)
        }
        guard note != next || arrival != nil else { return }
        let start = ProcessInfo.processInfo.systemUptime
        noteExpiry?.cancel()
        noteRevision &+= 1
        note = next
        if next != nil { activity.setCaption(nil) }
        activity.setProgress(arrival == nil && next?.kind == .progress ? next?.text : nil)
        if let next, next.needsAlert, arrival != nil {
            lastServerReplyAt = start
        }
        var islandRequested: Bool?
        if let next, next.showsInLiveActivity {
            let preview = next.preview
            if next.needsAlert {
                // Only flag known delivery failures. ActivityKit doesn't report expansion.
                markUpdateRead()
                let sendingBanner = ReplyPipeline.shouldNotify(next, backgrounded:leftApp,
                    bannersAvailable:bannersAvailable, enabled:SessionNotifications.preferred)
                let islandFirst = SessionNotifications.prefersIsland
                let expand = ReplyPipeline.shouldExpandActivity(next, backgrounded:leftApp, sendingBanner:sendingBanner,
                                                                islandFirst:islandFirst)
                let requested = expand && requestIslandAlert(next, bannerUnavailable:!sendingBanner)
                islandRequested = requested
                if !expand { activity.update(.feedback(preview)) }
                if sendingBanner && !(islandFirst && requested) {
                    deliverNotification(next, islandRequested:requested)
                }
            } else {
                activity.update(.feedback(preview))
            }
        } else if next == nil {
            activity.update(audioReady ? .sharing : .ready)
        }
        diagnostics.record(.feedback,.processed,since:start,arrival:arrival,
            notice:next.flatMap { GlideReport.Notice(rawValue:$0.kind.rawValue) } ?? .cleared,
            islandRequested:islandRequested)
        guard let next else { return }
        let lifetime: Int = switch next.kind {
        case .reply: 24
        case .done, .help: 18
        case .progress: 5
        }
        noteExpiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(lifetime)) } catch { return }
            self?.display(nil)
        }
    }

    private static let notificationID = "skyphone-session-latest"
    private(set) var bannersAvailable = false
    @ObservationIgnored private var notificationTask: Task<Void,Never>?
    @ObservationIgnored private var permissionTask: Task<Void,Never>?

    private func prepareNotifications() {
        permissionTask?.cancel()
        permissionTask = Task { [weak self] in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard !Task.isCancelled else { return }
            self?.bannersAvailable = SessionNotifications.canShowBanner(settings)
        }
    }

    func returnedToApp() {
        background(false)
        clearSessionNotification()
        prepareNotifications()
    }

    private func clearSessionNotification() {
        alertID = UUID()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:[Self.notificationID])
        center.removeDeliveredNotifications(withIdentifiers:[Self.notificationID])
    }

    @discardableResult
    private func requestIslandAlert(_ update: SessionNote, bannerUnavailable: Bool) -> Bool {
        let requested = activity.requestReply(update.preview)
        if ReplyPipeline.shouldBadge(update, backgrounded:leftApp, activityRequested:requested, bannerUnavailable:bannerUnavailable) {
            unreadUpdate = update
            activity.setMissedUpdate(true)
        }
        return requested
    }

    private func deliverNotification(_ update: SessionNote, islandRequested: Bool) {
        let id = alertID
        let previous = notificationTask
        // Serialize additions so a slow older request can't replace the newest reply.
        notificationTask = Task { [weak self] in
            await previous?.value
            guard let self, self.leftApp, self.alertID == id else { return }
            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()
            content.title = SessionActivity.alertTitle(for:update.kind)
            content.body = update.preview.text
            content.sound = .default
            #if !SKY_EXTERNAL_ONLY
            content.interruptionLevel = .timeSensitive
            #endif
            let request = UNNotificationRequest(identifier:Self.notificationID, content:content, trigger:nil)
            do {
                try await center.add(request)
                // The user may have returned or stopped while add was in flight.
                if self.alertID != id {
                    center.removePendingNotificationRequests(withIdentifiers:[Self.notificationID])
                    center.removeDeliveredNotifications(withIdentifiers:[Self.notificationID])
                }
            } catch {
                guard self.leftApp, self.alertID == id, !islandRequested else { return }
                self.requestIslandAlert(update, bannerUnavailable:true)
            }
        }
    }

    private func clearNotes() {
        cancelShortcuts()
        remoteAfter = 0
        forgetWeChat()
        replyKeyboard.clear()
        noteRevision &+= 1
        recovery = ScreenRecovery()
        lastHelp = nil
        lastServerReplyAt = -Double.infinity
        acceptingNotesSince = .infinity
        noteExpiry?.cancel()
        noteExpiry = nil
        note = nil
    }
    private(set) var issue: ControlIssue? {
        didSet { activity.setIssue(issue) }
    }
    private(set) var inputs = 0
    @ObservationIgnored private let activity = SessionActivity()
    private var run: Task<Void,Never>?
    private var pump: Task<Void,Never>?
    private var feedbackPump: Task<Void,Never>?
    private var heartbeat: Task<Void,Never>?
    private var audioMonitor: Task<Void,Never>?
    private(set) var audioReady = false
    private(set) var quietInput = false
    private(set) var transportState = TransportHealth.State.normal
    @ObservationIgnored private var highLatency = false
    @ObservationIgnored private var recentSpeechUntil = 0.0
    @ObservationIgnored private var voiceMeter = VoiceMeter()
    var transportWarning: String? {
        guard streaming else { return nil }
        switch transportState {
        case .normal: return nil
        case .suspect: return skyText("The live link may be stalled. If replies stop, reconnect.", "实时连接可能卡住了。如果一直没有回复，请点「重新连接」。")
        case .failed: return skyText("The live link is down. Reconnect to start a new session.", "实时连接已中断，请点「重新连接」开始新会话。")
        }
    }
    private weak var frameModel: ProbeModel?
    private var peer: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var events: Events?
    private var cursor = GlideCursor(width:720,height:1560)
    private var receipts: [String:[String:Any]] = [:]
    @ObservationIgnored let diagnostics = GlideDiagnostics()
    @ObservationIgnored private let frameGate = SignalGate()
    @ObservationIgnored private var audioObserver: NSObjectProtocol?
    private var connection = SessionConnection()
    // Categorized in memory only. Never copy service payloads or addresses.
    private(set) var voiceResult = SkyVoiceResult.idle
    private var failure: GlideReport.End = .connectionFailed
    private var origin = 0.0
    private var frameTime = Date.distantPast
    private var lastAction = Date.distantPast
    private var checking = false
    private var generation = UUID()
    private var device: DeviceSession?
    private var screenGeometry: GlideScreenGeometry?
    private var inputSince = 0.0
    private var inputRevision: UInt64 = 0
    @ObservationIgnored private let launcher = PairedLauncher()
    private var failedLaunches = Set<QuickLaunch>()
    private var leftApp = false
    private var shareAfter = Date.distantFuture

    private(set) var paused = false
    private(set) var failedInputs = 0
    private var transition = UUID()
    private var microphone: RTCAudioTrack?
    private var contactTimeout: Task<Void,Never>?
    private var actionInFlight = false
    private var publishedSample = ScreenSample()
    private var dragReference: ScreenSample?
    private var confirmation: ScreenConfirmation?
    private var confirmedAction: Date?
    private var feedback = NavigationFeedback()
    private var contactStart = 0.0
    private var lastMovement = 0.0
    private var touching = false

    private func cancelContact() {
        contactTimeout?.cancel()
        contactTimeout = nil
        dragReference = nil
        guard touching || cursor.dragStart != nil else { return }
        cursor = GlideCursor(width:cursor.width,height:cursor.height)
        transition = UUID()
        frameGate.signal()
        if touching, let device { Task { try? await device.command(.releaseAllInput) } }
        touching = false
    }

    private func resetTouchTimeout() {
        contactTimeout?.cancel()
        contactTimeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(6)) } catch { return }
            self?.cancelContact()
        }
    }


    private weak var usageAccount: GlideAccount?
    private var armed = false
    var streaming: Bool { connected && armed }

    private(set) var needsUnmute = false

    func resumeFromButton(_ model: ProbeModel) {
        guard paused else { return }
        if needsUnmute {
            do { try AVAudioApplication.shared.setInputMuted(false) }
            catch { message = "Couldn’t unmute SkyPhone."; return }
        }
        resume(model)
    }

    func resume(_ model: ProbeModel) {
        guard connected, !leftApp, !armed, !model.backgrounded,
              let device, model.session?.id == device.id else { return }
        transition = UUID()
        needsUnmute = false
        paused = false
        armed = true
        shareAfter = Date()
        frameTime = .distantPast
        do {
            try Self.activateAudio()
        } catch { audioFailed(); return }
        microphone?.isEnabled = true
        guard capture?.startCapture() == true else {
            recordInput()
            audioFailed()
            return
        }
        startVoiceHelpers()
        diagnostics.sharing(true)
        acceptingNotesSince = ProcessInfo.processInfo.systemUptime
        issue = nil
        activity.ensureActive()
        activity.update(.ready)
        monitorAudio()
    }

    private func recordInput() {
        guard let capture else { return }
        let session = AVAudioSession.sharedInstance()
        diagnostics.route(muted:AVAudioApplication.shared.isInputMuted,
                          builtIn:session.currentRoute.inputs.contains { $0.portType == .builtInMic },
                          recordingOnly:session.category == .record, signal:capture.hasSignal)
        diagnostics.input(frames:Int(capture.inputFrames), forwarded:Int(capture.deliveredFrames),
                          signal:capture.hasSignal, status:capture.lastStatus)
    }

    private func monitorAudio() {
        audioMonitor?.cancel()
        audioReady = false
        quietInput = false
        message = "Starting the microphone…"
        guard let pc = peer else { return }
        audioMonitor = Task {
            var health = AudioHealth(now:ProcessInfo.processInfo.systemUptime)
            var transport = TransportHealth()
            var baseline = true
            while !Task.isCancelled && streaming {
                if !baseline {
                    do { try await Task.sleep(for:.milliseconds(audioReady ? 500 : (quietInput ? 400 : 90))) } catch { return }
                }
                baseline = false
                guard !Task.isCancelled, streaming, peer === pc else { return }
                let counters: MediaCounters = await withCheckedContinuation { reply in
                    pc.statistics { report in
                        var sample = MediaCounters()
                        for stat in report.statistics.values {
                            let selected = (stat.values["selectedCandidatePairId"] as? String).flatMap {
                                report.statistics[$0]
                            }
                            sample.include(type:stat.type,values:stat.values,
                                           selectedPair:selected?.type == "candidate-pair" ? selected?.values : nil)
                        }
                        reply.resume(returning:sample)
                    }
                }
                guard !Task.isCancelled, streaming, peer === pc else { return }
                let ice = pc.iceConnectionState
                let nextState = transport.update(counters, iceDisconnected:ice == .disconnected,
                                                 iceFailed:ice == .failed, now:ProcessInfo.processInfo.systemUptime)
                diagnostics.transport(warning:nextState != .normal,
                                      newlyDetected:nextState != .normal && transportState == .normal,
                                      roundTripMs:counters.roundTripMs)
                if nextState != transportState {
                    transportState = nextState
                    activity.setLinkWarning(nextState != .normal)
                }
                let now = ProcessInfo.processInfo.systemUptime
                let broken = reconnectPolicy.broken(nextState,now:now,
                    heardVoice:recentSpeechUntil > 0 && now - recentSpeechUntil <= 7,
                    lastReply:lastServerReplyAt)
                if broken {
                    let reason = skyText("Live connection lost. Start a new session.",
                                         "实时连接中断，请重新开始会话。")
                    if recoverIfAllowed(reason,.connectionFailed) { return }
                    if nextState == .failed {
                        stop(reason,.connectionFailed)
                        return
                    }
                }
                if let ms = counters.roundTripMs {
                    if ms >= 350 { highLatency = true }
                    else if ms < 220 { highLatency = false }
                } else { highLatency = false }
                recordInput()
                if AVAudioApplication.shared.isInputMuted {
                    pause()
                    issue = .muted
                    needsUnmute = true
                    message = "SkyPhone’s microphone is muted."
                    return
                }
                diagnostics.media(audio:counters.audioPackets,video:counters.videoPackets,
                                  seconds:counters.sampledSeconds,energy:counters.energy)
                var measured = counters
                measured.rawSignal = capture?.hasSignal
                measured.deliveredFrames = capture?.deliveredFrames
                switch health.update(measured,now:ProcessInfo.processInfo.systemUptime) {
                case .pending: break
                case .flowing:
                    if !audioReady {
                        diagnostics.firstSound()
                        audioReady = true
                        voiceResult = .flowing
                        if note == nil { activity.update(.sharing) }
                        quietInput = false
                        message = "What would you like to do?"
                    }
                case .quiet:
                    if !quietInput {
                        audioReady = false
                        quietInput = true
                        message = "Try Voice Memos with SkyPhone closed. If that’s silent too, restart your iPhone."
                    }
                case .noVideo:
                    connection.stage = .videoStream
                    let reason = "Your screen wasn’t sending. Start a new session to retry."
                    if !recoverIfAllowed(reason,.connectionFailed) { stop(reason,.connectionFailed) }
                    return
                case .restart:
                    audioReady = false
                    quietInput = false
                    diagnostics.restartedAudio()
                    message = "Reconnecting the microphone…"
                    microphone?.isEnabled = false
                    cancelShortcuts()
                    wechatSpeech.stop()
                    closeWeChatRoute()
                    capture?.stopCapture()
                    do {
                        try await Task.sleep(for:.milliseconds(250))
                        guard !Task.isCancelled, streaming, peer === pc else { return }
                        // The standalone mic test uses record-only mode, which disables playout.
                        try Self.activateAudio()
                        microphone?.isEnabled = true
                        guard capture?.startCapture() == true else {
                            recordInput()
                            audioFailed()
                            return
                        }
                        startVoiceHelpers()
                    } catch {
                        guard !Task.isCancelled, streaming, peer === pc else { return }
                        audioFailed()
                        return
                    }
                case .stalled:
                    if !recoverIfAllowed("The microphone stopped sending audio. Start a new session to retry.",.connectionFailed) {
                        audioFailed()
                    }
                    return
                }
            }
        }
    }

    private func audioFailed() {
        connection.stage = .audioStream
        stop("The microphone stopped sending audio. Start a new session to retry.", .connectionFailed)
    }

    private func clearObservation() {
        publishedSample = ScreenSample()
        confirmation = nil
        confirmedAction = nil
        feedback = NavigationFeedback()
        inputSince = .infinity
    }

    func pause() {
        guard streaming else { return }
        launcher.cancelLaunch()
        transition = UUID()
        cancelContact()
        armed = false
        paused = true
        quietInput = false
        transportState = .normal
        reconnectPolicy.resetObservation()
        activity.setLinkWarning(false)
        highLatency = false; recentSpeechUntil = 0; voiceMeter = VoiceMeter()
        clearObservation()
        frameGate.signal()
        shareAfter = .distantFuture
        frameTime = .distantPast
        audioMonitor?.cancel(); audioMonitor = nil; audioReady = false
        microphone?.isEnabled = false
        wechatSpeech.stop()
        wechatRoute = WeChatRoute()
        capture?.stopCapture()
        recordInput()
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        diagnostics.sharing(false)
        clearNotes()
        issue = nil
        activity.update(.paused)
        message = "Your screen and microphone are off."
    }

    func background(_ value: Bool) {
        guard active, leftApp != value else { return }
        replyKeyboard.clear()
        cancelContact()
        leftApp = value
        cancelShortcuts()
        if !value, wechatEnabled { closeWeChatRoute() }
        else if !wechatEnabled && (shortcutsEnabled || captionsEnabled) { wechatSpeech.invalidate() }
        activity.setBackgrounded(value)
        guard connected else {
            if value { stop("Connection interrupted. Tap Start session again and keep SkyPhone open.", .setupInterrupted) }
            return
        }
        transition = UUID()
        frameGate.signal()
        frameTime = .distantPast
        cursor = GlideCursor(width:cursor.width,height:cursor.height)
        if armed {
            shareAfter = Date()
            inputSince = .infinity
        }
    }

    func stop(_ reason: String = "Session ended.", _ end: GlideReport.End = .stopped, forReconnect: Bool = false) {
        guard active else { return }
        if !forReconnect, end == .channelClosed,
           peer?.iceConnectionState == .disconnected || peer?.iceConnectionState == .failed || transportState != .normal,
           recoverIfAllowed(reason,end) { return }
        recovering = false
        reconnectPolicy.resetObservation()
        switch end {
        case .setupInterrupted: voiceResult = .interrupted
        case .connectionFailed: voiceResult = .failure(connection, connected: connected)
        case .channelClosed: voiceResult = .dropped
        case .phoneDisconnected: voiceResult = .screen
        case .serviceError, .invalidEvent: voiceResult = .other
        default: if voiceResult == .starting { voiceResult = .idle }
        }
        launcher.cancelLaunch()
        if let audioObserver { NotificationCenter.default.removeObserver(audioObserver) }
        audioObserver = nil
        cancelContact()
        recordInput()
        wechatSpeech.stop()
        wechatRoute = WeChatRoute()
        wechatEnabled = false
        shortcutsEnabled = false
        captionsEnabled = false
        capture?.stopCapture()
        clearNotes()
        let failureIssue: ControlIssue? = switch end {
        case .phoneDisconnected: .disconnected
        case .channelClosed, .serviceEnded, .serviceError: .service
        case .confirmation: .confirmation
        default: nil
        }
        clearSessionNotification()
        unreadUpdate = nil
        activity.end(issue:failureIssue)
        issue = nil
        diagnostics.finish(end, reconnecting:forReconnect)
        SkyPhoneAnalytics.endSession(end,connected:connected,firstActionAccepted:recordedFirstPhoneAction,
                                     duration:ProcessInfo.processInfo.systemUptime-origin,
                                     trace:end == .connectionFailed ? connection : nil,
                                     ice:peer?.iceConnectionState.rawValue, channel:channel?.readyState.rawValue,
                                     possibleVPNConflict:frameModel?.possibleVPNConflict == true)
        if !forReconnect, let usageAccount { diagnostics.measureEnd(usageAccount) }
        needsUnmute = false
        clearObservation()
        active = false; connected = false; generation = UUID()
        transportState = .normal; quietInput = false
        highLatency = false; recentSpeechUntil = 0; voiceMeter = VoiceMeter()
        armed = false; paused = false
        audioMonitor?.cancel(); audioMonitor = nil; audioReady = false
        microphone?.isEnabled = false; microphone = nil
        transition = UUID()
        frameGate.signal()
        frameModel?.liveFrameSignal?.finish()
        frameModel?.liveFrameSignal = nil
        if !forReconnect, let model = frameModel, let id = device?.id {
            // Stop local capture too. Leave the paired VPN available.
            Task { @MainActor in
                guard !self.active, model.session?.id == id, !model.closing else { return }
                await model.stop()
            }
        }
        frameModel = nil
        heartbeat?.cancel(); heartbeat = nil
        feedbackPump?.cancel(); feedbackPump = nil
        run?.cancel(); pump?.cancel(); run = nil; pump = nil
        events?.finish(); events = nil
        channel?.delegate = nil; channel?.close(); channel = nil
        peer?.close(); peer = nil; device = nil
        callFactory = nil
        capture = nil
        try? AVAudioSession.sharedInstance().setPreferredInput(nil)
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        message = end == .stopped || end == .hangup ? "" : reason
    }

    func clearSessionMessage() {
        if !active { message = "" }
    }

    func start(_ model: ProbeModel, _ account: GlideAccount, meter: Task<AccountUsage?,Never>, tappedAt: Double, autoDelay: Int? = nil) {
        guard !active, model.readyToStream, let session = model.session,
              let geometry = model.latestFrame?.glideGeometry else {
            SkyPhoneAnalytics.gate(.blocked, reason:.screenUnavailable)
            message = "SkyPhone couldn’t read your screen."; return
        }
        if autoDelay == nil { reconnectPolicy = SkyReconnectPolicy() }
        recovering = autoDelay != nil
        prepareNotifications()
        voiceResult = .starting
        active = true; message = "Keep SkyPhone open until you’re connected."; device = session
        frameModel = model
        origin = ProcessInfo.processInfo.systemUptime
        recordedFirstPhoneAction = false
        SkyPhoneAnalytics.track(.sessionStarted)
        failedInputs = 0; frameTime = .distantPast; lastAction = .distantPast
        failedLaunches.removeAll()
        leftApp = false; checking = false; inputs = 0; receipts.removeAll()
        setScreenGeometry(geometry)
        inputSince = 0
        inputRevision = model.inputRevision
        let id = generation
        feedback = NavigationFeedback()
        diagnostics.start(at:origin,tappedAt:tappedAt)
        usageAccount = account
        diagnostics.measureStart(meter)
        let trace = SessionConnection()
        connection = trace
        failure = .connectionFailed
        audioObserver = NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,
            object:AVAudioSession.sharedInstance(),queue:.main) { [weak self] note in
            guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                self.diagnostics.interruption()
                if self.streaming {
                    self.pause()
                    self.issue = .interrupted
                    self.message = ControlIssue.interrupted.hint
                } else if self.recovering {
                    self.stop(ControlIssue.interrupted.hint,.setupInterrupted)
                }
            }
        }
        run = Task {
            do {
                if let autoDelay {
                    try await Task.sleep(for:.milliseconds(autoDelay))
                    guard generation == id, canRestore(model,account) else {
                        if generation == id { stop("Connection interrupted. Tap Start session again and keep SkyPhone open.",.setupInterrupted) }
                        return
                    }
                }
                SkyPhoneAnalytics.gate(.microphone)
                guard await AVAudioApplication.requestRecordPermission() else {
                    SkyPhoneAnalytics.gate(.blocked, reason:.microphoneDenied)
                    throw GlideError("Allow microphone access in Settings.")
                }
                SkyPhoneAnalytics.gate(.allowed)
                try Task.checkCancellation()
                try await connect(model,account,trace)
            } catch {
                guard generation == id else { return }
                trace.record(error)
                if ChatGPTReachability.isNetworkFailure(error) {
                    let reason = model.localConnection.external
                        ? skyText("ChatGPT did not respond. Check your current VPN and node in Settings → Network & VPN.",
                                  "ChatGPT 没有响应。请在「设置 → 网络与 VPN」检查当前代理和节点。")
                        : "Couldn’t reach ChatGPT. Check your connection. SkyPhone’s local VPN may replace another VPN. Try a network where ChatGPT works without one."
                    stop(reason, failure)
                } else { stop(error.localizedDescription, failure) }
            }
        }
    }

    private static func activateAudio() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker,.allowBluetoothHFP,.mixWithOthers])
        try? audio.setPreferredSampleRate(48000)
        try? audio.setPreferredIOBufferDuration(0.01)
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true)
    }

    private func connect(_ model: ProbeModel, _ account: GlideAccount, _ trace: SessionConnection) async throws {
        trace.stage = .audioSession
        try Self.activateAudio()
        trace.stage = .peerCreation
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        _ = Self.ssl
        let io = SkydiveAudio()
        capture = io
        let factory = RTCPeerConnectionFactory(encoderFactory:RTCDefaultVideoEncoderFactory(),
            decoderFactory:RTCDefaultVideoDecoderFactory(),audioDevice:io)
        callFactory = factory
        let constraints = RTCMediaConstraints(mandatoryConstraints:nil,optionalConstraints:nil)
        guard let pc = factory.peerConnection(with:config,constraints:constraints,delegate:nil) else {
            throw GlideError("WebRTC could not start.")
        }
        peer = pc
        trace.stage = .mediaTracks
        let mic = factory.audioTrack(withTrackId:"mic")
        let source = factory.videoSource(forScreenCast:true)
        let capturer = RTCVideoCapturer(delegate:source)
        let video = factory.videoTrack(with:source,trackId:"screen")
        let send = RTCRtpTransceiverInit()
        send.direction = .sendOnly
        mic.isEnabled = false
        microphone = mic
        guard pc.add(mic,streamIds:["glide"]) != nil else { throw GlideError("Microphone track unavailable.") }
        guard let screen = pc.addTransceiver(with:video,init:send) else { throw GlideError("Screen track unavailable.") }
        let dc = RTCDataChannelConfiguration()
        dc.isNegotiated = true; dc.channelId = 0; dc.isOrdered = true
        trace.stage = .dataChannel
        guard let data = pc.dataChannel(forLabel:"",configuration:dc) else { throw GlideError("No command channel.") }
        let listener = Events()
        events = listener; channel = data; data.delegate = listener
        trace.stage = .offer
        let offer = try await pc.offer(for:constraints)
        try Task.checkCancellation()
        trace.stage = .localDescription
        try await pc.setLocalDescription(offer)
        trace.stage = .iceGathering
        for _ in 0..<150 where pc.iceGatheringState != .complete { try await Task.sleep(for:.milliseconds(20)) }
        try Task.checkCancellation()
        wechatEnabled = UserDefaults.standard.bool(forKey:WeChatRoute.preference) &&
            replyKeyboard.available && skydive_launch_available() && WeChatSpeech.available
        shortcutsEnabled = UserDefaults.standard.bool(forKey:"skyphone.localCommands.v1") && WeChatSpeech.available
        captionsEnabled = UserDefaults.standard.bool(forKey:"skyphone.islandTranscript.v1") && WeChatSpeech.available
        wechatSpeech.onFollow = { [weak self] next in self?.scheduleWeChat(next) }
        wechatSpeech.onShortcut = { [weak self] action in self?.handleShortcut(action) }
        wechatSpeech.onCaption = { [weak self] text in
            guard let self else { return }
            let visible = self.streaming && self.captionsEnabled && self.note == nil &&
                !self.checking && !self.localBusy && self.issue == nil && self.transportState == .normal &&
                UserDefaults.standard.bool(forKey:"skyphone.islandTranscript.v1")
            self.activity.setCaption(visible ? text : nil)
        }
        let answer = try await account.answer(pc.localDescription?.sdp ?? offer.sdp,width:cursor.width,height:cursor.height,
            pairedLaunchAvailable:skydive_launch_available(),replyInChinese:skyChinese,
            keyboardAvailable:replyKeyboard.available,voiceSend:wechatEnabled,localCommands:shortcutsEnabled,trace:trace)
        try Task.checkCancellation()
        trace.stage = .remoteDescription
        try await pc.setRemoteDescription(RTCSessionDescription(type:.answer,sdp:answer))
        trace.stage = .channelOpen
        for _ in 0..<750 where data.readyState != .open { try await Task.sleep(for:.milliseconds(20)) }
        try Task.checkCancellation()
        guard data.readyState == .open else {
            throw GlideError(SkyVoiceResult.transport.detail)
        }
        let parameters = screen.sender.parameters
        parameters.degradationPreference = NSNumber(value:RTCDegradationPreference.maintainResolution.rawValue)
        screen.sender.parameters = parameters
        if recovering && !canRestore(model,account) {
            stop("Connection interrupted. Tap Start session again and keep SkyPhone open.",.setupInterrupted)
            return
        }
        recovering = false
        activity.setBackgrounded(leftApp)
        activity.start()
        activity.setLinkWarning(false)
        model.clearVPNWarning()
        diagnostics.connected()
        connected = true
        voiceResult = .connected
        SkyPhoneAnalytics.trackSessionMilestone(.sessionConnected,elapsed:ProcessInfo.processInfo.systemUptime-origin)
        resume(model)
        try Task.checkCancellation()
        var renderer = SkydiveRenderer(width:cursor.width,height:cursor.height)
        let (signals,signal) = AsyncStream<Void>.makeStream(bufferingPolicy:.bufferingNewest(1))
        model.liveFrameSignal = signal
        // Also check for disconnection or a stalled stream without new frames.
        // Wake faster while waiting for a post-action screenshot so responses arrive sooner.
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                if let self, self.streaming, let capture = self.capture {
                    let levels = self.voiceMeter.sample(capture.waveformSnapshot)
                    if levels.filter({ $0 >= 3 }).count >= 2 {
                        self.recentSpeechUntil = ProcessInfo.processInfo.systemUptime + 1.2
                    }
                }
                signal.yield(Void())
                let interval = self.map { live -> Int in
                    guard live.streaming else { return 250 }
                    return live.feedback.pending != nil || Date() <= live.shareAfter ? 50 : 85
                } ?? 250
                do { try await Task.sleep(for:.milliseconds(interval),clock:.continuous) } catch { return }
            }
        }
        pump = Task {
            var processed = Date.distantPast
            var pacing = ScreenPacing()
            var wait = ControlWait()
            for await _ in signals {
                guard !Task.isCancelled else { return }
                let frame = model.latestFrame
                let newGeometry = frame.flatMap { isFresh($0) ? $0.glideGeometry : nil }
                let geometryChanged = newGeometry.map { $0 != screenGeometry } ?? false
                if inputRevision != model.inputRevision || geometryChanged {
                    cancelShortcuts()
                    cancelContact()
                    inputRevision = model.inputRevision
                    transition = UUID()
                    inputSince = .infinity
                    frameTime = .distantPast
                    if !geometryChanged, feedback.pending != nil, confirmation != nil {
                        // A missed capture suspends input. Keep only the baseline
                        // for the completed gesture, never its touch or queued input.
                        publishedSample = ScreenSample()
                        confirmation?.captureInterrupted()
                    } else {
                        clearObservation()
                    }
                    pacing = ScreenPacing()
                    if let newGeometry { setScreenGeometry(newGeometry) }
                    else { cursor = GlideCursor(width:cursor.width,height:cursor.height) }
                    renderer = SkydiveRenderer(width:cursor.width,height:cursor.height)
                    frameGate.signal()
                }
                let state = GlideControlState.evaluate(
                    sameDevice: device != nil && model.session?.id == device?.id,
                    channelOpen: data.readyState == .open,
                    background: streaming && leftApp == model.backgrounded && Date() > shareAfter,
                    inputReady: model.inputReady,
                    freshFrame: frame.map { valid($0) && $0.metadata.receivedAt > shareAfter } ?? false)
                if streaming && leftApp == model.backgrounded && Date() > shareAfter {
                    let reason: ControlIssue?
                    if quietInput { reason = .silent }
                    else if checking { reason = .safety }
                    else if !model.inputReady { reason = .touch }
                    else if state == .paused { reason = .screen }
                    else { reason = nil }
                    let currentIssue = wait.update(reason,now:ProcessInfo.processInfo.systemUptime)
                    if currentIssue != issue { issue = currentIssue }
                } else { wait = ControlWait() }
                // App transitions and pending feedback aren't capture stalls.
                diagnostics.tick(unavailable:state == .paused && streaming && Date() > shareAfter &&
                                 leftApp == model.backgrounded && (frame == nil || frame.map(valid) == false))
                switch state {
                case .disconnected:
                    stop(data.readyState == .open ? "Phone control disconnected." : "Live channel closed.",
                         data.readyState == .open ? .phoneDisconnected : .channelClosed)
                    return
                case .paused:
                    // A late frame must not erase the cursor between down and up.
                    if !model.inputReady || (frame != nil && frame?.glideGeometry == nil) {
                        cancelContact()
                        if frameTime != .distantPast {
                            transition = UUID()
                            frameGate.signal()
                            cursor = GlideCursor(width:cursor.width,height:cursor.height)
                        }
                    }
                    frameTime = .distantPast
                case .ready:
                    guard let f = frame, f.metadata.receivedAt > processed else { continue }
                    let stamp = f.metadata.receivedAt
                    let prior = model.previousFrameTime
                    // Exclude the screenshot already in flight at a sharing boundary.
                    guard prior > shareAfter || feedback.pending != nil else { continue }
                    guard !localBusy, !actionInFlight, feedback.canSample(previous:prior,frame:stamp) else { continue }
                    let urgent = feedback.pending != nil || touching || frameTime <= max(lastAction,shareAfter)
                    let speech = ProcessInfo.processInfo.systemUptime < recentSpeechUntil
                    guard pacing.shouldRender(stamp,urgent:urgent,voiceActive:speech,highLatency:highLatency) else { continue }
                    let started = ProcessInfo.processInfo.systemUptime
                    let before = transition
                    // Always submit the first new frame after input, during a drag,
                    // or after one second of an unchanged screen.
                    let compare = feedback.pending == nil && !touching && frameTime > max(lastAction,shareAfter)
                        && stamp.timeIntervalSince(frameTime) < 1
                    let pending = feedback.pending
                    let result = await renderer.prepare(f.image,time:stamp,compareWith:compare ? frameTime : nil,
                                                        tapTarget:feedback.target,reference:frameTime)
                    guard !Task.isCancelled, before == transition, streaming,
                          leftApp == model.backgrounded, stamp > shareAfter,
                          model.inputReady, model.session?.id == device?.id,
                          data.readyState == .open, valid(f), model.latestFrame.map(valid) == true else { continue }
                    guard !localBusy, !actionInFlight, pending == feedback.pending, stamp > lastAction, let result else { continue }
                    pacing.rendered(duplicate:result.duplicate)
                    if pending != nil {
                        let accepted = confirmation?.accepts(result.sample,at:stamp,switchChanged:result.switchChanged) == true
                        if !accepted || !feedback.ready(previous:prior,frame:stamp,switchChanged:result.switchChanged) {
                            processed = stamp
                            diagnostics.render(since:started,skipped:true,moving:true)
                            continue
                        }
                    }
                    if result.duplicate && frameTime > lastAction && !touching {
                        processed = stamp
                        diagnostics.render(since:started,skipped:true)
                        continue
                    }
                    let pixel = result.buffer
                    processed = stamp
                    diagnostics.render(since:started,skipped:false)
                    publishedSample = result.sample
                    let rtc = RTCVideoFrame(buffer:RTCCVPixelBuffer(pixelBuffer:pixel),rotation:._0,
                        timeStampNs:Int64(ProcessInfo.processInfo.systemUptime*1e9))
                    source.capturer(capturer,didCapture:rtc)
                    if let lift = feedback.pending {
                        confirmedAction = lift
                        confirmation = nil
                        feedback.published(at:ProcessInfo.processInfo.systemUptime)
                    }
                    frameTime = stamp
                    if inputSince == .infinity { inputSince = ProcessInfo.processInfo.systemUptime }
                    frameGate.signal()
                    diagnostics.frame(age:-frameTime.timeIntervalSinceNow)
                }
            }
        }
        feedbackPump = Task(priority:.userInitiated) { [weak self] in
            for await item in listener.feedbackStream {
                guard !Task.isCancelled, let self else { return }
                self.receiveFastFeedback(item.feedback,arrival:item.arrival)
            }
        }
        for await bytes in listener.stream {
            try Task.checkCancellation()
            try await receive(bytes.data,model,arrival:bytes.arrival)
        }
        try Task.checkCancellation()
        stop("Channel closed.", .channelClosed)
    }

    private func receiveFastFeedback(_ feedback: FastFeedback, arrival: Double) {
        guard active else { return }
        switch feedback {
        case .ignore: return
        case .label(let progress):
            if !checking, !localBusy, arrival >= max(acceptingNotesSince,remoteAfter) { display(progress,arrival:arrival) }
        case .inkBatch(let commands):
            diagnostics.batch()
            var results = [[String:Any]]()
            var batchReply: SessionNote?
            func flushReply() {
                guard let reply = batchReply else { return }
                batchReply = nil
                handleReply(reply,arrival:arrival)
            }
            defer { flushReply() }
            let allowed = streaming && arrival >= acceptingNotesSince
            for (index,cmd) in commands.enumerated() {
                if let result = receipts[cmd.id] { results.append(result); continue }
                let began = ProcessInfo.processInfo.systemUptime
                let handled = allowed && (cmd.note != nil || cmd.isClear)
                if handled {
                    if let reply = cmd.note {
                        if reply.kind == .done {
                            // Suppress routine action confirmations; acknowledge silently.
                        } else {
                            if let prior = batchReply, prior.kind == .reply, reply.kind == .reply,
                               prior.inputCode == nil, reply.inputCode == nil,
                               !(reply.draft == true && prior.draft != true) {
                                batchReply = prior.appending(reply)
                            } else {
                                flushReply()
                                batchReply = reply
                            }
                            if !ReplyPipeline.nextInkCommandCoalesces(in:commands,after:index,receipts:receipts,allowed:allowed) {
                                flushReply()
                            }
                        }
                    } else if ReplyPipeline.shouldClearNote(note) {
                        display(nil)
                    }
                }
                if !handled { diagnostics.record(.feedback,allowed ? .unsupported : .paused,since:began,arrival:arrival) }
                var result: [String:Any] = ["command_id":cmd.id,"status":handled ? "succeeded" : "failed",
                    "timestamp":Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)]
                if !handled { result["code"] = "execution_failed" }
                receipts[cmd.id] = result
                results.append(result)
            }
            flushReply()
            if !results.isEmpty {
                do {
                    let replyID = UUID().uuidString
                    let reply: [String:Any] = ["type":"computer.command.results","event_id":replyID,"results":results,"held_modifiers":[String]()]
                    let buffer = RTCDataBuffer(data:try JSONSerialization.data(withJSONObject:reply),isBinary:false)
                    let sent = ProcessInfo.processInfo.systemUptime
                    guard channel?.sendData(buffer) == true else {
                        stop("Could not acknowledge command.", .replyFailed)
                        return
                    }
                    diagnostics.sentReply(id:replyID,at:sent)
                } catch {
                    stop("Could not acknowledge command.", .replyFailed)
                }
            }
        }
    }

    // Transient, in-memory only. An outgoing bubble must actually appear in
    // two fresh frames after our single send attempt to arm recall.
    private struct Outgoing {
        let name: String
        let text: String
        let time: Double
    }
    @ObservationIgnored private var outgoing: Outgoing?
    @ObservationIgnored private var verifyingOutgoing = false
    @ObservationIgnored private var followTask: Task<Void,Never>?
    @ObservationIgnored private var draftContext: (id:UUID,name:String,code:String)?
    @ObservationIgnored private var draftScan: Task<Void,Never>?

    private func forgetWeChat() {
        followTask?.cancel()
        followTask = nil
        draftScan?.cancel()
        draftScan = nil
        draftContext = nil
        outgoing = nil
    }

    private func rememberDraft(_ packet: KeyboardPacket, frame: RemoteDisplayFrame) {
        draftScan?.cancel()
        draftContext = nil
        outgoing = nil
        guard wechatEnabled else { return }
        let session = generation
        let state = transition
        let offered = ProcessInfo.processInfo.systemUptime - max(0,Date().timeIntervalSince(packet.created))
        draftScan = Task { @MainActor [weak self] in
            guard let screen = await WeChatVision.read(frame.image),
                  let code = screen.keyboardCode, packet.code == nil || packet.code == code,
                  let name = screen.composerName(code:code),
                  screen.matchesComposer(name:name,text:nil,code:code),
                  let self, !Task.isCancelled, self.generation == session, self.transition == state,
                  self.streaming, self.leftApp, self.replyKeyboard.read()?.id == packet.id else { return }
            self.draftContext = (packet.id,name,code)
            // A direct, named request may also come back via the draft channel.
            // It can only proceed with a matching *local* voice grant and route.
            guard packet.code != nil, WeChatCommand.safeMessage(name:name,text:packet.text) else { return }
            for _ in 0..<32 {
                guard !Task.isCancelled, self.generation == session, self.transition == state,
                      self.streaming, self.leftApp, !self.checking, self.draftContext?.id == packet.id,
                      self.replyKeyboard.read()?.id == packet.id else { return }
                if self.wechatSpeech.recognizedBefore(offered) {
                    let here = self.wechatSpeech.current(packet.text)
                    let named = self.wechatSpeech.permits(name:name,text:packet.text) &&
                        self.wechatRoute.canFinish(name,at:ProcessInfo.processInfo.systemUptime)
                    if here || named {
                        self.scheduleWeChat(nil,direct:.send(name,packet.text),currentDraft:here ? packet.id : nil)
                        return
                    }
                }
                do { try await Task.sleep(for:.milliseconds(90)) } catch { return }
            }
        }
    }

    private func scheduleWeChat(_ follow: WeChatFollowUpGrant?, direct: WeChatCommand? = nil, currentDraft: UUID? = nil) {
        guard wechatEnabled, streaming, leftApp, !localBusy, !checking else { return }
        if verifyingOutgoing {
            if let follow {
                wechatSpeech.finish(follow)
                display(SessionNote(.help,"正在核对微信消息，请先查看结果，勿重复发送。"))
            }
            return
        }
        let state = transition
        let session = generation
        let arrival = follow?.began ?? ProcessInfo.processInfo.systemUptime
        let revision = noteRevision
        followTask?.cancel()
        followTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for:.milliseconds(follow == nil ? 580 : 240))
                guard let self, self.generation == session, self.transition == state,
                      let model = self.frameModel, let geometry = self.screenGeometry else { return }
                defer { if let follow { self.wechatSpeech.finish(follow) } }
                for _ in 0..<15 where self.wechatBusy || self.actionInFlight {
                    try await Task.sleep(for:.milliseconds(80))
                }
                guard !Task.isCancelled, self.generation == session, self.transition == state else { return }
                guard !self.wechatBusy, !self.actionInFlight else {
                    if follow != nil { self.display(SessionNote(.help,"上一步仍在处理，未执行新口令。")) }
                    return
                }
                if let follow, !self.wechatSpeech.matches(follow) { return }
                _ = try await self.applyWeChat(direct,model:model,geometry:geometry,arrival:arrival,follow:follow,currentDraft:currentDraft)
            } catch {
                guard let self, !Task.isCancelled, self.generation == session, self.transition == state,
                      self.streaming, !self.checking, self.noteRevision == revision else { return }
                let message: String
                switch follow?.action {
                case .recall: message = "无法核对刚发出的消息或撤回菜单，已停止。"
                case .undo: message = "没有核对到本次未修改的草稿，已停止。"
                default: message = "没有核对到可发送的草稿或按钮，请查看微信。"
                }
                self.display(SessionNote(.help,message))
            }
        }
    }

    // A local follow-up is accepted only for a recent matching receipt. The
    // model can request navigation, but cannot mint a follow-up or receipt.
    private func applyWeChat(_ request: WeChatCommand?, model: ProbeModel,
                             geometry: GlideScreenGeometry, arrival:Double,
                             follow: WeChatFollowUpGrant? = nil, currentDraft:UUID? = nil) async throws -> CGPoint? {
        let blocked = GlideError("The WeChat checks did not complete.")
        guard wechatEnabled, !wechatBusy, !localBusy, !actionInFlight, replyKeyboard.available,
              let device, let events, let channel, let initial = model.latestFrame,
              valid(initial), leftApp, model.backgrounded, !touching, cursor.dragStart == nil,
              feedback.pending == nil, !checking, issue == nil, !quietInput,
              (request == nil) != (follow == nil) else { throw blocked }
        if let currentDraft {
            guard case let .send(name,body)? = request, follow == nil, draftContext?.id == currentDraft,
                  draftContext?.name == name, replyKeyboard.read()?.id == currentDraft,
                  wechatSpeech.current(body) else { throw blocked }
        } else if let request, !wechatRoute.admit(request,at:ProcessInfo.processInfo.systemUptime) { throw blocked }
        let activeID = generation
        let stateID = transition
        let input = model.inputRevision
        let barrier = events.messageBarrier
        wechatBusy = true
        actionInFlight = true
        defer {
            wechatBusy = false
            actionInFlight = false
            if generation == activeID, transition == stateID {
                if replyKeyboard.read()?.isDraft != true { replyKeyboard.clear() }
                if follow != nil || request?.isSend == true {
                    lastAction = Date()
                    inputSince = .infinity
                    shareAfter = lastAction
                    frameTime = .distantPast
                }
            }
        }

        @MainActor func eligible() -> Bool {
            !Task.isCancelled && wechatEnabled && generation == activeID && transition == stateID &&
            streaming && leftApp && model.backgrounded && !checking && !touching &&
            !quietInput && issue == nil && channel.readyState == .open && barrier.allows(arrival) &&
            model.inputReady && model.inputRevision == input && model.session?.id == device.id &&
            model.latestFrame.map(valid) == true && screenGeometry == geometry &&
            UserDefaults.standard.bool(forKey:WeChatRoute.preference)
        }
        @MainActor func permitted() -> Bool {
            if let follow { return wechatSpeech.matches(follow) }
            guard let request else { return false }
            if currentDraft != nil, case let .send(_,body) = request { return wechatSpeech.current(body) }
            return wechatSpeech.permitsRecipient(request.name)
        }
        let start = ContinuousClock.now
        while eligible() && !permitted() && ContinuousClock.now < start.advanced(by:.seconds(3)) {
            try await Task.sleep(for:.milliseconds(90))
        }
        guard eligible(), permitted() else { throw blocked }
        var previous = Date.distantPast
        @MainActor func read(after time:Date, until end:ContinuousClock.Instant, observing: Bool = false) async throws -> WeChatScreen {
            while ContinuousClock.now < end, eligible(), observing || permitted() {
                if let frame = model.latestFrame, valid(frame),
                   frame.metadata.receivedAt > max(previous.addingTimeInterval(0.10),time) {
                    previous = frame.metadata.receivedAt
                    if let screen = await WeChatVision.read(frame.image) {
                        guard eligible(), observing || permitted(),
                              GlideControlState.captureIsFresh(previous,now:Date()),
                              ContinuousClock.now < end else { throw blocked }
                        return screen
                    }
                }
                try await Task.sleep(for:.milliseconds(50))
            }
            throw blocked
        }
        @MainActor func stable(_ a:CGPoint, _ b:CGPoint) -> Bool {
            abs(a.x-b.x) < 0.013 && abs(a.y-b.y) < 0.011
        }
        @MainActor func tap(_ p:CGPoint) async throws {
            guard eligible(), GlideControlState.captureIsFresh(previous,now:Date()) else { throw blocked }
            try await device.command(geometry.command(for:.tap(x:p.x,y:p.y)))
        }

        var afterHandoff = max(lastAction,shareAfter)
        // A generic text field and centered title do not establish app identity.
        // Reassert the fixed WeChat launch target and require the SAME keyboard
        // and chat on fresh frames. Do not open anything for an unbound command.
        if currentDraft != nil || follow?.action == .send || follow?.action == .recall {
            if follow?.action == .recall {
                guard let follow, let sent = outgoing,
                      follow.allows(after:sent.time,now:ProcessInfo.processInfo.systemUptime,lifetime:75) else { throw blocked }
            } else {
                guard let packet = replyKeyboard.read(), packet.isDraft, draftContext?.id == packet.id else { throw blocked }
            }
            let (ok,path) = try await launcher.openApp(.installedApp("微信")) { eligible() && permitted() }
            guard ok, path == .paired, eligible(), permitted() else { throw blocked }
            afterHandoff = Date().addingTimeInterval(0.24)
        }
        let screen = try await read(after:afterHandoff,until:.now.advanced(by:.milliseconds(2400)))
        if let follow, follow.action == .recall {
            guard let sent = outgoing, replyKeyboard.read() == nil,
                  follow.allows(after:sent.time,now:ProcessInfo.processInfo.systemUptime,lifetime:75),
                  let bubble = screen.outgoing(name:sent.name,text:sent.text) else { throw blocked }
            let again = try await read(after:previous,until:.now.advanced(by:.seconds(2)))
            guard let hit = again.outgoing(name:sent.name,text:sent.text), stable(bubble,hit),
                  eligible(), permitted() else { throw blocked }
            outgoing = nil
            do {
                try await device.command(geometry.command(for:.touch(x:hit.x,y:hit.y,phase:.began)))
                try await Task.sleep(for:.milliseconds(650))
                guard eligible(), permitted() else { throw blocked }
                try await device.command(geometry.command(for:.touch(x:hit.x,y:hit.y,phase:.ended)))
            } catch {
                try? await device.command(.releaseAllInput)
                throw error
            }
            let held = Date()
            let end = ContinuousClock.now.advanced(by:.seconds(3))
            var menu: CGPoint?
            var tappedMenu = false
            while ContinuousClock.now < end {
                let image = try await read(after:held.addingTimeInterval(0.18),until:end)
                guard let point = image.recallMenu(name:sent.name,text:sent.text) else {
                    if menu != nil { throw blocked }
                    continue
                }
                guard let prior = menu else { menu = point; continue }
                guard stable(prior,point), permitted(), follow.allows(after:sent.time,now:ProcessInfo.processInfo.systemUptime,lifetime:75)
                    else { throw blocked }
                try await tap(point)
                tappedMenu = true
                break
            }
            guard tappedMenu else { throw blocked }
            var after = Date()
            let finish = ContinuousClock.now.advanced(by:.seconds(4))
            var confirm: CGPoint?
            var confirmed = false
            while ContinuousClock.now < finish {
                let image = try await read(after:after.addingTimeInterval(0.25),until:finish)
                if image.recalled(name:sent.name) {
                    display(SessionNote(.progress,"微信显示已撤回。"))
                    return nil
                }
                guard !confirmed, let point = image.recallConfirmation() else { confirm = nil; continue }
                guard let prior = confirm else { confirm = point; continue }
                guard stable(prior,point), permitted(), follow.allows(after:sent.time,now:ProcessInfo.processInfo.systemUptime,lifetime:75) else { throw blocked }
                try await tap(point)
                confirmed = true
                after = Date()
            }
            throw blocked
        }

        let now = ProcessInfo.processInfo.systemUptime
        let name: String
        let text: String
        let code: String
        if let follow {
            guard let packet = replyKeyboard.read(), packet.isDraft,
                  let activeCode = screen.keyboardCode, packet.code == nil || packet.code == activeCode,
                  let title = screen.composerName(code:activeCode),
                  screen.matchesOwnedDraft(name:title,text:packet.text,code:activeCode),
                  follow.allows(after:now-Date().timeIntervalSince(packet.created),now:now,lifetime:60) else { throw blocked }
            name = title
            text = packet.text
            code = activeCode
            if let context = draftContext {
                guard context.id == packet.id, context.code == code, context.name == name else { throw blocked }
            } else if follow.action != .undo { throw blocked }
            let check = try await read(after:previous,until:.now.advanced(by:.seconds(2)))
            guard check.matchesOwnedDraft(name:name,text:text,code:code),
                  replyKeyboard.read() == packet, eligible(), permitted() else { throw blocked }
            if follow.action == .undo {
                guard replyKeyboard.offer(text:text,code:code,purpose:.undo) else { throw blocked }
                draftContext = nil
                let issued = Date()
                let end = ContinuousClock.now.advanced(by:.milliseconds(2700))
                while ContinuousClock.now < end {
                    let current = try await read(after:issued.addingTimeInterval(0.28),until:end)
                    if let fresh = current.keyboardCode, fresh != code,
                       current.matchesComposer(name:name,text:nil,code:fresh) {
                        display(SessionNote(.progress,"草稿已清空。"))
                        return nil
                    }
                }
                throw blocked
            }
            guard follow.action == .send, WeChatCommand.safeMessage(name:name,text:text) else { throw blocked }
        } else if let request {
            name = request.name
            switch request {
            case .keyboard(_,let point):
                guard screen.keyboardCode == nil, eligible(), permitted() else { throw blocked }
                try await tap(point)
                return point
            case .find:
                guard let key = screen.keyboardCode, screen.matchesSearch(name:name,code:key),
                      eligible(), permitted(), replyKeyboard.offer(text:name,code:key,purpose:.search) else { throw blocked }
                outgoing = nil
                draftContext = nil
                let issued = Date()
                let end = ContinuousClock.now.advanced(by:.seconds(5))
                var candidate: CGPoint?
                while ContinuousClock.now < end {
                    let next = try await read(after:issued.addingTimeInterval(0.35),until:end)
                    guard let point = next.uniqueContact(name:name) else { candidate = nil; continue }
                    guard let first = candidate else { candidate = point; continue }
                    guard stable(first,point), eligible(), permitted() else { throw blocked }
                    replyKeyboard.clear()
                    try await tap(point)
                    guard eligible() else { throw blocked }
                    wechatRoute.picked()
                    return point
                }
                throw blocked
            case .send(_,let body):
                guard let key = screen.keyboardCode, eligible(), permitted(),
                      currentDraft != nil || wechatSpeech.permits(name:name,text:body) else { throw blocked }
                code = key
                text = body
                if currentDraft == nil && screen.matchesComposer(name:name,text:nil,code:key) {
                    replyKeyboard.clear()
                } else {
                    guard let packet = replyKeyboard.read(), let context = draftContext,
                          context.id == packet.id, context.name == name, context.code == code,
                          packet.matchesDraft(text:text,code:code),
                          screen.matchesOwnedDraft(name:name,text:text,code:code) else { throw blocked }
                }
            }
        } else { throw blocked }

        // The phone chooses exactly one delivery mechanism. Never press Return
        // after a tap, even if the network is slow or the chat does not change.
        guard eligible(), permitted() else { throw blocked }
        if let current = replyKeyboard.read(), current.purpose == .prepare, current.valid(at:Date()) {
            guard current.matchesDraft(text:text,code:code) else { throw blocked }
        } else {
            guard replyKeyboard.offer(text:text,code:code,purpose:.prepare) else { throw blocked }
        }
        guard let packet = replyKeyboard.read(), packet.purpose == .prepare else { throw blocked }
        draftContext = (packet.id,name,code)
        outgoing = nil
        let issued = Date()
        let end = ContinuousClock.now.advanced(by:.milliseconds(5650))
        var decision = WeChatSendDecision()
        var newText = screen.excludesEarlierCopy(text:text,code:code)
        while ContinuousClock.now < end {
            guard let next = try? await read(after:issued.addingTimeInterval(0.50),until:end) else { break }
            guard next.keyboardCode == code, replyKeyboard.read() == packet, packet.valid(at:Date()) else { break }
            let matches = next.matchesComposer(name:name,text:text,code:code)
            if matches && !next.excludesEarlierCopy(text:text,code:code) { newText = false }
            let state = decision.observe(matched:matches,
                                         green:next.sendButton(name:name,text:text,code:code),
                                         returnIsSend:next.returnIsSend)
            if case .stop = state { break }
            if case .wait = state { continue }
            guard eligible(), permitted(), replyKeyboard.read() == packet else { throw blocked }
            if let follow {
                guard follow.action == .send, wechatSpeech.matches(follow) else { throw blocked }
                wechatSpeech.finish(follow)
            } else {
                let granted = currentDraft == nil ? wechatSpeech.consume(name:name,text:text) : wechatSpeech.current(text,consume:true)
                guard granted else { throw blocked }
            }
            wechatRoute = WeChatRoute()
            draftContext = nil
            let attempted = Date()
            verifyingOutgoing = true
            defer { verifyingOutgoing = false }
            switch state {
            case .tap(let point):
                replyKeyboard.clear()
                try await tap(point)
            case .keyboard:
                guard eligible(), replyKeyboard.offer(text:text,code:code,purpose:.commit) else { throw blocked }
            default: throw blocked
            }
            let limit = ContinuousClock.now.advanced(by:.milliseconds(3550))
            var first: CGPoint?
            while ContinuousClock.now < limit {
                guard let frame = try? await read(after:attempted.addingTimeInterval(0.32),until:limit,observing:true) else { break }
                guard let bubble = frame.outgoing(name:name,text:text) else { first = nil; continue }
                if newText, let prior = first, stable(prior,bubble), eligible() {
                    let t = ProcessInfo.processInfo.systemUptime
                    outgoing = Outgoing(name:name,text:text,time:t)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for:.seconds(75))
                        if self?.outgoing?.time == t { self?.outgoing = nil }
                    }
                    display(SessionNote(.progress,"已看到对应消息，请以微信状态为准。"))
                    return nil
                }
                first = bubble
            }
            if eligible() { display(SessionNote(.help,"没有确认新消息，已停止，请查看微信，勿重复发送。")) }
            throw blocked
        }
        if eligible() {
            display(SessionNote(.help,"未按发送。请检查草稿和发送键，仍可说「撤销草稿」。"))
        }
        throw blocked
    }

    private func setScreenGeometry(_ geometry: GlideScreenGeometry) {
        screenGeometry = geometry
        let pixels = geometry.displayedPixels
        cursor = GlideCursor(width:720,height:2 * Int((360 * Double(pixels.height) / Double(pixels.width)).rounded()))
    }

    private func isFresh(_ frame: RemoteDisplayFrame) -> Bool {
        GlideControlState.captureIsFresh(frame.metadata.receivedAt,now:Date())
    }

    private func valid(_ frame: RemoteDisplayFrame) -> Bool {
        guard frameModel?.inputRevision == inputRevision,
              let geometry = frame.glideGeometry else { return false }
        return geometry == screenGeometry && isFresh(frame)
    }

    private func receive(_ bytes: Data, _ model: ProbeModel, arrival: Double) async throws {
        failure = .invalidEvent
        guard let event = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { return }
        if let progress = SessionNote.label(event) {
            if !checking, !localBusy, arrival >= max(acceptingNotesSince,remoteAfter) { display(progress,arrival:arrival) }
            return
        }
        switch event["type"] as? String {
        case "computer.safety.started": cancelShortcuts(); closeWeChatRoute(); cancelContact(); checking = true; return
        case "computer.safety.finished":
            guard event["outcome"] as? String != "blocked" else { failure = .safetyBlocked; throw GlideError("OpenAI blocked the action.") }
            checking = false; return
        case "error":
            diagnostics.serviceError(event,arrival:arrival)
            failure = .serviceError
            throw GlideError("The service returned an error. Check the last action before starting again.")
        case "session.closed":
            failure = .serviceEnded
            throw GlideError("SkyPhone ended the session.")
        case "computer.commands": diagnostics.batch()
        default: return
        }
        var results = [[String:Any]]()
        let updates = (event["updates"] as? [[String:Any]] ?? []).filter { $0["op"] as? String == "ready" }
        var batchReply: SessionNote?
        func flushReply() {
            guard let reply = batchReply else { return }
            batchReply = nil
            handleReply(reply,arrival:arrival)
        }
        defer { flushReply() }
        for (index,item) in updates.enumerated() {
            try Task.checkCancellation()
            guard let id = item["command_id"] as? String, !id.isEmpty,
                  let body = item["command"] as? [String:Any] else { throw GlideError("Invalid command.") }
            if let result = receipts[id] { results.append(result); continue }
            let kind = body["type"] as? String
            if kind != "computer.ink" { flushReply() }
            let began = ProcessInfo.processInfo.systemUptime
            let launch = QuickLaunch.parse(body)
            let wechat = WeChatCommand.parse(body,width:cursor.width,height:cursor.height)
            let actionKind: GlideReport.Kind
            if launch != nil { actionKind = .launch }
            else { actionKind = GlideCursor.requestsHome(body) ? .home : .init(command:kind) }
            // Text replies never enter the touch or keyboard decoder.
            if kind == "computer.ink" || kind == "computer.annotations.clear" {
                let reply = SessionNote.ink(body)
                let allowed = streaming && arrival >= acceptingNotesSince
                let handled = allowed && (reply != nil || kind == "computer.annotations.clear")
                if handled {
                    if let reply {
                        if reply.kind == .done {
                            // Suppress routine action confirmations; acknowledge silently.
                        } else {
                            if let prior = batchReply, prior.kind == .reply, reply.kind == .reply,
                               prior.inputCode == nil, reply.inputCode == nil,
                               !(reply.draft == true && prior.draft != true) {
                                batchReply = prior.appending(reply)
                            } else {
                                flushReply()
                                batchReply = reply
                            }
                            if !ReplyPipeline.nextInkCoalesces(in:updates,after:index,receipts:receipts,allowed:allowed) {
                                flushReply()
                            }
                        }
                    } else if ReplyPipeline.shouldClearNote(note) { display(nil) }
                }
                if !handled { diagnostics.record(.feedback,allowed ? .unsupported : .paused,since:began,arrival:arrival) }
                var result: [String:Any] = ["command_id":id,"status":handled ? "succeeded" : "failed",
                    "timestamp":Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)]
                if !handled { result["code"] = "execution_failed" }
                receipts[id] = result
                results.append(result)
                continue
            }
            if kind == "computer.confirm" {
                diagnostics.record(actionKind,.ended,since:began)
                failure = .confirmation
                throw GlideError("Stopped for a request requiring confirmation.") }
            if kind == "computer.hangup" {
                diagnostics.record(actionKind,.ended,since:began)
                stop("Voice assistant ended the call.", .hangup); return
            }
            var linkPath: GlideReport.LinkPath?
            var pickupMs: Int?
            var serviceMs: Int?
            var unconfirmed = false
            var scrollStep: GlideReport.Scroll?
            var screenDelay: TimeInterval?
            var tapPoint: CGPoint?
            var tapped = false
            var navigated = false
            var verticalScroll = false
            var issue: GlideReport.Result = .paused
            let before = inputs
            var transientRevision = noteRevision
            var receipt: [String:Any] = ["command_id":id,"status":"succeeded"]
            do {
                let current = transition
                guard streaming, !wechatBusy, !localBusy, arrival >= remoteAfter, leftApp == model.backgrounded,
                      launch != nil || GlideCursor.permitsCommand(body, outsideApp:leftApp) else { throw GlideError("Screen control paused.") }
                guard arrival >= inputSince, feedback.accepts(arrival:arrival,kind:kind) else {
                    issue = .oldView
                    throw GlideError("Waiting for a command based on the new screen.")
                }
                // The server can batch a tap and subsequent typing. Give the next
                // frame time to arrive instead of rejecting all but the first input.
                let until = ContinuousClock.now.advanced(by:.milliseconds(1200))
                try await frameGate.wait(until:until) {
                    frameTime <= max(lastAction,shareAfter) && transition == current
                }
                diagnostics.frameWait(since:began)
                issue = transition != current ? .screenChanged : (!model.inputReady ? .inputUnavailable : .frameTimeout)
                guard transition == current, streaming, !wechatBusy, !localBusy, arrival >= remoteAfter, leftApp == model.backgrounded,
                      frameTime > max(lastAction,shareAfter), let geometry = screenGeometry,
                      model.latestFrame.map(valid) == true else { throw GlideError("Screen changed.") }
                issue = actionKind == .unknown ? .unsupported : .invalidAction
                let verticalDrag = cursor.isVerticalDrag
                let reference = dragReference ?? publishedSample
                if let wechat {
                    issue = .deliveryFailed
                    guard updates.count == 1 else {
                        closeWeChatRoute()
                        throw GlideError("WeChat needs a single action.")
                    }
                    let outcome = try await applyWeChat(wechat,model:model,geometry:geometry,arrival:arrival)
                    if let point = outcome {
                        tapped = true
                        tapPoint = point
                    }
                    inputs += 1
                    lastAction = Date()
                    if !tapped {
                        inputSince = .infinity
                        shareAfter = lastAction
                        frameTime = .distantPast
                    }
                } else if kind == "computer.wait" || kind == "computer.sleep" {
                    let seconds = (body["duration"] ?? body["seconds"]) as? Double ?? ((body["ms"] as? Double ?? 250) / 1000)
                    try await Task.sleep(for:.seconds(min(2,max(0,seconds))))
                } else if kind == "computer.inspect" {
                    // Frames are sent continuously by the capture task.
                } else if let events = try cursor.contact(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, leftApp, model.backgrounded, let device, model.inputReady,
                          model.session?.id == device.id, model.latestFrame.map(valid) == true else {
                        throw GlideError("Touch unavailable.")
                    }
                    issue = .deliveryFailed
                    if !touching {
                        dragReference = reference
                        contactStart = began
                        lastMovement = 0
                    }
                    // Let vertical lists stop under the finger. Keep paging
                    // gestures quick and retain the longer icon drop hold.
                    let longPress = began-contactStart >= 0.5
                    if kind == "computer.release", lastMovement > 0, longPress || verticalDrag {
                        let remaining = (longPress ? 0.16 : 0.12) - (began-lastMovement)
                        if remaining > 0 { try await Task.sleep(for:.seconds(remaining)) }
                        guard transition == current, touching else { throw GlideError("Drag cancelled.") }
                    }
                    touching = true
                    resetTouchTimeout()
                    let motionStart = ContinuousClock.now
                    for (i,event) in events.enumerated() {
                        // Schedule against the start of this segment so transport
                        // delays do not compound with an extra delay at every point.
                        if i > 0 {
                            try await Task.sleep(until:motionStart.advanced(by:.milliseconds(i*22)),clock:.continuous)
                        }
                        try Task.checkCancellation()
                        guard transition == current, streaming, leftApp, model.backgrounded, model.inputReady,
                              model.session?.id == device.id, model.latestFrame.map(valid) == true else {
                            throw GlideError("Touch interrupted.")
                        }
                        try await device.command(geometry.command(for:event))
                    }
                    try Task.checkCancellation()
                    guard transition == current else { throw GlideError("Touch interrupted.") }
                    inputs += 1
                    if kind == "computer.move" { lastMovement = ProcessInfo.processInfo.systemUptime }
                    if kind == "computer.release" {
                        navigated = true
                        dragReference = nil
                        verticalScroll = verticalDrag
                        touching = false
                        contactTimeout?.cancel()
                        lastAction = Date()
                    }
                } else if let launch {
                    forgetWeChat()
                    replyKeyboard.clear()
                    wechatRoute = WeChatRoute()
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, !touching, cursor.dragStart == nil, model.inputReady,
                          let device, model.session?.id == device.id, model.latestFrame.map(valid) == true,
                          Date().timeIntervalSince(frameTime) < 1.5,
                          !failedLaunches.contains(launch) else { throw GlideError("Launch unavailable.") }
                    // An open callback acknowledges the handoff only. Require a fresh
                    // view before accepting another command, even across scene changes.
                    actionInFlight = true
                    defer { actionInFlight = false }
                    let sessionID = generation
                    let (opened,path) = try await launcher.openApp(launch) {
                        streaming && !checking && generation == sessionID && arrival >= remoteAfter && model.session?.id == device.id
                    }
                    linkPath = path
                    pickupMs = launcher.pickupMs
                    serviceMs = launcher.serviceMs
                    try Task.checkCancellation()
                    guard sessionID == generation, streaming, arrival >= remoteAfter else { throw GlideError("Session changed.") }
                    if wechatEnabled, opened, path == .paired,
                       launch == .installedApp("微信") || launch == .installedApp("wechat") {
                        wechatRoute.opened(at:ProcessInfo.processInfo.systemUptime)
                    }
                    if path.blocksRepeat { failedLaunches.insert(launch) }
                    issue = .deliveryFailed
                    guard opened || path.needsVerification else { throw GlideError("Use visual navigation.") }
                    // A timed-out request may still have foregrounded the app.
                    // Keep the navigation fence until a post-launch image is sent.
                    if opened { inputs += 1 }
                    else {
                        unconfirmed = true
                        failedInputs += 1
                        receipt["status"] = "failed"
                        receipt["code"] = "execution_failed"
                    }
                    navigated = true
                    lastAction = Date()
                    shareAfter = lastAction
                    frameTime = .distantPast
                } else if GlideCursor.requestsHome(body) {
                    closeWeChatRoute()
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, let device, model.session?.id == device.id, model.inputReady,
                          frameTime > lastAction,
                          Date().timeIntervalSince(frameTime) < 1.5, model.latestFrame.map(valid) == true
                    else { throw GlideError("Home unavailable.") }
                    issue = .deliveryFailed
                    actionInFlight = true
                    defer { actionInFlight = false }
                    try await device.command(.buttonTap(.home))
                    try Task.checkCancellation()
                    inputs += 1
                    lastAction = Date()
                    navigated = true
                    shareAfter = lastAction
                    frameTime = .distantPast
                    cursor = GlideCursor(width:cursor.width,height:cursor.height)
                } else if let action = try cursor.decode(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, let device, frameTime > lastAction,
                          GlideControlState.captureIsFresh(frameTime,now:Date()) else { throw GlideError("Input unavailable.") }
                    if case let .tap(x,y) = action { tapped = true; tapPoint = CGPoint(x:x,y:y) }
                    issue = .deliveryFailed
                    if case let .swipe(x,y,endX,endY,_) = action {
                        navigated = true
                        if kind == "computer.scroll" {
                            let distance = abs(endY-y)
                            if abs(endX-x) > distance { scrollStep = .horizontal }
                            else if distance < 0.15 { scrollStep = endY < y ? .fineDown : .fineUp }
                            else if distance < 0.4 { scrollStep = endY < y ? .normalDown : .normalUp }
                            else { scrollStep = endY < y ? .largeDown : .largeUp }
                        }
                        verticalScroll = kind != "computer.hotkey" && abs(endY-y) > abs(endX-x)
                    }
                    // Keep partial gestures and text out of the next actionable view.
                    actionInFlight = true
                    defer { actionInFlight = false }
                    try await PhoneInputDelivery.deliver(action,settleVertical:kind != "computer.hotkey",acknowledgesKeyRelease:true,contextIsValid:{
                        self.transition == current && self.streaming && self.leftApp && model.backgrounded && model.inputReady &&
                        // Publication is frozen until delivery completes. Validate the
                        // latest capture, including orientation and input revision.
                        model.session?.id == device.id && model.latestFrame.map(self.valid) == true
                    },send:{ event in
                        let command = try geometry.command(for:event)
                        if case .character = event {
                            try await KeyRelease.send { try await device.command(command) }
                        } else {
                            try await device.command(command)
                        }
                    })
                    try Task.checkCancellation()
                    inputs += 1; lastAction = Date()
                }
                try Task.checkCancellation()
                guard arrival >= remoteAfter else { throw GlideError("Interrupted input.") }
                if (navigated || tapped) && streaming {
                    if note == nil {
                        display(SessionNote(.progress,skyMessage(verticalScroll ? "Scrolling…" : "Checking the screen…")))
                        transientRevision = noteRevision
                    }
                    let sentAt = lastAction
                    confirmedAction = nil
                    let handoff = launch != nil || GlideCursor.requestsHome(body)
                    let motion: ScreenConfirmation.Kind = verticalScroll || scrollStep != nil ? .scroll : .navigation
                    confirmation = ScreenConfirmation(before:reference,kind:tapped ? .tap : (handoff ? .launch : motion),
                                                      tapTarget:tapPoint)
                    feedback.began(at:lastAction,tap:tapped,target:tapPoint)
                    if navigated { cursor = GlideCursor(width:cursor.width,height:cursor.height) }
                    // Wait for a post-input image before acknowledging a tap or lift. If
                    // capture stalls, retain the guard against stale input.
                    let timeout = ContinuousClock.now.advanced(by:.milliseconds(2600))
                    try await frameGate.wait(until:timeout) {
                        feedback.pending != nil && streaming
                    }
                    // Slow captures may not have produced a comparable pair yet.
                    // Allow one bounded recovery for any input, waking on publication.
                    if feedback.pending == sentAt, streaming, confirmation?.needsRecovery == true {
                        try await frameGate.wait(until:timeout.advanced(by:.milliseconds(2600))) {
                            feedback.pending == sentAt && streaming
                        }
                    }
                    if feedback.pending != nil && streaming {
                        let unchanged = confirmation?.unchanged == true
                        if !unchanged { diagnostics.navigationTimeout() }
                        // Do not certify a no-op or replay it. Require a new observation
                        // before accepting any further input, including queued commands.
                        confirmation = nil
                        feedback.published(at:ProcessInfo.processInfo.systemUptime)
                        inputSince = .infinity
                        shareAfter = Date()
                        frameTime = .distantPast
                        issue = unchanged ? .noVisibleChange : .frameTimeout
                        throw GlideError("No visible response to input.")
                    }
                    guard confirmedAction == sentAt, streaming else {
                        issue = .screenChanged
                        throw GlideError("Observation interrupted.")
                    }
                    // Delivery alone does not prove the previous problem cleared.
                    lastHelp = nil
                    recovery = ScreenRecovery()
                    screenDelay = Date().timeIntervalSince(sentAt)
                }
                let outcome: GlideReport.Result = unconfirmed ? .deliveryFailed : (inputs > before ? .accepted : .processed)
                // A later server reply or alert always wins, even if it has the same text.
                if streaming, noteRevision == transientRevision,
                   (note?.kind == .progress && (navigated || tapped)) ||
                   (note?.kind == .help && outcome == .accepted) { display(nil) }
                diagnostics.record(actionKind,outcome,since:began,arrival:arrival,scroll:scrollStep,
                                   link:linkPath,pickupMs:pickupMs,serviceMs:serviceMs)
                if let screenDelay {
                    if tapped { diagnostics.tapFrame(delay:screenDelay) }
                    else { diagnostics.navigationFrame(delay:screenDelay) }
                }
                if outcome == .accepted && !recordedFirstPhoneAction {
                    recordedFirstPhoneAction = true
                    SkyPhoneAnalytics.trackSessionMilestone(.firstPhoneAction,elapsed:ProcessInfo.processInfo.systemUptime-origin)
                }
            } catch {
                try Task.checkCancellation()
                cancelContact()
                if let delivery = error as? PhoneInputDelivery.Failure {
                    switch delivery {
                    case .contextChanged: issue = .contextChanged
                    case .invalidAction: issue = .invalidAction
                    }
                }
                diagnostics.record(actionKind,issue,since:began,arrival:arrival,scroll:scrollStep,link:linkPath,pickupMs:pickupMs,serviceMs:serviceMs)
                if arrival < remoteAfter || localBusy {
                    // A superseded response cannot erase new input or request help.
                    issue = .oldView
                } else if let wechat, !wechatBusy {
                    if wechat.isSend, replyKeyboard.read()?.isDraft == true {
                        wechatRoute = WeChatRoute()
                    } else if !wechat.isSend { closeWeChatRoute() }
                    if streaming && arrival >= acceptingNotesSince && !checking && noteRevision == transientRevision {
                        let notice: String
                        switch wechat {
                        case .find: notice = "未能核对口令或唯一联系人，已停止。"
                        case .keyboard: notice = "无法确认键盘切换，已停止。"
                        case .send: notice = "未确认发送结果，请先查看微信，避免重复。"
                        }
                        display(SessionNote(.help,notice))
                    }
                } else if streaming && arrival >= acceptingNotesSince && !checking && !wechatBusy {
                    switch issue {
                    case .unsupported,
                         .invalidAction where actionKind != .click:
                        if launch == nil { display(SessionNote(.help,skyMessage("I can’t perform that action on this iPhone."))) }
                    case .invalidAction, .inputUnavailable, .frameTimeout, .screenChanged, .noVisibleChange,
                         .deliveryFailed where launch == nil:
                        if noteRevision == transientRevision, note?.kind == .progress { display(nil) }
                        if recovery.missed(at:ProcessInfo.processInfo.systemUptime) {
                            display(SessionNote(.help,skyMessage("Check the last action on your phone before continuing.")))
                        }
                    default: break
                    }
                }
                // Keep stale commands blocked. Use the previously accepted
                // failure receipt without replaying input on a changed screen.
                if issue != .oldView { failedInputs += 1 }
                receipt["status"] = "failed"
                receipt["code"] = "execution_failed"
            }
            receipt["timestamp"] = Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)
            receipts[id] = receipt; results.append(receipt)
        }
        if !results.isEmpty {
            failure = .replyFailed
            let replyID = UUID().uuidString
            let reply: [String:Any] = ["type":"computer.command.results","event_id":replyID,"results":results,"held_modifiers":[String]()]
            let buffer = RTCDataBuffer(data:try JSONSerialization.data(withJSONObject:reply),isBinary:false)
            let sent = ProcessInfo.processInfo.systemUptime
            guard channel?.sendData(buffer) == true else { throw GlideError("Could not acknowledge command.") }
            diagnostics.sentReply(id:replyID,at:sent)

        }
    }
}
