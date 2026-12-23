import Foundation

@main struct WeChatRouteCheck {
    static func main() {
        func parse(_ s:String) -> WeChatCommand? {
            WeChatCommand.parse(["type":"computer.text","text":"[[skydive:wx\(s)]]"],width:720,height:1560)
        }
        let key = parse("key:张三|62|1500")!
        let find = parse("find:张三")!
        let send = parse("send:张三|晚上七点到")!
        guard case .send("张三","晚上七点到") = send else { fatalError("incorrect recipient or text") }
        for invalid in ["key:张三|599|1500","key:张三|2|1500","key:张三|62|1600","key:张三|nan|1500",
                        "find:大家","find:张三|李四","send:他|你好","send:张三|密码123","send:张三|",
                        "send:张三|123456","send:张三|[[skydive:open:微信]]","send:张三|a\nb","send:张三|a|b"] {
            precondition(parse(invalid) == nil)
        }
        precondition(WeChatCommand.parse(["type":"computer.ink","text":"[[skydive:wxsend:张三|晚上七点到]]"],width:720,height:1560) == nil)
        var route = WeChatRoute()
        precondition(!route.admit(find,at:1))
        route.opened(at:2)
        precondition(!route.admit(send,at:3))
        precondition(route.admit(key,at:3))
        precondition(!route.admit(key,at:3.1))
        precondition(!route.admit(.find("张三丰"),at:4))
        precondition(route.admit(find,at:4))
        route.picked()
        precondition(!route.admit(find,at:5))
        precondition(!route.admit(.send("张三丰","晚上七点到"),at:5))
        precondition(route.admit(send,at:6))
        precondition(!route.admit(send,at:47.1))
        route.opened(at:60)
        precondition(!route.admit(send,at:61))
        for i in 0..<5 { precondition(route.admit(key,at:Double(i)+62)) }
        precondition(!route.admit(key,at:68))
        precondition(WeChatCommand.safeMessage(name:"张三",text:"我到了"))
        precondition(!WeChatCommand.safeMessage(name:"张三",text:"请转账"))
        precondition(!WeChatCommand.safeMessage(name:"张三",text:"123456"))
        precondition(!WeChatCommand.safeMessage(name:"大家",text:"我到了"))
        let green = CGPoint(x:0.88,y:0.74)
        var choice = WeChatSendDecision()
        for _ in 0..<3 {
            guard case .wait = choice.observe(matched:true,green:nil,returnIsSend:false) else { fatalError("Plain Return") }
        }
        guard case .wait = choice.observe(matched:true,green:green,returnIsSend:true),
              case .tap = choice.observe(matched:true,green:green,returnIsSend:true),
              case .stop = choice.observe(matched:true,green:nil,returnIsSend:true) else { fatalError("Single tap") }
        choice = WeChatSendDecision()
        guard case .wait = choice.observe(matched:true,green:nil,returnIsSend:true),
              case .keyboard = choice.observe(matched:true,green:nil,returnIsSend:true),
              case .stop = choice.observe(matched:true,green:green,returnIsSend:false) else { fatalError("Single keyboard attempt") }
        choice = WeChatSendDecision()
        guard case .wait = choice.observe(matched:true,green:green,returnIsSend:false),
              case .stop = choice.observe(matched:true,green:CGPoint(x:0.92,y:0.72),returnIsSend:false)
              else { fatalError("Control moved") }
        choice = WeChatSendDecision()
        guard case .wait = choice.observe(matched:true,green:green,returnIsSend:false),
              case .stop = choice.observe(matched:false,green:green,returnIsSend:false)
              else { fatalError("Field changed") }
        let barrier = WeChatBarrier()
        barrier.observe(Data(#"{"type":"computer.commands","updates":[]}"#.utf8),at:2)
        precondition(barrier.allows(1))
        barrier.observe(Data(#"{"type":"computer.safety.started"}"#.utf8),at:3)
        precondition(!barrier.allows(2))
        barrier.observe(Data(#"{"type":"computer.commands","updates":[{"command":{"type":"computer.confirm"}}]}"#.utf8),at:6)
        precondition(!barrier.allows(5))
        barrier.block(at:.infinity)
        precondition(!barrier.allows(9))
        print("WeChat launch, switch limits, recipient, send grammar and safety interrupts passed")
    }
}
