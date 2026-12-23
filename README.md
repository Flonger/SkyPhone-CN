<!-- Modified by the SkyPhone CN project for the public 113 release. -->
<div align="center">

<img src="https://raw.githubusercontent.com/anandx/skydive-ios/6470130451b2d5246e930a66ccf7bd1a53e8a254/Examples/CellUseDemo/App.xcassets/AppIcon.appiconset/Skydive.png" width="96" alt="Skydive 蓝云箭头图标">

# SkyPhone CN

**用普通话操作 iPhone，在灵动岛查看回复。**

[中文上手](Docs/SkyPhone-ZH.md) · [113 版口令](Docs/SkyPhone-113-ZH.md) · [构建指南](Docs/external-only-zh.md) · [English](Docs/setup.md) · [反馈](https://github.com/yzc090718-eng/SkyPhone-CN/issues)

</div>

SkyPhone CN 是基于 [anandx/skydive-ios](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254) 的非官方中文分支。源码免费开放，无需付费或赞助即可下载、编译和使用。项目与 OpenAI、Apple、微信、抖音及上游作者没有隶属或背书关系。

> **0.32.0 · Build 113 · 实验版**  
> 需要运行 iOS 27 的真机、开发者模式、设备配对和可使用相关服务的 ChatGPT 账号。服务权限、第三方应用界面和网络环境都会影响结果。请先在自己的测试环境验证，避免涉及敏感信息和不可逆的操作。

## 可以怎么用

| 想做的事 | 试试这样说 | 需要注意 |
| --- | --- | --- |
| 确认语音在线 | 你好，听得到吗？ | 中文模式会请求助手用简体中文答复，正常回复优先于临时字幕 |
| 操作短视频 | 下一条视频、点赞、取消点赞 | 开启本机快捷口令，每次单独说一句。画面不清晰时会停止 |
| 处理微信草稿 | 撤销草稿、发送这条 | 需要中文键盘、同一 App Group 和微信语音直发授权，只处理近期匹配的内容 |
| 尝试撤回 | 撤回刚才那条 | 仅限刚发送且核实过的最后一条，仍需微信提供撤回功能 |
| 中断任务 | 停一下、暂停会话、停止会话 | 分别对应停止后续操作、暂停共享、结束会话 |

首页使用原生液态玻璃控件。设置里的本机快捷口令、灵动岛实时文字和前台自动重连默认关闭，均可独立开启。自动重连会恢复向在线服务共享麦克风和屏幕，可能丢失上下文。灵动岛底色和刷新由系统决定。

## 获取源码与构建

[下载最新源码 ZIP](https://github.com/yzc090718-eng/SkyPhone-CN/archive/refs/heads/main.zip) 或克隆仓库。源码 ZIP 不能直接用 iLoader 签名。

```sh
git clone https://github.com/yzc090718-eng/SkyPhone-CN.git
cd SkyPhone-CN
python3 Scripts/prepare-external.py --output ../SkyPhone-External --build
```

在装有 Xcode 27 的 Mac 上按[构建指南](Docs/external-only-zh.md)准备工具。上面的命令生成独立的构建目录，不覆盖已有目录。未签名安装包位于 `../SkyPhone-External/SkyPhone-External-unsigned.ipa`，供自行签名。默认构建保留中文键盘和实时活动扩展，不内置 VPN。签名后请验证两个扩展和共享容器是否可用。

个人构建会从固定的上游版本获取蓝云箭头图标、启动图和相关素材，并逐个核对 SHA-256。已有上游源码时，可用 [离线素材选项](Docs/external-only-zh.md#使用本地素材)。

也可以 fork 本仓库，在自己的 Actions 页面手动运行 **SkyPhone CN iPhone**。工作流不需要 Apple ID、密码、签名证书或设备配对记录。请先查看自己账号的构建额度。

## 隐私与反馈

会话运行时，语音与屏幕内容会传给 OpenAI。普通话口令的本机识别是额外的本地校验，不能替代在线会话。附近人声也可能触发指令。看到结果不明确时先检查目标应用，避免重复发送。不要在共享时输入密码或验证码。

提交 [Issue](https://github.com/yzc090718-eng/SkyPhone-CN/issues/new) 时，请只说明版本、复现步骤和已经脱敏的错误类型。不要上传聊天记录、录屏、账号、密钥、设备标识、配对文件或签名材料。

## 赞助与服务

下载和使用源码永久免费。欢迎提交问题、改进文档或参与开发。赞助完全自愿。需要付费安装指导或定制开发，可以通过 [服务咨询](https://github.com/yzc090718-eng/SkyPhone-CN/issues/new?template=service.yml) 留下不涉及隐私的需求概述，服务范围和费用另行约定。请勿在公开页面留下联系方式、付款信息或 Apple ID。

## 来源与许可

基于 [SkyPhone iOS](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254) 和 [cell-use](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee)，使用 [DeviceHub](https://github.com/JaviSoto/device-hub-ios)、[idevice](https://github.com/jkcoxson/idevice) 和 [WebRTC](https://github.com/stasel/WebRTC)，协议参考 [Freefall](https://github.com/colonelpanic8/freefall/blob/main/docs/protocol.md)。

本分支的改动与上游原始代码按 [Apache-2.0](LICENSE) 许可提供。保留 [NOTICE](NOTICE) 和 [第三方声明](THIRD_PARTY_NOTICES.md)，依赖沿用各自许可证。页首图标直接引用上游原图。Skydive 图形和商标的权利归各自权利人所有，不在代码许可范围内。图像文件不随本仓库源码分发，含这些素材的构建仅供个人使用。详见[修改记录](MODIFICATIONS.md)。
