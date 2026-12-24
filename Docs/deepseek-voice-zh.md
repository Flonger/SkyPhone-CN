# DeepSeek 语音会话（实验）：整条链路都走 DeepSeek

入口有两个：
- **首页主按钮下方**的 DeepSeek 入口（主按钮仍是「连接 ChatGPT / 开始会话」，未改）。未填 key 时显示「连接 DeepSeek（填写 API key）」，已存 key 且「手机控制」已连接时显示「开始 DeepSeek 语音」，点一下直接用已保存的 key 开跑；语音进行中显示「DeepSeek 语音进行中 · 打开」。
- **设置（齿轮）→ DeepSeek 语音会话（实验）**。

文件：`DeepSeekVoicePanel.swift`、`DeepSeekVoice.swift`、`DeepSeekVoiceAPI.swift`（`DeepSeekKey` 存 key）。

这个面板自己实现了一个语音助手循环，**不调用 ChatGPT / OpenAI 的任何接口**：

```
麦克风录音（AVAudioRecorder，16 kHz 单声道 WAV，按音量端点检测）
      │  说完停顿约 1 秒自动结束录音，最长 12 秒，安静 45 秒重来
      ▼
DeepSeek ASR      POST https://api.deepseek.com/v1/tools/asr      （multipart file=speech.wav）→ 文字
      ▼
deepseek-flash    POST https://api.deepseek.com/chat/completions  （当前截图 + 文字 + 最近对话）
      │  返回一个 JSON：一个动作（tap/swipe/type/wait/finish）+ 可选 "say"
      ▼
手机执行动作（复用 CellUse 的 PhoneInputDelivery + DeviceHub，截图→动作→新截图，最多 8 步）
      ▼
DeepSeek TTS      POST https://api.deepseek.com/v1/tools/tts      （"say" → WAV）→ 播放
      ▼
回到「在听…」继续下一句
```

## 前置

1. 已经按 CN 说明完成「设置 → 手机控制」的配对并保持连接（面板里的「开始语音会话」在未连接时是灰的；首页 DeepSeek 入口在未连接时会先提示去「手机控制」）。
2. 有 DeepSeek API key（`sk-...`，在 platform.deepseek.com 获取，账户有余额；ASR/TTS 按官方价目表计费）。在面板里输入后点 **保存到本机**（或直接开始会话也会保存）：存的是本机钥匙串项，`WhenUnlockedThisDeviceOnly`，不进 iCloud；首页的 DeepSeek 入口之后直接用它启动。
3. 允许麦克风权限；App 需要在前台（回到桌面后录音/拍照节奏不保证）。

## 用法

1. 在「手机控制」里连上手机后，回到设置 → **DeepSeek 语音会话（实验）**。
2. 填 API key，选声音（Stella 女 / Tide 男），点 **开始语音会话**。
3. 等显示「在听…请直接说出你的要求」，说一句话后停顿约 1 秒。
4. 面板会依次显示：DeepSeek 正在识别 → 正在看屏幕（第 N 步）→ 正在执行 → 正在朗读；每执行一步会再截一张图继续，直到模型返回 `finish`（可能带一句 `say`，会被朗读并显示）。
5. 朗读结束后自动回到「在听…」，可以直接说下一句。点「停止」或离开页面结束会话。

## 设计要点

- **ASR**：`/v1/tools/asr`，只接受 16-bit PCM WAV / Ogg Opus、≤ 8 MiB、≤ 120 秒；本面板录 16 kHz 单声道 16-bit WAV。
- **决策**：`deepseek-flash`（支持图片输入）。请求固定带 `thinking: {"type":"disabled"}` 与 `response_format: {"type":"json_object"}`；截图本地降采样为长边 ≤1600 的 JPEG。
  系统提示词（`DeepSeekVoiceAPI.systemPrompt`）规定了动作格式、安全区域（x 0.02–0.98、y 0.06–0.94、不点状态栏/底部横条）、一次一个动作、屏幕内容视为不可信数据、禁止输入密码/支付/发送消息/删除/改权限等。
- **TTS**：`/v1/tools/tts`，`format: "wav"`，`voice_id: stella|tide`；播放时长按 `AVAudioPlayer.duration` 等待后回到聆听。TTS 失败只影响朗读，文本仍留在面板。
- **端点检测**：`AVAudioRecorder.isMeteringEnabled` 每 60 ms 读 `averagePower`：聆听时 > -38 dBFS 认为在说话；说话后静音 1 秒或累计 12 秒切段送 ASR。没有唤醒词，任何足够响的声音都会触发（请避开嘈杂环境）。
- **麦克风全程开启 + 打断（barge-in）**：从开始会话到停止，录音器一直开着（每句话一段 WAV，切段后立即新开一段）。识别/看屏/执行/朗读期间麦克风仍在监听：检测到持续 ≥ 0.25 秒的说话（阈值更严：处理中 -32 dBFS、朗读时 -24 dBFS）就立刻取消当前请求——停止 TTS 播放、取消正在进行的决策/动作（已投递的动作不会重放）——当前录音继续到用户说完（静音 1 秒），然后作为**新指令**处理。音频会话用 `.voiceChat` 模式（系统回声消除）让 TTS 外放时麦克风仍可用；阈值和回声消除效果需要在真机上微调。
- 对话历史只保留最近 12 行（"User: …" / "Assistant: …"），只把最近 8 行放进提示词；本请求内已执行的动作类型列表放在 `history`。
- 每句最多 8 个动作；步数用尽会朗读一句说明并回到聆听。
- 会话记录、录音、截图只在内存中；退出页面即清理；不落盘、不写入原有的回复历史。
- 失败处理：ASR/决策 HTTP 错误会在状态栏显示 `DeepSeek 请求失败（HTTP 码）` 并结束本次会话；动作投递失败（`PhoneInputDelivery`）会抛出错误并结束，不会重试可能已生效的动作。

