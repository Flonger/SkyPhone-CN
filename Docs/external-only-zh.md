# 构建无内置 VPN 的 SkyPhone CN

[首次使用](SkyPhone-ZH.md) · [113 功能说明](SkyPhone-113-ZH.md) · [English](setup.md)

公开仓库的构建入口是 `Scripts/prepare-external.py`。它在仓库外生成独立工程，移除 `GlideTunnel` 扩展和主应用原有的网络扩展签名配置，保留 `SkydiveActivity` 和 `SkyPhoneKeyboard` 两个扩展。源仓库仍包含上游的可选隧道库和示例。直接编译根目录的原始工程，得到的配置会与本文不同。

## 在 Mac 上构建

准备 Xcode 27、Git、Python 3、XcodeGen、ripgrep、rustup 和 Cargo。首次构建需要联网下载固定版本的依赖。选择 Xcode 27 作为命令行开发工具，然后运行以下命令。

```sh
git clone https://github.com/yzc090718-eng/SkyPhone-CN.git
cd SkyPhone-CN
python3 Scripts/prepare-external.py --output ../SkyPhone-External --build
```

输出路径必须是仓库之外的**新目录**。若路径已存在，换用另一个目录名。脚本生成 Xcode 工程、编译真机目标、运行测试并核对 IPA 内的扩展及版本号。成功后，未签名包位于 `../SkyPhone-External/SkyPhone-External-unsigned.ipa`。

只需准备副本时可省略 `--build`。这一步可在 Windows 使用 Python 3 完成。iOS 编译仍需有 Xcode 27 的 macOS 环境。

## 使用本地素材

个人构建默认从 [上游固定版本](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254) 获取 Skydive 蓝云箭头、启动背景及相关素材。脚本在构建副本里核验全部七个文件的 SHA-256，只有全部通过才会写入。已核验的文件可直接复用。图像文件没有纳入本仓库的 Apache-2.0 代码许可，请勿提交到仓库或公开分发包含这些素材的安装包。

如果已有该版本的上游源码，指定它的根目录即可离线准备副本。将下面的路径换成实际目录，目录内应包含上游的 `Examples` 和 `Docs`。

```sh
python3 Scripts/prepare-external.py --output ../SkyPhone-External --artwork-source "/path/to/skydive-ios"
```

如需继续编译可在 Mac 上追加 `--build`。离线选项只针对图像素材，其他依赖仍可能需要联网。若选择根目录的内置 VPN 工程，`bash Scripts/build-macos.sh` 也会自动准备素材。可提前运行 `python3 Scripts/prepare-artwork.py --source "/path/to/skydive-ios"`，或把该目录设为环境变量 `SKYPHONE_ARTWORK_SOURCE`。手动使用 XcodeGen 时须先运行素材脚本。用 `python3 Scripts/prepare-artwork.py --check` 验证现有文件，不会下载或写入。校验不通过时请先移开冲突文件，再用固定版本重试。

## 在自己的 GitHub 仓库手动编译

1. 在 GitHub 上派生[本项目](https://github.com/yzc090718-eng/SkyPhone-CN)，检查工作流和账户的 Actions 用量设置。源码就在根目录，构建无需额外上传压缩包。
2. 进入自己仓库的 Actions，选择手动构建工作流，点击 **Run workflow** 并选择分支。此流程无需 Apple 账号、证书或手机配对数据。
3. 构建成功后，在这次运行的 Artifacts 中下载产物并解压。IPA 仍需自行签名。构建成功只能证明生成和检查了未签名包。

## 签名安装

如在 Mac 上继续，进入生成的工程目录运行以下命令。

```sh
cd ../SkyPhone-External
cp Config/Local.xcconfig.example Config/Local.xcconfig
open CellUseDemo.xcodeproj
```

首次创建配置文件时，将 `PROBE_BUNDLE_ID` 设为自己的唯一主应用标识，将 `PROBE_TEAM` 设为自己的开发团队。已有配置文件时直接编辑，避免重复复制覆盖。三个目标使用同一团队。以主应用标识 `B` 为例，各目标标识应分别为 `B`、`B.activity` 和 `B.keyboard`。这些符号表示格式，请替换为实际值。

在 Xcode 里选择 `CellUseDemo` 和已连接的 iPhone。需要中文键盘时先完成下一节的 App Group 配置，再选择 **Product → Run**。若自行重签 IPA，也需保留两项扩展并核实重签后的标识、签名权限和描述文件。请勿提交本地配置、证书、描述文件或配对记录。

## 键盘自检

1. 在主应用和键盘扩展的 **Signing & Capabilities** 中都添加 App Groups，选中同一个 `group.B`。其中 `B` 必须是**最终签名后的完整主应用标识**。两份描述文件都须允许该群组。脚本不会代为注册群组。
2. 在 iOS「设置」→「通用」→「键盘」→「键盘」→「添加新键盘」选择「SkyPhone 中文输入」。保持「允许完全访问」关闭。
3. 打开 SkyPhone CN「设置」→「微信与键盘输入」。点空白测试框，用地球键切到 SkyPhone 键盘，点「试填」，再点键盘「填入」。看到「键盘已连接」说明本次手动填入成功。
4. 如找不到键盘，检查扩展是否被移除。如显示「共享容器不可用」，检查主包与键盘签名中的同名 App Group、团队和描述文件，再重新安装。部分签名方式会改写标识或移除扩展权限。开启完全访问不能补齐签名权限。

键盘只读主应用写入的短期草稿。宿主应用可以禁用第三方键盘，密码输入等受保护场景也可能切回系统键盘。完成键盘自检后，还需分别验证本机网络回环、设备配对和语音会话。
