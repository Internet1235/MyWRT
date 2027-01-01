import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/app_logger.dart';
import '../data/plugin_runtime.dart';
import '../data/openclash_controller.dart' show OpenClashController;
import '../data/router_store.dart';
import 'plugin_runtime_page.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/perf_utils.dart';
import '../ui/proxy_components.dart';
import 'homeproxy/homeproxy_workspace.dart';
import 'network_share_page.dart';
import 'openclash/openclash_workspace.dart';
import 'passwall/passwall_workspace.dart';
import 'router_file_manager_page.dart';
import 'router_manager_sheet.dart';
import 'ssh_terminal_page.dart';
import 'uu_booster_page.dart';
import 'package:maofan_router/ui/language.dart';

export 'homeproxy/homeproxy_workspace.dart' show HomeProxyPage;
export 'openclash/openclash_workspace.dart' show OpenClashPage;
export 'passwall/passwall_workspace.dart' show PassWallPage;

void openVerifiedOpenClash(
  BuildContext context, RouterStore store, VoidCallback open,
) {
  final allowed = OpenClashController.canShowManagementShell(store);
  if (!context.mounted || store.isDisposed) return;
  if (allowed) {
    AppLogger.instance.event('openclash.entry.tap');
    open();
  } else {
    showToast(context, tr('无法确认 OpenClash 控制器归属'));
    unawaited(store.refreshApps());
  }
}

class AppsView extends StatefulWidget {
  const AppsView({
    super.key,
    required this.store,
    this.controller,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final RouterStore store;
  final ScrollController? controller;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<AppsView> createState() => _AppsViewState();
}

class _AppsViewState extends State<AppsView> {
  final Set<String> _busyApps = {};
  late TabVisibilityListenable _viewListenable;

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [
      widget.store.appsRevision,
      widget.store.profilesRevision,
    ],
    pageController: widget.pageController,
    activeTabListenable: widget.activeTabListenable,
    tabIndex: widget.tabIndex,
  );

  @override
  void initState() {
    super.initState();
    _viewListenable = _createListenable();
  }

  @override
  void didUpdateWidget(covariant AppsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.pageController != widget.pageController ||
        oldWidget.activeTabListenable != widget.activeTabListenable ||
        oldWidget.tabIndex != widget.tabIndex) {
      _viewListenable.dispose();
      _viewListenable = _createListenable();
    }
  }

  @override
  void dispose() {
    _viewListenable.dispose();
    super.dispose();
  }

  Future<void> _runAppAction(
    String key,
    Future<ActionResult> Function() task,
  ) async {
    AppLogger.instance.event('plugin.action', {
      'plugin': AppLogger.identifier(key), 'busy': _busyApps.contains(key),
    });
    await runKeyedRouterAction(
      context: context,
      busyKeys: _busyApps,
      key: key,
      task: () => AppLogger.instance.trace('plugin.runAction', task),
      onBusyChanged: () => setState(() {}),
    );
  }

  String _cleanVersion(String? raw) {
    if (raw == null || raw.trim().isEmpty) return tr("未知");
    return raw.trim().replaceFirst(RegExp(r'^v'), '');
  }

