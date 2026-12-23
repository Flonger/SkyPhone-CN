// Modified by the SkyPhone CN project for the public 113 release.
// Modified for the personal SkyPhone bilingual and shared-VPN edition. See Docs/SkyPhone-ZH.md.
import SwiftUI
import UIKit

struct AgentRunnerPanel: View {
    let run: OnDeviceAgentRun
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(skyText("Agent runner: \(run.demo)", "任务演示 · \(run.demo)")).font(.headline)
            Text(skyText("Status: \(run.report.runner.status.rawValue)", "运行状态 · \(run.report.runner.status.rawValue)"))
            let delay = String(format: "%.0f", run.report.minimumBackgroundSeconds)
            Text(skyText("Execution: \(run.report.executionMode) · first decision after \(delay) seconds",
                         "执行模式 · \(run.report.executionMode) · \(delay) 秒后首次判断"))
                .font(.caption)
            Text(skyText("Screens offered: \(run.report.runner.observations.count) · Inputs accepted: \(run.report.runner.acceptedInputCount) · Waits: \(run.report.runner.waitCount)",
                         "已提供 \(run.report.runner.observations.count) 帧画面 · 已接受 \(run.report.runner.acceptedInputCount) 次输入 · 等待 \(run.report.runner.waitCount) 次"))
                .font(.caption)
            if let reason = run.report.runner.stopReason { Text(skyText("Stopped: \(reason)", "已停止 · \(skyMessage(reason))")).foregroundStyle(.orange) }
            Text(skyText("The scripted client exercises the runtime. Inspect the result yourself; it does not interpret screenshots.", "脚本只测试运行环境，不会解读截屏。请自行核对结果。"))
                .font(.caption)
            if run.demo == "calculator", let image = run.intermediateImage {
                Text(skyText("After the first tap - check for 7", "第一次点击后，请检查是否显示 7"))
                Image(uiImage: UIImage(cgImage: image.image))
                    .resizable().scaledToFit().frame(maxHeight: 240).privacySensitive()
            }
            if let image = run.finalImage {
                Text(run.demo == "calculator" ? skyText("After the second tap - check for 77", "第二次点击后，请检查是否显示 77")
                                              : skyText("After input - inspect the resulting screen", "输入后，请核对屏幕画面"))
                Image(uiImage: UIImage(cgImage: image.image))
                    .resizable().scaledToFit().frame(maxHeight: 240).privacySensitive()
                if run.demo == "calculator" {
                    Button(skyText("I observed 0, then 7, then 77", "我确认依次显示了 0、7 和 77"), action: run.confirmDemoResult)
                        .buttonStyle(.borderedProminent).disabled(run.report.runner.status != .completed)
                } else {
                    Button(run.demo == "swipe" ? skyText("The Settings list scrolled", "“设置”列表已滚动")
                                               : skyText("The draft contains the exact test text", "草稿与测试文字完全一致"), action: run.confirmControlResult)
                        .buttonStyle(.borderedProminent).disabled(run.report.runner.status != .completed)
                }
            }
            if run.report.userConfirmedZeroSevenSeventySeven || run.report.userConfirmedControlResult {
                Text(skyText("Your confirmation is recorded. Send View report.", "已记录你的确认。请打开“查看报告”并发送报告。")).font(.caption)
            }
        }
    }
}
