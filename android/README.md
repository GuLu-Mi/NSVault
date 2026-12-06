# NS Vault for Android

手机竖屏以陈列架为主，展开折叠屏或在平板横屏时可以并排浏览索引和卡带。应用使用离线游戏目录，收藏保存在设备上。

[下载 Android 0.5.0 APK](https://github.com/GuLu-Mi/NSVault/releases/download/v0.5.0/NSVault-Android-0.5.0.apk)。已装预览版时可以直接覆盖安装。

- 点首页右上角的 **＋**，按名称、别名或卡号搜索，再选择世代和地区。同款卡带可分别记录购买日期、币种、价格、渠道和备注。
- 在 **心愿单** 加入想买的版本。入手后在详情页点 **转入收藏**，原目标价随记录保留。
- 在 **发售时间线** 按年月定位，也可搜索、筛选地区或世代。点发售日的游戏查看可旋转的卡带模型。
- 在 **设置** 中切换语言、主题和封面显示方式。打开音效后，可分别为切卡、打开详情、关闭详情选取音频。
- 在 **设置 → 收藏备份** 导入、导出三端通用的 JSON 备份。导入时按记录合并。
- 在 **设置 → 版本 → 检测更新** 查询 GitHub 上的 Android 正式版。冷启动发现新版也会提示。点更新后由系统下载安装包，应用验证包名、版本和签名，再打开系统安装确认页。首次安装更新时，Android 可能提示允许此应用安装其他应用。

Android 更新读取本项目 GitHub Releases 中名为 `NSVault-Android-X.Y.Z.apk` 的正式附件。发布覆盖更新时需保持 applicationId 和签名一致，递增 versionCode 和 versionName。

## 本地构建

需要 Go 1.22+、Android NDK（25 或以上）、Android SDK 36、JDK 17 或 21、Gradle 8.13、Node.js，以及安装了 Pillow 的 Python 3。从项目根目录运行

```sh
bash macOS/prepare-covers.sh
npm ci --prefix windows
gradle -p android assembleDebug
```

调试 APK 位于 `android/build/outputs/apk/debug/`。支持 Android 9 及以上系统，交互界面需要较新的 Android System WebView，3D 预览使用 WebGL 2。
