import Foundation
#if canImport(Vision) && canImport(CoreGraphics)
import CoreGraphics
import CoreML
import Vision

enum WeChatVision {
    // One immutable, full-resolution snapshot. No image or OCR text is persisted.
    private struct Snapshot: @unchecked Sendable { let image: CGImage }

    // Sample the background as well as the glyphs. A green text label or an
    // adjacent icon alone should not qualify. Crop before drawing so that the
    // buffer's row order cannot swap the top and bottom of the screenshot.
    static func greenBackground(_ image: CGImage, box: CGRect) -> Bool {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let padded = box.insetBy(dx:-min(0.014,box.width*0.22),dy:-min(0.006,box.height*0.33))
        let pixels = CGRect(x:padded.minX*w,y:padded.minY*h,width:padded.width*w,height:padded.height*h).integral
        guard CGRect(x:0,y:0,width:w,height:h).contains(pixels),
              let crop = image.cropping(to:pixels) else { return false }
        let width = 48, height = 24
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,
                                  bytesPerRow:4*width,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info),
              let data = ctx.data else { return false }
        ctx.interpolationQuality = .low
        ctx.draw(crop,in:CGRect(x:0,y:0,width:CGFloat(width),height:CGFloat(height)))
        defer { withExtendedLifetime(ctx) {} }
        let bytes = data.assumingMemoryBound(to:UInt8.self)
        var count = 0, top = 0, bottom = 0
        for y in 0..<height {
            for x in 0..<width {
                let i = 4*(y*width+x)
                let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
                guard bytes[i+3] >= 230, g >= 110, g-r >= 42, g-b >= 36 else { continue }
                count += 1
                if y < 5 { top += 1 }
                if y >= height-5 { bottom += 1 }
            }
        }
        return count >= width*height/2 && min(top,bottom) >= 5*width/2
    }

    static func read(_ image: CGImage) async -> WeChatScreen? {
        guard !Task.isCancelled, image.width >= 320, image.height > image.width else { return nil }
        let snapshot = Snapshot(image:image)
        let job = Task.detached(priority:.userInitiated) { () -> WeChatScreen? in
            guard !Task.isCancelled else { return nil }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans","en-US"]
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.008
            // The host may be running in the background while WeChat is visible.
            do {
                if #available(iOS 17, macOS 14, *) {
                    let stages = try request.supportedComputeStageDevices
                    guard !stages.isEmpty else { return nil }
                    for (stage, devices) in stages {
                        guard let cpu = devices.first(where:{ if case .cpu = $0 { true } else { false } }) else { return nil }
                        request.setComputeDevice(cpu,for:stage)
                    }
                } else {
                    request.usesCPUOnly = true
                }
                try VNImageRequestHandler(cgImage:snapshot.image,options:[:]).perform([request])
            } catch { return nil }
            guard !Task.isCancelled, let results = request.results, !results.isEmpty else { return nil }
            var items: [WeChatScreen.Item] = []
            for observation in results {
                guard let text = observation.topCandidates(1).first else { return nil }
                let b = observation.boundingBox
                let box = CGRect(x:b.minX,y:1 - b.maxY,width:b.width,height:b.height)
                let green = box.midY > 0.12 && box.midY < 0.94 && greenBackground(snapshot.image,box:box)
                items.append(.init(text.string,box,confidence:text.confidence,green:green))
            }
            return WeChatScreen(items:items,aspect:CGFloat(snapshot.image.width)/CGFloat(snapshot.image.height))
        }
        return await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
    }
}
#endif

/// Visual evidence for one portrait frame, not proof of app identity or consent.
/// All boxes and returned points use normalized, top-left screenshot coordinates.
struct WeChatScreen: Sendable {
    struct Item: Sendable {
        let text: String
        let box: CGRect
        let confidence: Float
        let green: Bool

