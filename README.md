<div align="center">

<img src="assets/images/mywrt_icon_light.png" alt="MyWRT" width="112" height="112" />

# MyWRT

An Android app for managing OpenWrt and ImmortalWrt routers.

**English** · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [日本語](README.ja.md)

[![Release](https://img.shields.io/github/v/release/liuayueeryuan0313/MyWRT?style=flat-square&color=2563EB&label=Release)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Platform](https://img.shields.io/badge/Android-7.0%2B-10B981?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)

</div>

Check which devices are using your bandwidth, share Wi-Fi access with a QR code, or open an SSH session from your phone. MyWRT connects directly to your router over `/ubus` and SSH. The interface is built with Flutter and [prism_ui](https://github.com/chen08209/prism_ui).

[Download the latest APK](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) · [Features](#features) · [Build from source](#build-from-source) · [Report an issue](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)

## Getting started

1. On Android 7.0 or later, install the APK from [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases/latest). Choose `arm64-v8a` for most phones or `x86_64` for a compatible emulator.
2. Connect to a network that can reach your router. On OpenWrt or ImmortalWrt, enable `uhttpd` and `rpcd` and make sure `/ubus` is available.
3. Enter the router address (for example, `http://192.168.1.1`), username and password. For terminal access and file transfers, configure SSH with a password or private key.

**Try it offline.** Choose demo mode on the sign-in screen to explore a simulated router without entering credentials.

### Router integrations

| Component | What it enables |
| --- | --- |
| [MaoFan](https://github.com/huladabang/luci-theme-maofan) | Basic router access works without MaoFan. Install its backend for per-device traffic, connection tracking, NAT tests and detailed status data. |
| Dropbear or OpenSSH | Terminal sessions, file management and fallback for supported operations when RPC permissions are limited. |
| OpenClash, PassWall or HomeProxy | MyWRT detects installed services. For live OpenClash data, enable the Mihomo controller. |
| Samba4, UPnP and Wake-on-LAN | Each feature needs the corresponding router service. The published 1.7.0 release uses `luci.wolultra` for wake requests. |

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

- Switch OpenClash profiles, pin proxy groups, test node latency and inspect active connections, rules and logs.
- Manage Samba shares and permissions, transfer files and run commands in the built-in SSH terminal.

### Profiles and appearance

![Router profiles and light and dark themes](docs/images/showcase_prism_themes.png)

Save and reorder router profiles, switch between routers and customize dashboard cards. Choose from seven accent colors, four color styles and light, dark or pure black backgrounds. MyWRT uses Android Keystore to protect saved credentials and checks SSH host keys.

## Build from source

Use Flutter with Dart 3.14 or later, JDK 17 and Android SDK 35. Run these commands from the repository root.

```bash
flutter pub get
flutter analyze lib test
flutter test --timeout=60s
flutter build apk --release --target-platform android-arm64
```

The ARM64 APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

The app starts in [lib/main.dart](lib/main.dart). [lib/data](lib/data) contains the OpenWrt, Mihomo and SSH clients, background JSON parsing and the demo backend. Screens live in [lib/views](lib/views), shared components in [lib/ui](lib/ui) and tests in [test](test).

## Feedback and security

Search [existing issues](https://github.com/liuayueeryuan0313/MyWRT/issues) before [opening a new one](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose). Include the app version, router model, firmware version and steps to reproduce the problem. See the [contribution guide](CONTRIBUTING.md) for details.

Report vulnerabilities through [private security reporting](https://github.com/liuayueeryuan0313/MyWRT/security/advisories/new). See the [security policy](SECURITY.md).

## License and credits

MyWRT's own source code is licensed under [Apache 2.0](LICENSE). The bundled `prism_ui` library is licensed under [GPL-3.0](packages/prism_ui/LICENSE). Distribution of the combined app is subject to GPL-3.0 requirements. See the [third-party notices](packages/prism_ui/NOTICE).

The design draws inspiration from [FlClash](https://github.com/chen08209/FlClash). Thanks to the maintainers of [prism_ui](https://github.com/chen08209/prism_ui), [OpenWrt](https://openwrt.org/), [ImmortalWrt](https://immortalwrt.org/), MaoFan, OpenClash, Mihomo, [dartssh2](https://pub.dev/packages/dartssh2) and [xterm.dart](https://pub.dev/packages/xterm).
