import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/format_utils.dart';
import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/perf_utils.dart';
import 'openclash_sheets.dart';
import 'package:maofan_router/ui/language.dart';

/// Tab 2: Zashboard ConnectionsPage built natively in Prism UI.
class OpenClashConnectionsTab extends StatefulWidget {
  const OpenClashConnectionsTab({
    super.key,
    required this.ctrl,
    required this.scrollController,
    required this.searchVisible,
    required this.searchController,
    required this.onJumpOverview,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final OpenClashController ctrl;
  final ScrollController scrollController;
  final ValueNotifier<bool> searchVisible;
  final TextEditingController searchController;
  final VoidCallback onJumpOverview;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<OpenClashConnectionsTab> createState() =>
      _OpenClashConnectionsTabState();
}

class _OpenClashConnectionsTabState extends State<OpenClashConnectionsTab> {
  late TabVisibilityListenable _viewListenable;

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [
      widget.ctrl.statusRevision,
      widget.ctrl.connectionsRevision,
    ],
    pageController: widget.pageController,
    activeTabListenable: widget.activeTabListenable,
    tabIndex: widget.tabIndex,
  );

  @override
  void initState() {
    super.initState();
    _viewListenable = _createListenable();
    widget.searchController.addListener(_onSearchChanged);
    widget.searchVisible.addListener(_onSearchChanged);
  }

  @override
  void didUpdateWidget(covariant OpenClashConnectionsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ctrl != widget.ctrl ||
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
    widget.searchController.removeListener(_onSearchChanged);
    widget.searchVisible.removeListener(_onSearchChanged);
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _showDetail(MihomoConnection conn) {
    dismissKeyboardFocus();
    unawaited(
      ui.showSnapSheet<void>(
        context,
        builder: (_, _) => _ConnectionDetailSheet(
          ctrl: widget.ctrl,
          connection: conn,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;

    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        if (!ctrl.mihomoConnected) {
          return ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, 114),
            children: [
              DashboardCard(
                padding: const EdgeInsets.symmetric(
                  vertical: 32,
                  horizontal: 20,
                ),
                child: Column(
                  spacing: 12,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.connections,
                      size: 30,
                      color: cs.onSurfaceVariant,
                    ),
                    Text(
                      tr("未连接到控制面板"),
                      style: ui.AppTextStyle.headline.of(context),
                    ),
                    ui.FilledButton(
                      onPressed: widget.onJumpOverview,
                      child: Text(tr("前往概览")),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        final query =
            widget.searchVisible.value ? widget.searchController.text : '';
        final list = ctrl.filteredConnections(query: query);
        final chains = ctrl.availableConnectionChains;
        double sumDown = 0;
        double sumUp = 0;
        for (final c in ctrl.activeConnections) {
          sumDown += c.downloadSpeed;
          sumUp += c.uploadSpeed;
        }

        return CustomScrollView(
          controller: widget.scrollController,
          slivers: [
            SliverPadding(padding: EdgeInsets.only(top: topPad + 8)),
            // Summary + Active/Closed segmented switch
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    ui.SegmentedControl<bool>(
                      value: ctrl.showClosedConnections,
                      onChanged: ctrl.setShowClosedConnections,
                      segments: [
                        (false, tr("活动连接 ({0})", [ctrl.activeConnections.length])),
                        (true, tr("已关闭 ({0})", [ctrl.closedConnections.length])),
                      ],
                    ),
                    DashboardBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      child: Row(
                        spacing: 8,
                        children: [
                          StatusPill(
                            label: ctrl.connectionsPaused ? tr("已暂停") : tr("实时"),
                            tone: ctrl.connectionsPaused
                                ? StatusTone.warning
                                : StatusTone.success,
                            showDot: true,
                            compact: true,
                          ),
                          Expanded(
                            child: Text(
                              '↓ ${FormatUtils.formatRate(sumDown)}  ↑ ${FormatUtils.formatRate(sumUp)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.caption1
                                  .of(context, emphasized: true)
                                  .toTabular,
                            ),
                          ),
                          Text(
                            tr("共 {0}", [FormatUtils.formatBytes(ctrl.downloadTotal + ctrl.uploadTotal)]),
                            style: ui.AppTextStyle.caption2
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
            // Network + Proxy Chain quick filter strip
            SliverToBoxAdapter(
              child: SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    FlClashFilterPill(
                      label: tr("全部"),
                      selected:
                          ctrl.connectionNetworkFilter == 'all' &&
                          ctrl.connectionChainFilter.isEmpty,
                      onTap: () {
                        ctrl.setConnectionNetworkFilter('all');
                        ctrl.setConnectionChainFilter('');
                      },
                    ),
                    const SizedBox(width: 6),
                    FlClashFilterPill(
                      label: 'TCP',
                      selected: ctrl.connectionNetworkFilter == 'tcp',
                      onTap: () => ctrl.setConnectionNetworkFilter(
                        ctrl.connectionNetworkFilter == 'tcp' ? 'all' : 'tcp',
                      ),
                    ),
                    const SizedBox(width: 6),
                    FlClashFilterPill(
                      label: 'UDP',
                      selected: ctrl.connectionNetworkFilter == 'udp',
                      onTap: () => ctrl.setConnectionNetworkFilter(
                        ctrl.connectionNetworkFilter == 'udp' ? 'all' : 'udp',
                      ),
                    ),
                    for (final chain in chains.take(10)) ...[
                      const SizedBox(width: 6),
                      FlClashFilterPill(
                        label: chain,
                        selected: ctrl.connectionChainFilter == chain,
                        onTap: () => ctrl.setConnectionChainFilter(
                          ctrl.connectionChainFilter == chain ? '' : chain,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(top: 10)),
            if (list.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 114),
                  child: DashboardCard(
                    radius: 22,
                    padding: const EdgeInsets.symmetric(
                      vertical: 30,
                      horizontal: 18,
                    ),
                    child: Center(
                      child: Text(
                        ctrl.showClosedConnections ? tr("暂无已关闭连接记录") : tr("当前无活动连接"),
                        style: ui.AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 114),
                sliver: SliverList.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final conn = list[idx];
                    return _ConnectionCard(
                      conn: conn,
                      onTap: () => _showDetail(conn),
                      onClose: conn.closed
                          ? null
                          : () async {
                              final res = await ctrl.closeConnection(conn.id);
                              if (context.mounted && !res.ok) {
                                showActionToast(context, res);
                              }
                            },
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.conn,
    required this.onTap,
    this.onClose,
  });

  final MihomoConnection conn;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final age = conn.start != null
        ? _formatAge(DateTime.now().difference(conn.start!))
        : '';

    return DashboardCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      onPressed: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              StatusPill(
                label: conn.network.toUpperCase(),
                tone: conn.network == 'udp'
                    ? StatusTone.warning
                    : StatusTone.info,
                compact: true,
              ),
              Expanded(
                child: Text(
                  conn.displayHost,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.subheadline.of(context, emphasized: true),
                ),
              ),
              if (onClose != null)
                ui.PressRegion(
                  onTap: onClose,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: ui.GlyphIcon(
                      ui.Glyphs.close,
                      size: 15,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          // Proxy chain + matched rule
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (conn.chainSummary.isNotEmpty)
                StatusPill(
                  label: conn.chainSummary,
                  tone: StatusTone.success,
                  compact: true,
                ),
              if (conn.ruleSummary.isNotEmpty)
                StatusPill(
                  label: conn.ruleSummary,
                  tone: StatusTone.muted,
                  compact: true,
                ),
            ],
          ),
          // Source IP + speed + transfer + age
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  [
                    if (conn.sourceIP.isNotEmpty) conn.sourceIP,
                    if (conn.processName.isNotEmpty) conn.processName,
                    if (age.isNotEmpty) age,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              Text(
                conn.downloadSpeed > 0 || conn.uploadSpeed > 0
                    ? '↓${FormatUtils.formatRate(conn.downloadSpeed)}  ↑${FormatUtils.formatRate(conn.uploadSpeed)}'
                    : '↓${FormatUtils.formatBytes(conn.download)}  ↑${FormatUtils.formatBytes(conn.upload)}',
                style: ui.AppTextStyle.caption2
                    .of(context, emphasized: true)
                    .toTabular
                    .copyWith(
                      color: conn.downloadSpeed > 0
                          ? cs.primary
                          : cs.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConnectionDetailSheet extends StatelessWidget {
  const _ConnectionDetailSheet({
    required this.ctrl,
    required this.connection,
  });

  final OpenClashController ctrl;
  final MihomoConnection connection;

  @override
  Widget build(BuildContext context) {
    final c = connection;
    final cs = context.colorScheme;

    return FlClashSheetScaffold(
      title: tr("连接详情"),
      pillActions: [
        ui.IconButton(
          tooltip: tr("复制目标主机"),
          onPressed: () => copyWithToast(context, tr("主机地址"), c.displayHost),
          icon: const ui.GlyphIcon(AppIcons.copy, size: 18),
        ),
      ],
      children: [
        SheetSectionCard(
          title: tr("连接信息"),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          children: [
            KeyValueRow(label: tr("目标主机"), value: c.displayHost, mono: true),
            if (c.sniffHost.isNotEmpty && c.sniffHost != c.host) ...[
              const ui.Divider(height: 1),
              KeyValueRow(label: tr("嗅探域名"), value: c.sniffHost, mono: true),
            ],
            const ui.Divider(height: 1),
            KeyValueRow(
              label: tr("网络 / 类型"),
              value: '${c.network.toUpperCase()} ${c.type}'.trim(),
            ),
            const ui.Divider(height: 1),
            KeyValueRow(
              label: tr("源地址"),
              value: '${c.sourceIP}:${c.sourcePort}',
              mono: true,
            ),
            if (c.destinationIP.isNotEmpty) ...[
              const ui.Divider(height: 1),
              KeyValueRow(
                label: tr("目标 IP"),
                value: '${c.destinationIP}:${c.destinationPort}',
                mono: true,
              ),
            ],
            if (c.dnsMode.isNotEmpty) ...[
              const ui.Divider(height: 1),
              KeyValueRow(label: tr("DNS 模式"), value: c.dnsMode),
            ],
            if (c.processPath.isNotEmpty) ...[
              const ui.Divider(height: 1),
              KeyValueRow(label: tr("进程"), value: c.processPath, mono: true),
            ],
          ],
        ),
        const SizedBox(height: 12),
        SheetSectionCard(
          title: tr("分流与流量"),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          children: [
            KeyValueRow(
              label: tr("命中规则"),
              value: c.ruleSummary.isEmpty ? '—' : c.ruleSummary,
            ),
            const ui.Divider(height: 1),
            KeyValueRow(
              label: tr("代理链"),
              value: c.chainSummary.isEmpty ? '—' : c.chainSummary,
            ),
            const ui.Divider(height: 1),
            KeyValueRow(
              label: tr("累计下载 / 上传"),
              value:
                  '↓ ${FormatUtils.formatBytes(c.download)} / ↑ ${FormatUtils.formatBytes(c.upload)}',
              mono: true,
            ),
            if (!c.closed) ...[
              const ui.Divider(height: 1),
              KeyValueRow(
                label: tr("实时速率"),
                value:
                    '↓ ${FormatUtils.formatRate(c.downloadSpeed)} / ↑ ${FormatUtils.formatRate(c.uploadSpeed)}',
                mono: true,
              ),
            ],
            const ui.Divider(height: 1),
            KeyValueRow(label: tr("连接 ID"), value: c.id, mono: true),
          ],
        ),
        if (!c.closed) ...[
          const SizedBox(height: 14),
          ui.FilledButton(
            style: ui.ButtonStyle.from(
              backgroundColor: cs.destructive,
              foregroundColor: cs.onError,
            ),
            onPressed: () async {
              final res = await ctrl.closeConnection(c.id);
              if (context.mounted) {
                showActionToast(context, res);
                Navigator.of(context).pop();
              }
            },
            child: Text(tr("断开此连接")),
          ),
        ],
      ],
    );
  }
}

String _formatAge(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds.clamp(0, 59)}s';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  return '${d.inDays}d';
}
