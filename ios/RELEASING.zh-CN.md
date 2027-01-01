# MyWRT 双平台统一发布

Android 和 iOS 使用同一仓库、同一个 GitHub Release、同一个面向用户的发行版本号。构建编号递增，不用构建编号替代发行版本号。

## 版本管理

以 `pubspec.yaml` 为源码版本依赖。例如 `1.7.3-270101.1+39` 对应统一发行版本 `1.7.3.270101.1`、iOS 系统营销版本 `1.7.3` 和构建号 `39`。Android 保留原有日期/修订号显示格式及按 ABI 分配的内部版本代码；两端「关于」均显示完整发行版本。

`./tool/build_ios.sh` 默认读取源码版本。仅为本地测试时，可以通过 `IOS_BUILD_NAME` 和 `IOS_BUILD_NUMBER` 覆盖 iOS 产物的版本，脚本在打包前核验实际系统版本、构建号和完整发行版本。

更新仓库源码不等于发布安装包，不更改已有 Release、标签或文件。目前公开可下载的版本以 [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases) 为准。

## 正式发布流程

1. 从同一拟发布提交构建。执行 `flutter pub get --enforce-lockfile`、`flutter analyze lib test` 和 `flutter test --timeout=60s`。
2. 构建 Android 各目标 ABI 的 APK：`flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64`。在 macOS/Xcode 上运行 `./tool/build_ios.sh` 生成未签名的 iOS IPA。
3. 使用同一个 GitHub Release 标签，上传 Android 各架构 APK、未签名 iOS IPA 与完全匹配的源码。更新说明可分「通用」「Android」「iOS」。公开发布不得上传个人开发签名包、签名密钥、证书、描述文件、私密配置、诊断采集文件或构建缓存。
4. 在本地核对安装包版本、架构和文件完整性，确认匿名下载可用后，再将 Release 发布为最新稳定版。若仅一端有修复，也应保持双端共同发行版本的递增策略。
5. 分享 IPA 时说明需要自行完成适用的签名与设备授权；GitHub 下载 IPA 不等于直接安装。

## 版本比较和更新入口

- Android 沿用日期/修订号比较规则，并根据设备支持的 ABI 匹配 APK。iOS 在新旧双方都有完整发行号时比较完整版本；遇到只有三段营销版本的旧构建才使用三段版本比较。
- 两端均查询 `https://api.github.com/repos/liuayueeryuan0313/MyWRT/releases/latest`。设置 → 关于 → 检查更新可立即手动检查；自动检查在启动时执行一次，默认开启且可关闭，主页有新版提醒。
- Android 提供兼容 APK；iOS 仅考虑设备 IPA。如果新版本没有适用的安装包，提供发布页入口而不是错误架构或平台的文件。
- 网络错误的手动检查明确提示，后台自动检查静默失败。当前版本或更旧版本不展示更新操作。

## 本地测试

不改变共享源码版本，可用 iOS 专属构建覆盖参数制作仅供测试的低版本：

```sh
IOS_BUILD_NAME=1.7.0 IOS_BUILD_NUMBER=28 ./tool/build_ios.sh
```

测试时以最新稳定 Release 的实际发行号和附件为准。测试构建不应上传到公开 Release。
