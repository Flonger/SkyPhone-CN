#!/usr/bin/env python3
"""Create a separate SkyPhone build tree without the bundled VPN. Use --artwork-source for offline preparation."""
import argparse
import hashlib
import json
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT = ROOT.parent / "SkyPhone-External"
IPA = "SkyPhone-External-unsigned.ipa"
FLAG = "SKY_EXTERNAL_ONLY"
APP = "Payload/CellUseDemo.app/"
ACTIVITY = APP + "PlugIns/SkydiveActivity.appex/"
KEYBOARD = APP + "PlugIns/SkyPhoneKeyboard.appex/"

# No checkout metadata, generated projects, local xcconfig, developer credentials or caches.
DIRECTORIES = ("Config", "Docs", "Examples", "Licenses", "Patches", "Runtime",
               "Scripts", "Sources", "Tests")
FILES = ("Package.swift", "dependencies.json", "LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md",
         ".gitignore", ".gitattributes")
EXCLUDE = shutil.ignore_patterns(
    ".git", ".build", ".swiftpm", "DerivedData", "Package.resolved", "*.xcodeproj", "*.xcworkspace",
    "xcuserdata", "Local.xcconfig", "SkyPhone.entitlements", "EmbeddedTunnelHost", "Templates",
    ".env*", "*.mobileprovision", "*.mobiledevicepairing", "*.p8", "*.p12", "*.pem", "*.key",
    "*.pfx", "*.ipa", "*.xcarchive", "*.log", "__pycache__", "*.pyc", ".DS_Store",
)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def exclude(folder, names):
    skip = set(EXCLUDE(folder, names))
    for name in names:
        path = Path(folder) / name
        if path.is_symlink() or getattr(path, "is_junction", lambda: False)():
            skip.add(name)
    return skip


def render_project(text):
    # Restrict edits to the expected XcodeGen layout and reject drift rather than
    # generating a partially stripped target or dropping unrelated capabilities.
    tunnel = re.compile(r"^  GlideTunnel:\n(?:    [^\n]*\n)+(?=^  SkydiveActivity:)", re.M)
    text, count = tunnel.subn("", text)
    require(count == 1, "找不到预期的 GlideTunnel 扩展定义，未生成副本。")
    dependency = "      - target: GlideTunnel\n        embed: true\n"
    entitlements = "        CODE_SIGN_ENTITLEMENTS: Config/SkyPhone.entitlements\n"
    for marker in [dependency, entitlements]:
        require(text.count(marker) == 1, "应用依赖布局已变化，未生成副本。")
    keyboard_flag = '        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) SKY_KEYBOARD_EXTENSION"'
    require(text.count("SWIFT_ACTIVE_COMPILATION_CONDITIONS") == 1 and
            text.count("SKY_KEYBOARD_EXTENSION") == 1 and keyboard_flag in text.splitlines(),
            "主工程仅允许键盘扩展设置专用 Swift 编译条件。")
    setting = '        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) SKY_EXTERNAL_ONLY"\n'
    text = text.replace(dependency, "").replace(entitlements, setting)
    require(not any(key in text for key in ("GlideTunnel", "EmbeddedTunnel", "CODE_SIGN_ENTITLEMENTS")),
            "发现残留的内置 VPN 扩展或签名配置。")
    require(text.count(FLAG) == 1, "编译条件不唯一。")
    app = text.partition("\n  CellUseDemo:\n    type: application\n")[2].partition("\nschemes:")[0]
    for required in (setting, "        product: CellUseTunnel\n",
                     "      - path: Examples/KeyboardShared\n",
                     "      - target: SkydiveActivity\n        embed: true\n",
                     "      - target: SkyPhoneKeyboard\n        embed: true\n"):
        require(app.count(required) == 1, "应用缺少必要编译设置、共享源码或扩展依赖。")
    require("  SkydiveActivity:\n    type: app-extension" in text, "实时活动扩展定义缺失。")
    keyboard = text.partition("\n  SkyPhoneKeyboard:\n    type: app-extension\n")[2].partition("\n  CellUseDemo:")[0]
    for required in (keyboard_flag, "      - path: Examples/SkyPhoneKeyboard", "      - path: Examples/KeyboardShared",
                     "        INFOPLIST_FILE: Config/Keyboard.plist",
                     "        PRODUCT_BUNDLE_IDENTIFIER: $(PROBE_BUNDLE_ID).keyboard",
                     "        APPLICATION_EXTENSION_API_ONLY: YES"):
        require(required in keyboard.splitlines(), "键盘扩展定义不完整。")
    return text


