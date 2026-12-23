#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation

var events: [String] = []
var attempts: [Int] = []
var steps: [String] = []
var reasons: [String] = []
@MainActor func makeJourney() -> SetupJourney {
    SetupJourney { signal, step, attempt, elapsed in
        events.append(signal.name)
        attempts.append(attempt)
        steps.append(step.rawValue)
        if let reason = signal.reason { reasons.append(reason) }
        precondition(elapsed >= 0)
    }
}

let reconnect = makeJourney()
reconnect.start(returning:true)
reconnect.record(.step(.ready))
reconnect.record(.exited)
precondition(events.isEmpty)

precondition(SetupJourney.ConnectionSource.saved.discoveryFailure == .savedPairingNotFound)
precondition(SetupJourney.ConnectionSource.newPairing.discoveryFailure == .newPairingNotFound)
precondition(SetupJourney.ConnectionSource.preparation.discoveryFailure == .discoveryStalled)
let flow = makeJourney()
flow.start(returning:false)
flow.start(returning:false)
flow.record(.step(.vpn))
flow.record(.step(.connected))
flow.record(.step(.mode))
flow.record(.recovery(.discoveryRetry))
flow.record(.recovery(.macHelp))
flow.record(.step(.continued))
flow.record(.step(.pair))
flow.record(.step(.pairing))
flow.record(.blocked(.codeTimeout))
flow.record(.recovery(.pairAgain))
flow.record(.step(.pairing))
flow.record(.step(.code))
flow.record(.background)
flow.record(.background)
flow.record(.step(.peer))
flow.record(.step(.saved))
flow.record(.step(.finding))
flow.record(.resumed)
flow.record(.resumed)
flow.record(.step(.ready))
flow.record(.step(.ready))
flow.record(.exited)
precondition(events == [
    "Phone Setup Started", "VPN Connection Started", "VPN Connected", "Developer Mode Discovery Started",
    "Setup Recovery", "Setup Recovery", "Developer Mode Continue Tapped", "Pairing Screen Viewed",
    "Pairing Started", "Setup Blocked", "Setup Recovery", "Pairing Started", "Pairing Code Issued",
    "Setup Backgrounded", "Pairing Peer Connected", "Pairing Saved", "Phone Connection Started",
    "Setup Resumed", "Phone Setup Completed"
])
precondition(reasons == ["discoveryRetry", "macHelp", "codeTimeout", "pairAgain"])
precondition(attempts[9] == 1 && attempts.last == 2)
precondition(steps[9] == "Pairing Started")

let dismissed = makeJourney()
dismissed.start(returning:false)
dismissed.record(.step(.pair))
dismissed.record(.exited)
dismissed.record(.exited)
dismissed.record(.step(.ready))
precondition(events.count == 22 && events.last == "Setup Exited")
precondition(steps.last == "Pairing Screen Viewed" && attempts.last == 0)
let recovery = makeJourney()
recovery.start(returning:false)
recovery.record(.step(.pairing))
recovery.record(.step(.code))
recovery.record(.recovery(.discoveryRetry))
precondition(attempts.last == 1 && steps.last == "Pairing Code Issued")
recovery.record(.step(.mode))
recovery.record(.background)
recovery.record(.resumed)
recovery.record(.recovery(.discoveryRetry))
recovery.record(.step(.mode))
precondition(steps.last == "Developer Mode Discovery Started")
precondition(attempts.last == 1 && reasons.last == "discoveryRetry")
recovery.record(.recovery(.newCodeRequested))
recovery.record(.step(.pairing))
recovery.record(.step(.code))
precondition(attempts.last == 2)
precondition(reasons.suffix(2) == ["discoveryRetry", "newCodeRequested"])
recovery.record(.recovery(.discoveryHelpExpanded))
recovery.record(.recovery(.discoveryRetry))
recovery.record(.recovery(.pairingModeMissing))
precondition(reasons.suffix(3) == ["discoveryHelpExpanded", "discoveryRetry", "pairingModeMissing"])
precondition(events.suffix(3).allSatisfy { $0 == "Setup Recovery" })
var handoff = SetupJourney.Handoff()
precondition(handoff.leave(waitingForPeer:false) == nil)
precondition(handoff.resume(waitingForPeer:true, reachedPeer:false, expired:false) == nil)
precondition(!handoff.offerHelp)
precondition(handoff.leave(waitingForPeer:true) == .leftWithCode)
precondition(handoff.leave(waitingForPeer:true) == nil)
precondition(handoff.resume(waitingForPeer:true, reachedPeer:false, expired:false) == .returnedBeforePeer)
precondition(handoff.resume(waitingForPeer:true, reachedPeer:false, expired:false) == nil)
precondition(handoff.offerHelp)
precondition(handoff.leave(waitingForPeer:true) == .leftWithCode)
precondition(handoff.resume(waitingForPeer:false, reachedPeer:true, expired:false) == .returnedAfterPeer)
precondition(!handoff.offerHelp)
precondition(handoff.leave(waitingForPeer:true) == .leftWithCode)
precondition(handoff.resume(waitingForPeer:false, reachedPeer:false, expired:true) == .returnedExpired)
precondition(!handoff.offerHelp)
precondition(handoff.leave(waitingForPeer:true) == .leftWithCode)
precondition(handoff.resume(waitingForPeer:false, reachedPeer:false, expired:false) == .returnedEnded)
precondition(!handoff.offerHelp)
recovery.record(.handoff(.leftWithCode))
recovery.record(.handoff(.returnedBeforePeer))
precondition(events.suffix(2) == ["Pairing Handoff", "Pairing Handoff"])
precondition(reasons.suffix(2) == ["leftWithCode", "returnedBeforePeer"])
precondition(steps.last == "Pairing Code Issued" && attempts.last == 2)
for outcome in [SetupJourney.Execution.granted, .fallback, .expired] {
    recovery.record(.execution(outcome))
    precondition(events.last == "Pairing Background Work" && reasons.last == outcome.rawValue)
    precondition(steps.last == "Pairing Code Issued" && attempts.last == 2)
}
print("Setup analytics checks passed")
SWIFT
swiftc -swift-version 6 Examples/CellUseDemo/SetupJourney.swift "$tmp/main.swift" -o "$tmp/test"
"$tmp/test"
