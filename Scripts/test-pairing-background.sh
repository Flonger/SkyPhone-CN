#!/bin/bash
# Exercise the actual pairing lifecycle with deterministic substitutes for iOS scheduling.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/Scheduler.swift" <<'SWIFT'
import Foundation
@MainActor final class UIApplication {
    static let shared = UIApplication()
    enum State { case active, inactive, background }
    var applicationState = State.active
}
class BGTask {
    var completions: [Bool] = []
    func setTaskCompleted(success: Bool) { completions.append(success) }
}
class BGContinuedProcessingTask: BGTask {
    var expirationHandler: (() -> Void)?
    let progress = Progress(totalUnitCount: 0)
    func updateTitle(_ title: String, subtitle: String) {}
}
final class BGContinuedProcessingTaskRequest {
    enum Strategy { case fail, queue }
    let identifier, title, subtitle: String
    init(identifier:String, title:String, subtitle:String) { self.identifier=identifier; self.title=title; self.subtitle=subtitle }
    var strategy = Strategy.queue
}
@MainActor final class BGTaskScheduler {
    static let shared = BGTaskScheduler()
    var callbacks: [(BGTask) -> Void] = []
    var refuse = false
    var reject = false
    var cancelled: [String] = []
    func register(forTaskWithIdentifier: String, using: DispatchQueue, launchHandler: @escaping (BGTask) -> Void) -> Bool {
        guard !refuse else { return false }
        callbacks.append(launchHandler)
        return true
    }
    func submitTaskRequest(_ request: BGContinuedProcessingTaskRequest) async throws {
        precondition(request.strategy == .fail)
        if reject { throw CancellationError() }
    }
    func cancel(taskRequestWithIdentifier id: String) { cancelled.append(id) }
}
@main struct LifecycleCheck {
    @MainActor static func main() async throws {
        let scheduler = BGTaskScheduler.shared
        let work = PairingBackgroundWork()
        var grants=0, expirations=0
        var outcomes: [String] = []
        let journey = SetupJourney { signal,_,_,_ in
            if let outcome=signal.reason { outcomes.append(outcome) }
        }
        journey.start(returning:false)
        func arm() {
            work.start(journey:journey, granted:{grants += 1}, expired:{expirations += 1})
        }
        func begin() {
            arm()
            work.prepareForSettings()
        }
        arm()
        work.update(.codeShown)
        precondition(scheduler.callbacks.isEmpty)
        work.finish(success:false)
        work.prepareForSettings()
        precondition(scheduler.callbacks.isEmpty)
        UIApplication.shared.applicationState = .inactive
        scheduler.refuse = true
        begin()
        precondition(!work.running && outcomes == ["fallback"])
        scheduler.refuse = false
        scheduler.reject = true
        begin()
        for _ in 0..<100 where outcomes.count < 2 { await Task.yield() }
        precondition(outcomes.last == "fallback" && outcomes.count == 2)
        scheduler.reject = false
        begin()
        let old = scheduler.callbacks.last!
        arm()
        work.update(.codeShown)
        let beforeHandoff = scheduler.callbacks.count
        work.prepareForSettings()
        precondition(scheduler.callbacks.count == beforeHandoff + 1)
        let stale=BGContinuedProcessingTask()
        old(stale)
        precondition(!work.running && stale.completions == [false] && grants == 0)
        let registrations = scheduler.callbacks.count
        work.prepareForSettings()
        precondition(scheduler.callbacks.count == registrations)
        let active=BGContinuedProcessingTask()
        scheduler.callbacks.last!(active)
        precondition(work.running && active.progress.completedUnitCount == 2 && grants == 1)
        let lateExpiration=active.expirationHandler!
        work.update(.peerConnected)
        work.update(.saving)
        work.update(.saved)
        precondition(active.progress.completedUnitCount == 5)
        work.finish(success:true)
        work.finish(success:false)
        precondition(active.completions == [true] && !work.running)
        begin()
        let final=BGContinuedProcessingTask()
        scheduler.callbacks.last!(final)
        lateExpiration()
        await Task.yield()
        precondition(work.running && expirations == 0)
        final.expirationHandler?()
        for _ in 0..<100 where work.running { await Task.yield() }
        precondition(!work.running && expirations == 1 && final.completions == [false])
        precondition(outcomes.suffix(3) == ["granted","granted","expired"])
        UIApplication.shared.applicationState = .background
        begin()
        precondition(outcomes.last == "fallback")
        print("Pairing scheduler fallback, stale callbacks, progress and cleanup passed")
    }
}
SWIFT
sed -e '/^.*import BackgroundTasks/d' -e '/^import UIKit/d' -e '/^import PhoneProbeCore/d' \
    -e 's/let bundle = Bundle.main.bundleIdentifier/let bundle = Optional("test.skyphone")/' \
    Examples/CellUseDemo/PairingBackgroundWork.swift > "$tmp/Work.swift"
swiftc -swift-version 6 "$tmp/"*.swift Runtime/Sources/PhoneProbeCore/PairingAttempt.swift \
    Examples/CellUseDemo/SetupJourney.swift -o "$tmp/run"
"$tmp/run"
