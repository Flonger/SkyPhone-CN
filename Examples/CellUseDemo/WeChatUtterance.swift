import Foundation

// Actions have a closed, whole-utterance grammar. In particular, a quoted
// command, a question or a message body cannot trigger a shortcut.
enum SkyVoiceShortcut: Equatable, Sendable {
    case like, unlike, nextVideo, previousVideo, pause, interrupt, stop

    init?(_ spoken: String) {
        guard !spoken.isEmpty, spoken.utf8.count <= 96 else { return nil }
        var text = spoken.filter { $0 != " " && $0 != "　" }
        if let last = text.last, "。.!！".contains(last) { text.removeLast() }
        for prefix in ["麻烦帮我","请帮我","帮我","请"] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        switch text {
        case "点赞", "点个赞": self = .like
        case "取消点赞": self = .unlike
        case "下一条视频": self = .nextVideo
        case "上一条视频": self = .previousVideo
        case "暂停会话": self = .pause
        case "停一下", "先停一下", "停止操作", "打断": self = .interrupt
        case "停止会话": self = .stop
        default: return nil
        }
    }

    static func resolve(_ alternatives: [String]) -> Self? {
        guard let first = alternatives.first, let action = Self(first),
              alternatives.dropFirst().allSatisfy({ Self($0) == action }) else { return nil }
        return action
    }

    static func veto(_ partial: String) -> Bool {
        ["不要", "不", "别", "禁止", "算了", "如果", "怎么", "吗", "？", "?"].contains {
            partial.contains($0)
        }
    }

    var label: String {
        switch self {
        case .like: "点赞"
        case .unlike: "取消点赞"
        case .nextVideo: "下一条视频"
        case .previousVideo: "上一条视频"
        case .pause: "暂停会话"
        case .interrupt: "停止操作"
        case .stop: "停止会话"
        }
    }
}

// A final result is held through a brief cancellation interval. Reading it
// consumes the action. Any new voice activity or break in audio revokes it.
struct SkyVoiceShortcutGate {
    private var action: SkyVoiceShortcut?
    private var finished = -Double.infinity
    private var voiced = -Double.infinity

    mutating func clear() { self = Self() }

    mutating func accept(_ alternatives: [String], began: Double, voicedAt: Double, now: Double) {
        clear()
        guard began.isFinite, voicedAt.isFinite, now.isFinite,
              (0...5).contains(voicedAt - began), (0.75...3).contains(now - voicedAt),
              let match = SkyVoiceShortcut.resolve(alternatives) else { return }
        action = match
        finished = now
        voiced = voicedAt
    }

    mutating func take(now: Double) -> SkyVoiceShortcut? {
        guard let action else { return nil }
        guard now.isFinite, (0...1.2).contains(now - finished),
              now - voiced <= 3.6 else { clear(); return nil }
        guard now - finished >= 0.3 else { return nil }
        clear()
        return action
    }
}

// A lock-screen surface receives only literal, allow-listed labels. Do not
// truncate a transcript or replace selected substrings: either could reveal
// the beginning of a name, phone number, message or verification code.
struct SkySpeechPreview {
    static func summary(_ spoken: String) -> String {
        guard spoken.utf8.count <= 240 else { return "正在听…" }
        if let command = SkyVoiceShortcut(spoken) { return command.label }
        if spoken.contains("微信") || WeChatFollowUp(spoken) != nil { return "微信操作" }
        var text = spoken.filter { $0 != " " && $0 != "　" }
        if let last = text.last, "。.!！?？".contains(last) { text.removeLast() }
        switch text {
        case "你好", "你好呀": return "你好"
        case "你在吗", "还在吗": return "你在吗？"
        case "听得到吗", "能听到吗", "你能听到吗": return "听得到吗？"
        case "现在几点", "现在几点了": return "现在几点了？"
        case "今天天气怎么样": return "今天天气怎么样？"
        case "你能做什么", "你会做什么": return "你能做什么？"
        case "接下来怎么做": return "接下来怎么做？"
        case "还有多久": return "还有多久？"
        default: return "正在听…"
        }
    }

    private var label: String?
    private var expires = -Double.infinity
    private var lastShown = -Double.infinity
    private(set) var visible: String?

    mutating func observe(summary: String, now: Double) {
        label = summary
        expires = now + 2.0
    }

    mutating func refresh(now: Double) -> Bool {
        if !now.isFinite || now >= expires { label = nil }
        guard label != visible, label == nil || now - lastShown >= 0.4 else { return false }
        visible = label
        lastShown = now
        return true
    }
}

// A narrow grammar for a single direct instruction. Never infer a recipient
// from pronouns, screen contents, contacts, phonetics or a model-generated tag.
struct WeChatUtterance: Equatable, Sendable {
    private let recipient: String
    private let body: String

