import Foundation

enum KeyboardPurpose: String, Codable, Sendable {
    case reply, search, prepare, commit, undo
}

// A short-lived, one-way handoff. The keyboard never has to write to an App
// Group or access the network. The app receives no input-field content.
struct KeyboardPacket: Codable, Sendable, Equatable {
    let id: UUID
    let created: Date
    let text: String
    let code: String?
    let purpose: KeyboardPurpose
    let preparationID: UUID?
    static let lifetime: TimeInterval = 12
    static let prepareLifetime: TimeInterval = 7
    static let commitLifetime: TimeInterval = 0.75
    static let draftLifetime: TimeInterval = 60
    static let undoLifetime: TimeInterval = 2

    var ttl: TimeInterval {
        switch purpose {
        case .reply, .search: Self.lifetime
        case .prepare: Self.prepareLifetime
        case .commit: Self.commitLifetime
        case .undo: Self.undoLifetime
        }
    }

    var isDraft: Bool { purpose == .reply || purpose == .prepare }
    var retention: TimeInterval { isDraft ? Self.draftLifetime : ttl }

    static func validCode(_ code: String) -> Bool {
        code.utf8.count == 4 && code.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func validText(_ text: String) -> Bool {
        guard !text.isEmpty, text.utf8.count <= 1600, text.count <= 360,
              text == text.trimmingCharacters(in:.whitespacesAndNewlines) else { return false }
        let lower = text.lowercased()
        guard !["[fill:", "[draft]", "[help]", "[done]", "[[skydive:"].contains(where:{ lower.contains($0) })
        else { return false }
        // Payloads may never supply Return. Reject separators, embedded controls
        // and bidi overrides, but keep emoji and ordinary punctuation.
        return !text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0...31, 127...159, 0x2028...0x202e, 0x2066...0x2069: true
            default: false
            }
        }
    }

    func valid(at now: Date) -> Bool {
        retained(at:now) && now.timeIntervalSince(created) < ttl
    }

    // A receipt may outlive insertion permission. It cannot cause a new fill.
    func retained(at now: Date) -> Bool {
        let age = now.timeIntervalSince(created)
        let linked = switch purpose {
        case .reply, .search: preparationID == nil
        case .prepare: true
        case .commit, .undo: preparationID != nil
        }
        return age >= 0 && age < retention &&
            (purpose == .reply || code != nil) &&
            linked && preparationID != id &&
            code.map(Self.validCode) != false && Self.validText(text)
    }

    func matchesDraft(text: String, code: String?) -> Bool {
        isDraft && (self.code == nil || self.code == code) && self.text.utf8.elementsEqual(text.utf8)
    }

    func confirms(_ original: Self, at now: Date) -> Bool {
        guard preparationID == original.id, created > original.created,
              original.matchesDraft(text:text,code:code), original.retained(at:now),
              valid(at:now) else { return false }
        switch purpose {
        case .commit: return original.purpose == .prepare && original.valid(at:now)
        case .prepare: return original.purpose == .reply || !original.valid(at:created)
        case .undo: return true
        case .reply, .search: return false
        }
    }
}

struct KeyboardBridge: Sendable {
    private let directory: URL?
    private var file: URL? { directory?.appendingPathComponent("reply.json") }
    var available: Bool { directory != nil }

    static func groupID(bundle: String, isKeyboard: Bool) -> String? {
        let suffix = ".keyboard"
        if isKeyboard && !bundle.hasSuffix(suffix) { return nil }
        let parent = isKeyboard ? String(bundle.dropLast(suffix.count)) : bundle
        guard !parent.isEmpty, parent.contains("."), !parent.contains("/") else { return nil }
        return "group." + parent
    }

    init() {
        let app = Bundle.main
        let isKeyboard = app.bundleURL.pathExtension == "appex"
        guard let id = app.bundleIdentifier, let group = Self.groupID(bundle:id,isKeyboard:isKeyboard)
        else { directory = nil; return }
        directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:group)?
            .appendingPathComponent("SkyPhoneKeyboard",isDirectory:true)
    }

    #if SKY_KEYBOARD_TEST
    init(testDirectory: URL?) { directory = testDirectory }
    #endif

    func read(now: Date = Date()) -> KeyboardPacket? {
        guard let file, let data = try? Data(contentsOf:file), data.count <= 8192,
              let packet = try? JSONDecoder().decode(KeyboardPacket.self,from:data),
              packet.retained(at:now) else { return nil }
        return packet
    }

    #if !SKY_KEYBOARD_EXTENSION
    @MainActor @discardableResult
    func offer(text: String, code: String?, created: Date = Date(),
               purpose: KeyboardPurpose = .reply) -> Bool {
        guard var folder = directory, let file else { return false }
        // Replace a still-live preparation atomically. A missing file is an
        // explicit cancellation, including between two keyboard polls.
        let previous = read()
        let link = purpose == .commit || purpose == .undo ||
            (purpose == .prepare && previous?.matchesDraft(text:text,code:code) == true)
        let next = KeyboardPacket(id:UUID(),created:created,text:text,code:code,
                                  purpose:purpose,preparationID:link ? previous?.id : nil)
        let now = Date()
        guard next.valid(at:now),
              !link || previous.map({ next.confirms($0, at:now) }) == true
        else { clear(); return false }
        if !link { clear() }
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            #if os(iOS)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
            try JSONEncoder().encode(next).write(to:file,options:[.atomic,.completeFileProtection])
            #else
            try JSONEncoder().encode(next).write(to:file,options:.atomic)
            #endif
        } catch { clear(); return false }
        let issuedID = next.id
        let remaining = max(0, next.retention - Date().timeIntervalSince(created))
        Task { @MainActor in
            try? await Task.sleep(for:.seconds(remaining))
            guard let data = try? Data(contentsOf:file),
                  let saved = try? JSONDecoder().decode(KeyboardPacket.self,from:data),
                  saved.id == issuedID else { return }
            clear()
        }
        return true
    }

    @MainActor func clear() {
        if let file { try? FileManager.default.removeItem(at:file) }
    }
    #endif
}

