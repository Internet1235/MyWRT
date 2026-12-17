import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/perf_utils.dart';
import '../ui/proxy_components.dart';
import 'homeproxy/homeproxy_workspace.dart';
import 'network_share_page.dart';
import 'openclash/openclash_workspace.dart';
import 'passwall/passwall_workspace.dart';
import 'router_file_manager_page.dart';
import 'ssh_terminal_page.dart';

export 'homeproxy/homeproxy_workspace.dart' show HomeProxyPage;
export 'openclash/openclash_workspace.dart' show OpenClashPage;
export 'passwall/passwall_workspace.dart' show PassWallPage;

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
    if (_busyApps.contains(key)) return;
    setState(() => _busyApps.add(key));
    try {
      final res = await task();
      if (mounted) showActionToast(context, res);
    } finally {
      if (mounted) {
        setState(() => _busyApps.remove(key));
      } else {
        _busyApps.remove(key);
      }
    }
  }

  String _cleanVersion(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '未知';
    return raw.trim().replaceFirst(RegExp(r'^v'), '');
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
        final profile = store.activeProfile;
        final sshUser = profile?.username ?? store.username;
        final sshHost = profile?.cleanHost ??
            store.host.replaceFirst(RegExp(r'^https?://'), '');
        final sshPort = profile?.sshPort ?? 22;
        final authLabel = profile?.sshAuthMode == SshAuthMode.privateKey
            ? '私钥认证'
            : '密码认证';

        return ListView(
          controller: widget.controller,
          padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 114),
          children: [
            // Top App Feature: Native SSH Command Line Terminal
            ui.OpenContainer<void>(
              transition: ui.OpenContainerTransition.zoom,
              closedShape: ui.AppShape.all(DashboardCorner.card),
              closedBuilder: (context, open) => DashboardCard(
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
                          Row(
                            spacing: 8,
                            children: [
                              Text(
                                'SSH 命令行',
                                style: ui.AppTextStyle.headline.of(context),
                              ),
                              StatusPill(
                                label: authLabel,
                                tone: StatusTone.info,
                                compact: true,
                              ),
                            ],
                          ),
                          Text(
                            '$sshUser@$sshHost:$sshPort',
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
                    ui.GlyphIcon(
                      ui.Glyphs.chevronForward,
                      size: 16,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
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
                          Text('文件管理', style: ui.AppTextStyle.headline.of(context)),
                          Text(
                            '查看、编辑和传输路由器文件',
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
                busy: _busyApps.contains('openclash'),
                pills: [
                  StatusPill(
                    label: '内核 ${_cleanVersion(oc.coreVersion)}',
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: '插件 ${_cleanVersion(oc.pluginVersion)}',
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
                restartLabel: '重启核心',
                openLabel: '控制面板',
                openBuilder: (_, _) => OpenClashPage(store: store),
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
                    label: '模式 ${pw.modeLabel}',
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: pw.nodeCount > 0
                        ? '节点 ${pw.nodeCount}'
                        : '插件 ${_cleanVersion(pw.version)}',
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
                restartLabel: '重启服务',
                openLabel: '控制面板',
                openBuilder: (_, _) => PassWallPage(store: store),
              ),
            ],
            if (hp.installed) ...[
              const SizedBox(height: 12),
              ServiceAppEntryCard(
                icon: const HomeProxyBrandIcon(size: 36, radius: 11),
                title: 'HomeProxy',
                running: hp.running,
                busy: _busyApps.contains('homeproxy'),
                pills: [
                  StatusPill(
                    label: (hp.coreVersion ?? '').isNotEmpty
                        ? 'sing-box ${_cleanVersion(hp.coreVersion)}'
                        : '模式 ${hp.routingModeLabel}',
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: hp.nodeCount > 0
                        ? '节点 ${hp.nodeCount}'
                        : '插件 ${_cleanVersion(hp.version)}',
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
                restartLabel: '重启服务',
                openLabel: '控制面板',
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
                title: '网络共享',
                running: ns.running,
                busy: _busyApps.contains('share'),
                pills: [
                  StatusPill(
                    label: ns.backend.label,
                    tone: StatusTone.info,
                    compact: true,
                  ),
                  StatusPill(
                    label: '${ns.shares.length} 个目录',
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
                restartLabel: '重启共享',
                openLabel: '管理共享',
                showOpenWhenStopped: true,
                openBuilder: (_, _) => NetworkSharePage(store: store),
              ),
            ],
            if (!oc.installed &&
                !pw.installed &&
                !hp.installed &&
                !ns.installed &&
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
