import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'connections_flow_graph.dart';
import 'openclash/flclash_components.dart';
import 'package:maofan_router/ui/language.dart';

/// Secondary page for live conntrack inspection (entered via Dashboard zoom or
/// Client detail). Uses lazy SliverPrismList + FloatingFootBar + ContextMenuRegion.
class ConnectionsPage extends StatefulWidget {
  const ConnectionsPage({super.key, required this.store, this.initialIp});

  final RouterStore store;
  final String? initialIp;

  @override
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  late final ValueNotifier<bool> _searchVisible;
  late final TextEditingController _searchCtrl;
  late final Listenable _barListenable;

  @override
  void initState() {
    super.initState();
    if (widget.initialIp != null) {
      widget.store.connFilterIp = widget.initialIp!;
      widget.store.connFilterProto = 'all';
      widget.store.connFilterState = 'all';
      widget.store.connFilterQuery = '';
    }
    _searchVisible = ValueNotifier(widget.store.connFilterQuery.isNotEmpty);
    _searchCtrl = TextEditingController(text: widget.store.connFilterQuery);
    _searchCtrl.addListener(_onSearchTextChanged);
    _barListenable = Listenable.merge([
      widget.store.connectionsRevision,
      _searchVisible,
    ]);
    // Defer initial poll slightly so the OpenContainer zoom animation finishes at 120fps.
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (mounted) widget.store.setConnectionsTabActive(true);
    });
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchTextChanged);
    widget.store.setConnectionsTabActive(false);
    Future.microtask(widget.store.trimConnectionsMemory);
    _searchVisible.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchTextChanged() {
    final nextQ = _searchVisible.value ? _searchCtrl.text : '';
    if (nextQ != widget.store.connFilterQuery) {
      widget.store.updateConnectionFilters(q: nextQ);
    }
  }

  void _closeSearch() {
    if (_searchVisible.value) {
      _searchVisible.value = false;
      _searchCtrl.clear();
      widget.store.updateConnectionFilters(q: '');
    }
    dismissKeyboardFocus();
  }

  void _toggleSearch() {
    final next = !_searchVisible.value;
    _searchVisible.value = next;
    if (!next) {
      _searchCtrl.clear();
      widget.store.updateConnectionFilters(q: '');
      dismissKeyboardFocus();
    }
  }

  List<ui.PopupMenuItem> _buildMenuItems() {
    final store = widget.store;
    return [
      ui.PopupMenuItem(
        label: tr("协议筛选"),
        glyph: AppIcons.filter,
        subItems: [
          for (final p in [
            ('all', tr("全部协议")),
            ('tcp', 'TCP'),
            ('udp', 'UDP'),
          ])
            ui.PopupMenuItem(
              label: p.$2,
              checked: store.connFilterProto == p.$1,
              onPressed: () => store.updateConnectionFilters(proto: p.$1),
            ),
        ],
      ),
      ui.PopupMenuItem(
        label: tr("连接状态"),
        glyph: AppIcons.connections,
        subItems: [
          for (final s in [
            ('all', tr("全部状态")),
            ('established', tr("已建立")),
            ('closing', tr("关闭中")),
          ])
            ui.PopupMenuItem(
              label: s.$2,
              checked: store.connFilterState == s.$1,
              onPressed: () => store.updateConnectionFilters(state: s.$1),
            ),
        ],
      ),
      ui.PopupMenuItem(
        label: tr("重置筛选"),
        glyph: AppIcons.reset,
        section: const ui.PopupMenuSection(),
        onPressed: () {
          _searchVisible.value = false;
          _searchCtrl.clear();
          store.updateConnectionFilters(
            ip: '',
            proto: 'all',
            state: 'all',
            q: '',
          );
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: FlClashSearchScaffoldBar(
        showBack: true,
        title: Text(tr("实时连接")),
        searchOpen: _searchVisible,
        searchController: _searchCtrl,
        searchHint: tr("搜索 IP / 端口 / 设备 / 服务…"),
        onCloseSearch: _closeSearch,
        listenable: _barListenable,
        loading: store.busyNotifier,
        standaloneActions: [
          GlassCircleButton(
            tooltip: tr("搜索连接"),
            onPressed: _toggleSearch,
            icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
          ),
        ],
        pillActionsBuilder: (_) => [
          ui.IconButton(
            tooltip: store.connectionsPaused ? tr("继续刷新") : tr("暂停刷新"),
            onPressed: () =>
                store.setConnectionsPaused(!store.connectionsPaused),
            icon: ui.GlyphIcon(
              store.connectionsPaused ? AppIcons.play : AppIcons.pause,
              size: 19,
            ),
          ),
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () =>
                unawaited(store.refreshConnections(showIndicator: true)),
          ),
        ],
        menuBuilder: (_) => _buildMenuItems,
      ),
      body: ListenableBuilder(
        listenable: store.connectionsRevision,
        builder: (context, _) => _buildBody(context, store),
      ),
    );
  }

  Widget _buildBody(BuildContext context, RouterStore store) {
    final data = store.connections;
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;

    if (data == null && store.loadingConnections) {
      return Padding(
        padding: EdgeInsets.only(top: topPad),
        child: const DashboardSkeletonList(),
      );
    }

    final summary = data?.summary ?? const ConnectionsSummary();
    final entries = data?.entries ?? const <ConnectionEntry>[];
    final isGraph = store.connViewMode == 'graph';

    if (store.maofanMissing) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, topPad + 12, 24, 24),
          child: DashboardCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                ui.GlyphIcon(
                  AppIcons.connections,
                  size: 28,
                  color: cs.onSurfaceVariant,
                ),
                Text(
                  tr("实时连接不可用"),
                  style: ui.AppTextStyle.headline.of(context),
                ),
                Text(
                  tr("实时连接与流向关系图依赖路由器端 MaoFan uBus 采集接口"),
                  textAlign: TextAlign.center,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ui.FloatingFootBar(
      bar: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            StatusPill(
              label: store.connectionsPaused ? tr("已暂停") : tr("实时 3s"),
              tone: store.connectionsPaused
                  ? StatusTone.warning
                  : StatusTone.success,
              showDot: true,
            ),
            Text(
              '${data?.matched ?? 0} / ${summary.total}',
              style: ui.AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .toTabular,
            ),
            ui.TonalButton(
              size: ui.TonalButtonSize.compact,
              glyph: store.connectionsPaused ? AppIcons.play : AppIcons.pause,
              label: store.connectionsPaused ? tr("继续") : tr("暂停"),
              onPressed: () =>
                  store.setConnectionsPaused(!store.connectionsPaused),
            ),
          ],
        ),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  DashboardCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        ui.ProportionBar(
                          segments: [
                            (value: summary.tcp, color: cs.primary),
                            (value: summary.udp, color: cs.success),
                            (value: summary.other, color: cs.warning),
                          ],
                        ),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: _ConnStatTile(
                                label: 'TCP',
                                value: '${summary.tcp}',
                                dotColor: cs.primary,
                              ),
                            ),
                            Expanded(
                              child: _ConnStatTile(
                                label: 'UDP',
                                value: '${summary.udp}',
                                dotColor: cs.success,
                              ),
                            ),
                            Expanded(
                              child: _ConnStatTile(
                                label: tr("其他"),
                                value: '${summary.other}',
                                dotColor: cs.warning,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  ui.SegmentedControl<String>(
                    nativeUIKit: true,
                    value: isGraph ? 'graph' : 'list',
                    segments: [
                      ('list', tr("连接列表")),
                      ('graph', tr("流向关系图")),
                    ],
                    onChanged: (v) =>
                        store.updateConnectionFilters(viewMode: v),
                  ),
                  if (!isGraph)
                    DashboardCard(
                    padding: const EdgeInsets.all(12),
                    radius: 24,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: ui.SegmentedControl<String>(
                                nativeUIKit: true,
                                value: store.connFilterProto,
                                segments: [
                                  ('all', tr("全部")),
                                  ('tcp', 'TCP'),
                                  ('udp', 'UDP'),
                                ],
                                onChanged: (v) =>
                                    store.updateConnectionFilters(proto: v),
                              ),
                            ),
                            if (store.connFilterState != 'all')
                              StatusPill(
                                label: store.connFilterState == 'established'
                                    ? tr("已建立")
                                    : tr("关闭中"),
                                tone: StatusTone.info,
                                onPressed: () => store.updateConnectionFilters(
                                  state: 'all',
                                ),
                              ),
                          ],
                        ),
                        if ((data?.devices ?? const []).isNotEmpty)
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              spacing: 6,
                              children: [
                                ui.Chip(
                                  label: tr("全部设备"),
                                  selected: store.connFilterIp.isEmpty,
                                  onPressed: () =>
                                      store.updateConnectionFilters(ip: ''),
                                ),
                                for (final dev in data!.devices.take(12))
                                  ui.Chip(
                                    label: '${dev.name} (${dev.count})',
                                    selected:
                                        store.connFilterIp ==
                                        (dev.isRouter ? '__router__' : dev.ip),
                                    onPressed: () {
                                      final key = dev.isRouter
                                          ? '__router__'
                                          : dev.ip;
                                      store.updateConnectionFilters(
                                        ip: store.connFilterIp == key
                                            ? ''
                                            : key,
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isGraph)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              sliver: SliverToBoxAdapter(
                child: ConnectionsFlowGraphView(
                  graph:
                      data?.graph ??
                      buildLocalConnectionsGraphFallback(
                        entries,
                        groupBy: store.connGraphGroupBy,
                        scope: store.connGraphScope,
                        weight: store.connGraphWeight,
                      ),
                  groupBy: store.connGraphGroupBy,
                  scope: store.connGraphScope,
                  weight: store.connGraphWeight,
                  onGroupByChanged: (v) =>
                      store.updateConnectionFilters(groupBy: v),
                  onScopeChanged: (v) =>
                      store.updateConnectionFilters(scope: v),
                  onWeightChanged: (v) =>
                      store.updateConnectionFilters(weight: v),
                  onInspectDevice: (ip) => store.updateConnectionFilters(
                    ip: ip,
                    q: '',
                    viewMode: 'list',
                  ),
                  onInspectTarget: (q) {
                    _searchCtrl.text = q;
                    _searchVisible.value = q.isNotEmpty;
                    store.updateConnectionFilters(
                      q: q,
                      viewMode: 'list',
                    );
                  },
                ),
              ),
            )
          else if (entries.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: DashboardCard(
                  padding: const EdgeInsets.symmetric(
                    vertical: 36,
                    horizontal: 20,
                  ),
                  child: Column(
                    spacing: 8,
                    children: [
                      ui.GlyphIcon(
                        AppIcons.connections,
                        size: 28,
                        color: cs.onSurfaceVariant,
                      ),
                      Text(
                        tr("暂无匹配连接"),
                        style: ui.AppTextStyle.subheadline
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              sliver: ui.SliverPrismList(
                itemCount: entries.length,
                gap: 8,
                estimatedItemExtent: 74,
                addAutomaticKeepAlives: false,
                itemBuilder: (context, index) => _ConnectionRow(
                  entry: entries[index],
                  onFilterDevice: (ip) =>
                      store.updateConnectionFilters(ip: ip),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ConnStatTile extends StatelessWidget {
  const _ConnStatTile({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  final String label;
  final String value;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardBlock(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      child: Row(
        spacing: 4,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          Text(
            label,
            style: ui.AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                style: ui.AppTextStyle.subheadline
                    .of(context, emphasized: true)
                    .toTabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionRow extends StatelessWidget {
  const _ConnectionRow({required this.entry, required this.onFilterDevice});

  final ConnectionEntry entry;
  final ValueChanged<String> onFilterDevice;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dst = entry.dstPort != null
        ? '${entry.dstIp}:${entry.dstPort}'
        : entry.dstIp;
    final src = entry.srcPort != null
        ? '${entry.srcIp}:${entry.srcPort}'
        : entry.srcIp;
    final stateTone = switch (entry.stateGroup) {
      'established' => StatusTone.success,
      'closing' => StatusTone.warning,
      _ => StatusTone.muted,
    };

    return ui.ContextMenuRegion(
      nativeMenuId: (entry.proto, src, dst),
      menuBuilder: (_) => [
        ui.PopupMenuItem(
          label: tr("复制目标地址"),
          glyph: ui.Glyphs.copy,
          onPressed: () => copyWithToast(context, tr("目标地址"), dst),
        ),
        ui.PopupMenuItem(
          label: tr("复制源地址"),
          glyph: ui.Glyphs.copy,
          onPressed: () => copyWithToast(context, tr("源地址"), src),
        ),
        ui.PopupMenuItem(
          label: tr("仅看该设备连接"),
          glyph: AppIcons.devices,
          onPressed: () =>
              onFilterDevice(entry.isRouter ? '__router__' : entry.srcIp),
        ),
      ],
      child: DashboardCard(
        radius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        onPressed: () => copyWithToast(context, tr("目标地址"), dst),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 5,
          children: [
            Row(
              spacing: 6,
              children: [
                ui.TonalChip(
                  label: entry.proto.toUpperCase(),
                  color: entry.proto == 'tcp'
                      ? cs.primaryContainer
                      : entry.proto == 'udp'
                      ? cs.successContainer
                      : ui.SurfaceLevel.inset.colorOf(cs),
                  foregroundColor: entry.proto == 'tcp'
                      ? cs.onPrimaryContainer
                      : entry.proto == 'udp'
                      ? cs.onSuccessContainer
                      : cs.onSurfaceVariant,
                ),
                if (entry.service != null)
                  Flexible(
                    flex: 0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: StatusPill(
                        label: entry.service!,
                        tone: StatusTone.muted,
                        compact: true,
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    entry.deviceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.footnote.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ),
                StatusPill(
                  label: entry.state,
                  tone: stateTone,
                  compact: true,
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$src → $dst',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .toTabular
                        .copyWith(
                          color: cs.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  entry.bytes > 0
                      ? '${FormatUtils.formatBytes(entry.bytes)} · ${entry.timeout}s'
                      : '${entry.timeout}s',
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
