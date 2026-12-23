// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import ActivityKit
import SwiftUI
import WidgetKit

private extension SkydiveAttributes.ContentState {
    // Issues, including a blocked action or microphone interruption, take
    // precedence over saved text in every presentation.
    var visibleNote: SessionNote? {
        guard issue == nil, sharingActive, let note = feedbackNote, note.needsAlert else { return nil }
        return note
    }

    var opensReply: Bool {
        issue == nil && phase != .paused && (visibleNote != nil || hasUnreadUpdate)
    }
}

private struct Badge: View {
    let size: CGFloat
    let unread: Bool
    let chinese: Bool
    var body: some View {
        SkydiveEmblem(size:size,compact:true)
            .frame(width:size,height:size)
            .overlay(alignment:.topTrailing) {
                if unread {
                    Circle()
                        .fill(Color(red:0.53, green:0.67, blue:0.78))
                        .frame(width:size * 0.36, height:size * 0.36)
                        .overlay(Circle().stroke(.black, lineWidth:1))
                }
            }
            .accessibilityLabel(unread ? (chinese ? "SkyPhone，有未读消息" : "SkyPhone, unread update") : "SkyPhone")
    }
}

private struct NotePreview: View {
    let note: SessionNote
    let chinese: Bool
    var maxLines = 3
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        Group {
            if dimmed || redaction.contains(.privacy) {
                Text(chinese ? "打开 SkyPhone 查看消息" : "Open SkyPhone to read")
            } else if note.draft == true {
                Text(chinese ? "草稿已备好" : "Draft ready")
            } else {
                Text(verbatim:note.text)
                    .privacySensitive()
            }
        }
            .font(.subheadline)
            .lineLimit(textSize.isAccessibilitySize ? 1 : maxLines)
            .truncationMode(.tail)
            .fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct NoteBadge: View {
    let note: SessionNote
    let chinese: Bool

    var body: some View {
        let symbol = note.kind == .help ? "exclamationmark.circle.fill" : "bubble.left.fill"
        let tint: Color = note.kind == .help ? .orange : .cyan
        Image(systemName:symbol)
            .font(.caption2)
            .foregroundStyle(tint)
            .accessibilityLabel(note.kind == .help ? (chinese ? "SkyPhone 需要协助" : "SkyPhone needs help") : (chinese ? "SkyPhone 回复" : "SkyPhone reply"))
    }
}

private struct CompactReply: View {
    let note: SessionNote
    let chinese: Bool
    @Environment(\.redactionReasons) private var redaction
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let message = note.draft == true ? (chinese ? "草稿" : "Draft") : note.text
        if dimmed || redaction.contains(.privacy) || note.kind == .help {
            NoteBadge(note:note,chinese:chinese)
        } else {
            // Fit a short answer beside the sensor housing. Never turn the
            // compact island into a scrolling ticker or animate each token.
            ViewThatFits(in:.horizontal) {
                snippet(message, count:8)
                snippet(message, count:4)
                snippet(message, count:2)
                NoteBadge(note:note,chinese:chinese)
            }
            .frame(maxWidth:66)
            .privacySensitive()
        }
    }

    private func snippet(_ message: String, count: Int) -> some View {
        let prefix = String(message.prefix(count))
        return Text(verbatim:prefix == message ? prefix : prefix + "…")
            .font(.system(size:12,weight:.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize(horizontal:true,vertical:false)
    }
}

private struct ActivityPhrase: View {
    let text: String
    let progress: Bool
    var compact = false
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        let symbol = progress ? "ellipsis.circle" : "waveform"
        Group {
            if dimmed || redaction.contains(.privacy) {
                Image(systemName:symbol).foregroundStyle(.cyan).accessibilityHidden(true)
            } else if compact {
                Text(verbatim:text)
                    .font(.system(size:12,weight:.semibold))
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .frame(maxWidth:66)
                    .privacySensitive()
            } else {
                HStack(alignment:.firstTextBaseline,spacing:7) {
                    Image(systemName:symbol).foregroundStyle(.cyan).accessibilityHidden(true)
                    Text(verbatim:text).font(.subheadline.weight(.medium)).lineLimit(2)
                }
                .frame(maxWidth:.infinity,alignment:.leading)
                .privacySensitive()
            }
        }
        .transaction { $0.animation = nil }
    }
}

private struct LockScreenActivity: View {
    let state: SkydiveAttributes.ContentState
    let stale: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isLuminanceReduced) private var dimmed

    private var backgroundTint: Color {
        if reduceTransparency { return Color(red:0.05,green:0.11,blue:0.18) }
        if dimmed || contrast == .increased { return Color(red:0.05,green:0.11,blue:0.18).opacity(0.90) }
        return .clear
    }

