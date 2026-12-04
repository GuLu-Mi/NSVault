# NS Vault Windows 0.4.0

[下载 Windows 0.4.0 x64 安装程序](https://github.com/GuLu-Mi/NSVault/releases/download/v0.4.0/NSVault-Windows-0.4.0-x64-setup.exe)。装过预览版可直接运行安装程序升级。

陈列架初次打开时有七张可编辑的示例卡带。在左侧切换陈列架和心愿单，或从顶部进入发售时间线。左右拖动、滚动鼠标或按方向键可以切换展示的卡带，点击居中卡带可查看 3D 模型。

添加卡带可按游戏名、别名、实体版本或卡号搜索。收藏可记录实付价、目标价、购买日期、渠道和备注。心愿转入收藏后会保留实体版本和目标价。

设置中可调整外观、语言、封面和声音，检测更新或打开项目主页。导入备份时，先预览新增记录数，再与已有收藏和心愿合并。三端可交换 JSON 备份。

## Windows x64 构建

需要 Go 1.22+、Node.js 22.12 或更高版本、Python 3 和 Pillow、Rust MSVC 工具链、Visual Studio C++ Build Tools 及 WebView2。从项目根目录用 Git Bash 运行以下命令，下载卡面资源并构建。

```shell
bash macOS/prepare-covers.sh
cd windows
npm ci
npm run tauri -- build --target x86_64-pc-windows-msvc --bundles nsis
```

安装程序在 `src-tauri/target/x86_64-pc-windows-msvc/release/bundle/nsis/`。正式发布时，使用 `vX.Y.Z` 标签，将安装包命名为 `NSVault-Windows-X.Y.Z-x64-setup.exe` 上传至 GitHub Release。Windows 客户端会在冷启动和手动检测时查找新版，并在启动安装程序前核对附件的 SHA-256。
