<div align="center">

<img src="assets/images/mywrt_icon_light.png" alt="MyWRT" width="112" height="112" />

# MyWRT

Android 7.0 以降と iOS 15 以降で OpenWrt と ImmortalWrt のルーターを管理できます。両プラットフォームで Flutter のコードと同じ [GitHub Release](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) を共有します。

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · **日本語**

[![Release](https://img.shields.io/github/v/release/liuayueeryuan0313/MyWRT?style=flat-square&color=2563EB&label=Release)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![Platform](https://img.shields.io/badge/Android-7.0%2B-10B981?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)
[![iOS](https://img.shields.io/badge/iOS-15%2B-111827?style=flat-square)](https://github.com/liuayueeryuan0313/MyWRT/releases)

</div>

通信量の多い端末を調べたり、QR コードで Wi-Fi の接続情報を共有したり、スマートフォンから SSH でルーターを操作したりできます。MyWRT は `/ubus` と SSH でルーターに直接接続します。画面には Flutter と [prism_ui](https://github.com/chen08209/prism_ui) を使用しています。

[Android / iOS の最新版をダウンロード](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) · [主な機能](#主な機能) · [ビルド方法](#ビルド方法) · [問題を報告](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose)

> 以下の機能は現在のソースコードを対象としています。ダウンロード可能な最新版は Releases を参照してください。ソースコードの更新はインストールパッケージの公開を意味しません。

## はじめに

1. [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases/latest) から対象のプラットフォームを選択します。Android 7.0 以降は APK（通常は `arm64-v8a`、対応エミュレーターは `x86_64`）、iOS 15 以降は IPA をダウンロードします。IPA のインストールには有効な署名と端末の許可が必要です。[iOS インストール・ビルドガイド](ios/README.md)を参照してください。
2. ルーターにアクセスできるネットワークに接続します。OpenWrt または ImmortalWrt で `uhttpd` と `rpcd` を有効にし、`/ubus` が利用できることを確認します。
3. ルーターのアドレス（例：`http://192.168.1.1`）、ユーザー名、パスワードを入力します。ターミナルやファイル転送を使う場合は、SSH のパスワードまたは秘密鍵も設定します。

**オフラインで試す**　ログイン画面でデモモードを選ぶと、認証情報を入力せずに仮想ルーターで操作を試せます。

### ルーター側のサービス

| コンポーネント | 用途 |
| --- | --- |
| [MaoFan](https://github.com/huladabang/luci-theme-maofan) | 基本操作は MaoFan がなくても利用できます。端末別の通信量、接続状況、NAT テスト、詳細な統計情報には MaoFan が必要です。 |
| Dropbear または OpenSSH | ターミナルとファイル管理に使用します。RPC の権限が限られている場合、一部の操作は SSH 経由で実行できます。 |
| OpenClash、Nikki（Concord を含む）、OpenWrt MoMo、PassWall、HomeProxy | 現在のソースコードは各サービスを個別に検出します。リアルタイムのプロキシ情報には対応する制御 API とサービスの帰属確認が必要です。帰属が不明または競合するコントローラーには接続しません。 |
| Samba4、UPnP、Wake-on-LAN | それぞれ対応するサービスが必要です。Wake-on-LAN はルーターの権限に応じて `luci.wolultra`、標準 LuCI WoL、対応する旧 RPC ツールを利用します。 |

## 主な機能

### ダッシュボードと端末管理

![ルーターの状態と接続端末](docs/images/showcase_overview_clients.png)

- 現在の通信速度、当日と直近 7 日間の通信量を切り替えて表示。CPU 負荷、メモリ、ストレージ、温度、稼働時間も確認できます。
- WAN と LAN のリンク速度、フローオフロード、輻輳制御、IPv4 と IPv6 のアドレス、DNS、UPnP の割り当てを確認できます。
- 名前、IP アドレス、MAC アドレスで端末を検索。電波強度や通信履歴の確認、表示名の変更、速度制限、遠隔起動ができます。

### ネットワークとシステムの設定

![ネットワークとシステムの設定](docs/images/showcase_config_system.png)

- LAN、WAN、PPPoE、DHCP、IPv6 を設定。Wi-Fi のチャンネル、送信出力、暗号化方式を変更し、QR コードで接続情報を共有できます。
- ファイアウォールのゾーン、ポート転送、通信ルール、再起動の予約を管理。システムログの閲覧やサービスの自動起動設定にも対応しています。
- `apk` と `opkg` によるパッケージのインストールと更新、SSH 鍵の管理、設定のバックアップと復元、ファームウェアの書き込みができます。

### アプリとリモート操作

![OpenClash、ファイル共有、SSH](docs/images/showcase_apps_openclash.png)

- OpenClash、Nikki（Concord を含む）、OpenWrt MoMo は共通のプロキシ画面を使い、各コアが対応するモード、グループ、遅延測定、接続状況、ルール、ログを表示します。OpenClash はプロファイル切り替えにも対応します。非対応の操作は提供しません。
- Samba の共有フォルダーとアクセス権を管理し、ファイルを転送したり、内蔵 SSH ターミナルでコマンドを実行したりできます。
- 現在のソースコードは MaoFan v1.3.6 の独立した物理ポート、WAN 通信量カウンターの取得元、NAT タイプのデータに対応しています。
- 問題の調査には設定画面またはログイン画面で診断記録を手動開始し、終了時にローカル JSONL ファイルへ保存できます。自動アップロードは行いません。共有前に内容を確認し、機密情報を除去してください。

### プロファイルとテーマ

![ルーターの切り替えとライト・ダークテーマ](docs/images/showcase_prism_themes.png)

複数のルーターを保存して並べ替え、接続先を切り替えられます。ホーム画面のカード、7 種類のテーマカラー、4 種類の配色、ライト・ダーク・黒の背景を選べます。保存した認証情報は Android Keystore または iOS Keychain で保護し、SSH 接続時にはホスト鍵を検証します。

## ビルド方法

Dart 3.14 以降を含む Flutter を用意してください。Android のビルドには JDK 17 と Android SDK 35、iOS のビルドには macOS と Xcode が必要です。以下はリポジトリのルートで実行します。

共通のチェック：

```bash
flutter pub get
flutter analyze lib test
flutter test --timeout=60s
```

Android（Release APK）：

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
```

APK は `build/app/outputs/flutter-apk/` に出力されます。

iOS（macOS/Xcode、未署名 IPA）：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./tool/build_ios.sh
```

IPA は `build/ios/ipa/` に出力され、インストール前に署名が必要です。[iOS ガイド](ios/README.md)と[統一リリース手順](docs/RELEASING.md)を参照してください。

### リポジトリ構成

- `android/`、`ios/`：プラットフォーム別のプロジェクト、アイコン、ネイティブブリッジ。
- `lib/`：共通アプリ、画面、ルータークライアントと UI。
- `packages/prism_ui/`：同梱 UI ライブラリとシェーダー。
- `assets/`、`test/`、`docs/`、`tool/`：素材、テスト、ドキュメント、ビルドツール。
- `.github/`：Issue テンプレート。

エントリーポイントは [lib/main.dart](lib/main.dart) です。[lib/data](lib/data) に OpenWrt、Mihomo、SSH のクライアント、バックグラウンドでの JSON 解析処理、デモ用バックエンドがあります。画面は [lib/views](lib/views)、共通部品は [lib/ui](lib/ui)、テストは [test](test) にあります。

## 問題の報告とセキュリティ

[既存の Issue](https://github.com/liuayueeryuan0313/MyWRT/issues) を検索してから、[新しい Issue](https://github.com/liuayueeryuan0313/MyWRT/issues/new/choose) にアプリのバージョン、ルーターの機種、ファームウェアのバージョン、再現手順を記載してください。詳しくは[投稿ガイド](CONTRIBUTING.md)をご覧ください。

脆弱性は [GitHub の非公開報告フォーム](https://github.com/liuayueeryuan0313/MyWRT/security/advisories/new) からご連絡ください。[セキュリティポリシー](SECURITY.md)もご確認ください。

## ライセンスと謝辞

MyWRT 独自のソースコードには [Apache 2.0](LICENSE)、同梱の `prism_ui` には [GPL-3.0](packages/prism_ui/LICENSE) が適用されます。両者を組み合わせたアプリの配布には GPL-3.0 の要件が適用されます。[第三者の著作権表示](packages/prism_ui/NOTICE)もご覧ください。

画面設計は [FlClash](https://github.com/chen08209/FlClash) を参考にしています。[prism_ui](https://github.com/chen08209/prism_ui)、[OpenWrt](https://openwrt.org/)、[ImmortalWrt](https://immortalwrt.org/)、MaoFan、OpenClash、Mihomo、[dartssh2](https://pub.dev/packages/dartssh2)、[xterm.dart](https://pub.dev/packages/xterm) の開発者とメンテナーの皆様に感謝します。
