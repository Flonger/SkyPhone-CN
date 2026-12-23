@preconcurrency import BackgroundTasks
import Foundation
import PhoneProbeCore
import UIKit

/// One finite, foreground-initiated pairing operation. Never queue a stale code.
@MainActor
final class PairingBackgroundWork {
    private var pendingHandoff: (() -> Void)?
    private var identifier: String?
    private var task: BGContinuedProcessingTask?
    private var phase: PairingAttempt.Phase = .starting
    var running: Bool { task != nil }

    func start(journey: SetupJourney?, granted: @escaping @MainActor () -> Void,
               expired: @escaping @MainActor () -> Void) {
        finish(success: false)
        phase = .starting
        // Reading the code can take longer than the grant. Request once when
        // leaving the foreground, while this user-initiated pairing is in flight.
        pendingHandoff = { [weak self] in
            self?.submit(journey: journey, granted: granted, expired: expired)
        }
    }

    func prepareForSettings() {
        let request = pendingHandoff
        pendingHandoff = nil
        request?()
    }

    private func submit(journey: SetupJourney?, granted: @escaping @MainActor () -> Void,
                        expired: @escaping @MainActor () -> Void) {
        guard UIApplication.shared.applicationState != .background,
              let bundle = Bundle.main.bundleIdentifier else {
            journey?.record(.execution(.fallback))
            return
        }
        let id = bundle + ".probe." + UUID().uuidString
        identifier = id
        let scheduler = BGTaskScheduler.shared
        guard scheduler.register(forTaskWithIdentifier: id, using: .main, launchHandler: { [weak self] received in
            MainActor.assumeIsolated {
                guard let self, self.identifier == id, self.task == nil,
                      let work = received as? BGContinuedProcessingTask else {
                    received.setTaskCompleted(success: false)
                    return
                }
                self.task = work
                work.expirationHandler = { [weak self] in
                    Task { @MainActor in
                        guard let self, self.identifier == id else { return }
                        journey?.record(.execution(.expired))
                        self.finish(success: false)
                        expired()
                    }
                }
                work.progress.totalUnitCount = 5
                self.update(self.phase)
                granted()
                journey?.record(.execution(.granted))
            }
        }) else {
            identifier = nil
            journey?.record(.execution(.fallback))
            return
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Pairing with SkyPhone",
                                                        subtitle: "Starting pairing")
        request.strategy = .fail
        Task { [weak self] in
            guard self?.identifier == id else { return }
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
                if self?.identifier != id { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
            } catch {
                guard let self, self.identifier == id, self.task == nil else { return }
                self.identifier = nil
                journey?.record(.execution(.fallback))
            }
        }
    }

    func update(_ next: PairingAttempt.Phase) {
        phase = next
        guard let task else { return }
        let status: (Int64, String) = switch next {
        case .starting: (1, "Starting pairing")
        case .codeShown: (2, "Open Developer Mode in Settings")
        case .peerConnected: (3, "Complete pairing in Settings")
        case .saving: (4, "Saving pairing")
        case .saved, .ready: (5, "Pairing saved")
        }
        task.updateTitle("Pairing with SkyPhone", subtitle: status.1)
        task.progress.completedUnitCount = status.0
    }

    func finish(success: Bool) {
        pendingHandoff = nil
        guard let id = identifier else { return }
        identifier = nil
        if let work = task {
            task = nil
            work.expirationHandler = nil
            work.setTaskCompleted(success: success)
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
        }
    }
}