// These strings are local comparisons only. The cursor must be at the end of
// exactly our original insertion. Missing/truncated prefixes fail closed.
enum KeyboardDraftCheck {
    static func exact(_ expected: String, before: String?, after: String?, selection: String?) -> Bool {
        guard !expected.isEmpty, let before, after?.isEmpty != false, selection?.isEmpty != false
        else { return false }
        return expected.utf8.elementsEqual(before.utf8)
    }
}

// Only an insertion into an empty ordinary document can retain its code.
// A linked preparation changes the state of that insertion, never its text.
struct KeyboardInputGate {
    enum Field { case denied, plain, send, search }
    enum Result: Equatable { case idle, pending, insert(String), draft, waiting, commit, undo }
    enum Change: Hashable { case textWill, textDid, selectionWill, selectionDid }
    private struct Preparation {
        var packet: KeyboardPacket
        let document: UUID
        let field: Field
        let insertedAt: Date
        var changes: Set<Change> = []
        var rearmedAt: Date?
        var readyAt: Date?
    }

    private var prepared: Preparation?
    var preparation: KeyboardPacket? { prepared?.packet }
    var preparing: Bool { prepared != nil }
    private static let settle: TimeInterval = 0.3
    private(set) var code = String(Int.random(in:1000...9999))
    private var appeared = Date()
    private var consumed: UUID?
    private var waitingFor: UUID?

    mutating func reset(now: Date = Date()) {
        let old = code
        repeat { code = String(Int.random(in:1000...9999)) } while code == old
        appeared = now
        waitingFor = nil
        prepared = nil
    }

    mutating func poll(_ packet: KeyboardPacket?, eligible: Bool, manual: Bool = false,
                       field: Field = .plain, document: UUID? = nil,
                       now: Date = Date()) -> Result {
        guard !preparing else { return .idle }
        guard let packet, packet.id != consumed, packet.created > appeared,
              packet.valid(at:now) else { waitingFor = nil; return .idle }
        let permitted = switch packet.purpose {
        case .reply, .prepare: field == .plain || field == .send
        case .search: field == .plain || field == .search
        case .commit, .undo: false
        }
        guard eligible, permitted, packet.preparationID == nil,
              packet.code == nil || packet.code == code else {
            consumed = packet.id
            appeared = packet.created
            waitingFor = nil
            return .idle
        }
        if packet.code == nil && (!manual || waitingFor != packet.id) {
            waitingFor = packet.id
            return .pending
        }
        consumed = packet.id
        if packet.isDraft, let document {
            prepared = Preparation(packet:packet,document:document,field:field,insertedAt:now)
            waitingFor = nil
        } else {
            reset(now:now)
        }
        return .insert(packet.text)
    }

    // Insertion can itself trigger one text and one selection notification
    // pair. Do not expose "waiting" during that interval. Any later event,
    // repeated notification, or unfinished pair disarms the keyboard.
    mutating func changed(_ change: Change, document: UUID, field: Field,
                          now: Date = Date()) {
        guard var pending = prepared else { return }
        let age = now.timeIntervalSince(pending.insertedAt)
        guard pending.document == document, field == pending.field, pending.readyAt == nil,
              age >= 0, age < Self.settle,
              !(change == .textWill && pending.changes.contains(.textDid)),
              !(change == .selectionWill && pending.changes.contains(.selectionDid)),
              pending.changes.insert(change).inserted
        else { reset(now:now); return }
        prepared = pending
    }

    mutating func advance(_ packet: KeyboardPacket?, document: UUID, field: Field,
                          hasText: Bool, now: Date = Date()) -> Result {
        guard var pending = prepared else { return .idle }
        guard let packet, pending.document == document, field == pending.field,
              pending.packet.code == nil || pending.packet.code == code,
              pending.packet.retained(at:now), now >= pending.insertedAt,
              now.timeIntervalSince(pending.insertedAt) < KeyboardPacket.draftLifetime
        else { reset(now:now); return .idle }
        if packet == pending.packet && packet.text.utf8.elementsEqual(pending.packet.text.utf8) {
            if now.timeIntervalSince(pending.rearmedAt ?? pending.insertedAt) < Self.settle { return .idle }
            let changes = pending.changes
            guard hasText, !changes.contains(.textWill) || changes.contains(.textDid),
                  !changes.contains(.selectionWill) || changes.contains(.selectionDid)
            else { reset(now:now); return .idle }
            if pending.readyAt == nil { pending.readyAt = now; prepared = pending }
            return packet.purpose == .prepare && packet.valid(at:now) ? .waiting : .draft
        }
        guard let ready = pending.readyAt, hasText, packet.created > ready, packet.code == code,
              packet.confirms(pending.packet, at:now) else { reset(now:now); return .idle }
        if packet.purpose == .prepare {
            // Show the intermediate checking state for at least one poll.
            // A commit received before a fresh waiting state cannot authorize Return.
            pending.packet = packet
            pending.readyAt = nil
            pending.rearmedAt = now
            prepared = pending
            return .idle
        }
        // Consume once, before the controller can attempt Return or deletion.
        consumed = packet.id
        reset(now:now)
        if packet.purpose == .undo { return .undo }
        return packet.purpose == .commit && field == .send ? .commit : .idle
    }
}
