// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import Translation
import UIKit

// Only explicit text replies belong here. Never save progress, input or diagnostics.
@MainActor @Observable final class ReplyInbox {
    static let shared = ReplyInbox()
    var path: [UUID] = []
    var presented = false
    var review: SavedReply?
    private(set) var items: [SavedReply] = []
    private(set) var storageError = false
    private let file = URL.applicationSupportDirectory.appending(path:"Replies/history.json")
    private let storage = ReplyStorage()
    private var loaded = false
    private var saveTicket: UInt64 = 0

    init() { load() }

    func load() {
        guard !loaded else { return }
        do {
            items = try storage.load(from:file)
            loaded = true
            storageError = false
        } catch CocoaError.fileReadNoSuchFile { loaded = true }
        catch { storageError = true }
    }

    private func save(_ snapshot: [SavedReply]) {
        guard loaded else { return }
        saveTicket &+= 1
        let ticket = saveTicket
        storage.saveAsync(snapshot,to:file) { [weak self] ok in
            Task { @MainActor [weak self] in
                guard let self, self.saveTicket == ticket else { return }
                self.storageError = !ok
            }
        }
    }

    func open(_ id: UUID? = nil) {
        load()
        path = id.map { [$0] } ?? []
        presented = true
    }

    func edit(_ note: SessionNote, live: GlideLive) {
        guard note.kind == .reply else { return }
        let snapshot = SavedReply(id:UUID(),date:Date(),note:note)
        if live.streaming { live.pause() }
        review = snapshot
    }

    func receive(_ entry: SavedReply) {
        load()
        ReplyPipeline.receive(entry,into:&items,persist:{ save($0) })
    }

    func remove(_ offsets: IndexSet) {
        items.remove(atOffsets:offsets)
        save(items)
    }

    func clear() {
        review = nil
        items = []
        path = []
        saveTicket &+= 1
        do {
            try storage.clearSync(file:file)
        } catch { storageError = true; return }
        loaded = true
        storageError = false
    }

}

struct ReplyDraftControls: View {
    let note: SessionNote
    let live: GlideLive
    var body: some View {
        Button {
            ReplyInbox.shared.edit(note,live:live)
        } label: {
            Label(note.draft == true ? skyText("Review draft", "核对草稿") : skyText("Edit & share", "编辑与分享"),
                  systemImage:"square.and.pencil")
                .frame(minHeight:32)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule)
        .accessibilityIdentifier("skyphone.reviewDraft")
        .accessibilityHint(skyText("Pauses sharing before editing.", "编辑前会暂停共享。"))
    }
}

struct ReplyDraftReview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var copied = false
    @State private var opening = false
    @State private var fallback = false
    @State private var translating = false
    let live: GlideLive

    init(note: SessionNote, live: GlideLive) {
        _text = State(initialValue:note.text)
        self.live = live
    }

    private var message: String { text.trimmingCharacters(in:.whitespacesAndNewlines) }

    private func copyMessage() {
        guard !message.isEmpty, !live.streaming else { return }
        UIPasteboard.general.setItems([["public.utf8-plain-text":message]],
            options:[.localOnly:true, .expirationDate:Date().addingTimeInterval(120)])
        copied = true
        fallback = false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text:$text).frame(minHeight:132)
                        .font(.body).lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .privacySensitive().disabled(opening)
                        .accessibilityLabel(skyText("Draft", "回复草稿"))
                        .onChange(of:text) { _,_ in copied = false; fallback = false }
                } footer: {
                    Text(skyText("Check the recipient in WeChat, paste and send yourself. The copy expires in two minutes on this iPhone.",
                                 "请在微信核对联系人，粘贴后自行发送。复制内容仅留在本机，两分钟后过期。"))
                }
                .listRowBackground(SkyReadingSurface())
                Section {
                    Button {
                        copyMessage()
                        opening = true
                    } label: {
                        Label(skyText("Copy and open WeChat", "复制并打开微信"),systemImage:"arrow.up.forward.app")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth:.infinity,minHeight:34)
                    }
                    .buttonStyle(.glass).buttonBorderShape(.capsule)
                    .accessibilityIdentifier("skyphone.copyToWeChat")
                    Button(action:copyMessage) {
                        Label(copied ? skyText("Copied", "已复制") : skyMessage("Copy"),
                              systemImage:copied ? "checkmark" : "doc.on.doc")
                    }
                    ShareLink(item:message) {
                        Label(skyText("Share…", "分享到其他 App…"),systemImage:"square.and.arrow.up")
                    }
                    Button { translating = true } label: {
                        Label(skyText("Translate", "系统翻译"),systemImage:"translate")
                    }.translationPresentation(isPresented:$translating,text:message)
                } footer: {
                    if fallback {
                        Text(skyText("Copied. Open WeChat and paste into the right chat.", "已复制。请打开微信，核对聊天对象后粘贴。"))
                    } else if live.paused {
                        Text(skyText("Sharing is paused. Resume it manually when ready.", "共享已暂停。回来后可手动继续。"))
                    }
                }.disabled(message.isEmpty || opening || live.streaming)
                .listRowBackground(SkyReadingSurface())
            }
            .skyPanel()
            .navigationTitle(skyText("Review reply", "核对回复"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(skyText("Done", "完成")) { dismiss() } }
        }
        .task(id:opening) {
            guard opening else { return }
            defer { opening = false }
            // A local button can open the installed app only. No message, recipient
            // or paste event is ever passed to the app launch service.
            let handoff = PairedLauncher()
            defer { handoff.cancelLaunch() }
            guard live.paused, !live.streaming else { fallback = true; return }
            do {
                let (opened,_) = try await handoff.openApp(.installedApp("微信")) {
                    !Task.isCancelled && live.paused && !live.streaming
                }
                fallback = !opened
            } catch { fallback = true }
        }
        .presentationDetents([.medium,.large])
    }
}

