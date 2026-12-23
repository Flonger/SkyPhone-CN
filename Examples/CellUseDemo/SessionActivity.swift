// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
@preconcurrency import ActivityKit
import Foundation

@MainActor final class SessionActivity {
    private var current: Activity<SkydiveAttributes>?
    private var state = SkydiveAttributes.ContentState()
    private var dispatch = IslandDispatchState()
    private var sessionActive = false
    private var dismissed = false
    private var stateObserver: Task<Void, Never>?
    private var startRetry: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var captionTask: Task<Void,Never>?
    private var captionRevision: UInt64 = 0
    private var lastCaptionAt = -Double.infinity
    private var postingCaption = false

    static func clearPreviousSessions() {
        for activity in Activity<SkydiveAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    static func alertTitle(for kind: SessionNote.Kind) -> String {
        switch kind {
        case .reply: return "SkyPhone"
        case .done: return skyMessage("SkyPhone · Done")
        case .help: return skyMessage("SkyPhone needs help")
        case .progress: return "SkyPhone"
        }
    }

    private static func alertConfiguration(for note: SessionNote) -> AlertConfiguration {
        let title = alertTitle(for: note.kind)
        // The alert may also be shown outside our SwiftUI view, e.g. on a
        // paired Watch. Keep the actual preview in the privacy-sensitive view.
        let body = skyText("Open SkyPhone to read the update.", "打开 SkyPhone 查看消息。")
        return AlertConfiguration(title: "\(title)", body: "\(body)", sound: .default)
    }

    private static func display(_ input: SkydiveAttributes.ContentState) -> SkydiveAttributes.ContentState {
        var output = input
        // Keep full messages and drafts inside the app. A higher-priority
        // issue also removes the preview from the widget's serialized state.
        if let note = input.feedbackNote {
            output.phase = input.issue == nil ? .feedback(note.preview) : .sharing
        }
        if input.visibleCaption(isStale:false) == nil {
            output.caption = nil
            output.captionIsProgress = nil
            output.captionExpiresAt = nil
        }
        guard skyChinese else { return output }
        output.chinese = true
        if let issue = input.issue {
            output.displayTitle = skyMessage(issue.title)
            output.displayHint = skyMessage(issue.hint)
        } else {
            switch input.phase {
            case .ready: output.displayTitle = "正在连接"
            case .sharing: output.displayTitle = "正在聆听"
            case .paused: output.displayTitle = "已暂停共享"
            case .feedback(let note):
                switch note.kind {
                case .reply: output.displayTitle = "回复"
                case .done: output.displayTitle = "已完成"
                case .progress: output.displayTitle = "正在处理"
                case .help: output.displayTitle = "需要你协助"
                }
            }
        }
        return output
    }

    private static func relevanceScore(for state: SkydiveAttributes.ContentState) -> Double {
        if state.issue != nil || state.feedbackNote?.needsAlert == true { return 100 }
        return state.sharingActive ? 60 : 20
    }

    private static func isLive(_ activity: Activity<SkydiveAttributes>?) -> Bool {
        guard let activity else { return false }
        return activity.activityState == .active || activity.activityState == .stale
    }

    func setBackgrounded(_ value: Bool) {
        dispatch.setBackgrounded(value)
        if !value && sessionActive {
            ensureActive()
        }
    }

    func start() {
        sessionActive = true
        dismissed = false
        startRetry?.cancel()
        startRetry = nil
        if Self.isLive(current) { return }
        detachDeadActivity()
        state = .init()
        dispatch.clearAlertState()
        if !requestActivity() {
            scheduleStartRetry()
        }
    }

    func ensureActive() {
        guard sessionActive, !dismissed, !dispatch.isBackgrounded else { return }
        if Self.isLive(current) { return }
        if current?.activityState == .dismissed { dismissed = true }
        detachDeadActivity()
        requestActivity()
    }

    @discardableResult
    private func requestActivity() -> Bool {
        guard sessionActive, !dismissed, !dispatch.isBackgrounded,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        // End any lingering activities from a previous session before requesting a fresh one.
        let stale = Activity<SkydiveAttributes>.activities
        for old in stale {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        let content = ActivityContent(
            state: Self.display(state),
            staleDate: state.captionExpiresAt,
            relevanceScore: Self.relevanceScore(for: state)
        )
        guard let created = try? Activity.request(
            attributes: SkydiveAttributes(),
            content: content,
            pushType: nil
        ) else { return false }
        current = created
        observeState(of: created)
        return true
    }

    private func observeState(of activity: Activity<SkydiveAttributes>) {
        stateObserver?.cancel()
        stateObserver = Task { [weak self] in
            for await activityState in activity.activityStateUpdates {
                guard !Task.isCancelled, let self, self.current === activity else { return }
                if activityState == .dismissed || activityState == .ended {
                    if activityState == .dismissed { self.dismissed = true }
                    self.detachDeadActivity()
                    return
                }
            }
        }
    }

    private func detachDeadActivity() {
        clearCaption()
        postingCaption = false
        lastCaptionAt = -Double.infinity
        stateObserver?.cancel()
        stateObserver = nil
        current = nil
        pending?.cancel()
        pending = nil
        dispatch.resetSession()
    }

    private func scheduleStartRetry() {
        startRetry?.cancel()
        startRetry = Task { [weak self] in
            for delayMs in [150, 500] {
                do { try await Task.sleep(for: .milliseconds(delayMs), clock: .continuous) } catch { return }
                guard !Task.isCancelled, let self, self.sessionActive, !Self.isLive(self.current) else { return }
                if self.requestActivity() {
                    return
                }
            }
        }
    }

    // Revalidate the local allow-list at the ActivityKit boundary. Never put
    // raw speech in a SessionNote, alert, log, inbox or persistent preference.
    private var progressRequested = false
    private func acceptsPreview(progress:Bool) -> Bool {
        sessionActive && Self.isLive(current) && state.phase == .sharing &&
        state.issue == nil && !state.hasUnreadUpdate && !state.showsLinkWarning &&
        !dispatch.isReplyProtected(now:ProcessInfo.processInfo.systemUptime,feedback:state.feedbackNote) &&
        (progress || UserDefaults.standard.bool(forKey:"skyphone.islandTranscript.v1"))
    }

    @discardableResult
    private func clearCaption() -> Bool {
        captionRevision &+= 1
        captionTask?.cancel()
        captionTask = nil
        progressRequested = false
        state.captionIsProgress = nil
        let visible = state.caption != nil
        state.caption = nil
        state.captionExpiresAt = nil
        return visible
    }

    func setCaption(_ text:String?) {
        guard !progressRequested else { return }
        guard let text, text.utf8.count <= 64, SkySpeechPreview.summary(text) == text else {
            removePreview()
            return
        }
        schedulePreview(text,progress:false)
    }

    // Only built-in action status strings, never a model reply or transcription.
    func setProgress(_ text:String?) {
        guard let text, !text.isEmpty, text.count <= 60, text.utf8.count <= 180,
              !text.contains(where:{ $0.isNewline }) else {
            if progressRequested { removePreview() }
            return
        }
        schedulePreview(text,progress:true)
    }

    private func removePreview() {
        if clearCaption() { publish() }
    }

    private func schedulePreview(_ text:String, progress:Bool) {
        guard acceptsPreview(progress:progress) else { removePreview(); return }
        progressRequested = progress
        captionTask?.cancel()
        captionRevision &+= 1
        let revision = captionRevision
        let now = ProcessInfo.processInfo.systemUptime
        let wait = max(0,lastCaptionAt + (progress ? 0.24 : 0.55) - now)
        let expiry = Date().addingTimeInterval(progress ? 3 : 2)
        captionTask = Task { [weak self] in
            if wait > 0 {
                do { try await Task.sleep(for:.seconds(wait)) } catch { return }
            }
            guard let self, !Task.isCancelled, self.captionRevision == revision else { return }
            guard self.acceptsPreview(progress:progress), expiry > Date() else { self.removePreview(); return }
            self.state.captionIsProgress = progress ? true : nil
            self.state.caption = text
            self.state.captionExpiresAt = expiry
            self.lastCaptionAt = ProcessInfo.processInfo.systemUptime
            self.publish()
            // Also pass this deadline to ActivityKit, so a suspended app cannot
            // leave a stale phrase in the lock-screen or island presentation.
            do { try await Task.sleep(for:.seconds(max(0,expiry.timeIntervalSinceNow))) } catch { return }
            guard !Task.isCancelled, self.captionRevision == revision else { return }
            self.removePreview()
        }
    }

    func setLinkWarning(_ warning:Bool) {
        // Transport can report a stall before the first microphone packet.
        // Keep it through the ready → sharing transition until recovery.
        let show = warning && sessionActive && state.phase != .paused
        guard (state.linkWarning == true) != show else { return }
        if show { clearCaption() }
        state.linkWarning = show ? true : nil
        publish()
    }

    func setMissedUpdate(_ missed: Bool) {
        guard state.hasUnreadUpdate != missed else { return }
        if missed { clearCaption() }
        state.hasUnreadUpdate = missed
        publish()
    }

    func update(_ phase: SkydiveAttributes.Phase) {
        guard phase != state.phase else { return }
        let wasAlert = state.feedbackNote?.needsAlert == true
        if phase != .sharing { clearCaption() }
        state.phase = phase
        if !phase.sharingActive {
            state.linkWarning = nil
            dispatch.clearAlertState()
            state.issue = nil
        } else if wasAlert {
            dispatch.clearAlertState()
        }
        publish()
    }

    func setIssue(_ issue: ControlIssue?) {
        guard state.issue != issue else { return }
        if issue != nil { clearCaption() }
        state.issue = issue
        guard Self.isLive(current) else { return }
        publish()
    }

    // Preempt any in-flight progress update so the reply alert hits
    // ActivityKit immediately with top relevance and no clobbering follow-up.
    func requestReply(_ note: SessionNote) -> Bool {
        guard sessionActive, state.phase != .paused, note.needsAlert else { return false }
        // Keep the latest bounded preview even when ActivityKit isn't available
        // in the background. A later foreground request can pick it up.
        clearCaption()
        let preview = note.preview
        state.phase = .feedback(preview)
        if !Self.isLive(current) {
            ensureActive()
        }
        guard let current, Self.isLive(current) else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        let plan = dispatch.enqueueReply(preview, now: now)
        // An already submitted caption cannot be cancelled inside ActivityKit.
        // Serialize just that update before the alert, never the speech timer.
        let predecessor = postingCaption ? pending : nil
        if plan.preemptNonAlert {
            pending?.cancel()
            pending = nil
        }
        if plan.startLoop {
            startPublishLoop(for: current, generation: plan.generation, urgent: true, after:predecessor)
        }
        return true
    }

    private func publish() {
        guard let current, Self.isLive(current) else { return }
        let plan = dispatch.scheduleNonAlert()
        guard plan.startLoop else { return }
        startPublishLoop(for: current, generation: plan.generation,
                         urgent: state.issue != nil || state.feedbackNote?.needsAlert == true)
    }

    private func startPublishLoop(
        for current: Activity<SkydiveAttributes>,
        generation: UInt64,
        urgent: Bool,
        after predecessor: Task<Void,Never>? = nil
    ) {
        let priority: TaskPriority = urgent ? .userInitiated : .medium
        pending = Task(priority: priority) { [weak self] in
            await predecessor?.value
            guard let self else { return }
            while !Task.isCancelled, self.current === current, self.dispatch.generation == generation {
                // An issue, pause or newer reply may have superseded a queued
                // alert before this task ran. Never restore an old phase here.
                let sent = self.state
                let alert: AlertConfiguration?
                if let nextReply = self.dispatch.takeNextReply(),
                   nextReply == sent.feedbackNote, sent.issue == nil, self.dispatch.isBackgrounded {
                    alert = Self.alertConfiguration(for: nextReply)
                } else {
                    alert = nil
                }
                self.postingCaption = sent.caption != nil
                await current.update(
                    ActivityContent(state: Self.display(sent), staleDate: sent.captionExpiresAt,
                                    relevanceScore: Self.relevanceScore(for: sent)),
                    alertConfiguration: alert
                )
                guard !Task.isCancelled, self.current === current, self.dispatch.generation == generation else { return }
                self.postingCaption = false
                if alert != nil {
                    self.dispatch.didFinishAlert(now: ProcessInfo.processInfo.systemUptime)
                }
                if self.dispatch.pendingReply == nil {
                    if self.state == sent { break }
                }
            }
            if self.current === current, self.dispatch.generation == generation {
                self.dispatch.finishLoop(generation: generation)
                self.pending = nil
            }
        }
    }

    func end(issue: ControlIssue? = nil) {
        sessionActive = false
        clearCaption()
        state.linkWarning = nil
        postingCaption = false
        startRetry?.cancel()
        startRetry = nil
        stateObserver?.cancel()
        stateObserver = nil
        let wasAlert = dispatch.pendingIsAlert
        dispatch.resetSession()
        guard let current else {
            pending?.cancel()
            pending = nil
            return
        }
        self.current = nil
        let previous = pending
        pending = nil
        if !wasAlert { previous?.cancel() }
        Task {
            await previous?.value
            if let issue {
                var finalState = SkydiveAttributes.ContentState(phase: .paused)
                finalState.issue = issue
                await current.end(
                    ActivityContent(state: Self.display(finalState), staleDate: nil, relevanceScore: 80),
                    dismissalPolicy: .after(Date().addingTimeInterval(15))
                )
            } else {
                await current.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
