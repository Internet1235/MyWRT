# MyWRT 双平台统一发布

Android 和 iOS 使用同一仓库、同一个 GitHub Release、同一个面向用户的三段版本号（例如 `1.7.2`）。各平台构建编号独立递增，不使用构建号替代发行版本号。

## 当前发行版本

本次沿用已有 GitHub Release 标签 `1.7.1.261224.3`。App 内显示该完整发行版本，iOS 系统合法营销版本为 `1.7.1`，独立构建号为 `29`。使用 `IOS_BUILD_NUMBER=29 ./tool/build_ios.sh` 生成公开未签名 IPA，绝不上传个人签名包。原 Android APK 与其版本号不变。

## 正式发布流程

1. 从同一个发布提交构建。后续正式发布时将 `pubspec.yaml` 的版本设为三段发行号加 Android 构建号，例如 `1.7.2+29`（示例数字须以实际编号为准）。用 `IOS_BUILD_NUMBER` 为 iOS 指定其独立构建编号，不影响 Android 产物。
2. 运行 `flutter analyze lib test`、`flutter test`，构建 Android 各目标 ABI 的 APK。macOS/Xcode 上运行 `./tool/build_ios.sh` 生成未签名的 iOS IPA。
3. 用同一个 GitHub Release 标签（例如 `v1.7.2`），上传 Android 各架构 APK、iOS IPA 和校验文件。更新说明可分「通用」「Android」「iOS」。公共发布不得上传个人开发签名的设备限定包、证书、描述文件或私密凭据。
4. 先核对安装包版本、架构、校验值和匿名下载，再将 Release 发布为最新稳定版。若仅一端修复，也应保持共同发行版本的递增策略，不发布一个指向缺少 Android APK 的最新正式版。
5. 分享 IPA 时说明需要自行完成适用的签名与设备授权；通过 TestFlight 或 App Store 发布的构建应按相应商店渠道安装与更新。GitHub 直接下载 IPA 不等于直接安装。

## 版本比较和更新入口

- Android 沿用旧版本的日期/修订号比较规则。iOS 比较共同的三段正式版本号；如历史标签 `1.7.1.261224.3` 对应 iOS 发行版本 `1.7.1`，尾部日期与 Android 修订号无关，不会触发同发行版本的重复更新。
- 两端均查询 `https://api.github.com/repos/liuayueeryuan0313/MyWRT/releases/latest`。设置 → 关于 → 检查更新可立即手动检查；自动检查在启动时执行一次，默认开启且可关闭，主页有新版提醒。
- Android 下载入口使用 APK；iOS 只考虑 IPA 安装包。若检测到更高发行版本但未包含 IPA，iOS 明确显示暂未提供安装包，并仅提供发布页入口。
- 网络错误的手动检查明确提示，后台自动检查静默失败。当前版本或更旧版本不展示更新操作。

## 测试版本

不修改 `pubspec.yaml` 的正式版本，使用 iOS 专属构建覆盖参数：

```sh
IOS_BUILD_NAME=1.7.0 IOS_BUILD_NUMBER=28 ./tool/build_ios.sh
```

当前公开 Release 为 `1.7.1.261224.3`（只有 APK），预期 iOS 1.7.0 测试构建可以检测到较高发行版本，并显示「暂未提供 iOS 安装包」。这不是新的公开发行版本，不应上传到正式 Release。模拟器可用相同 `--build-name` 和 `--build-number` 参数测试。
