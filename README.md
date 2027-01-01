<div align="center">

<img src="assets/images/mywrt_icon_light.png" alt="MyWRT" width="112" height="112" />

# MyWRT

Manage OpenWrt and ImmortalWrt routers on Android 7.0+ and iOS 15+. Both apps share one Flutter codebase and one [GitHub Release](https://github.com/liuayueeryuan0313/MyWRT/releases/latest).

**English** · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md)

[![Release](https://img.shields.io/github/v/release/liuayueeryuan0313/MyWRT?style=flat-square&color=2563EB&label=Release)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Platform](https://img.shields.io/badge/Android-7.0%2B-10B981?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![iOS](https://img.shields.io/badge/iOS-15%2B-111827?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)

</div>

Check which devices are using your bandwidth, share Wi-Fi access with a QR code, or open an SSH session from your phone. MyWRT connects directly to your router over `/ubus` and SSH. The interface is built with Flutter and [prism_ui](https://github.com/chen08209/prism_ui).

[Download Android & iOS](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) · [Features](#features) · [Build from source](#build-from-source) · [Report an issue](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)

> Features below describe the current source tree. See Releases for the latest downloadable builds; a source update does not publish an installation package.

## Getting started

1. Open [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) and select your platform: Android 7.0+ uses an APK (`arm64-v8a` for most phones, `x86_64` for compatible emulators); iOS 15+ uses an IPA requiring valid signing and device authorization. See the [iOS installation and build guide](ios/README.md).
2. Connect to a network that can reach your router. On OpenWrt or ImmortalWrt, enable `uhttpd` and `rpcd` and make sure `/ubus` is available.
3. Enter the router address (for example, `http://192.168.1.1`), username and password. For terminal access and file transfers, configure SSH with a password or private key.

**Try it offline.** Choose demo mode on the sign-in screen to explore a simulated router without entering credentials.

### Router integrations

| Component | What it enables |
| --- | --- |
| [MaoFan](https://github.com/huladabang/luci-theme-maofan) | Basic router access works without MaoFan. Install its backend for per-device traffic, connection tracking, NAT tests and detailed status data. |
| Dropbear or OpenSSH | Terminal sessions, file management and fallback for supported operations when RPC permissions are limited. |
| OpenClash, Nikki (including Concord), OpenWrt MoMo, PassWall or HomeProxy | Current source detects installed services independently. Live proxy data requires the corresponding control API and verifiable service ownership; an unverified or conflicting controller is not connected. |
| Samba4, UPnP and Wake-on-LAN | Each feature needs the corresponding router service. Wake-on-LAN supports `luci.wolultra`, standard LuCI WoL and supported legacy RPC tools, subject to router permissions. |

## Features

### Dashboard and devices

![Router dashboard and connected devices](docs/images/showcase_overview_clients.png)

- Switch between live transfer rates, today's traffic and seven-day totals. Check CPU load, memory, storage, temperature and uptime.
- Inspect WAN and LAN link speeds, traffic offloading, congestion control, IPv4 and IPv6 addresses, DNS and UPnP mappings.
- Find a device by name, IP or MAC address. View its Wi-Fi signal and transfer history, edit its label, set a speed limit or send a wake packet.

### Network and system settings

![Network and system settings](docs/images/showcase_config_system.png)

- Configure LAN, WAN, PPPoE, DHCP and IPv6. Change Wi-Fi channels, transmit power and encryption, or share network access by QR code.
- Manage firewall zones, port forwarding, traffic rules and scheduled reboots. Inspect system logs and control startup services.
- Install and update packages with `apk` or `opkg`, manage SSH keys, back up or restore settings, and flash firmware.

### Apps and remote access

![OpenClash, file sharing and SSH](docs/images/showcase_apps_openclash.png)

- Manage OpenClash, Nikki (including Concord) and OpenWrt MoMo using shared proxy panels for supported modes, groups, latency tests, connections, rules and logs. OpenClash also supports profile switching. Unsupported operations are not offered.
- Manage Samba shares and permissions, transfer files and run commands in the built-in SSH terminal.
- The current source supports MaoFan v1.3.6 data, including standalone physical ports, WAN traffic counter sources and NAT classification.
- Start diagnostic capture only when needed from Settings or sign-in. Stop to save a local JSONL file; nothing is automatically uploaded. Review and redact before sharing.

### Profiles and appearance

![Router profiles and light and dark themes](docs/images/showcase_prism_themes.png)

Save and reorder router profiles, switch between routers and customize dashboard cards. Choose from seven accent colors, four color styles and light, dark or pure black backgrounds. MyWRT uses Android Keystore or iOS Keychain to protect saved credentials and checks SSH host keys.

## Build from source

Use Flutter with Dart 3.14 or later. Android builds require JDK 17 and Android SDK 35; iOS builds require macOS and Xcode. Run these commands at the repository root.

Shared checks:

```bash
flutter pub get
flutter analyze lib test
flutter test --timeout=60s
```

Android (release APK):

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
```

APKs are written to `build/app/outputs/flutter-apk/`.

iOS (unsigned IPA, macOS/Xcode):

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./tool/build_ios.sh
```

The IPA is written to `build/ios/ipa/`. It must be signed before installation. See the [iOS guide](ios/README.md) and [unified release instructions](docs/RELEASING.md).

### Repository layout

- `android/`, `ios/`: platform-specific runners, icons and native bridges.
- `lib/`: shared application, screens, router clients and UI.
- `packages/prism_ui/`: bundled UI library and shaders.
- `assets/`, `test/`, `docs/`, `tool/`: assets, tests, documentation and build tools.
- `.github/`: repository issue templates.

The app starts in [lib/main.dart](lib/main.dart). [lib/data](lib/data) contains the OpenWrt, Mihomo and SSH clients, background JSON parsing and the demo backend. Screens live in [lib/views](lib/views), shared components in [lib/ui](lib/ui) and tests in [test](test).

## Feedback and security

Search [existing issues](https://github.com/liuayueeryuan0313/MyWRT/issues) before [opening a new one](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose). Include the app version, router model, firmware version and steps to reproduce the problem. See the [contribution guide](CONTRIBUTING.md) for details.

Report vulnerabilities through [private security reporting](https://github.com/liuayueeryuan0313/MyWRT/security/advisories/new). See the [security policy](SECURITY.md).

## License and credits

MyWRT's own source code is licensed under [Apache 2.0](LICENSE). The bundled `prism_ui` library is licensed under [GPL-3.0](packages/prism_ui/LICENSE). Distribution of the combined app is subject to GPL-3.0 requirements. See the [third-party notices](packages/prism_ui/NOTICE).

The design draws inspiration from [FlClash](https://github.com/chen08209/FlClash). Thanks to the maintainers of [prism_ui](https://github.com/chen08209/prism_ui), [OpenWrt](https://openwrt.org/), [ImmortalWrt](https://immortalwrt.org/), MaoFan, OpenClash, Mihomo, [dartssh2](https://pub.dev/packages/dartssh2) and [xterm.dart](https://pub.dev/packages/xterm).
