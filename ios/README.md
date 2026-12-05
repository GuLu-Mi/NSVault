# NS Vault for iPhone and iPad

NS Vault 的最低部署目标为 iOS/iPadOS 17.0，设备构建架构为 arm64。初始版本为 `0.4.0`，build 为 `1`，默认 Bundle ID 为 `app.nsvault.ios`。工程以 `ZYXWVU1/NSVault` 的 `main` 提交 `ae67898e74a68b65ca4bf9fe4272b9414b072511` 为移植基线。iOS 的检查更新入口读取该仓库的正式发行，现有平台的发行和封面素材仍来自 `GuLu-Mi/NSVault`。[移植计划](../docs/superpowers/plans/2026-12-05-nsvault-ios-port.md) · [iOS 发布页](https://github.com/ZYXWVU1/NSVault/releases) · [素材来源](../catalog/SOURCES.md)

收藏可以通过「设置」导入或导出 JSON v1–v6 备份。备份包含收藏、心愿单和自定义卡信息。相册原件可通过配对同步迁移，也可从系统界面分享原文件。打开设备同步后，在同一局域网内输入对方的 IPv4 地址、可选端口和配对码，或扫描带地址的 `nsvault://sync/pair` 二维码。两端保持前台并允许本地网络访问。邀请有效期为三分钟。iOS 自签路径使用单播，无需组播 entitlement。[Apple 本地网络权限说明](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

## 在 macOS 构建并验证

工作流使用 Apple Silicon runner `macos-26`、Xcode 26.6、Go 1.26.7、Node.js 24 和 Python 3.13。首次运行资源准备需要下载封面发布包和 npm 依赖。共用封面脚本会校验上游 tar 的 SHA-256。项目和共享 scheme 均位于 `ios/NSVault.xcodeproj`。[GitHub runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) · [Xcode 26.6 runner 镜像](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)

从仓库根目录运行以下命令。也可在 GitHub Actions 打开 **iOS arm64 IPA** 并选择 **Run workflow**。

```bash
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
xcodebuild -version
go version
node --version
xcrun --sdk iphoneos --show-sdk-version
python3 -m venv .build/ios/python
source .build/ios/python/bin/activate
python3 -m pip install -r ios/tools/requirements.txt playwright==1.58.0
(cd sync && go test ./...)
bash ios/tools/prepare-web.sh
node --test ios/tools/test_platform.mjs
python3 -m playwright install chromium webkit
python3 ios/tools/test_web.py .build/ios/Web
bash ios/tools/build-sync.sh
xcodebuild -list -project ios/NSVault.xcodeproj
xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -showdestinations
```

用上述命令列出的 iPhone 模拟器 UUID 设置 `IOS_SIM_UDID`。在真机时可在 Xcode scheme 的 Run arguments 加 `--web-probe`。已安装的 IPA 也可通过系统「设置 → NS Vault → Run WebKit probe on next launch」打开探针，随后结束并重新打开 App。

```bash
: "${IOS_SIM_UDID:?Set IOS_SIM_UDID to an available iPhone simulator UUID}"
xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -configuration Debug \
  -destination "platform=iOS Simulator,id=$IOS_SIM_UDID" \
  -derivedDataPath .build/ios/simulator -parallel-testing-enabled NO \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO test
```

`ProbeTests.testRealWebKitProbe` 以 App 内的 `WKWebView` 运行探针，检查进程内 Go、模块、目录 fetch、日历 iframe、安全上下文、Crypto、媒体和 3D。设备上做首装时记录完整结果，并在飞行模式、拒绝本地网络访问、切到后台再返回后重跑。

```bash
build_number=1
xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath .build/ios/device \
  ARCHS=arm64 CURRENT_PROJECT_VERSION="$build_number" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

app=.build/ios/device/Build/Products/Release-iphoneos/NSVault.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Info.plist")
ipa="NSVault-iOS-$version-arm64-unsigned.ipa"
bash ios/tools/package-ipa.sh "$app" ".build/ios/$ipa"
bash ios/tools/verify-ipa.sh --unsigned ".build/ios/$ipa"
(cd .build/ios && shasum -a 256 "$ipa" > "$ipa.sha256" && shasum -a 256 -c "$ipa.sha256")
```

归档内含 `Payload/NSVault.app`。验证脚本核对 arm64 设备平台、最低版本、Bundle ID、资源 SHA-256 和签名状态。链接器可能添加 ad hoc 签名，安装仍需要有效的 Apple 签名与配置描述文件。通过 Actions 下载的构件包含一个 unsigned IPA、其 `.sha256` 文件和构建报告。发布含有游戏素材的构件前，按仓库说明确认所需发行权限。[项目许可](../LICENSE) · [上游素材声明](https://github.com/GuLu-Mi/NSVault#许可证)

## 用免费 Apple Account 从 Xcode 安装

1. 完成资源和静态库准备。在 Xcode 的 Settings → Accounts 登录自己的 Apple Account。打开 `NSVault.xcodeproj`，在 App target 的 Signing & Capabilities 启用自动签名并选择 Personal Team。
2. 复制 `Config/Local.example.xcconfig` 为 `Config/Local.xcconfig`，设置可注册的 Bundle ID 和团队。也可以用 `PRODUCT_BUNDLE_IDENTIFIER` 和 `DEVELOPMENT_TEAM` 构建设置覆盖。
3. 解锁 iPhone，连接 Mac 并接受信任提示。在「设置 → 隐私与安全性 → 开发者模式」启用 Developer Mode 后按系统提示重启与确认。选中该设备，点击 Run，再打开 App 执行探针。
4. 免费 Personal Team 的 App ID、设备注册和配置描述文件受 Apple 限额约束，配置描述文件有效期为七天。到期前使用同一团队和同一最终 Bundle ID 重签。升级前先导出收藏备份。[Apple Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [注册并运行真机](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices) · [启用 Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)

## 用 Windows 和 AltStore Classic 重签 IPA

公开仓库的 Actions 构件可被有读取权限的 GitHub 用户下载。工作流在公开仓库仍构建和校验 IPA，并把 SHA-256 写入运行摘要。确认已获得随包素材的公开再分发许可后，可在仓库的 Actions 变量中将 `NSVAULT_ALLOW_PUBLIC_IOS_ARTIFACTS` 设为 `true` 以启用构件上传。个人自签交付可在私有仓库运行工作流，或在 Mac 上保留本地构件。

也可在公开仓库的构建分支提供短期公钥证书 `.github/ios-handoff-recipient.crt`，由 Actions 加密包含 IPA、校验文件和报告的 ZIP。下载构件并解包得到 `NSVault-iOS-build.cms` 后，持有本地私钥的人可用 OpenSSL 3 解密，再按下方流程验证 SHA-256。私钥保存在 Git 之外。

```powershell
openssl cms -decrypt -binary -inform DER -in NSVault-iOS-build.cms `
  -inkey <本地私钥路径> -out NSVault-iOS-build.zip
```

1. 从通过的 macOS Actions run 下载构件 ZIP 并解包。在 PowerShell 中把计算出的 IPA SHA-256 与 `.sha256` 的第一列比对。

   ```powershell
   $ipa = '.\NSVault-iOS-0.4.0-arm64-unsigned.ipa'
   $expectedHash = ((Get-Content -LiteralPath "$ipa.sha256" -Raw).Trim() -split '\s+')[0]
   $actualHash = (Get-FileHash -LiteralPath $ipa -Algorithm SHA256).Hash
   if ($actualHash -ne $expectedHash) { throw 'IPA SHA-256 mismatch' }
   ```

2. 按 AltStore 官方步骤安装 AltServer 和所需 Apple 组件。用 USB 接入并解锁 iPhone，接受信任提示，在 AltServer 菜单中选择 **Install AltStore** 与目标设备。按系统提示启用 Developer Mode，必要时在「设置 → 通用 → VPN 与设备管理」信任自己的开发团队。[AltStore Classic Windows 安装指南](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)
3. 把 IPA 放入 iPhone 的「文件」。在 AltStore **My Apps** 点 `+` 选 IPA，用自己的 Apple Account 重签并安装。也可按住 Shift 点击 AltServer 托盘图标，选择 **Sideload .ipa…** 直接侧载。用同一种签名工具和账号处理同一 App 的后续版本。[AltStore 的安装与刷新](https://faq.altstore.io/altstore-classic/your-altstore) · [AltServer 直接侧载说明](https://faq.altstore.io/release-notes/altserver)
4. 打开 App 并做首装验收。到期前用 AltStore 刷新或沿用 AltServer 直接重装的路径。AltStore 本身占用一个免费侧载 App 名额。记录首次安装、签名刷新和覆盖升级各自结果。

## 覆盖升级的真机演示

1. 在同一部 iPhone 上打开 build `1`。飞行模式下新增一份 NS 卡，强退重开后确认仍存在。导出 JSON 到 Files 后再导入，检查没有重复项。打开一个 NS2 卡带旋转 3D，导入并播放一个本地视频。
2. 恢复 Wi-Fi，与一台运行 0.4.0 的另一端通过 IP 和码配对，同步一次。确认收藏、设置、相册和配对均有可识别的测试数据，然后导出备份。
3. 在 Actions 手动运行时把 `build_number` 改为 `2`，或者用 `CURRENT_PROJECT_VERSION=2` 本地构建。保持上次的签名工具、Apple Account、团队和最终 Bundle ID。验证新包的 SHA-256 并重签后覆盖安装，保留旧安装。
4. 打开新版核对版本与 build，逐项检查收藏、设置、原始视频和已配对设备。再次手动同步。私下记录签名路径、两个构建号、两份 IPA SHA-256、最终 Bundle ID、iOS 版本和每项结果。日志排除账号信息、设备标识、配对码及密钥。

## 付费团队的开发签名和 Ad Hoc

在 Apple Developer 账户注册设备。开发调试使用 Apple Development 证书及 Development profile，Ad Hoc 使用 Apple Distribution 证书与相应 profile。在 Xcode 归档并通过 Organizer 的 Debugging 或 Release Testing 导出。需要命令行重现时使用当前 Xcode 导出的 `ExportOptions.plist`，以 `xcodebuild -help` 核对可用导出方式。

```bash
: "${IOS_TEAM_ID:?Set your local signing team}"
: "${IOS_EXPORT_OPTIONS:?Set your local ExportOptions.plist path}"
xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -configuration Release \
  -destination 'generic/platform=iOS' -archivePath .build/ios/NSVault.xcarchive \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$IOS_TEAM_ID" \
  -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath .build/ios/NSVault.xcarchive \
  -exportPath .build/ios/signed -exportOptionsPlist "$IOS_EXPORT_OPTIONS" \
  -allowProvisioningUpdates
```

解包已签 IPA 后运行 `codesign --verify --deep --strict Payload/NSVault.app`，再用 `codesign -d --entitlements :- Payload/NSVault.app` 和 `security cms -D -i Payload/NSVault.app/embedded.mobileprovision` 核对 entitlement、团队、最终 Bundle ID、注册设备和到期日。安装到已注册设备，验收成功后保存对应 IPA 及其单独的 SHA-256。签名材料和验收设备记录保存在 Git 之外。[注册设备发行](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices) · [Ad Hoc 配置描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile)

## 验收记录

以下各项以实际输出与设备记录为准。模拟器构建报告和真机结果分别留存。

| 验收项 | 待收集的结果 |
| --- | --- |
| Go 静态链接与 IPA | macOS Actions run、设备与模拟器 Mach-O 平台、IPA SHA-256。 |
| WKWebView 与移动界面 | 模拟器探针结果。另记录真机飞行模式、局域网拒绝与后台返回的探针，以及 iOS 17、较新 iOS、iPad 旋转和 VoiceOver。 |
| 免费账号和覆盖安装 | Personal Team 首装，AltStore 重签、刷新和 build 1 → 2 覆盖，逐项核对收藏、偏好、相册和配对。 |
| 数据兼容 | 确认 v1–v6 样本和 Android、Windows、macOS 0.4.0 双向导入导出的记录数与字段。真机检查 Files、分享和冷/热启动链接。 |
| 原生相册 | 照片与视频原件、重复导入、离线预览、超过 100 MB 的随机 seek 与取消，迁移前后 SHA-256。 |
| LAN `/v1` | iPhone 分别与 Android、Windows、macOS、另一 iPhone 配对。记录权限拒绝和恢复、错误/过期码、网络和地址变化、手动与自动同步、冲突和中断恢复。 |
| 原三端入口 | Windows/Android 原资源入口和 Go CLI 回归输出。macOS 原构建及用户数据接入仍需 macOS 验证。 |

截至本手册编写时，尚无已执行的 macOS Actions 构建、IPA、真机签名或覆盖升级记录。取得这些证据后填入上表，标记各机型、签名路径和数据方向的覆盖范围。