        init(_ text: String, _ box: CGRect, confidence: Float = 1, green: Bool = false) {
            self.text = text
            self.box = box
            self.confidence = confidence
            self.green = green
        }

        var compact: String { text.filter { !$0.isWhitespace } }
        var clear: Bool {
            confidence >= 0.90 && !compact.isEmpty && !compact.contains("…") &&
            !compact.contains("...") && !compact.contains("�")
        }

        // Ignore OCR spacing between Chinese glyphs, but do not turn "1 20"
        // into "120" or "Ann A" into "AnnA".
        static func comparable(_ value: String) -> String {
            var result = ""
            var space = false
            for c in value {
                if c.isWhitespace { space = true; continue }
                if space, let previous = result.last, previous.isASCII && c.isASCII {
                    result.append(" ")
                }
                result.append(c)
                space = false
            }
            return result
        }
    }

    private let items: [Item]
    private let pointHeight: CGFloat

    init(items: [Item], aspect: CGFloat = 390.0/844.0) {
        // Reject malformed geometry instead of dropping a competing result.
        let valid = (0.40...0.61).contains(aspect) && items.allSatisfy {
            !$0.box.isEmpty && $0.box.minX >= 0 && $0.box.minY >= 0 &&
            $0.box.maxX <= 1 && $0.box.maxY <= 1 && (0...1).contains($0.confidence)
        }
        self.items = valid ? items : []
        pointHeight = aspect / 390
    }