def check_inputs(root):
    ent = plistlib.loads((root / "Config/SkyPhone.entitlements").read_bytes())
    require(set(ent) == {"com.apple.developer.networking.networkextension",
                         "com.apple.developer.usernotifications.time-sensitive"},
            "主工程签名权限已变化，须人工确认后再生成。")
    device = json.loads((root / "dependencies.json").read_text(encoding="utf-8"))["deviceHub"]
    for name in ("probePatch", "rustLockPatch"):
        spec = device[name]
        path = (root / spec["path"]).resolve()
        require((root / "Patches") in path.parents, "补丁路径异常。")
        require(hashlib.sha256(path.read_bytes()).hexdigest() == spec["sha256"],
                "依赖补丁校验失败，请保留源文件的 LF 换行和原始字节。")


def check_tree(root):
    app = root / "Examples/CellUseDemo"
    required = [
        "Scripts/bootstrap.py", "Scripts/test-bootstrap.py", "Scripts/build-macos.sh", "Scripts/prepare-artwork.py",
        "Scripts/build-glide-pairing.sh", "Scripts/enable-quick-launch.py", "Scripts/package-unsigned.py",
        "Patches/idevice-cryptex.patch", "Patches/pair-setup.rs", "Patches/phone-ddi.rs",
        "Patches/key-completion.rs", "Patches/quick-launch.rs", "Patches/png-input-loop.rs",
        "Licenses/DeviceHub-MIT.txt", "Licenses/webpki-roots-CDLA.txt",
        "Config/Project.xcconfig", "Config/Local.xcconfig.example", "Runtime/Package.swift",
        "Sources/CellUseTunnel/TunnelConfiguration.swift",
        "Runtime/Sources/PhoneProbeRouting/VPNRouteCheck.swift",
        "Examples/SkydiveActivity/SkydiveWidget.swift", "Examples/SharedBrand/SkydiveAttributes.swift",
        "Config/Keyboard.plist",
    ]
    for directory in ("SkyPhoneKeyboard", "KeyboardShared"):
        require(any(p.stat().st_size for p in (root / "Examples" / directory).rglob("*.swift")),
                f"键盘源码缺失：{directory}")
    required.extend("Examples/CellUseDemo/" + name for name in (
        "PhoneProbeApp.swift", "PhoneSetup.swift", "GlideHome.swift", "GlideLive.swift",
        "SkyPhoneLink.swift", "SkyLanguage.swift", "SkyMessages.swift", "SkyNetworkView.swift",
        "SkyLoopCheck.h", "SkyLoopCheck.c", "SkydiveBridge.h", "SkydiveAudio.h", "SkydiveAudio.m",
        "Launch.storyboard", "PrivacyInfo.xcprivacy", "App.xcassets/AppIcon.appiconset/Contents.json",
        "zh-Hans.lproj/InfoPlist.strings", "zh-Hans.lproj/AppShortcuts.strings", "zh-Hans.lproj/Localizable.strings",
        "en.lproj/AppShortcuts.strings",
    ))
    for catalog in (root / "Examples").rglob("Contents.json"):
        for item in json.loads(catalog.read_text(encoding="utf-8")).get("images", []):
            if item.get("filename"):
                required.append(catalog.parent.relative_to(root) / item["filename"])
    for name in required:
        file = root / name
        require(file.is_file() and file.stat().st_size > 0, f"构建副本缺少源文件或资源：{name}")
    link = (app / "SkyPhoneLink.swift").read_text(encoding="utf-8")
    require("#if " + FLAG in link and "#if !" + FLAG in link and "SkyLoopCheck()" in link,
            "找不到外部 VPN 条件编译或回环检测。")
    require("SkyLoopCheck.h" in (app / "SkydiveBridge.h").read_text(encoding="utf-8"),
            "Swift 桥接头未包含回环检测声明。")


