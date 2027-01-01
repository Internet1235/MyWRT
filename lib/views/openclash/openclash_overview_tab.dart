import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/format_utils.dart';
import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../ui/plugin_brand.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/perf_utils.dart';
import 'flclash_components.dart';
import 'openclash_sheets.dart';

import 'package:maofan_router/ui/language.dart';

/// Tab 0: OpenClash Overview & LuCI Homepage Controls (FlClash Hero + Zashboard Overview).
class OpenClashOverviewTab extends StatefulWidget {
  const OpenClashOverviewTab({
    super.key,
    required this.ctrl,
    required this.scrollController,
    required this.onJumpTab,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final OpenClashController ctrl;
  final ScrollController scrollController;
  final ValueChanged<int> onJumpTab;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<OpenClashOverviewTab> createState() => _OpenClashOverviewTabState();
}

class _OpenClashOverviewTabState extends State<OpenClashOverviewTab> {
  bool _serviceBusy = false;
  late TabVisibilityListenable _viewListenable;
  late TabVisibilityListenable _telemetryListenable;

  void _initListenables() {
    _viewListenable = TabVisibilityListenable(
      sources: [
        widget.ctrl.statusRevision,
        widget.ctrl.proxiesRevision,
        widget.ctrl.rulesRevision,
      ],
      pageController: widget.pageController,
      activeTabListenable: widget.activeTabListenable,
      tabIndex: widget.tabIndex,
    );
    _telemetryListenable = TabVisibilityListenable(
      sources: [widget.ctrl.telemetryRevision],
      pageController: widget.pageController,
      activeTabListenable: widget.activeTabListenable,
      tabIndex: widget.tabIndex,
    );
  }

  @override
  void initState() {
    super.initState();
    _initListenables();
  }

  @override
  void didUpdateWidget(covariant OpenClashOverviewTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ctrl != widget.ctrl ||
        oldWidget.pageController != widget.pageController ||
        oldWidget.activeTabListenable != widget.activeTabListenable ||
        oldWidget.tabIndex != widget.tabIndex) {
      _viewListenable.dispose();
      _telemetryListenable.dispose();
      _initListenables();
    }
  }

  @override
  void dispose() {
    _viewListenable.dispose();
    _telemetryListenable.dispose();
    super.dispose();
  }

  Future<void> _toggleService() async {
    final ctrl = widget.ctrl;
    final expected = ctrl.plugin;
    final running = ctrl.serviceRunning;
    if (!ctrl.serviceStatusKnown) return;
    if (running) {
      final ok = await showConfirmDialog(
        context,
        title: ctrl.isPlugin ? tr("停止服务") : tr("停止 OpenClash"),
        message: ctrl.isPlugin
            ? tr("确定要停止此服务吗？")
            : tr("确定要停止路由器上的 OpenClash 代理服务吗？"),
        confirmLabel: tr("停止"),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _serviceBusy = true);
    final res = await ctrl.controlService(
      running ? 'stop' : 'start',
      expectedPlugin: expected,
    );
    if (mounted) {
      setState(() => _serviceBusy = false);
      showActionToast(context, res);
    }
  }

  Future<void> _restartService() async {
    setState(() => _serviceBusy = true);
    final res = await widget.ctrl.controlService(
      'restart',
      expectedPlugin: widget.ctrl.plugin,
    );
    if (mounted) {
      setState(() => _serviceBusy = false);
      showActionToast(context, res);
    }
  }

  void _openSettings() {
    dismissKeyboardFocus();
    Navigator.of(context).push(
      ui.CardPageRoute<void>(
        builder: (_) => OpenClashSettingsPage(ctrl: widget.ctrl),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final topPad = MediaQuery.paddingOf(context).top;

    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        final uci = ctrl.uci;
        final mode = ctrl.mihomoConnected
            ? ctrl.configs.normalizedMode
            : (uci.operationMode.isEmpty ? 'rule' : uci.operationMode);
        final groups = ctrl.orderedGroups;
        final leafCount = ctrl.leafProxyCount;
        final providers = ctrl.proxyProviders;

        return ListView(
          controller: widget.scrollController,
          padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 114),
          children: [
            // 0. Auto-Update Available Banner Strip (Item 12)
            if (!ctrl.isPlugin && ctrl.hasAnyUpdate) ...[
              _buildUpdateBanner(context, ctrl),
              const SizedBox(height: 12),
            ],

            // 1. Authentic FlClash Hero Status Card (cookie12Sided wave + cookie9Sided glass morph button)
            _buildHeroCard(context, ctrl),
            const SizedBox(height: 12),

            // Connection troubleshooting banner when service runs but Mihomo API unreachable
            if (ctrl.serviceRunning &&
                !ctrl.mihomoConnected &&
                !ctrl.connectingMihomo) ...[
              if (ctrl.isPlugin)
                DashboardCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Text(
                        tr('面板未连接'),
                        style: ui.AppTextStyle.headline.of(context),
                      ),
                      Text(ctrl.mihomoError ?? tr('未确认控制器归属或未启用 API')),
                      ui.TonalButton(
                        label: tr("重连"),
                        size: ui.TonalButtonSize.section,
                        onPressed: () =>
                            unawaited(ctrl.refreshAll(showIndicator: true)),
                      ),
                    ],
                  ),
                )
              else
                _buildConnectErrorBanner(context, ctrl),
              const SizedBox(height: 12),
            ],

            // Nikki mode changes are live API calls only.
            if (!ctrl.isPlugin || ctrl.mihomoConnected)
              DashboardCard(
                radius: 24,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            ui.GlyphIcon(
                              AppIcons.rules,
                              size: 16,
                              color: context.colorScheme.primary,
                            ),
                            Text(
                              tr("出站模式"),
                              style: ui.AppTextStyle.footnote.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          ctrl.plugin?.core ?? uci.enModeLabel,
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .copyWith(
                                color: context.colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                    if (ctrl.outboundModes.length > 1)
                      ui.SegmentedControl<String>(
                        value: ctrl.isMomo
                            ? ctrl.outboundModes.firstWhere(
                                (m) =>
                                    m.toLowerCase() ==
                                    ctrl.configs.mode.toLowerCase(),
                                orElse: () => ctrl.outboundModes.first,
                              )
                            : (mode == 'global' || mode == 'direct')
                            ? mode
                            : 'rule',
                        onChanged: (v) async {
                          final res = await ctrl.setOutboundMode(v);
                          if (context.mounted) showActionToast(context, res);
                        },
                        segments: [
                          for (final m in ctrl.outboundModes)
                            (m, _modeLabel(m)),
                        ],
                      )
                    else
                      KeyValueRow(
                        label: tr("当前模式"),
                        value: ctrl.configs.mode.isEmpty
                            ? '—'
                            : _modeLabel(ctrl.configs.mode),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),

            // 3. Zashboard Live Speed & Memory Card (scoped telemetry rebuild only!)
            if (ctrl.mihomoConnected) ...[
              ListenableBuilder(
                listenable: _telemetryListenable,
                builder: (context, _) => _buildTelemetryCard(context, ctrl),
              ),
              const SizedBox(height: 12),

              // 4. FlClash 2x2 Bento Quick-Jump Counters
              BentoTwoColumn(
                left: SheetStatTile(
                  value: '${groups.length}',
                  label: tr("策略组"),
                  onPressed: () => widget.onJumpTab(1),
                ),
                right: SheetStatTile(
                  value: '$leafCount',
                  label: tr("代理节点"),
                  onPressed: () => widget.onJumpTab(1),
                ),
              ),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: _telemetryListenable,
                builder: (context, _) => BentoTwoColumn(
                  left: SheetStatTile(
                    value: '${ctrl.activeConnectionCount}',
                    label: tr("活动连接"),
                    onPressed: () => widget.onJumpTab(2),
                  ),
                  right: SheetStatTile(
                    value: ctrl.rulesLoaded ? '${ctrl.rules.length}' : '—',
                    label: tr("分流规则"),
                    onPressed: () => widget.onJumpTab(3),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // 5. Zashboard Proxy Provider Subscription Quota Cards
            if (providers.isNotEmpty && ctrl.supportsProviderActions) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      tr("订阅流量概览"),
                      style: ui.AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(
                            color: context.colorScheme.onSurfaceVariant,
                          ),
                    ),
                    ui.PressRegion(
                      onTap: () =>
                          showOpenClashProxyProvidersSheet(context, ctrl),
                      child: Text(
                        tr("管理 ({0})", [providers.length]),
                        style: ui.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: context.colorScheme.primary),
                      ),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < providers.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                ProxyProviderCard(ctrl: ctrl, provider: providers[i]),
              ],
              const SizedBox(height: 12),
            ],

            // 6. OpenClash LuCI Homepage Controls (Configs, Subscriptions, Maintenance, DNS, Settings)
            if (!ctrl.isPlugin) _buildHomepageControlsCard(context, ctrl),
          ],
        );
      },
    );
  }

  String _modeLabel(String mode) => switch (mode.toLowerCase()) {
    'rule' => tr("规则"),
    'global' => tr("全局"),
    'direct' => tr("直连"),
    _ => mode,
  };

  Widget _buildUpdateBanner(BuildContext context, OpenClashController ctrl) {
    final cs = context.colorScheme;
    final parts = <String>[
      if (ctrl.pluginUpdateAvailable && ctrl.latestPluginVersion != null)
        tr("插件 {0}", [ctrl.latestPluginVersion]),
      if (ctrl.coreUpdateAvailable && ctrl.latestCoreVersion != null)
        tr("内核 {0}", [ctrl.latestCoreVersion]),
    ];
    final label = parts.isEmpty
        ? tr("发现 OpenClash 新版本")
        : tr("可更新！{0}", [parts.join(' · ')]);
    return DashboardCard(
      radius: 20,
      fill: cs.primaryContainer.withValues(
        alpha: cs.brightness == Brightness.dark ? 0.35 : 0.72,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      onPressed: () => showOpenClashUpdateSheet(context, ctrl),
      child: Row(
        spacing: 10,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: ShapeDecoration(
              color: cs.primary,
              shape: ui.AppShape.full,
            ),
            alignment: Alignment.center,
            child: ui.GlyphIcon(AppIcons.bolt, size: 16, color: cs.onPrimary),
          ),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
    );
  }

  Widget _buildHeroCard(BuildContext context, OpenClashController ctrl) {
    final cs = context.colorScheme;
    final uci = ctrl.uci;
    final running = ctrl.serviceRunning;
    final plugin = ctrl.plugin;
    final known = ctrl.serviceStatusKnown;
    final versionLabel = ctrl.isPlugin
        ? ctrl.pluginVersionLabel
        : ctrl.version?.version ??
              (uci.enableMetaCore ? 'Mihomo Meta' : 'Clash Core');

    return FlClashHeroDecorationCard(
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        if (ctrl.isPlugin)
                          PluginMonogram(
                            id: ctrl.initialPlugin!.id,
                            size: 18,
                            color: cs.primary,
                          )
                        else
                          const OpenClashBrandIcon(size: 24, radius: 7),
                        StatusPill(
                          label: !known
                              ? tr('状态未知')
                              : running
                              ? tr("运行中")
                              : tr("已停止"),
                          tone: !known
                              ? StatusTone.warning
                              : running
                              ? StatusTone.success
                              : StatusTone.muted,
                          showDot: true,
                          compact: true,
                        ),
                        if (ctrl.mihomoConnected)
                          StatusPill(
                            label: ctrl.usingSshTunnel
                                ? tr("SSH 隧道")
                                : tr("面板已连"),
                            tone: StatusTone.info,
                            compact: true,
                          )
                        else if (ctrl.connectingMihomo)
                          StatusPill(
                            label: tr("连接中…"),
                            tone: StatusTone.warning,
                            compact: true,
                          ),
                      ],
                    ),
                    Text(
                      versionLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.title3.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    Text(
                      [
                        if (ctrl.resolvedEndpointLabel.isNotEmpty)
                          ctrl.resolvedEndpointLabel
                        else if (ctrl.isPlugin)
                          ctrl.panelTitle
                        else
                          tr("控制端口 :{0}", [uci.cnPort]),
                        if (!ctrl.isPlugin &&
                            uci.pluginVersion != null &&
                            uci.pluginVersion!.isNotEmpty)
                          tr("插件 {0}", [uci.pluginVersion]),
                      ].join(' · '),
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
              // Exact FlClash glass morph Start/Stop toggle button
              FlClashStartToggleButton(
                running: running,
                busy: _serviceBusy,
                size: 82,
                onPressed: _serviceBusy || !known || ctrl.busyNotifier.value
                    ? null
                    : _toggleService,
              ),
            ],
          ),
          // Active config & quick restart row
          DashboardBlock(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onPressed: ctrl.isPlugin
                ? null
                : () => showOpenClashConfigsSheet(context, ctrl),
            child: Row(
              spacing: 10,
              children: [
                ui.GlyphIcon(AppIcons.logs, size: 17, color: cs.primary),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 1,
                    children: [
                      Text(
                        tr("当前配置文件"),
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                      Text(
                        ctrl.isPlugin
                            ? (plugin?.profile.isNotEmpty == true
                                  ? plugin!.profile
                                  : '—')
                            : uci.activeConfigFileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!ctrl.isPlugin && uci.configFiles.length > 1)
                  StatusPill(
                    label: tr("{0} 个配置", [uci.configFiles.length]),
                    tone: StatusTone.muted,
                    compact: true,
                  ),
                if (!ctrl.isPlugin)
                  ui.GlyphIcon(
                    ui.Glyphs.chevronForward,
                    size: 15,
                    color: cs.onSurfaceVariant,
                  ),
              ],
            ),
          ),
          if (ctrl.isPlugin &&
              (plugin?.message.isNotEmpty == true || plugin == null))
            Text(
              tr(plugin?.message ?? '服务状态已变化或无操作权限，请刷新'),
              style: ui.AppTextStyle.footnote.of(context),
            ),
          if (running)
            Row(
              spacing: 8,
              children: [
                if (!ctrl.isPlugin)
                  Expanded(
                    child: ui.TonalButton(
                      label: tr("热重载配置"),
                      glyph: AppIcons.refresh,
                      size: ui.TonalButtonSize.section,
                      onPressed: ctrl.mihomoConnected
                          ? () async {
                              final res = await ctrl.reloadCoreConfig();
                              if (context.mounted)
                                showActionToast(context, res);
                            }
                          : null,
                    ),
                  ),
                Expanded(
                  child: ui.TonalButton(
                    label: _serviceBusy ? tr("重启中…") : tr("重启服务"),
                    glyph: AppIcons.reset,
                    size: ui.TonalButtonSize.section,
                    onPressed:
                        _serviceBusy ||
                            !known ||
                            !running ||
                            ctrl.busyNotifier.value
                        ? null
                        : _restartService,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildConnectErrorBanner(
    BuildContext context,
    OpenClashController ctrl,
  ) {
    final cs = context.colorScheme;
    return DashboardCard(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            children: [
              StatusPill(
                label: tr("面板未连接"),
                tone: StatusTone.warning,
                showDot: true,
                compact: true,
              ),
              Expanded(
                child: Text(
                  ctrl.resolvedEndpointLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (ctrl.mihomoError != null && ctrl.mihomoError!.isNotEmpty)
            Text(
              ctrl.mihomoError!,
              style: ui.AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ui.FilledButton(
                onPressed: () => unawaited(
                  ctrl.connectMihomo(
                    forceReconnect: true,
                    forceSshTunnel: true,
                  ),
                ),
                child: Text(tr("SSH 隧道连接")),
              ),
              ui.TonalButton(
                label: tr("面板设置"),
                size: ui.TonalButtonSize.section,
                onPressed: _openSettings,
              ),
              ui.TonalButton(
                label: tr("重试"),
                size: ui.TonalButtonSize.section,
                onPressed: () =>
                    unawaited(ctrl.connectMihomo(forceReconnect: true)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryCard(BuildContext context, OpenClashController ctrl) {
    final cs = context.colorScheme;
    final up = (ctrl.latestTraffic?.up ?? 0).toDouble();
    final down = (ctrl.latestTraffic?.down ?? 0).toDouble();
    final upSplit = FormatUtils.splitRate(up);
    final downSplit = FormatUtils.splitRate(down);

    return DashboardCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                spacing: 6,
                children: [
                  ui.GlyphIcon(
                    AppIcons.realtimeChart,
                    size: 16,
                    color: cs.primary,
                  ),
                  Text(
                    tr("实时流量与内存"),
                    style: ui.AppTextStyle.footnote.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ],
              ),
              StatusPill(
                label: 'RAM ${FormatUtils.formatBytes(ctrl.memory.inuse)}',
                tone: StatusTone.info,
                compact: true,
              ),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: DashboardBlock(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        tr("↑ 上传"),
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.tertiary),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        spacing: 3,
                        children: [
                          Text(
                            upSplit.value,
                            style: ui.AppTextStyle.title3
                                .of(context, emphasized: true)
                                .toTabular,
                          ),
                          Text(
                            upSplit.unit,
                            style: ui.AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: DashboardBlock(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        tr("↓ 下载"),
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.primary),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        spacing: 3,
                        children: [
                          Text(
                            downSplit.value,
                            style: ui.AppTextStyle.title3
                                .of(context, emphasized: true)
                                .toTabular,
                          ),
                          Text(
                            downSplit.unit,
                            style: ui.AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          RepaintBoundary(
            child: SizedBox(
              height: 82,
              child: CustomPaint(
                painter: _OpenClashTrafficChartPainter(
                  samples: ctrl.trafficHistory,
                  downColor: cs.primary,
                  upColor: cs.tertiary,
                  gridColor: cs.outlineVariant.withValues(alpha: 0.25),
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _MiniFooterStat(
                  label: tr("累计上传"),
                  value: FormatUtils.formatBytes(ctrl.uploadTotal),
                ),
              ),
              Expanded(
                child: _MiniFooterStat(
                  label: tr("累计下载"),
                  value: FormatUtils.formatBytes(ctrl.downloadTotal),
                ),
              ),
              Expanded(
                child: _MiniFooterStat(
                  label: tr("核心内存"),
                  value: FormatUtils.formatBytes(ctrl.memory.inuse),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHomepageControlsCard(
    BuildContext context,
    OpenClashController ctrl,
  ) {
    final uci = ctrl.uci;
    return SheetSectionCard(
      title: tr("OpenClash 常用管理"),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      children: [
        _OverviewMenuRow(
          glyph: AppIcons.logs,
          color: const Color(0xFF3B82F6),
          label: tr("配置文件管理"),
          trailingText: ctrl.loadingConfigInventory ? "…" : tr("{0} 个", [uci.configFiles.length]),
          onTap: () => showOpenClashConfigsSheet(context, ctrl),
        ),
        const ui.Divider(height: 1),
        _OverviewMenuRow(
          glyph: AppIcons.link,
          color: const Color(0xFF10B981),
          label: tr("订阅管理与更新"),
          trailingText: tr("{0} 条", [uci.subscriptions.length]),
          onTap: () => showOpenClashSubscriptionsSheet(context, ctrl),
        ),
        const ui.Divider(height: 1),
        _OverviewMenuRow(
          glyph: AppIcons.bolt,
          color: const Color(0xFFF59E0B),
          label: tr("内核与规则维护"),
          trailingText: tr("缓存 / GEO"),
          onTap: () => showOpenClashMaintenanceSheet(context, ctrl),
        ),
        const ui.Divider(height: 1),
        _OverviewMenuRow(
          glyph: AppIcons.globe,
          color: const Color(0xFF06B6D4),
          label: tr("DNS 解析诊断"),
          trailingText: 'A / AAAA',
          onTap: () => showOpenClashDnsQuerySheet(context, ctrl),
        ),
        const ui.Divider(height: 1),
        _OverviewMenuRow(
          glyph: AppIcons.packageBox,
          color: const Color(0xFF8B5CF6),
          label: tr("代理集合 (Providers)"),
          trailingText: tr("{0} 个", [ctrl.proxyProviders.length]),
          onTap: () => showOpenClashProxyProvidersSheet(context, ctrl),
        ),
        const ui.Divider(height: 1),
        _OverviewMenuRow(
          glyph: AppIcons.settings,
          color: const Color(0xFF6366F1),
          label: tr("OpenClash 与面板设置"),
          trailingText: uci.enMode,
          onTap: _openSettings,
        ),
      ],
    );
  }
}

class _MiniFooterStat extends StatelessWidget {
  const _MiniFooterStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          label,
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
              .toTabular,
        ),
      ],
    );
  }
}

class _OverviewMenuRow extends StatelessWidget {
  const _OverviewMenuRow({
    required this.glyph,
    required this.color,
    required this.label,
    required this.trailingText,
    required this.onTap,
  });

  final ui.Glyph glyph;
  final Color color;
  final String label;
  final String trailingText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressRegion(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: ShapeDecoration(
                color: color.withValues(alpha: 0.16),
                shape: ui.AppShape.all(11),
              ),
              alignment: Alignment.center,
              child: ui.GlyphIcon(glyph, size: 18, color: color),
            ),
            Expanded(
              child: Text(
                label,
                style: ui.AppTextStyle.subheadline.of(
                  context,
                  emphasized: true,
                ),
              ),
            ),
            Text(
              trailingText,
              style: ui.AppTextStyle.caption1
                  .of(context)
                  .toTabular
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            ui.GlyphIcon(
              ui.Glyphs.chevronForward,
              size: 15,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _OpenClashTrafficChartPainter extends CustomPainter {
  const _OpenClashTrafficChartPainter({
    required this.samples,
    required this.downColor,
    required this.upColor,
    required this.gridColor,
  });

  final List<MihomoTrafficSample> samples;
  final Color downColor;
  final Color upColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 1; i <= 2; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (samples.length < 2) return;
    double peak = 1024;
    for (final s in samples) {
      peak = math.max(peak, math.max(s.up.toDouble(), s.down.toDouble()));
    }
    peak *= 1.15;

    void drawSeries(List<double> values, Color color, bool fillArea) {
      final line = Path();
      final stepX = size.width / math.max(1, values.length - 1);
      for (var i = 0; i < values.length; i++) {
        final x = i * stepX;
        final ratio = (values[i] / peak).clamp(0.0, 1.0);
        final y = size.height - ratio * (size.height - 6) - 3;
        if (i == 0) {
          line.moveTo(x, y);
        } else {
          final prevX = (i - 1) * stepX;
          final midX = (prevX + x) * 0.5;
          final prevRatio = (values[i - 1] / peak).clamp(0.0, 1.0);
          final prevY = size.height - prevRatio * (size.height - 6) - 3;
          line.cubicTo(midX, prevY, midX, y, x, y);
        }
      }
      if (fillArea) {
        final area = Path.from(line)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
        final shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.0)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
        canvas.drawPath(area, Paint()..shader = shader);
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    drawSeries([for (final s in samples) s.down.toDouble()], downColor, true);
    drawSeries([for (final s in samples) s.up.toDouble()], upColor, false);
  }

  @override
  bool shouldRepaint(covariant _OpenClashTrafficChartPainter old) => true;
}