    private static let negatives = [
        "取消", "作废", "别发", "别给", "不要", "不发", "不准", "不用", "暂不", "先不",
        "不能", "不需要", "别急", "撤回", "算了", "等一下", "等一等", "等等", "停下",
        "停止", "不是", "不对", "改成", "改为", "更正", "重新发", "草稿", "拟稿",
        "先写", "先拟", "怎么发", "如何发", "能不能", "可以吗", "行不行", "好不好",
        "请问", "假如", "如果我说", "举个例子", "重复一遍", "问一下", "吗", "？", "?",
        "先别", "暂缓", "仅供参考", "不必", "先保存", "不用发送", "先不要", "要不要"
    ]

    // Exclude control tags and multi-line instructions before trimming.
    private static func safe(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 1600 &&
        !value.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
                || (0x202a...0x202e).contains($0.value) || (0x2066...0x2069).contains($0.value)
        } && !value.contains("[") && !value.contains("]")
    }

    private static func nameKey(_ value: String) -> String? {
        guard safe(value) else { return nil }
        let name = value.trimmingCharacters(in: .whitespaces)
        guard (2...24).contains(name.count),
              name.unicodeScalars.allSatisfy({ (0x3400...0x9fff).contains($0.value)
                  || (65...90).contains($0.value) || (97...122).contains($0.value)
                  || (48...57).contains($0.value) }),
              !["他","她","我","你","TA","ta","自己","对方","这个人","那个人","这位",
                "他们","她们","大家","所有人","群里","这个群","当前联系人","所有联系人",
                "全体成员","群聊","联系人","公众号","聊天记录","通讯录","搜索"].contains(name),
              !["还有","以及","或者","和","或","给","发送","回复","微信","说"].contains(where: { name.contains($0) })
        else { return nil }
        return name
    }

    private static func bodyKey(_ value: String) -> String? {
        guard safe(value), value.count <= 360 else { return nil }
        let digits: [Character:Character] = [
            "零":"0", "〇":"0", "一":"1", "二":"2", "两":"2", "三":"3", "四":"4",
            "五":"5", "六":"6", "七":"7", "八":"8", "九":"9", "０":"0", "１":"1",
            "２":"2", "３":"3", "４":"4", "５":"5", "６":"6", "７":"7", "８":"8", "９":"9"
        ]
        var result = ""
        for character in value {
            if character.isWhitespace || "，,。！!、".contains(character) { continue }
            result.append(digits[character] ?? character)
        }
        if result.hasSuffix(".") { result.removeLast() }
        guard !result.isEmpty, result.count <= 60, !result.contains("://"),
              result.range(of: "[0-9]{4,}", options: .regularExpression) == nil,
              !negatives.contains(where: { result.contains($0) }) else { return nil }
        return result
    }

    private static let here = "@current"
    var current: Bool { recipient == Self.here }
    func currentMatches(_ value: String) -> Bool { current && Self.bodyKey(value) == body }

    init?(_ spoken: String) {
        guard Self.safe(spoken) else { return nil }
        var statement = String(spoken.filter { !$0.isWhitespace })
        guard !Self.negatives.contains(where: { statement.contains($0) }) else { return nil }
        for prefix in ["麻烦帮我", "请帮我", "帮我", "麻烦", "请"] where statement.hasPrefix(prefix) {
            statement.removeFirst(prefix.count)
            break
        }
        for separator in ["，",","] where statement.hasPrefix(separator) { statement.removeFirst() }
        for prefix in ["在当前微信聊天发送","在这个微信聊天发送","在当前微信聊天里发送","在微信当前聊天发送"] where statement.hasPrefix(prefix) {
            let rest = String(statement.dropFirst(prefix.count).drop(while:{ "，,：:".contains($0) }))
            guard !["再给","再发","发给","转发","发微信","微信回复","发消息给","也给"].contains(where:{ rest.contains($0) }),
                  let value = Self.bodyKey(rest) else { return nil }
            recipient = Self.here
            body = value
            return
        }
        let grammar: [(String,[String])] = [
            ("给", ["发送微信说","发微信说","发送微信，","发微信，","发送微信,","发微信,",
                    "发送微信：","发微信：","发送微信:","发微信:"]),
            ("微信发给", ["说","，",",","：",":"]),
            ("微信发送给", ["说","，",",","：",":"]),
            ("在微信回复", ["说","，",",","：",":"]),
            ("微信回复", ["说","，",",","：",":"]),
            ("微信给", ["发消息说","发送消息说","发送消息，","发消息，","发微信说","说"]),
            ("在微信给", ["发消息说","发送消息说","发送消息，","发消息，","说"])
        ]
        guard let (prefix, delimiters) = grammar.first(where: { statement.hasPrefix($0.0) }) else { return nil }
        let rest = String(statement.dropFirst(prefix.count))
        // Choose the first delimiter and prefer the longest match there.
        let boundaries = delimiters.compactMap { rest.range(of: $0) }
        guard let cut = boundaries.min(by: { lhs, rhs in
            lhs.lowerBound == rhs.lowerBound ? lhs.upperBound > rhs.upperBound : lhs.lowerBound < rhs.lowerBound
        }), let name = Self.nameKey(String(rest[..<cut.lowerBound])) else { return nil }
        var message = String(rest[cut.upperBound...].drop(while: { "，,：:".contains($0) }))
        if !rest[cut].hasSuffix("说"), message.hasPrefix("说") {
            message = String(message.dropFirst().drop(while: { "，,：:".contains($0) }))
        }
        guard !["再给","再发","发给","转发","发微信","微信回复","发消息给","也给"].contains(where: { message.contains($0) }),
              let body = Self.bodyKey(message) else { return nil }
        self.recipient = name
        self.body = body
    }

    func matches(name: String) -> Bool { Self.nameKey(name) == recipient }
    func matches(name: String, text: String) -> Bool {
        matches(name: name) && Self.bodyKey(text) == body
    }
}

