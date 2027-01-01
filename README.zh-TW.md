<div align="center">

<img src="assets/images/mywrt_icon_light.png" alt="MyWRT" width="112" height="112" />

# MyWRT

在 Android 7.0+ 與 iOS 15+ 上管理 OpenWrt 和 ImmortalWrt 路由器。雙平台共用 Flutter 原始碼與同一個 [GitHub Release](https://github.com/liuayueeryuan0313/MyWRT/releases/latest)。

[English](README.md) · [简体中文](README.zh-CN.md) · **繁體中文** · [日本語](README.ja.md)

[![Release](https://img.shields.io/github/v/release/liuayueeryuan0313/MyWRT?style=flat-square&color=2563EB&label=Release)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Platform](https://img.shields.io/badge/Android-7.0%2B-10B981?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![iOS](https://img.shields.io/badge/iOS-15%2B-111827?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)

</div>

用手機檢視哪些裝置佔用了頻寬，分享 Wi-Fi QR Code，或直接開啟 SSH 終端機。MyWRT 透過 `/ubus` 和 SSH 直連路由器，介面使用 Flutter 和 [prism_ui](https://github.com/chen08209/prism_ui) 建置。

[下載 Android / iOS 最新版](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) · [功能概覽](#功能概覽) · [從原始碼建置](#從原始碼建置) · [提交回報](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)

> 以下功能以目前原始碼為準。最新可下載安裝套件請見 Releases；更新原始碼不等於發布安裝套件。

## 快速上手

1. 在 [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) 中選擇對應平台：Android 7.0+ 下載 APK（通常為 `arm64-v8a`，相容模擬器選擇 `x86_64`）；iOS 15+ 下載 IPA，須具有有效簽名和裝置授權才能安裝，參見 [iOS 安裝與建置指南](ios/README.md)。
2. 確認手機能連線至路由器。在 OpenWrt 或 ImmortalWrt 上啟用 `uhttpd` 和 `rpcd`，確保 `/ubus` 可用。
3. 輸入路由器位址（例如 `http://192.168.1.1`）、使用者名稱和密碼。如需使用終端機或傳輸檔案，請設定 SSH 密碼或私鑰。

**離線體驗**　登入頁提供測試模式，無需輸入帳號密碼即可使用模擬路由器。

### 路由器端依賴

| 元件 | 用途 |
| --- | --- |
| [MaoFan](https://github.com/huladabang/luci-theme-maofan) | 未安裝時可使用基礎管理功能。單裝置流量、即時連線、NAT 探測和詳細狀態資料需要 MaoFan 後端。 |
| Dropbear 或 OpenSSH | 提供終端機和檔案管理功能。RPC 權限受限時，部分操作可透過 SSH 執行。 |
| OpenClash、Nikki（含 Concord）、OpenWrt MoMo、PassWall 或 HomeProxy | 目前原始碼獨立識別已安裝的服務。即時代理資料需要對應控制介面及可驗證的服務歸屬；控制器歸屬不明或衝突時不連線。 |
| Samba4、UPnP 與網路喚醒 | 各功能需安裝對應服務。網路喚醒相容 `luci.wolultra`、標準 LuCI WoL 與支援的舊版 RPC 工具，視路由器權限而定。 |

## 功能概覽

### 首頁與裝置管理

![路由器概覽與裝置管理](docs/images/showcase_overview_clients.png)

- 切換檢視即時速率、今日和近七天流量，監控 CPU、記憶體、儲存、溫度和運作時間。
- 檢視 WAN 和 LAN 網路埠速率、流量加速、擁塞控制、IPv4 和 IPv6 位址、DNS 與 UPnP 對映。
- 按名稱、IP 或 MAC 位址搜尋裝置，檢視無線訊號與流量歷史，修改備註、設定限速或傳送喚醒封包。

### 網路與系統設定

![網路與系統設定](docs/images/showcase_config_system.png)

- 設定 LAN、WAN、PPPoE、DHCP 和 IPv6，調整無線頻道、發射功率與加密方式，使用QR Code分享 Wi-Fi。
- 管理防火牆區域、連接埠轉送、通訊規則與定時重啟，檢視系統日誌，設定服務開機自動啟動。
- 使用 `apk` 或 `opkg` 安裝和更新套件，管理 SSH 金鑰，備份、恢復設定或刷寫韌體。

### 應用程式與遠端管理

![OpenClash、檔案共享與 SSH](docs/images/showcase_apps_openclash.png)

- OpenClash、Nikki（含 Concord）與 OpenWrt MoMo 共用代理面板，支援各核心提供的模式、代理群組、節點測速、即時連線、規則與日誌。OpenClash 另外支援切換設定；不提供核心不支援的操作。
- 管理 Samba 共享目錄及權限，傳輸檔案，使用內建 SSH 終端機執行命令。
- 目前原始碼支援 MaoFan v1.3.6 資料，包括獨立實體網路埠、WAN 流量計數來源及 NAT 類型識別。
- 排查問題時，可在設定或登入頁手動開始診斷擷取，結束後儲存本機 JSONL 檔案。不會自動上傳；分享前請檢查並移除敏感資料。

### 多路由器與外觀

![路由器切換與淺色、深色主題](docs/images/showcase_prism_themes.png)

儲存、排序和切換多臺路由器，自訂首頁卡片。提供七種主題色、四種配色風格，以及淺色、深色和純黑背景。MyWRT 使用 Android Keystore 或 iOS Keychain 保護已儲存的登入資訊，並校驗 SSH 主機金鑰。

## 從原始碼建置

準備包含 Dart 3.14 或更高版本的 Flutter。Android 建置需要 JDK 17 和 Android SDK 35，iOS 建置需要 macOS 與 Xcode。以下命令於儲存庫根目錄執行。

共用檢查：

```bash
flutter pub get
flutter analyze lib test
flutter test --timeout=60s
```

Android（Release APK）：

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
```

APK 輸出到 `build/app/outputs/flutter-apk/`。

iOS（macOS/Xcode，未簽名 IPA）：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./tool/build_ios.sh
```

IPA 輸出到 `build/ios/ipa/`，安裝前須簽名。參見 [iOS 指南](ios/README.md) 與[統一發布流程](docs/RELEASING.md)。

### 儲存庫結構

- `android/`、`ios/`：平台專屬工程、圖示與原生橋接。
- `lib/`：共用應用程式、頁面、路由器客戶端與 UI。
- `packages/prism_ui/`：隨專案提供的 UI 程式庫與著色器。
- `assets/`、`test/`、`docs/`、`tool/`：資源、測試、文件與建置工具。
- `.github/`：儲存庫問題回報範本。

應用程式入口為 [lib/main.dart](lib/main.dart)。[lib/data](lib/data) 包含 OpenWrt、Mihomo 和 SSH 客戶端、後臺 JSON 解析與模擬後端。頁面位於 [lib/views](lib/views)，通用元件位於 [lib/ui](lib/ui)，測試位於 [test](test)。

## 問題回報與安全

請先搜尋[已有問題](https://github.com/liuayueeryuan0313/MyWRT/issues)，再[提交回報](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)。請附上應用程式版本、路由器型號、韌體版本與重現步驟，詳見[回報指南](CONTRIBUTING.md)。

安全漏洞請透過 [GitHub 私密漏洞報告](https://github.com/liuayueeryuan0313/MyWRT/security/advisories/new) 提交，詳見[安全政策](SECURITY.md)。

## 授權條款與致謝

MyWRT 自有原始碼採用 [Apache 2.0](LICENSE)。儲存庫內的 `prism_ui` 採用 [GPL-3.0](packages/prism_ui/LICENSE)。分發組合建置的應用時，適用 GPL-3.0 對組合釋出的要求。詳見[第三方宣告](packages/prism_ui/NOTICE)。

介面設計參考了 [FlClash](https://github.com/chen08209/FlClash)。感謝 [prism_ui](https://github.com/chen08209/prism_ui)、[OpenWrt](https://openwrt.org/)、[ImmortalWrt](https://immortalwrt.org/)、MaoFan、OpenClash、Mihomo、[dartssh2](https://pub.dev/packages/dartssh2) 和 [xterm.dart](https://pub.dev/packages/xterm) 的開發與維護者。
