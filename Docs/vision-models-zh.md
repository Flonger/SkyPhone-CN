# 视觉模型面板：DeepSeek 与自定义 OpenAI 兼容接口

这个分支在 SkyPhone CN 113 的基础上，把原来的「OpenAI Vision」短任务面板换成了可切换的视觉模型决策层（`Examples/CellUseDemo/VisionAgent.swift`、`GlidePanel.swift`）。它只做「截图 → 一个动作 → 再截图」的监督式短循环，不涉及 ChatGPT 语音会话，也不调用 `chatgpt.com` / `auth.openai.com`。

## 它不改什么

- 不改语音主链路（仍然走 OpenAI 的 Skydive 实时会话）。
- 不需要登录 ChatGPT 也能使用本面板：设置 → 手机控制 → 配对 → 其他控制选项。
- 不改变设备控制的前置条件：iOS 27 实体 iPhone、开发者模式、小火箭「包含路由 10.7.0.1/32」、自签安装。

## 怎么用

1. 入口有两个：**设置（齿轮）→ 视觉模型 · DeepSeek / 自定义**（随时可看；要先在「手机控制」里完成配对连接，面板里的「开始任务」才可用），或「手机控制」页右上角 **⋯ → 其他控制选项**。
2. 控制模式选 **视觉模型**。
3. 服务商：
   - **DeepSeek**：接口地址固定为 `https://api.deepseek.com/chat/completions`，默认模型 `deepseek-flash`（支持图片输入）。请求自动带 `thinking: {"type":"disabled"}` 与 `response_format: {"type":"json_object"}`。
   - **自定义（OpenAI 兼容）**：填写完整的 Chat Completions 地址，例如 `https://api.example.com/v1/chat/completions`，以及模型名。模型需支持图片输入（`image_url` 的 base64 data URL）。「JSON 模式」关闭后不发送 `response_format`，解析器仍会容忍代码围栏和少量杂文本。
4. 填 API 密钥（只在内存里保留到本次任务结束，不落盘）。
5. 先手动打开目标 App 并停在清楚的目标界面，输入一条短指令（如 `tap 7`、`点击数字 7`），点「开始任务」，**4 秒内切回目标 App**。
6. 面板会显示已接受的动作数；返回 SkyPhone 查看状态。

## 请求与模型选择

- 所有服务商共用同一份系统提示词与动作契约（`tap` / `swipe` / `type` / `wait` / `finish`，以及 `scroll_down` / `scroll_up`）。
- 只有选择「DeepSeek」服务商且模型在 DeepSeek 官方端点时，才会带上 `thinking` 参数；自定义服务商不会收到 DeepSeek 私有字段。
- 截图会先在本地降采样为长边 ≤1600 的 JPEG（约几十 KB）再上传；DeepSeek 官方文档说明图片会被自动缩放到约 1300×1300 计费。
- 非密钥配置（服务商 / 模型 / 地址 / JSON 模式）保存在 UserDefaults，切换 App 后仍保留。

## 已验证 / 未验证

离线检查见仓库同级目录 `checks/run.sh`（86 项，无网络无密钥）：请求形状、服务商切换、DeepSeek 专属字段、JSON 开关、图片降采样、动作解析与越界拒绝、时长钳制、步数上限、HTTP 错误、模型配置校验。

未验证：真实 API 调用与真机点击准确率、延迟，受限于没有 API 密钥和可配对设备。

## 限制

- 最多 6 个输入动作、8 次决策、28 秒总窗口（见 `OnDeviceAgentRun.swift` 的 `Glide` 配置）。
- 只支持 `tap` / `swipe` / `type` / `wait` / `finish`；`type` 仅 1–32 个可打印 US-ASCII，需输入框已聚焦，不支持中文输入。
- 每次把整屏截图发送给所选服务商，请避开敏感界面。
- 模型需要具备可用的图像定位能力；如果模型不支持 `response_format` 或图片输入，会在请求阶段报错并按「API error / Vision stopped」停止，不会重试已经可能生效的动作。