// Short follow-ups are never inferred from on-screen text, model output or a
// substring. The caller also checks the document and the action's issue time.
enum WeChatFollowUp: Equatable, Sendable {
    case send, undo, recall

    init?(_ spoken: String) {
        guard spoken.count <= 36, !spoken.contains(where: { $0.isNewline }) else { return nil }
        var text = spoken.filter { !$0.isWhitespace }
        if let last = text.last, "。.!！".contains(last) { text.removeLast() }
        for prefix in ["请帮我","麻烦帮我","帮我","请"] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        switch text {
        case "发送这条","发出去","发送这条消息","确认发送","直接发送","把这条发出去",
             "把这条消息发出去","发送刚才那条","微信发送这条","微信发出去","现在发送":
            self = .send
        case "撤销","撤销这条","撤销草稿","清空草稿","撤销刚才那句","撤销刚才那条",
             "撤销输入","删掉草稿","清除刚才的草稿","清除草稿","取消发送","撤销那句话":
            self = .undo
        case "撤回","撤回刚才那条","撤回刚才那条消息","撤回这条","撤回这条消息",
             "撤回刚发的消息","撤回刚才发的消息","撤回上一条","撤回刚才那句话","微信撤回刚才那条":
            self = .recall
        default: return nil
        }
    }

    static func resolve(_ speech: [String]) -> Self? {
        guard let first = speech.first, let action = Self(first),
              speech.dropFirst().allSatisfy({ Self($0) == action }) else { return nil }
        return action
    }
}

struct WeChatFollowUpGrant: Equatable, Sendable {
    let action: WeChatFollowUp
    let id = UUID()
    let began: Double
    let finished: Double
    init?(_ alternatives: [String], began: Double, voicedAt: Double, now: Double) {
        guard let action = WeChatFollowUp.resolve(alternatives),
              began.isFinite, voicedAt.isFinite, now.isFinite,
              (0...6).contains(voicedAt-began), (0.75...5).contains(now-voicedAt) else { return nil }
        self.action = action
        self.began = began
        self.finished = now
    }
    func allows(after issued: Double, now: Double, lifetime: Double) -> Bool {
        issued.isFinite && issued < began && (0.2...10).contains(now-finished) &&
        now-issued < lifetime
    }
}

// Scoped to one active microphone session. Only finalized, unambiguous
// hypotheses agree on a grant. Its lifetime begins with the last voiced PCM.
struct WeChatVoiceGrant {
    private var utterance: WeChatUtterance?
    private var voicedAt = -Double.infinity
    private var readyAt = Double.infinity

    init() {}

    mutating func clear() { self = Self() }

    mutating func accept(_ alternatives: [String], voicedAt: Double, now: Double) {
        clear()
        guard now.isFinite, voicedAt.isFinite, (0.75...5.0).contains(now - voicedAt),
              let first = alternatives.first, let exact = WeChatUtterance(first),
              alternatives.dropFirst().allSatisfy({ WeChatUtterance($0) == exact }) else { return }
        self.utterance = exact
        self.voicedAt = voicedAt
        readyAt = now + 0.25
    }

    mutating func expire(now: Double) {
        guard utterance != nil else { return }
        if !now.isFinite || now < voicedAt || now - voicedAt >= 45 { clear() }
    }

    func permits(_ name: String, text: String? = nil, now: Double) -> Bool {
        guard now >= readyAt, now - voicedAt < 45, let utterance else { return false }
        if let text { return utterance.matches(name: name, text: text) }
        return utterance.matches(name: name)
    }

    func predates(_ time:Double) -> Bool { utterance != nil && voicedAt <= time }

    func forCurrent(_ text: String, now: Double) -> Bool {
        now >= readyAt && now-voicedAt < 12 && utterance?.currentMatches(text) == true
    }

    mutating func consumeCurrent(_ text: String, now: Double) -> Bool {
        defer { clear() }
        return forCurrent(text, now:now)
    }

    mutating func consume(_ name: String, text: String, now: Double) -> Bool {
        defer { clear() }
        return permits(name, text: text, now: now)
    }
}
