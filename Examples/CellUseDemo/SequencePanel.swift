// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import UIKit

struct SequencePanel: View {
    let model: ProbeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(skyText("Two-step result: 0 to 7 to 77", "两次点击的预期结果 · 0 → 7 → 77")).font(.headline)
            Text(skyText("Sequence: \(model.sequence.status)", "测试状态 · \(model.sequence.status)")).font(.callout)
            if let reason = model.sequence.stopReason {
                Text(skyText("Stopped: \(reason)", "已停止 · \(skyMessage(reason))")).foregroundStyle(.orange)
            }
            Text(skyText("Two fixed taps with acknowledged delivery and a fresh screen between them. You verify the numbers; no OCR or reference matching is used.", "程序会在固定位置点击两次，检查点击是否已送达，并在两次点击之间获取新画面。请手动核对数字，程序不会识别文字或比对参考图。")).font(.caption)
            ForEach(model.sequence.actions, id: \.step) { action in
                HStack {
                    Image(systemName: action.commandAccepted ? "checkmark.circle.fill" : "circle")
                    let status = action.commandAccepted ? skyText("accepted", "已接受")
                        : action.commandAttempted ? skyText("attempted", "已尝试") : skyText("not attempted", "未尝试")
                    Text(skyText("Tap \(action.step): \(status)", "第 \(action.step) 次点击 · \(status)"))
                    if let seconds = action.commandBackgroundSeconds {
                        Text(String(format: skyText("%.2f s", "%.2f 秒"), seconds)).monospacedDigit()
                    }
                }.font(.callout)
            }
            if let intermediate = model.sequenceIntermediate {
                Text(skyText("Screenshot between taps - check for 7", "两次点击之间的截屏，请检查是否显示 7")).font(.subheadline.bold())
                Image(uiImage: UIImage(cgImage: intermediate.image))
                    .resizable().scaledToFit().frame(maxHeight: 240).privacySensitive()
            }
            if let result = model.sequenceResult {
                Text(skyText("After the second tap - check for 77", "第二次点击后，请检查是否显示 77")).font(.subheadline.bold())
                Image(uiImage: UIImage(cgImage: result.image))
                    .resizable().scaledToFit().frame(maxHeight: 300).privacySensitive()
                Button(skyText("I observed 0, then 7, then 77", "我确认依次显示了 0、7 和 77"), action: model.confirmSequenceResult)
                    .buttonStyle(.borderedProminent)
                Text(model.sequence.userConfirmedZeroSevenSeventySeven
                     ? skyText("Your confirmation is recorded. Send View report.", "已记录你的确认。请打开“查看报告”并发送报告。")
                     : skyText("Confirm only if that sequence happened. A changed image alone does not prove 77.", "只有亲眼看到数字依次变化，才能确认结果。画面变化本身无法证明显示了 77。"))
                    .font(.caption)
            }
        }
    }
}
