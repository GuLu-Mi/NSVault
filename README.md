# NS Vault

一款用于管理 Nintendo Switch 和 Nintendo Switch 2 实体卡带的收藏工具，支持 macOS、Windows 和 Android。可以在陈列架上浏览收藏，旋转查看卡带背面，或把想买的版本记入心愿单。

## 下载 0.4.0

| 平台 | 安装包 | 安装方式 |
| --- | --- | --- |
| macOS 13 及以上 · Apple Silicon | [下载 Mac 版 ZIP](https://github.com/GuLu-Mi/NSVault/releases/download/v0.4.0/NSVault-macOS-0.4.0-arm64.zip) | 解压，将 NS Vault 拖到「应用程序」。 |
| Windows x64 | [下载 Windows 安装程序](https://github.com/GuLu-Mi/NSVault/releases/download/v0.4.0/NSVault-Windows-0.4.0-x64-setup.exe) | 双击 EXE，按安装向导完成安装。 |
| Android 9 及以上 · 手机、平板、折叠屏 | [下载 Android APK](https://github.com/GuLu-Mi/NSVault/releases/download/v0.4.0/NSVault-Android-0.4.0.apk) | 在设备上打开 APK，确认系统安装提示。 |

已安装 0.3.0 正式版的用户可在「设置 → 版本」检查更新，也可以下载对应平台的安装包覆盖安装。[版本记录](https://github.com/GuLu-Mi/NSVault/releases)

Mac 版尚未经过 Apple 公证，Windows 安装包尚未使用 Authenticode 签名，首次打开时系统可能提示无法验证开发者。本版下载页附有安装包的 SHA-256 校验值。

## 使用

- 在「设置 → 设备同步」配对同一局域网内的设备。可手动同步收藏、心愿单和游戏相册，也可打开自动同步。关闭自动同步后仍可手动同步。
- 在卡带详情的「游戏相册」添加截图或视频。同步按文件内容去重，大视频会显示传输进度。收藏 JSON 备份不包含相册媒体文件。
- 收藏中可以添加自定义卡带、选择自己的封面，并在添加或编辑时调整上架时间。

- 按游戏名、别名或卡号搜索后选择世代与地区。可记录实体版本、入手价、币种和购买日期，也可自填目录中尚未收录的包装版本。
- 在陈列架用鼠标轻扫卡面可以看到光栅。Android 上按住卡面稍停，再移动手指即可。快速横滑可切换卡带。
- 在陈列架按添加时间、价格、购买时间或名称排序。桌面端点击名称按正序排列，也可点击名称后的 ↑、↓ 指定方向。价格按币种分别排列。
- 在「发售时间线」按世代、地区浏览或搜索游戏。桌面端可缩放时间线，Android 可在日历上左右滑动切月。选中卡带后可直接加入收藏或心愿单。
- 为心愿设置目标价，购买后填写实际成交价即可转入收藏。卡带详情会保留原目标价及其币种。
- 在设置中切换外观、语言、封面显示方式和操作音效，或检测应用更新。
- Mac 可通过工具栏的备份菜单导入、导出收藏与心愿单，Windows 和 Android 的备份入口位于设置。

## 交流与反馈

欢迎加入 **NSVault 交流群**，一起聊聊卡带收藏。用起来哪里不顺手，或者希望加什么功能，都可以在群里说。

用微信扫描下方二维码即可加入。当前群码在 **2026 年 12 月 11 日前**有效。

<a href="docs/community/wechat-group.jpg"><img src="docs/community/wechat-group.jpg" width="260" alt="NSVault 微信交流群二维码"></a>

## 从源码运行

Windows 和 Android 分别见 [Windows 构建说明](windows/README.md) 和 [Android 构建说明](android/README.md)。

构建 Mac 版需要 Apple Silicon Mac、macOS 13 或更高版本、Xcode 命令行工具、Python 3 和 Go 1.22 或更高版本。首次构建会下载并校验 Sparkle 和卡面资源包。

```sh
git clone https://github.com/GuLu-Mi/NSVault.git
cd NSVault
bash macOS/build.sh
open "NS Vault.app"
```

随应用提供 4,482 个游戏目录条目。在主窗口工具栏开启「同人封面」后，陈列架、心愿单和发售时间线中，有对应画作的卡带会切换，其余继续显示原版封面。可以在设置里选取本地音效。

## 许可证

NS Vault 源代码采用 MIT 许可证。Sparkle 的许可声明随构建产物附带。游戏图像、角色和商标的权利归各自权利人，代码许可证不涵盖这些素材。[卡面来源](catalog/art-sources.json)。本项目为独立收藏工具，与任天堂无隶属关系。
