// Modified by the SkyPhone CN project for the public 113 release.
import Foundation

// Plain text only. Only the bounded preview goes into a Live Activity.
// Ordinary replies are display-only. The optional keyboard code is transient
// and never enters history, ActivityKit, a diagnostic or the HID dispatcher.
struct SessionNote: Codable, Hashable, Sendable {
    enum Kind: String, Codable { case progress, reply, help, done }
    let kind: Kind
    let text: String
    let draft: Bool?
    private(set) var inputCode: String? = nil
    private enum CodingKeys: String, CodingKey { case kind, text, draft }

    var forDisplay: SessionNote {
        var copy = self
        copy.inputCode = nil
        return copy
    }

    init?(_ kind: Kind, _ raw: String?, draft: Bool = false) {
        guard let raw else { return nil }
        let clean = String(raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)
        }).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        self.kind = kind
        self.draft = (draft && kind == .reply) ? true : nil
        text = kind == .progress ? Self.clip(clean,bytes:240) : clean
    }

    private static func clip(_ value:String,bytes:Int) -> String {
        guard value.utf8.count > bytes else { return value }
        var result = ""
        for character in value {
            if result.utf8.count + character.utf8.count > bytes - 3 { break }
            result.append(character)
        }
        return result + "…"
    }

    // Processing text changes several times during a command. Keep it in-app
    // so the system does not animate the compact activity for every step.
    var showsInLiveActivity: Bool { kind != .progress }

    var needsAlert: Bool {
        kind == .reply || kind == .help
    }

    var preview: SessionNote {
        if draft == true {
            let selected = UserDefaults.standard.string(forKey:"skyphone.displayLanguage")
            let chinese = selected == "zh-Hans" || (selected != "en" &&
                Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") == true)
            return SessionNote(.reply,chinese ? "回复草稿已备好" : "Draft ready",draft:true)!
        }
        let compact = text.split(whereSeparator: { $0.isWhitespace }).joined(separator:" ")
        return SessionNote(kind,Self.clip(compact,bytes:240)) ?? self
    }

    func appending(_ fragment: SessionNote) -> SessionNote {
        let joined = fragment.text == text ? text : text + "\n" + fragment.text
        return SessionNote(kind,joined,draft:draft == true || fragment.draft == true) ?? self
    }

    static func ink(_ body: [String:Any]) -> SessionNote? {
        guard body["type"] as? String == "computer.ink" else { return nil }
        let ink = body["ink"] as? [String:Any] ?? body
        guard let tool = (ink["tool"] ?? body["tool"]) as? String,
              tool.caseInsensitiveCompare("text1") == .orderedSame
                  || tool.caseInsensitiveCompare("text") == .orderedSame else { return nil }
        guard let raw = (ink["text"] ?? body["text"]) as? String,
              let reply = SessionNote(.reply,raw) else { return nil }
        if reply.text.lowercased().hasPrefix("[fill:") {
            // A malformed routing prefix is not message text and cannot fall
            // through to a plain reply or a keyboard command.
            let marked = raw.trimmingCharacters(in:.whitespaces)
            guard marked == reply.text, marked.hasPrefix("[fill:") else { return nil }
            let parts = marked.dropFirst(6).split(separator:"]",maxSplits:1,omittingEmptySubsequences:false)
            guard parts.count == 2, parts[0].utf8.count == 4,
                  parts[0].utf8.allSatisfy({ (48...57).contains($0) }),
                  !parts[1].contains(where:{ $0.isNewline }),
                  var draft = SessionNote(.reply,String(parts[1]),draft:true) else { return nil }
            draft.inputCode = String(parts[0])
            return draft
        }
        if reply.text.lowercased().hasPrefix("[draft]") {
            return SessionNote(.reply,String(reply.text.dropFirst(7)),draft:true)
        }
        for (prefix,kind) in [("[done]",Kind.done),("[help]",.help)] where reply.text.lowercased().hasPrefix(prefix) {
            return SessionNote(kind,String(reply.text.dropFirst(prefix.count)))
        }
        return reply
    }

    static func label(_ event: [String:Any]) -> SessionNote? {
        guard event["type"] as? String == "computer.label.updated" else { return nil }
        return SessionNote(.progress,event["title"] as? String)
    }
}

struct SavedReply: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let note: SessionNote

    static func insert(_ entry: SavedReply, into items: inout [SavedReply]) -> [UUID] {
        items.removeAll { $0.id == entry.id }
        items.insert(entry,at:0)
        let expired = items.dropFirst(30).map(\.id)
        items.removeLast(expired.count)
        return expired
    }
}

// Keep transient connection status separate from answers and saved history.
enum ControlIssue: String, Codable, Sendable {
    case screen, touch, orientation, safety, silent, muted, interrupted, disconnected, service, confirmation

    var title: String {
        switch self {
        case .screen: "Waiting for the screen"
        case .touch: "Waiting for touch control"
        case .orientation: "Rotate your iPhone"
        case .safety: "Checking this action"
        case .silent: "No sound detected"
        case .muted: "Paused · Mic muted"
        case .interrupted: "Paused · Audio interrupted"
        case .disconnected: "Phone disconnected"
        case .service: "Connection lost"
        case .confirmation: "Confirmation needed"
        }
    }

    var hint: String {
        switch self {
        case .screen: "Unlock your iPhone and keep the screen on."
        case .touch: "If control doesn’t return, reconnect in SkyPhone."
        case .orientation: "Hold your iPhone upright to continue."
        case .safety: "Wait for the check to finish."
        case .silent: "Check your microphone and audio input."
        case .muted: "Open SkyPhone to unmute and resume."
        case .interrupted: "Resume in SkyPhone when your audio is available."
        case .disconnected: "Open SkyPhone to reconnect this iPhone."
        case .service: "Check your network and start another session."
        case .confirmation: "Review the action on your iPhone before continuing."
        }
    }
}

struct ControlWait {
    private var candidate: ControlIssue?
    private var since = 0.0
    mutating func update(_ reason: ControlIssue?, now: Double) -> ControlIssue? {
        if reason != candidate {
            candidate = reason
            since = now
        }
        // Let the bounded capture recovery finish before requesting assistance.
        let threshold = reason == .screen || reason == .touch ? 5.2 : 1.5
        return now - since >= threshold ? reason : nil
    }
}
