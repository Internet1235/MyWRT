import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/charts.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/perf_utils.dart';
import '../ui/wifi_qr_sheet.dart';
import 'apps_view.dart';
import 'plugin_runtime_page.dart';
import 'clients_view.dart';
import 'connections_view.dart';
import 'network_view.dart';
import 'openclash/flclash_components.dart';
import 'ports_page.dart';
import 'realtime_stats_page.dart';
import 'settings_view.dart';
import 'package:maofan_router/ui/language.dart';

/// Opens the FlClash-style floating bottom sheet to add hidden/optional cards
/// onto the Home Dashboard (triggered from top-right `+` or `[⋮] -> 添加卡片`).
Future<void> showAddDashboardCardSheet(
  BuildContext context,
  RouterStore store,
) {
  return ui.showSheet<void>(
    context: context,
    builder: (_) => _AddDashboardCardSheet(store: store),
  );
}

enum _TrafficMode { live, today, week }

class DashboardView extends StatefulWidget {
  const DashboardView({
    super.key,
    required this.store,
    required this.controller,
    required this.onJumpTab,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final RouterStore store;
  final ScrollController controller;
  final ValueChanged<int> onJumpTab;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  _TrafficMode _trafficMode = _TrafficMode.live;
  late bool _chartExpanded;
  bool _accelerationExpanded = false;
  bool _redialing = false;
  final Set<String> _busyProxyKeys = {};
  late TabVisibilityListenable _viewListenable;

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [
      widget.store.snapshotRevision,
      widget.store.dashboardLayoutRevision,
      widget.store.profilesRevision,
      widget.store.appRevision,
    ],
    pageController: widget.pageController,
    activeTabListenable: widget.activeTabListenable,
    tabIndex: widget.tabIndex,
  );

  @override
  void initState() {
    super.initState();
    _chartExpanded = widget.store.prefs.getBool('trafficChartExpanded', fallback: true);
    _viewListenable = _createListenable();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = widget.store;
      final wantsProxyCard = store.dashboardCards.any((id) => id.needsApps);
      if (wantsProxyCard) {
        if (!store.appsEverLoaded && !store.loadingApps) {
          unawaited(store.refreshApps());
        } else if (store.dashboardCards.contains(DashboardCardId.openclash) &&
            store.openClash.running &&
            store.proxyOutboundIp == null) {
          unawaited(store.refreshProxyOutboundIp());
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant DashboardView oldWidget) {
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

  Future<void> _runProxyAction(
    String key,
    Future<ActionResult> Function() task,
  ) => runKeyedRouterAction(
    context: context,
    busyKeys: _busyProxyKeys,
    key: key,
    task: task,
    onBusyChanged: () => setState(() {}),
  );

  Future<void> _redialWan(WanItem wan) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("重连 {0}", [wan.displayLabel]),
      message: tr("确认对接口 {0} 执行重连？", [wan.name]),
      confirmLabel: tr("重连"),
    );
    if (!ok || !mounted) return;
    setState(() => _redialing = true);
    final res = await widget.store.controlInterface(wan.name, 'restart');
    if (mounted) {
      setState(() => _redialing = false);
      showActionToast(context, res);
    }
  }

  void _openHardwareInfoSheet() {
    unawaited(showHardwareInfoSheet(context, widget.store));
  }

  Widget _buildCardById(
    BuildContext context,
    RouterStore store,
    SnapshotResponse snap,
    DashboardCardId id, {
    required WanItem? activeWan,
    required bool wanUp,
    required NatInfo? natInfo,
    required ({String label, String tone, String desc}) natDesc,
    required int wifiClients,
    required int wiredClients,
    required int effectiveWifiCount,
    required double cpuPct,
    required double memPct,
  }) {
    final cs = context.colorScheme;
    if (store.maofanMissing &&
        (id == DashboardCardId.clients || id == DashboardCardId.connections)) {
      final clients = id == DashboardCardId.clients;
      return DashboardCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              spacing: 6,
              children: [
                ui.GlyphIcon(
                  clients ? AppIcons.devices : AppIcons.connections,
                  size: 17,
                  color: cs.onSurfaceVariant,
                ),
                Flexible(
                  child: Text(
                    clients ? tr("在线终端") : tr("实时连接"),
                    style: ui.AppTextStyle.footnote.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              tr("不可用"),
              style: ui.AppTextStyle.headline
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            Text(
              tr("需要 MaoFan"),
              style: ui.AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    return switch (id) {
      DashboardCardId.hero => DashboardCard(
        padding: const EdgeInsets.all(16),
        onPressed: _openHardwareInfoSheet,
        child: Column(
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: ShapeDecoration(
                    color: store.activeRouterColor.withValues(alpha: 0.15),
                    shape: ui.AppShape.all(15),
                  ),
                  alignment: Alignment.center,
                  child: ui.GlyphIcon(
                    AppIcons.forRouterLogo(store.activeRouterLogoKey),
                    size: 24,
                    color: store.activeRouterColor,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        snap.board.model,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.headline.of(context),
                      ),
                      Text(
                        snap.board.release,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: wanUp ? tr("在线") : tr("离线"),
                  tone: wanUp ? StatusTone.success : StatusTone.error,
                  compact: true,
                ),
              ],
            ),
            Row(
              spacing: 6,
              children: [
                ui.GlyphIcon(
                  AppIcons.timer,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    tr("运行 {0}", [FormatUtils.formatUptimeCompact(snap.uptime)]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.footnote.of(context).toTabular,
                  ),
                ),
                if (snap.temperatures.cpu case final temp?) ...[
                  ui.GlyphIcon(
                    AppIcons.thermometer,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  Text(
                    '${temp.toStringAsFixed(1)}°C',
                    style: ui.AppTextStyle.footnote.of(context).toTabular,
                  ),
                ],
                ui.GlyphIcon(
                  ui.Glyphs.chevronForward,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ],
        ),
      ),
      DashboardCardId.traffic => _buildTrafficCard(context, store, snap),
      DashboardCardId.clients => ui.OpenContainer<void>(
        transition: ui.OpenContainerTransition.zoom,
        closedShape: ui.AppShape.all(DashboardCorner.card),
        closedBuilder: (context, open) => DashboardCard(
          padding: const EdgeInsets.all(16),
          onPressed: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  ui.GlyphIcon(AppIcons.devices, size: 17, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr("在线终端"),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  ui.GlyphIcon(
                    ui.Glyphs.chevronForward,
                    size: 14,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 4,
                children: [
                  Text(
                    '${snap.clients.length}',
                    style: ui.AppTextStyle.title1
                        .of(context, emphasized: true)
                        .toTabular,
                  ),
                  Text(
                    tr("台"),
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              Text(
                tr("无线 {0} · 有线 {1}", [wifiClients, wiredClients]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        openBuilder: (_, _) => ClientsPage(store: store),
      ),
      DashboardCardId.connections => ui.OpenContainer<void>(
        transition: ui.OpenContainerTransition.zoom,
        closedShape: ui.AppShape.all(DashboardCorner.card),
        closedBuilder: (context, open) => DashboardCard(
          padding: const EdgeInsets.all(16),
          onPressed: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  ui.GlyphIcon(
                    AppIcons.connections,
                    size: 17,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr("实时连接"),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                  ui.GlyphIcon(
                    ui.Glyphs.chevronForward,
                    size: 14,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                spacing: 4,
                children: [
                  Text(
                    '${snap.connections.count}',
                    style: ui.AppTextStyle.title1
                        .of(context, emphasized: true)
                        .toTabular,
                  ),
                  if (snap.connections.max > 0)
                    Flexible(
                      child: Text(
                        '/ ${snap.connections.max}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: MiniMetricBar(
                  fraction: snap.connections.ratio,
                  color: snap.connections.ratio > 0.75
                      ? cs.warning
                      : cs.primary,
                ),
              ),
            ],
          ),
        ),
        openBuilder: (_, _) => ConnectionsPage(store: store),
      ),
      DashboardCardId.wireless => DashboardCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 12),
        onPressed: () => showWirelessSheet(context, store),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Row(
              children: [
                ui.GlyphIcon(AppIcons.wifi, size: 17, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tr("无线网络"),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ui.GlyphIcon(
                    ui.Glyphs.chevronForward,
                    size: 14,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        spacing: 4,
                        children: [
                          Text(
                            '${snap.radios.length}',
                            style: ui.AppTextStyle.title1
                                .of(context, emphasized: true)
                                .toTabular,
                          ),
                          Text(
                            tr("频段"),
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                      Text(
                        store.maofanMissing &&
                                (snap.radios.isEmpty ||
                                    snap.radios.any((r) => r.clients < 0))
                            ? tr("连接数不可用")
                            : tr("已连 {0} 台", [effectiveWifiCount]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ui.IconButton(
                  tooltip: tr("Wi-Fi 二维码"),
                  padding: EdgeInsets.zero,
                  onPressed: () => showWifiQrSheet(context, store),
                  icon: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cs.primary.withValues(alpha: 0.12),
                    ),
                    child: ui.GlyphIcon(AppIcons.qrCode, size: 26, color: cs.primary),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      DashboardCardId.natUpnp => DashboardCard(
        padding: const EdgeInsets.all(16),
        onPressed: () => showNatUpnpSheet(context, store),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              children: [
                ui.GlyphIcon(AppIcons.shield, size: 17, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'NAT / UPnP',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                ui.GlyphIcon(
                  ui.Glyphs.chevronForward,
                  size: 14,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: StatusPill(
                label: store.maofanMissing ? tr("NAT 不可用") : natDesc.label,
                tone: store.maofanMissing
                    ? StatusTone.muted
                    : toneFromKey(natDesc.tone),
                showDot: !store.maofanMissing,
              ),
            ),
            ListenableBuilder(
              listenable: store.networkRevision,
              builder: (context, _) => Text(
                store.upnpRules.isNotEmpty
                    ? tr("UPnP {0} 条映射", [store.upnpRules.length])
                    : (store.maofanMissing
                          ? tr("管理 UPnP")
                          : natInfo?.mappedIp ?? tr("点击检测与配置")),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
      DashboardCardId.wan => _buildWanCard(context, store, snap, activeWan),
      DashboardCardId.systemLoad => _buildLoadCard(
        context,
        snap,
        cpuPct,
        memPct,
      ),
      DashboardCardId.ports => _buildPortsCard(context, snap),
      DashboardCardId.openclash => ListenableBuilder(
        listenable: store.appsRevision,
        builder: (context, _) => _buildOpenClashMiniCard(context, store),
      ),
      DashboardCardId.passwall => ListenableBuilder(
        listenable: store.appsRevision,
        builder: (context, _) => _buildPassWallMiniCard(context, store),
      ),
      DashboardCardId.nikki || DashboardCardId.momo => ListenableBuilder(
        listenable: store.appsRevision,
        builder: (context, _) => _buildPluginCard(context, store, id),
      ),
      DashboardCardId.homeproxy => ListenableBuilder(
        listenable: store.appsRevision,
        builder: (context, _) => _buildHomeProxyMiniCard(context, store),
      ),
    };
  }

  Widget _buildPortsCard(BuildContext context, SnapshotResponse snap) {
    final allPorts = [...snap.ports, ...snap.usbPorts];
    const rowGap = 8.0;
    final cong = FormatUtils.describeCongestion(snap.features.congestion);
    return ui.OpenContainer<void>(
      transition: ui.OpenContainerTransition.zoom,
      closedShape: ui.AppShape.all(DashboardCorner.card),
      closedBuilder: (context, open) => DashboardCard(
        // The 48pt control has its own vertical inset around the 32pt
        // disclosure. Avoid counting that inset again above this header.
        padding: defaultTargetPlatform == TargetPlatform.iOS
            ? const EdgeInsets.fromLTRB(14, 6, 14, 14)
            : const EdgeInsets.all(14),
        onPressed: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [
            CardSectionTitle(
              title: tr("网口与加速"),
              glyph: AppIcons.ethernet,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  StatusPill(
                    label: snap.ports.isEmpty && widget.store.maofanMissing
                        ? tr("网口不可用")
                        : tr("{0}/{1} 连通", [snap.ports.where((p) => p.up).length, snap.ports.length]),
                    tone: snap.ports.isEmpty
                        ? StatusTone.muted
                        : StatusTone.success,
                    compact: true,
                  ),
                  _ExpandButton(
                    label: tr("加速信息"),
                    expanded: _accelerationExpanded,
                    onPressed: () => setState(
                      () => _accelerationExpanded = !_accelerationExpanded,
                    ),
                  ),
                ],
              ),
            ),
            if (allPorts.isNotEmpty) ...[
              const SizedBox(height: rowGap),
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 6.0;
                  final cols =
                      ((constraints.maxWidth + gap) /
                              (MediaQuery.textScalerOf(context).scale(72) +
                                  gap))
                          .floor()
                          .clamp(2, 6);
                  final tileW =
                      (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: rowGap,
                    children: [
                      for (final p in allPorts)
                        SizedBox(
                          width: tileW,
                          child: PortStatusTile(port: p, compact: true),
                        ),
                    ],
                  );
                },
              ),
            ],
            TweenAnimationBuilder<double>(
              tween: Tween(end: _accelerationExpanded ? 1.0 : 0.0),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeInOutCubic,
              builder: (context, progress, child) {
                if (progress == 0) return const SizedBox.shrink();
                return ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: progress,
                    child: Opacity(opacity: progress, child: child),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(top: rowGap),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: _AccelMiniTile(
                        label: tr("流量加速"),
                        value: snap.features.offload.enabled
                            ? snap.features.offload.label
                            : snap.features.offload.statusLabel,
                        tone: snap.features.offload.enabled
                            ? (snap.features.offload.mode == 'hw'
                                  ? StatusTone.success
                                  : StatusTone.info)
                            : StatusTone.muted,
                      ),
                    ),
                    Expanded(
                      child: _AccelMiniTile(
                        label: tr("拥塞控制"),
                        value: cong.label,
                        tone: toneFromKey(cong.tone),
                      ),
                    ),
                    Expanded(
                      child: _AccelMiniTile(
                        label: snap.features.fullcone.fullconeLabel,
                        value: snap.features.fullcone.statusLabel,
                        tone: snap.features.fullcone.enabled
                            ? StatusTone.success
                            : StatusTone.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      openBuilder: (_, _) => PortsPage(store: widget.store),
    );
  }

  Widget _buildPluginCard(BuildContext context, RouterStore store, DashboardCardId id) {
    final plugin = store.plugins
        .where((p) => id == DashboardCardId.nikki ? p.isNikki : p.id == 'momo')
        .firstOrNull;
    if (plugin == null) {
      final loading = store.loadingApps || store.autoConnecting;
      return DashboardCard(
        padding: const EdgeInsets.all(18),
        onPressed: loading
            ? null
            : () => unawaited(store.refreshApps(showIndicator: true)),
        child: CardSectionTitle(
          title: id.label,
          glyph: AppIcons.globe,
          subtitle: loading ? tr('正在刷新…') : tr('未检测到插件，轻点刷新'),
          trailing: ui.GlyphIcon(
            AppIcons.refresh,
            size: 18,
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return PluginEntry(
      key: ValueKey(plugin.id),
      store: store,
      plugin: plugin,
      busy: store.autoConnecting || _busyProxyKeys.contains(plugin.id),
      control: (action) =>
          _runProxyAction(plugin.id, () => store.controlPlugin(plugin, action)),
    );
  }

  Widget _buildOpenClashMiniCard(BuildContext context, RouterStore store) {
    final cs = context.colorScheme;
    final oc = store.openClash;
    final ipInfo = store.proxyOutboundIp;
    final cleanCore = (oc.coreVersion ?? '').trim().replaceFirst(
      RegExp(r'^v'),
      '',
    );
    final cleanPlugin = (oc.pluginVersion ?? '').trim().replaceFirst(
      RegExp(r'^v'),
      '',
    );
    final cfgName = (oc.configPath ?? '').trim().isNotEmpty
        ? oc.configPath!.split('/').last
        : null;

    return ui.OpenContainer<void>(
      transition: ui.OpenContainerTransition.zoom,
      closedShape: ui.AppShape.all(DashboardCorner.card),
      closedBuilder: (context, open) => FlClashHeroDecorationCard(
        running: oc.running,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            // Top row: OpenClash logo + status + versions + FlClash Liquid Glass start/stop switch
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: ui.PressRegion(
                    onTap: oc.installed ? () => openVerifiedOpenClash(context, store, open) : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const OpenClashBrandIcon(size: 24, radius: 7),
                            Text(
                              'OpenClash',
                              style: ui.AppTextStyle.headline.of(context),
                            ),
                            StatusPill(
                              label: !oc.installed
                                  ? tr("未安装")
                                  : !oc.statusKnown ? tr("状态未知") : (oc.running ? tr("运行中") : tr("已停止")),
                              tone: !oc.installed
                                  ? StatusTone.muted
                                  : (oc.running
                                        ? StatusTone.success
                                        : StatusTone.muted),
                              showDot: oc.installed,
                              compact: true,
                            ),
                          ],
                        ),
                        if (oc.installed)
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (cleanCore.isNotEmpty)
                                StatusPill(
                                  label: tr("内核 {0}", [cleanCore]),
                                  tone: StatusTone.info,
                                  compact: true,
                                ),
                              if (cleanPlugin.isNotEmpty)
                                StatusPill(
                                  label: tr("插件 {0}", [cleanPlugin]),
                                  tone: StatusTone.muted,
                                  compact: true,
                                ),
                              if (cfgName != null && cfgName.isNotEmpty)
                                StatusPill(
                                  label: cfgName,
                                  tone: StatusTone.muted,
                                  compact: true,
                                ),
                            ],
                          )
                        else
                          Text(
                            tr("当前路由器未检测到 OpenClash 插件"),
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ),
                if (oc.installed)
                  FlClashStartToggleButton(
                    running: oc.running,
                    busy: _busyProxyKeys.contains('openclash'),
                    size: 68,
                    tooltip: oc.running ? tr("停止 OpenClash") : tr("启动 OpenClash"),
                    onPressed: !oc.statusKnown || _busyProxyKeys.contains('openclash')
                        ? null
                        : () => _runProxyAction(
                            'openclash',
                            () => store.controlOpenClash(
                              oc.running ? 'stop' : 'start',
                            ),
                          ),
                  ),
              ],
            ),

            // Middle block: Proxy Outbound IP + Country badge + Org + quick refresh
            if (oc.installed)
              DashboardBlock(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: ShapeDecoration(
                        color: oc.running
                            ? cs.primary.withValues(alpha: 0.14)
                            : ui.SurfaceLevel.inset.colorOf(cs),
                        shape: ui.AppShape.all(13),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        oc.running ? (ipInfo?.badgeCode ?? 'IP') : '--',
                        style: ui.AppTextStyle.footnote
                            .of(context, emphasized: true)
                            .copyWith(
                              color: oc.running
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                      ),
                    ),
                    Expanded(
                      child: ui.PressRegion(
                        onTap: (ipInfo?.ip ?? '').isNotEmpty
                            ? () => copyWithToast(context, tr("代理 IP"), ipInfo!.ip)
                            : () => unawaited(
                                store.refreshProxyOutboundIp(force: true),
                              ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              !oc.statusKnown ? tr('状态未知') : !oc.running
                                  ? tr("代理服务未运行")
                                  : (ipInfo != null && ipInfo.ip.isNotEmpty
                                        ? ipInfo.ip
                                        : (store.loadingProxyIp
                                              ? tr("正在检测出口代理 IP…")
                                              : tr("点击右侧刷新检测出口 IP"))),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.subheadline
                                  .of(context, emphasized: true)
                                  .toTabular,
                            ),
                            Text(
                              !oc.statusKnown ? tr('无法确认 OpenClash 服务归属') : !oc.running
                                  ? tr("点击右侧按钮即可启动核心")
                                  : (ipInfo != null
                                        ? [
                                            if (ipInfo.locationLabel.isNotEmpty)
                                              ipInfo.locationLabel,
                                            if (ipInfo.org.isNotEmpty)
                                              ipInfo.org,
                                          ].join(' · ')
                                        : tr("当前出口网络与归属地")),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (oc.running)
                      ui.IconButton(
                        tooltip: tr("刷新代理 IP"),
                        onPressed: store.loadingProxyIp
                            ? null
                            : () => unawaited(
                                store.refreshProxyOutboundIp(force: true),
                              ),
                        icon: store.loadingProxyIp
                            ? const ui.ActivityIndicator(size: 16)
                            : ui.GlyphIcon(
                                AppIcons.refresh,
                                size: 17,
                                color: cs.onSurfaceVariant,
                              ),
                      ),
                  ],
                ),
              ),

            // Bottom quick action buttons: Restart Core + Control Panel
            if (oc.installed)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: ui.TonalButton(
                      label: _busyProxyKeys.contains('openclash')
                          ? tr("处理中…")
                          : tr("重启内核"),
                      glyph: AppIcons.reset,
                      size: ui.TonalButtonSize.section,
                      onPressed: !oc.statusKnown || !oc.running || _busyProxyKeys.contains('openclash')
                          ? null
                          : () => _runProxyAction(
                              'openclash',
                              () => store.controlOpenClash('restart'),
                            ),
                    ),
                  ),
                  Expanded(
                    child: ui.FilledButton(
                      onPressed: () => openVerifiedOpenClash(context, store, open),
                      child: Text(tr("控制面板")),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      openBuilder: (_, _) => OpenClashPage(store: store, verifyAtEntry: true),
    );
  }

  Widget _buildPassWallMiniCard(BuildContext context, RouterStore store) {
    final pw = store.passWall;
    final cleanVer = (pw.version ?? '').trim().replaceFirst(RegExp(r'^v'), '');
    return _NodeProxyMiniCard(
      icon: const PassWallBrandIcon(size: 24, radius: 7),
      title: pw.displayName,
      notInstalledHint: tr("当前路由器未检测到 PassWall 插件"),
      installed: pw.installed,
      running: pw.running,
      busy: _busyProxyKeys.contains('passwall'),
      primaryPill: tr("模式 {0}", [pw.modeLabel]),
      secondaryPill: pw.nodeCount > 0
          ? tr("节点 {0}", [pw.nodeCount])
          : (cleanVer.isNotEmpty ? tr("插件 {0}", [cleanVer]) : null),
      nodeTitle: pw.tcpNodeLabel.isNotEmpty ? pw.tcpNodeLabel : tr("未选择 TCP 主节点"),
      nodeSubtitle: tr("TCP 主节点 · {0}", [pw.modeLabel]),
      onControl: (a) =>
          _runProxyAction('passwall', () => store.controlPassWall(a)),
      openBuilder: (_, _) => PassWallPage(store: store),
    );
  }

  Widget _buildHomeProxyMiniCard(BuildContext context, RouterStore store) {
    final hp = store.homeProxy;
    final cleanCore = (hp.coreVersion ?? '').trim().replaceFirst(
      RegExp(r'^v'),
      '',
    );
    return _NodeProxyMiniCard(
      icon: const HomeProxyBrandIcon(size: 24, radius: 7),
      title: 'HomeProxy',
      notInstalledHint: tr("当前路由器未检测到 HomeProxy 插件"),
      installed: hp.installed,
      running: hp.running && hp.statusKnown,
      statusKnown: hp.statusKnown,
      busy: _busyProxyKeys.contains('homeproxy'),
      primaryPill: cleanCore.isNotEmpty
          ? 'sing-box $cleanCore'
          : tr("模式 {0}", [hp.routingModeLabel]),
      secondaryPill: hp.nodeCount > 0
          ? tr("节点 {0}", [hp.nodeCount])
          : hp.proxyModeLabel,
      nodeTitle: hp.mainNodeLabel.isNotEmpty ? hp.mainNodeLabel : tr("未选择主节点"),
      nodeSubtitle: '${hp.routingModeLabel} · ${hp.proxyModeLabel}',
      onControl: (a) =>
          _runProxyAction('homeproxy', () => store.controlHomeProxy(a)),
      openBuilder: (_, _) => HomeProxyPage(store: store),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;

    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        final snap = store.snapshot;
        final cs = context.colorScheme;
        final topPad = MediaQuery.paddingOf(context).top;
        final editing = store.dashboardEditing;

        if (snap == null) {
          if (store.loadingSnapshot || store.autoConnecting) {
            return const Center(child: ui.ActivityIndicator.page());
          }
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: DashboardCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Text(
                      store.lastError ?? tr("暂未获取到数据"),
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.subheadline.of(context),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        if (store.lastError != null &&
                            ErrorCodeHint.resolve(store.lastError!) != null)
                          ui.TonalButton(
                            label: tr("排查提示"),
                            onPressed: () => showErrorCodeDialog(
                              context,
                              message: store.lastError!,
                            ),
                          ),
                        ui.FilledButton(
                          onPressed: () => store.refreshSnapshot(
                            includeHistory: true,
                            showIndicator: true,
                          ),
                          child: Text(tr("重试")),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        final activeWan = store.activeWan;
        final wanUp = activeWan?.up ?? snap.wan.up;
        final natInfo = activeWan?.nat ?? snap.nat;
        final natDesc = FormatUtils.describeNat(
          natInfo,
          running: snap.natRunning,
        );
        final wifiClients = snap.clients.where((c) => c.isWifi).length;
        final wiredClients = snap.clients.length - wifiClients;
        final radioClientSum = snap.radios.fold<int>(
          0,
          (sum, r) => sum + r.clients,
        );
        final effectiveWifiCount = radioClientSum > 0
            ? radioClientSum
            : wifiClients;
        final cpuPct = store.effectiveCpuPercent;
        final memPct = snap.memory.percent;

        Widget buildSlot(BuildContext context, DashboardCardId id) {
          final card = _buildCardById(
            context,
            store,
            snap,
            id,
            activeWan: activeWan,
            wanUp: wanUp,
            natInfo: natInfo,
            natDesc: natDesc,
            wifiClients: wifiClients,
            wiredClients: wiredClients,
            effectiveWifiCount: effectiveWifiCount,
            cpuPct: cpuPct,
            memPct: memPct,
          );
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onLongPress: () {
              unawaited(HapticFeedback.mediumImpact());
              store.setDashboardEditing(true);
            },
            child: RepaintBoundary(child: card),
          );
        }

        Widget slotFor(DashboardCardId id) => Builder(
          key: ValueKey(id),
          builder: (context) => buildSlot(context, id),
        );

        // Pack consecutive half-width cards into 2-column Bento rows,
        // or smoothly animated 2D Bento board in edit mode (FlClash-identical).
        final cards = store.dashboardCards;
        final rows = <Widget>[];
        if (cards.isEmpty) {
          rows.add(DashboardCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
            child: Column(
              spacing: 12,
              children: [
                ui.GlyphIcon(
                  AppIcons.dashboard,
                  size: 32,
                  color: cs.onSurfaceVariant,
                ),
                Text(tr("暂无主页卡片"), style: ui.AppTextStyle.headline.of(context)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 10,
                  children: [
                    ui.FilledButton(
                      onPressed: () =>
                          showAddDashboardCardSheet(context, store),
                      child: Text(tr("添加卡片")),
                    ),
                    ui.TonalButton(
                      label: tr("恢复默认"),
                      onPressed: () => store.resetDashboardCards(),
                    ),
                  ],
                ),
              ],
            ),
          ));
        } else if (editing) {
          rows.add(_EditableBentoBoard(
            cards: cards,
            cardBuilder: (id) => _buildCardById(
              context,
              store,
              snap,
              id,
              activeWan: activeWan,
              wanUp: wanUp,
              natInfo: natInfo,
              natDesc: natDesc,
              wifiClients: wifiClients,
              wiredClients: wiredClients,
              effectiveWifiCount: effectiveWifiCount,
              cpuPct: cpuPct,
              memPct: memPct,
            ),
            onRemove: (id) {
              unawaited(HapticFeedback.lightImpact());
              unawaited(store.removeDashboardCard(id));
            },
            onSwap: (dragged, target) {
              unawaited(HapticFeedback.selectionClick());
              unawaited(store.moveDashboardCard(dragged, target));
            },
          ));
        } else {
          // Give the viewport individual rows so offscreen charts and cards
          // don't participate in every live snapshot update.
          for (var i = 0; i < cards.length;) {
            final cur = cards[i];
            if (cur.isHalf && i + 1 < cards.length && cards[i + 1].isHalf) {
              rows.add(
                BentoTwoColumn(
                  left: slotFor(cur),
                  right: slotFor(cards[i + 1]),
                ),
              );
              i += 2;
            } else {
              rows.add(slotFor(cur));
              i += 1;
            }
            if (i < cards.length) {
              rows.add(const SizedBox(height: 12));
            }
          }
        }

        return ListView(
          controller: widget.controller,
          padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 114),
          children: [
            if (store.showMaofanNotice) ...[
              MaofanMissingBanner(store: store),
              const SizedBox(height: 12),
            ],
            if (store.autoCheckAppUpdate && store.hasAppUpdate) ...[
              DashboardCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                fill: cs.primaryContainer,
                onPressed: () => Navigator.of(context).push(
                  ui.CardPageRoute<void>(
                    builder: (_) => AboutPage(store: store),
                  ),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.download,
                      size: 18,
                      color: cs.onPrimaryContainer,
                    ),
                    Expanded(
                      child: Text(
                        store.isIOSAppUpdate &&
                                !store.latestAppReleaseHasIOSPackage
                            ? tr("发现新版本 v{0}，暂未提供 iOS 安装包", [
                                store.latestAppRelease!.version,
                              ])
                            : tr("MyWRT v{0} 可更新", [
                                store.latestAppRelease!.version,
                              ]),
                        style: ui.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onPrimaryContainer),
                      ),
                    ),
                    ui.GlyphIcon(
                      ui.Glyphs.chevronForward,
                      size: 16,
                      color: cs.onPrimaryContainer,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (store.lastError != null) ...[
              Builder(
                builder: (context) {
                  final errText = store.lastError!;
                  final hasHint = ErrorCodeHint.resolve(errText) != null;
                  return DashboardBlock(
                    fill: cs.errorContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    onPressed: hasHint
                        ? () => showErrorCodeDialog(context, message: errText)
                        : null,
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Text(
                            errText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onErrorContainer),
                          ),
                        ),
                        if (hasHint)
                          ui.TextButton(
                            onPressed: () =>
                                showErrorCodeDialog(context, message: errText),
                            child: Text(tr("说明")),
                          ),
                        ui.TextButton(
                          onPressed: () =>
                              store.refreshSnapshot(showIndicator: true),
                          child: Text(tr("重试")),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
            ...rows,
            const SizedBox(height: 16),
            if (!editing)
              Center(
                child: ui.TonalButton(
                  label: tr("编辑主页"),
                  glyph: AppIcons.edit,
                  size: ui.TonalButtonSize.section,
                  onPressed: () {
                    unawaited(HapticFeedback.selectionClick());
                    store.setDashboardEditing(true);
                  },
                ),
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 10,
                children: [
                  ui.TonalButton(
                    label: tr("添加卡片"),
                    glyph: AppIcons.plus,
                    size: ui.TonalButtonSize.section,
                    onPressed: () => showAddDashboardCardSheet(context, store),
                  ),
                  ui.FilledButton(
                    onPressed: () => store.setDashboardEditing(false),
                    child: Text(tr("完成编辑")),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _buildTrafficCard(
    BuildContext context,
    RouterStore store,
    SnapshotResponse snap,
  ) {
    final cs = context.colorScheme;
    final noCounters =
        store.maofanMissing &&
        (!snap.wan.up || snap.wans.firstOrNull?.counters == null);
    final downSplit = FormatUtils.splitRate(store.currentRate.rx);
    final upSplit = FormatUtils.splitRate(store.currentRate.tx);
    final todayTotal = store.trafficStats.hourly.fold(
      ByteTotals.zero,
      (a, b) => ByteTotals(rx: a.rx + b.rx, tx: a.tx + b.tx),
    );
    final weekTotal = store.trafficStats.daily.fold(
      ByteTotals.zero,
      (a, b) => ByteTotals(rx: a.rx + b.rx, tx: a.tx + b.tx),
    );

    final waitingForRate =
        _trafficMode == _TrafficMode.live && !store.hasLiveRate;
    final unavailable = noCounters && weekTotal.total == 0;
    final hourLabels = [
      for (var h = 0; h < store.trafficStats.hourly.length; h++)
        tr("{0}时", [h.toString().padLeft(2, '0')]),
    ];
    final dayLabels = store.trafficStats.dates
        .map((d) => d.length >= 10 ? d.substring(5) : d)
        .toList();

    return DashboardCard(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr("网络流量"),
                  style: ui.AppTextStyle.headline.of(context),
                ),
              ),
              _ExpandButton(
                label: tr("流量走势"),
                expanded: _chartExpanded,
                onPressed: () {
                  setState(() => _chartExpanded = !_chartExpanded);
                  unawaited(
                    store.prefs.setBool('trafficChartExpanded', _chartExpanded),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          ui.SegmentedControl<_TrafficMode>(
            value: _trafficMode,
            segments: [
              (_TrafficMode.live, tr("实时")),
              (_TrafficMode.today, tr("今日")),
              (_TrafficMode.week, tr("7天")),
            ],
            onChanged: (m) => setState(() => _trafficMode = m),
          ),
          const SizedBox(height: 12),
          if (store.maofanMissing && _trafficMode != _TrafficMode.live)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr("仅统计本机连接期间采集的流量"),
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          if (waitingForRate || unavailable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                noCounters ? tr("WAN 流量计数不可用") : tr("正在采集实时速率…"),
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _SpeedMetric(
                    label: tr("下行"),
                    value: switch (_trafficMode) {
                      _TrafficMode.live => downSplit.value,
                      _TrafficMode.today => FormatUtils.formatBytes(
                        todayTotal.rx,
                      ),
                      _TrafficMode.week => FormatUtils.formatBytes(
                        weekTotal.rx,
                      ),
                    },
                    unit: _trafficMode == _TrafficMode.live
                        ? downSplit.unit
                        : '',
                    color: cs.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SpeedMetric(
                    label: tr("上行"),
                    value: switch (_trafficMode) {
                      _TrafficMode.live => upSplit.value,
                      _TrafficMode.today => FormatUtils.formatBytes(
                        todayTotal.tx,
                      ),
                      _TrafficMode.week => FormatUtils.formatBytes(
                        weekTotal.tx,
                      ),
                    },
                    unit: _trafficMode == _TrafficMode.live ? upSplit.unit : '',
                    color: cs.success,
                  ),
                ),
              ],
            ),
          AnimatedSize(
            alignment: Alignment.topCenter,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: !_chartExpanded || waitingForRate || unavailable
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ui.PageTransitionSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, primary, secondary) =>
                          ui.FadeThroughTransition(
                            animation: primary,
                            secondaryAnimation: secondary,
                            child: child,
                          ),
                      child: switch (_trafficMode) {
                        _TrafficMode.live => DualTrafficChart(
                          key: const ValueKey('live'),
                          rxValues: store.rxSeries,
                          txValues: store.txSeries,
                          revision: store.historyRevision,
                          capacity: 45,
                          height: 118,
                        ),
                        _TrafficMode.today => DualBarChart(
                          key: const ValueKey('today'),
                          buckets: store.trafficStats.hourly,
                          labels: hourLabels,
                          highlightIndex: store.trafficStats.currentHour,
                          height: 118,
                        ),
                        _TrafficMode.week => DualBarChart(
                          key: const ValueKey('week'),
                          buckets: store.trafficStats.daily,
                          labels: dayLabels,
                          highlightIndex: store.trafficStats.daily.isNotEmpty
                              ? store.trafficStats.daily.length - 1
                              : null,
                          height: 118,
                        ),
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildWanCard(
    BuildContext context,
    RouterStore store,
    SnapshotResponse snap,
    WanItem? wan,
  ) {
    final cs = context.colorScheme;
    final ip = wan?.ip ?? snap.wan.ip;
    final gw = wan?.gateway ?? snap.wan.gateway;
    final lat = wan?.gatewayLatencyMs ?? snap.wan.gatewayLatencyMs;
    final ipv6 =
        wan?.ipv6Addr ?? wan?.ipv6 ?? snap.wan.ipv6Addr ?? snap.wan.ipv6;
    final proto = (wan?.proto ?? snap.wan.proto ?? 'WAN').toUpperCase();
    final isPub = FormatUtils.isPublicIpv4(ip);

    return ui.OpenContainer<void>(
      transition: ui.OpenContainerTransition.zoom,
      closedShape: ui.AppShape.all(DashboardCorner.card),
      closedBuilder: (context, open) => DashboardCard(
        padding: const EdgeInsets.all(18),
        onPressed: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            CardSectionTitle(
              title: tr("上网与接口"),
              subtitle: '${wan?.displayLabel ?? snap.wan.displayLabel} · $proto',
              glyph: AppIcons.globe,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (wan != null)
                    ui.TonalButton(
                      label: _redialing ? tr("重连中") : tr("重连"),
                      size: ui.TonalButtonSize.compact,
                      onPressed: _redialing ? null : () => _redialWan(wan),
                    ),
                  ui.GlyphIcon(
                    ui.Glyphs.chevronForward,
                    size: 15,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            if (snap.wans.length > 1)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in snap.wans)
                    ui.Chip(
                      label: '${item.displayLabel}${item.up ? '' : tr(" (断)")}',
                      selected: wan?.name == item.name,
                      onPressed: () => store.setSelectedWan(item.name),
                    ),
                ],
              ),
            DashboardBlock(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(
                children: [
                  KeyValueRow(
                    label: 'IPv4',
                    value: ip ?? tr("未获取"),
                    mono: true,
                    trailing: ip == null
                        ? null
                        : StatusPill(
                            label: isPub ? tr("公网") : tr("内网"),
                            tone: isPub
                                ? StatusTone.success
                                : StatusTone.warning,
                          ),
                    onTap: ip == null
                        ? null
                        : () => copyWithToast(context, 'IPv4', ip),
                  ),
                  const ui.Divider(height: 1),
                  KeyValueRow(
                    label: tr("网关"),
                    value: gw ?? '--',
                    mono: true,
                    trailing: lat == null
                        ? null
                        : StatusPill(
                            label: '${lat.toStringAsFixed(1)} ms',
                            tone: lat < 20
                                ? StatusTone.success
                                : lat < 60
                                ? StatusTone.warning
                                : StatusTone.error,
                          ),
                    onTap: gw == null
                        ? null
                        : () => copyWithToast(context, tr("网关"), gw),
                  ),
                  if (ipv6 != null) ...[
                    const ui.Divider(height: 1),
                    KeyValueRow(
                      label: 'IPv6',
                      value: ipv6,
                      mono: true,
                      onTap: () => copyWithToast(context, 'IPv6', ipv6),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      openBuilder: (_, _) => InterfacesPage(store: store),
    );
  }

  Widget _buildLoadCard(
    BuildContext context,
    SnapshotResponse snap,
    double cpuPct,
    double memPct,
  ) {
    final cs = context.colorScheme;
    final storage = snap.storage;
    final cpuTemp = snap.temperatures.cpu;
    final wifiTemp = snap.temperatures.wifi;

    Color tempColor(double? t) {
      if (t == null) return cs.onSurfaceVariant;
      if (t >= 78) return cs.error;
      if (t >= 65) return cs.warning;
      return cs.success;
    }

    return ui.OpenContainer<void>(
      transition: ui.OpenContainerTransition.zoom,
      closedShape: ui.AppShape.all(DashboardCorner.card),
      closedBuilder: (context, open) => DashboardCard(
        padding: const EdgeInsets.all(18),
        onPressed: open,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          CardSectionTitle(
            title: tr("系统负载"),
            glyph: AppIcons.cpu,
            trailing: ui.GlyphIcon(
              ui.Glyphs.chevronForward,
              size: 15,
              color: cs.onSurfaceVariant,
            ),
          ),
          BentoTwoColumn(
            gap: 10,
            left: DashboardBlock(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 6,
                    children: [
                      Text(
                        'CPU',
                        style: ui.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            widget.store.maofanMissing && widget.store.computedCpuPercent == null
                                ? '--'
                                : '${cpuPct.toStringAsFixed(0)}%',
                            style: ui.AppTextStyle.headline.of(context).toTabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SegmentMeter(percent: cpuPct),
                ],
              ),
            ),
            right: DashboardBlock(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 6,
                    children: [
                      Text(
                        tr("内存"),
                        style: ui.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            snap.memory.total == 0 ? '--' : '${memPct.toStringAsFixed(0)}%',
                            style: ui.AppTextStyle.headline.of(context).toTabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                  ui.LinearProgressIndicator(
                    value: (memPct / 100).clamp(0.0, 1.0),
                    minHeight: 6,
                  ),
                ],
              ),
            ),
          ),
          BentoTwoColumn(
            gap: 10,
            left: DashboardBlock(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 6,
                children: [
                  Text(
                    tr("温度"),
                    style: ui.AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        wifiTemp != null && cpuTemp != null
                            ? '${cpuTemp.toStringAsFixed(0)}° / ${wifiTemp.toStringAsFixed(0)}°'
                            : (cpuTemp != null
                                  ? '${cpuTemp.toStringAsFixed(1)}°C'
                                  : '--'),
                        style: ui.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .toTabular
                            .copyWith(color: tempColor(cpuTemp)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            right: DashboardBlock(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 6,
                children: [
                  Text(
                    tr("闪存"),
                    style: ui.AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        storage != null
                            ? '${storage.percent.toStringAsFixed(0)}%'
                            : '--',
                        style: ui.AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .toTabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
      openBuilder: (_, _) => RealtimeStatsPage(store: widget.store),
    );
  }
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({
    required this.label,
    required this.expanded,
    required this.onPressed,
  });

  final String label;
  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.IconButton(
      tooltip: '${expanded ? tr("收起") : tr("展开")}$label',
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      icon: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: ui.SurfaceLevel.block.colorOf(cs),
        ),
        child: AnimatedRotation(
          turns: expanded ? 0.5 : 0,
          duration: const Duration(milliseconds: 180),
          child: ui.GlyphIcon(
            AppIcons.chevronDown,
            size: 17,
            color: cs.onSurface,
          ),
        ),
      ),
    );
  }
}

class _AccelMiniTile extends StatelessWidget {
  const _AccelMiniTile({
    required this.label,
    required this.value,
    required this.tone,
  });

  final String label;
  final String value;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final muted = tone == StatusTone.muted;
    final palette = statusPalette(context, tone);
    return DashboardBlock(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      fill: muted
          ? ui.SurfaceLevel.block.colorOf(cs)
          : palette.bg.withValues(alpha: 0.62),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.AppTextStyle.caption2
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: muted ? cs.onSurface : palette.dot),
          ),
        ],
      ),
    );
  }
}

class _SpeedMetric extends StatelessWidget {
  const _SpeedMetric({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
  });

  final String label;
  final String value;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardBlock(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            spacing: 6,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              Text(
                label,
                style: ui.AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: 4,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.title2
                      .of(context, emphasized: true)
                      .toTabular,
                ),
              ),
              if (unit.isNotEmpty)
                Text(
                  unit,
                  style: ui.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// FlClash-identical 2D editable Bento board with continuous jiggle/sway
/// animation (`_Sway`), drag-anywhere lift, and smooth `AnimatedPositioned`
/// slot reflow across 2-column & full-width cards.
class _EditableBentoBoard extends StatefulWidget {
  const _EditableBentoBoard({
    required this.cards,
    required this.cardBuilder,
    required this.onRemove,
    required this.onSwap,
  });

  final List<DashboardCardId> cards;
  final Widget Function(DashboardCardId id) cardBuilder;
  final ValueChanged<DashboardCardId> onRemove;
  final void Function(DashboardCardId dragged, DashboardCardId target) onSwap;

  @override
  State<_EditableBentoBoard> createState() => _EditableBentoBoardState();
}

class _EditableBentoBoardState extends State<_EditableBentoBoard>
    with SingleTickerProviderStateMixin {
  static const _swayLoop = Duration(milliseconds: 3600);
  static const _swaysPerLoop = [6, 7, 5];
  static const _swayTurn = 0.7 * math.pi / 180;
  static const _swayBob = 1.25;
  static const _swayPhaseStep = 1.7;
  static const _gap = 12.0;

  late final AnimationController _swayController = AnimationController(
    vsync: this,
    duration: _swayLoop,
  )..repeat();

  final Map<DashboardCardId, double> _measuredHeights = {};

  @override
  void dispose() {
    _swayController.dispose();
    super.dispose();
  }

  double _fallbackHeight(DashboardCardId id) => switch (id) {
    DashboardCardId.hero => 152,
    DashboardCardId.traffic => 236,
    DashboardCardId.ports => 232,
    DashboardCardId.wan => 188,
    DashboardCardId.systemLoad => 186,
    DashboardCardId.openclash => 214,
    DashboardCardId.passwall => 206,
    DashboardCardId.homeproxy => 206,
    DashboardCardId.nikki || DashboardCardId.momo => 156,
    _ => 124,
  };

  void _updateHeight(DashboardCardId id, double height) {
    if (height <= 0) return;
    final prev = _measuredHeights[id];
    if (prev != null && (prev - height).abs() < 0.5) return;
    _measuredHeights[id] = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final halfW = (maxWidth - _gap) / 2;
        final slots = <DashboardCardId, Rect>{};

        var y = 0.0;
        final cards = widget.cards;
        for (var i = 0; i < cards.length;) {
          final cur = cards[i];
          if (cur.isHalf && i + 1 < cards.length && cards[i + 1].isHalf) {
            final next = cards[i + 1];
            final h1 = _measuredHeights[cur] ?? _fallbackHeight(cur);
            final h2 = _measuredHeights[next] ?? _fallbackHeight(next);
            final rowH = math.max(h1, h2);
            slots[cur] = Rect.fromLTWH(0, y, halfW, rowH);
            slots[next] = Rect.fromLTWH(halfW + _gap, y, halfW, rowH);
            y += rowH + _gap;
            i += 2;
          } else {
            final w = cur.isHalf ? halfW : maxWidth;
            final h = _measuredHeights[cur] ?? _fallbackHeight(cur);
            slots[cur] = Rect.fromLTWH(0, y, w, h);
            y += h + _gap;
            i += 1;
          }
        }
        final totalHeight = math.max(0.0, y - (cards.isEmpty ? 0 : _gap) + 8);

        return SizedBox(
          width: maxWidth,
          height: totalHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var index = 0; index < cards.length; index++)
                () {
                  final id = cards[index];
                  final rect = slots[id]!;
                  return AnimatedPositioned(
                    key: ValueKey('edit_${id.key}'),
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    left: rect.left,
                    top: rect.top,
                    width: rect.width,
                    child: _CardSway(
                      animation: _swayController,
                      phase: index * _swayPhaseStep,
                      cycle: _swaysPerLoop[index % _swaysPerLoop.length],
                      turnAmplitude: _swayTurn,
                      bobAmplitude: _swayBob,
                      child: _EditableDashboardSlot(
                        id: id,
                        width: rect.width,
                        onHeightMeasured: (h) => _updateHeight(id, h),
                        onRemove: () => widget.onRemove(id),
                        onSwapWith: (dragged) => widget.onSwap(dragged, id),
                        child: widget.cardBuilder(id),
                      ),
                    ),
                  );
                }(),
            ],
          ),
        );
      },
    );
  }
}

class _CardSway extends AnimatedWidget {
  const _CardSway({
    required Animation<double> animation,
    required this.phase,
    required this.cycle,
    required this.turnAmplitude,
    required this.bobAmplitude,
    required this.child,
  }) : super(listenable: animation);

  final double phase;
  final int cycle;
  final double turnAmplitude;
  final double bobAmplitude;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = (listenable as Animation<double>).value;
    final theta = t * 2 * math.pi * cycle + phase;
    final angle = math.sin(theta) * turnAmplitude;
    final dy = math.cos(theta * 0.5) * bobAmplitude;
    return Transform.translate(
      offset: Offset(0, dy),
      child: Transform.rotate(
        angle: angle,
        child: child,
      ),
    );
  }
}

class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onChange, required super.child});
  final ValueChanged<double> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onChange);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onChange);
  ValueChanged<double> onChange;
  double? _lastH;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (_lastH == null || (_lastH! - h).abs() >= 0.5) {
      _lastH = h;
      onChange(h);
    }
  }
}

/// FlClash-identical editable card wrapper: drag anywhere on the card
/// to lift & reorder with smooth 2D slot gliding, plus top-right `×` badge.
class _EditableDashboardSlot extends StatefulWidget {
  const _EditableDashboardSlot({
    required this.id,
    required this.width,
    required this.onHeightMeasured,
    required this.onRemove,
    required this.onSwapWith,
    required this.child,
  });

  final DashboardCardId id;
  final double width;
  final ValueChanged<double> onHeightMeasured;
  final VoidCallback onRemove;
  final ValueChanged<DashboardCardId> onSwapWith;
  final Widget child;

  @override
  State<_EditableDashboardSlot> createState() => _EditableDashboardSlotState();
}

class _EditableDashboardSlotState extends State<_EditableDashboardSlot> {
  bool _hover = false;

  Widget _buildEditableBody(BuildContext context, {bool showControls = true}) {
    final cs = context.colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: ui.AppRadius.all(DashboardCorner.card + 2),
          side: BorderSide(
            color: _hover ? cs.primary : cs.primary.withValues(alpha: 0.24),
            width: _hover ? 2.0 : 1.0,
          ),
        ),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          IgnorePointer(child: widget.child),
          if (showControls)
            Positioned(
              top: 6,
              right: 6,
              child: ui.ElasticPress(
                child: ui.PressSurface(
                  fill: cs.errorContainer,
                  shape: ui.AppShape.circle,
                  onPressed: widget.onRemove,
                  child: Semantics(
                    button: true,
                    label: tr("移除 {0}", [widget.id.label]),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(
                        child: ui.GlyphIcon(
                          ui.Glyphs.close,
                          size: 13,
                          color: cs.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return _MeasureHeight(
      onChange: widget.onHeightMeasured,
      child: DragTarget<DashboardCardId>(
        onWillAcceptWithDetails: (details) {
          if (details.data == widget.id) return false;
          if (!_hover) setState(() => _hover = true);
          widget.onSwapWith(details.data);
          return true;
        },
        onLeave: (_) {
          if (_hover) setState(() => _hover = false);
        },
        onAcceptWithDetails: (_) {
          if (_hover) setState(() => _hover = false);
        },
        builder: (context, _, _) {
          return LongPressDraggable<DashboardCardId>(
            data: widget.id,
            delay: const Duration(milliseconds: 110),
            onDragStarted: () => unawaited(HapticFeedback.mediumImpact()),
            feedback: SizedBox(
              width: widget.width,
              child: Transform.scale(
                scale: 1.03,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: ui.AppShape.all(DashboardCorner.card),
                    shadows: ui.dockShadows(cs),
                  ),
                  child: Opacity(
                    opacity: 0.94,
                    child: _buildEditableBody(context, showControls: false),
                  ),
                ),
              ),
            ),
            childWhenDragging: Opacity(
              opacity: 0.20,
              child: _buildEditableBody(context, showControls: false),
            ),
            child: _buildEditableBody(context),
          );
        },
      ),
    );
  }
}

/// FlClash Screenshot-1 floating bottom sheet for adding hidden/optional
/// cards onto the Home Dashboard.
class _AddDashboardCardSheet extends StatelessWidget {
  const _AddDashboardCardSheet({required this.store});

  final RouterStore store;

  ui.Glyph _glyphFor(DashboardCardId id) => switch (id) {
    DashboardCardId.hero => AppIcons.router,
    DashboardCardId.traffic => AppIcons.connections,
    DashboardCardId.clients => AppIcons.devices,
    DashboardCardId.connections => AppIcons.connections,
    DashboardCardId.wireless => AppIcons.wifi,
    DashboardCardId.natUpnp => AppIcons.shield,
    DashboardCardId.wan => AppIcons.globe,
    DashboardCardId.systemLoad => AppIcons.cpu,
    DashboardCardId.ports => AppIcons.ethernet,
    DashboardCardId.openclash => AppIcons.openclash,
    DashboardCardId.passwall => AppIcons.globe,
    DashboardCardId.homeproxy => AppIcons.homeProxy,
    DashboardCardId.nikki || DashboardCardId.momo => AppIcons.globe,
  };

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: store.dashboardLayoutRevision,
      builder: (context, _) {
        final available = store.availableDashboardCards;
        return FlClashSheetScaffold(
          title: tr("添加卡片"),
          pillActions: [
            ui.IconButton(
              tooltip: tr("恢复默认"),
              onPressed: () {
                unawaited(HapticFeedback.lightImpact());
                unawaited(store.resetDashboardCards());
                showToast(context, tr("已恢复默认卡片布局"), level: ui.BannerLevel.success);
              },
              icon: const ui.GlyphIcon(AppIcons.reset, size: 19),
            ),
          ],
          children: [
            if (available.isEmpty)
              DashboardCard(
                radius: 22,
                padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
                child: Column(
                  spacing: 8,
                  children: [
                    ui.GlyphIcon(
                      ui.Glyphs.check,
                      size: 26,
                      color: cs.primary,
                    ),
                    Text(
                      tr("全部卡片均已添加"),
                      style: ui.AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              for (var i = 0; i < available.length; i += 2) ...[
                if (i > 0) const SizedBox(height: 10),
                BentoTwoColumn(
                  gap: 10,
                  left: _AddCardOptionTile(
                    id: available[i],
                    glyph: _glyphFor(available[i]),
                    onAdd: () {
                      unawaited(HapticFeedback.lightImpact());
                      unawaited(store.addDashboardCard(available[i]));
                      showToast(
                        context,
                        tr("已添加 {0}", [available[i].label]),
                        level: ui.BannerLevel.success,
                      );
                    },
                  ),
                  right: i + 1 < available.length
                      ? _AddCardOptionTile(
                          id: available[i + 1],
                          glyph: _glyphFor(available[i + 1]),
                          onAdd: () {
                            unawaited(HapticFeedback.lightImpact());
                            unawaited(store.addDashboardCard(available[i + 1]));
                            showToast(
                              context,
                              tr("已添加 {0}", [available[i + 1].label]),
                              level: ui.BannerLevel.success,
                            );
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _AddCardOptionTile extends StatelessWidget {
  const _AddCardOptionTile({
    required this.id,
    required this.glyph,
    required this.onAdd,
  });

  final DashboardCardId id;
  final ui.Glyph glyph;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      onPressed: onAdd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: ShapeDecoration(
                  color: cs.primaryContainer,
                  shape: ui.AppShape.all(11),
                ),
                alignment: Alignment.center,
                child: switch (id) {
                  DashboardCardId.nikki || DashboardCardId.momo =>
                    PluginMonogram(id: id.key, size: 15, color: cs.onPrimaryContainer),
                  DashboardCardId.openclash => const OpenClashBrandIcon(
                    size: 24,
                    radius: 7,
                  ),
                  DashboardCardId.passwall => const PassWallBrandIcon(
                    size: 24,
                    radius: 7,
                  ),
                  DashboardCardId.homeproxy => const HomeProxyBrandIcon(
                    size: 24,
                    radius: 7,
                  ),
                  _ => ui.GlyphIcon(
                    glyph,
                    size: 18,
                    color: cs.onPrimaryContainer,
                  ),
                },
              ),
              Container(
                width: 26,
                height: 26,
                decoration: ShapeDecoration(
                  color: ui.SurfaceLevel.block.colorOf(cs),
                  shape: ui.AppShape.circle,
                ),
                alignment: Alignment.center,
                child: ui.GlyphIcon(AppIcons.plus, size: 14, color: cs.primary),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                id.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.subheadline.of(
                  context,
                  emphasized: true,
                ),
              ),
              Text(
                id.isHalf ? tr("半宽卡片") : tr("全宽卡片"),
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shared FlClash-style Home mini card for node-based proxy apps (PassWall & HomeProxy).
class _NodeProxyMiniCard extends StatelessWidget {
  const _NodeProxyMiniCard({
    required this.icon,
    required this.title,
    required this.notInstalledHint,
    required this.installed,
    required this.running,
    this.statusKnown = true,
    required this.busy,
    required this.primaryPill,
    required this.secondaryPill,
    required this.nodeTitle,
    required this.nodeSubtitle,
    required this.onControl,
    required this.openBuilder,
  });

  final Widget icon;
  final String title;
  final String notInstalledHint;
  final bool installed;
  final bool running;
  final bool statusKnown;
  final bool busy;
  final String primaryPill;
  final String? secondaryPill;
  final String nodeTitle;
  final String nodeSubtitle;
  final ValueChanged<String> onControl;
  final Widget Function(BuildContext, VoidCallback) openBuilder;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.OpenContainer<void>(
      transition: ui.OpenContainerTransition.zoom,
      closedShape: ui.AppShape.all(DashboardCorner.card),
      closedBuilder: (context, open) => FlClashHeroDecorationCard(
        running: running,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: ui.PressRegion(
                    onTap: installed ? open : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            icon,
                            Text(
                              title,
                              style: ui.AppTextStyle.headline.of(context),
                            ),
                            StatusPill(
                              label: !installed
                                  ? tr("未安装")
                                  : !statusKnown ? tr("状态未知") : (running ? tr("运行中") : tr("已停止")),
                              tone: !installed
                                  ? StatusTone.muted
                                  : (running
                                        ? StatusTone.success
                                        : StatusTone.muted),
                              showDot: installed,
                              compact: true,
                            ),
                          ],
                        ),
                        if (installed)
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              StatusPill(
                                label: primaryPill,
                                tone: StatusTone.info,
                                compact: true,
                              ),
                              if (secondaryPill != null &&
                                  secondaryPill!.isNotEmpty)
                                StatusPill(
                                  label: secondaryPill!,
                                  tone: StatusTone.muted,
                                  compact: true,
                                ),
                            ],
                          )
                        else
                          Text(
                            notInstalledHint,
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ),
                if (installed)
                  FlClashStartToggleButton(
                    running: running,
                    busy: busy,
                    size: 68,
                    tooltip: !statusKnown ? tr("状态未知") :
                        running ? tr("停止 {0}", [title]) : tr("启动 {0}", [title]),
                    onPressed: busy || !statusKnown
                        ? null
                        : () => onControl(running ? 'stop' : 'start'),
                  ),
              ],
            ),
            if (installed)
              DashboardBlock(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                onPressed: open,
                child: Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: ShapeDecoration(
                        color: running
                            ? cs.primary.withValues(alpha: 0.14)
                            : ui.SurfaceLevel.inset.colorOf(cs),
                        shape: ui.AppShape.all(13),
                      ),
                      alignment: Alignment.center,
                      child: ui.GlyphIcon(
                        AppIcons.globe,
                        size: 18,
                        color: running ? cs.primary : cs.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            !statusKnown ? tr("状态未知") : running ? nodeTitle : tr("代理服务未运行"),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            !statusKnown ? tr("确认对应服务已启动，稍后刷新再试") : running ? nodeSubtitle : tr("点击右侧按钮即可启动服务"),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    ui.GlyphIcon(
                      ui.Glyphs.chevronForward,
                      size: 15,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            if (installed)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: ui.TonalButton(
                      label: busy ? tr("处理中…") : tr("重启服务"),
                      glyph: AppIcons.reset,
                      size: ui.TonalButtonSize.section,
                      onPressed: busy || !statusKnown ? null : () => onControl('restart'),
                    ),
                  ),
                  Expanded(
                    child: ui.FilledButton(
                      onPressed: open,
                      child: Text(tr("控制面板")),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      openBuilder: openBuilder,
    );
  }
}
