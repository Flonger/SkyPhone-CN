import Foundation

@main struct KeyboardCheck {
    @MainActor static func main() throws {
        let parent = "org.example.skyphone.cn.test.SAMPLETEAM"
        let group = KeyboardBridge.groupID(bundle:parent,isKeyboard:false)
        precondition(group == "group." + parent)
        precondition(group == KeyboardBridge.groupID(bundle:parent + ".keyboard",isKeyboard:true))
        precondition(KeyboardBridge.groupID(bundle:parent + ".activity",isKeyboard:true) == nil)
        let unavailable = KeyboardBridge(testDirectory:nil)
        precondition(!unavailable.available && !unavailable.offer(text:"test",code:nil))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let writer = KeyboardBridge(testDirectory:folder)
        let reader = KeyboardBridge(testDirectory:folder)
        var gate = KeyboardInputGate()
        let old = Date().addingTimeInterval(-1)
        gate.reset(now:old)
        let first = gate.code
        let message = "我晚上七点到，见面聊。🙂"
        func parse(_ text: String) -> SessionNote? {
            SessionNote.ink(["type":"computer.ink","tool":"text1","text":text])
        }
        let reply = parse("[fill:\(first)]" + message)!
        precondition(reply.text == message && reply.inputCode == first && reply.draft == true)
        precondition(reply.forDisplay.inputCode == nil && !reply.preview.text.contains("见面"))
        let data = try JSONEncoder().encode(reply)
        let decoded = try JSONDecoder().decode(SessionNote.self,from:data)
        precondition(decoded.inputCode == nil && decoded == reply.forDisplay)
        precondition(writer.offer(text:reply.text,code:reply.inputCode))
        let offered = reader.read()!
        precondition(gate.poll(offered,eligible:true) == .insert(message))
        precondition(gate.code != first && gate.poll(offered,eligible:true,manual:true) == .idle)
        precondition(reader.read(now:offered.created.addingTimeInterval(12)) == offered)
        precondition(!offered.valid(at:offered.created.addingTimeInterval(12)))
        precondition(reader.read(now:offered.created.addingTimeInterval(60)) == nil)
        precondition(reader.read(now:old) == nil)
        gate.reset(now:old)
        let wrong = gate.code == "7843" ? "1942" : "7843"
        precondition(writer.offer(text:message,code:wrong))
        precondition(gate.poll(reader.read(),eligible:true) == .idle)
        precondition(gate.poll(reader.read(),eligible:true,manual:true) == .idle)
        precondition(writer.offer(text:message,code:gate.code))
        precondition(gate.poll(reader.read(),eligible:false) == .idle)
        precondition(gate.poll(reader.read(),eligible:true) == .idle)
        precondition(writer.offer(text:message,code:gate.code))
        let stale = reader.read()!
        gate.reset(now:stale.created.addingTimeInterval(0.01))
        precondition(gate.poll(stale,eligible:true,now:stale.created.addingTimeInterval(0.05)) == .idle)
        gate.reset(now:old)
        let fallback = parse("[draft]测试一")!
        precondition(fallback.inputCode == nil && fallback.draft == true)
        precondition(writer.offer(text:fallback.text,code:nil))
        precondition(gate.poll(reader.read(),eligible:true) == .pending)
        precondition(writer.offer(text:"测试二",code:nil))
        precondition(gate.poll(reader.read(),eligible:true,manual:true) == .pending)
        precondition(gate.poll(reader.read(),eligible:true,manual:true) == .insert("测试二"))
        precondition(gate.poll(reader.read(),eligible:true,manual:true) == .idle)
        writer.clear()
        precondition(reader.read() == nil)
        for bad in ["", " \n", "回车\r发送", "A\u{2028}B", "字\u{202e}串", "[help] 请点击",
                    "[[skydive:open:Demo]]", "[fill:1234]test", String(repeating:"行",count:361)] {
            precondition(!writer.offer(text:bad,code:"1234"))
        }
        for bad in ["[fill:111]字","[fill:11111]字","[fill:１２３４]字","[fill:1x00]字",
                    "[fill:0000]", "[fill:1000]x\ny", "[fill:1000]x\u{0}y"] {
            precondition(parse(bad) == nil)
        }
        for plain in ["你好","[help]哪一个？","[done]完成","[draft]下午见"] {
            precondition(parse(plain)?.inputCode == nil)
        }
        precondition(SessionNote.ink(["type":"computer.text","tool":"text1","text":"[fill:1234]abc"]) == nil)
        checkHandshake(writer, reader)
        checkDraft(writer, reader)
        print("Offline keyboard: Chinese, focus, search, two-stage confirmation, undo, cancellation, timeout and manual fallback passed")
    }

