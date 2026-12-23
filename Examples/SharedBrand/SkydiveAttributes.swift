// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import ActivityKit
import Foundation

struct SkydiveAttributes: ActivityAttributes {
    static let replyURL = URL(string:"skyphone-cn://read-reply")!

    struct ContentState: Codable, Hashable {
        var phase: Phase = .ready
        var issue: ControlIssue?
        var hasUnreadUpdate = false
        // Local modification: localize only fixed chrome in the host app.
        // Optional fields keep previously created activities decodable.
        var chinese: Bool?
        var displayTitle: String?
        var displayHint: String?
        // A finite, on-device phrase only. Older activities omit these fields.
        var caption: String?
        var captionIsProgress: Bool?
        var captionExpiresAt: Date?
        var linkWarning: Bool?
        var showsLinkWarning: Bool {
            linkWarning == true && issue == nil && phase != .paused && feedbackNote?.needsAlert != true
        }
        var title: String {
            if showsLinkWarning { return label("Slow connection", "网络卡顿") }
            return displayTitle ?? issue?.title ?? phase.title
        }
        func visibleCaption(isStale: Bool) -> String? {
            guard !isStale, phase == .sharing, issue == nil, !hasUnreadUpdate, !showsLinkWarning,
                  let captionExpiresAt, captionExpiresAt > Date() else { return nil }
            return caption
        }
        func label(_ english:String, _ chineseText:String) -> String {
            chinese == true ? chineseText : english
        }
        var sharingActive: Bool { phase.sharingActive }
        var feedbackNote: SessionNote? {
            if case .feedback(let note) = phase { return note }
            return nil
        }
    }

    enum Phase: Codable, Hashable {
        case ready, sharing, paused, feedback(SessionNote)

        var title: String {
            switch self {
            case .ready: "Connecting"
            case .sharing: "Listening"
            case .paused: "Sharing paused"
            case .feedback(let note):
                switch note.kind {
                case .reply: "Reply"
                case .done: "Done"
                case .progress: "Working"
                case .help: "Needs help"
                }
            }
        }

        var sharingActive: Bool {
            switch self {
            case .sharing, .feedback: true
            default: false
            }
        }
    }
}
