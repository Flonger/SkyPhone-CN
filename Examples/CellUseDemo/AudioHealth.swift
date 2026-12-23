// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import Foundation

// Reduce WebRTC's transient counters before crossing back to the main actor.
// Never store audio, device names, track IDs, addresses or the raw stats report.
struct MediaCounters: Sendable {
    var audioPackets = 0
    var videoPackets = 0
    var reportsVideo = false
    var sampledSeconds: Double?
    var energy: Double?
    var rawSignal: Bool?
    var deliveredFrames: UInt?
    var receivedBytes: UInt64?
    var roundTripMs: Int?
    var sawTransport = false

    // The caller resolves the transport's selectedCandidatePairId in this
    // report only. A nominated pair alone need not be the one in use.
    mutating func include(type: String, values: [String:NSObject],
                          selectedPair: [String:NSObject]? = nil) {
        if type == "transport" {
            // A bundled call normally has one transport. If there are several,
            // dictionary iteration order cannot tell us which one to follow.
            receivedBytes = nil
            roundTripMs = nil
            guard !sawTransport else { return }
            sawTransport = true
            if let bytes = values["bytesReceived"] as? NSNumber {
                receivedBytes = UInt64(exactly: bytes)
            }
            guard let pairID = values["selectedCandidatePairId"] as? String, !pairID.isEmpty,
                  let selectedPair, selectedPair["state"] as? String == "succeeded",
                  let rtt = selectedPair["currentRoundTripTime"] as? NSNumber else { return }
            let seconds = rtt.doubleValue
            guard seconds.isFinite, seconds >= 0 else { return }
            roundTripMs = Int(exactly: (seconds * 1000).rounded())
            return
        }
        let kind = (values["kind"] ?? values["mediaType"]) as? String
        if type == "outbound-rtp" {
            let packets = (values["packetsSent"] as? NSNumber).flatMap { UInt64(exactly: $0) } ?? 0
            if kind == "audio" { audioPackets = Self.add(audioPackets, packets) }
            if kind == "video" { reportsVideo = true; videoPackets = Self.add(videoPackets, packets) }
        } else if type == "media-source" && kind == "audio" {
            sampledSeconds = (values["totalSamplesDuration"] as? NSNumber)?.doubleValue
            energy = (values["totalAudioEnergy"] as? NSNumber)?.doubleValue
        }
    }

    private static func add(_ total: Int, _ packets: UInt64) -> Int {
        let sum = total.addingReportingOverflow(Int(clamping: packets))
        return sum.overflow ? Int.max : sum.partialValue
    }
}

// Advisory only. A healthy transport does not prove that the assistant has
// replied. Conversely, silence or absent WebRTC stats do not prove a failure.
struct TransportHealth {
    enum State: Equatable { case normal, suspect, failed }

    private var disconnectedSince: Double?
    private var previous: (time: Double, bytes: UInt64, audio: Int, video: Int)?
    private var noInboundSince: Double?
    private var lastOutbound: Double?

    init() {}

    mutating func update(_ counters: MediaCounters, iceDisconnected: Bool,
                         iceFailed: Bool, now: Double) -> State {
        if iceFailed {
            self = Self()
            return .failed
        }
        guard now.isFinite else {
            self = Self()
            return .normal
        }
        if iceDisconnected {
            let start = min(disconnectedSince ?? now, now)
            self = Self()
            disconnectedSince = start
            // Brief path changes (e.g. Wi-Fi to cellular) can self-heal.
            if now - start >= 15 { return .failed }
            return now - start >= 3 ? .suspect : .normal
        }
        disconnectedSince = nil
        guard let bytes = counters.receivedBytes else {
            self = Self()
            return .normal
        }
        let audio = counters.audioPackets
        let video = counters.videoPackets
        defer { previous = (now, bytes, audio, video) }

        // Inbound traffic, a counter reset or a sampling gap starts a new
        // observation window. Don't count app suspension as lost traffic.
        guard let prior = previous, bytes == prior.bytes,
              audio >= prior.audio, video >= prior.video,
              (0.0...3.0).contains(now - prior.time) else {
            noInboundSince = nil
            lastOutbound = nil
            return .normal
        }
        if let lastOutbound, now - lastOutbound > 3 {
            noInboundSince = nil
        }
        if audio > prior.audio || video > prior.video {
            noInboundSince = noInboundSince ?? prior.time
            lastOutbound = now
        }
        // Ongoing outbound RTP without ANY inbound transport traffic is
        // unusual. Never escalate this heuristic to a definitive failure.
        if let noInboundSince, now - noInboundSince >= 15 { return .suspect }
        return .normal
    }
}


// Separate a hard link failure from a flat inbound counter. A suspected
// stall must span multiple samples AND recent speech without a reply.
struct SkyReconnectPolicy {
    private var attempts = 0
    private var since: Double?
    private var previous: Double?

    mutating func resetObservation() {
        since = nil
        previous = nil
    }

    mutating func broken(_ state: TransportHealth.State, now: Double,
                         heardVoice: Bool, lastReply: Double) -> Bool {
        guard now.isFinite, state == .suspect else {
            resetObservation()
            return state == .failed
        }
        if let previous, !(0...2.5).contains(now-previous) { since = nil }
        previous = now
        let start = since ?? now
        since = start
        return now-start >= 6 && heardVoice && lastReply < start
    }

