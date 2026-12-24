<!-- Modified by the SkyPhone CN project for the public 113 release. -->
<div align="center">

<img src="https://raw.githubusercontent.com/anandx/skydive-ios/6470130451b2d5246e930a66ccf7bd1a53e8a254/Examples/CellUseDemo/App.xcassets/AppIcon.appiconset/Skydive.png" width="96" alt="Skydive 蓝云箭头图标">

# SkyPhone CN

**说一句普通话，让 iPhone 看着屏幕帮你操作。**

iOS 27+　·　0.32.0（Build 113）　·　非官方中文实验版

[安装](#安装)　·　[小火箭设置](#小火箭设置)　·　[设备配对](#设备配对)　·　[试用口令](#试用口令)　·　[排查问题](#排查问题)

[![SkyPhone CN 113 宣传海报，点击获取完整竖屏宣传片](Docs/SkyPhone-CN-113-hero.jpg)](https://github.com/yzc090718-eng/SkyPhone-CN/raw/refs/heads/main/Docs/SkyPhone-CN-113.mp4)

[**下载宣传片** · 32 秒 · 60 fps · MP4](https://github.com/yzc090718-eng/SkyPhone-CN/raw/refs/heads/main/Docs/SkyPhone-CN-113.mp4)　·　[高清海报](Docs/SkyPhone-CN-113-hero.jpg)　·　[下载源码 ZIP](https://github.com/yzc090718-eng/SkyPhone-CN/archive/refs/heads/main.zip)

</div>

SkyPhone CN 是 [SkyPhone for iOS](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254) 的中文开源分支。开始会话后，你可以直接问「这个页面上的按钮是做什么的？」，也可以让它打开计算器、切换短视频，或在微信里拟一条回复。简短回复可在灵动岛或锁屏的实时活动里查看。

> **已经装好 113 版？** 直接从[小火箭设置](#小火箭设置)开始。只需开启 **包含路由 `10.7.0.1/32`**，重新连接原节点，再到 SkyPhone CN 检测连接。无需再开第二个 VPN。

<details>
<summary><b>▶ 在线看宣传片</b>　32 秒 · 竖屏 · 普通话合成口令与音乐</summary>

https://github.com/user-attachments/assets/15148a30-76a4-4b5d-b97c-5e57eb0eb1ff

</details>

![从 SkyPhone 回到主屏幕，灵动岛显示中文回复。说「帮我点个赞」，短视频右侧的白心变红，点赞数增加一次。](Docs/SkyPhone-CN-113-demo.jpg)

**9.6 秒**　回到 iPhone 主屏幕，查看灵动岛上的中文回复。  
**14.4 秒**　说「帮我点个赞」，右侧红心亮起，计数加一。

影片和配图为渲染演示。短视频、数据及聊天内容均为虚构示例。实际操作取决于 App 界面和权限。

## 安装

准备一部运行 **iOS 27 或更高版本**的 iPhone、可用的 Wi‑Fi、支持本机回环的外部 VPN 和有相应服务权限的 ChatGPT 账号。源码免费，仓库不提供节点或已签名的安装包。

### 获取未签名 IPA

已有未签名 IPA 可以跳到下一步。**源码 ZIP 不能直接交给 iLoader 签名。**

- **Windows 或没有 Mac**　点击本页右上方 **Fork**，进入自己的仓库，检查 Actions 可用额度和运行环境。打开 **Actions → SkyPhone CN iPhone → Run workflow**，选择 `main` 后运行。成功后打开本次运行记录，在一天内从 **Artifacts** 下载 `SkyPhone-External-unsigned`，解压后找到 `SkyPhone-External-unsigned.ipa`。构建时无需上传 Apple 账号、证书或配对记录。
- **有 Mac 和 Xcode 27**　按[本地构建指南](Docs/external-only-zh.md#在-mac-上构建)安装依赖并运行下列命令。脚本会在仓库外创建新目录，输出 `../SkyPhone-External/SkyPhone-External-unsigned.ipa`。

```sh
git clone https://github.com/yzc090718-eng/SkyPhone-CN.git
cd SkyPhone-CN
python3 Scripts/prepare-external.py --output ../SkyPhone-External --build
```

个人构建会从固定版本的上游项目获取原版蓝云箭头和启动画面，逐个核对七个文件的 SHA-256。已有对应源码可用[离线素材](Docs/external-only-zh.md#使用本地素材)。

### 签名和安装

1. 用数据线连接自己的电脑并解锁 iPhone。若 iOS 询问是否信任这台电脑，确认设备后再允许。
2. 打开 iLoader，选择这台 iPhone，登录自己的 Apple 账号，选择「导入 IPA」，选中解压出来的 `.ipa`，按提示签名安装。**保留 `SkyPhoneKeyboard` 和 `SkydiveActivity` 两个扩展**，否则键盘或实时活动可能不可用。Mac 用户也能[从 Xcode 安装](Docs/external-only-zh.md#签名安装)。
3. 若提示「不受信任的开发者」，进入 iPhone **设置 → 通用 → VPN 与设备管理**，只信任与自己签名账号相符的开发者。若提示需要开发者模式，先按下文[开启开发者模式](#设备配对)，重启确认后再打开 SkyPhone CN。TestFlight 原版和 CN 版是两个应用。

## 小火箭设置

**Shadowrocket → 设置 → 其它 → 包含路由 `10.7.0.1/32`**

1. **打开开关。** 让 iPhone 保持解锁并连接 Wi‑Fi。打开小火箭，点右下角「设置」，进入「其它」（有的版本显示「其他」），找到 **包含路由 10.7.0.1/32**，记下原状态并开启。英文界面为 **Settings → Other → Include Route 10.7.0.1/32**。
2. **重连原节点。** 回到小火箭首页，断开连接再接回平时使用的节点。保留现有分流和 DNS 设置。无需新增代理、切到全局、导出配置或提供订阅链接。
3. **回到 SkyPhone CN。** 点右上角齿轮，进入 **Language · 语言 → 简体中文**。再进 **网络与 VPN**，确认「沿用手机代理」已选中。公开版固定使用这一项，不能再次点选是正常现象。
4. **点「检测连接」。** 若 iOS 请求本地网络权限，点「允许」。看下面两项结果，均为「已通过」再继续。检测不会开启麦克风或共享屏幕。

| 检测项 | 检查什么 | 若显示「需检查」 |
| --- | --- | --- |
| 本机回环 | 能否从这台 iPhone 访问它自己的开发服务 | 复查上面的开关、Wi‑Fi 和本地网络权限，重连原节点后再测 |
| ChatGPT 网站 | 网站是否有响应 | 检查当前网络能否打开登录页。网站有响应仍需单独验证账号和实时语音 |

`/32` 表示只匹配 **`10.7.0.1` 这一个 IPv4 地址**。这里没有端口要填，也不用把它设成远程服务器。`127.0.0.1:1455` 是登录完成后返回 App 的本机地址，程序会自行处理。[查看应用里的对应说明](Examples/CellUseDemo/SkyNetworkView.swift#L68-L129)

## 设备配对

1. **登录并发现手机。** 在 SkyPhone CN 首页点「连接 ChatGPT」→「继续」，在 OpenAI 页面完成授权。返回首页点「设置手机控制」→「继续」，允许本地网络访问，保持 App 在前台。也可以从齿轮 →「手机控制」进入。
2. **打开开发者模式。** 进入 iPhone **设置 → 隐私与安全性 → 开发者模式**。首次开启需按系统提示重启并确认，已开启可跳过重启。确认 Wi‑Fi 和小火箭已重连，回到 SkyPhone CN 点「继续」。重新打开「开发者模式」页面，再切回 SkyPhone CN。
3. **从 App 发起配对。** 在「与这台 iPhone 配对」页面点「开始配对」，等六位配对码出现。保持配对请求有效，切回系统的「开发者模式」，**滑到底部 → 其他设备 → 与 SkyPhone 配对（Pair with SkyPhone）**。单独打开开发者模式时，这个入口可能不会出现。

> [!IMPORTANT]
> **先读系统提示，再输入数字。两种密码都可能是六位。**
>
> - 显示 **「输入密码 / Enter Passcode」** 时，先输入平时解锁 **iPhone 的锁屏密码**。
> - 只有显示 **「配对码 / Pairing Code」** 时，才输入 **SkyPhone CN 刚显示的六位配对码**。
>
> 看不清提示就取消。锁屏密码输错多次会导致 iPhone 暂时锁定。

4. **完成手机准备。** 切回 SkyPhone CN，等「正在保存配对」结束。若出现「准备 iPhone」，确认说明后继续。系统可能需要下载开发者镜像并向 Apple 提交设备标识以完成签名。保持解锁、联网并留在 App 前台，看到「设置完成」后点「完成」或「继续」。

## 试用口令

先在 **齿轮 → 设备检查** 里分别运行「测试手机控制」和「测试麦克风」。看见「屏幕捕捉正常」并通过约 5 秒的麦克风测试后，关闭敏感应用，隐藏通知预览。

**点「开始会话」后，整个屏幕和麦克风音频会共享给 OpenAI。** 保持前台直到出现「正在聆听」。第一次可以说「打开计算器，算一下 123 乘 456」，核对屏幕上是否出现 **56088**。试完点「停止」结束共享，切换 App 仍可能继续共享。

| 试着说 | 预期操作 | 使用条件 |
| --- | --- | --- |
| 「你好，听得到吗？」 | 检查语音和中文回复 | 在设置里选简体中文 |
| 「下一条视频」「点赞」「取消点赞」 | 在竖屏推荐页滑动或检查红心状态 | 开启本机快捷口令，一次只说一句。看不清结果会停止 |
| 「帮我给文件传输助手发微信说蓝天白云」 | 尝试定位聊天、输入并发送 | 先通过下方键盘自检并单独授权直发。联系人和文字都要能核对 |
| 「撤销草稿」「发送这条」 | 清空或发出当前匹配的草稿 | 仅限本会话最近 60 秒由该键盘填入且未修改的文字 |
| 「撤回刚才那条」 | 尝试撤回刚发出的匹配消息 | 留在原聊天，最多保留 75 秒核对信息，微信仍须提供撤回选项 |
| 「停一下」「暂停会话」「停止会话」 | 分别中断后续操作、暂停共享、结束会话 | **「停一下」仍会继续聆听和共享** |

### 视觉模型面板（DeepSeek / 自定义）

**设置（齿轮）→ 视觉模型 · DeepSeek / 自定义**（或「手机控制 → ⋯ → 其他控制选项」）里的短任务面板可切换视觉模型：DeepSeek 官方（`deepseek-flash`，支持图片输入）或任意 OpenAI 兼容的 Chat Completions 接口（完整地址 + 模型名 + API 密钥）。它只做「截图 → 一个动作 → 再截图」的监督式短循环，最多 6 个输入、28 秒窗口，不调用 ChatGPT 语音会话，也不需要登录 ChatGPT。[用法与限制](Docs/vision-models-zh.md)

### DeepSeek 语音会话（实验）

首页主按钮仍是「连接 ChatGPT / 开始会话」（原样保留）；**它下面新增了 DeepSeek 入口**：填一次 API key 保存到本机钥匙串（`WhenUnlockedThisDeviceOnly`，不进 iCloud），之后点 DeepSeek 入口即用已存 key 开始。整条链路走 DeepSeek：DeepSeek ASR → `deepseek-flash` 看屏幕决定动作或回答 → DeepSeek TTS 朗读；不调用 ChatGPT/OpenAI，也不需要 ChatGPT 登录。前提是先在「手机控制」里连上手机。支持整体控制手机：`home` / 按名称 `open` App / 后台保活继续聆听。**麦克风全程开启、可说新指令打断 DeepSeek 的识别/动作/朗读**（barge-in，`.voiceChat` 回声消除 + 更严的打断阈值）。**会话运行时首页复用 ChatGPT 会话的同一套 UI**：聆听动画、标题状态、回复大字显示、暂停/继续与停止按钮、Live Activity/灵动岛（通过 `SessionActivity`）；关闭面板不结束会话。设置里也保留「视觉模型」与「DeepSeek 语音会话」入口。详见 [deepseek-voice-zh.md](Docs/deepseek-voice-zh.md)。

### 微信输入、灵动岛与断线重连

- **微信输入**　先按[键盘自检](Docs/external-only-zh.md#键盘自检)确认主 App 和键盘签名使用同一个 App Group。在 iPhone「设置 → 通用 → 键盘 → 键盘 → 添加新键盘」里添加「SkyPhone 中文输入」，无需开启完全访问。回到「设置 → 微信与键盘输入」试填。只需拟稿时保持「微信语音直发」关闭。要测试直发，先阅读[操作条件](Docs/SkyPhone-113-ZH.md#微信输入和直发)，再单独开启并用「文件传输助手」测试。结果不明确就先检查聊天，避免重复发送。
- **快捷口令与灵动岛**　在「设置 → 本机语音」按需开启「本机快捷口令」和「灵动岛实时文字」。实时文字仅预览部分短句和口令，系统决定实时活动的底色和刷新时机。附近人声和视频外放也可能触发操作。
- **断线重连**　在「设置 → 网络与 VPN」开启「断线后自动重连」。默认关闭，开启后在前台最多重试两次。恢复时会重新共享麦克风和屏幕，之前的对话可能丢失。

## 排查问题

| 遇到的情况 | 处理方法 |
| --- | --- |
| 小火箭找不到「包含路由」 | 在设置下方查找「其它 / Other」，确认所用版本支持该开关。不要在节点编辑页填入这个地址 |
| 没有「开发者模式」 | 在 App 点「找不到开发者模式？」重试设备发现。检查「设置 → 隐私与安全性 → 本地网络」已允许 SkyPhone CN，再重新打开系统设置。仍找不到可参考 [Mac 设备发现步骤](Docs/setup.md#check-developer-mode-before-pairing-on-ios-27) |
| 已开开发者模式，没看到 SkyPhone | 回 App 点「重新开始配对」或「获取新配对码」。等新码出现后重新进入系统开发者模式，滑到最底部的「其他设备」 |
| 卡在「准备 iPhone」 | 检查网络和页面提示。若已保存配对，先试「手机控制 → 重新连接 → 重新准备」，无需先删除配对 |
| 语音连接反复重试，或显示正在聆听却无回复 | 先点「停止」结束共享，再看「网络与 VPN」最下方的最近一次语音连接。检查 WebRTC 和 UDP 支持，测试麦克风，然后点「开始会话」。仍无响应时停止共享并重开 App |
| 微信键盘可见但不能填入 | 核对两个扩展、最终应用标识和共享容器签名。开启键盘完全访问无法补齐缺失的签名权限 |

若要恢复原设置，先点「停止」结束会话。若手机控制还在运行，进入「设置 → 手机控制 → 右上角 … → 停止手机控制」。将小火箭的路由开关恢复原状态，再重连原节点。

[首次使用](Docs/SkyPhone-ZH.md)　·　[113 版完整口令](Docs/SkyPhone-113-ZH.md)　·　[构建与签名](Docs/external-only-zh.md)　·　[English](Docs/setup.md)　·　[反馈](https://github.com/yzc090718-eng/SkyPhone-CN/issues)

## 隐私与反馈

本机口令会额外在设备上校验，但正常语音会话仍向 OpenAI 传输语音和画面。请勿在共享时输入密码或验证码。

提交 [Issue](https://github.com/yzc090718-eng/SkyPhone-CN/issues/new) 时，请只说明版本、复现步骤和已经脱敏的错误类型。不要上传聊天记录、录屏、账号、密钥、设备标识、配对文件或签名材料。

## 赞助与服务

下载和使用源码永久免费。欢迎提交问题、改进文档或参与开发。赞助完全自愿。需要付费安装指导或定制开发，可以通过 [服务咨询](https://github.com/yzc090718-eng/SkyPhone-CN/issues/new?template=service.yml) 留下不涉及隐私的需求概述，服务范围和费用另行约定。请勿在公开页面留下联系方式、付款信息或 Apple ID。

## 来源与许可

本项目与 OpenAI、Apple、微信、抖音和上游作者没有隶属或背书关系。基于 [SkyPhone iOS](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254) 和 [cell-use](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee)，使用 [DeviceHub](https://github.com/JaviSoto/device-hub-ios)、[idevice](https://github.com/jkcoxson/idevice) 和 [WebRTC](https://github.com/stasel/WebRTC)，协议参考 [Freefall](https://github.com/colonelpanic8/freefall/blob/main/docs/protocol.md)。

本分支的改动与上游原始代码按 [Apache-2.0](LICENSE) 许可提供。保留 [NOTICE](NOTICE) 和 [第三方声明](THIRD_PARTY_NOTICES.md)，依赖沿用各自许可证。页首图标直接引用上游原图。Skydive 图形和商标归各自权利人所有。海报、宣传片和上游图像素材不在代码许可范围内。上游图标源文件不随本仓库分发，含这些素材的构建仅供个人使用。详见[修改记录](MODIFICATIONS.md)。