struct ReplyHistory: View {
    let live: GlideLive
    @Bindable var inbox: ReplyInbox
    @State private var confirmClear = false
    @State private var selected: SavedReply?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var actionsLayout: AnyLayout {
        typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:12))
    }

    private var historyBar: some View {
        GlassEffectContainer(spacing:4) {
            HStack(spacing:10) {
                if live.active {
                    if live.streaming {
                        Button { live.pause() } label: {
                            Label(skyMessage("Pause sharing"),systemImage:"pause.fill")
                        }
                    }
                    Button(role:.destructive) { live.stop() } label: {
                        Label(skyMessage("Stop session"),systemImage:"stop.fill")
                    }
                }
                Spacer(minLength:0)
                Button { inbox.presented = false } label: {
                    Label(skyMessage("Done"),systemImage:"checkmark")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass).buttonBorderShape(.capsule)
            .controlSize(.large)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal:false,vertical:true)
        }
        .padding(.horizontal,16).padding(.vertical,10)
    }
    var body: some View {
        NavigationStack(path:$inbox.path) {
            List {
                if inbox.storageError { Text(skyMessage("Couldn’t access saved replies. Unlock this iPhone and try again.")) }
                ForEach(inbox.items) { item in
                    NavigationLink(value:item.id) {
                        VStack(alignment:.leading,spacing:8) {
                            Label {
                                Text(item.date,format:.dateTime.month().day().hour().minute())
                                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            } icon: {
                                Image(systemName:item.note.draft == true ? "square.and.pencil" : "bubble.left")
                                    .font(.caption).foregroundStyle(Color.accentColor)
                            }
                            Text(verbatim:item.note.preview.text).lineSpacing(3)
                                .lineLimit(typeSize.isAccessibilitySize ? 5 : 3).privacySensitive()
                        }.padding(.vertical,8)
                    }
                }.onDelete(perform:inbox.remove)
                .listRowBackground(SkyReadingSurface())
                if !inbox.items.isEmpty {
                    Section {} footer: { Text(skyMessage("The latest 30 replies stay on this iPhone until you delete them or sign out.")) }
                }
            }
            .skyPanel()
            .overlay {
                if inbox.items.isEmpty && !inbox.storageError {
                    ContentUnavailableView {
                        Label(skyMessage("No replies yet"), systemImage:"bubble.left.and.text.bubble.right")
                    } description: {
                        Text(skyMessage("Ask SkyPhone a question during a session. Your answers will appear here."))
                    }
                }
            }
            .navigationTitle(skyMessage("Replies"))
            .toolbar {
                if !inbox.items.isEmpty {
                    ToolbarItem(placement:.topBarLeading) {
                        Button(role:.destructive) { confirmClear = true } label: {
                            Label(skyMessage("Delete all"), systemImage:"trash")
                        }
                    }
                }
            }
            .confirmationDialog(skyMessage("Delete all replies?"),isPresented:$confirmClear,titleVisibility:.visible) {
                Button(skyMessage("Delete all replies"),role:.destructive) { inbox.clear() }
            }
            .navigationDestination(for:UUID.self) { id in
                if let item = inbox.items.first(where:{ $0.id == id }) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:18) {
                            Text(item.date,format:.dateTime.month().day().hour().minute()).font(.subheadline).foregroundStyle(.secondary)
                            if item.note.draft == true && live.streaming {
                                Text(verbatim:item.note.preview.text).privacySensitive()
                            } else {
                                Text(verbatim:item.note.text).textSelection(.enabled).privacySensitive().lineSpacing(4)
                            }
                            if item.note.kind == .reply {
                            Button {
                                if live.streaming { live.pause() }
                                selected = item
                            } label: {
                                Label(skyText("Review and share", "核对与分享"),systemImage:"square.and.pencil")
                            }.buttonStyle(.glass)
                            }
                            if item.note.draft != true {
                            actionsLayout {
                                Button {
                                    UIPasteboard.general.setItems([["public.utf8-plain-text":item.note.text]],options:[.localOnly:true])
                                } label: {
                                    Label(skyMessage("Copy"), systemImage:"doc.on.doc")
                                }
                                ShareLink(item:item.note.text) {
                                    Label(skyText("Share", "分享"), systemImage:"square.and.arrow.up")
                                }
                            }.buttonStyle(.glass).buttonBorderShape(.capsule)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(22)
                    }.skyPanel().navigationTitle(skyMessage("Reply")).navigationBarTitleDisplayMode(.inline)
                    .onAppear {
                        if inbox.items.first?.id == id && live.unreadUpdate == item.note {
                            live.markUpdateRead()
                        }
                    }
                } else {
                    ContentUnavailableView {
                        Label(skyMessage("Reply unavailable"), systemImage:"bubble.left")
                    }
                }
            }
        }
        .sheet(item:$selected) { entry in ReplyDraftReview(note:entry.note,live:live) }
        .safeAreaInset(edge:.bottom) { historyBar }
    }
}
