<div align="center">

<img src="assets/images/mywrt_icon_light.png" alt="MyWRT" width="112" height="112" />

# MyWRT

在 Android 7.0+ 和 iOS 15+ 上管理 OpenWrt 和 ImmortalWrt 路由器。双平台共享 Flutter 源码及同一 [GitHub Release](https://github.com/liuayueeryuan0313/MyWRT/releases/latest)。

[English](README.md) · **简体中文** · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md)

[![Release](https://img.shields.io/github/v/release/liuayueeryuan0313/MyWRT?style=flat-square&color=2563EB&label=Release)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Platform](https://img.shields.io/badge/Android-7.0%2B-10B981?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![iOS](https://img.shields.io/badge/iOS-15%2B-111827?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)

</div>

用手机查看哪些设备占用了带宽，分享 Wi-Fi 二维码，或直接打开 SSH 终端。MyWRT 通过 `/ubus` 和 SSH 直连路由器，界面使用 Flutter 和 [prism_ui](https://github.com/chen08209/prism_ui) 构建。

[下载 Android / iOS 最新版](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) · [功能概览](#功能概览) · [从源码构建](#从源码构建) · [提交反馈](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)

> 以下功能描述以当前源码为准。最新可下载安装包见 Releases；更新仓库源码不等于发布安装包。

## 快速上手

1. 在 [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) 中选择对应平台：Android 7.0+ 下载 APK（通常为 `arm64-v8a`，兼容模拟器选择 `x86_64`）；iOS 15+ 下载 IPA，须具有有效签名和设备授权才能安装，详见 [iOS 安装与构建指南](ios/README.md)。
2. 确认手机能访问路由器。在 OpenWrt 或 ImmortalWrt 上启用 `uhttpd` 和 `rpcd`，确保 `/ubus` 可用。
3. 输入路由器地址（例如 `http://192.168.1.1`）、用户名和密码。如需使用终端或传输文件，请配置 SSH 密码或私钥。

**离线体验**　登录页提供测试模式，无需输入账号密码即可使用模拟路由器。

### 路由器端依赖

| 组件 | 用途 |
| --- | --- |
| [MaoFan](https://github.com/huladabang/luci-theme-maofan) | 未安装时可使用基础管理功能。单设备流量、实时连接、NAT 探测和详细状态数据需要 MaoFan 后端。 |
| Dropbear 或 OpenSSH | 提供终端和文件管理功能。RPC 权限受限时，部分操作可通过 SSH 执行。 |
| OpenClash、Nikki（含 Concord）、OpenWrt MoMo、PassWall 或 HomeProxy | 当前源码独立识别已安装的服务。实时代理数据需要相应的控制接口及可验证的服务归属；控制器归属不明或冲突时不连接。 |
| Samba4、UPnP 与网络唤醒 | 各功能需安装对应服务。网络唤醒兼容 `luci.wolultra`、标准 LuCI WoL 与受支持的旧版 RPC 工具，具体取决于路由器权限。 |

## 功能概览

### 首页与终端管理

![路由器概览与终端管理](docs/images/showcase_overview_clients.png)

- 切换查看实时速率、今日和近七天流量，监控 CPU、内存、存储、温度和运行时长。
- 查看 WAN 和 LAN 网口速率、流量加速、拥塞控制、IPv4 和 IPv6 地址、DNS 与 UPnP 映射。
- 按名称、IP 或 MAC 地址搜索设备，查看无线信号与流量历史，修改备注、设置限速或发送唤醒包。

### 网络与系统配置

![网络与系统配置](docs/images/showcase_config_system.png)

- 配置 LAN、WAN、PPPoE、DHCP 和 IPv6，调整无线信道、发射功率与加密方式，使用二维码分享 Wi-Fi。
- 管理防火墙区域、端口转发、通信规则与定时重启，查看系统日志，设置服务开机自启。
- 使用 `apk` 或 `opkg` 安装和更新软件包，管理 SSH 密钥，备份、恢复配置或刷写固件。

### 应用与远程管理

![OpenClash、文件共享与 SSH](docs/images/showcase_apps_openclash.png)

- OpenClash、Nikki（含 Concord）与 OpenWrt MoMo 使用统一的代理面板，支持相应内核提供的模式、代理组、节点测速、实时连接、规则与日志。OpenClash 还支持切换配置；不提供内核不支持的操作。
- 管理 Samba 共享目录及权限，传输文件，使用内置 SSH 终端执行命令。
- 当前源码已适配 MaoFan v1.3.6 数据，包括独立物理网口、WAN 流量计数来源及 NAT 类型识别。
- 需要排查问题时，可在设置页或登录页手动开始诊断采集，结束后保存本地 JSONL 文件。不自动上传；分享前请检查并脱敏。

### 多路由器与外观

![路由器切换与浅色、深色主题](docs/images/showcase_prism_themes.png)

保存、排序和切换多台路由器，自定义首页卡片。提供七种主题色、四种配色风格，以及浅色、深色和纯黑背景。MyWRT 使用 Android Keystore 或 iOS Keychain 保护已保存的凭据，并校验 SSH 主机密钥。

## 从源码构建

准备包含 Dart 3.14 或更高版本的 Flutter。Android 构建需要 JDK 17 和 Android SDK 35，iOS 构建需要 macOS 和 Xcode。以下命令在仓库根目录执行。

共享检查：

```bash
flutter pub get
flutter analyze lib test
flutter test --timeout=60s
```

Android（Release APK）：

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
```

APK 输出到 `build/app/outputs/flutter-apk/`。

iOS（macOS/Xcode，未签名 IPA）：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./tool/build_ios.sh
```

IPA 输出到 `build/ios/ipa/`，安装前须签名。详见 [iOS 指南](ios/README.md) 和[统一发布流程](ios/RELEASING.zh-CN.md)。

### 仓库结构

- `android/`、`ios/`：平台专属工程、图标与原生桥接。
- `lib/`：共享应用、页面、路由器客户端与 UI。
- `packages/prism_ui/`：随项目提供的 UI 库与着色器。
- `assets/`、`test/`、`docs/`、`tool/`：资源、测试、文档与构建工具。
- `.github/`：仓库问题反馈模板。

应用入口为 [lib/main.dart](lib/main.dart)。[lib/data](lib/data) 包含 OpenWrt、Mihomo 和 SSH 客户端、后台 JSON 解析与模拟后端。页面位于 [lib/views](lib/views)，通用组件位于 [lib/ui](lib/ui)，测试位于 [test](test)。

## 问题反馈与安全

请先搜索[已有问题](https://github.com/liuayueeryuan0313/MyWRT/issues)，再[提交反馈](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)。请附上应用版本、路由器型号、固件版本与复现步骤，详见[反馈指南](CONTRIBUTING.md)。

安全漏洞请通过 [GitHub 私密漏洞报告](https://github.com/liuayueeryuan0313/MyWRT/security/advisories/new) 提交，详见[安全政策](SECURITY.md)。

## 许可证与致谢

MyWRT 自有源码采用 [Apache 2.0](LICENSE)。仓库内的 `prism_ui` 采用 [GPL-3.0](packages/prism_ui/LICENSE)。分发组合构建的应用时，适用 GPL-3.0 对组合发布的要求。详见[第三方声明](packages/prism_ui/NOTICE)。

界面设计参考了 [FlClash](https://github.com/chen08209/FlClash)。感谢 [prism_ui](https://github.com/chen08209/prism_ui)、[OpenWrt](https://openwrt.org/)、[ImmortalWrt](https://immortalwrt.org/)、MaoFan、OpenClash、Mihomo、[dartssh2](https://pub.dev/packages/dartssh2) 和 [xterm.dart](https://pub.dev/packages/xterm) 的开发与维护者。
