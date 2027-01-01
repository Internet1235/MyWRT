import 'dart:async';

import 'package:flutter/foundation.dart';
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
import 'connections_view.dart';
import 'openclash/flclash_components.dart';
import 'package:maofan_router/ui/language.dart';

/// Shared client sort / status / category / Wi-Fi band filter menu items used
/// by both the Clients tab in `main.dart` and the standalone [ClientsPage].
List<ui.PopupMenuItem> buildClientFilterMenuItems(
  RouterStore store, {
  bool includeStatusAndDirection = false,
}) {
  return [
    ui.PopupMenuItem(
      label: tr("排序方式"),
      glyph: ui.Glyphs.sort,
      subItems: [
        for (final mode in ClientSortMode.values)
          ui.PopupMenuItem(
            label: tr("按{0}", [mode.label]),
            checked: store.clientSortMode == mode,
            onPressed: () => store.setClientSort(mode),
          ),
      ],
    ),
    if (includeStatusAndDirection) ...[
      ui.PopupMenuItem(
        label: tr("排序方向"),
        glyph: AppIcons.connections,
        subItems: [
          ui.PopupMenuItem(
            label: tr("降序（高到低）"),
            checked: !store.clientSortAsc,
            onPressed: () => store.setClientSortAsc(false),
          ),
          ui.PopupMenuItem(
            label: tr("升序（低到高）"),
            checked: store.clientSortAsc,
            onPressed: () => store.setClientSortAsc(true),
          ),
        ],
      ),
      ui.PopupMenuItem(
        label: tr("在线状态"),
        glyph: AppIcons.devices,
        section: const ui.PopupMenuSection(),
        subItems: [
          for (final s in [
            ('online', tr("在线设备")),
            ('offline', tr("离线设备")),
            ('all', tr("全部设备")),
          ])
            ui.PopupMenuItem(
              label: s.$2,
              checked: store.clientStatusFilter == s.$1,
              onPressed: () => store.setClientStatusFilter(s.$1),
            ),
        ],
      ),
    ],
    ui.PopupMenuItem(
      label: tr("按种类分组显示"),
      glyph: AppIcons.grid,
      section: const ui.PopupMenuSection(),
      checked: store.clientGroupByCategory,
      onPressed: () =>
          store.setClientGroupByCategory(!store.clientGroupByCategory),
    ),
    ui.PopupMenuItem(
      label: tr("设备种类"),
      glyph: AppIcons.devices,
      subItems: [
        ui.PopupMenuItem(
          label: tr("全部种类"),
          checked: store.clientCategoryFilter == 'all',
          onPressed: () => store.setClientCategoryFilter('all'),
        ),
        for (final c in FormatUtils.deviceIconChoices)
          if (c.$1 != 'auto')
            ui.PopupMenuItem(
              label: c.$2,
              checked: store.clientCategoryFilter == c.$1,
              onPressed: () => store.setClientCategoryFilter(c.$1),
            ),
      ],
    ),
    ui.PopupMenuItem(
      label: tr("接入方式 / 频段"),
      glyph: AppIcons.wifi,
      subItems: [
        for (final a in [
          ('all', tr("全部接入")),
          ('wifi', tr("全部无线 Wi-Fi")),
          ('2.4g', 'Wi-Fi 2.4 GHz'),
          ('5g', 'Wi-Fi 5 GHz'),
          ('6g', 'Wi-Fi 6 GHz'),
          ('wired', tr("有线 LAN")),
        ])
          ui.PopupMenuItem(
            label: a.$2,
            checked: store.clientAccessFilter == a.$1,
            onPressed: () => store.setClientAccessFilter(a.$1),
          ),
      ],
    ),
  ];
}

/// Both client menus use the same actions. The detail sheet's connection
/// caption and divider remain intentionally distinct from the list menu.
List<ui.PopupMenuItem> _buildClientActionMenuItems({
  required BuildContext context,
  required RouterStore store,
  required ClientInfo client,
  required String connectionLabel,
  required ValueChanged<String> onInspectConnections,
  required VoidCallback onWake,
  required VoidCallback onKick,
  bool divideWakeAction = false,
}) => [
  ui.PopupMenuItem(
    label: connectionLabel,
    glyph: AppIcons.connections,
    onPressed: () =>
        onInspectConnections(client.ip ?? client.ipv6 ?? client.mac),
  ),
  if (client.ip != null)
    ui.PopupMenuItem(
      label: tr("复制 IP"),
      glyph: ui.Glyphs.copy,
      onPressed: () => copyWithToast(context, 'IP', client.ip!),
    ),
  if (client.ipv6 != null)
    ui.PopupMenuItem(
      label: tr("复制 IPv6"),
      glyph: ui.Glyphs.copy,
      onPressed: () => copyWithToast(context, 'IPv6', client.ipv6!),
    ),
  ui.PopupMenuItem(
    label: tr("复制 MAC"),
    glyph: ui.Glyphs.copy,
    onPressed: () => copyWithToast(context, 'MAC', client.mac.toUpperCase()),
  ),
  ui.PopupMenuItem(
    label: tr("网络唤醒 (WoL)"),
    glyph: AppIcons.bolt,
    section: divideWakeAction ? const ui.PopupMenuSection() : null,
    onPressed: onWake,
  ),
  if (store.canKickWirelessClient(client))
    ui.PopupMenuItem(
      label: tr("断开无线"),
      glyph: AppIcons.power,
      danger: true,
      onPressed: onKick,
    ),
];

