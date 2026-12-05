# NS Vault iOS 移植与 IPA 自签名实施方案

> 给执行此方案的 Codex：按阶段完成复用验证、功能移植和真机验收。每个阶段先复现它要覆盖的问题，再实现并记录结果。Windows 可以完成源码工作，iOS 编译和模拟器验证交给 macOS，最后用实际签名账号和 iPhone 完成安装与覆盖更新测试。

**目标**　将 NS Vault 0.4.0 移植到 iPhone 和 iPad，保留跨平台 JSON 备份、卡带 3D、游戏相册以及前台局域网同步。交付可从源码复现的 Xcode 工程、可交给个人账号重签的 arm64 IPA 和签名安装说明。

**基线**　GitHub 仓库 `ZYXWVU1/NSVault` 默认分支为 `main`。下面的源码分析以提交 `ae67898e74a68b65ca4bf9fe4272b9414b072511` 为准，该提交可通过 GitHub 访问。README 中 `GuLu-Mi/NSVault` 是现有发布与素材来源。修改前先比较目标分支与基线，确认实际选择的版本号和发布地址。[目标仓库](https://github.com/ZYXWVU1/NSVault) · [基线提交](https://github.com/ZYXWVU1/NSVault/tree/ae67898e74a68b65ca4bf9fe4272b9414b072511)

**默认项目设置**　iOS/iPadOS 17.0 起，设备 arm64，iPhone 与 iPad 共用一个 App target，显示名 `NS Vault`。默认 Bundle ID `app.nsvault.ios`，由本地 `.xcconfig` 或命令行覆盖。首个 iOS 私用构建版本建议从 `0.4.0`、build `1` 起步。同一签名路径的覆盖更新持续使用同一最终 Bundle ID 和签名团队，并递增 build。CI 使用 Apple Silicon macOS runner，初始固定 Xcode 26.6 和 Go 1.26.7，开跑时打印并核实版本。Windows 只承担源码工作与取得 IPA 后的重签入口。[GitHub 托管 runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) · [macOS runner 镜像清单](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)

## 1. 现有源码与移植路线

| 现有入口 | iOS 的复用方式 |
| --- | --- |
| `android/src/main/assets/index.html`、`app.js`、`calendar.html`、`catalog-search.js`、`card-face.js`、`card-gloss.*`、`collection-sort.js`、`choices.js`、`generation-filter.*`、`custom-card.js` | 沿用移动端交互、目录搜索、样式和手势。用最小的平台适配改动支持 iPhone 安全区、键盘、iPad 布局以及原生文件界面。 |
| `android/src/main/assets/library.js` | 作为 JSON v1–v6 兼容、币种金额、上架时间与导入合并的现有实现。沿用业务规则。 |
| `android/src/main/assets/album.js`、`album-player.js`、`device-sync.js`、`sync-bridge.js` | 沿用相册入口、设备面板、冲突与同步进度的交互。iOS 接管系统选择器、原始文件与播放，设备同步适配为异步原生桥。 |
| `android/src/main/java/app/nsvault/android/VaultActivity.java`、`LocalSync.java`、`VaultUpdates.java` | 用作桥接口和生命周期参考。文件选择、WebView、同步运行方式、主题和更新处理分别接入 iOS API。 |
| `android/tools/assets.py`、`windows/tools/prepare-library.mjs`、`tools/package-covers.py`、`macOS/prepare-covers.sh` | 让同一个生成器产出 iOS 使用的 `releases.json`、`locales.json`、封面和缩略图，保持 Windows、Android 当前入口。 |
| `windows/src/viewer.js`、`windows/public/models/ns1.glb`、`windows/public/models/ns2.glb` | 沿用 Three.js、卡带模型和标签材质替换逻辑。两份 GLB 已入库，常规构建可以直接用。 |
| `sync/service.go`、`sync/library.go`、`sync/album.go` | 将现有 Go 引擎通过 C ABI 静态链接到 iOS。保留桌面与 Android 的命令行入口，以及三端的配对、冲突合并和媒体传输协议。 |
| `macOS/Library.swift`、`Catalog.swift`、`DeviceSync.swift`、`GameAlbum.swift`、`*.lproj/Localizable.strings` | 用于核对数据和交互。macOS 的陈列架与 3D 使用 `NSView`、AppKit 和 SceneKit，同步依赖子进程。资源仍从共享来源构建。 |

推荐使用 **UIKit 容器 + WKWebView + 进程内 Go**。这条路线直接利用 Android 现有的移动交互和 Windows 的 3D 渲染。SwiftUI 全原生版仍需重做陈列架、日期筛选、3D 和触控，会同时承担 UI 与数据兼容回归。可在长期维护时单独考虑原生界面，届时苹果推荐 RealityKit 作为新 3D 工作的方向。纯 Web 版适合展示目录，系统文件导入、设备同步和 IPA 交付仍需要原生容器。[SceneKit 迁移指南](https://developer.apple.com/documentation/realitykit/bringing-your-scenekit-projects-to-realitykit)

进程内有两个各自独立的监听器。Web 资源监听器只绑定 `127.0.0.1`，负责本地静态资源和经授权的展示资源。LAN 监听器由同步引擎管理，维持现有 TLS 协议。收藏持久化、文件导入和 Go 命令都通过 WebKit 消息桥由 Swift 调度。

## 2. 文件和接口约定

| 路径 | 职责 |
| --- | --- |
| `ios/NSVault.xcodeproj`、共享方案 `NSVault` | 构建 App、单元测试 `NSVaultTests` 和 UI 测试 `NSVaultUITests`。随仓库提交共享 scheme。 |
| `ios/Config/Base.xcconfig`、`ios/Config/Local.example.xcconfig` | 固定最低系统、目标设备和默认 ID，引入可选的 `Local.xcconfig`。后者加入忽略规则。 |
| `ios/NSVault/AppDelegate.swift`、`VaultWebViewController.swift`、`Info.plist`、`Assets.xcassets` | 单窗口入口、WebKit 实例、前后台状态、路由、启动界面和可追溯的 App 图标。 |
| `ios/NSVault/VaultBridge.swift`、`LibraryStore.swift`、`DocumentCoordinator.swift`、`MediaCoordinator.swift`、`SyncCoordinator.swift` | 依次负责桥协议、收藏与设置状态、文件选取、媒体导入与预览、同步会话。 |
| `ios/NSVault/ReleaseChecker.swift` | 在用户点击检查更新时读取配置仓库的 GitHub Releases，仅识别 iOS 正式 IPA。 |
| `ios/Web/ios-platform.js`、`ios/Web/ios.css` | 生成包中的 iOS 平台适配，保持现有共享文件结构和相对路径。 |
| `ios/tools/prepare-web.sh`、`ios/tools/build-sync.sh`、`ios/tools/package-ipa.sh`、`ios/tools/verify-ipa.sh` | 生成 Web 资源、生成 Go 静态库、归档 IPA、验证 IPA。产物统一放 `.build/ios/`。 |
| `sync/ios_exports.go`、`sync/ios_web.go`、`sync/ios_web_test.go`、`sync/service.go` | C ABI、loopback 资源服务、资源服务测试、保留 CLI 并开放同步引擎生命周期。与 cgo 或其他构建条件相关的文件须有对应 build tag，桌面 Go 回归须覆盖。 |
| `ios/Tests/Fixtures/`、`ios/README.md`、`.github/workflows/ios.yml` | 无个人数据的黄金样本、构建及自签手册、macOS 构建和构件工作流。 |

App 私有目录用 `Application Support/NSVault/`，其中 `library.json` 存 App 内部的记录数组，`library.previous.json` 供恢复已提交的上一快照，`sync/` 由 Go 管理，`sounds/` 存自选音效。偏好以 `UserDefaults` 为真源，媒体缩略图用 `Caches/NSVault/`，分享与导入中间文件使用 `tmp`。文件导入与磁盘写入独占串行，UI 在原生持久化成功后更新。读到异常 JSON 时提供恢复或导出损坏文件的入口并保留原件，等待用户选择后再初始化空库。

桥使用 `WKScriptMessageHandlerWithReply` 单入口 `vault`，协议为 `{v:1, id, op, payload}` → `{id, ok, result}` 或 `{id, ok:false, code}`。Swift 只接受当前 WebView 主框架、会话的 URL origin 和入口路径，验证方法、数据形状与大小，拒绝外部页面和 iframe 的调用。日历保留同源 iframe，通过主页面现有回调处理操作。大媒体走原生文件接口，桥只传 ID、元数据、状态等。取消系统选择器返回 `cancelled`，写入失败可重试。JS 回调使用结构化参数传值。[WebKit 消息处理](https://developer.apple.com/documentation/webkit/wkscriptmessagehandlerwithreply)

| 桥操作 | 输入与结果 |
| --- | --- |
| `bootstrap` | 返回记录、库修订号、已知偏好、显示版本、系统主题、当前可用能力。失败时显示恢复页。 |
| `library.replace` | `{baseRevision, records}`，提交成功返回新 revision。过期返回 `stale-revision`，UI 重读并让当前操作重新应用到最新记录。 |
| `preferences.set` | `{key, value}`，以白名单接受 `sort-key`、`sort-dir`、`vault-language`、`vault-fan`、`vault-cover-layout`、`vault-sounds`、`vault-theme` 等审计确认的键。 |
| `documents.importBackup`、`documents.exportBackup`、`documents.pickCover`、`documents.pickSound` | 在系统界面选择、保存或分享，结果返回文件内容或有界的图像/音效引用。 |
| `media.pick`、`media.list`、`media.preview`、`media.remove` | 使用规范 game ID 或已授权的媒体项标识，返回小型状态与列表。原始文件路径保持在 Swift/Go 内部。 |
| `sync.request` | 转换已知的 `status`、`view`、`ack`、`auto`、`invite`、`pair`、`manual`、`forget`、`resolve`、`sleep` 操作，返回现有 Go JSON 响应。iOS 地址设置在 Swift 入口单独验证。 |
| `links.ready`、`links.openSource`、`version.check`、`version.releases` | 页面接收冷启动和前台链接，外部来源交给系统浏览器。版本页可检测 iOS 发布构件并打开配置好的 HTTPS 发布页。 |

## 3. 实施顺序与验收

### 阶段 A · 先跑通 iPhone、WebKit 和 Go 工具链

- [ ] 用 Xcode 建立上表的 project、scheme 和两个测试 target。添加启动页面、配置文件、App 图标和基础 Swift 单测。用系统 Developer Mode 在一台 iPhone 上启动开发签名构建，同时跑一次 arm64 模拟器。
- [ ] `sync/ios_exports.go` 用 `//go:build ios && cgo` 暴露首次最小 ABI。设备和模拟器都用 `GOOS=ios GOARCH=arm64 CGO_ENABLED=1`，分别从 `xcrun --sdk iphoneos` 和 `xcrun --sdk iphonesimulator` 取 clang 和 SDK，传入正确的 target/minimum version 与 sysroot，运行 `go build -trimpath -buildmode=c-archive -o <绝对输出路径>/libVaultSync.a .`。单独生成头文件和库，目录按 SDK 区分。将匹配的库和头文件接到 Xcode，或用 `xcodebuild -create-xcframework -library … -headers …` 生成静态 XCFramework。静态产物参与链接。`sync/build.py` 保留已有平台入口。
- [ ] 用 `ios/tools/build-sync.sh` 把 Go 编译和校验做成可复现命令。用 `xcrun vtool -show-build` 核对最终可执行文件的 SDK 平台，`xcrun lipo -archs` 设备产物看到 `arm64`。两处都调用 Go 的 `ping` 返回 `pong`。Go 指针留在 Go 侧，C 接口使用实例句柄和明确所有权的 UTF-8 C 字符串，Swift 每次释放返回值。C ABI 设计为 `VaultSyncStart(dir,name,optionsJSON)` → UTF-8 JSON `{"handle":1}`、`VaultSyncRequest(handle,requestJSON)` → JSON、`VaultSyncStop(handle)`、`VaultFree(ptr)`。底层错误沿用 JSON，并恢复 Go panic 为可读的边界错误。后续请求在 Swift 专用队列里执行。[Go 的 iOS 与模拟器编译设置](https://go.googlesource.com/mobile/+/refs/heads/master/cmd/gomobile/env.go) · [cgo 文档](https://pkg.go.dev/cmd/cgo)
- [ ] `sync/ios_web.go` 实现 `VaultWebStart(bundleWebPath)` / `VaultWebStop(handle)` 配套的资源服务器，返回包含 `handle`、`origin`、`entryURL` 的 JSON。以 `tcp4` 绑定 `127.0.0.1:0`，使用随机会话路径前缀并校验 Host。只服务 `GET/HEAD`、受控根目录内的普通文件及明确登记的短期展示资源。设置 JS、JSON、WebP、GLB、WAV 的正确 MIME。处理 Range、取消、关闭和超时，有界读取媒体，禁止目录浏览。Web 内容设 CSP，限制到自身资源和必要的 `data:`/`blob:`，限制窗体和连接，并验证现有内联脚本所需的 hash 或 nonce。通过测试覆盖有效请求、错误 Host、错误会话、路径越界、缺失文件、错误方法和 Range 边界。测试服务器代码可在普通 Go 测试平台运行。
- [ ] 用一页探针和真实仓库的静态资源验证 ES modules、`fetch('releases.json')`、同源 `calendar.html` iframe、WebP、音频、`isSecureContext`、`crypto.randomUUID()`、`crypto.subtle`、WebGL 2 和 GLB。飞行模式、拒绝局域网权限、后台返回后重复验证。用 `NSAllowsLocalNetworking` 配合最小范围的 ATS 配置进行验证。先核对真机实际报错和 ATS，再考虑 `WKURLSchemeHandler` 分支方案。自定义 scheme 只有在同样通过模块、fetch、iframe、Crypto、GLB 及原生桥探针后才采用。[WebKit 对可信来源的实现](https://github.com/WebKit/WebKit/blob/main/Source/WebCore/page/SecurityOrigin.cpp) · [Apple ATS 本地联网配置](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowslocalnetworking)
- [ ] 验收 Handoff 为 `xcodebuild -list` 出现共享 scheme，模拟器和至少一台真机探针通过。WebGL 初始失败时保留 2D 功能并记录机型、iOS、控制台和最小复现，最终交付另需在支持设备上验收真实 3D。

### 阶段 B · 可离线的移动端界面与资源

- [ ] 修改 `android/tools/assets.py` 增加显式 `--ios --out <目录>`，沿用 `--windows` 与无参数生成方式。`ios/tools/prepare-web.sh` 可以从任意工作目录运行，构建前执行 `bash macOS/prepare-covers.sh`、`npm ci --prefix windows`，Python 使用项目固定的 Pillow 依赖。沿用上游 cover tar 的 SHA-256 校验。把 `index.html`、应用 JS/CSS 与生成内容合并到 `.build/ios/Web/`，原子替换或按清单清理旧文件。Web 包检查关键资源、两个 GLB、五种语言和 MIME。资源准备失败直接报缺失文件或素材校验不匹配。
- [ ] 将 `Web/` 按目录结构复制到 App resources，在 `VaultWebViewController` 使用安全区、系统状态栏和键盘避让，避免跟 `viewport-fit=cover` 里的内边距重复。配置 `allowsInlineMediaPlayback`，声音由用户操作触发。将平台差异集中到小型平台适配层。Android 仍用 `VaultLibrary`/`VaultSync`，Windows 仍用当前 Tauri 接口。保留 APK 测试现有注入接口。
- [ ] 将 `app.js`、`locale.js` 与需要读偏好的页面改为等待原生 `bootstrap` 后初始化。iOS JS 一律 `await` 持久化结果，移除对同步 `read/write` 返回值的依赖。原生偏好通过这一入口进入内存镜像，页面重建恢复语言、排序、主题、封面布局和音效；iOS origin 和端口可随进程刷新。`IndexedDB` 在 iOS 仅可作为可弃用缓存，禁止静默切到缓存存媒体原件。启动失败或 WebContent 进程被系统终止时展示重试并重新读原生记录。
- [ ] 延续陈列架、切卡、长按光栅、目录搜索、地区与世代、卡号和别名查找、多份实体卡、心愿单转入收藏、按币种排序、发售日历、语言/外观/音效。复用 `windows/src/viewer.js` 的 3D 模型、卡带标签和旋转，确保 Switch 与 Switch 2 都有材质。只在需要时加载大图和 3D，切换详情、进入后台或 WebGL context 丢失时释放资源，降级到原有 2D 封面。用真机验证快速横滑与光栅长按不会互抢，键盘不会阻塞保存。
- [ ] 验收飞行模式下首开可浏览搜索、编辑和删除。旋转 iPad 后列表与详情可用。切换语言、主题和排序后强退仍保留。用 VoiceOver 验证新建、编辑、关闭详情、导入/导出可操作。沿用 Chromium 测试，并新增同一移动包的 Playwright WebKit 测试。最终行为以真实 WKWebView 为准。

### 阶段 C · 收藏、备份、文件和深链接

- [ ] 以 `library.js` 原语实现导入前完整校验、现有逐项合并和导出最小兼容 schema。备份键为 `version`、`rows`、`wishes`，接受 1–6 版。测试 `catalogMarket=CHT` 和 HK/TW、目录 `legacyIDs`、UUID 大小写、多份同款、实体版本与自定义卡、手工卡号、自填上架时间和购买日期、未记录价格和实际 0 元、目标价与实际成交价可用不同币种。`addedAt` 存自 2001-01-01 UTC 起的秒，页面内部是 Unix 毫秒。`acquired` 作为购买日字符串保留，避免时区导致日期挪动。备份与 Go 均继续用原币种与整数分规则。
- [ ] 用 `UIDocumentPickerViewController` 选择 JSON 和音频，安全作用域 URL 用完释放，导入完成前把内容复制或读取到 App 受控目录。导出先生成 `NSVault-Collection.json`，通过文件选择器保存或分享面板分享。自定义卡封面走 Photos picker 或 Files，按 `custom-card.js` 现有字段、格式与大小限制压缩和校验。取消、超限、无法读取、不支持版本有各自错误。收藏导入先完整验证再提交。使用 `NSFileCoordinator` 处理需要协调访问的文档提供者。
- [ ] `LibraryStore` 用单一串行队列或 actor，先写临时文件再原子替换。保存失败保留上次已提交快照，保持编辑中的表单。测试坏备份、伪造 schema、重复 UUID、合并两次、损坏主文件、过期 revision、写入失败和强退恢复。初始文件来自 Android/macOS/Windows 的 0.4.0 标准输出与手工构造的旧版 fixture，提交脱敏后的 JSON。将 iOS 导出分别导回三端，并检查核心字段和记录数。
- [ ] 在 `CFBundleURLTypes` 注册 `nsvault`，只接受源码已支持的 `nsvault://collection/add` 和 `nsvault://sync/pair`。通过 `URLComponents` 校验 host、精确 path、参数键、值长度与配对地址。冷启动缓存到 `links.ready` 后交给现有 `window.receiveEntryLink`，热启动直接交给前台页面。重复分发要防重，链接只预填编辑/配对表单，由用户确认保存或连接。外部来源及 Releases 由系统打开 HTTPS。版本模块读取 `CFBundleShortVersionString` / `CFBundleVersion`，入口提示从发布页下载后按原签名方式安装。[Apple 自定义 URL scheme 文档](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)
- [ ] `ReleaseChecker` 在用户点击检查更新时请求明确配置的发布仓库。只匹配正式发行中的 `NSVault-iOS-<version>-arm64-unsigned.ipa`，跳过草稿、预发布和 Android/桌面工件，按数值比较三段版号。覆盖未发布 iOS、已有最新版、发现新版、离线四种状态。新版本入口打开发布页，由用户下载并按原账号重签。只有 Actions 构件时显示当前版本及下载说明。
- [ ] 验收 1–6 版导入黄金样本、三端双向备份检查，以及设备上的 Files、共享菜单、冷/热启动链接。界面写明收藏 JSON 包含记录与自定义卡信息，游戏相册原件通过同步迁移。

### 阶段 D · 相册原件、缩略图和原生预览

- [ ] `MediaCoordinator` 使用 PhotosUI (`PHPickerViewController` 或 `PhotosPicker` 文件表示) 与 Files。照片库选择器按用户选择返回媒体。临时文件在回调有效期内及时复制，导入后清理。依据文件 UTType、后缀和可识别文件头做类型判断，处理 HEIC、JPEG、PNG、MP4、MOV 和 MOV/MP4 内的 H.264/HEVC。相册原始文件保持原格式。遇到当前系统无法预览的格式，仍可通过分享/文件操作取出有效原件。[Apple Photos 选择器](https://developer.apple.com/documentation/photokit/delivering-an-enhanced-privacy-experience-in-your-photos-app)
- [ ] 用 Go 现有的 `stage`/`finish`/`cancel` 或经测试的原生导入方法写入原件。`sync/album.go` 的 `importPath` 当前明确检查 `runtime.GOOS == "darwin"`，若选择给 iOS 开放同类入口，仅在原生 ABI 挂载并限制进 App 私有暂存目录。核对跨端 `Game` 键为规范 game ID 的 SHA-256、`Hash` 为内容 SHA-256 的小写十六进制，并保留现有 `Date`、版本、作者与删除标记。原有的 256 KiB LAN 分块保持兼容。iOS 在本机导入时流式读取，保留重复内容去重规则，拒绝越界路径。
- [ ] 以原生 ImageIO / `AVAssetImageGenerator` 生成按需缩略图，`AVPlayerViewController` 播放本地文件并测试拖动进度，原生取对应的 Go `path` 结果并验证在相册目录内。WebView 只显示列表和受控缩略图或打开原生预览，避免把长视频作为 Base64 传进 JS。对于同一媒体，关闭预览、切换卡带、导入取消、存储空间不足和应用被终止都清理可安全删除的暂存文件。缓存可重新生成。[AVKit 播放文档](https://developer.apple.com/documentation/avkit/playing-video-content-in-a-standard-user-interface)
- [ ] 验收本机导入、重复导入、转屏、预览、删除与重启。用一段超过 100 MB 的视频验证导入、随机 seek、取消和内存峰值，验收以无内存终止、不会把原件整体载入桥为准。断网仍能浏览已有媒体。同步验收放在下一阶段。

### 阶段 E · 同一协议的前台局域网同步

- [ ] 把 `sync/service.go` 的标准输入输出封装继续留在现有 CLI，Swift 原生调用同一引擎的 `run()` 并复用错误编码。为引擎引入明确的 discovery 开关和网络会话，对现有桌面/Android 默认行为保持兼容。监听生命周期可关闭并等待退出，重复 `start/stop/sleep` 幂等。相册、配对身份和 CRDT 状态保留在同一个 App 私有目录。局域网监听只在前台且已开启同步会话后启动，loopback 资源入口独立存在。`view` 与 `ack` 保持既有顺序，成功持久化并核对当前修订后才发送 `ack`。编辑中或同步期间本地新增的数据以现有视图修订与冲突逻辑处理。
- [ ] 当前发现是 `239.255.78.83:47382` UDP 组播。免费签名交付中关闭 iOS 原始组播，无 `com.apple.developer.networking.multicast` entitlement。对端填入 IP（可含实际端口）+ 原配对码，或用地址齐全的现有 QR/deep link。当前 QR 形态为 `nsvault://sync/pair?code=…&address=…`，手输码由证书指纹前缀及 6 位 PIN 构成，邀请有效期 3 分钟。iOS 显示二维码、地址和代码，接收入口提示地址必填，无地址的 QR 自动转到补填表单。扫码可以系统相机打开支持的链接，若实现 App 内扫码才增加 `NSCameraUsageDescription`。保持 `/v1/pair`、`/v1/check`、`/v1/sync`、`/v1/album`、TLS 1.3、证书身份固定与冲突策略。发送端/接收端可反向配对。
- [ ] 在打开同步设置并启动配对/同步动作时从前台触发系统本地网络授权。添加五语 `NSLocalNetworkUsageDescription`。当前路径无需 `NSBonjourServices`。若 iOS 权限被拒绝或无法确认，显示本地网络权限和同网段检查的指引，继续保留离线读写。两端前台时手动和自动同步均可用。锁屏/退后台通知 Go 暂停，切回前台重新发状态并恢复可恢复的传输。给 IP 或端口变动提供更新地址操作，使用原有完整证书指纹做已配对校验；验证失败可重新配对并明确说明原因。原有监听首选 `47381`，备用端口以实际邀请显示为准。本期不需要改变其他平台的发现协议。[Apple 本地网络隐私与组播要求](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)
- [ ] `sync/` 执行 `go test ./...`，覆盖原有 `TestPairedReceiverWithAutoOff`、`TestOfflineMergesAndConflicts`、`TestAcquireAndIndependentCopies`、`TestCustomCardAndEditedShelfTimeReachPairedDevice`、`TestAlbumPairedManualRoundTrip`、`TestAlbumPartialAndIntegrity`。新增关闭发现时通过显式地址配对、旧证书拒绝身份漂移、睡眠后重进、重启跨端和 Windows/macOS/Android CLI 协议回归。端到端以 iPhone 分别配对 Android、Windows、macOS 0.4.0，再用第二台 iOS 设备验证 iOS↔iOS。
- [ ] LAN 真机清单覆盖：允许/拒绝权限、过期码、错误 IP、Wi-Fi 切换、IP 或端口改变、两端都前台、关闭自动后仍可手动、断网期间编辑冲突、重复媒体、传到一半中断然后恢复并核对内容 SHA-256、失去授权后失败恢复。同步日记记录平台方向、版本、媒体类型、错误状态与结论，凭据与配对码从日志剔除。

### 阶段 F · 构建、打包与可复现交付

- [ ] 新增只读权限的 `.github/workflows/ios.yml`，可手动触发与按 iOS/共享目录变更触发。验证工作流记录基准 SHA、`xcodebuild -version`、`go version`、`node --version`、Swift SDK。缓存键包含资源生成器、目录素材/校验、Go 版本、SDK 和依赖锁。先跑 Go/资源/Web 测试，再跑模拟器，然后构建设备 IPA 并上传构件。CI 可完成构件和模拟器验证，真机签名与覆盖更新由安装人员验收。
- [ ] 生成并登记 `NSVault-iOS-<version>-arm64-unsigned.ipa` 与 `.sha256`，提供另一种输出 `NSVault-iOS-<version>-arm64-development.ipa` 或 `…-adhoc.ipa` 仅在对应签名流程跑通时使用。README 写明最低系统、构建来源、IPA 类型、Bundle ID、导入迁移方式、前台 LAN 与设备验收结果。
- [ ] 签名材料、`.ipa`、设备记录、`.xcarchive`、`Local.xcconfig` 和 Apple 账号不进 Git。上传 CI 构件只含预期 IPA、校验文件与构建报告。只在拥有所需素材发布权限的流程中公开发包。现有源码采用 MIT，原 README 将游戏图像、角色及商标归各权利人，按仓库记录保留引用及依赖许可。[原仓库许可和素材来源](https://github.com/ZYXWVU1/NSVault/tree/ae67898e74a68b65ca4bf9fe4272b9414b072511#许可证)

## 4. 构建命令与自签名交付

下列命令是实现后应可从仓库根目录执行的接口。`prepare-web.sh` 产出 `.build/ios/Web`，`build-sync.sh` 同时产出设备与模拟器静态库，并由 Xcode 工程消费。使用独立的 DerivedData 目录，避免设备与模拟器产物混用。

### 4.1 macOS 构建未签名设备 IPA

```bash
set -euo pipefail
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
bash ios/tools/prepare-web.sh
bash ios/tools/build-sync.sh
(cd sync && go test ./...)

xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -showdestinations
# 用上条命令显示的可用 arm64 iPhone 模拟器 UUID 设置 IOS_SIM_UDID。
: "${IOS_SIM_UDID:?Set IOS_SIM_UDID to an available iPhone simulator UUID}"
xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault \
  -destination "platform=iOS Simulator,id=$IOS_SIM_UDID" \
  -derivedDataPath .build/ios/simulator test CODE_SIGNING_ALLOWED=NO

xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath .build/ios/device ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

bash ios/tools/package-ipa.sh \
  .build/ios/device/Build/Products/Release-iphoneos/NSVault.app \
  .build/ios/NSVault-iOS-0.4.0-arm64-unsigned.ipa
bash ios/tools/verify-ipa.sh --unsigned .build/ios/NSVault-iOS-0.4.0-arm64-unsigned.ipa
(cd .build/ios && shasum -a 256 NSVault-iOS-0.4.0-arm64-unsigned.ipa \
  > NSVault-iOS-0.4.0-arm64-unsigned.ipa.sha256)
```

`package-ipa.sh` 按标准结构把构建出来的 `.app` 拷贝到临时的 `Payload/`，使 IPA 解压后直接得到 `Payload/NSVault.app`。使用 `ditto -c -k --keepParent "$staging/Payload" "$ipa"`，保留结构和可执行权限。`verify-ipa.sh` 先 `unzip -tq`，再核对唯一 App、`Info.plist`、`CFBundleExecutable`、版本、Bundle ID、`MinimumOSVersion`、Mach-O 架构与平台、`Web/index.html`、两个 GLB 和素材清单。签名状态要与产物类型对应，工具链可能给 Mach-O 附上 ad hoc 签名，设备可用性取决于有效的 Apple 签名和 provisioning。未签名构件可以交给侧载工具处理。

### 4.2 有 Mac + 免费 Apple Account

1. 在 Xcode 的 Settings → Accounts 登录自己的 Apple Account，打开 `ios/NSVault.xcodeproj`。在 App target 的 Signing & Capabilities 开启自动签名，选择 `Personal Team`，使用该 Team 可注册的 Bundle ID。
2. 连接并解锁 iPhone，信任 Mac。在 iPhone 的「设置 → 隐私与安全性 → 开发者模式」启用 Developer Mode，并按系统提示重启、确认。先选真机 `Run` 打通开发签名、设备注册、安装和打开。
3. Apple 说明免费 Personal Team 下 App ID、设备注册与配置描述文件周期为 7 天，并有 App ID、设备与 App 数限制。到期后使用同一账号重新构建并覆盖安装，或使用侧载工具刷新。更新前导出收藏备份；以实际安装后的 Bundle ID、Team 和 iPhone 上的数据验证是否覆盖成功。需要单独文件时用 4.1 的 unsigned IPA，再按 4.3 重签。Xcode 真机 `Run` 是免费账号的直接验收路径。

[Apple 免费开发账户与 Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [连接和签名开发设备](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices) · [启用 Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)

### 4.3 只有 Windows + iPhone，用个人账号重签 IPA

1. 从 GitHub Actions 下载由 macOS runner 编译的 `…-unsigned.ipa` 和 SHA-256。在 Windows PowerShell 运行 `Get-FileHash -Algorithm SHA256 .\NSVault-iOS-0.4.0-arm64-unsigned.ipa`，与构件校验文件比对。
2. 按 AltStore Classic 的 Windows 说明安装 AltServer 及它要求的 Apple 组件。USB 接入并信任电脑，在 AltServer 中选择 `Install AltStore` 与目标 iPhone。按 iOS 提示启用 Developer Mode，必要时在「VPN 与设备管理」信任自己的开发团队。
3. 将 IPA 放到 iPhone 的「文件」，在 AltStore Classic 的 My Apps 用 `+` 选择 IPA。由 AltStore 用你的 Apple Account 签名并安装。尽量沿用同一 AltStore/Apple 账号、同一安装路径和重签后的最终 Bundle ID。切换工具或账号前先导出备份，有第二台已配对设备时可用它保留一份相册原件。
4. 免费签名按工具提示定期刷新，核验第一次安装、签名到期前刷新、重新签名和新版覆盖安装各一次。AltStore 本身会占用一个侧载 App 名额。出现 App 槽位、签名失效、网络不通问题时按其诊断操作，安装成功后打开 NS Vault 并做第 5 节最短验收。

如果用 AltServer 直接从 Windows 选择 IPA，可以按住 Shift 点击 AltServer 图标，选择 `Sideload .ipa…` 并选定 iPhone。此路径的免费签名需要定期通过同一方式重新安装。[AltStore Classic Windows 官方安装指南](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) · [AltStore Classic 的 My Apps 和签名刷新](https://faq.altstore.io/altstore-classic/your-altstore) · [AltServer 直接侧载说明](https://faq.altstore.io/release-notes/altserver)

### 4.4 有付费开发者团队与已注册设备

在 Xcode 用对应开发者团队填入 Bundle ID。在 Developer 账户中注册设备。开发调试使用开发证书加 Development profile，Ad Hoc 使用 Apple Distribution 证书加相应 profile。Xcode 可以管理签名资产。先通过 Product → Archive 生成 `.xcarchive`，再在 Organizer 用 `Debugging` 或 `Release Testing` 导出对应构件。

如需命令行复现，从当前版本 Xcode 导出生成的 `ExportOptions.plist`，用 `xcodebuild -help` 核对当前版本支持的 method。自动签名时可将 `IOS_TEAM_ID` 作为本地环境变量提供。

```bash
: "${IOS_TEAM_ID:?Set IOS_TEAM_ID to your signing team}"
: "${IOS_EXPORT_OPTIONS:?Set IOS_EXPORT_OPTIONS to your local ExportOptions.plist}"
xcodebuild -project ios/NSVault.xcodeproj -scheme NSVault -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath .build/ios/NSVault.xcarchive \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$IOS_TEAM_ID" \
  -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath .build/ios/NSVault.xcarchive \
  -exportPath .build/ios/signed -exportOptionsPlist "$IOS_EXPORT_OPTIONS" \
  -allowProvisioningUpdates
```

对已签 `.ipa` 解包后运行 `codesign --verify --deep --strict`，用 `codesign -d --entitlements :-` 看最终 App entitlement，用 `security cms -D -i <App>/embedded.mobileprovision` 看证书、团队、App ID、`ProvisionedDevices` 和到期日。核对 App 与描述文件相符，再用 Xcode 设备管理或 Apple Configurator 在注册设备上安装。保留一份经过签名且可安装的 IPA 与它自己的 SHA-256。[Apple 注册设备分发](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices) · [Xcode 导出方式](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases) · [Ad Hoc 配置描述文件](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile)

## 5. 最终交付与验收单

| 检查 | 判定标准 | 证据 |
| --- | --- | --- |
| 构建 | 清洁检出可重建模拟器与 arm64 设备包，各自 SDK 正确。 | Git SHA、工具链版本、CI 日志、IPA SHA-256。 |
| IPA 重签 | 免费账号设备能打开，重签后覆盖升级保留既有收藏、偏好、相册与配对。付费签名路径如实际执行，单独记录安装结果。 | 实际签名路径、系统版本、最终 Bundle ID、两次构建号与升级结果。 |
| 离线移动端 | 飞行模式下可搜索、增删改、转心愿、换月份、操作两个世代 3D。iPhone 至少一台实测，最低 iOS 17 与较新版本分别覆盖，iPad 验证旋转布局。 | 模拟器测试日志及真机状态。 |
| 数据兼容 | 三端 0.4.0 与 iOS 之间双向备份，历史 1–6 版通过，金额/币种、卡号、地区、时间、自定义条目无丢失。 | 黄金 fixtures 与往返后的字段对比。 |
| 相册 | 原件可离线预览，重复导入去重，大视频 seek 和取消可工作，局域网传输后内容一致。 | 真机文件类型、大小、传输结果和哈希核对。 |
| LAN | iOS 与各端按 IP+码互配，手动、前台自动、冲突选择、权限拒绝恢复、换 IP 和中断恢复都经过验证。 | 按平台方向记录结果，未实测的系统和机型标为待验证。 |
| 其他平台 | Android 与 Windows 资源可从原有命令构建，Go 与原有业务测试通过，macOS CLI 对接方式与原有产物仍可用。 | 既有构建/测试日志。 |

重签安装后的最短真机验收：开启飞行模式，在陈列架新增一份 NS 卡带并退出重开。导出 JSON 到 Files，再导入确认无重复。打开一个 NS2 卡带并旋转 3D，导入并播放一个本地视频。恢复 Wi-Fi，输入同一局域网内已打开 NS Vault 0.4.0 的另一台设备显示的地址和配对码，执行手动同步。最后以更高 build 的 IPA 覆盖安装，确认收藏、相册和配对都仍存在。

交付物为 `ios/` 源码和可复现项目、`ios/README.md`、macOS Actions 工作流、`NSVault-iOS-…-arm64-unsigned.ipa` 与 SHA-256、已执行的签名安装记录及数据回归报告。阶段 A 可先跑一次最小 IPA 签名，阶段 C 可交付可用的离线构建，阶段 F 的正式验收需要相册、前台同步以及覆盖安装通过。

## 6. 可直接交给 Codex 的执行指令

> 在 `ZYXWVU1/NSVault` 上按 `docs/superpowers/plans/2026-12-05-nsvault-ios-port.md` 实现 iOS/iPadOS 版。先确认目标分支与文档基线差异，优先完成 Go 静态链接、真实 WKWebView 探针和一次个人账号真机安装。接着按阶段移植移动界面、收藏备份、原生相册和前台 LAN 同步。保持现有 JSON v1–v6 和 Go `/v1` 协议兼容，保留三端的原构建入口。iOS 使用 IP+配对码或带地址的 QR，覆盖无需组播 entitlement 的自签场景。添加构件工作流和签名手册，交付 arm64 unsigned IPA 与 SHA-256。通过实际 iPhone 演示重签、安装与覆盖升级，各验收项分别列出测试结果和未验证范围。在 Windows 上先完成可验证的源码工作，设备编译交给 macOS/Xcode，使用真实 iPhone 做签名与数据验收。