    mutating func nextDelay(enabled: Bool, foreground: Bool, ready: Bool) -> Int? {
        guard enabled, foreground, ready, attempts < 2 else { return nil }
        resetObservation()
        attempts += 1
        return attempts == 1 ? 900 : 2800
    }
}

struct AudioHealth {
    enum Action { case pending, flowing, quiet, restart, stalled, noVideo }
    private var videoStart: Double
    private var previous: MediaCounters?
    private var since: Double
    private var lastSamples: Double
    private var lastPackets: Double
    private var recovered = false
    private var started = false
    private var signalSeen = false

    init(now: Double) {
        videoStart = now
        since = now
        lastSamples = now
        lastPackets = now
    }

    mutating func update(_ current: MediaCounters, now: Double) -> Action {
        defer { previous = current }
        if current.reportsVideo && current.videoPackets == 0 && now-videoStart >= 6 { return .noVideo }
        guard let previous else { return .pending }
        if let energy = current.energy, let prior = previous.energy, energy > prior { signalSeen = true }
        if current.audioPackets > previous.audioPackets { lastPackets = now }
        if let frames = current.deliveredFrames {
            if frames > (previous.deliveredFrames ?? frames) { lastSamples = now }
        } else if let value = current.sampledSeconds, value > (previous.sampledSeconds ?? value) {
            lastSamples = now
        }
        // A quiet room can produce zero energy, and Opus can suppress silence.
        // Treat a stopped sample clock differently from quiet, advancing input.
        let samplesKnown = current.deliveredFrames != nil || current.sampledSeconds != nil
        if lastPackets > since && (!samplesKnown || lastSamples > since) { started = true }
        // Packet and sample counters advance even when iOS supplies digital
        // silence. Give the route one restart, then wait for real input.
        let silent = started && (current.rawSignal.map { !$0 } ?? (current.energy != nil && !signalSeen))
        let lost = (samplesKnown && now-lastSamples >= 3) || (!started && now-since >= 4)
            || now-lastPackets >= 6
        if lost || (silent && !recovered && now-since >= 2) {
            if recovered { return .stalled }
            recovered = true
            started = false
            signalSeen = false
            since = now
            lastPackets = now
            lastSamples = now
            return .restart
        }
        if silent { return recovered && now-since >= 2 ? .quiet : .pending }
        return started ? .flowing : .pending
    }
}

struct VoiceMeter {
    private var previous: UInt64 = 0

    mutating func sample(_ snapshot:UInt64) -> [Int] {
        defer { previous = snapshot }
        guard snapshot != previous else { return [0,0,0,0,0] }
        // Newest in the center, older samples spreading toward the edges.
        return [3,1,0,2,4].map { Int((snapshot >> ($0 * 4)) & 15) }
    }
}

// Fast attack and crisp release for compact Dynamic Island bars without
// flooding ActivityKit. Tracks the newest 40 ms window (levels[2] and levels[1])
// so speech onset is immediate and silence clears promptly without waiting for
// older 60-100 ms history to age out.
struct IslandEnvelope {
    private var shown = [0,0,0,0,0]
    private var level = 0
    private var quiet = 0
    private var ticks = 2
    private var peak = 0

    private static func shape(_ levels: [Int], center: Int) -> [Int] {
        guard center > 0 else { return [0,0,0,0,0] }
        func sample(_ index: Int) -> Int {
            guard levels.indices.contains(index) else { return 0 }
            return min(8,max(0,levels[index]))
        }
        let midLeft = min(8,max(sample(1),(center*3)/5,1))
        let midRight = min(8,max(sample(3),(center*3)/5,1))
        let outerLeft = min(7,max((sample(0)*3)/4,center/3,1))
        let outerRight = min(7,max((sample(4)*3)/4,center/3,1))
        return [outerLeft,midLeft,center,midRight,outerRight]
    }

    mutating func update(_ levels:[Int]) -> [Int]? {
        let newest = levels.indices.contains(2) ? levels[2] : (levels.max() ?? 0)
        let prior = levels.indices.contains(1) ? levels[1] : newest
        let fresh = min(8,max(0,max(newest,prior)))
        quiet = fresh < 2 ? min(2,quiet + 1) : 0
        peak = max(peak,fresh)
        ticks = min(4,ticks + 1)

        if level == 0 {
            guard fresh >= 2, ticks >= 2 else { return nil }
            level = fresh
            let next = Self.shape(levels,center:level)
            ticks = 0
            peak = 0
            shown = next
            return next
        }

        if quiet == 2 {
            guard ticks >= 2 else { return nil }
            level = 0
            ticks = 0
            peak = 0
            shown = [0,0,0,0,0]
            return shown
        }

        if quiet == 1 { return nil }

        let fastAttack = fresh >= level + 2 && ticks >= 2
        let cadence = ticks >= 3
        guard fastAttack || cadence else { return nil }

        let target = fastAttack ? fresh : (peak >= level ? peak : max(fresh,(level + fresh)/2))
        let next = Self.shape(levels,center:target)
        let delta = zip(next,shown).reduce(0) { $0 + abs($1.0 - $1.1) }
        if target == level && delta < 3 {
            peak = fresh
            return nil
        }
        guard next != shown else {
            peak = fresh
            return nil
        }
        level = target
        ticks = 0
        peak = 0
        shown = next
        return next
    }
}
