# NS Vault

把 Nintendo Switch 和 Nintendo Switch 2 的游戏摆上自己的陈列架。翻看实体卡带和虚拟游戏卡，记录每张卡的版本和入手价，把下一款想买的游戏放进心愿单。

[下载安装](#下载-060) · [使用指南](#使用指南) · [大图模式](#大图模式) · [虚拟游戏卡](#虚拟游戏卡)

![Mac 版陈列架，选中的是美版《塞尔达传说 王国之泪》，下方显示入手价和卡带详情入口](docs/screenshots/mac-shelf.png)

> 截图和动图来自 Mac 和 iPhone 模拟器上的开发版，收藏和价格均为示例。各版本支持的功能请查看[更新记录](https://github.com/GuLu-Mi/NSVault/releases)。

## 下载 0.6.0

从 0.6.0 起，NS Vault 在 [GitHub Releases](https://github.com/GuLu-Mi/NSVault/releases/latest) 仅发布安装包和更新说明，不再公开新版本的应用源码。已公开的[历史源码与许可](#历史源码与许可)保持不变。

- [下载 Mac 版 ZIP](https://github.com/GuLu-Mi/NSVault/releases/download/v0.6.0/NSVault-macOS-0.6.0-arm64.zip)　macOS 13 及以上 · Apple Silicon。解压后，将 NS Vault 拖到「应用程序」。
- [下载 Windows 安装程序](https://github.com/GuLu-Mi/NSVault/releases/download/v0.6.0/NSVault-Windows-0.6.0-x64-setup.exe)　Windows x64。双击 EXE，按安装向导完成安装。
- [下载 Android APK](https://github.com/GuLu-Mi/NSVault/releases/download/v0.6.0/NSVault-Android-0.6.0.apk)　Android 9 及以上 · 手机、平板、折叠屏。在设备上打开 APK，确认系统安装提示。
- [下载无签名 IPA](https://github.com/GuLu-Mi/NSVault/releases/download/v0.6.0/NSVault-iOS-0.6.0-arm64.ipa)　iPhone、iPad · iOS / iPadOS 18 及以上。安装前需自行签名。

升级前建议导出收藏备份并另存重要相册原件。保留旧应用和数据，直接覆盖安装。iPhone 和 iPad 请沿用旧版的签名团队和应用标识。

Mac 版尚未经过 Apple 公证，Windows 安装包尚未使用 Authenticode 签名，首次打开时系统可能提示无法验证开发者。本版下载页附有安装包的 SHA-256 校验值。

## 使用指南

### 在 iPhone 上翻看收藏

左右滑动切换卡带，点「卡带详情」后用一根手指拖动卡带，双击回正。想买的游戏可以先放进心愿单，等入手后再转入收藏。

<p align="center">
  <a href="docs/screenshots/ios-shelf.gif"><img src="docs/screenshots/ios-shelf.gif" width="264" alt="在 iPhone 陈列架切换《动物森友会》《马力欧卡丁车世界》和《王国之泪》"></a>
  <a href="docs/screenshots/ios-rotate.gif"><img src="docs/screenshots/ios-rotate.gif" width="264" alt="在卡带详情中旋转《动物森友会》，查看卡带背面后转回正面"></a>
  <a href="docs/screenshots/ios-wishlist.png"><img src="docs/screenshots/ios-wishlist.png" width="264" alt="iPhone 心愿单按封面展示六款游戏和各自的世代、地区"></a>
</p>

### 大图模式

在手机上打开「卡带详情」，轻点卡带或右下角的放大按钮，就能单独查看卡带。左右拖动看正反面，上下拖动看边缘，双击回正。点右下角的「×」返回详情，卡带会保留退出时的角度。

<p align="center">
  <a href="docs/screenshots/ios-fullscreen-physical.gif"><img src="docs/screenshots/ios-fullscreen-physical.gif" width="300" alt="在大图模式中旋转《马力欧卡丁车世界》的红色实体卡带，查看背面的金手指后转回正面"></a>
  <a href="docs/screenshots/ios-fullscreen.gif"><img src="docs/screenshots/ios-fullscreen.gif" width="300" alt="从《旷野之息》虚拟游戏卡详情进入大图模式，旋转到背面再转回正面，最后退出大图模式"></a>
</p>

在 Mac 和 Windows 上，点放大按钮后可以按住鼠标左键拖动卡带，按 Esc 返回详情。

### 虚拟游戏卡

在「添加陈列架」或「添加心愿单」中切换到「虚拟游戏卡」。选好商品和 eShop 地区后，可以在详情里核对发售日和 eShop ID。

以《塞尔达传说 旷野之息》为例，绿色标签表示数字版本体，紫色是 DLC 扩充票，橙色是升级包。

<p align="center">
  <a href="docs/screenshots/ios-eshop.png"><img src="docs/screenshots/ios-eshop.png" width="300" alt="搜索旷野之息，数字版、升级包和 DLC 扩充票分别标注类型与世代"></a>
  <a href="docs/screenshots/ios-virtual.gif"><img src="docs/screenshots/ios-virtual.gif" width="300" alt="港服《塞尔达传说 旷野之息》虚拟游戏卡翻面，背面显示游戏名、数字版标签和 NS1 标记"></a>
</p>

### 记录实体卡带

在陈列架点「＋」，按游戏名、别名或卡号搜索。选好游戏后，核对世代和地区，有多个包装版本时还可以选择对应版本。入手价、币种和购买日期可以稍后补填。找不到手上的版本时，可以添加自定义卡带。

![编辑日版《集合啦！动物森友会》，左侧预览卡带，右侧记录地区、入手价、购买日期和渠道](docs/screenshots/mac-edit.png)

- **整理收藏**　按添加时间、入手价、购买日期或游戏名排序。不同币种的价格分开排列。
- **查看卡面**　在详情页更换封面，单独调整每张实体卡带的磨损度。

### 同人封面

点一下主窗口右上角的「同人封面」，就能在原版封面和同人画作之间切换。心愿单和发售时间线也会一起切换。没有对应画作的卡带会保留原版封面。

![Mac 陈列架切换同人封面前后的对比，中央选中同一张《塞尔达传说 王国之泪》卡带](docs/screenshots/mac-fan-covers.gif)

### 追踪发售和入手价格

在「发售时间线」按世代或地区筛选，也可以直接搜索游戏名。桌面端可以缩放时间线，Android 上左右滑动日历即可切月。

![Mac 版发售时间线，按日期展示游戏，可筛选类型、地区和世代](docs/screenshots/mac-timeline.png)

把想买的版本加入心愿单，填好目标价。买到后点「转入收藏」，填写实际入手价。卡带详情会保留原来的目标价和币种，方便回看。

### 同步与备份

- **设备同步**　在「设置 → 设备同步」中配对同一局域网内的设备，手动或自动同步收藏、心愿单和游戏相册。
- **游戏相册**　在实体卡带详情中添加截图或视频。同步时会跳过重复文件，大视频会显示传输进度。
- **收藏备份**　在设置中导入或导出 JSON 文件。**备份不包含相册里的截图和视频**，换设备前记得单独同步相册。

在设置中还可以切换外观、语言和封面显示方式，选取本地操作音效，或检查更新。

## 交流与反馈

欢迎在 **NS Vault 交流群** 分享收藏和使用建议。反馈问题时，请附上设备型号、系统版本、应用版本和复现步骤。需要排查时，可以在设置中导出最近 72 小时的诊断日志。

用微信扫描下方二维码加入群聊，点击图片可查看原图。当前群码在 **2026 年 12 月 21 日前**有效。

<a href="docs/community/wechat-group.jpg"><img src="docs/community/wechat-group.jpg" width="300" alt="NSVault 微信交流群二维码"></a>

## 历史源码与许可

仓库中已按 [MIT 许可证](LICENSE) 公开的历史源码继续适用该许可证。Sparkle 的许可声明随 Mac 版安装包附带。

游戏图像、角色和商标的权利归各自权利人，代码许可证不涵盖这些素材。游戏名称、发售资料及封面参考任天堂 eShop、发行商公开资料及社区整理记录。NS Vault 是独立收藏工具，与任天堂无隶属关系。
