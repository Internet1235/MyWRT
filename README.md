<div align="center">

<img src="docs/images/banner_hero.png" alt="MyWRT Banner" width="100%" />

<br />

# MyWRT

**全原生 OpenWrt / ImmortalWrt 移动端路由管家**

基于 Flutter 与开源 [`prism_ui`](https://github.com/chen08209/prism_ui) 液态玻璃组件库构建 · 零 WebView 套壳

[![Release](https://img.shields.io/github/v/release/liuayueeryuan0313/MyWRT?style=flat-square&color=2563EB&label=Release)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Platform](https://img.shields.io/badge/Android-7.0%2B%20(arm64--v8a)-10B981?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Flutter](https://img.shields.io/badge/Flutter-%3E%3D3.41%20%7C%20Dart%20%3E%3D3.14-0EA5E9?style=flat-square)](https://flutter.dev)
[![UI](https://img.shields.io/badge/UI-prism__ui%20(Open%20Source)-7C5CFF?style=flat-square)](https://github.com/chen08209/prism_ui)

[功能概览](#核心功能) · [依赖与兼容性](#运行环境与依赖说明) · [下载安装](#下载与快速上手) · [问题反馈](#问题反馈) · [技术架构](#技术架构与目录结构) · [源码构建](#从源码构建)

</div>

---

本项目在设计时参考了Flclash且部分功能借助了Maofan接口实现，在此感谢这些项目的开发与维护！

务必安装必要依赖luci-theme-maofan 
sh -c "$(curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh || wget -qO- https://ghfast.top/https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh)"

## 简介

**MyWRT** 是一款面向 OpenWrt / ImmortalWrt 路由器的原生 Android 管理客户端。应用直接通过路由器端 `uhttpd + rpcd (/ubus)` 接口与内置原生 SSH 通信，彻底告别在手机浏览器中缩放、反复登录 LuCI 网页后台的卡顿体验。

界面层基于开源 [`prism_ui`](https://github.com/chen08209/prism_ui) 液态玻璃组件库与自定义着色器渲染，并针对高刷新率交互、后台 Isolate JSON 解析与离线演示模式做了完整适配。

> [!IMPORTANT]
> **路由器端运行依赖说明（请务必阅读）**
> - **核心面板与状态功能需配合 MaoFan 插件**：首页状态采集、终端实时流量与历史统计、STUN NAT 探测、MaoFan 面板配置与在线升级等**核心与进阶功能必须路由器端安装 `luci-app-maofan`（兼容 `1.1.0` / `1.2.0`）方可运行**。
> - **基础通信依赖**：路由器需开启 `uhttpd` 与 `rpcd`（`/ubus`）；**强烈建议配置 SSH 密码或私钥**，当路由器 `rpcd` ACL 权限受限时应用可自动通过 SSH 回退执行，同时启用内置 SSH 命令行终端。
> - **可选扩展**：OpenClash 控制面板需路由器安装 `luci-app-openclash`（Mihomo / Clash Meta 内核）；Samba4 / UPnP / WoL 等模块会在检测到对应服务时自动启用。
> - **零门槛体验**：暂未安装 MaoFan 或手边没有路由器时，可直接在登录页进入内置的**离线测试模式（`测试路由器`）**完整体验全部界面与交互。

---

## 核心功能

### 1. 实时状态概览与终端掌控

<img src="docs/images/showcase_overview_clients.png" alt="实时状态概览与终端管控" width="100%" />

| 模块 | 主要能力 |
| :--- | :--- |
| **实时状态监控** | CPU 使用率与核心频率、内存/闪存占用、多路温度、系统运行时长；支持 **实时波形 / 今日 / 近 7 天** 下行与上行流量切换。 |
| **网口与硬件加速** | 可视化展示 WAN / LAN1–4（2.5G / 1G）与 USB 3.0 连通状态；直观呈现硬件流卸载（Offload）、BBR 拥塞控制与 FullCone 状态。 |
| **多 WAN 与公网信息** | 支持多 WAN 接口切换查看，实时显示 IPv4 / IPv6 地址、网关延迟（ms）、DNS、UPnP 映射条数与 NAT 类型探测。 |
| **终端管理与详情** | 在线/离线筛选与按设备类别分组，支持按速率排序与搜索；点击任意设备可查看单设备实时/7 天流量图、Wi-Fi 7 协商速率（如 `160MHz · 2x2`）与信号强度（dBm），并支持自定义备注、图标、独立限速与局域网唤醒（WoL）。 |

---

### 2. 配置中心、网络无线与 OpenWrt 系统运维

<img src="docs/images/showcase_config_system.png" alt="配置中心、网络无线与核心系统管理" width="100%" />

- **配置中心总览**：将「网络与转发」「OpenWrt 系统管理」「面板与状态」清晰分组，常用配置一触直达。
- **网络接口与无线管理**：
  - 完整管理 `LAN` / `WAN` / `WAN6`（Static / PPPoE / DHCP / DHCPv6），支持查看接口状态、网关/DNS 与快速重连。
  - 多射频无线管理（5 GHz / 2.4 GHz / 访客网络），支持 SSID、信道、发射功率、加密模式配置与一键复制密码；内置**高通 Wi-Fi 7 MLD 兼容保护**（自动识别 / `iwinfo CLI` 查询），避免误操作导致 `rpcd` 异常掉线。
  - 支持防火墙区域转发、端口转发、通信规则及 UPnP / NAT 管理。
- **核心系统维护**：
  - **定时重启与计划任务**：可视化管理 `Autoreboot` 计划（兼容现代 OpenWrt / ImmortalWrt `schedule` 及 LEDE `login` 配置段，采用 `uci.apply` 确保提交即时生效）与 `Crontab` 任务编辑重载。
  - **软件包管理（`apk` / `opkg`）**：展示 `/overlay` 存储空间，支持已安装/可升级筛选、列表更新、源配置及 `.apk` / `.ipk` 链接或本地上传安装。
  - **系统服务与日志**：集中管理 `init.d` 守护进程启停与开机自启，实时查看系统环形缓冲区日志与实时系统负载页。
  - **管理权、备份与 MaoFan 面板**：支持管理员密码与 Dropbear SSH 公钥管理、配置备份/恢复/刷写固件，以及 `MaoFan 面板配置` 与一键在线升级（支持国内加速镜像回退）。

---

### 3. 应用中心：OpenClash、Samba4 与原生 SSH 终端

<img src="docs/images/showcase_apps_openclash.png" alt="应用中心、OpenClash 控制面板与 Samba4 网络共享" width="100%" />

- **OpenClash / Mihomo 完整面板**：
  - **概览**：内核与插件版本状态、配置文件切换、热重载/重启服务、规则 / 全局 / 直连出站模式切换、实时上传下载速率与核心内存占用。
  - **策略组与节点测速**：支持策略组节点一键切换与延迟测速，专项兼容新版 Mihomo `proxy-providers` 分离接口。
  - **连接、规则与日志**：实时查看活动连接、过滤与断开、浏览分流规则与内核运行日志。
- **Samba4 网络共享**：可视化管理 SMB 文件共享服务启停、局域网访问地址复制、共享目录（含可读写/匿名权限、TimeMachine 目录）及工作组配置。
- **内置原生 SSH 终端**：基于 `dartssh2` + `xterm` 构建，支持密码与私钥登录、TOFU 主机指纹固定（Host Key Pinning）与快捷功能键栏（`ESC` / `TAB` / `CTRL` / `Ctrl+C` / 方向键）。

---

### 4. 开源 PrismUI 液态玻璃主题与多路由管理

<img src="docs/images/showcase_prism_themes.png" alt="开源 PrismUI 浅色液态玻璃与深色 OLED 主题及多路由切换" width="100%" />

- **开源 PrismUI 视觉体系**：采用开源 [`prism_ui`](https://github.com/chen08209/prism_ui) 液态玻璃着色器与 HCT 单色种子引擎，提供 7 套预设主题色（蔚蓝 / 青碧 / 翡翠 / 紫罗兰 / 玫瑰 / 琥珀 / 石板灰）、4 种色彩风格（鲜艳 / 柔和 / 轻染 / 单色）、3 档液态玻璃画质（标准 / 超清 / 关闭），完整支持**浅色 / 深色 / OLED 纯黑背景**。
- **多路由与安全存储**：支持保存多台路由器配置，快速切换、长按拖拽排序与删除；所有路由器密码、SSH 凭据与私钥均通过 **Android Keystore** 加密存储。
- **内置离线测试模式**：通过纯内存模拟后端（`DemoRouterBackend`）完整复现 OpenWrt + MaoFan + OpenClash + Samba4 + 定时重启等交互流程，不发出任何网络请求，安全零风险试用。

---

## 运行环境与依赖说明

| 项目 | 要求 / 说明 |
| :--- | :--- |
| **移动端系统** | Android `7.0+`（`minSdk 24`，`targetSdk 35`，`arm64-v8a`） |
| **路由器基础服务** | OpenWrt / ImmortalWrt，需启用 `uhttpd` 与 `rpcd`（`/ubus`） |
| **MaoFan 插件（核心依赖）** | 需安装 `luci-app-maofan`（已适配 `1.1.0` / `1.2.0`），驱动状态采集、终端流量、NAT 探测与面板配置 |
| **SSH（推荐配置）** | Dropbear / OpenSSH；用于内置终端以及 `rpcd` ACL 受限时的自动命令回退 |
| **mtwifi 无线（可选）** | 兼容 `luci-app-mtwifi` 的 MTK 专有驱动，自动识别设备及多 SSID，支持开关、SSID / 密码、隐藏、信道、带宽及百分比发射功率；需路由器具备 Lua、`mtkwifi` 库和 `/sbin/mtkwifi`，并允许 `file.exec` 或配置 SSH 回退。开关与原插件一致，仅改变当前接口运行状态，不保证重启后保留 |
| **OpenClash（可选）** | 需安装 `luci-app-openclash` 并开启外部控制面板（Mihomo / Clash API） |

---

## 下载与快速上手

1. 前往 [**GitHub Releases**](https://github.com/liuayueeryuan0313/MyWRT/releases) 下载最新版本的 `MyWRT-v*-arm64.apk` 并安装。
2. 打开应用：
   - **连接真实路由器**：输入路由器管理地址（如 `http://192.168.1.1` 或 `http://10.0.0.1`）、用户名（默认 `root`）与密码；推荐展开高级选项一并填写 SSH 密码或私钥。
   - **立即试用（无需路由器）**：点击登录页的 **「离线测试模式」**，即可直接进入模拟路由器体验完整功能。

---

## 问题反馈

反馈前请查看[运行环境与依赖说明](#运行环境与依赖说明)，并在 [GitHub Issues](https://github.com/liuayueeryuan0313/MyWRT/issues?q=is%3Aissue) 搜索同类问题。已有相关 Issue 时，可以在原帖补充版本、环境或复现信息。

- [新建 Issue](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)可提交应用故障、路由器兼容性问题、功能建议、文档改进和使用求助。填写方式和处理规则见[问题反馈指南](CONTRIBUTING.md)。
- 涉及账号凭据、权限绕过或其他安全漏洞，请使用 [GitHub 私密漏洞报告](https://github.com/liuayueeryuan0313/MyWRT/security/advisories/new)，详见[安全政策](SECURITY.md)。

---

## 技术架构与目录结构

- **渲染与 UI**：Flutter（`uses-material-design: false`）+ 开源 [`prism_ui`](https://github.com/chen08209/prism_ui)（`liquid_glass.frag` / `ink_sparkle.frag` 着色器）
- **性能与通信**：独立后台 Isolate JSON 解析（`json_offload.dart`）、`/ubus` JSON-RPC 客户端（`ubus_client.dart`）、Mihomo REST/WS 客户端（`mihomo_client.dart`）、`dartssh2` + `xterm` 原生终端
- **安全与存储**：Android Keystore 原生加密桥接（`prefs_store.dart` / `security_utils.dart`）、SSH Host Key 固定校验

```text
.
├── lib/
│   ├── main.dart                  # 应用入口、底部液态玻璃导航与全局主题装配
│   ├── data/                      # ubus / OpenWrt / OpenClash / Mihomo / SSH / Keystore / Demo 后端
│   ├── ui/                        # 自定义图标、本地化、通用卡片与性能工具
│   └── views/                     # 主页、终端、应用、配置、软件包、定时重启、SSH 终端、设置等视图
├── packages/
│   └── prism_ui/                  # 引入的开源 PrismUI 组件库（chen08209/prism_ui）
├── docs/
│   └── images/                    # README 宣传展示图
├── android/                       # Android 原生宿主与 Keystore SharedPreferences 桥接
└── test/                          # 单元测试与 Widget / OpenClash 集成测试
```

---

## 从源码构建

构建环境要求：**Flutter `>= 3.41`**、**Dart `>= 3.14`**、**JDK 17** 与 **Android SDK（API 35）**。

```bash
# 1. 拉取依赖
flutter pub get

# 2. 静态分析与自动化测试
flutter analyze lib test
flutter test --timeout=60s

# 3. 构建 arm64-v8a Release APK
flutter build apk --release --target-platform android-arm64
```

构建产物默认位于 `build/app/outputs/flutter-apk/app-release.apk`。

---

## 许可证

MyWRT 自有源码采用 [Apache License 2.0](LICENSE)。第三方代码适用各自的许可证。

随仓库提供的 `prism_ui` 采用 [GPL-3.0](packages/prism_ui/LICENSE)，其第三方代码声明见 [NOTICE](packages/prism_ui/NOTICE)。分发与 `prism_ui` 组合构建的应用时，适用 GPL-3.0 对组合发布的要求。

---

## 致谢

- [**prism_ui**](https://github.com/chen08209/prism_ui) — 提供核心 iOS 风格液态玻璃组件库与 HCT 单色主题引擎
- [**OpenWrt**](https://openwrt.org/) / [**ImmortalWrt**](https://immortalwrt.org/) — 路由器底层系统与 `ubus / rpcd / uci` 生态
- **MaoFan (`luci-app-maofan`)** — 提供路由器端高性能状态采集与面板接口
- **OpenClash / Mihomo**、[**dartssh2**](https://pub.dev/packages/dartssh2) 与 [**xterm.dart**](https://pub.dev/packages/xterm)
