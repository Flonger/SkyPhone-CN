// swiftc -swift-version 6 Examples/CellUseDemo/WeChatUtterance.swift Tests/UtteranceCheck.swift -o /tmp/utterance-check
import Foundation

@main
struct UtteranceCheck {
    static func main() {
        checkShortcuts()
        checkPreviews()
        let instructions = [
            "帮我给张三发微信说晚上七点到",
            "微信发给张三，晚上七点到",
            "帮我在微信回复张三说晚上七点到",
            "请帮我给张三发微信，说：晚上 7 点到。",
            "微信回复张三：晚上７点到！"
        ]
        for spoken in instructions {
            guard let command = WeChatUtterance(spoken) else { fatalError("Expected an explicit instruction") }
            precondition(command.matches(name: "张三", text: "晚上7点到。"))
            precondition(!command.matches(name: "章三", text: "晚上七点到"))
            precondition(!command.matches(name: "张3", text: "晚上七点到"))
            precondition(!command.matches(name: "张三丰", text: "晚上七点到"))
            precondition(!command.matches(name: "张三", text: "晚上七点半到"))
            precondition(!command.matches(name: "张三", text: "晚上7点到\n"))
        }
        precondition(WeChatUtterance("帮我微信给文件传输助手发消息说测试成功")?
            .matches(name: "文件传输助手", text: "测试成功") == true)
        precondition(WeChatUtterance("微信发给张三，说收到了1.5元")?
            .matches(name: "张三", text: "收到了15元") == false)
        for spoken in [
            "", "给张三发微信", "帮我回复晚上七点到", "帮我微信回复他说晚上七点到",
            "微信发给张三晚上七点到", "微信发给张三，", "给张三发微信怎么弄",
            "帮我给张三发微信说晚上七点到吗？", "能不能给张三发微信说晚上七点到",
            "帮我给张三发微信说晚上七点到，别发", "微信回复张三说晚上七点到，取消",
            "微信回复张三说晚上七点到，不对，改成八点", "微信发给张三，先写一份草稿",
            "微信发给张三和李四，晚上七点到", "给张三发微信说晚上七点到，再给李四发微信说你好",
            "给张三发微信说\n晚上七点到", "微信发给张三，[fill:8888]测试",
            "微信发给张三，四五六七", "微信发给所有联系人，晚上见",
            "他说帮我给张三发微信说晚上七点到", "如果我说给张三发微信说晚上七点到"
        ] { precondition(WeChatUtterance(spoken) == nil) }

        precondition(WeChatFollowUp.resolve(["帮我发送这条。","发出去"]) == .send)
        precondition(WeChatFollowUp.resolve(["撤销","撤销草稿"]) == .undo)
        precondition(WeChatFollowUp.resolve(["撤回刚才那条","撤回上一条！"]) == .recall)
        for bad in ["他说撤回", "发送这条吗", "不要撤销", "别发出去", "撤销再发送", "撤回？", "转发出去", "发出去给老李", "请问怎么撤回", "撤回所有消息"] {
            precondition(WeChatFollowUp(bad) == nil)
        }
        precondition(WeChatFollowUp.resolve(["撤销","撤回"]) == nil)
        precondition(WeChatFollowUp.resolve(["发送这条","先别发"]) == nil)
        let next = WeChatFollowUpGrant(["发送这条"],began:7,voicedAt:8,now:9)!
        precondition(next.allows(after:5,now:9.4,lifetime:60))
        precondition(!next.allows(after:7,now:9.4,lifetime:60))
        precondition(!next.allows(after:5,now:20,lifetime:60))
        precondition(!next.allows(after:5,now:9.4,lifetime:4))
        precondition(WeChatFollowUpGrant(["撤销草稿"],began:7,voicedAt:8,now:15) == nil)
        var grant = WeChatVoiceGrant()
        grant.accept(["帮我在当前微信聊天发送今晚见"],voicedAt:10,now:11)
        precondition(!grant.predates(9.99) && grant.predates(10.1))
        precondition(grant.forCurrent("今晚见",now:11.3))
        precondition(!grant.forCurrent("明晚见",now:11.3))
        precondition(!grant.permits("张三",text:"今晚见",now:11.3))
        precondition(!grant.forCurrent("今晚见",now:22))
        precondition(grant.consumeCurrent("今晚见",now:12))
        precondition(!grant.consumeCurrent("今晚见",now:12))
        precondition(WeChatUtterance("帮我在当前微信聊天发送今晚见，先别发") == nil)
        grant.accept(instructions, voicedAt: 10, now: 11)
        precondition(!grant.permits("张三", now: 11.2))
        precondition(grant.permits("张三", now: 11.3))
        precondition(!grant.permits("章三", now: 12))
        precondition(!grant.permits("张三", text: "晚上8点到", now: 12))
        precondition(grant.consume("张三", text: "晚上7点到", now: 12))
        precondition(!grant.consume("张三", text: "晚上7点到", now: 12.1))
        grant.accept(instructions, voicedAt: 10, now: 11)
        precondition(!grant.consume("李四", text: "晚上7点到", now: 12))
        precondition(!grant.permits("张三", now: 12))
        grant.accept(instructions, voicedAt: 10, now: 11)
        precondition(grant.permits("张三", now: 54.99))
        precondition(!grant.permits("张三", now: 55))
        grant.expire(now: 55)
        precondition(!grant.permits("张三", now: 12))
        grant.accept(instructions, voicedAt: 10, now: 11)
        grant.clear()
        precondition(!grant.permits("张三", now: 12))
        for alternative in ["微信发给章三，晚上七点到", "微信发给张三，晚上八点到", "取消"] {
            grant.accept([instructions[0], alternative], voicedAt: 10, now: 11)
            precondition(!grant.permits("张三", now: 12))
        }
        for end in [9.0, 10.3, 16, Double.infinity, Double.nan] {
            grant.accept(instructions, voicedAt: 10, now: end)
            precondition(!grant.permits("张三", now: 17))
        }
        print("WeChat voice grammar, exact recipient and body checks, cancellation, ambiguity, expiry and single use passed")
    }

