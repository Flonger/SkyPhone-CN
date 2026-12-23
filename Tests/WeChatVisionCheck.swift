import Foundation
#if canImport(Vision) && canImport(CoreGraphics)
import CoreGraphics
#endif

// Synthetic OCR only. No camera, phone, conversation or contact data is needed.
@main struct WeChatVisionCheck {
    typealias Item = WeChatScreen.Item
    static func word(_ text: String, _ x: CGFloat, _ y: CGFloat,
                     _ width: CGFloat = 0.12, _ confidence: Float = 1, green: Bool = false) -> Item {
        Item(text, CGRect(x:x,y:y-0.01,width:width,height:0.02), confidence:confidence, green:green)
    }
    static func screen(_ words: [Item]) -> WeChatScreen { WeChatScreen(items:words) }

    #if canImport(Vision) && canImport(CoreGraphics)
    static func backgroundChecks() {
        // Draw two small rectangles at different heights on a white canvas.
        // Coordinates of the sampled OCR boxes are top-left, unlike CGContext.
        let ctx = CGContext(data:nil,width:400,height:800,bitsPerComponent:8,bytesPerRow:1600,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray:1,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:400,height:800))
        ctx.setFillColor(red:0.04,green:0.76,blue:0.38,alpha:1)
        ctx.fill(CGRect(x:320,y:200,width:72,height:40))
        ctx.setFillColor(red:0.58,green:0.93,blue:0.41,alpha:1)
        ctx.fill(CGRect(x:220,y:460,width:120,height:40))
        ctx.setFillColor(gray:0.12,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:200,height:800))
        ctx.setFillColor(red:0.20,green:0.68,blue:0.36,alpha:1)
        ctx.fill(CGRect(x:20,y:200,width:72,height:40))
        let image = ctx.makeImage()!
        precondition(WeChatVision.greenBackground(image,box:CGRect(x:0.84,y:0.715,width:0.10,height:0.02)))
        precondition(WeChatVision.greenBackground(image,box:CGRect(x:0.60,y:0.39,width:0.20,height:0.02)))
        precondition(WeChatVision.greenBackground(image,box:CGRect(x:0.09,y:0.715,width:0.10,height:0.02)))
        precondition(!WeChatVision.greenBackground(image,box:CGRect(x:0.84,y:0.265,width:0.10,height:0.02)))
        precondition(!WeChatVision.greenBackground(image,box:CGRect(x:0.09,y:0.265,width:0.10,height:0.02)))
    }
    #endif

    static func main() {
        let code = word("SKY 1234",0.055,0.81,0.32)
        let cancel = word("取消",0.86,0.085,0.10)
        let placeholder = word("搜索",0.12,0.085)
        let name = "测试甲"
        let title = word(name,0.435,0.087,0.13)
        let query = word(name,0.12,0.085)
        let section = word("联系人",0.04,0.17)
        let row = word("测 试甲",0.185,0.235,0.14)
        let search = [query,cancel,section,row,code]
        let empty = word("输入框为空",0.42,0.797,0.20)
        let pending = word("等待发送",0.42,0.797,0.18)
        let message = "晚上七点到"
        let line = word("晚 上七点到",0.15,0.727,0.22)
        let ready = [title,code,pending,line]

        let tabs = [word("推荐",0.62,0.089,0.09),word("首页",0.055,0.94,0.09),word("我",0.88,0.94,0.04)]
        let counts = [word("12.3万",0.85,0.549,0.12),word("428",0.87,0.631,0.08)]
        let feed = tabs + counts
        let heart = CGPoint(x:0.91,y:0.515)
        precondition(screen(feed).hasVideoFeed && screen(feed).supportsVideoHeart(at:heart))
        precondition(!screen(counts).hasVideoFeed)
        precondition(screen(feed).feedMarker == "12.3万/428")
        precondition(screen(counts).feedMarker == nil)
        precondition(screen(feed + [word("@测试",0.07,0.79)]).feedMarker == "@测试")
        precondition(screen(feed + [word("取消",0.21,0.42)]).feedMarker == nil)
        precondition(!screen(tabs).supportsVideoHeart(at:heart))
        precondition(!screen(feed).supportsVideoHeart(at:CGPoint(x:0.91,y:0.43)))
        for obstacle in [word("直播中",0.07,0.17),word("342条评论",0.37,0.43),word("取消",0.25,0.65),
                         word("评论",0.45,0.46),word("遮挡",0.86,0.516,0.10),code] {
            precondition(!screen(feed + [obstacle]).supportsVideoHeart(at:heart))
        }

        precondition(screen([code]).keyboardCode == "1234")
        precondition(screen([word("SKY",0.055,0.81,0.12),word("12 34",0.19,0.811,0.18)]).keyboardCode == "1234")
        precondition(screen([word("SKY 1234",0.08,0.34,0.33)]).keyboardCode == nil)
        precondition(screen([word("SKY 12O4",0.055,0.81,0.32)]).keyboardCode == nil)
        precondition(screen([word("SKY １２３４",0.055,0.81,0.32)]).keyboardCode == nil)
        precondition(screen([word("SKY 1234",0.055,0.81,0.32,0.6)]).keyboardCode == nil)
        precondition(screen([code,word("SKY 5678",0.055,0.87,0.32)]).keyboardCode == nil)
        precondition(screen([placeholder,cancel,code]).matchesSearch(name:name,code:"1234"))
        precondition(screen([word("微信搜索",0.34,0.085,0.23),code]).matchesSearch(name:name,code:"1234"))
        precondition(!screen([placeholder,code]).matchesSearch(name:name,code:"1234"))
        precondition(!screen([placeholder,cancel,code]).matchesSearch(name:name,code:"1235"))
        precondition(!screen(search).matchesSearch(name:name,code:"1234"))
        precondition(!screen([query,cancel,code]).matchesSearch(name:name,code:"1234"))

        guard let hit = screen(search).uniqueContact(name:name) else { fatalError("Missing unique contact") }
        precondition(abs(hit.x-0.255) < 0.001 && abs(hit.y-0.235) < 0.001)
        precondition(screen(search).uniqueContact(name:"测试") == nil)
        precondition(screen(search + [word(name,0.18,0.32)]).uniqueContact(name:name) == nil)
        precondition(screen(search + [word("测试…",0.18,0.32)]).uniqueContact(name:name) == nil)
        precondition(screen(search + [word("遮挡",0.21,0.235)]).uniqueContact(name:name) == nil)
        precondition(screen(search + [word("聊天记录",0.05,0.21)]).uniqueContact(name:name) == nil)
        precondition(screen([query,cancel,word("群聊",0.05,0.17),row]).uniqueContact(name:name) == nil)
        precondition(screen([query,cancel,section,word("测试甲…",0.185,0.235)]).uniqueContact(name:name) == nil)
        precondition(screen([query,cancel,section,word(name,0.185,0.235,0.14,0.69)]).uniqueContact(name:name) == nil)
        let transfer = "文件传输助手"
        let system = [word(transfer,0.11,0.085,0.26),cancel,word(transfer,0.19,0.235,0.26)]
        precondition(screen(system).uniqueContact(name:transfer) != nil)
        precondition(screen(system + [word("微信功能",0.04,0.17)]).uniqueContact(name:transfer) != nil)
        precondition(screen(system + [word("聊天记录",0.04,0.17)]).uniqueContact(name:transfer) == nil)

        precondition(screen([title,code,empty]).matchesComposer(name:name,text:nil,code:"1234"))
        precondition(!screen([title,code,empty,line]).matchesComposer(name:name,text:nil,code:"1234"))
        let settling = screen([title,code,word("正在核对",0.42,0.797,0.18),line])
        precondition(settling.keyboardCode == "1234")
        precondition(!settling.matchesComposer(name:name,text:message,code:"1234"))
        precondition(screen(ready).matchesComposer(name:name,text:message,code:"1234"))
        precondition(!screen(ready).matchesComposer(name:name,text:nil,code:"1234"))
        precondition(!screen(ready).matchesComposer(name:name,text:message,code:"4567"))
        precondition(!screen(ready).matchesComposer(name:"测试乙",text:message,code:"1234"))
        precondition(!screen(ready).matchesComposer(name:name,text:"晚上八点到",code:"1234"))
        precondition(!screen([title,code,pending,word("1 20",0.15,0.727)]).matchesComposer(name:name,text:"120",code:"1234"))
        precondition(!screen(ready + [word("遮挡",0.21,0.727)]).matchesComposer(name:name,text:message,code:"1234"))
        precondition(!screen([title,code,pending,word(message,0.15,0.637)]).matchesComposer(name:name,text:message,code:"1234"))
        precondition(!screen([title,code,pending,word(message,0.55,0.727)]).matchesComposer(name:name,text:message,code:"1234"))
        precondition(!screen([word("测试甲…",0.435,0.087),code,pending,line]).matchesComposer(name:name,text:message,code:"1234"))
        let wrapped = [title,code,pending,word("我已经出发，预计",0.15,0.702,0.52),line]
        precondition(screen(wrapped).matchesComposer(name:name,text:"我已经出发，预计晚上七点到",code:"1234"))
        precondition(!screen(wrapped).matchesComposer(name:name,text:message,code:"1234"))
        let large = Item("我已经出发，预计",CGRect(x:0.15,y:0.672,width:0.54,height:0.029))
        let largeEditor = screen(ready + [large])
        precondition(largeEditor.matchesComposer(name:name,text:"我已经出发，预计晚上七点到",code:"1234"))
        precondition(!largeEditor.matchesComposer(name:name,text:message,code:"1234"))
        precondition(!WeChatScreen(items:ready,aspect:1.8).matchesComposer(name:name,text:message,code:"1234"))
        let draft = [title,code,word("我的草稿",0.42,0.797,0.18),line]
        let enter = [title,code,word("回车发送",0.42,0.797,0.18),line]
        let button = word("发送",0.85,0.727,0.09,green:true)
        let splitButton = [word("发",0.85,0.727,0.04,green:true),word("送",0.90,0.727,0.04,green:true)]
        precondition(screen(ready + splitButton).sendButton(name:name,text:message,code:"1234") != nil)
        let partial = [splitButton[0],word("送",0.90,0.727,0.04)]
        precondition(screen(ready + partial).sendButton(name:name,text:message,code:"1234") == nil)
        precondition(screen(draft).composerName(code:"1234") == name)
        precondition(screen(draft).composerName(code:"4321") == nil)
        precondition(screen([word("测试甲(3)",0.40,0.087,0.20),code,empty]).composerName(code:"1234") == nil)
        precondition(screen(draft).matchesOwnedDraft(name:name,text:message,code:"1234"))
        precondition(!screen(draft).matchesOwnedDraft(name:name,text:"晚上八点到",code:"1234"))
        precondition(!screen(draft).matchesComposer(name:name,text:message,code:"1234"))
        precondition(screen(enter).returnIsSend && !screen(ready).returnIsSend)
        precondition(!screen(enter + [word("取消发送",0.84,0.727,0.13)]).returnIsSend)
        precondition(!screen(enter + [pending]).returnIsSend)
        precondition(screen(draft + [button]).sendButton(name:name,text:message,code:"1234") == nil)
        for state in [ready,enter] {
            precondition(screen(state).matchesOwnedDraft(name:name,text:message,code:"1234"))
            precondition(screen(state + [button]).sendButton(name:name,text:message,code:"1234") != nil)
            precondition(screen(state + [button]).sendButton(name:name,text:message,code:"1235") == nil)
            precondition(screen(state + [button]).sendButton(name:"甲",text:message,code:"1234") == nil)
            precondition(screen(state + [button]).sendButton(name:name,text:"晚上八点到",code:"1234") == nil)
            for bad in [word("发送",0.85,0.727,0.09),word("取消发送",0.85,0.727,0.09,green:true),
                        word("转账",0.85,0.727,0.09,green:true),word("发送",0.85,0.64,0.09,green:true),
                        word("发送",0.85,0.727,0.09,0.63,green:true),word("发送",0.56,0.727,0.09,green:true)] {
                precondition(screen(state + [bad]).sendButton(name:name,text:message,code:"1234") == nil)
            }
        }

        let bubble = word(message,0.58,0.58,0.22,green:true)
        let sent = [title,bubble]
        precondition(screen(ready).excludesEarlierCopy(text:message,code:"1234"))
        precondition(!screen(ready + [bubble]).excludesEarlierCopy(text:message,code:"1234"))
        precondition(!screen(ready + [word(message,0.3,0.45,0.16,0.62)]).excludesEarlierCopy(text:message,code:"1234"))
        precondition(screen(sent).outgoing(name:name,text:message) != nil)
        precondition(screen(sent + [code,empty]).outgoing(name:name,text:message) != nil)
        precondition(screen(sent + [code,empty,line]).outgoing(name:name,text:message) == nil)
        precondition(screen(sent + [word("未发送文字",0.17,0.96)]).outgoing(name:name,text:message) == nil)
        precondition(screen(draft + [bubble]).outgoing(name:name,text:message) == nil)
        precondition(screen(sent).outgoing(name:"测试乙",text:message) == nil)
        precondition(screen(sent + [word(message,0.20,0.34,0.22)]).outgoing(name:name,text:message) == nil)
        precondition(screen(sent + [word("新的回复",0.20,0.65,0.20)]).outgoing(name:name,text:message) == nil)
        precondition(screen([title,word(message,0.58,0.58,0.22)]).outgoing(name:name,text:message) == nil)
        precondition(screen([title,word(message,0.20,0.58,0.22,green:true)]).outgoing(name:name,text:message) == nil)
        let menu = [word("复制",0.32,0.51,0.08),word("删除",0.48,0.51,0.08),word("撤回",0.64,0.51,0.08)]
        guard let recall = screen(sent + menu).recallMenu(name:name,text:message) else { fatalError("Missing recall action") }
        precondition(abs(recall.x-0.68) < 0.001 && abs(recall.y-0.51) < 0.001)
        precondition(screen(sent + [menu[2]]).recallMenu(name:name,text:message) == nil)
        precondition(screen(sent + menu).recallMenu(name:name,text:"别的消息") == nil)
        precondition(screen([title] + menu).recallMenu(name:name,text:message) == nil)
        precondition(screen([bubble] + menu).recallMenu(name:name,text:message) == nil)
        precondition(screen(sent + menu + [word("撤回",0.20,0.51,0.08)]).recallMenu(name:name,text:message) == nil)
        let firstRow = [word("转发",0.32,0.44,0.08),word("引用",0.48,0.44,0.08),word("收藏",0.64,0.44,0.08)]
        precondition(screen(sent + firstRow + [menu[2]]).recallMenu(name:name,text:message) == recall)
        let below = [word("转发",0.32,0.64,0.08),word("引用",0.48,0.64,0.08),word("收藏",0.64,0.64,0.08)]
        precondition(screen(sent + below + [word("撤回",0.64,0.71,0.08)]).recallMenu(name:name,text:message) != nil)
        precondition(screen(sent + firstRow + [menu[2],word("转账",0.2,0.44,0.08)]).recallMenu(name:name,text:message) == nil)
        let prompt = [word("确定撤回这条消息？",0.295,0.45,0.41),word("取消",0.25,0.54,0.10)]
        let confirm = word("撤回",0.65,0.54,0.10)
        precondition(screen(prompt + [confirm]).recallConfirmation() != nil)
        precondition(screen(prompt + [word("删除",0.65,0.54,0.10)]).recallConfirmation() == nil)
        precondition(screen([prompt[1],confirm]).recallConfirmation() == nil)
        let notice = word("你撤回了一条消息",0.34,0.58,0.32)
        precondition(screen([title,notice]).recalled(name:name))
        precondition(!screen([title,notice,word("新的消息",0.20,0.70)]).recalled(name:name))
        precondition(!screen([title,word("对方撤回了一条消息",0.34,0.58,0.32)]).recalled(name:name))
        #if canImport(Vision) && canImport(CoreGraphics)
        backgroundChecks()
        #endif
        print("WeChat synthetic OCR checks passed")
    }
}
