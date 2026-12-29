import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/app_logger.dart';
import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'router_manager_sheet.dart';
import 'package:maofan_router/ui/language.dart';

Future<void> _openExternalLink(
  BuildContext context,
  RouterStore store,
  String url, {
  required String label,
}) async {
  final opened = await store.prefs.openUrl(url);
  if (!opened && context.mounted) {
    await copyWithToast(context, label, url);
  }
}

/// App settings and router management.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  Map<String, String> get languages => {
    'system': tr('跟随系统'),
    'zh_CN': '简体中文',
    'zh_TW': '繁體中文',
    'ja': '日本語',
    'en': 'English',
  };

  Future<void> _chooseLanguage() async {
    final selected = await ui.showSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              CardSectionTitle(title: tr("语言"), glyph: AppIcons.globe),
              for (final entry in languages.entries)
                ui.Chip(
                  label: entry.value,
                  selected: widget.store.languageKey == entry.key,
                  onPressed: () => Navigator.pop(context, entry.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && mounted) await widget.store.setLanguage(selected);
  }

  Future<void> _confirmLogout() async {
    dismissKeyboardFocus();
    final ok = await showConfirmDialog(
      context,
      title: tr("断开当前会话"),
      message: tr("退出当前登录并返回登录页？"),
      confirmLabel: tr("退出"),
    );
    if (!ok || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await widget.store.logout();
  }

  String _themeModeLabel(String key) => switch (key) {
    'light' => tr("浅色"),
    'dark' => tr("深色"),
    _ => tr("跟随系统"),
  };

  String _seedPresetLabel(int argb) {
    for (final (name, value) in themeSeedPresets) {
      if (value == argb) return tr(name);
    }
    return tr("自定义");
  }

  Future<void> _exportAppLogs() async {
    await AppLogger.instance.flush();
    final content = AppLogger.instance.buildExportText();
    final fileName = AppLogger.instance.suggestedExportFileName();
    try {
      final tmp = File('${Directory.systemTemp.path}/$fileName');
      await tmp.writeAsString(content);
      final saved = await widget.store.prefs.saveFile(
        srcPath: tmp.path,
        fileName: fileName,
        mimeType: 'text/plain',
      );
      try {
        await tmp.delete();
      } catch (_) {}
      if (!mounted) return;
      if (saved) {
        showToast(context, tr("已导出日志 {0}", [fileName]), level: ui.BannerLevel.success);
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    await copyWithToast(context, tr("最近 3 次启动日志"), content);
  }

  void _openAppLogsSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => _AppLaunchLogsSheet(
          store: widget.store,
          onExport: _exportAppLogs,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    final listenable = Listenable.merge([
      store.appRevision,
      store.profilesRevision,
      AppLogger.instance.revision,
    ]);

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("应用设置")),
        loading: store.busyNotifier,
      ),
      body: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          return ListView(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 40),
            children: [
              _buildAppSettings(context, store),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAppSettings(BuildContext context, RouterStore store) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (store.showMaofanNotice) MaofanMissingBanner(store: store),
        DashboardCard(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              _SettingsNavRow(
                glyph: AppIcons.palette,
                title: tr("外观"),
                subtitle: '${_themeModeLabel(store.themeModeKey)} · ${_seedPresetLabel(store.seedArgb)}',
                onTap: () => Navigator.of(context).push(
                  ui.CardPageRoute<void>(
                    builder: (_) => AppearanceSettingsPage(store: store),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: ui.Divider(height: 1),
              ),
              _SettingsNavRow(
                glyph: AppIcons.globe,
                title: tr("语言"),
                trailingText: languages[store.languageKey] ?? tr('跟随系统'),
                onTap: _chooseLanguage,
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: ui.Divider(height: 1),
              ),
              _SettingsNavRow(
                glyph: AppIcons.router,
                title: tr("已保存路由器管理"),
                trailingText: tr("{0} 台", [store.routerProfiles.length]),
                onTap: () => showRouterManagerSheet(context, store),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: ui.Divider(height: 1),
              ),
              _SettingsNavRow(
                glyph: AppIcons.globe,
                title: tr("关于"),
                subtitle: store.supportsAppUpdates
                    ? tr("检查更新 · {0}", [store.appVersionLabel])
                    : store.appVersionLabel,
                trailingText: store.hasAppUpdate ? tr("有新版本") : '',
                onTap: () => Navigator.of(context).push(
                  ui.CardPageRoute<void>(
                    builder: (_) => AboutPage(store: store),
                  ),
                ),
              ),
            ],
          ),
        ),

        // 运行日志（保留最近 3 次启动日志 + 一键导出）
        DashboardCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              CardSectionTitle(
                title: tr("运行日志"),
                subtitle:
                    tr("保留最近 {0} 次启动 · 当前 {1} 次 / {2} 条", [AppLogger.maxSessions, AppLogger.instance.sessionCount, AppLogger.instance.totalEntryCount]),
                glyph: AppIcons.logs,
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: ui.TonalButton(
                      label: tr("查看日志"),
                      glyph: AppIcons.listLines,
                      size: ui.TonalButtonSize.section,
                      onPressed: _openAppLogsSheet,
                    ),
                  ),
                  Expanded(
                    child: ui.FilledButton(
                      onPressed: _exportAppLogs,
                      child: Text(tr("导出日志")),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        DashboardCard(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            height: 46,
            child: ui.OutlinedButton(
              onPressed: _confirmLogout,
              child: Text(tr("断开当前会话 / 返回登录页")),
            ),
          ),
        ),
      ],
    );
  }
}

/// Dedicated Appearance settings page (`应用设置 -> 外观`).
class AppearanceSettingsPage extends StatelessWidget {
  const AppearanceSettingsPage({super.key, required this.store});

  final RouterStore store;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("外观")),
        loading: store.busyNotifier,
      ),
      body: ListenableBuilder(
        listenable: store.appRevision,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          return ListView(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 40),
            children: [
              DashboardCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    CardSectionTitle(
                      title: tr("主题模式"),
                      glyph: AppIcons.palette,
                    ),
                    ui.SegmentedControl<String>(
                      nativeUIKit: true,
                      value: store.themeModeKey,
                      segments: [
                        ('system', tr("跟随系统")),
                        ('light', tr("浅色")),
                        ('dark', tr("深色")),
                      ],
                      onChanged: store.setThemeModeKey,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DashboardCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    CardSectionTitle(title: tr("主题配色")),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final (name, argb) in themeSeedPresets)
                          _SeedSwatch(
                            label: name,
                            color: Color(argb),
                            selected: store.seedArgb == argb,
                            onTap: () => store.setSeedArgb(argb),
                          ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          tr("色彩风格"),
                          style: ui.AppTextStyle.footnote
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                        ui.SegmentedControl<String>(
                          nativeUIKit: true,
                          value: store.colorStyleKey,
                          segments: [
                            ('vivid', tr("鲜艳")),
                            ('soft', tr("柔和")),
                            ('tinted', tr("轻染")),
                            ('monochrome', tr("单色")),
                          ],
                          onChanged: store.setColorStyleKey,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DashboardCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    CardSectionTitle(title: tr("材质与显示")),
                    if (!Platform.isIOS)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Text(
                            tr("液态玻璃"),
                            style: ui.AppTextStyle.footnote
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          ui.SegmentedControl<String>(
                            value: store.glassQualityKey,
                            segments: [
                              ('standard', tr("标准")),
                              ('ultra', tr("超清")),
                              ('off', tr('关闭功能')),
                            ],
                            onChanged: store.setGlassQualityKey,
                          ),
                        ],
                      ),
                    DashboardBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr("OLED 纯黑深色背景"),
                              style: ui.AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ),
                          ui.Switch(
                            value: store.pureBlack,
                            onChanged: store.setPureBlack,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Dedicated About page (`应用设置 -> 关于`):
/// Hero icon/name/version/description -> Project/Issues/Developer links ->
/// Third-party libraries & copyright notice.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.store});

  final RouterStore store;

  Future<void> _manualCheckUpdate(BuildContext context) async {
    final res = await store.checkAppUpdate(silent: false);
    if (!context.mounted) return;
    showToast(
      context,
      res.message,
      level: !res.ok
          ? ui.BannerLevel.error
          : (res.hasUpdate ? ui.BannerLevel.success : ui.BannerLevel.info),
    );
  }

  Widget _buildUpdateCard(BuildContext context) {
    final cs = context.colorScheme;
    final latest = store.latestAppRelease;
    final updateStatusText = store.checkingAppUpdate
        ? tr("正在检查最新版本…")
        : store.appUpdateCheckError != null
        ? store.appUpdateCheckError!
        : store.hasAppUpdate && latest != null
        ? tr("发现新版本 v{0}（当前 v{1}）", [latest.version, store.appVersionName])
        : latest != null
        ? tr("当前已是最新版本 (v{0})", [store.appVersionName])
        : tr("点击检查 GitHub Releases 最新版本");

    return DashboardCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          CardSectionTitle(
            title: tr("检查更新"),
            glyph: AppIcons.download,
            trailing: store.hasAppUpdate && latest != null
                ? StatusPill(
                    label: tr("新版本 v{0}", [latest.version]),
                    tone: StatusTone.success,
                    compact: true,
                  )
                : StatusPill(
                    label: 'v${store.appVersionName}',
                    tone: StatusTone.muted,
                    compact: true,
                  ),
          ),
          DashboardBlock(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        tr("每次打开自动检查更新"),
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Text(
                        tr("有新版本时在主页顶部提醒"),
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ui.Switch(
                  value: store.autoCheckAppUpdate,
                  onChanged: store.setAutoCheckAppUpdate,
                ),
              ],
            ),
          ),
          DashboardBlock(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        tr("手动检查更新"),
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Text(
                        updateStatusText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .copyWith(
                              color: store.appUpdateCheckError != null
                                  ? cs.destructive
                                  : (store.hasAppUpdate
                                        ? cs.success
                                        : cs.onSurfaceVariant),
                            ),
                      ),
                    ],
                  ),
                ),
                if (store.checkingAppUpdate)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: ui.ActivityIndicator(size: 18),
                  )
                else
                  ui.TonalButton(
                    label: tr("立即检查"),
                    size: ui.TonalButtonSize.compact,
                    onPressed: () => _manualCheckUpdate(context),
                  ),
              ],
            ),
          ),
          if (store.hasAppUpdate && latest != null)
            DashboardBlock(
              fill: cs.primaryContainer.withValues(alpha: 0.42),
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          latest.name.isNotEmpty
                              ? latest.name
                              : 'MyWRT v${latest.version}',
                          style: ui.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                      if (latest.publishedDate.isNotEmpty)
                        Text(
                          latest.publishedDate,
                          style: ui.AppTextStyle.caption2
                              .of(context)
                              .toTabular
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                  if (latest.notes.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        for (final line in latest.notes.take(4))
                          Text(
                            '• $line',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  if (store.isIOSAppUpdate)
                    Text(
                      store.latestAppReleaseHasIOSPackage
                          ? tr("iOS 安装包需要有效的签名和设备授权，下载后请按发布说明安装。")
                          : tr("该版本暂未提供 iOS 安装包。"),
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      if (!store.isIOSAppUpdate ||
                          store.latestAppReleaseHasIOSPackage)
                        Expanded(
                          child: ui.FilledButton(
                            onPressed: () => unawaited(
                              _openExternalLink(
                                context,
                                store,
                                store.isIOSAppUpdate
                                    ? latest.ipaDownloadUrl!
                                    : (latest.apkDownloadUrl ?? latest.htmlUrl),
                                label: tr("安装包下载链接"),
                              ),
                            ),
                            child: Text(
                              store.isIOSAppUpdate
                                  ? tr("下载 IPA")
                                  : tr("前往下载"),
                            ),
                          ),
                        ),
                      ui.TonalButton(
                        label: tr("发布页"),
                        onPressed: () => unawaited(
                          _openExternalLink(
                            context,
                            store,
                            latest.htmlUrl,
                            label: tr("发布页链接"),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static const _thirdPartyLibraries =
      <({String name, String license, String desc, String url})>[
        (
          name: 'Flutter & Dart SDK',
          license: 'BSD-3-Clause',
          desc: '跨平台原生渲染引擎与标准运行库',
          url: 'https://flutter.dev',
        ),
        (
          name: 'prism_ui',
          license: 'Open Source',
          desc: '由 chen08209 开源的液态玻璃组件库与 HCT 主题引擎',
          url: 'https://github.com/chen08209/prism_ui',
        ),
        (
          name: 'dartssh2',
          license: 'MIT',
          desc: '纯 Dart SSHv2 协议客户端与端口转发实现',
          url: 'https://pub.dev/packages/dartssh2',
        ),
        (
          name: 'xterm.dart',
          license: 'MIT',
          desc: 'Flutter 原生终端模拟器组件',
          url: 'https://pub.dev/packages/xterm',
        ),
        (
          name: 'OpenWrt / ImmortalWrt & MaoFan',
          license: 'GPL / Apache',
          desc: '路由器底层 uBus / rpcd / UCI 与 luci-app-maofan 生态支持',
          url: 'https://openwrt.org',
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("关于")),
        loading: store.busyNotifier,
      ),
      body: ListenableBuilder(
        listenable: store.appRevision,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          return ListView(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 40),
            children: [
              // 1. 项目大图标、名称、版本与介绍
              DashboardCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const MyWrtBrandIcon(size: 88, radius: 24),
                    const SizedBox(height: 14),
                    Text(
                      'MyWRT',
                      style: ui.AppTextStyle.title1.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    StatusPill(
                      label: store.appVersionLabel,
                      tone: StatusTone.info,
                      onPressed: () => copyWithToast(
                        context,
                        tr("版本号"),
                        'MyWRT ${store.appVersionLabel}',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr("全原生 OpenWrt / ImmortalWrt 移动端路由管家。基于 Flutter 与开源 prism_ui 液态玻璃组件库构建，通过 uBus 与原生 SSH 直连路由器，提供状态监控、终端管控、网络配置、系统运维与 OpenClash 完整管理体验。"),
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.55),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (store.supportsAppUpdates) ...[
                _buildUpdateCard(context),
                const SizedBox(height: 12),
              ],

              // 2. 项目主页、反馈（Issues）、开发者主页
              DashboardCard(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Column(
                  children: [
                    _SettingsNavRow(
                      glyph: AppIcons.globe,
                      title: tr("项目主页"),
                      subtitle: tr("GitHub 开源仓库与版本发布"),
                      trailingText: 'GitHub',
                      onTap: () => unawaited(
                        _openExternalLink(
                          context,
                          store,
                          RouterStore.appProjectUrl,
                          label: tr("项目主页链接"),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: ui.Divider(height: 1),
                    ),
                    _SettingsNavRow(
                      glyph: AppIcons.logs,
                      title: tr("反馈（Issues）"),
                      subtitle: tr("提交问题反馈、兼容报告与功能建议"),
                      trailingText: 'Issues',
                      onTap: () => unawaited(
                        _openExternalLink(
                          context,
                          store,
                          RouterStore.appIssuesUrl,
                          label: tr("Issues 反馈链接"),
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: ui.Divider(height: 1),
                    ),
                    _SettingsNavRow(
                      glyph: AppIcons.link,
                      title: tr("开发者主页"),
                      subtitle: tr("访问作者 GitHub 主页了解更多项目"),
                      trailingText: '@liuayueeryuan0313',
                      onTap: () => unawaited(
                        _openExternalLink(
                          context,
                          store,
                          RouterStore.appDeveloperUrl,
                          label: tr("开发者主页链接"),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. 第三方库声明
              DashboardCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    CardSectionTitle(
                      title: tr("第三方库声明"),
                      subtitle: tr("感谢以下开源项目与生态支持"),
                      glyph: AppIcons.packageBox,
                    ),
                    for (var i = 0; i < _thirdPartyLibraries.length; i++) ...[
                      if (i > 0) const ui.Divider(height: 1),
                      Builder(
                        builder: (context) {
                          final lib = _thirdPartyLibraries[i];
                          return ui.PressRegion(
                            onTap: () => unawaited(
                              _openExternalLink(
                                context,
                                store,
                                lib.url,
                                label: tr("{0} 主页", [lib.name]),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 10,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 2,
                                      children: [
                                        Text(
                                          lib.name,
                                          style: ui.AppTextStyle.subheadline.of(
                                            context,
                                            emphasized: true,
                                          ),
                                        ),
                                        Text(
                                          lib.desc,
                                          style: ui.AppTextStyle.caption1
                                              .of(context)
                                              .copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  StatusPill(
                                    label: lib.license,
                                    tone: StatusTone.muted,
                                    compact: true,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 4. 版权声明
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  spacing: 4,
                  children: [
                    Text(
                      tr("版权声明"),
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.caption1
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    Text(
                      'Copyright © 2026 MyWRT Contributors (@liuayueeryuan0313)',
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    Text(
                      tr("本软件按“现状”提供，仅用于合法的局域网及自有 OpenWrt 路由器管理；所引用的第三方开源库版权与许可协议均归各自原作者所有。"),
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(
                            color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                            height: 1.45,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AppLaunchLogsSheet extends StatefulWidget {
  const _AppLaunchLogsSheet({
    required this.store,
    required this.onExport,
  });

  final RouterStore store;
  final Future<void> Function() onExport;

  @override
  State<_AppLaunchLogsSheet> createState() => _AppLaunchLogsSheetState();
}

class _AppLaunchLogsSheetState extends State<_AppLaunchLogsSheet> {
  int _selectedIdx = 0;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: AppLogger.instance.revision,
      builder: (context, _) {
        // Show newest launch first for easy inspection.
        final sessions = AppLogger.instance.sessions.reversed.toList();
        if (_selectedIdx >= sessions.length) {
          _selectedIdx = 0;
        }
        final active = sessions.isNotEmpty ? sessions[_selectedIdx] : null;
        return FlClashSheetScaffold(
          title: tr("应用启动日志（最近 {0} 次）", [AppLogger.maxSessions]),
          pillActions: [
            ui.IconButton(
              tooltip: tr("复制全部日志"),
              onPressed: () => copyWithToast(
                context,
                tr("启动日志"),
                AppLogger.instance.buildExportText(),
              ),
              icon: const ui.GlyphIcon(ui.Glyphs.copy, size: 18),
            ),
            ui.IconButton(
              tooltip: tr("导出日志文件"),
              onPressed: () => unawaited(widget.onExport()),
              icon: const ui.GlyphIcon(AppIcons.download, size: 18),
            ),
          ],
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ui.FilledButton(
                    onPressed: () => unawaited(widget.onExport()),
                    child: Text(tr("导出 .log 文件")),
                  ),
                ),
                ui.TonalButton(
                  label: tr("清空日志"),
                  onPressed: () async {
                    final ok = await showConfirmDialog(
                      context,
                      title: tr("清空运行日志"),
                      message: tr("确定清空已保留的历史启动日志？"),
                      confirmLabel: tr("清空"),
                      destructive: true,
                    );
                    if (ok) {
                      await AppLogger.instance.clearAll();
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (sessions.isEmpty)
              DashboardBlock(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    tr("暂无日志记录"),
                    style: ui.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < sessions.length; i++)
                    ui.Chip(
                      label: i == 0
                          ? tr("本次启动 ({0})", [sessions[i].entries.length])
                          : tr("前第 {0} 次 ({1})", [i, sessions[i].entries.length]),
                      selected: _selectedIdx == i,
                      onPressed: () => setState(() => _selectedIdx = i),
                    ),
                ],
              ),
              if (active != null) ...[
                const SizedBox(height: 10),
                Text(
                  tr("启动时间：{0} · {1} ({2})", [active.startedAt, active.appVersion, active.platform]),
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                DashboardCard(
                  radius: 18,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 5,
                    children: [
                      for (final line in active.entries.reversed)
                        Text(
                          line,
                          style: ui.AppTextStyle.caption2
                              .of(context)
                              .copyWith(
                                fontFamily: 'monospace',
                                color: line.contains('[ERROR]')
                                    ? cs.destructive
                                    : (line.contains('[WARN]')
                                          ? cs.warning
                                          : cs.onSurfaceVariant),
                              ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _SettingsNavRow extends StatelessWidget {
  const _SettingsNavRow({
    required this.glyph,
    required this.title,
    this.subtitle = '',
    this.trailingText = '',
    required this.onTap,
  });

  final ui.Glyph glyph;
  final String title;
  final String subtitle;
  final String trailingText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressSurface(
      fill: const Color(0x00000000),
      shape: ui.AppShape.all(20),
      onPressed: onTap,
      child: ui.ListRow(
        leading: Container(
          width: 34,
          height: 34,
          decoration: ShapeDecoration(
            color: ui.SurfaceLevel.block.colorOf(cs),
            shape: ui.AppShape.all(11),
          ),
          alignment: Alignment.center,
          child: ui.GlyphIcon(glyph, size: 18, color: cs.primary),
        ),
        title: Text(title),
        subtitle: subtitle.isNotEmpty ? Text(subtitle) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (trailingText.isNotEmpty)
              Flexible(
                child: Text(
                  trailingText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ui.GlyphIcon(
              ui.Glyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _SeedSwatch extends StatelessWidget {
  const _SeedSwatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressRegion(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: ShapeDecoration(
              color: color,
              shape: ui.AppShape.all(13).copyWith(
                side: selected
                    ? BorderSide(color: cs.onSurface, width: 2.2)
                    : BorderSide.none,
              ),
            ),
            alignment: Alignment.center,
            child: selected
                ? const ui.GlyphIcon(
                    ui.Glyphs.check,
                    size: 16,
                    color: Color(0xFFFFFFFF),
                  )
                : null,
          ),
          Text(
            label,
            style: ui.AppTextStyle.caption2
                .of(context, emphasized: selected)
                .copyWith(
                  color: selected ? cs.onSurface : cs.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Services Secondary Page (uses Prism UI SliverCollapsibleGroups + PopupMenu)
// ============================================================================

class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  String _query = '';
  String? _busyService;

  static const _coreNames = {
    'openclash',
    'homeproxy',
    'mihomo',
    'sing-box',
    'maofan-collector',
    'miniupnpd',
    'dnsmasq',
    'firewall',
    'network',
    'dropbear',
    'uhttpd',
    'adguardhome',
    'mosdns',
    'tailscale',
    'zerotier',
  };

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (mounted && widget.store.services.isEmpty) {
        unawaited(widget.store.refreshSystem(showIndicator: true));
      }
    });
  }

  Future<void> _control(RouterService svc, String action) async {
    setState(() => _busyService = svc.name);
    final res = await widget.store.controlService(svc.name, action);
    if (mounted) {
      setState(() => _busyService = null);
      showActionToast(context, res);
    }
  }

  String _statusFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("系统服务")),
        loading: store.busyNotifier,
        pillActions: [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () =>
                unawaited(store.refreshSystem(showIndicator: true)),
          ),
        ],
        menuItemsBuilder: () => [
          ui.PopupMenuItem(
            label: tr("状态筛选"),
            glyph: AppIcons.filter,
            subItems: [
              for (final f in [
                ('all', tr("全部服务")),
                ('running', tr("仅运行中")),
                ('stopped', tr("仅已停止")),
              ])
                ui.PopupMenuItem(
                  label: f.$2,
                  checked: _statusFilter == f.$1,
                  onPressed: () => setState(() => _statusFilter = f.$1),
                ),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: store.systemRevision,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          if (store.loadingSystem && store.services.isEmpty) {
            return Padding(
              padding: EdgeInsets.only(top: topPad),
              child: const DashboardSkeletonList(),
            );
          }
          final q = _query.trim().toLowerCase();
          final all = store.services.where((s) {
            if (_statusFilter == 'running' && !s.running) return false;
            if (_statusFilter == 'stopped' && s.running) return false;
            return q.isEmpty || s.name.toLowerCase().contains(q);
          }).toList();
          final core = all.where((s) => _coreNames.contains(s.name)).toList();
          final running = all
              .where((s) => !_coreNames.contains(s.name) && s.running)
              .toList();
          final stopped = all
              .where((s) => !_coreNames.contains(s.name) && !s.running)
              .toList();

          final buckets = <(String key, String label, List<RouterService> list)>[
            if (core.isNotEmpty) ('core', tr("核心服务"), core),
            if (running.isNotEmpty) ('running', tr("运行中"), running),
            if (stopped.isNotEmpty) ('stopped', tr("已停止"), stopped),
          ];

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 4),
                sliver: SliverToBoxAdapter(
                  child: DashboardCard(
                    padding: const EdgeInsets.all(10),
                    radius: 22,
                    child: ui.SearchField(
                      hintText: tr("搜索服务"),
                      fill: ui.SurfaceLevel.block.colorOf(cs),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                ),
              ),
              if (buckets.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.all(20),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: Text(
                        tr("暂无匹配服务"),
                        style: ui.AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                  sliver: ui.SliverCollapsibleGroups(
                    initiallyExpanded: true,
                    estimatedItemExtent: 64,
                    groups: [
                      for (final b in buckets)
                        ui.CollapsibleGroup(
                          key: b.$1,
                          label: b.$2,
                          itemCount: b.$3.length,
                        ),
                    ],
                    itemBuilder: (context, groupIdx, itemIdx) {
                      final svc = buckets[groupIdx].$3[itemIdx];
                      final busy = _busyService == svc.name;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: DashboardCard(
                          radius: 20,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: svc.running
                                      ? cs.success
                                      : cs.outlineVariant,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      svc.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.subheadline.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                    Text(
                                      '${svc.running ? tr("运行中") : tr("已停止")} · ${svc.enabled ? tr("自启") : tr("手动")}',
                                      style: ui.AppTextStyle.caption2
                                          .of(context)
                                          .copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              if (busy)
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: ui.ActivityIndicator(size: 18),
                                )
                              else
                                ui.PopupAnchor(
                                  targetBuilder: (open) => ui.TonalButton(
                                    label: svc.running ? tr("管理") : tr("启动"),
                                    size: ui.TonalButtonSize.compact,
                                    onPressed: open,
                                  ),
                                  popupBuilder: (_) => ui.PopupMenu(
                                    items: [
                                      ui.PopupMenuItem(
                                        label: svc.running ? tr("重启") : tr("启动"),
                                        glyph: svc.running
                                            ? AppIcons.refresh
                                            : AppIcons.play,
                                        onPressed: () => _control(
                                          svc,
                                          svc.running ? 'restart' : 'start',
                                        ),
                                      ),
                                      if (svc.running)
                                        ui.PopupMenuItem(
                                          label: tr("停止"),
                                          glyph: AppIcons.power,
                                          danger: true,
                                          onPressed: () =>
                                              _control(svc, 'stop'),
                                        ),
                                      ui.PopupMenuItem(
                                        label: svc.enabled ? tr("关闭自启") : tr("开启自启"),
                                        glyph: AppIcons.bolt,
                                        onPressed: () => _control(
                                          svc,
                                          svc.enabled ? 'disable' : 'enable',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// System Log Secondary Page (lazy SliverPrismList)
// ============================================================================

class SyslogPage extends StatefulWidget {
  const SyslogPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<SyslogPage> createState() => _SyslogPageState();
}

class _SyslogPageState extends State<SyslogPage> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (mounted && widget.store.syslog.isEmpty) {
        unawaited(widget.store.refreshSystem(showIndicator: true));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("系统日志")),
        loading: store.busyNotifier,
        pillActions: [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () =>
                unawaited(store.refreshSystem(showIndicator: true)),
          ),
        ],
        menuItemsBuilder: () => [
          ui.PopupMenuItem(
            label: tr("复制全部日志"),
            glyph: ui.Glyphs.copy,
            onPressed: () {
              final allText = store.syslog.map((e) => e.text).join('\n');
              unawaited(copyWithToast(context, tr("系统日志"), allText));
            },
          ),
          ui.PopupMenuItem(
            label: tr("刷新日志"),
            glyph: AppIcons.refresh,
            onPressed: () =>
                unawaited(store.refreshSystem(showIndicator: true)),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: store.systemRevision,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          final q = _query.trim().toLowerCase();
          final items = q.isEmpty
              ? store.syslog
              : store.syslog
                    .where((l) => l.text.toLowerCase().contains(q))
                    .toList();

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 10),
                sliver: SliverToBoxAdapter(
                  child: DashboardCard(
                    padding: const EdgeInsets.all(10),
                    radius: 22,
                    child: ui.SearchField(
                      hintText: tr("过滤关键词"),
                      fill: ui.SurfaceLevel.block.colorOf(cs),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                ),
              ),
              if (items.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.all(24),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: Text(
                        store.loadingSystem ? tr("读取中…") : tr("暂无日志"),
                        style: ui.AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                  sliver: ui.SliverPrismList(
                    itemCount: items.length,
                    gap: 8,
                    estimatedItemExtent: 64,
                    addAutomaticKeepAlives: false,
                    itemBuilder: (context, index) {
                      final entry = items[index];
                      return DashboardCard(
                        radius: 18,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        onPressed: () =>
                            copyWithToast(context, tr("日志"), entry.text),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 3,
                          children: [
                            if (entry.timestamp != null ||
                                entry.priority != null)
                              Text(
                                [
                                  if (entry.timestamp != null)
                                    FormatUtils.formatClockTime(
                                      entry.timestamp,
                                    ),
                                  if (entry.facility != null) entry.facility!,
                                  if (entry.priority != null) entry.priority!,
                                ].join(' · '),
                                style: ui.AppTextStyle.caption2
                                    .of(context)
                                    .toTabular
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            Text(
                              entry.text,
                              style: ui.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(fontFamily: 'monospace'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ============================================================================
// MaoFan Panel Config Sheet (FormSheet)
// ============================================================================

/// Full-size secondary screen for MaoFan collector configuration (`配置 -> MaoFan 面板配置`).
class MaofanSettingsPage extends StatefulWidget {
  const MaofanSettingsPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<MaofanSettingsPage> createState() => _MaofanSettingsPageState();
}

class _MaofanSettingsPageState extends State<MaofanSettingsPage> {
  late final TextEditingController _wanCtrl;
  late final TextEditingController _brandCtrl;
  late String _navLayout;
  late String _tempLayout;
  late String _wallpaperMode;
  late bool _updateCheck;
  String _wifiQuery = 'auto';
  String _initialWifiQuery = 'auto';
  bool _saving = false;

  // MaoFan 1.2.0 online updater & 1.3.0 config backup state
  bool _useMirror = true;
  bool _checkingUpdate = false;
  bool _startingUpgrade = false;
  bool _sshUpgrading = false;
  bool _upgradeUnsupported = false;
  bool _showUpgradeLog = false;
  bool _backupBusy = false;
  String? _updateCheckMsg;
  MaofanUpgradeStatus? _upgradeStatus;
  Timer? _upgradePollTimer;
  int _pollTransientErrors = 0;

  @override
  void initState() {
    super.initState();
    final s = widget.store.snapshot?.settings ?? const MaofanSettings();
    _wanCtrl = TextEditingController(text: s.wan);
    _brandCtrl = TextEditingController(text: s.brandTitle);
    _navLayout = s.navLayout;
    _tempLayout = s.tempLayout;
    _wallpaperMode = s.wallpaperMode;
    _updateCheck = s.updateCheck;
    unawaited(_probeInitialUpgradeState());
  }

  @override
  void dispose() {
    _upgradePollTimer?.cancel();
    _upgradePollTimer = null;
    _wanCtrl.dispose();
    _brandCtrl.dispose();
    super.dispose();
  }

  Future<void> _probeInitialUpgradeState() async {
    final targetGen = widget.store.sessionGen;
    unawaited(() async {
      final wq = await widget.store.fetchMaofanWifiQuery();
      if (!mounted || widget.store.sessionGen != targetGen) return;
      setState(() {
        _wifiQuery = wq;
        _initialWifiQuery = wq;
      });
    }());
    try {
      final st = await widget.store.fetchMaofanUpgradeStatus();
      if (!mounted || widget.store.sessionGen != targetGen) return;
      if (st.unsupported) {
        setState(() => _upgradeUnsupported = true);
      } else if (st.isRunning) {
        // Match MaoFan v1.2.0 Web behavior: only auto-restore active in-flight
        // upgrades so stale completed/errored states from earlier days don't linger.
        setState(() {
          _upgradeStatus = st;
          _upgradeUnsupported = false;
        });
        _scheduleUpgradePoll(const Duration(milliseconds: 1000));
      }
    } catch (_) {}
    if (!mounted || widget.store.sessionGen != targetGen) return;
    if (!widget.store.client.isMocked &&
        widget.store.maofanLatestRelease == null) {
      unawaited(_checkUpdate(silent: true));
    }
  }

  Future<void> _checkUpdate({bool silent = false}) async {
    if (_checkingUpdate) return;
    final targetGen = widget.store.sessionGen;
    setState(() {
      _checkingUpdate = true;
      if (!silent) _updateCheckMsg = null;
    });
    final res = await widget.store.checkMaofanUpdate();
    if (!mounted || widget.store.sessionGen != targetGen) return;
    setState(() {
      _checkingUpdate = false;
      _updateCheckMsg = res.message;
    });
    if (!silent) {
      showToast(
        context,
        res.message,
        level: res.ok
            ? (res.hasUpdate ? ui.BannerLevel.info : ui.BannerLevel.success)
            : ui.BannerLevel.error,
      );
    }
  }

  void _scheduleUpgradePoll(Duration delay) {
    _upgradePollTimer?.cancel();
    if (!mounted) return;
    final targetGen = widget.store.sessionGen;
    _upgradePollTimer = Timer(delay, () {
      if (!mounted || widget.store.sessionGen != targetGen) return;
      unawaited(_pollUpgradeStatus(targetGen));
    });
  }

  Future<void> _pollUpgradeStatus(int targetGen) async {
    try {
      final st = await widget.store.fetchMaofanUpgradeStatus();
      if (!mounted || widget.store.sessionGen != targetGen) return;
      _pollTransientErrors = 0;
      setState(() {
        _upgradeStatus = st;
        if (st.unsupported) _upgradeUnsupported = true;
      });
      if (st.isRunning) {
        _scheduleUpgradePoll(const Duration(milliseconds: 1000));
        return;
      }
      _upgradePollTimer?.cancel();
      _upgradePollTimer = null;
      if (st.isDone) {
        unawaited(widget.store.refreshSnapshot(includeHistory: false));
        if (st.version.isNotEmpty) {
          widget.store.maofanInstalledVersion = st.version;
        }
        showToast(
          context,
          st.version.isNotEmpty
              ? tr("MaoFan 已成功升级至 v{0}", [st.version])
              : tr("MaoFan 在线升级已完成"),
          level: ui.BannerLevel.success,
        );
      } else if (st.isError) {
        showToast(
          context,
          st.message.isNotEmpty ? st.message : tr("MaoFan 在线升级失败"),
          level: ui.BannerLevel.error,
        );
      }
    } catch (_) {
      if (!mounted || widget.store.sessionGen != targetGen) return;
      _pollTransientErrors++;
      if (_pollTransientErrors <= 8) {
        setState(() {
          final prev = _upgradeStatus;
          _upgradeStatus = MaofanUpgradeStatus(
            ok: true,
            state: 'running',
            step: prev?.step ?? 4,
            total: prev?.total ?? 5,
            percent: prev?.percent ?? 85,
            version: prev?.version ?? '',
            message: tr("路由器正在重载 rpcd 服务，等待恢复连接（{0}/8）…", [_pollTransientErrors]),
            log: prev?.log ?? '',
          );
        });
        _scheduleUpgradePoll(const Duration(milliseconds: 1500));
      } else {
        setState(() {
          final prev = _upgradeStatus;
          _upgradeStatus = MaofanUpgradeStatus(
            ok: false,
            state: 'error',
            step: prev?.step ?? 0,
            total: prev?.total ?? 5,
            percent: prev?.percent ?? 0,
            version: prev?.version ?? '',
            message: tr("轮询升级状态超时，请刷新确认路由器状态"),
            log: prev?.log ?? '',
          );
        });
      }
    }
  }

  Future<void> _startOnlineUpgrade() async {
    dismissKeyboardFocus();
    final release = widget.store.maofanLatestRelease;
    final targetVer = release?.version ?? '';
    final ok = await showConfirmDialog(
      context,
      title: tr("在线升级 MaoFan"),
      message: targetVer.isNotEmpty
          ? tr("即将在线升级路由器上的 MaoFan 至 v{0}（{1}）。\n升级末尾将自动重启 maofan-collector 并重载 rpcd 服务，耗时约 15–40 秒。", [targetVer, _useMirror ? tr("使用国内加速镜像") : tr("直连 GitHub")])
          : tr("即将在线升级路由器上的 MaoFan 插件（{0}）。\n升级末尾将自动重载服务，期间连接可能短暂中断。", [_useMirror ? tr("使用国内加速镜像") : tr("直连 GitHub")]),
      confirmLabel: tr("开始升级"),
    );
    if (!ok || !mounted) return;
    final targetGen = widget.store.sessionGen;
    setState(() {
      _startingUpgrade = true;
      _pollTransientErrors = 0;
    });
    try {
      final res = await widget.store.startMaofanUpgrade(
        useMirror: _useMirror,
        target: targetVer,
      );
      if (!mounted || widget.store.sessionGen != targetGen) return;
      if (res.unsupported) {
        setState(() {
          _upgradeUnsupported = true;
          _startingUpgrade = false;
        });
        showToast(context, res.message, level: ui.BannerLevel.warning);
        return;
      }
      if (!res.ok) {
        setState(() => _startingUpgrade = false);
        showToast(context, res.message, level: ui.BannerLevel.error);
        return;
      }
      setState(() {
        _startingUpgrade = false;
        _showUpgradeLog = true;
        _upgradeStatus = MaofanUpgradeStatus(
          ok: true,
          state: 'running',
          step: 1,
          total: 5,
          percent: 10,
          version: targetVer,
          message: res.message,
        );
      });
      _scheduleUpgradePoll(const Duration(milliseconds: 900));
    } catch (e) {
      if (mounted) {
        setState(() => _startingUpgrade = false);
        showToast(context, tr("启动升级失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _runSshFallbackUpgrade() async {
    dismissKeyboardFocus();
    final release = widget.store.maofanLatestRelease;
    final ok = await showConfirmDialog(
      context,
      title: tr("通过 SSH 一键升级 MaoFan"),
      message:
          tr("当前路由器尚未包含 MaoFan 1.2.0 在线升级接口，将通过 SSH 执行官方安装脚本（{0}）升级至最新版本。", [_useMirror ? tr("国内镜像") : tr("GitHub 源")]),
      confirmLabel: tr("执行 SSH 升级"),
    );
    if (!ok || !mounted) return;
    final targetGen = widget.store.sessionGen;
    setState(() => _sshUpgrading = true);
    try {
      final res = await widget.store.runMaofanSshUpgrade(
        useMirror: _useMirror,
        installCmd: _useMirror ? release?.installCmd : null,
      );
      if (!mounted || widget.store.sessionGen != targetGen) return;
      setState(() {
        _sshUpgrading = false;
        if (res.ok) _upgradeUnsupported = false;
      });
      showActionToast(context, res);
      if (res.ok) {
        unawaited(_checkUpdate(silent: true));
      }
    } finally {
      if (mounted) setState(() => _sshUpgrading = false);
    }
  }

  String _formatTailLog(String raw) {
    final lines = raw.split('\n');
    if (lines.length <= 40) return raw.trim();
    return lines.sublist(lines.length - 40).join('\n').trim();
  }

  Future<void> _exportMaofanBackup() async {
    if (_backupBusy) return;
    dismissKeyboardFocus();
    setState(() => _backupBusy = true);
    File? tmp;
    try {
      final res = await widget.store.exportMaofanConfig();
      if (!mounted) return;
      if (!res.ok || res.jsonText == null) {
        showToast(context, res.message, level: ui.BannerLevel.error);
        return;
      }
      if (!widget.store.prefs.isNativeAvailable) {
        await copyWithToast(context, tr("MaoFan 配置备份 JSON"), res.jsonText!);
        return;
      }
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      final fileName = 'maofan-backup-$stamp.json';
      tmp = File('${Directory.systemTemp.path}/$fileName');
      await tmp.writeAsString(res.jsonText!);
      final saved = await widget.store.prefs.saveFile(
        srcPath: tmp.path,
        fileName: fileName,
        mimeType: 'application/json',
      );
      if (!mounted) return;
      if (saved) {
        showToast(context, tr("已保存 {0}", [fileName]), level: ui.BannerLevel.success);
      } else {
        await copyWithToast(context, tr("MaoFan 配置备份 JSON"), res.jsonText!);
      }
    } finally {
      try {
        if (tmp != null && await tmp.exists()) await tmp.delete();
      } catch (_) {}
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importMaofanBackup() async {
    if (_backupBusy) return;
    dismissKeyboardFocus();
    String? jsonText;
    if (widget.store.prefs.isNativeAvailable) {
      final picked = await widget.store.prefs.pickFile(
        mimeType: 'application/json',
      );
      if (picked != null && picked.path.isNotEmpty) {
        try {
          jsonText = await File(picked.path).readAsString();
        } catch (e) {
          if (mounted) {
            showToast(context, tr("读取备份文件失败：{0}", [e]), level: ui.BannerLevel.error);
          }
          return;
        }
      }
    }
    if (!mounted) return;
    if (jsonText == null) {
      final ctrl = TextEditingController();
      final pasted = await ui.showFloatingDialog<bool>(
        context: context,
        child: ui.AlertDialog(
          title: tr("粘贴备份 JSON"),
          hasFields: true,
          actions: [
            ui.TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr("取消")),
            ),
            ui.TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr("下一步")),
            ),
          ],
          child: ui.TextField(
            controller: ctrl,
            maxLines: 6,
            decoration: const ui.InputDecoration(
              hintText: '{"schema":"maofan-backup-v1",...}',
            ),
          ),
        ),
      );
      jsonText = pasted == true ? ctrl.text.trim() : null;
      ctrl.dispose();
    }
    if (!mounted || jsonText == null || jsonText.isEmpty) return;

    final confirmed = await showConfirmDialog(
      context,
      title: tr("确认恢复 MaoFan 配置"),
      message: tr("将覆盖面板配置并合并/更新备份中的自定义设备名称、图标与接入方式，确定继续吗？"),
      confirmLabel: tr("确认恢复"),
    );
    if (!confirmed || !mounted) return;

    setState(() => _backupBusy = true);
    try {
      final res = await widget.store.importMaofanConfig(jsonText);
      if (!mounted) return;
      showActionToast(context, res);
      if (res.ok) {
        final next = widget.store.snapshot?.settings;
        if (next != null) {
          setState(() {
            _wanCtrl.text = next.wan;
            _brandCtrl.text = next.brandTitle;
            _navLayout = next.navLayout;
            _tempLayout = next.tempLayout;
            _wallpaperMode = next.wallpaperMode;
            _updateCheck = next.updateCheck;
          });
        }
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    setState(() => _saving = true);
    final res = await widget.store.saveMaofanSettings(
      wan: _wanCtrl.text.trim().isEmpty ? 'auto' : _wanCtrl.text.trim(),
      navLayout: _navLayout,
      tempLayout: _tempLayout,
      brandTitle: _brandCtrl.text.trim(),
      wallpaperMode: _wallpaperMode,
      updateCheck: _updateCheck,
    );
    ActionResult finalRes = res;
    if (res.ok && _wifiQuery != _initialWifiQuery) {
      final wqRes = await widget.store.saveMaofanWifiQuery(_wifiQuery);
      if (wqRes.ok) {
        _initialWifiQuery = _wifiQuery;
      } else {
        finalRes = (
          ok: false,
          message: tr("基础配置已保存，但无线查询方式保存失败：{0}", [wqRes.message]),
        );
      }
    }
    if (mounted) {
      setState(() => _saving = false);
      showActionToast(context, finalRes);
      if (finalRes.ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = widget.store.snapshot?.settings ?? const MaofanSettings();
    final snapUpdate = widget.store.snapshot?.update ?? const MaofanUpdateInfo();
    final installedVer = widget.store.maofanInstalledVersion.isNotEmpty
        ? widget.store.maofanInstalledVersion
        : snapUpdate.version;
    final release = widget.store.maofanLatestRelease;
    final hasNewer =
        release != null &&
        release.version.isNotEmpty &&
        (installedVer.isEmpty ||
            RouterStore.compareSemver(release.version, installedVer) > 0);
    final upg = _upgradeStatus;
    final isUpgrading = _startingUpgrade || (upg?.isRunning ?? false);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final topPad = MediaQuery.paddingOf(context).top + ui.pageToolbarHeight + 8;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("MaoFan 面板配置")),
        accentAction: GlassCircleButton(
          tooltip: tr("保存"),
          isSelected: true,
          onPressed: _saving ? null : _save,
          icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        ),
      ),
      body: ui.FilledInputTheme(
        borderRadius: ui.AppRadius.all(14),
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, topPad + 4, 16, bottomPad + 28),
          children: [
            SheetFieldLabel(tr("监控 WAN 接口")),
            ui.TextField(controller: _wanCtrl),
            if (s.interfaces.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ui.Chip(
                    label: 'auto',
                    selected: _wanCtrl.text.trim() == 'auto',
                    onPressed: () => setState(() => _wanCtrl.text = 'auto'),
                  ),
                  for (final iface in s.interfaces)
                    ui.Chip(
                      label: iface.name,
                      selected: _wanCtrl.text
                          .split(',')
                          .map((e) => e.trim())
                          .contains(iface.name),
                      onPressed: () =>
                          setState(() => _wanCtrl.text = iface.name),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            SheetFieldLabel(tr("自定义标题")),
            ui.TextField(
              controller: _brandCtrl,
              decoration: ui.InputDecoration(hintText: tr("默认")),
            ),
            const SizedBox(height: 14),
            SheetFieldLabel(tr("Web 导航布局")),
            ui.SegmentedControl<String>(
              value: _navLayout,
              segments: [('side', tr("侧边栏")), ('top', tr("顶部栏"))],
              onChanged: (v) => setState(() => _navLayout = v),
            ),
            const SizedBox(height: 14),
            SheetFieldLabel(tr("温度布局")),
            ui.SegmentedControl<String>(
              value: _tempLayout,
              segments: [('grid', tr("网格")), ('stack', tr("堆叠"))],
              onChanged: (v) => setState(() => _tempLayout = v),
            ),
            const SizedBox(height: 14),
            SheetFieldLabel(tr("Web 登录壁纸")),
            ui.SegmentedControl<String>(
              value: const {'bing', 'local', 'gradient'}.contains(_wallpaperMode)
                  ? _wallpaperMode
                  : 'bing',
              segments: [
                ('bing', tr("必应 4K")),
                ('local', tr("本地目录")),
                ('gradient', tr("纯渐变")),
              ],
              onChanged: (v) => setState(() => _wallpaperMode = v),
            ),
            const SizedBox(height: 14),
            SheetFieldLabel(tr("无线状态查询方式 (Wi-Fi 7 兼容)")),
            ui.SegmentedControl<String>(
              value: _wifiQuery,
              segments: [
                ('auto', tr("自动识别")),
                ('ubus', 'uBus'),
                ('cli', 'iwinfo CLI'),
                ('mtwifi', 'MTWiFi'),
              ],
              onChanged: (v) => setState(() => _wifiQuery = v),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4, right: 4),
              child: Text(
                _wifiQuery == 'mtwifi'
                    ? tr("适用于联发科闭源无线驱动，需路由器上的 maofan-data 支持 MTWiFi。")
                    : tr("高通 Wi-Fi 7 MLO 机型建议使用自动识别或 CLI，可避免 rpcd 异常掉线"),
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 14),
            SheetSectionCard(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr("自动检查更新"),
                          style: ui.AppTextStyle.subheadline.of(context),
                        ),
                      ),
                      ui.Switch(
                        value: _updateCheck,
                        onChanged: (v) => setState(() => _updateCheck = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // ---- MaoFan 1.2.0 Online Update Section ----
            SheetSectionCard(
              title: tr("MaoFan 在线更新"),
              children: [
                const SizedBox(height: 6),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusPill(
                            label: installedVer.isNotEmpty
                                ? tr("当前 v{0}", [installedVer])
                                : tr("当前版本未知"),
                            tone: StatusTone.muted,
                            compact: true,
                          ),
                          if (release != null && release.version.isNotEmpty)
                            StatusPill(
                              label: hasNewer
                                  ? tr("可更新 v{0}", [release.version])
                                  : tr("已是最新 v{0}", [release.version]),
                              tone: hasNewer
                                  ? StatusTone.warning
                                  : StatusTone.success,
                              compact: true,
                              showDot: hasNewer,
                            ),
                        ],
                      ),
                    ),
                    ui.TonalButton(
                      label: _checkingUpdate ? tr("检查中…") : tr("检查更新"),
                      glyph: AppIcons.refresh,
                      size: ui.TonalButtonSize.compact,
                      onPressed: (_checkingUpdate || isUpgrading)
                          ? null
                          : () => _checkUpdate(),
                    ),
                  ],
                ),
                if (_updateCheckMsg != null && release == null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _updateCheckMsg!,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
                if (release != null &&
                    (release.notes.isNotEmpty || release.date.isNotEmpty)) ...[
                  const SizedBox(height: 10),
                  DashboardBlock(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              tr("v{0} 更新内容", [release.version]),
                              style: ui.AppTextStyle.caption1.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            if (release.date.isNotEmpty)
                              Text(
                                release.date,
                                style: ui.AppTextStyle.caption2
                                    .of(context)
                                    .toTabular
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                          ],
                        ),
                        for (final note in release.notes)
                          Text(
                            '• $note',
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                const ui.Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              tr("使用国内加速镜像"),
                              style: ui.AppTextStyle.subheadline.of(context),
                            ),
                            Text(
                              tr("开启后优先通过 ghfast.top / gh-proxy.com 镜像下载，失败自动回退直连"),
                              style: ui.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      ui.Switch(
                        value: _useMirror,
                        onChanged: isUpgrading
                            ? null
                            : (v) => setState(() => _useMirror = v),
                      ),
                    ],
                  ),
                ),
                if (upg != null &&
                    !upg.unsupported &&
                    (upg.isRunning || upg.isDone || upg.isError)) ...[
                  const SizedBox(height: 4),
                  DashboardBlock(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            StatusPill(
                              label: upg.isRunning
                                  ? tr("升级中")
                                  : (upg.isDone ? tr("升级完成") : tr("升级异常")),
                              tone: upg.isRunning
                                  ? StatusTone.info
                                  : (upg.isDone
                                        ? StatusTone.success
                                        : StatusTone.error),
                              compact: true,
                              showDot: upg.isRunning,
                            ),
                            Expanded(
                              child: Text(
                                upg.total > 0
                                    ? tr("步骤 {0}/{1} · {2}%", [upg.step, upg.total, upg.percent])
                                    : '${upg.percent}%',
                                textAlign: TextAlign.end,
                                style: ui.AppTextStyle.caption1
                                    .of(context, emphasized: true)
                                    .toTabular
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: Container(
                            height: 6,
                            color: cs.surfaceContainerHighest,
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (upg.percent / 100.0).clamp(
                                0.04,
                                1.0,
                              ),
                              child: Container(
                                color: upg.isError
                                    ? cs.destructive
                                    : (upg.isDone ? cs.success : cs.primary),
                              ),
                            ),
                          ),
                        ),
                        if (upg.message.isNotEmpty)
                          Text(
                            upg.message,
                            style: ui.AppTextStyle.caption1.of(context),
                          ),
                        if (upg.log.trim().isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              ui.TextButton(
                                onPressed: () => setState(
                                  () => _showUpgradeLog = !_showUpgradeLog,
                                ),
                                child: Text(
                                  _showUpgradeLog ? tr("收起实时日志") : tr("展开实时日志"),
                                ),
                              ),
                              ui.TextButton(
                                onPressed: () => copyWithToast(
                                  context,
                                  tr("MaoFan 升级日志"),
                                  upg.log,
                                ),
                                child: Text(tr("复制日志")),
                              ),
                            ],
                          ),
                          if (_showUpgradeLog)
                            Container(
                              constraints: const BoxConstraints(maxHeight: 180),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerHighest.withValues(
                                  alpha: 0.65,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: SingleChildScrollView(
                                reverse: true,
                                child: Text(
                                  _formatTailLog(upg.log),
                                  style: ui.AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(fontFamily: 'monospace'),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_upgradeUnsupported) ...[
                  DashboardBlock(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      tr("当前路由器 MaoFan 版本低于 1.2.0，尚未内置 uBus 在线升级接口。可使用 SSH 一键升级至 1.2.0+，之后即可直接在线更新。"),
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(height: 10),
                  BentoTwoColumn(
                    left: ui.FilledButton(
                      onPressed: _sshUpgrading ? null : _runSshFallbackUpgrade,
                      child: Text(_sshUpgrading ? tr("SSH 升级中…") : tr("SSH 一键升级")),
                    ),
                    right: ui.OutlinedButton(
                      onPressed: () {
                        final cmd =
                            (release?.installCmd.trim().isNotEmpty ?? false)
                            ? release!.installCmd.trim()
                            : (_useMirror
                                  ? MaofanReleaseInfo.defaultInstallCmd
                                  : MaofanReleaseInfo.directInstallCmd);
                        unawaited(copyWithToast(context, tr("安装命令"), cmd));
                      },
                      child: Text(tr("复制安装命令")),
                    ),
                  ),
                ] else
                  ui.FilledButton(
                    onPressed: isUpgrading ? null : _startOnlineUpgrade,
                    child: Text(
                      isUpgrading
                          ? tr("正在在线升级…")
                          : (hasNewer && release.version.isNotEmpty
                                ? tr("立即在线升级至 v{0}", [release.version])
                                : tr("立即在线升级 / 重新安装")),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            ),
            const SizedBox(height: 14),

            // ---- MaoFan 1.3.0 Config Backup & Restore ----
            SheetSectionCard(
              title: tr("配置备份与恢复 (v1.3.0+)"),
              children: [
                const SizedBox(height: 4),
                Text(
                  tr("导出或恢复 MaoFan 面板设置以及全部自定义设备名称、图标与接入方式（JSON 格式，便于刷机或换机迁移）。"),
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                BentoTwoColumn(
                  left: ui.TonalButton(
                    label: _backupBusy ? tr("处理中…") : tr("导出备份"),
                    glyph: AppIcons.download,
                    size: ui.TonalButtonSize.section,
                    onPressed: _backupBusy
                        ? null
                        : () => unawaited(_exportMaofanBackup()),
                  ),
                  right: ui.TonalButton(
                    label: _backupBusy ? tr("处理中…") : tr("恢复备份"),
                    glyph: AppIcons.backupCloud,
                    size: ui.TonalButtonSize.section,
                    onPressed: _backupBusy
                        ? null
                        : () => unawaited(_importMaofanBackup()),
                  ),
                ),
                const SizedBox(height: 6),
              ],
            ),

            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: ui.FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? tr("保存中…") : tr("保存")),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