bool _matchesClientAccessFilter(ClientInfo c, String filter) {
  if (filter == 'all' || filter.isEmpty) return true;
  if (filter == 'wired') return !c.isWifi;
  if (!c.isWifi) return false;
  if (filter == 'wifi') return true;
  final hay = '${c.wireless?.band ?? ''} ${c.access} ${c.customAccess ?? ''}'
      .toLowerCase();
  return switch (filter) {
    '2.4g' => hay.contains('2.4'),
    '5g' => RegExp(r'(^|[^0-9])5(\s*g|ghz|$)').hasMatch(hay) || hay == '5g',
    '6g' => RegExp(r'(^|[^0-9])6(\s*g|ghz|$)').hasMatch(hay) || hay == '6g',
    _ => true,
  };
}

/// Secondary full-size Clients screen pushed from Home's "在线终端" Bento card,
/// ensuring native back navigation always returns directly to Home.
class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  final ValueNotifier<bool> _searchVisible = ValueNotifier(false);
  final TextEditingController _searchCtrl = TextEditingController();
  late final Listenable _barListenable = Listenable.merge([
    widget.store.clientsFilterRevision,
    _searchVisible,
  ]);

  @override
  void dispose() {
    _searchVisible.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _closeSearch() {
    if (_searchVisible.value) {
      _searchVisible.value = false;
      _searchCtrl.clear();
    }
    dismissKeyboardFocus();
  }

  void _toggleSearch() {
    final next = !_searchVisible.value;
    _searchVisible.value = next;
    if (!next) {
      _searchCtrl.clear();
      dismissKeyboardFocus();
    }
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
        title: Text(tr("在线终端")),
        searchOpen: _searchVisible,
        searchController: _searchCtrl,
        searchHint: tr("搜索设备、IP、MAC…"),
        onCloseSearch: _closeSearch,
        listenable: _barListenable,
        loading: store.busyNotifier,
        standaloneActions: [
          GlassCircleButton(
            tooltip: tr("搜索终端"),
            onPressed: _toggleSearch,
            icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
          ),
        ],
        pillActionsBuilder: (_) => [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () =>
                unawaited(store.refreshSnapshot(showIndicator: true)),
          ),
        ],
        menuBuilder: (_) => () => buildClientFilterMenuItems(store),
      ),
      body: ClientsView(
        store: store,
        bottomPadding: 34,
        searchVisible: _searchVisible,
        searchController: _searchCtrl,
      ),
    );
  }
}