  Future<void> _openLuciAppWeb(InstalledRouterApp app) async {
    AppLogger.instance.event('plugin.openLuci', {'plugin': AppLogger.identifier(app.id)});
    if (widget.store.isDemoActive) {
      showToast(context, tr('测试模式下无法打开路由器网页'));
      return;
    }
    final path = app.luciPath;
    final base = widget.store.client.baseUrl.replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty || path == null || path.isEmpty) return;
    final url = '$base/cgi-bin/luci/$path';
    final opened = await widget.store.prefs.openUrl(url);
    if (!opened && mounted) {
      await copyWithToast(context, app.title, url);
    }
  }

  (ui.Glyph, Color) _categoryVisual(String category, ui.ColorScheme cs) {
    return switch (category) {
      'store' => (AppIcons.packageBox, const Color(0xFF0EA5E9)),
      'docker' => (AppIcons.docker, const Color(0xFF2563EB)),
      'proxy' => (AppIcons.shield, const Color(0xFF7C3AED)),
      'dns' => (AppIcons.globe, const Color(0xFF14B8A6)),
      'vpn' => (AppIcons.keyShield, const Color(0xFF6366F1)),
      'nas' => (AppIcons.nas, const Color(0xFF10B981)),
      'download' => (AppIcons.download, const Color(0xFFF59E0B)),
      _ => (AppIcons.apps, cs.primary),
    };
  }

  Widget _buildDiscoveredAppCard(
    BuildContext context,
    InstalledRouterApp app,
    ui.ColorScheme cs,
  ) {
    final (glyph, accent) = _categoryVisual(app.category, cs);
    final busyKey = 'app:${app.id}';
    final busy = widget.store.autoConnecting || _busyApps.contains(busyKey);
    final bg = accent.withValues(alpha: app.running || !app.hasService ? 0.16 : 0.09);

    return DashboardCard(
      padding: const EdgeInsets.all(18),
      onPressed: app.luciPath != null ? () => unawaited(_openLuciAppWeb(app)) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: ShapeDecoration(
                  color: bg,
                  shape: ui.AppShape.all(16),
                ),
                alignment: Alignment.center,
                child: ui.GlyphIcon(
                  glyph,
                  size: 24,
                  color: app.running || !app.hasService
                      ? accent
                      : cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          app.title,
                          style: ui.AppTextStyle.headline.of(context),
                        ),
                        if (app.hasService)
                          StatusPill(
                            label: app.running ? tr("运行中") : tr("已停止"),
                            tone: app.running
                                ? StatusTone.success
                                : StatusTone.muted,
                            showDot: true,
                          )
                        else
                          StatusPill(
                            label: tr("网页管理"),
                            tone: StatusTone.info,
                            compact: true,
                          ),
                      ],
                    ),
                    if (app.serviceName != null && app.serviceName != app.title)
                      Text(
                        app.serviceName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              if (app.hasService)
                ui.Switch(
                  value: app.running,
                  onChanged: busy
                      ? null
                      : (v) => _runAppAction(
                          busyKey,
                          () => widget.store.controlInstalledApp(
                            app.serviceName!,
                            v ? 'start' : 'stop',
                          ),
                        ),
                ),
            ],
          ),
          if ((app.hasService && app.running) || app.luciPath != null)
            Row(
              spacing: 8,
              children: [
                if (app.hasService && app.running)
                  Expanded(
                    child: ui.TonalButton(
                      label: busy ? tr("处理中") : tr("重启服务"),
                      glyph: AppIcons.refresh,
                      size: ui.TonalButtonSize.section,
                      onPressed: busy
                          ? null
                          : () => _runAppAction(
                              busyKey,
                              () => widget.store.controlInstalledApp(
                                app.serviceName!,
                                'restart',
                              ),
                            ),
                    ),
                  ),
                if (app.luciPath != null)
                  Expanded(
                    child: ui.TonalButton(
                      label: tr("打开网页"),
                      glyph: AppIcons.globe,
                      size: ui.TonalButtonSize.section,
                      onPressed: () => unawaited(_openLuciAppWeb(app)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        final cs = context.colorScheme;
        final topPad = MediaQuery.paddingOf(context).top;
        final oc = store.openClash;
        final pw = store.passWall;
        final hp = store.homeProxy;
        final ns = store.networkShare;
        final uu = store.uuBooster;
        final otherApps = store.installedApps.where((a) => !dedicatedIds.contains(a.id)).toList();

        return ListView(
          controller: widget.controller,
          padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 114),
          children: [
            // Top App Feature: Native SSH Command Line Terminal
            ui.OpenContainer<void>(
              transition: ui.OpenContainerTransition.zoom,
              closedShape: ui.AppShape.all(DashboardCorner.card),
              closedBuilder: (context, open) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: () => showTerminalEditor(context, store),
                child: DashboardCard(
                  padding: const EdgeInsets.all(18),
                  onPressed: open,
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: ShapeDecoration(
                          color: cs.primaryContainer,
                          shape: ui.AppShape.all(16),
                        ),
                        alignment: Alignment.center,
                        child: ui.GlyphIcon(
                          AppIcons.ssh,
                          size: 25,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              tr("SSH 命令行"),
                              style: ui.AppTextStyle.headline.of(context),
                            ),
                            Text(
                              tr("长按编辑连接"),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.caption1
                                  .of(context)
                                  .toTabular
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              openBuilder: (_, _) => SshTerminalPage(store: store),
            ),
            const SizedBox(height: 12),
            ui.OpenContainer<void>(
              transition: ui.OpenContainerTransition.zoom,
              closedShape: ui.AppShape.all(DashboardCorner.card),
              closedBuilder: (context, open) => DashboardCard(
                onPressed: open,
                child: Row(
                  spacing: 14,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: cs.primaryContainer,
                        shape: ui.AppShape.all(16),
                      ),
                      child: ui.GlyphIcon(
                        AppIcons.folderShare,
                        size: 25,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(tr("文件管理"), style: ui.AppTextStyle.headline.of(context)),
                          Text(
                            tr("查看、编辑和传输路由器文件"),
                            style: ui.AppTextStyle.caption1.of(context).copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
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
              openBuilder: (_, _) => RouterFileManagerPage(store: store),
            ),

            if (oc.installed) ...[
              const SizedBox(height: 12),
              ServiceAppEntryCard(
                icon: const OpenClashBrandIcon(size: 36, radius: 11),
                title: 'OpenClash',
                running: oc.running,
                statusKnown: oc.statusKnown,
                busy: _busyApps.contains('openclash'),
                pills: [
                  StatusPill(
                    label: tr("内核 {0}", [_cleanVersion(oc.coreVersion)]),
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: tr("插件 {0}", [_cleanVersion(oc.pluginVersion)]),
                    tone: StatusTone.muted,
                    compact: true,
                  ),
                ],
                onToggle: (v) => _runAppAction(
                  'openclash',
                  () => store.controlOpenClash(v ? 'start' : 'stop'),
                ),
                onRestart: () => _runAppAction(
                  'openclash',
                  () => store.controlOpenClash('restart'),
                ),
                restartLabel: tr("重启核心"),
                openLabel: tr("控制面板"),
                onOpen: (open) => openVerifiedOpenClash(context, store, open),
                openBuilder: (_, _) => OpenClashPage(store: store, verifyAtEntry: true),
              ),
            ],
            for (final plugin in store.plugins) ...[
              const SizedBox(height: 12),
              PluginEntry(
                key: ValueKey(plugin.id),
                store: store,
                plugin: plugin,
                busy: store.autoConnecting || _busyApps.contains(plugin.id),
                control: (action) => _runAppAction(
                  plugin.id,
                  () => store.controlPlugin(plugin, action),
                ),
              ),
            ],
            if (pw.installed) ...[
              const SizedBox(height: 12),
              ServiceAppEntryCard(
                icon: const PassWallBrandIcon(size: 36, radius: 11),
                title: pw.displayName,
                running: pw.running,
                busy: _busyApps.contains('passwall'),
                pills: [
                  StatusPill(
                    label: tr("模式 {0}", [pw.modeLabel]),
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: pw.nodeCount > 0
                        ? tr("节点 {0}", [pw.nodeCount])
                        : tr("插件 {0}", [_cleanVersion(pw.version)]),
                    tone: StatusTone.muted,
                    compact: true,
                  ),
                ],
                onToggle: (v) => _runAppAction(
                  'passwall',
                  () => store.controlPassWall(v ? 'start' : 'stop'),
                ),
                onRestart: () => _runAppAction(
                  'passwall',
                  () => store.controlPassWall('restart'),
                ),
                restartLabel: tr("重启服务"),
                openLabel: tr("控制面板"),
                openBuilder: (_, _) => PassWallPage(store: store),
              ),
            ],
            if (hp.installed) ...[
              const SizedBox(height: 12),
              ServiceAppEntryCard(
                icon: const HomeProxyBrandIcon(size: 36, radius: 11),
                title: 'HomeProxy',
                running: hp.running,
                statusKnown: hp.statusKnown,
                busy: _busyApps.contains('homeproxy'),
                pills: [
                  StatusPill(
                    label: (hp.coreVersion ?? '').isNotEmpty
                        ? 'sing-box ${_cleanVersion(hp.coreVersion)}'
                        : tr("模式 {0}", [hp.routingModeLabel]),
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: hp.nodeCount > 0
                        ? tr("节点 {0}", [hp.nodeCount])
                        : tr("插件 {0}", [_cleanVersion(hp.version)]),
                    tone: StatusTone.muted,
                    compact: true,
                  ),
                ],
                onToggle: (v) => _runAppAction(
                  'homeproxy',
                  () => store.controlHomeProxy(v ? 'start' : 'stop'),
                ),
                onRestart: () => _runAppAction(
                  'homeproxy',
                  () => store.controlHomeProxy('restart'),
                ),
                restartLabel: tr("重启服务"),
                openLabel: tr("控制面板"),
                openBuilder: (_, _) => HomeProxyPage(store: store),
              ),
            ],
            if (ns.installed) ...[
              const SizedBox(height: 12),
              ServiceAppEntryCard(
                iconBackground: const Color(
                  0xFF10B981,
                ).withValues(alpha: ns.running ? 0.18 : 0.10),
                icon: ui.GlyphIcon(
                  AppIcons.folderShare,
                  size: 24,
                  color: ns.running
                      ? const Color(0xFF10B981)
                      : cs.onSurfaceVariant,
                ),
                title: tr("网络共享"),
                running: ns.running,
                busy: _busyApps.contains('share'),
                pills: [
                  StatusPill(
                    label: ns.backend.label,
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: tr("{0} 个目录", [ns.shares.length]),
                    tone: StatusTone.muted,
                    compact: true,
                  ),
                ],
                onToggle: (v) => _runAppAction(
                  'share',
                  () => store.controlNetworkShare(v ? 'start' : 'stop'),
                ),
                onRestart: () => _runAppAction(
                  'share',
                  () => store.controlNetworkShare('restart'),
                ),
                restartLabel: tr("重启共享"),
                openLabel: tr("管理共享"),
                showOpenWhenStopped: true,
                openBuilder: (_, _) => NetworkSharePage(store: store),
              ),
            ],
            if (uu.installed) ...[
              const SizedBox(height: 12),
              ServiceAppEntryCard(
                iconBackground: const Color(0xFF1565E8),
                icon: const Text('UU', style: TextStyle(color: Color(0xFFFFFFFF), fontWeight: FontWeight.w800)),
                title: tr("UU 游戏加速器"),
                running: uu.running,
                busy: store.autoConnecting || _busyApps.contains('uu'),
                pills: [
                  StatusPill(label: uu.configName, tone: StatusTone.info, compact: true),
                  if (uu.status['ready'] == true || uu.status['phase'] == 'starting')
                    StatusPill(label: uu.phase, tone: StatusTone.info, compact: true),
                ],
                onToggle: (v) => _runAppAction('uu', () => store.saveUuBooster({'enabled': v ? '1' : '0'})),
                onRestart: () => _runAppAction('uu', () => store.saveUuBooster({'enabled': '1'})),
                restartLabel: tr("重启加速器"),
                openLabel: tr("管理加速器"),
                showOpenWhenStopped: true,
                openBuilder: (_, _) => UuBoosterPage(store: store),
              ),
            ],
            if (otherApps.isNotEmpty) ...[
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: CardSectionTitle(
                  title: tr("其他已装应用"),
                  subtitle: tr("共 {0} 个", [otherApps.length]),
                ),
              ),
              for (final app in otherApps) ...[
                const SizedBox(height: 12),
                _buildDiscoveredAppCard(context, app, cs),
              ],
            ],
            if (!uu.installed &&
                !oc.installed &&
                !pw.installed &&
                !hp.installed &&
                !ns.installed &&
                store.plugins.isEmpty &&
                otherApps.isEmpty &&
                (store.loadingApps || !store.appsEverLoaded)) ...[
              const SizedBox(height: 44),
              const Center(child: ui.ActivityIndicator.page()),
            ],
          ],
        );
      },
    );
  }
}