    private static func checkShortcuts() {
        let phrases: [(String, SkyVoiceShortcut)] = [
            ("点赞", .like), ("请帮我点个赞！", .like), ("取消点赞。", .unlike),
            ("上一条视频", .previousVideo), ("下一条 视频。", .nextVideo),
            ("暂停会话", .pause), ("停一下", .interrupt), ("先停一下", .interrupt),
            ("停止操作", .interrupt), ("打断", .interrupt), ("停止会话", .stop)
        ]
        for (phrase, expected) in phrases {
            precondition(SkyVoiceShortcut(phrase) == expected)
            precondition(SkyVoiceShortcut.resolve([phrase, expected.label]) == expected)
            precondition(!SkyVoiceShortcut.veto(phrase))
            precondition(WeChatFollowUp(phrase) == nil && WeChatUtterance(phrase) == nil)
        }
        for bad in ["", "赞", "取消", "停止", "暂停", "下一条", "停止操作然后退出", "不要点赞",
                    "别取消点赞", "点赞吗", "如果我说停止会话", "停止会话？", "打断一下可以吗",
                    "点，赞", "点\n赞", "点\u{202e}赞", "点\u{0}赞", "他说点赞", "播放下一条视频",
                    "暂停会话然后继续", "点赞，算了", "撤销", "发送这条", "微信给小王发消息说点赞",
                    "停止会话！不要", "请问怎么点赞", "取消，点赞", "点赞后取消点赞", "暂停视频"] {
            precondition(SkyVoiceShortcut(bad) == nil)
        }
        precondition(SkyVoiceShortcut.veto("不要"))
        precondition(SkyVoiceShortcut.veto("怎么点赞"))
        precondition(SkyVoiceShortcut.veto("别停"))
        let ambiguous: [[String]] = [[], ["点赞","取消点赞"], ["点赞","先不要"], ["暂停会话","停止会话"],
                                     ["停止会话","停止操作"], ["撤回","撤销"], ["上一条视频","下一条视频"]]
        for alternatives in ambiguous {
            precondition(SkyVoiceShortcut.resolve(alternatives) == nil)
        }
        var gate = SkyVoiceShortcutGate()
        gate.accept(["点赞", "点个赞"], began:8, voicedAt:9, now:10)
        precondition(gate.take(now:10.2) == nil)
        precondition(gate.take(now:10.4) == .like)
        precondition(gate.take(now:10.5) == nil)
        gate.accept(["停止会话"], began:8, voicedAt:9, now:10)
        gate.clear()
        precondition(gate.take(now:10.4) == nil)
        gate.accept(["停止会话"], began:8, voicedAt:9, now:10)
        gate.accept(["停止会话","先别停"], began:8, voicedAt:9, now:10)
        precondition(gate.take(now:10.4) == nil)
        for stale in [9.0, 11.3, Double.nan, Double.infinity] {
            gate.accept(["停止操作"], began:8, voicedAt:9, now:10)
            precondition(gate.take(now:stale) == nil)
            precondition(gate.take(now:10.4) == nil)
        }
        let windows: [(Double,Double,Double)] = [(8,9,9.4), (8,9,13), (10,9,10), (1,9,10), (.nan,9,10)]
        for times in windows {
            gate.accept(["停止操作"],began:times.0,voicedAt:times.1,now:times.2)
            precondition(gate.take(now:times.2 + 0.4) == nil)
        }
    }

    private static func checkPreviews() {
        precondition(SkySpeechPreview.summary("你能听到吗？") == "听得到吗？")
        precondition(SkySpeechPreview.summary("请帮我点赞。") == "点赞")
        precondition(SkySpeechPreview.summary("下一条视频") == "下一条视频")
        precondition(SkySpeechPreview.summary("帮我微信回复小李说下午去医院") == "微信操作")
        for privateText in ["小李", "小李你在吗", "验证码 123456", "银行卡 1234", "密码七六五四",
                            "停一下我叫小张", "你在吗？手机号 13800000000", "听得到吗\n敏感信息",
                            "Alice@example.com", "帮我查一下体检结果", "点赞吗？"] {
            precondition(SkySpeechPreview.summary(privateText) == "正在听…")
        }
        var preview = SkySpeechPreview()
        preview.observe(summary:SkySpeechPreview.summary("点赞"),now:1)
        precondition(preview.refresh(now:1) && preview.visible == "点赞")
        preview.observe(summary:SkySpeechPreview.summary("给小明发微信"),now:1.1)
        precondition(!preview.refresh(now:1.1))
        precondition(preview.refresh(now:1.5) && preview.visible == "微信操作")
        precondition(!preview.refresh(now:2))
        precondition(preview.refresh(now:3.2) && preview.visible == nil)
        precondition(!preview.refresh(now:3.5))
        print("Shortcut agreement, interruption, cancellation, expiry and private preview checks passed")
    }
}
