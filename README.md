# NS Vault

一款用于管理 Nintendo Switch 和 Nintendo Switch 2 实体卡带的 macOS 桌面应用。可以在陈列架上浏览收藏，旋转查看卡带背面，或把想买的版本记入心愿单。

## 使用

- 搜索游戏后选择世代与地区，记录入手价、币种和购买日期。
- 在陈列架左侧按添加时间、价格、购买时间或名称排序。价格按币种分别排列。
- 为心愿设置目标价，购买后填写实际成交价即可转入收藏。
- 在设置中切换外观、语言、封面显示方式和操作音效，或检测应用更新。
- 使用工具栏的备份菜单导入、导出收藏与心愿单。

## 从源码运行

需要 Apple Silicon Mac、macOS 13 或更高版本，以及包含 Swift 编译器的 Xcode 命令行工具。首次构建需要联网下载 Sparkle。

```sh
git clone https://github.com/GuLu-Mi/NSVault.git
cd NSVault
bash macOS/build.sh
open "NS Vault Community.app"
```

公开版内置七款示例游戏，使用文字卡面，音效可从本机选择。收藏保存在本机。更新通过 GitHub 分发，由 Sparkle 验证签名并安装。[发布版本](https://github.com/GuLu-Mi/NSVault/releases)

## 许可证

NS Vault 源代码采用 MIT 许可证。Sparkle 的许可声明随构建产物附带。本项目为独立收藏工具，与任天堂无隶属关系。