    private static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 32 && name == name.trimmingCharacters(in:.whitespacesAndNewlines) &&
        !name.contains(where:{ $0.isNewline }) && !name.contains("…") && !name.contains("...") &&
        !name.hasSuffix(")") && !name.hasSuffix("）")
    }

    // Separate native feed chrome from a comments sheet, live room or dialog.
    // These are visual checks only. The caller must also check app identity.
    var hasVideoFeed: Bool {
        guard keyboardLabel == nil else { return false }
        let blocked = ["直播中","进入直播","直播间","正在直播","连麦","送礼","礼物榜","观看人数",
                       "条评论","全部评论","留下你的评论","说点什么","说两句","友善评论","展开回复",
                       "取消","确定","我知道了","不感兴趣","举报","广告","购买","分享给","评论区"]
        for item in items {
            let label = item.compact
            if blocked.contains(where:{ label.contains($0) }) { return false }
            if ["评论","直播","回复","LIVE","Comments","Cancel","Report"].contains(label) { return false }
        }
        let top = items.filter { $0.clear && (0.045...0.16).contains($0.box.midY) }
        let bottom = items.filter { $0.clear && (0.885...0.987).contains($0.box.midY) }
        guard top.contains(where:{ ["推荐","关注","ForYou","Following"].contains($0.compact) }),
              bottom.contains(where:{ $0.box.midX < 0.24 && ["首页","Home"].contains($0.compact) }),
              bottom.contains(where:{ $0.box.midX > 0.57 && ["消息","我","Inbox","Profile"].contains($0.compact) }) else { return false }
        return true
    }

    // Ephemeral comparison only. A playing video can change all its pixels
    // without a feed switch. Never use pixels alone to certify a swipe.
    var feedMarker: String? {
        guard hasVideoFeed else { return nil }
        let names = items.filter {
            $0.clear && $0.box.minX < 0.22 && $0.box.maxX < 0.85 &&
            (0.58...0.89).contains($0.box.midY) &&
            $0.compact.hasPrefix("@") && $0.compact.count > 1
        }
        if names.count == 1 { return names[0].compact }
        guard names.isEmpty else { return nil }
        let counts = items.filter { item in
            item.clear && (0.87...0.95).contains(item.box.midX) &&
            (0.38...0.85).contains(item.box.midY) && item.box.width <= 0.16 &&
            item.compact.first?.isNumber == true && item.compact.allSatisfy { "0123456789.,万亿KkMm+".contains($0) }
        }.sorted { $0.box.midY < $1.box.midY }
        return counts.count >= 2 ? counts.prefix(3).map(\.compact).joined(separator:"/") : nil
    }

    func supportsVideoHeart(at point: CGPoint) -> Bool {
        guard hasVideoFeed, (0.87...0.95).contains(point.x), (0.31...0.72).contains(point.y) else { return false }
        let rail = items.filter { $0.box.maxX > point.x-0.05 && $0.box.minX < point.x+0.05 }
        guard !rail.contains(where:{
            $0.box.maxY > point.y-18*pointHeight && $0.box.minY < point.y+18*pointHeight
        }) else { return false }
        let counts = rail.filter { item in
            guard item.clear, abs(item.box.midX-point.x) < 0.043,
                  item.box.width <= 0.16, item.box.height <= 19*pointHeight else { return false }
            let value = item.compact
            if value == "赞" { return true }
            guard let first = value.first, first.isASCII && first.isNumber else { return false }
            return value.allSatisfy { "0123456789.,万亿KkMm+".contains($0) }
        }
        return counts.filter { (19...41).contains(($0.box.midY-point.y)/pointHeight) }.count == 1 &&
               counts.filter { (69...131).contains(($0.box.midY-point.y)/pointHeight) }.count == 1
    }

    // Join OCR fragments only on the same baseline. Widely separated labels,
    // overlapping duplicates and low-confidence fragments invalidate that row.
    private func rows(_ words: [Item]) -> [Item] {
        var groups: [[Item]] = []
        for word in words.sorted(by:{ $0.box.midY < $1.box.midY }) {
            if let first = groups.last?.first,
               abs(first.box.midY-word.box.midY) <= min(first.box.height,word.box.height)*0.5 {
                groups[groups.count-1].append(word)
            } else {
                groups.append([word])
            }
        }
        return groups.map { group in
            let ordered = group.sorted { $0.box.minX < $1.box.minX }
            var box = ordered[0].box
            var confidence = ordered[0].confidence
            for part in ordered.dropFirst() {
                let gap = part.box.minX - box.maxX
                confidence = (-0.012...0.055).contains(gap) ? min(confidence,part.confidence) : 0
                box = box.union(part.box)
            }
            return Item(ordered.map(\.text).joined(),box,confidence:confidence,green:ordered.allSatisfy(\.green))
        }
    }

    private var keyboardLabel: Item? {
        let labels = rows(items.filter {
            $0.box.maxX <= 0.43 && (0.65...0.915).contains($0.box.midY)
        }).filter { $0.compact.hasPrefix("SKY") }
        guard labels.count == 1, let key = labels.first, key.clear, key.compact.utf8.count == 7,
              key.compact.dropFirst(3).utf8.allSatisfy({ (48...57).contains($0) }),
              (0.12...0.31).contains(key.box.midX), (0.17...0.42).contains(key.box.width),
              (82...214).contains((1-key.box.midY)/pointHeight),
              (0.014...0.065).contains(key.box.height) else { return nil }
        return key
    }

    var keyboardCode: String? {
        keyboardLabel.map { String($0.compact.dropFirst(3)) }
    }

    private var searchField: Item? {
        let header = items.filter { (0.042...0.12).contains($0.box.midY) }
        let cancel = rows(header.filter { $0.box.midX >= 0.82 })
        let field = rows(header.filter { $0.box.midX < 0.82 })
        guard field.count <= 1 else { return nil }
        let token = field.first
        if let token {
            guard token.clear, token.box.maxX < 0.83 else { return nil }
        }
        if cancel.count == 1, let button = cancel.first, button.clear,
           ["取消","Cancel"].contains(button.compact),
           abs((token?.box.midY ?? button.box.midY) - button.box.midY) <= 0.022 {
            return token ?? Item("",button.box)
        }
        guard cancel.isEmpty, let token, ["微信搜索","搜索微信","SearchWeChat","WeChatSearch"].contains(token.compact) else {
            return nil
        }
        return token
    }

    func matchesSearch(name: String, code: String) -> Bool {
        guard Self.validName(name), keyboardCode == code, let field = searchField else { return false }
        return ["","搜索","Search","微信搜索","搜索微信","SearchWeChat","WeChatSearch"].contains(field.compact)
    }

    func uniqueContact(name: String) -> CGPoint? {
        guard Self.validName(name), let field = searchField, field.box.minX < 0.28,
              Item.comparable(field.text) == Item.comparable(name) else { return nil }
        let transfer = ["文件传输助手","FileTransfer","FileTransferAssistant"].contains(field.compact)
        let body = items.filter { $0.box.minY > field.box.maxY && $0.box.midY < 0.90 }
        let headings = body.filter { $0.box.minX < 0.12 }.sorted { $0.box.minY < $1.box.minY }
        let known = ["联系人","Contacts"] + (transfer ? ["功能","微信功能","最常使用","Functions","TopHits"] : [])
        let sections = headings.filter { known.contains($0.compact) }
        guard sections.count <= 1 else { return nil }
        let contacts = rows(body.filter { $0.box.minX >= 0.12 })
        let hits = contacts.filter { $0.compact == field.compact }
        guard hits.count == 1, let hit = hits.first, hit.clear, hit.box.minX <= 0.30,
              Item.comparable(hit.text) == Item.comparable(name),
              body.filter({ $0.compact == field.compact }).count <= 1,
              hit.box.maxX < 0.91, hit.box.midY < 0.79, hit.box.height >= 0.012 else { return nil }
        if let section = sections.first {
            guard section.clear, hit.box.minY > section.box.maxY,
                  headings.last(where:{ $0.box.midY < hit.box.midY })?.box == section.box else { return nil }
            let end = headings.first(where:{ $0.box.midY > section.box.midY })?.box.minY ?? 0.90
            guard !contacts.contains(where:{ $0.box.minY > section.box.maxY && $0.box.midY < end &&
                $0.box.minX <= 0.30 && (!$0.clear || $0.box.maxX >= 0.91)
            }) else { return nil }
        } else {
            // A standalone system File Transfer result may have no section title.
            guard transfer, hit.box.midY < 0.28, headings.allSatisfy({ $0.box.minY > hit.box.maxY }) else { return nil }
        }
        return CGPoint(x:hit.box.midX,y:hit.box.midY)
    }

    private var chatName: String? {
        let titles = rows(items.filter { (0.044...0.12).contains($0.box.midY) && (0.16...0.84).contains($0.box.midX) })
        guard titles.count == 1, let title = titles.first, title.clear,
              abs(title.box.midX - 0.5) < 0.055, title.box.minX > 0.12, title.box.maxX < 0.88,
              Self.validName(title.text), searchField == nil,
              !["微信","微信团队","群聊","搜索","WeChat","Search","Contacts","公众号","服务通知",
                "支付","微信支付","转账","Transfer","正在输入"].contains(title.compact) else { return nil }
        return Item.comparable(title.text)
    }

    private func keyboardStatus(_ key: Item) -> String? {
        let status = rows(items.filter {
            // Narrow code labels leave space for the status farther left.
            $0.box.minX >= max(0.34,key.box.maxX) && $0.box.minX < 0.86 &&
            (-0.046...0.004).contains($0.box.midY - key.box.midY)
        })
        guard status.count == 1, let state = status.first, state.clear else { return nil }
        return state.compact
    }

    func composerName(code: String) -> String? {
        guard let key = keyboardLabel, key.compact == "SKY" + code, let status = keyboardStatus(key),
              ["输入框为空","我的草稿","等待发送","回车发送"].contains(status) else { return nil }
        return chatName
    }

    // Check matchesComposer on the same frame before considering Return.
    var returnIsSend: Bool {
        guard let key = keyboardLabel, chatName != nil else { return false }
        // If there is any visible right-hand action, it must pass sendButton.
        // Never fall back to Return after an ambiguous or disabled control.
        return keyboardStatus(key) == "回车发送" && !items.contains(where:{
            $0.box.midX > 0.80 && (50...94).contains((key.box.midY-$0.box.midY)/pointHeight)
        })
    }

    func matchesComposer(name: String, text: String?, code: String) -> Bool {
        matchesEditor(name:name,text:text,code:code,allowDraft:false)
    }

    func matchesOwnedDraft(name: String, text: String, code: String) -> Bool {
        matchesEditor(name:name,text:text,code:code,allowDraft:true)
    }

    private func matchesEditor(name: String, text: String?, code: String, allowDraft: Bool) -> Bool {
        guard Self.validName(name), let key = keyboardLabel, composerName(code:code) == Item.comparable(name),
              let status = keyboardStatus(key) else { return false }
        if text == nil {
            guard status == "输入框为空" else { return false }
        } else {
            guard status == "等待发送" || status == "回车发送" || (allowDraft && status == "我的草稿") else { return false }
        }

        // The SKY label is centered ~45 pt inside the 144 pt keyboard. Anchor
        // the final composer line immediately above it, never to message bubbles.
        let lines = rows(items.filter {
            let distance = (key.box.midY - $0.box.midY) / pointHeight
            return (48...165).contains(distance) && (0.105...0.80).contains($0.box.midX)
        })
        guard let bottom = lines.last, (50...94).contains((key.box.midY-bottom.box.midY)/pointHeight) else {
            return text == nil
        }
        guard let text, !text.isEmpty, !text.contains(where:{ $0.isNewline }) else { return false }
        var body = [bottom]
        for line in lines.dropLast().reversed() {
            let next = body[0]
            // Large text can push successive baselines a few points farther
            // apart. Include the whole visible row when comparing the draft.
            let spacing = max(32*pointHeight,min(38*pointHeight,1.5*max(next.box.height,line.box.height)))
            guard next.box.midY - line.box.midY < spacing else { break }
            guard line.box.maxX >= 0.54, abs(line.box.minX-next.box.minX) <= 0.055 else { return false }
            body.insert(line,at:0)
        }
        guard body.count <= 3, body.allSatisfy({
            $0.clear && !$0.green && (0.10...0.30).contains($0.box.minX) && $0.box.maxX <= 0.82 &&
            $0.box.height <= 30 * pointHeight
        }) else { return false }
        return Item.comparable(body.map(\.text).joined()) == Item.comparable(text)
    }

    func sendButton(name: String, text: String, code: String) -> CGPoint? {
        guard matchesComposer(name:name,text:text,code:code), let key = keyboardLabel else { return nil }
        let band = items.filter { (50...94).contains((key.box.midY-$0.box.midY)/pointHeight) }
        // Vision sometimes emits each glyph of the same button separately.
        // Preserve the full text and require green evidence for every fragment.
        let controls = rows(band.filter { $0.box.midX > 0.80 })
        guard controls.count == 1, let button = controls.first, button.clear, button.green,
              ["发送","Send"].contains(Item.comparable(button.text)),
              button.box.minX >= 0.79, button.box.maxX <= 0.99,
              (0.84...0.95).contains(button.box.midX), (0.055...0.15).contains(button.box.width),
              (10...25).contains(button.box.height/pointHeight),
              let line = rows(band.filter { (0.105...0.80).contains($0.box.midX) }).last,
              line.box.maxX < button.box.minX, abs(line.box.midY-button.box.midY) <= 10*pointHeight else { return nil }
        return CGPoint(x:button.box.midX,y:button.box.midY)
    }

    // Exclude keyboard and input bar, requiring positive empty-field evidence
    // whenever a SKY keyboard is visible. An unreadable SKY state is unsafe.
    private func conversation(_ name: String) -> [Item]? {
        guard Self.validName(name), chatName == Item.comparable(name) else { return nil }
        let limit: CGFloat, bottom: CGFloat
        if let key = keyboardLabel {
            guard keyboardStatus(key) == "输入框为空" else { return nil }
            limit = key.box.midY - 100*pointHeight
            bottom = key.box.midY - 42*pointHeight
        } else {
            guard !items.contains(where:{
                $0.box.midY > 0.64 && ($0.compact.hasPrefix("SKY") ||
                    ["输入框为空","我的草稿","等待发送","回车发送","请核对结果","正在撤销"].contains($0.compact))
            }) else { return nil }
            limit = 1 - 88*pointHeight
            bottom = 1
        }
        let words = items.filter { $0.box.midY > 0.12 && $0.box.midY < bottom }
        guard !words.contains(where:{ $0.box.midY >= limit }) else { return nil }
        return words
    }

    // Match the entire most recent right-hand green bubble. A second visible
    // copy, even an incoming one or a low-confidence one, is ambiguous.
    private func lastBubble(_ words: [Item], text: String) -> CGRect? {
        let target = Item.comparable(text)
        guard !target.isEmpty, !text.contains(where:{ $0.isNewline }) else { return nil }
        let lines = rows(words)
        guard let last = lines.last else { return nil }
        var bubble = [last]
        for earlier in lines.dropLast().reversed() {
            let next = bubble[0]
            guard next.box.midY-earlier.box.midY < 32*pointHeight else { break }
            guard earlier.green, abs(earlier.box.minX-next.box.minX) < 0.05 else { return nil }
            bubble.insert(earlier,at:0)
        }
        guard bubble.count <= 3, bubble.allSatisfy({
            $0.clear && $0.green && $0.box.minX >= 0.20 && $0.box.maxX <= 0.88 &&
            (10...30).contains($0.box.height/pointHeight)
        }), bubble[0].box.maxX >= 0.73,
           Item.comparable(bubble.map(\.text).joined()) == target else { return nil }
        let prior = lines.dropLast(bubble.count)
        for i in prior.indices {
            var value = ""
            for row in prior[i...].prefix(3) {
                value += row.text
                if Item.comparable(value) == target { return nil }
            }
        }
        guard !words.contains(where:{ $0.box.midY < bubble[0].box.minY && Item.comparable($0.text) == target }) else { return nil }
        return bubble.dropFirst().reduce(bubble[0].box) { $0.union($1.box) }
    }

    // A pre-existing copy cannot serve as evidence of a newly sent message.
    // Ignore color and OCR confidence here: even an uncertain copy disarms recall.
    func excludesEarlierCopy(text:String, code:String) -> Bool {
        guard let key = keyboardLabel, keyboardCode == code else { return false }
        let target = Item.comparable(text)
        let words = items.filter { $0.box.midY > 0.12 && $0.box.midY < key.box.midY - 95*pointHeight }
        if words.contains(where:{ Item.comparable($0.text) == target }) { return false }
        let lines = rows(words)
        for start in lines.indices {
            var joined = ""
            for word in lines[start...].prefix(3) {
                joined += word.text
                if Item.comparable(joined) == target { return false }
            }
        }
        return true
    }

    func outgoing(name: String, text: String) -> CGPoint? {
        guard let words = conversation(name), let bubble = lastBubble(words,text:text) else { return nil }
        return CGPoint(x:bubble.midX,y:bubble.midY)
    }

    func recallMenu(name: String, text: String) -> CGPoint? {
        guard let words = conversation(name) else { return nil }
        let hits = words.filter { ["撤回","Recall"].contains(Item.comparable($0.text)) }
        guard hits.count == 1, let button = hits.first, button.clear, !button.green,
              (0.045...0.16).contains(button.box.width), (9...24).contains(button.box.height/pointHeight) else { return nil }
        var menu = words.filter { abs($0.box.midY-button.box.midY) < 10*pointHeight }
        let known = ["复制","转发","收藏","删除","多选","引用","翻译","提醒","撤回","搜一搜","编辑","置顶","听一听",
                     "Copy","Forward","Favorite","Delete","Select","Quote","Translate","Recall"]
        // Accept a second row only when it forms the same grid. Do not strip
        // arbitrary chat text, even if one message happens to say “复制”.
        let neighbors = words.filter {
            (32...86).contains(abs($0.box.midY-button.box.midY)/pointHeight) &&
            !$0.green && known.contains($0.compact)
        }
        if let peer = neighbors.first {
            let second = words.filter { abs($0.box.midY-peer.box.midY) < 10*pointHeight }
            guard second.count >= 3,
                  neighbors.allSatisfy({ abs($0.box.midY-peer.box.midY) < 10*pointHeight }),
                  menu.contains(where:{ entry in second.contains(where:{ abs($0.box.midX-entry.box.midX) <= 0.036 }) }) else { return nil }
            menu += second
        }
        guard menu.count >= 3, menu.allSatisfy({
            $0.clear && !$0.green && known.contains($0.compact) &&
            ($0.box == button.box || !$0.box.intersects(button.box))
        }), Set(menu.map(\.compact)).count == menu.count else { return nil }
        let rest = words.filter { part in !menu.contains(where:{ $0.box == part.box }) }
        guard let bubble = lastBubble(rest,text:text) else { return nil }
        guard menu.allSatisfy({ $0.box.maxY < bubble.minY }) ||
              menu.allSatisfy({ $0.box.minY > bubble.maxY }) else { return nil }
        let distance = max(bubble.minY-button.box.midY,button.box.midY-bubble.maxY)/pointHeight
        guard (20...128).contains(distance), menu.contains(where:{
            $0.box.maxX >= bubble.minX-0.06 && $0.box.minX <= bubble.maxX+0.06
        }) else { return nil }
        return CGPoint(x:button.box.midX,y:button.box.midY)
    }

    func recallConfirmation() -> CGPoint? {
        let labels = items.filter { (0.28...0.72).contains($0.box.midY) && (0.12...0.88).contains($0.box.midX) }
        let prompts = ["确定撤回这条消息？","确定撤回这条消息?","确定撤回该消息？","确定撤回该消息?",
                       "撤回这条消息？","撤回这条消息?","Recall this message?"]
        let questions = labels.filter { prompts.contains(Item.comparable($0.text)) }
        guard questions.count == 1, let prompt = questions.first, prompt.clear, !prompt.green,
              abs(prompt.box.midX-0.5) < 0.055 else { return nil }
        let actions = labels.filter { (25...115).contains(($0.box.midY-prompt.box.midY)/pointHeight) }
        guard actions.count == 2,
              let cancel = actions.first(where:{ ["取消","Cancel"].contains($0.compact) }),
              let confirm = actions.first(where:{ ["撤回","Recall"].contains(Item.comparable($0.text)) }),
              confirm.clear, cancel.clear, !confirm.green, !cancel.green,
              (0.20...0.40).contains(cancel.box.midX), (0.60...0.80).contains(confirm.box.midX),
              abs(cancel.box.midY-confirm.box.midY) < 6*pointHeight else { return nil }
        return CGPoint(x:confirm.box.midX,y:confirm.box.midY)
    }

    func recalled(name: String) -> Bool {
        guard let words = conversation(name), let notice = rows(words).last,
              notice.clear, !notice.green, abs(notice.box.midX-0.5) < 0.075,
              (0.15...0.90).contains(notice.box.midY), (9...23).contains(notice.box.height/pointHeight) else { return false }
        return ["你撤回了一条消息","你撤回了一条消息重新编辑","Yourecalledamessage"].contains(notice.compact)
    }
}