class ClientsView extends StatefulWidget {
  const ClientsView({
    super.key,
    required this.store,
    this.controller,
    this.bottomPadding = 114,
    this.searchVisible,
    this.searchController,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final RouterStore store;
  final ScrollController? controller;
  final double bottomPadding;
  final ValueListenable<bool>? searchVisible;
  final TextEditingController? searchController;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<ClientsView> createState() => _ClientsViewState();
}

sealed class _GroupedClientSlot {
  const _GroupedClientSlot();
}

final class _GroupedCategoryHeaderSlot extends _GroupedClientSlot {
  const _GroupedCategoryHeaderSlot({
    required this.category,
    required this.count,
    required this.rate,
    required this.isFirstGroup,
  });

  final String category;
  final int count;
  final double rate;
  final bool isFirstGroup;
}

final class _GroupedClientRowSlot extends _GroupedClientSlot {
  const _GroupedClientRowSlot({
    required this.item,
    required this.iconKey,
    required this.isLastInGroup,
  });

  final ClientDisplayItem item;
  final String iconKey;
  final bool isLastInGroup;
}

class _ClientsViewState extends State<ClientsView> {
  bool _todayPeriod = false;
  late TabVisibilityListenable _viewListenable;

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [
      widget.store.snapshotRevision,
      widget.store.clientsFilterRevision,
      widget.store.appRevision,
      ?widget.searchVisible,
      ?widget.searchController,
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
  void didUpdateWidget(covariant ClientsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.searchVisible != widget.searchVisible ||
        oldWidget.searchController != widget.searchController ||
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

  void _openConnectionsFor(String ip) {
    dismissKeyboardFocus();
    Navigator.of(context).push(
      ui.CardPageRoute<void>(
        builder: (_) => ConnectionsPage(store: widget.store, initialIp: ip),
      ),
    );
  }

  void _openDetail(ClientDisplayItem item) {
    dismissKeyboardFocus();
    ui.showSheet<void>(
      context: context,
      builder: (_) => _ClientDetailSheet(
        store: widget.store,
        item: item,
        onInspectConnections: (ip) {
          Navigator.of(context).pop();
          _openConnectionsFor(ip);
        },
      ),
    );
  }

  Future<void> _kickQuick(ClientInfo c) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("断开无线"),
      message: tr("将 {0} 暂时移出无线网络？", [c.name]),
      confirmLabel: tr("断开"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final res = await widget.store.kickClient(c);
    if (mounted) showActionToast(context, res);
  }

  Future<void> _wakeQuick(ClientInfo c) async {
    final res = await widget.store.wakeClient(c);
    if (mounted) showActionToast(context, res);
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
        if (store.maofanMissing) {
          return ListView(
            controller: widget.controller,
            padding: EdgeInsets.fromLTRB(
              16,
              topPad + 8,
              16,
              widget.bottomPadding,
            ),
            children: [
              DashboardCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    CardSectionTitle(
                      title: tr("终端管理不可用"),
                      glyph: AppIcons.devices,
                    ),
                    Text(
                      tr("终端列表、单设备流量、设备编辑和静态 IP 绑定需要路由器提供 MaoFan 接口。"),
                      style: ui.AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _ManualWake(store: store),
            ],
          );
        }
        final periodLabel = FormatUtils.accountingPeriodLabel(snap?.accounting.period);
        final statusFilter = store.clientStatusFilter;
        final accessFilter = store.clientAccessFilter;
        final categoryFilter = store.clientCategoryFilter;
        final groupByCategory = store.clientGroupByCategory;
        final sortBy = store.clientSortMode;
        final sortDesc = !store.clientSortAsc;

        final List<ClientDisplayItem> allItems;
        if (statusFilter == 'all') {
          final onlineItems = store.buildClientItems(
            online: true,
            sortBy: sortBy,
            descending: sortDesc,
            todayPeriod: _todayPeriod,
          );
          final offlineItems = store.buildClientItems(
            online: false,
            sortBy: sortBy,
            descending: sortDesc,
            todayPeriod: _todayPeriod,
          );
          allItems = [...onlineItems, ...offlineItems];
        } else {
          allItems = store.buildClientItems(
            online: statusFilter != 'offline',
            sortBy: sortBy,
            descending: sortDesc,
            todayPeriod: _todayPeriod,
          );
        }

        final q = (widget.searchVisible?.value ?? false)
            ? (widget.searchController?.text.trim().toLowerCase() ?? '')
            : '';
        // Base list filtered by access + search query (used for category counts).
        final baseMatched = allItems.where((item) {
          final c = item.client;
          if (!_matchesClientAccessFilter(c, accessFilter)) return false;
          if (q.isEmpty) return true;
          return c.name.toLowerCase().contains(q) ||
              c.hostname.toLowerCase().contains(q) ||
              c.mac.toLowerCase().contains(q) ||
              (c.ip?.toLowerCase().contains(q) ?? false) ||
              (c.ipv6?.toLowerCase().contains(q) ?? false) ||
              c.access.toLowerCase().contains(q);
        }).toList();

        // Single-pass category resolution & bucketing (avoids repeated regex matching).
        final bucketsByCategory = <String, List<ClientDisplayItem>>{};
        final iconKeyByMac = <String, String>{};
        for (final item in baseMatched) {
          final key = FormatUtils.resolveDeviceIconKey(item.client);
          iconKeyByMac[item.client.mac] = key;
          (bucketsByCategory[key] ??= <ClientDisplayItem>[]).add(item);
        }
        final orderedCategories = <String>[
          for (final choice in FormatUtils.deviceIconChoices)
            if (choice.$1 != 'auto' &&
                bucketsByCategory.containsKey(choice.$1))
              choice.$1,
        ];
        for (final extraKey in bucketsByCategory.keys) {
          if (!orderedCategories.contains(extraKey)) {
            orderedCategories.add(extraKey);
          }
        }
        if (categoryFilter != 'all' &&
            !orderedCategories.contains(categoryFilter)) {
          orderedCategories.add(categoryFilter);
        }

        final filtered = categoryFilter == 'all'
            ? baseMatched
            : (bucketsByCategory[categoryFilter] ?? const <ClientDisplayItem>[]);

        // Flatten grouped view into lazy SliverList slots (zero offscreen widget builds).
        final List<_GroupedClientSlot> groupedSlots;
        if (groupByCategory && categoryFilter == 'all' && filtered.isNotEmpty) {
          groupedSlots = <_GroupedClientSlot>[];
          var groupIndex = 0;
          for (final cat in orderedCategories) {
            final catItems = bucketsByCategory[cat];
            if (catItems == null || catItems.isEmpty) continue;
            var catRate = 0.0;
            for (final it in catItems) {
              catRate += it.totalRate;
            }
            groupedSlots.add(
              _GroupedCategoryHeaderSlot(
                category: cat,
                count: catItems.length,
                rate: catRate,
                isFirstGroup: groupIndex == 0,
              ),
            );
            for (var i = 0; i < catItems.length; i++) {
              groupedSlots.add(
                _GroupedClientRowSlot(
                  item: catItems[i],
                  iconKey: cat,
                  isLastInGroup: i == catItems.length - 1,
                ),
              );
            }
            groupIndex++;
          }
        } else {
          groupedSlots = const [];
        }

        final onlineCount = snap?.clients.length ?? 0;
        final offlineCount = snap?.offlineClients.length ?? 0;
        final nowSec =
            snap?.time ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);

        return CustomScrollView(
          controller: widget.controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            flex: 3,
                            child: ui.SegmentedControl<String>(
                              value: statusFilter == 'all'
                                  ? 'online'
                                  : statusFilter,
                              segments: [
                                ('online', tr("在线 {0}", [onlineCount])),
                                ('offline', tr("离线 {0}", [offlineCount])),
                              ],
                              onChanged: (v) {
                                dismissKeyboardFocus();
                                store.setClientStatusFilter(v);
                              },
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: ui.SegmentedControl<bool>(
                              value: _todayPeriod,
                              segments: [
                                (true, tr("今日")),
                                (false, periodLabel),
                              ],
                              onChanged: (v) {
                                dismissKeyboardFocus();
                                setState(() => _todayPeriod = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      // Device Category quick filter & grouping strip
                      if (orderedCategories.isNotEmpty)
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              _DeviceCategoryPill(
                                label: tr("分组"),
                                glyph: AppIcons.grid,
                                accent: cs.primary,
                                selected: groupByCategory,
                                onTap: () {
                                  dismissKeyboardFocus();
                                  store.setClientGroupByCategory(
                                    !groupByCategory,
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              _DeviceCategoryPill(
                                label: tr("全部 {0}", [baseMatched.length]),
                                selected: categoryFilter == 'all',
                                accent: cs.primary,
                                onTap: () {
                                  dismissKeyboardFocus();
                                  store.setClientCategoryFilter('all');
                                },
                              ),
                              for (final cat in orderedCategories) ...[
                                const SizedBox(width: 6),
                                _DeviceCategoryPill(
                                  label:
                                      '${FormatUtils.deviceCategoryLabel(cat)} ${bucketsByCategory[cat]?.length ?? 0}',
                                  glyph: AppIcons.forDeviceCategory(cat),
                                  accent: AppIcons.colorForDeviceCategory(
                                    cat,
                                    cs,
                                  ),
                                  selected: categoryFilter == cat,
                                  onTap: () {
                                    dismissKeyboardFocus();
                                    store.setClientCategoryFilter(
                                      categoryFilter == cat ? 'all' : cat,
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      if (accessFilter != 'all' ||
                          statusFilter == 'all' ||
                          categoryFilter != 'all' ||
                          store.clientSortMode != ClientSortMode.rate ||
                          store.clientSortAsc)
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            StatusPill(
                              label:
                                  tr("按{0} {1}", [sortBy.label, sortDesc ? '↓' : '↑']),
                              tone: StatusTone.info,
                              compact: true,
                              onPressed: () {
                                dismissKeyboardFocus();
                                store.setClientSortAsc(!store.clientSortAsc);
                              },
                            ),
                            if (categoryFilter != 'all')
                              StatusPill(
                                label:
                                    tr("种类: {0} ×", [FormatUtils.deviceCategoryLabel(categoryFilter)]),
                                color: AppIcons.colorForDeviceCategory(
                                  categoryFilter,
                                  cs,
                                ),
                                compact: true,
                                onPressed: () =>
                                    store.setClientCategoryFilter('all'),
                              ),
                            if (accessFilter != 'all')
                              StatusPill(
                                label:
                                    '${FormatUtils.formatClientAccessFilterLabel(accessFilter)} ×',
                                tone: StatusTone.success,
                                compact: true,
                                onPressed: () =>
                                    store.setClientAccessFilter('all'),
                              ),
                            if (statusFilter == 'all')
                              StatusPill(
                                label: tr("含离线设备"),
                                tone: StatusTone.muted,
                                compact: true,
                                onPressed: () =>
                                    store.setClientStatusFilter('online'),
                              ),
                          ],
                        ),
                      if (snap != null &&
                          snap.features.offload.hasBypassAccel &&
                          !store.offloadNoticeDismissed)
                        DashboardBlock(
                          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                          child: Row(
                            spacing: 8,
                            children: [
                              ui.GlyphIcon(
                                AppIcons.bolt,
                                size: 15,
                                color: cs.primary,
                              ),
                              Expanded(
                                child: Text(
                                  tr("已开启{0}，部分加速流量可能绕过内核统计，导致实时速率或单设备流量偏低/偏高。", [snap.features.offload.mode == 'sfe' ? tr("SFE 快速转发") : tr("硬件流卸载")]),
                                  style: ui.AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(color: cs.onSurfaceVariant),
                                ),
                              ),
                              RowIconButton(
                                tooltip: tr("关闭提示"),
                                onPressed: store.dismissOffloadNotice,
                                icon: ui.GlyphIcon(
                                  ui.Glyphs.close,
                                  size: 14,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (filtered.isEmpty)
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
                            AppIcons.devices,
                            size: 28,
                            color: cs.onSurfaceVariant,
                          ),
                          Text(
                            q.isNotEmpty
                                ? tr("未找到「{0}」", [q])
                                : (statusFilter != 'offline'
                                      ? tr("暂无在线终端")
                                      : tr("暂无离线记录")),
                            style: ui.AppTextStyle.subheadline
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (groupByCategory && categoryFilter == 'all')
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    widget.bottomPadding,
                  ),
                  sliver: SliverList.builder(
                    itemCount: groupedSlots.length,
                    addAutomaticKeepAlives: false,
                    itemBuilder: (context, index) {
                      final slot = groupedSlots[index];
                      switch (slot) {
                        case _GroupedCategoryHeaderSlot():
                          final catColor = AppIcons.colorForDeviceCategory(
                            slot.category,
                            cs,
                          );
                          return Padding(
                            padding: EdgeInsets.only(
                              top: slot.isFirstGroup ? 0 : 14,
                              bottom: 8,
                              left: 4,
                              right: 4,
                            ),
                            child: Row(
                              spacing: 8,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: ShapeDecoration(
                                    color: catColor.withValues(alpha: 0.16),
                                    shape: ui.AppShape.all(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: ui.GlyphIcon(
                                    AppIcons.forDeviceCategory(slot.category),
                                    size: 13,
                                    color: catColor,
                                  ),
                                ),
                                Text(
                                  FormatUtils.deviceCategoryLabel(
                                    slot.category,
                                  ),
                                  style: ui.AppTextStyle.subheadline.of(
                                    context,
                                    emphasized: true,
                                  ),
                                ),
                                StatusPill(
                                  label: tr("{0} 台", [slot.count]),
                                  tone: StatusTone.muted,
                                  compact: true,
                                ),
                                const Spacer(),
                                if (slot.rate > 1024)
                                  Text(
                                    FormatUtils.formatRate(slot.rate),
                                    style: ui.AppTextStyle.caption1
                                        .of(context, emphasized: true)
                                        .toTabular
                                        .copyWith(color: catColor),
                                  ),
                              ],
                            ),
                          );
                        case _GroupedClientRowSlot():
                          return Padding(
                            padding: EdgeInsets.only(
                              bottom: slot.isLastInGroup ? 0 : 8,
                            ),
                            child: _buildClientRowWithMenu(
                              context,
                              slot.item,
                              nowSec,
                              iconKey: slot.iconKey,
                            ),
                          );
                      }
                    },
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    widget.bottomPadding,
                  ),
                  sliver: ui.SliverPrismList(
                    itemCount: filtered.length,
                    gap: 10,
                    estimatedItemExtent: 74,
                    addAutomaticKeepAlives: false,
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      return _buildClientRowWithMenu(
                        context,
                        item,
                        nowSec,
                        iconKey: iconKeyByMac[item.client.mac],
                      );
                    },
                  ),
                ),
            ],
          );
        },
      );
  }

  Widget _buildClientRowWithMenu(
    BuildContext context,
    ClientDisplayItem item,
    int nowSec, {
    String? iconKey,
  }) {
    final c = item.client;
    return ui.ContextMenuRegion(
      nativeMenuId: c.mac,
      menuBuilder: (_) => _buildClientActionMenuItems(
        context: context,
        store: widget.store,
        client: c,
        connectionLabel: tr("实时连接"),
        onInspectConnections: _openConnectionsFor,
        onWake: () => unawaited(_wakeQuick(c)),
        onKick: () => unawaited(_kickQuick(c)),
      ),
      child: _ClientRow(
        item: item,
        iconKey: iconKey,
        todayMode: _todayPeriod,
        nowSec: nowSec,
        onTap: () => _openDetail(item),
      ),
    );
  }
}

class _DeviceCategoryPill extends StatelessWidget {
  const _DeviceCategoryPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.glyph,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final ui.Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final fill = selected
        ? accent
        : ui.SurfaceLevel.card.colorOf(cs);
    final fg = selected ? const Color(0xFFFFFFFF) : cs.onSurface;
    return ui.PressSurface(
      fill: fill,
      shape: ui.AppShape.full,
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            if (glyph != null)
              ui.GlyphIcon(
                glyph!,
                size: 14,
                color: selected ? fg : accent,
              ),
            Text(
              label,
              style: ui.AppTextStyle.caption1
                  .of(context, emphasized: selected)
                  .copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClientRow extends StatelessWidget {
  const _ClientRow({
    required this.item,
    this.iconKey,
    required this.todayMode,
    required this.nowSec,
    required this.onTap,
  });

  final ClientDisplayItem item;
  final String? iconKey;
  final bool todayMode;
  final int nowSec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final c = item.client;
    final resolvedIconKey = iconKey ?? FormatUtils.resolveDeviceIconKey(c);
    final catColor = AppIcons.colorForDeviceCategory(resolvedIconKey, cs);
    final totals = todayMode ? item.todayTotals : item.periodTotals;

    return DashboardCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      onPressed: onTap,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: ShapeDecoration(
              color: c.online
                  ? catColor.withValues(alpha: 0.16)
                  : ui.SurfaceLevel.block.colorOf(cs),
              shape: ui.AppShape.all(14),
            ),
            alignment: Alignment.center,
            child: ui.GlyphIcon(
              AppIcons.forDeviceCategory(resolvedIconKey),
              size: 21,
              color: c.online ? catColor : cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                    if (c.dhcpStatic)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tr("静态"),
                          style: ui.AppTextStyle.caption2
                              .of(context, emphasized: true)
                              .copyWith(color: catColor),
                        ),
                      ),
                  ],
                ),
                Text(
                  '${c.ip ?? c.ipv6 ?? c.mac} · ${FormatUtils.formatClientAccessShort(c)}',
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
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 4,
            children: [
              if (c.online) ...[
                Text(
                  item.totalRate > 0
                      ? '↓ ${FormatUtils.formatRate(item.rxRate)}'
                      : FormatUtils.formatBytes(totals.total),
                  style: ui.AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(
                        color: item.totalRate > 0 ? cs.primary : cs.onSurface,
                      ),
                ),
                Text(
                  item.totalRate > 0
                      ? '↑ ${FormatUtils.formatRate(item.txRate)}'
                      : (c.conns > 0 ? tr("{0} 连接", [c.conns]) : tr("在线")),
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ] else ...[
                Text(
                  FormatUtils.formatBytes(totals.total),
                  style: ui.AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .toTabular,
                ),
                Text(
                  FormatUtils.formatLastSeen(c.lastSeen, nowSec),
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ClientDetailSheet extends StatefulWidget {
  const _ClientDetailSheet({
    required this.store,
    required this.item,
    required this.onInspectConnections,
  });

  final RouterStore store;
  final ClientDisplayItem item;
  final ValueChanged<String> onInspectConnections;

  @override
  State<_ClientDetailSheet> createState() => _ClientDetailSheetState();
}

class _ClientDetailSheetState extends State<_ClientDetailSheet> {
  bool _chart7d = true;
  bool _editingMeta = false;
  bool _editingStatic = false;
  bool _saving = false;

  late final TextEditingController _nameCtrl;
  late String _selectedIcon;
  late String _selectedAccess;

  StaticIpResponse? _staticIp;
  bool _loadingStatic = true;
  bool _staticLoadFailed = false;
  bool get _invalidStaticHostname =>
      !FormatUtils.isValidDhcpHostname(_staticNameCtrl.text.trim());
  String _defaultStaticHostname() =>
      FormatUtils.staticIpHostname(widget.item.client, null);
  late final TextEditingController _staticIpCtrl;
  late final TextEditingController _staticNameCtrl;
  late final TextEditingController _staticDnsCtrl;
  String _gwMode = 'inherit';
  String _dnsMode = 'inherit';

  @override
  void initState() {
    super.initState();
    final c = widget.item.client;
    _nameCtrl = TextEditingController(text: c.customName ?? c.name);
    _selectedIcon = c.icon ?? 'auto';
    _selectedAccess = c.customAccess ?? 'auto';
    _staticIpCtrl = TextEditingController(text: c.ip ?? '');
    _staticNameCtrl = TextEditingController(text: _defaultStaticHostname());
    _staticDnsCtrl = TextEditingController();
    _loadStaticIp();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _staticIpCtrl.dispose();
    _staticNameCtrl.dispose();
    _staticDnsCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStaticIp() async {
    setState(() {
      _loadingStatic = true;
      _staticLoadFailed = false;
    });
    try {
      final res = await widget.store.loadStaticIp(widget.item.client.mac);
      if (!mounted) return;
      setState(() {
        _loadingStatic = false;
        _staticLoadFailed = !res.ok;
        if (!res.ok) {
          _staticIp = null;
          _editingStatic = false;
          return;
        }
        _staticIp = res;
        // For existing bindings, including an intentionally blank name,
        // preserve the authoritative backend values. Invalid legacy names
        // stay visible so the user can explicitly correct or clear them.
        _staticIpCtrl.text = res.binding.bound
            ? res.binding.ip
            : (widget.item.client.ip ?? '');
        _staticNameCtrl.text =
            FormatUtils.staticIpHostname(widget.item.client, res.binding);
        _gwMode = res.binding.gatewayMode;
        _dnsMode = res.binding.dnsMode;
        _staticDnsCtrl.text = res.binding.dns;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loadingStatic = false;
        _staticLoadFailed = true;
        _staticIp = null;
        _editingStatic = false;
      });
    }
  }

  Future<void> _saveMeta() async {
    setState(() => _saving = true);
    final res = await widget.store.saveDeviceMeta(
      mac: widget.item.client.mac,
      name: _nameCtrl.text.trim(),
      icon: _selectedIcon,
      access: _selectedAccess,
    );
    if (mounted) {
      setState(() {
        _saving = false;
        if (res.ok) _editingMeta = false;
      });
      showActionToast(context, res);
    }
  }

  Future<void> _saveStatic(String action) async {
    if (_staticIp == null || _loadingStatic || _saving) return;
    if (action == 'save' && _invalidStaticHostname) {
      setState(() {});
      return;
    }
    setState(() => _saving = true);
    final res = await widget.store.saveStaticIp(
      mac: widget.item.client.mac,
      action: action,
      ip: _staticIpCtrl.text.trim(),
      name: _staticNameCtrl.text.trim(),
      gatewayMode: _gwMode,
      dnsMode: _dnsMode,
      dns: _staticDnsCtrl.text.trim(),
    );
    if (mounted) {
      setState(() => _saving = false);
      showActionToast(context, res);
      if (res.ok) {
        setState(() => _editingStatic = false);
        await _loadStaticIp();
      }
    }
  }

  Future<void> _kick() async {
    final c = widget.item.client;
    final ok = await showConfirmDialog(
      context,
      title: tr("断开无线"),
      message: tr("确认断开 {0} 的无线连接？", [c.name]),
      confirmLabel: tr("断开"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final res = await widget.store.kickClient(c);
    if (mounted) showActionToast(context, res);
  }

  Future<void> _wake() async {
    final res = await widget.store.wakeClient(widget.item.client);
    if (mounted) showActionToast(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final c = widget.item.client;
    final w = c.wireless;
    final iconKey = FormatUtils.resolveDeviceIconKey(c);
    final snap = widget.store.snapshot;
    final dates = (snap?.accounting.dailyDates ?? const [])
        .map((d) => d.length >= 10 ? d.substring(5) : d)
        .toList();
    final rxHist = widget.item.liveHistory.map((e) => e.rx).toList();
    final txHist = widget.item.liveHistory.map((e) => e.tx).toList();

    final catColor = AppIcons.colorForDeviceCategory(iconKey, cs);

    return FlClashSheetScaffold(
      title: c.name,
      fuseMenuInPill: true,
      pillActions: [
        ui.IconButton(
          tooltip: _editingMeta ? tr("收起编辑") : tr("编辑名称、接入方式与图标"),
          onPressed: () => setState(() => _editingMeta = !_editingMeta),
          icon: const ui.GlyphIcon(AppIcons.edit, size: 19),
        ),
      ],
      menuItemsBuilder: () => _buildClientActionMenuItems(
        context: context,
        store: widget.store,
        client: c,
        connectionLabel: tr("查看实时连接"),
        onInspectConnections: widget.onInspectConnections,
        onWake: _wake,
        onKick: _kick,
        divideWakeAction: true,
      ),
      children: [
        DashboardCard(
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                spacing: 12,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: ShapeDecoration(
                      color: catColor.withValues(alpha: 0.16),
                      shape: ui.AppShape.all(15),
                    ),
                    alignment: Alignment.center,
                    child: ui.GlyphIcon(
                      AppIcons.forDeviceCategory(iconKey),
                      size: 22,
                      color: catColor,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          c.hostname.isNotEmpty && c.hostname != c.name
                              ? '${c.name} (${c.hostname})'
                              : FormatUtils.formatClientAccessShort(c),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          c.mac.toUpperCase(),
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .toTabular
                              .copyWith(
                                color: cs.onSurfaceVariant,
                                fontFamily: 'monospace',
                              ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: c.online ? tr("在线") : tr("离线"),
                    tone: c.online ? StatusTone.success : StatusTone.muted,
                    showDot: true,
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (c.ip != null)
                    StatusPill(
                      label: c.ip!,
                      tone: StatusTone.info,
                      onPressed: () => copyWithToast(context, 'IPv4', c.ip!),
                    ),
                  StatusPill(
                    label: FormatUtils.formatClientAccessShort(c),
                    tone: StatusTone.muted,
                  ),
                  if (c.ipv6 != null)
                    StatusPill(
                      label: c.ipv6!,
                      tone: StatusTone.muted,
                      onPressed: () => copyWithToast(context, 'IPv6', c.ipv6!),
                    ),
                ],
              ),
            ],
          ),
        ),

          if (_editingMeta) ...[
            const SizedBox(height: 12),
            DashboardBlock(
              padding: const EdgeInsets.all(14),
              child: ui.FilledInputTheme(
                borderRadius: ui.AppRadius.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    SheetFieldLabel(tr("设备名称")),
                    ui.TextField(
                      controller: _nameCtrl,
                      decoration: ui.InputDecoration(hintText: tr("留空恢复默认主机名")),
                    ),
                    SheetFieldLabel(tr("接入方式")),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (k, label) in FormatUtils.deviceAccessChoices)
                          ui.Chip(
                            label: label,
                            selected: _selectedAccess == k,
                            onPressed: () =>
                                setState(() => _selectedAccess = k),
                          ),
                      ],
                    ),
                    SheetFieldLabel(tr("设备图标")),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (k, label) in FormatUtils.deviceIconChoices)
                          ui.Chip(
                            label: label,
                            selected: _selectedIcon == k,
                            onPressed: () => setState(() => _selectedIcon = k),
                          ),
                      ],
                    ),
                    ui.FilledButton(
                      onPressed: _saving ? null : _saveMeta,
                      child: Text(_saving ? tr("保存中…") : tr("保存")),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Traffic chart
          DashboardBlock(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr("今日 {0} · 7天 {1}", [FormatUtils.formatBytes(widget.item.todayTotals.total), FormatUtils.formatBytes(widget.item.periodTotals.total)]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    SizedBox(
                      width: 112,
                      child: ui.SegmentedControl<bool>(
                        value: _chart7d,
                        segments: [(false, tr("实时")), (true, tr("7天"))],
                        onChanged: (v) => setState(() => _chart7d = v),
                      ),
                    ),
                  ],
                ),
                if (_chart7d)
                  DualBarChart(
                    buckets: widget.item.daily7,
                    labels: dates,
                    highlightIndex: widget.item.daily7.isNotEmpty
                        ? widget.item.daily7.length - 1
                        : null,
                    height: 104,
                  )
                else
                  DualTrafficChart(
                    rxValues: rxHist,
                    txValues: txHist,
                    revision: rxHist.length,
                    capacity: 24,
                    height: 104,
                  ),
              ],
            ),
          ),

          if (w != null) ...[
            const SizedBox(height: 12),
            BentoTwoColumn(
              gap: 10,
              left: DashboardBlock(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      tr("信号"),
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    Text(
                      w.signal != null ? '${w.signal} dBm' : '--',
                      style: ui.AppTextStyle.headline.of(context).toTabular,
                    ),
                    Text(
                      FormatUtils.describeSignal(w.signal).label,
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              right: DashboardBlock(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      tr("规格 / 速率"),
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    Text(
                      '${w.txRate?.toStringAsFixed(0) ?? '--'}/${w.rxRate?.toStringAsFixed(0) ?? '--'} Mbps',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .toTabular,
                    ),
                    Text(
                      [
                        w.wifiGen ?? w.band,
                        if (w.mhz != null) '${w.mhz}MHz',
                        if (w.nss != null) '${w.nss}x${w.nss}',
                      ].join(' · '),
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
          ],

          const SizedBox(height: 12),
          DashboardBlock(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr("静态 IP"),
                            style: ui.AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            _loadingStatic
                                ? tr("读取中…")
                                : _staticLoadFailed
                                    ? tr("读取静态 IP 失败")
                                    : (_staticIp?.binding.bound == true
                                      ? _staticIp!.binding.ip
                                      : tr("动态 DHCP")),
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .toTabular
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    ui.TonalButton(
                      label: _staticLoadFailed ? tr("重试") : _editingStatic ? tr("收起") : tr("配置"),
                      size: ui.TonalButtonSize.compact,
                      onPressed: _loadingStatic || _saving
                          ? null
                          : _staticLoadFailed
                              ? _loadStaticIp
                              : () => setState(
                              () => _editingStatic = !_editingStatic,
                            ),
                    ),
                  ],
                ),
                if (_editingStatic)
                  ui.FilledInputTheme(
                    borderRadius: ui.AppRadius.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        ui.TextField(
                          controller: _staticIpCtrl,
                          decoration: ui.InputDecoration(
                            hintText: tr("静态 IP"),
                          ),
                        ),
                        ui.TextField(
                          controller: _staticNameCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: ui.InputDecoration(
                            hintText: tr("主机名（可选）"),
                            errorText: _invalidStaticHostname
                                ? tr("主机名仅限 1–63 位英文字母、数字或短横线，不能以短横线开头或结尾；也可留空")
                                : null,
                            errorMaxLines: 3,
                          ),
                        ),
                        if (_staticIp?.dgEnabled == true) ...[
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ui.Chip(
                                label: tr("默认网关"),
                                selected: _gwMode == 'inherit',
                                onPressed: () =>
                                    setState(() => _gwMode = 'inherit'),
                              ),
                              for (final p in _staticIp!.presets)
                                ui.Chip(
                                  label: p.label,
                                  selected: _gwMode == p.id,
                                  onPressed: () =>
                                      setState(() => _gwMode = p.id),
                                ),
                            ],
                          ),
                          ui.TextField(
                            controller: _staticDnsCtrl,
                            decoration: ui.InputDecoration(
                              hintText: tr("自定义 DNS（可选）"),
                            ),
                          ),
                        ],
                        Row(
                          spacing: 8,
                          children: [
                            if (_staticIp?.binding.bound == true)
                              Expanded(
                                child: ui.OutlinedButton(
                                  onPressed: _saving
                                      ? null
                                      : () => _saveStatic('delete'),
                                  child: Text(tr("解除")),
                                ),
                              ),
                            Expanded(
                              child: ui.FilledButton(
                                onPressed: _saving || _invalidStaticHostname
                                    ? null
                                    : () => _saveStatic('save'),
                                child: Text(_saving ? tr("应用中…") : tr("保存")),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ui.TonalButton(
                label: tr("实时连接"),
                glyph: AppIcons.connections,
                size: ui.TonalButtonSize.section,
                onPressed: () =>
                    widget.onInspectConnections(c.ip ?? c.ipv6 ?? c.mac),
              ),
              ui.TonalButton(
                label: tr("唤醒 (WoL)"),
                glyph: AppIcons.bolt,
                size: ui.TonalButtonSize.section,
                onPressed: _wake,
              ),
              if (widget.store.canKickWirelessClient(c))
                ui.TonalButton(
                  label: tr("断开无线"),
                  glyph: AppIcons.power,
                  size: ui.TonalButtonSize.section,
                  onPressed: _kick,
                ),
            ],
          ),
      ],
    );
  }
}

class _ManualWake extends StatefulWidget {
  const _ManualWake({required this.store});
  final RouterStore store;

  @override
  State<_ManualWake> createState() => _ManualWakeState();
}

class _ManualWakeState extends State<_ManualWake> {
  final mac = TextEditingController();
  final iface = TextEditingController(text: 'br-lan');
  bool sending = false;

  @override
  void dispose() {
    mac.dispose();
    iface.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (sending) return;
    setState(() => sending = true);
    try {
      await widget.store.client.wakeOnLan(
        mac.text.trim().replaceAll('-', ':'),
        iface: iface.text.trim().isEmpty ? 'br-lan' : iface.text.trim(),
      );
      if (mounted) showToast(context, tr('已发送唤醒包'), level: ui.BannerLevel.success);
    } catch (error) {
      if (mounted) showToast(context, error.toString(), level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => DashboardCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        CardSectionTitle(title: tr('网络唤醒 (WoL)')),
        SheetFieldLabel(tr('MAC 地址')),
        ui.TextField(controller: mac, decoration: const ui.InputDecoration(hintText: '00:11:22:33:44:55')),
        SheetFieldLabel(tr('网络接口')),
        ui.TextField(controller: iface),
        ui.TonalButton(label: tr('唤醒 (WoL)'), onPressed: sending ? null : send),
      ],
    ),
  );
}