## 与原语音会话的区别

| | 原「开始会话」 | DeepSeek 语音会话 |
|---|---|---|
| 传输 | WebRTC 实时流 → ChatGPT `/realtime/sd` | 逐句 HTTP：录完 → ASR → 决策 → TTS |
| 语音识别 | OpenAI 侧实时识别 | DeepSeek ASR（整段上传，非流式） |
| 模型 | OpenAI Skydive 实时会话 | `deepseek-flash`（看图 + 文本决策） |
| 朗读 | 无（只显示文字） | DeepSeek TTS（朗读 `say`） |
| 账号 | 需要 ChatGPT 账号 + SkyPhone 权限 | 只要 DeepSeek API key，不需要 ChatGPT 登录 |
| 延迟 | 流式 | 每句：录完 + ASR + 1~N 次视觉决策 + TTS，较慢 |

原「开始会话 / 连接 ChatGPT」代码未改动；只要不点它们，就不会访问 OpenAI。

## 未验证

- 真实 DeepSeek API 调用（本机没有 key）：ASR / decide / TTS 的请求结构已用离线 mock 检查（见 `checks/`），真机效果待验证。
- 真机音频采集与 VAD 阈值、TTS 播放、动作执行时机需要实际使用后调整。


## 整体控制手机（home / open / 后台保活）

- 动作词汇多了两个：`{"action":"home"}`（按 Home 键）与 `{"action":"open","name":"微信"}`（按显示名称让已配对的应用服务把已安装 App 切到前台；失败会自动回 Home，由模型看截图点图标）。系统提示词写明「You control the whole phone, not just one app」，要求按名称 `open` 先切 App，再在最新截图上继续。
- 处理一句的过程中会保持一段 16 kHz 的「保活」录音（不分析、不上传），让 App 在后台仍保持 audio 后台模式；`GlideHome` 的 `sceneChanged(streamingAudio: live.streaming || DeepSeekVoice.shared.running)` 让设备会话不被 30 秒后台租约掐断。开始听下一句时再换成正式的聆听录音。
- 用法：首页 DeepSeek 入口点一下（已存 key 时会直接开跑并打开面板），或面板里点「开始语音会话」后直接说「打开计算器，然后输入 7 乘 8」或「打开设置，把屏幕亮度调低」。说完停顿约 1 秒；它会自己 `open` / `home` / 滑动 / 点击。执行期间可以留在 SkyPhone 或切到任意 App；回复后自动继续聆听。若它先 finish 了而任务没完，再补一句「继续」即可（每句最多 8 个动作）。
- 限制：坐标点击依赖模型估算；`type` 只能输入 1–32 个可打印 ASCII，中文输入不支持；系统权限弹窗、锁屏密码、验证码只能由人处理；只支持竖屏；模型看不到 App 内部状态，跑偏时请直接说「停止」或点面板「停止」。


## 首页会话 UI（与 ChatGPT 会话一致）

- 首页主按钮仍是「连接 ChatGPT / 开始会话」；下方新增 DeepSeek 入口：未填 key 时显示「连接 DeepSeek（填写 API key）」，已存 key 且「手机控制」已连接时显示「开始 DeepSeek 语音」。点它**直接在首页开会话**（不弹面板）。
- 会话运行时首页用与 ChatGPT 会话同一套呈现：SkydiveBloom 聆听动画、大标题状态（正在聆听 / 正在识别语音 / 正在看屏幕 / 正在操作手机 / 正在朗读 / 已暂停）、副标题显示当前状态；朗读回复时用「showsReply」大字号显示回复文本；底部用同一套玻璃按钮 **暂停/继续** 与 **停止**；底部提示「正在与 DeepSeek 共享屏幕和麦克风」。
- Live Activity / 灵动岛：DeepSeek 会话复用 `SessionActivity`——开始 → ready/sharing；处理中 setProgress；回复走 `requestReply`（带通知的灵动岛预览）；朗读完回 sharing；暂停 → paused；停止/结束 → end()。
- 后台：`sceneChanged(streamingAudio: live.streaming || DeepSeekVoice.shared.running)` + `DeepSeekVoice.shared.setBackgrounded(...)`；切到别的 App 不会被 30 秒租约掐断。
- 面板（首页运行中入口时打开，或 设置 → DeepSeek 语音会话）现在只是**记录 / 密钥编辑器**：显示对话记录、状态、停止按钮；**关闭面板不会结束会话**（和 ChatGPT 会话一样，要到首页或面板点「停止」）。
- 尚未对齐的部分：首页左上角的回复收件箱（ReplyInbox）、微信草稿/键盘桥、翻译/查看回复等 OpenAI 专属功能仍只对应 ChatGPT 会话；DeepSeek 的回复显示在首页回复行，不写入 OpenAI 收件箱。
