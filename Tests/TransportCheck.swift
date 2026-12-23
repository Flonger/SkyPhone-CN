// swiftc -swift-version 6 Examples/CellUseDemo/AudioHealth.swift Tests/TransportCheck.swift -o /tmp/transport-check
import Foundation

@main
struct TransportCheck {
    static func main() {
        statistics()
        ice()
        traffic()
        resets()
        reconnect()
        print("Transport counters, ICE transitions, inactivity and recovery passed")
    }

    private static func statistics() {
        let pair: [String:NSObject] = [
            "state":"succeeded" as NSString, "currentRoundTripTime":NSNumber(value:0.1246),
            "nominated":NSNumber(value:true), "bytesReceived":NSNumber(value:999)
        ]
        let transport: [String:NSObject] = [
            "bytesReceived":NSNumber(value:UInt64.max), "selectedCandidatePairId":"pair" as NSString
        ]
        var sample = MediaCounters()
        sample.include(type:"candidate-pair",values:pair)
        sample.include(type:"inbound-rtp",values:["bytesReceived":NSNumber(value:100)])
        precondition(sample.receivedBytes == nil && sample.roundTripMs == nil)
        sample.include(type:"transport",values:transport,selectedPair:pair)
        precondition(sample.receivedBytes == UInt64.max && sample.roundTripMs == 125)
        sample.include(type:"transport",values:[:])
        sample.include(type:"transport",values:transport,selectedPair:pair)
        precondition(sample.receivedBytes == nil && sample.roundTripMs == nil)

        var unknown = MediaCounters()
        unknown.include(type:"transport",values:transport)
        precondition(unknown.receivedBytes == UInt64.max && unknown.roundTripMs == nil)
        var unselected = MediaCounters()
        unselected.include(type:"transport",values:[:],selectedPair:pair)
        precondition(unselected.roundTripMs == nil)
        var waiting = pair
        waiting["state"] = "in-progress" as NSString
        var pending = MediaCounters()
        pending.include(type:"transport",values:transport,selectedPair:waiting)
        precondition(pending.roundTripMs == nil)

        for value in [-1.0, Double.nan, Double.infinity, Double.greatestFiniteMagnitude] {
            var invalid = MediaCounters()
            var values = transport
            var badPair = pair
            values["bytesReceived"] = NSNumber(value:value)
            badPair["currentRoundTripTime"] = NSNumber(value:value)
            invalid.include(type:"transport",values:values,selectedPair:badPair)
            precondition(invalid.receivedBytes == nil && invalid.roundTripMs == nil)
        }
        var maximum = MediaCounters()
        for _ in 0..<2 {
            maximum.include(type:"outbound-rtp",values:[
                "kind":"audio" as NSString, "packetsSent":NSNumber(value:UInt64.max)
            ])
        }
        precondition(maximum.audioPackets == Int.max)
    }

    private static func ice() {
        var health = TransportHealth()
        func check(_ time: Double, disconnected: Bool = true, failed: Bool = false) -> TransportHealth.State {
            health.update(MediaCounters(),iceDisconnected:disconnected,iceFailed:failed,now:time)
        }
        precondition(check(0) == .normal)
        precondition(check(2.9) == .normal)
        precondition(check(3,disconnected:false) == .normal)
        precondition(check(4) == .normal)
        precondition(check(7) == .suspect)
        precondition(check(18.99) == .suspect)
        precondition(check(19) == .failed)
        precondition(check(20,disconnected:false) == .normal)
        precondition(check(21,disconnected:false,failed:true) == .failed)
        precondition(check(22,disconnected:false) == .normal)
    }

    private static func traffic() {
        var idle = TransportHealth()
        var absent = TransportHealth()
        var active = TransportHealth()
        var incoming = TransportHealth()
        for second in 0...60 {
            let now = Double(second)
            var counters = MediaCounters(audioPackets:second,videoPackets:second)
            precondition(absent.update(counters,iceDisconnected:false,iceFailed:false,now:now) == .normal)
            counters.receivedBytes = 777
            let state = active.update(counters,iceDisconnected:false,iceFailed:false,now:now)
            precondition(state == (second < 15 ? .normal : .suspect))
            counters.audioPackets = 0
            counters.videoPackets = 0
            precondition(idle.update(counters,iceDisconnected:false,iceFailed:false,now:now) == .normal)
            counters.audioPackets = second
            counters.receivedBytes = UInt64(second / 10)
            precondition(incoming.update(counters,iceDisconnected:false,iceFailed:false,now:now) == .normal)
        }
        let recovered = MediaCounters(audioPackets:61,videoPackets:61,receivedBytes:778)
        precondition(active.update(recovered,iceDisconnected:false,iceFailed:false,now:61) == .normal)
    }


    private static func reconnect() {
        var p = SkyReconnectPolicy()
        func sample(_ time: Double, _ voice: Bool = true, _ reply: Double = -.infinity) -> Bool {
            p.broken(.suspect,now:time,heardVoice:voice,lastReply:reply)
        }
        for i in 0..<6 { precondition(!sample(Double(i))) }
        precondition(!sample(6,false))
        precondition(!sample(7,true,5))
        precondition(sample(8))
        precondition(!sample(12))
        precondition(p.broken(.failed,now:13,heardVoice:false,lastReply:12))
        precondition(!p.broken(.normal,now:14,heardVoice:true,lastReply:0))
        precondition(!sample(15))
        precondition(p.nextDelay(enabled:false,foreground:true,ready:true) == nil)
        precondition(p.nextDelay(enabled:true,foreground:false,ready:true) == nil)
        precondition(p.nextDelay(enabled:true,foreground:true,ready:false) == nil)
        precondition(p.nextDelay(enabled:true,foreground:true,ready:true) == 900)
        precondition(p.nextDelay(enabled:true,foreground:true,ready:true) == 2800)
        p.resetObservation()
        precondition(p.nextDelay(enabled:true,foreground:true,ready:true) == nil)
    }

    private static func resets() {
        var health = TransportHealth()
        func check(_ time: Double, _ packets: Int, _ bytes: UInt64? = 100) -> TransportHealth.State {
            let counters = MediaCounters(audioPackets:packets,receivedBytes:bytes)
            return health.update(counters,iceDisconnected:false,iceFailed:false,now:time)
        }
        for second in 0...14 { precondition(check(Double(second),second) == .normal) }
        precondition(check(15,15,nil) == .normal)
        for second in 16...30 { precondition(check(Double(second),second) == .normal) }
        precondition(check(31,31) == .suspect)
        precondition(check(32,32,1) == .normal)
        for second in 33...47 { precondition(check(Double(second),second) == .normal) }
        precondition(check(48,0) == .normal)
        for second in 49...62 { precondition(check(Double(second),second) == .normal) }
        precondition(check(63,63) == .suspect)
        precondition(check(70,70) == .normal)
        for second in 71...84 { precondition(check(Double(second),second) == .normal) }
        precondition(check(85,85) == .suspect)
        for second in 86...88 { precondition(check(Double(second),85) == .suspect) }
        precondition(check(89,85) == .normal)
        precondition(check(90,90) == .normal)
        precondition(check(1,91) == .normal)
        precondition(check(.nan,92) == .normal)
    }
}