    @MainActor private static func checkHandshake(_ writer: KeyboardBridge, _ reader: KeyboardBridge) {
        let message = "晚上七点见，咖啡馆 Café。"
        let contact = "陈小云"
        let doc = UUID()
        let start = Date().addingTimeInterval(-1)
        func at(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var gate = KeyboardInputGate()
        gate.reset(now:at(-1))
        let code = gate.code
        for purpose in [KeyboardPurpose.search, .prepare, .commit, .undo] {
            precondition(!writer.offer(text:message, code:nil, purpose:purpose))
            precondition(!writer.offer(text:message + "\n", code:code, purpose:purpose))
        }
        precondition(!writer.offer(text:message, code:code, purpose:.commit))
        precondition(writer.offer(text:contact, code:code, created:start, purpose:.search))
        let search = reader.read()!
        for field in [KeyboardInputGate.Field.search, .plain, .denied, .send] {
            var copy = gate
            let permitted = field == .search || field == .plain
            let result = copy.poll(search, eligible:true, field:field, document:doc, now:at(0.01))
            precondition(result == (permitted ? .insert(contact) : .idle))
            precondition(!copy.preparing)
            precondition(copy.poll(search, eligible:true, field:.plain, document:doc, now:at(0.02)) == .idle)
        }
        precondition(writer.offer(text:message, code:code, created:start, purpose:.prepare))
        let prepare = reader.read()!
        var stalePrepare = gate
        precondition(stalePrepare.poll(prepare, eligible:true, field:.send, document:doc, now:at(7)) == .idle)
        precondition(!stalePrepare.preparing)
        var plain = gate
        precondition(plain.poll(prepare, eligible:true, field:.plain, document:doc, now:at(0.01)) == .insert(message))
        precondition(plain.preparing && plain.code == code)
        precondition(plain.advance(prepare, document:doc, field:.plain, hasText:true, now:at(0.4)) == .waiting)
        var denied = gate
        precondition(denied.poll(prepare, eligible:true, field:.search, document:doc, now:at(0.01)) == .idle)
        precondition(!denied.preparing)
        var notEmpty = gate
        precondition(notEmpty.poll(prepare, eligible:false, field:.send, document:doc, now:at(0.01)) == .idle)
        precondition(!notEmpty.preparing)
        precondition(gate.poll(prepare, eligible:true, field:.send, document:doc, now:at(0.01)) == .insert(message))
        precondition(gate.preparing && gate.code == code)
        var repeated = gate
        repeated.changed(.textDid, document:doc, field:.send, now:at(0.02))
        repeated.changed(.textDid, document:doc, field:.send, now:at(0.03))
        precondition(!repeated.preparing)
        var incomplete = gate
        incomplete.changed(.selectionWill, document:doc, field:.send, now:at(0.03))
        precondition(incomplete.advance(prepare, document:doc, field:.send, hasText:true, now:at(0.4)) == .idle)
        precondition(!incomplete.preparing)
        for change in [KeyboardInputGate.Change.textWill, .selectionWill, .textDid, .selectionDid] {
            gate.changed(change, document:doc, field:.send, now:at(0.04))
        }
        precondition(gate.advance(prepare, document:doc, field:.send, hasText:true, now:at(0.1)) == .idle)
        precondition(gate.preparing)
        var notReady = gate
        precondition(gate.advance(prepare, document:doc, field:.send, hasText:true, now:at(0.4)) == .waiting)
        precondition(gate.advance(prepare, document:doc, field:.send, hasText:true, now:at(0.5)) == .waiting)
        precondition(gate.code == code)
        let ready = gate
        precondition(writer.offer(text:message, code:code, created:at(0.95), purpose:.commit))
        let commit = reader.read()!
        precondition(commit.preparationID == prepare.id && commit.id != prepare.id)
        precondition(commit.valid(at:at(1.0)) && !commit.valid(at:at(1.71)))
        precondition(gate.advance(commit, document:doc, field:.send, hasText:true, now:at(1)) == .commit)
        precondition(!gate.preparing && gate.code != code)
        precondition(gate.advance(commit, document:doc, field:.send, hasText:true, now:at(1.1)) == .idle)
        precondition(gate.poll(commit, eligible:true, field:.send, document:doc, now:at(1.1)) == .idle)
        precondition(notReady.advance(commit, document:doc, field:.send, hasText:true, now:at(1)) == .idle)
        precondition(plain.advance(commit, document:doc, field:.plain, hasText:true, now:at(1)) == .idle)
        precondition(!plain.preparing)
        precondition(!writer.offer(text:message, code:code, purpose:.commit))
        for change in [KeyboardInputGate.Change.textWill, .textDid, .selectionWill, .selectionDid] {
            var edited = ready
            edited.changed(change, document:doc, field:.send, now:at(0.6))
            precondition(!edited.preparing)
            precondition(edited.advance(commit, document:doc, field:.send, hasText:true, now:at(1)) == .idle)
        }
        func reject(_ packet: KeyboardPacket?, id: UUID, field: KeyboardInputGate.Field = .send,
                    hasText: Bool = true, time: TimeInterval = 1) {
            var copy = ready
            precondition(copy.advance(packet, document:id, field:field, hasText:hasText, now:at(time)) == .idle)
            precondition(!copy.preparing)
            precondition(copy.advance(commit, document:doc, field:.send, hasText:true, now:at(1.1)) == .idle)
        }
        reject(nil, id:doc)
        reject(commit, id:UUID())
        reject(commit, id:doc, field:.plain)
        reject(commit, id:doc, hasText:false)
        reject(commit, id:doc, time:1.71)
        var expired = ready
        precondition(expired.advance(prepare, document:doc, field:.send, hasText:true, now:at(7)) == .draft)
        precondition(expired.code == code && expired.preparing)
        reject(prepare, id:doc, time:60)
        let other = code == "1234" ? "4321" : "1234"
        for bad in [
            KeyboardPacket(id:UUID(), created:at(0.95), text:message, code:other, purpose:.commit, preparationID:prepare.id),
            KeyboardPacket(id:UUID(), created:at(0.95), text:message, code:code, purpose:.commit, preparationID:UUID()),
            KeyboardPacket(id:UUID(), created:at(0.95), text:message, code:code, purpose:.commit, preparationID:nil),
            KeyboardPacket(id:UUID(), created:at(0.95), text:contact, code:code, purpose:.commit, preparationID:prepare.id),
            KeyboardPacket(id:UUID(), created:at(0.95), text:message.decomposedStringWithCanonicalMapping,
                           code:code, purpose:.commit, preparationID:prepare.id),
            KeyboardPacket(id:UUID(), created:at(0.35), text:message, code:code, purpose:.commit, preparationID:prepare.id)
        ] { reject(bad, id:doc) }
        precondition(writer.offer(text:message, code:code, purpose:.prepare))
        writer.clear()
        precondition(!writer.offer(text:message, code:code, purpose:.commit))
        precondition(writer.offer(text:message, code:code, created:start, purpose:.prepare))
        precondition(!writer.offer(text:contact, code:code, purpose:.commit))
        precondition(reader.read() == nil)
    }

    @MainActor private static func checkDraft(_ writer: KeyboardBridge, _ reader: KeyboardBridge) {
        let text = "晚点见 Café！👋🏻"
        let doc = UUID()
        let start = Date().addingTimeInterval(-10)
        func at(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var initial = KeyboardInputGate()
        initial.reset(now:at(-1))
        let code = initial.code
        let wrong = code == "1234" ? "5678" : "1234"
        precondition(!writer.offer(text:text,code:code,purpose:.undo))
        precondition(writer.offer(text:text,code:code,created:start))
        let receipt = reader.read()!
        var late = initial
        precondition(late.poll(receipt,eligible:true,field:.plain,document:doc,now:at(12)) == .idle)
        var gate = initial
        precondition(gate.poll(receipt,eligible:true,field:.plain,document:doc,now:at(0.1)) == .insert(text))
        precondition(gate.advance(receipt,document:doc,field:.plain,hasText:true,now:at(1)) == .draft)
        precondition(gate.code == code)
        var original = gate
        precondition(writer.offer(text:text,code:code,created:at(9.95),purpose:.prepare))
        let rearm = reader.read()!
        precondition(rearm.preparationID == receipt.id)
        precondition(gate.advance(rearm,document:doc,field:.plain,hasText:true,now:at(10)) == .idle)
        precondition(gate.advance(rearm,document:doc,field:.plain,hasText:true,now:at(10.2)) == .idle)
        precondition(gate.advance(rearm,document:doc,field:.plain,hasText:true,now:at(10.4)) == .waiting)
        let duplicate = KeyboardPacket(id:UUID(),created:at(11),text:text,code:code,purpose:.prepare,preparationID:rearm.id)
        precondition(!duplicate.confirms(rearm, at:at(11.2)))
        let renew = KeyboardPacket(id:UUID(),created:at(17.1),text:text,code:code,purpose:.prepare,preparationID:rearm.id)
        precondition(renew.confirms(rearm, at:at(17.2)))
        precondition(gate.code == code && gate.preparing)
        var fresh = initial
        precondition(fresh.poll(rearm,eligible:true,field:.plain,document:doc,now:at(10)) == .idle)
        precondition(gate.advance(rearm,document:doc,field:.plain,hasText:true,now:at(17)) == .draft)
        let timedUndo = KeyboardPacket(id:UUID(),created:at(17.1),text:text,code:code,purpose:.undo,preparationID:rearm.id)
        precondition(gate.advance(timedUndo,document:doc,field:.plain,hasText:true,now:at(17.2)) == .undo)
        precondition(gate.advance(timedUndo,document:doc,field:.plain,hasText:true,now:at(17.3)) == .idle)
        precondition(!gate.preparing && gate.code != code)
        let other = KeyboardPacket(id:UUID(),created:at(2),text:text,code:wrong,purpose:.undo,preparationID:receipt.id)
        precondition(original.advance(other,document:doc,field:.plain,hasText:true,now:at(2.1)) == .idle)
        precondition(!original.preparing)
        writer.clear()
        precondition(writer.offer(text:text,code:nil,created:start))
        let manual = reader.read()!
        var confirmed = initial
        precondition(confirmed.poll(manual,eligible:true,field:.send,document:doc,now:at(0.1)) == .pending)
        precondition(confirmed.poll(manual,eligible:true,manual:true,field:.send,document:doc,now:at(0.2)) == .insert(text))
        precondition(confirmed.advance(manual,document:doc,field:.send,hasText:true,now:at(1)) == .draft)
        var sendExisting = confirmed
        let stage = KeyboardPacket(id:UUID(),created:at(13),text:text,code:code,purpose:.prepare,preparationID:manual.id)
        precondition(sendExisting.advance(stage,document:doc,field:.send,hasText:true,now:at(13.2)) == .idle)
        var premature = sendExisting
        let early = KeyboardPacket(id:UUID(),created:at(13.3),text:text,code:code,purpose:.commit,preparationID:stage.id)
        precondition(premature.advance(early,document:doc,field:.send,hasText:true,now:at(13.4)) == .idle)
        precondition(!premature.preparing)
        precondition(sendExisting.advance(stage,document:doc,field:.send,hasText:true,now:at(13.6)) == .waiting)
        let commit = KeyboardPacket(id:UUID(),created:at(14),text:text,code:code,purpose:.commit,preparationID:stage.id)
        precondition(sendExisting.advance(commit,document:doc,field:.send,hasText:true,now:at(14.2)) == .commit)
        precondition(sendExisting.advance(commit,document:doc,field:.send,hasText:true,now:at(14.3)) == .idle)
        precondition(writer.offer(text:text,code:code,created:at(9.95),purpose:.undo))
        let undo = reader.read()!
        precondition(undo.preparationID == manual.id)
        for failure in 0...6 {
            var copy = confirmed
            if failure == 0 { copy.changed(.textWill, document:doc, field:.send, now:at(3)) }
            if failure == 1 { copy.reset(now:at(3)) }
            if failure == 2 { copy.changed(.selectionDid, document:doc, field:.send, now:at(3)) }
            let result = copy.advance(failure == 3 ? nil : undo,document:failure == 4 ? UUID() : doc,
                                      field:.send,hasText:failure != 5,now:at(failure == 6 ? 12 : 10))
            precondition(result == .idle && !copy.preparing)
        }
        precondition(confirmed.advance(undo,document:doc,field:.send,hasText:true,now:at(10)) == .undo)
        precondition(!writer.offer(text:text,code:code,purpose:.undo))
        precondition(KeyboardDraftCheck.exact(text,before:text,after:nil,selection:nil))
        precondition(KeyboardDraftCheck.exact(text,before:text,after:"",selection:""))
        precondition(!KeyboardDraftCheck.exact(text,before:nil,after:nil,selection:nil))
        precondition(!KeyboardDraftCheck.exact(text,before:text,after:"x",selection:nil))
        precondition(!KeyboardDraftCheck.exact(text,before:text,after:nil,selection:"x"))
        precondition(!KeyboardDraftCheck.exact(text,before:"x" + text,after:nil,selection:nil))
        precondition(!KeyboardDraftCheck.exact(text,before:text.decomposedStringWithCanonicalMapping,after:nil,selection:nil))
        var prefix = text
        while !prefix.isEmpty {
            let previous = prefix
            prefix.removeLast()
            precondition(!KeyboardDraftCheck.exact(prefix,before:previous,after:nil,selection:nil))
            precondition(KeyboardDraftCheck.exact(prefix,before:prefix,after:nil,selection:nil) == !prefix.isEmpty)
        }
    }
}
