import Foundation

/// Reserved tokens stay on the ordered action channel. A token is a request,
/// never proof of speech. It cannot name an app other than the paired WeChat.
enum WeChatCommand {
    case keyboard(String, CGPoint)
    case find(String)
    case send(String, String)

    var isSend: Bool {
        if case .send = self { return true }
        return false
    }

    static func safeMessage(name:String,text:String) -> Bool {
        guard !name.contains("|"), !text.contains("|"), !name.contains("群聊") else { return false }
        let body: [String:Any] = ["type":"computer.text","text":"[[skydive:wxsend:\(name)|\(text)]]"]
        guard case let .send(verified,actual)? = parse(body,width:720,height:1560) else { return false }
        return verified == name && actual.utf8.elementsEqual(text.utf8)
    }

    var name: String {
        switch self {
        case .keyboard(let value,_), .find(let value), .send(let value,_): value
        }
    }

    static func parse(_ command: [String:Any], width:Int, height:Int) -> Self? {
        guard width > 0, height > width,
              command["type"] as? String == "computer.text",
              command["modifiers"] == nil || (command["modifiers"] as? [Any])?.isEmpty == true,
              let token = command["text"] as? String, token.utf8.count < 512,
              token.hasPrefix("[[skydive:wx"), token.hasSuffix("]]") else { return nil }
        let body = token.dropFirst("[[skydive:wx".count).dropLast(2)
        let pair = body.split(separator:":",maxSplits:1,omittingEmptySubsequences:false)
        guard pair.count == 2 else { return nil }
        let fields = pair[1].split(separator:"|",omittingEmptySubsequences:false).map(String.init)
        guard let name = fields.first, (2...24).contains(name.count),
              name == name.trimmingCharacters(in:.whitespaces),
              name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || " _-·".unicodeScalars.contains($0) }),
              !["所有人","所有联系人","全体成员","大家","他","她","对方","微信团队","群聊","联系人","公众号","聊天记录","通讯录","搜索"].contains(name)
        else { return nil }
        switch pair[0] {
        case "key":
            // Only the left-hand system input-mode affordance. Never accept a
            // keyboard character, the dictation key, Home bar, or Send.
            guard fields.count == 3, let px = Double(fields[1]), let py = Double(fields[2]),
                  px.isFinite, py.isFinite else { return nil }
            let x = px/Double(width), y = py/Double(height)
            guard (0.025...0.16).contains(x), (0.91...0.985).contains(y) else { return nil }
            return .keyboard(name,CGPoint(x:x,y:y))
        case "find":
            guard fields.count == 1 else { return nil }
            return .find(name)
        case "send":
            guard fields.count == 2 else { return nil }
            let text = fields[1]
            guard (1...60).contains(text.count), text == text.trimmingCharacters(in:.whitespacesAndNewlines),
                  !text.contains("["), !text.contains("]"), !text.contains("://"),
                  !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }),
                  !["验证码","动态码","校验码","银行卡","身份证","密码","转账","付款","收款码","打款","汇款","私钥","助记词","签合同","借条","辞职","解雇","起诉","病历","诊断书","住址","家庭地址"].contains(where:{ text.contains($0) }),
                  text.range(of:"[0-9０-９]{4,}", options:.regularExpression) == nil else { return nil }
            return .send(name,text)
        default: return nil
        }
    }
}

/// Each voice send requires a fresh successful WeChat launch, one verified
/// search result and an independently verified spoken instruction. No retry.
struct WeChatRoute {
    static let preference = "skyphone.wechat.voiceSend.v1"
    private var openedAt = -Double.infinity
    private var recipient: String?
    private var selected = false
    private var switches = 0
    private var lastSwitch = -Double.infinity
    mutating func opened(at now:Double) {
        self = WeChatRoute()
        openedAt = now
    }
    mutating func admit(_ command:WeChatCommand, at now:Double) -> Bool {
        guard (0...45).contains(now-openedAt), recipient == nil || recipient == command.name else { return false }
        switch command {
        case .keyboard:
            guard switches < 5, now-lastSwitch >= 0.4 else { return false }
            switches += 1
            lastSwitch = now
        case .find: guard !selected else { return false }
        case .send: guard selected, recipient == command.name else { return false }
        }
        recipient = command.name
        return true
    }
    func canFinish(_ name:String,at now:Double) -> Bool {
        (0...45).contains(now-openedAt) && selected && recipient == name
    }
    mutating func picked() {
        selected = true
        switches = 0
    }
}

/// The WebRTC delegate may observe a check/interrupt while the actor is
/// awaiting a Vision result. Invalidate pending work *before* it is enqueued.
final class WeChatBarrier: @unchecked Sendable {
    private let lock = NSLock()
    private var lastInterruption = -Double.infinity
    func block(at arrival:Double) {
        lock.lock()
        lastInterruption = max(lastInterruption,arrival)
        lock.unlock()
    }
    func allows(_ arrival:Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return arrival > lastInterruption
    }
    func observe(_ data:Data, at arrival:Double) {
        guard let event = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let kind = event["type"] as? String else { block(at:arrival); return }
        if ["computer.safety.started","computer.safety.finished","session.closed","error","computer.confirm","computer.hangup"].contains(kind) {
            block(at:arrival)
        } else if kind == "computer.commands", let updates = event["updates"] as? [[String:Any]],
                  updates.contains(where: { update in
                      guard let body = update["command"] as? [String:Any], let type = body["type"] as? String else { return false }
                      return type == "computer.confirm" || type == "computer.hangup"
                  }) { block(at:arrival) }
    }
}

// Never infer that a generic Return sends. Two readings must agree on the
// mechanism as well as the actual location of an app-provided Send button.
struct WeChatSendDecision {
    enum Step { case wait, stop, tap(CGPoint), keyboard }
    private var last: Step = .wait
    private var finished = false

    mutating func observe(matched: Bool, green: CGPoint?, returnIsSend: Bool) -> Step {
        guard !finished else { return .stop }
        let next: Step
        if !matched { next = .wait }
        else if let green { next = .tap(green) }
        else if returnIsSend { next = .keyboard }
        else { next = .wait }
        if case .wait = last { last = next; return .wait }
        finished = true
        switch (last,next) {
        case (.tap(let a),.tap(let b)) where abs(a.x-b.x) < 0.009 && abs(a.y-b.y) < 0.007: return .tap(b)
        case (.keyboard,.keyboard): return .keyboard
        default: return .stop
        }
    }
}