def check_extensions(info, activity, keyboard, *, packaged):
    for key in ("CFBundleVersion", "CFBundleShortVersionString"):
        require(info[key] == activity[key] == keyboard[key], f"扩展与应用版本不匹配：{key}")
    require(info.get("NSSupportsLiveActivities") is True and
            activity["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
            "实时活动配置缺失。")
    extension = keyboard["NSExtension"]
    attributes = extension["NSExtensionAttributes"]
    module = "SkyPhoneKeyboard" if packaged else "$(PRODUCT_MODULE_NAME)"
    require(keyboard["CFBundleDisplayName"] == "SkyPhone 中文输入" and
            extension["NSExtensionPointIdentifier"] == "com.apple.keyboard-service" and
            extension["NSExtensionPrincipalClass"] == module + ".KeyboardViewController" and
            attributes["PrimaryLanguage"] == "zh-Hans" and attributes["RequestsOpenAccess"] is False,
            "键盘扩展入口、语言或完全访问设置不符合预期。")
    if packaged:
        require(activity["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".activity" and
                keyboard["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".keyboard" and
                keyboard["CFBundleExecutable"] == "SkyPhoneKeyboard",
                "扩展与应用包信息不匹配。")


def prepare(output, artwork_source=None):
    output = output.resolve()
    require(output != ROOT and ROOT not in output.parents, "请为副本选择主工程以外的新目录。")
    require(not output.exists(), "目标目录已存在。请另选新目录，不覆盖现有内容。")
    check_inputs(ROOT)
    source_spec = ROOT / "project.yml"
    original = source_spec.read_bytes()
    variant = render_project(source_spec.read_text(encoding="utf-8"))
    output.parent.mkdir(parents=True, exist_ok=True)
    # A failed download or verification must not leave a partial destination.
    with tempfile.TemporaryDirectory(prefix=".skyphone-", dir=output.parent) as tmp:
        stage = Path(tmp) / "prepared"
        stage.mkdir()
        populate(stage, variant, artwork_source)
        require(source_spec.read_bytes() == original, "构建期间主工程已变化，请检查。")
        require(not output.exists(), "目标目录已存在，未覆盖。")
        stage.rename(output)
    return output


def populate(output, variant, artwork_source):
    for name in DIRECTORIES:
        require(name not in exclude(ROOT, [name]), f"源目录不可为链接：{name}")
        shutil.copytree(ROOT / name, output / name, ignore=exclude)
    for name in FILES:
        require(not (ROOT / name).is_symlink(), f"根目录文件不可为符号链接：{name}")
        shutil.copy2(ROOT / name, output / name)
    (output / "project.yml").write_bytes(variant.encode("utf-8"))
    art = [sys.executable, str(output / "Scripts/prepare-artwork.py")]
    if artwork_source is not None:
        art.extend(["--source", str(artwork_source.resolve())])
    subprocess.run(art, check=True)
    check_tree(output)
    require(not (output / "Config/SkyPhone.entitlements").exists(), "签名文件未清理。")
    require(not (output / "Config/Local.xcconfig").exists(), "不应包含本地签名设置。")
    info = plistlib.loads((output / "Config/Info.plist").read_bytes())
    activity = plistlib.loads((output / "Config/Activity.plist").read_bytes())
    keyboard = plistlib.loads((output / "Config/Keyboard.plist").read_bytes())
    check_extensions(info, activity, keyboard, packaged=False)


def check_package(path):
    with zipfile.ZipFile(path) as archive:
        names = set(archive.namelist())
        require(archive.testzip() is None, "IPA 文件损坏。")
        require(APP + "CellUseDemo" in names and ACTIVITY + "SkydiveActivity" in names and
                KEYBOARD + "SkyPhoneKeyboard" in names, "应用、实时活动或键盘可执行文件缺失。")
        plugins = {name.split(".appex/")[0] + ".appex/" for name in names if ".appex/" in name}
        require(plugins == {ACTIVITY, KEYBOARD}, "嵌入式扩展应仅包含实时活动和中文键盘。")
        info = plistlib.loads(archive.read(APP + "Info.plist"))
        activity = plistlib.loads(archive.read(ACTIVITY + "Info.plist"))
        keyboard = plistlib.loads(archive.read(KEYBOARD + "Info.plist"))
        check_extensions(info, activity, keyboard, packaged=True)


def build(output):
    subprocess.run(["bash", "Scripts/build-macos.sh"], cwd=output, check=True)
    package = output / ".build/cell-use-demo-unsigned.ipa"
    check_package(package)
    shutil.copy2(package, output / IPA)
    print(f"已生成并检查未签名包：{output / IPA}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT, help="主工程之外的新目录")
    parser.add_argument("--build", action="store_true", help="在 macOS 运行原有构建脚本并检查未签名包")
    parser.add_argument("--artwork-source", type=Path, help="从固定版本的本地上游源码目录读取图标等素材，不联网获取图片")
    args = parser.parse_args()
    if args.build and sys.platform != "darwin":
        parser.error("--build 需要 macOS 与 Xcode 27。省略此参数可生成构建副本，离线准备时请提供 --artwork-source。")
    output = prepare(args.output, args.artwork_source)
    print(f"已生成仅外部 VPN 构建副本：{output}", flush=True)
    if args.build:
        build(output)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, zipfile.BadZipFile) as exc:
        sys.exit(f"准备或构建未完成：{exc}")