    var body: some View {
        HStack(alignment:.center,spacing:12) {
            Badge(size:36,unread:state.hasUnreadUpdate,chinese:state.chinese == true)
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:6) {
                    Text("SkyPhone").font(.headline)
                    if state.visibleNote != nil {
                        Text(state.title).font(.caption.weight(.semibold))
                    } else if state.sharingActive && state.issue == nil {
                        Image(systemName:"dot.radiowaves.left.and.right")
                            .font(.caption).foregroundStyle(.cyan)
                            .accessibilityLabel(state.label("Sharing screen and microphone", "正在共享屏幕和麦克风"))
                    }
                }
                if let issue = state.issue {
                    Text(state.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(state.displayHint ?? issue.hint).font(.caption).lineLimit(2)
                } else if let note = state.visibleNote {
                    NotePreview(note:note,chinese:state.chinese == true)
                } else if state.showsLinkWarning {
                    Label(state.title,systemImage:"wifi.exclamationmark")
                        .font(.subheadline.weight(.semibold))
                    Text(state.sharingActive
                         ? state.label("Screen and microphone sharing is on", "屏幕和麦克风共享仍开启")
                         : state.label("Waiting for the connection to recover", "正在等待网络恢复"))
                        .font(.caption).lineLimit(2)
                } else if let phrase = state.visibleCaption(isStale:stale) {
                    ActivityPhrase(text:phrase,progress:state.captionIsProgress == true)
                    Text(state.label("Sharing screen and microphone", "正在共享屏幕和麦克风"))
                        .font(.caption).lineLimit(2)
                } else {
                    Text(state.sharingActive ? state.label("Sharing screen and microphone", "正在共享屏幕和麦克风") : state.title)
                        .font(.subheadline).lineLimit(2)
                }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            Image(systemName:"chevron.right").font(.caption.bold()).accessibilityHidden(true)
        }
        .padding(.vertical,14).padding(.horizontal,18)
        .foregroundStyle(.white)
        // Local shadows keep the transparent background readable on a bright
        // wallpaper without drawing another opaque card behind the text.
        .shadow(color:.black.opacity(0.9),radius:1,y:1)
        .shadow(color:.black.opacity(0.55),radius:4)
        .activityBackgroundTint(backgroundTint)
        .activitySystemActionForegroundColor(.white)
        .widgetURL(state.opensReply ? SkydiveAttributes.replyURL : nil)
    }
}

@main struct SkydiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SkydiveAttributes.self) { context in
            LockScreenActivity(state:context.state,stale:context.isStale)
        } dynamicIsland: { context in
            let state = context.state
            let chinese = state.chinese == true
            let phrase = state.visibleCaption(isStale:context.isStale)
            let progress = phrase != nil && state.captionIsProgress == true
            let heading = progress ? state.label("Working", "正在处理") : state.title
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Badge(size:34, unread:state.hasUnreadUpdate, chinese:chinese) }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.opensReply {
                        Link(destination:SkydiveAttributes.replyURL) {
                            Image(systemName:"chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(state.label("Read full reply", "阅读完整回复"))
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing:3) {
                        Text("SkyPhone").font(.headline)
                        Text(heading).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment:.leading,spacing:4) {
                        if let issue = state.issue {
                            Text(state.displayHint ?? issue.hint).font(.subheadline)
                                .lineLimit(3).frame(maxWidth:.infinity,alignment:.leading)
                        } else if let note = state.visibleNote {
                            NotePreview(note:note,chinese:chinese,maxLines:4)
                        } else if state.showsLinkWarning {
                            Label(state.label("Waiting for the connection to recover", "正在等待网络恢复"),
                                  systemImage:"wifi.exclamationmark")
                                .font(.subheadline).frame(maxWidth:.infinity,alignment:.leading)
                        } else if let phrase {
                            ActivityPhrase(text:phrase,progress:progress)
                        }
                    }
                    .padding(.horizontal,8).padding(.bottom,6)
                }
            } compactLeading: {
                Badge(size:22, unread:state.hasUnreadUpdate, chinese:chinese)
            } compactTrailing: {
                Group {
                    if state.issue != nil {
                        Image(systemName:"exclamationmark.circle").foregroundStyle(.orange)
                            .accessibilityLabel(state.title)
                    } else if let note = state.visibleNote {
                        CompactReply(note:note,chinese:chinese)
                    } else if state.showsLinkWarning {
                        Image(systemName:"wifi.exclamationmark").foregroundStyle(.orange)
                            .accessibilityLabel(state.title)
                    } else if let phrase {
                        ActivityPhrase(text:phrase,progress:progress,compact:true)
                    } else if state.sharingActive {
                        Image(systemName:"mic.fill").foregroundStyle(.cyan).accessibilityLabel(state.label("Listening", "正在聆听"))
                    } else if state.phase == .ready {
                        Image(systemName:"ellipsis")
                    } else {
                        Image(systemName:"pause.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth:22,minHeight:22,maxHeight:22)
                .transaction { $0.animation = nil }
            } minimal: {
                if state.issue != nil {
                    Image(systemName:"exclamationmark.circle").foregroundStyle(.orange).accessibilityLabel(state.title)
                } else if state.phase == .paused {
                    Image(systemName:"pause.fill").font(.caption).accessibilityLabel(state.title)
                } else if let note = state.visibleNote {
                    NoteBadge(note:note,chinese:chinese)
                } else if state.showsLinkWarning {
                    Image(systemName:"wifi.exclamationmark").foregroundStyle(.orange)
                        .accessibilityLabel(state.title)
                } else {
                    Badge(size:22, unread:state.hasUnreadUpdate, chinese:chinese)
                }
            }
            .widgetURL(state.opensReply ? SkydiveAttributes.replyURL : nil)
            .keylineTint(.cyan.opacity(0.32))
        }
    }
}
