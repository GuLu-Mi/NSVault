# NS Vault

一款用于管理 Nintendo Switch 和 Nintendo Switch 2 实体卡带的 macOS 桌面应用。可以在陈列架上浏览收藏，旋转查看卡带背面，或把想买的版本记入心愿单。

## 安装

从 [GitHub Releases](https://github.com/GuLu-Mi/NSVault/releases/latest) 下载应用压缩包，解压后将 NS Vault 拖至「应用程序」。支持 Apple Silicon 和 macOS 13 及以上版本。

## 使用

- 搜索游戏后选择世代与地区，记录入手价、币种和购买日期。
- 在陈列架左侧按添加时间、价格、购买时间或名称排序。点击名称按正序排列，或直接点击名称后的 ↑、↓ 指定方向。价格按币种分别排列。
- 点主窗口右上角的「发售时间线」，按世代、地区浏览实体发售日期。放大日期组或选择同日卡带，即可添加到收藏。
- 为心愿设置目标价，购买后填写实际成交价即可转入收藏。卡带详情会保留原目标价及其币种。
- 在设置中切换外观、语言、封面显示方式和操作音效，或检测应用更新。
- 使用工具栏的备份菜单导入、导出收藏与心愿单。

## 从源码运行

需要 Apple Silicon Mac、macOS 13 或更高版本，以及包含 Swift 编译器的 Xcode 命令行工具。首次构建会下载并校验 Sparkle 和卡面资源包。

```sh
git clone https://github.com/GuLu-Mi/NSVault.git
cd NSVault
bash macOS/build.sh
open "NS Vault.app"
```

随应用提供 4,482 个游戏目录条目。在主窗口工具栏开启「同人封面」后，陈列架、心愿单和发售时间线中，有对应画作的卡带会切换，其余继续显示原版封面。可以在设置里选取本地音效。

## 许可证

NS Vault 源代码采用 MIT 许可证。Sparkle 的许可声明随构建产物附带。游戏图像、角色和商标的权利归各自权利人，代码许可证不涵盖这些素材。[卡面来源](catalog/art-sources.json)。本项目为独立收藏工具，与任天堂无隶属关系。
