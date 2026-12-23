<!-- Modified by the SkyPhone CN project for the public 113 release. -->
# Build and set up SkyPhone CN on iPhone

Updated for the independent [SkyPhone CN fork](https://github.com/yzc090718-eng/SkyPhone-CN) of [SkyPhone for iOS](https://github.com/anandx/skydive-ios/tree/6470130451b2d5246e930a66ccf7bd1a53e8a254). See the [Chinese build guide](external-only-zh.md) and [Chinese setup guide](SkyPhone-ZH.md).

## Requirements

Use a physical iPhone running iOS 27 or later, an external VPN that supports the local loopback route, and a ChatGPT account with access to the online service. This fork does not supply a VPN server, subscription or service entitlement. An Apple development team and compatible provisioning profiles are needed to install a development build.

## Build from source

On macOS, select Xcode 27 and install Git, Python 3, XcodeGen, ripgrep, rustup and Cargo. Connect to the internet for dependency resolution. Run these commands from a directory where the two new folders can be created.

```sh
git clone https://github.com/yzc090718-eng/SkyPhone-CN.git
cd SkyPhone-CN
python3 Scripts/prepare-external.py --output ../SkyPhone-External --build
```

Choose a new output path outside the checkout. The generator removes the `GlideTunnel` target and its embedding dependency in the copy. It keeps the keyboard and Live Activity extensions. The original repository still contains the tunnel library and [developer examples](embedded-tunnel.md). Building the unmodified root project uses a different configuration.

The build script checks dependency patches, prepares the Rust libraries, runs XcodeGen, compiles a device target and runs Swift tests. The checked package is `../SkyPhone-External/SkyPhone-External-unsigned.ipa`. It requires signing before installation.

Omit `--build` to prepare only the source copy on another OS. You can also fork the repository and manually run its build workflow from Actions in your fork. Review the workflow and your account's runner usage before starting. A successful run produces unsigned artifacts and requires no Apple signing credentials.

## Personal artwork

The README links to the original Skydive icon. The source archive omits the artwork files. For personal builds, the standard scripts fetch them from the pinned upstream revision and verify all seven SHA-256 digests. Third-party artwork and trademarks remain outside the code license. Do not publish the resulting assets or IPA.

For offline artwork preparation, pass `--artwork-source "/path/to/skydive-ios"` to `prepare-external.py` or set `SKYPHONE_ARTWORK_SOURCE` to a checkout of commit `6470130451b2d5246e930a66ccf7bd1a53e8a254`. Other build dependencies may still require a network connection. For the native root project, `bash Scripts/build-macos.sh` handles this step. Before running XcodeGen manually, use `python3 Scripts/prepare-artwork.py` with the optional `--source` directory. Use `--check` to verify the existing files without downloading or writing anything.

## Sign and install

For a first local build, enter the generated folder and create your local settings file. Keep an existing settings file if you already have one.

```sh
cd ../SkyPhone-External
cp Config/Local.xcconfig.example Config/Local.xcconfig
open CellUseDemo.xcodeproj
```

Set `PROBE_BUNDLE_ID` to a unique identifier you control and `PROBE_TEAM` to your development team. Choose the same team for all three targets. For a final main application identifier represented by `B`, the activity and keyboard identifiers must be `B.activity` and `B.keyboard`. Keep both extensions when re-signing.

### Enable Chinese keyboard sharing

In Signing & Capabilities, add the same App Group to the main app and the keyboard extension. Use `group.B`, substituting the **actual final main app identifier** for `B`. Each target's signature and provisioning profile must authorize this identifier. A signing tool may replace the bundle IDs or strip capabilities. The unsigned build cannot check the final entitlements.

Choose the `CellUseDemo` scheme and your iPhone in Xcode, then select **Product → Run**. To use the keyboard, go to **Settings → General → Keyboard → Keyboards → Add New Keyboard** and add **SkyPhone 中文输入**. Leave **Allow Full Access** off. The app writes temporary draft data and the keyboard reads the shared container. Full Access cannot fix missing group entitlements.

Open **WeChat & Keyboard Input** in SkyPhone settings. Focus the empty test field, use the globe key to switch to the SkyPhone keyboard, tap **Try** and then **填入**. The sample text **键盘已连接** confirms manual insertion. A host app can reject third-party keyboards. Protected fields may switch to the system keyboard.

## Pair and connect

Keep the phone unlocked. Connect your preferred VPN and check its support for local loopback to `10.7.0.1/32`. If your provider exposes an include-route switch for that address, note its initial value before changing it. The address points to the device's local control path. Run **Check connection** in the app to verify the local path and website reachability separately.

Sign in to ChatGPT and open **Phone control**. Grant local network access if prompted. Keep the app in the foreground during discovery and during live-session startup.

### Check Developer Mode before pairing on iOS 27

Open **Settings → Privacy & Security → Developer Mode**. Follow the system prompts to enable it, including any restart and confirmation. If the entry is missing, retry discovery in SkyPhone and reopen Settings. Check Local Network access for SkyPhone. Connecting to a trusted Mac with Xcode can help expose the Developer Mode setting.

Return to SkyPhone and start pairing. Look for the advertised host on the Developer Mode page while the pairing request is active. If it disappears, restart discovery from the app.

**When iOS asks for the device passcode, use the iPhone unlock passcode.** Enter the six-digit number shown in SkyPhone only when iOS explicitly asks for a pairing code. Cancel an ambiguous prompt. Repeated passcode errors can lock your device.

## Prepare developer services

After pairing, the app checks the developer image on the authenticated device. If prompted, select **Prepare iPhone** and keep the app open. The optional flow downloads a pinned developer image, verifies the files and contacts Apple over HTTPS for personalization using device identifiers and a fresh nonce. See [dependency notices](../THIRD_PARTY_NOTICES.md). No Apple disk image is distributed in this repository.

Run the microphone and phone-control tests separately. When ready, follow the [first session guide](demo.md). Review [data flows](onboarding-analytics.md) before sharing your screen.
