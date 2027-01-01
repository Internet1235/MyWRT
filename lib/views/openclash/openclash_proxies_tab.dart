import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/perf_utils.dart';
import 'openclash_icon_library.dart';
import 'openclash_sheets.dart';

import 'package:maofan_router/ui/language.dart';

Future<void> _showGroupActions(
  BuildContext context,
  OpenClashController ctrl,
  MihomoProxyNode group,
) async {
  unawaited(HapticFeedback.mediumImpact());
  final pinned = ctrl.isGroupPinned(group.name);
  final action = await ui.showSheet<String>(
    context: context,
    builder: (sheetContext) => FlClashSheetScaffold(
      title: group.name,
      children: [
        ui.TonalButton(
          label: pinned ? tr("取消置顶") : tr("置顶代理组"),
          glyph: ui.Glyphs.pin,
          size: ui.TonalButtonSize.section,
          onPressed: () => Navigator.of(sheetContext).pop('pin'),
        ),
        const SizedBox(height: 10),
        ui.TonalButton(
          label: tr("更换图标"),
          glyph: AppIcons.palette,
          size: ui.TonalButtonSize.section,
          onPressed: () => Navigator.of(sheetContext).pop('icon'),
        ),
      ],
    ),
  );
  if (!context.mounted || ctrl.isDisposed) return;
  if (action == 'pin') {
    await ctrl.toggleGroupPin(group.name);
  } else if (action == 'icon') {
    await showProxyGroupIconPickerSheet(context, ctrl, group);
  }
}

/// Tab 1: FlClash & Zashboard Proxies & Split-Routing Panel.
///
/// Defaults to collapsible vertical grouped list (`ProxyViewStyle.expanded`) so
/// routers with 40+ strategy groups can jump to any group without endless
/// horizontal swiping; also supports FlClash horizontal capsule tabs with a
/// searchable quick-jump picker sheet.
class OpenClashProxiesTab extends StatefulWidget {
  const OpenClashProxiesTab({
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
  State<OpenClashProxiesTab> createState() => OpenClashProxiesTabState();
}

class OpenClashProxiesTabState extends State<OpenClashProxiesTab> {
  final Set<String> _expandedGroups = {};
  final GlobalKey _selectedNodeKey = GlobalKey();
  late TabVisibilityListenable _viewListenable;

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [
      widget.ctrl.statusRevision,
      widget.ctrl.proxiesRevision,
      widget.ctrl.testingGroups,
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
  void didUpdateWidget(covariant OpenClashProxiesTab oldWidget) {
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

  /// Expands all strategy groups in grouped-list mode.
  void expandAll() {
    final groups = widget.ctrl.orderedGroups;
    setState(() {
      _expandedGroups
        ..clear()
        ..addAll(groups.map((g) => g.name));
    });
  }

  /// Collapses all strategy groups in grouped-list mode.
  void collapseAll() {
    setState(() {
      _expandedGroups.clear();
    });
  }

  /// Scrolls smoothly to the currently selected proxy card (FlClash `滚动到已选`).
  void scrollToSelected() {
    final ctx = _selectedNodeKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: 0.35,
      );
      return;
    }
    final ctrl = widget.ctrl;
    final groups = ctrl.orderedGroups;
    if (groups.isEmpty) return;
    final active = groups.firstWhere(
      (g) => g.name == ctrl.selectedGroupName,
      orElse: () => groups.first,
    );
    if (ctrl.proxyViewStyle == ProxyViewStyle.expanded &&
        !_expandedGroups.contains(active.name)) {
      setState(() => _expandedGroups.add(active.name));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nextCtx = _selectedNodeKey.currentContext;
        if (nextCtx != null) {
          Scrollable.ensureVisible(
            nextCtx,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            alignment: 0.35,
          );
        }
      });
      return;
    }
    final children = ctrl.childrenForGroup(
      active,
      query: widget.searchVisible.value ? widget.searchController.text : '',
    );
    final idx = children.indexWhere((n) => n.name == active.now);
    if (idx >= 0 && widget.scrollController.hasClients) {
      final cols = ctrl.proxyColumns;
      final cardExtent = cols == 1 ? 82.0 : (cols == 3 ? 112.0 : 104.0);
      const rowSpacing = 8.0;
      final row = idx ~/ cols;
      // Estimate header height accurately for both Tabs and Expanded modes.
      double headerOffset;
      if (ctrl.proxyViewStyle == ProxyViewStyle.expanded) {
        headerOffset = 12.0;
        for (final g in groups) {
          if (g.name == active.name) {
            headerOffset += 78.0;
            break;
          }
          headerOffset += 78.0;
          if (_expandedGroups.contains(g.name)) {
            final gCount = ctrl
                .childrenForGroup(
                  g,
                  query: widget.searchVisible.value
                      ? widget.searchController.text
                      : '',
                )
                .length;
            final gRows = (gCount + cols - 1) ~/ cols;
            headerOffset += gRows * (cardExtent + rowSpacing) + 12.0;
          }
        }
      } else {
        headerOffset = 120.0;
      }
      final approxOffset = (headerOffset + row * (cardExtent + rowSpacing))
          .clamp(0.0, widget.scrollController.position.maxScrollExtent);
      unawaited(
        widget.scrollController
            .animateTo(
              approxOffset,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            )
            .then((_) {
              if (!mounted) return;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final nextCtx = _selectedNodeKey.currentContext;
                if (nextCtx != null && mounted) {
                  Scrollable.ensureVisible(
                    nextCtx,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: 0.35,
                  );
                }
              });
            }),
      );
    }
  }

  Future<void> _selectNode(MihomoProxyNode group, MihomoProxyNode node) async {
    unawaited(HapticFeedback.selectionClick());
    final res = await widget.ctrl.selectProxy(group.name, node.name);
    if (mounted && !res.ok) {
      showActionToast(context, res);
    }
  }

  Future<void> _testGroup(String groupName) async {
    final res = await widget.ctrl.testGroupDelay(groupName);
    if (mounted) showActionToast(context, res);
  }

  void _openGroupJumpSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSnapSheet<void>(
        context,
        builder: (_, _) => _GroupJumpSheet(
          ctrl: widget.ctrl,
          onSelect: (name) {
            widget.ctrl.selectGroupTab(name);
            setState(() {
              _expandedGroups
                ..clear()
                ..add(name);
            });
          },
        ),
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
        if (!ctrl.mihomoConnected) {
          return _buildDisconnectedState(context, topPad);
        }

        final groups = ctrl.orderedGroups;
        if (groups.isEmpty) {
          return _buildEmptyProxiesState(context, topPad);
        }

        final query = widget.searchVisible.value
            ? widget.searchController.text
            : '';

        if (ctrl.proxyViewStyle == ProxyViewStyle.expanded) {
          return _buildExpandedView(context, topPad, groups, query);
        }
        return _buildFlClashTabsView(context, topPad, groups, query);
      },
    );
  }

  Widget _buildDisconnectedState(BuildContext context, double topPad) {
    final cs = context.colorScheme;
    return ListView(
      controller: widget.scrollController,
      padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, 114),
      children: [
        DashboardCard(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
          child: Column(
            spacing: 12,
            children: [
              ui.GlyphIcon(
                AppIcons.globe,
                size: 32,
                color: cs.onSurfaceVariant,
              ),
              Text(
                widget.ctrl.isPlugin || widget.ctrl.uci.running
                    ? tr("尚未连接到控制面板")
                    : tr("OpenClash 当前未运行"),
                style: ui.AppTextStyle.headline.of(context),
              ),
              Text(
                widget.ctrl.isPlugin
                    ? tr("请返回概览页检查连接")
                    : widget.ctrl.uci.running
                    ? tr("请前往概览页检查面板端口/密钥或使用 SSH 隧道连接")
                    : tr("启动 OpenClash 后即可在此切换策略组与节点测速"),
                textAlign: TextAlign.center,
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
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

  Widget _buildEmptyProxiesState(BuildContext context, double topPad) {
    final cs = context.colorScheme;
    return ListView(
      controller: widget.scrollController,
      padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, 114),
      children: [
        DashboardCard(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
          child: Column(
            spacing: 10,
            children: [
              if (widget.ctrl.loadingProxies)
                const ui.ActivityIndicator(size: 24)
              else
                ui.GlyphIcon(
                  AppIcons.globe,
                  size: 30,
                  color: cs.onSurfaceVariant,
                ),
              Text(
                widget.ctrl.loadingProxies ? tr("正在加载策略组…") : tr("未读取到策略组"),
                style: ui.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// FlClash horizontal capsule group pills + quick-jump button + Bento node cards.
  Widget _buildFlClashTabsView(
    BuildContext context,
    double topPad,
    List<MihomoProxyNode> groups,
    String query,
  ) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    final activeGroup = groups.firstWhere(
      (g) => g.name == ctrl.selectedGroupName,
      orElse: () => groups.first,
    );
    final children = ctrl.childrenForGroup(activeGroup, query: query);
    final chain = ctrl.resolveGroupChain(activeGroup.name);
    final testingThisGroup = ctrl.testingGroups.value.contains(
      activeGroup.name,
    );
    final cols = ctrl.proxyColumns;
    final cardExtent = cols == 1 ? 82.0 : (cols == 3 ? 112.0 : 104.0);

    return CustomScrollView(
      controller: widget.scrollController,
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: topPad + 8)),
        // Horizontal capsule pills + quick-jump picker for large group lists
        SliverToBoxAdapter(
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                if (groups.length > 4)
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 6),
                    child: ui.TonalButton(
                      label: tr("分组 ({0})", [groups.length]),
                      glyph: AppIcons.listLines,
                      size: ui.TonalButtonSize.compact,
                      onPressed: () => _openGroupJumpSheet(),
                    ),
                  ),
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.only(
                      left: groups.length > 4 ? 2 : 16,
                      right: 16,
                    ),
                    itemCount: groups.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final g = groups[idx];
                      final selected = g.name == activeGroup.name;
                      final iconUrl = ctrl.resolveGroupIcon(g);
                      return GestureDetector(
                        onLongPress: () => _showGroupActions(context, ctrl, g),
                        child: FlClashFilterPill(
                          badge: ctrl.isGroupPinned(g.name) ? tr("置顶") : null,
                          label: g.name,
                          selected: selected,
                          leading: iconUrl != null
                              ? ProxyGroupIconAvatar(
                                  url: iconUrl,
                                  size: (ctrl.proxyGroupIconSize * 0.78).clamp(
                                    16.0,
                                    22.0,
                                  ),
                                )
                              : null,
                          onTap: () => ctrl.selectGroupTab(g.name),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        // Compact Zashboard group metadata & resolved chain strip
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: DashboardBlock(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                spacing: 8,
                children: [
                  if (ctrl.resolveGroupIcon(activeGroup) != null)
                    ProxyGroupIconAvatar(
                      url: ctrl.resolveGroupIcon(activeGroup),
                      size: ctrl.proxyGroupIconSize.toDouble(),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusPill(
                              label: activeGroup.displayType,
                              tone: StatusTone.info,
                              compact: true,
                            ),
                            StatusPill(
                              label:
                                  '${children.length}/${activeGroup.all.length}',
                              tone: StatusTone.muted,
                              compact: true,
                            ),
                            if (activeGroup.fixed.isNotEmpty)
                              StatusPill(
                                label: tr("已固定"),
                                tone: StatusTone.warning,
                                compact: true,
                              ),
                          ],
                        ),
                        if (chain.length > 1)
                          Text(
                            chain.skip(1).join(' → '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  if (activeGroup.fixed.isNotEmpty &&
                      ctrl.supportsFixedAutoGroup)
                    ui.TonalButton(
                      label: tr("取消固定"),
                      size: ui.TonalButtonSize.compact,
                      onPressed: () async {
                        final res = await ctrl.unfixGroup(activeGroup.name);
                        if (context.mounted) showActionToast(context, res);
                      },
                    ),
                  if (testingThisGroup)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: ui.ActivityIndicator(size: 16),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (children.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 114),
              child: DashboardCard(
                radius: 22,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 18,
                ),
                child: Center(
                  child: Text(
                    query.isNotEmpty ? tr("没有匹配的节点") : tr("当前策略组暂无可显示节点"),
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
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: cardExtent,
              ),
              delegate: SliverChildBuilderDelegate((context, idx) {
                final node = children[idx];
                final isSelected = activeGroup.now == node.name;
                return _ProxyNodeCard(
                  key: isSelected
                      ? _selectedNodeKey
                      : ValueKey('${activeGroup.name}::${node.name}'),
                  ctrl: ctrl,
                  node: node,
                  selected: isSelected,
                  compact: cols == 3,
                  singleRow: cols == 1,
                  onSelect: ctrl.canSelectProxyGroup(activeGroup)
                      ? () => _selectNode(activeGroup, node)
                      : null,
                );
              }, childCount: children.length),
            ),
          ),
      ],
    );
  }

  /// Default grouped vertical collapsible view — designed for 40+ strategy
  /// groups so every group's current selection & latency is immediately visible
  /// without swiping sideways, and tapping any group smoothly reveals its nodes.
  Widget _buildExpandedView(
    BuildContext context,
    double topPad,
    List<MihomoProxyNode> groups,
    String query,
  ) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    final cols = ctrl.proxyColumns;
    final q = query.trim().toLowerCase();

    final visibleEntries = <(MihomoProxyNode, List<MihomoProxyNode>)>[];
    for (final g in groups) {
      final groupMatches = q.isNotEmpty && g.name.toLowerCase().contains(q);
      // Collapsed groups only show metadata and the total count. Defer
      // sorting/filtering nodes until a visible expanded card needs them.
      final children = q.isEmpty
          ? const <MihomoProxyNode>[]
          : ctrl.childrenForGroup(g, query: groupMatches ? '' : query);
      if (q.isNotEmpty && !groupMatches && children.isEmpty) continue;
      visibleEntries.add((g, children));
    }

    final hasExpanded = _expandedGroups.isNotEmpty;

    return CustomScrollView(
      controller: widget.scrollController,
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: topPad + 6)),
        // Minimal single-row group counter + quick jump / collapse bar
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ui.PressRegion(
                    onTap: () => _openGroupJumpSheet(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        spacing: 6,
                        children: [
                          ui.GlyphIcon(
                            AppIcons.listLines,
                            size: 15,
                            color: cs.primary,
                          ),
                          Flexible(
                            child: Text(
                              q.isNotEmpty
                                  ? tr("匹配 {0} / {1} 个策略组", [
                                      visibleEntries.length,
                                      groups.length,
                                    ])
                                  : tr("策略组 · {0}", [groups.length]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.footnote
                                  .of(context, emphasized: true)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ),
                          if (groups.length > 4)
                            ui.GlyphIcon(
                              AppIcons.chevronRight,
                              size: 13,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (q.isEmpty)
                  ui.TonalButton(
                    label: hasExpanded ? tr("收起") : tr("展开"),
                    size: ui.TonalButtonSize.compact,
                    onPressed: hasExpanded ? collapseAll : expandAll,
                  ),
                if (groups.length > 6)
                  ui.TonalButton(
                    label: tr("定位"),
                    size: ui.TonalButtonSize.compact,
                    onPressed: () => _openGroupJumpSheet(),
                  ),
              ],
            ),
          ),
        ),
        if (visibleEntries.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 114),
              child: DashboardCard(
                radius: 20,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 18,
                ),
                child: Center(
                  child: Text(
                    tr("没有匹配的策略组或节点"),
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
              itemCount: visibleEntries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final (g, matches) = visibleEntries[idx];
                final expanded =
                    _expandedGroups.contains(g.name) || q.isNotEmpty;
                final children = expanded && q.isEmpty
                    ? ctrl.childrenForGroup(g)
                    : matches;
                final chain = ctrl.resolveGroupChain(g.name);
                final leafName = chain.length > 1 ? chain.last : g.now;
                final testing = ctrl.testingGroups.value.contains(g.name);
                final isPrimaryGroup = g.name == ctrl.selectedGroupName;
                final shortType = switch (g.type.toLowerCase()) {
                  'selector' || 'select' => tr("手动"),
                  'urltest' => tr("自动"),
                  'fallback' => tr("容灾"),
                  'loadbalance' => tr("均衡"),
                  'smart' => tr("智能"),
                  'relay' => tr("链式"),
                  _ => g.displayType,
                };
                final selectionLabel = chain.length > 1
                    ? chain.skip(1).join(' → ')
                    : (g.now.isNotEmpty ? g.now : tr("{0} 节点", [g.all.length]));
                final groupIconUrl = ctrl.resolveGroupIcon(g);

                return DashboardCard(
                  radius: 18,
                  padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPress: () => _showGroupActions(context, ctrl, g),
                        child: ui.PressRegion(
                          onTap: () {
                            ctrl.selectGroupTab(g.name);
                            setState(() {
                              if (_expandedGroups.contains(g.name)) {
                                _expandedGroups.remove(g.name);
                              } else {
                                _expandedGroups.add(g.name);
                              }
                            });
                          },
                          child: Row(
                            spacing: 10,
                            children: [
                              if (ctrl.isGroupPinned(g.name))
                                ui.GlyphIcon(
                                  ui.Glyphs.pin,
                                  color: cs.primary,
                                  size: 15,
                                ),
                              if (groupIconUrl != null)
                                ProxyGroupIconAvatar(
                                  url: groupIconUrl,
                                  size: ctrl.proxyGroupIconSize.toDouble(),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 3,
                                  children: [
                                    Row(
                                      spacing: 6,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            g.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ui.AppTextStyle.subheadline
                                                .of(context, emphasized: true),
                                          ),
                                        ),
                                        Text(
                                          '$shortType · ${g.all.length}',
                                          style: ui.AppTextStyle.caption2
                                              .of(context)
                                              .copyWith(
                                                color: cs.onSurfaceVariant
                                                    .withValues(alpha: 0.72),
                                              ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      selectionLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(
                                            color: cs.primary.withValues(
                                              alpha: 0.92,
                                            ),
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              if (g.fixed.isNotEmpty &&
                                  ctrl.supportsFixedAutoGroup)
                                ui.TonalButton(
                                  label: tr("解固"),
                                  size: ui.TonalButtonSize.compact,
                                  onPressed: () async {
                                    final res = await ctrl.unfixGroup(g.name);
                                    if (context.mounted) {
                                      showActionToast(context, res);
                                    }
                                  },
                                ),
                              if (leafName.isNotEmpty)
                                _InlineLeafDelay(
                                  ctrl: ctrl,
                                  nodeName: leafName,
                                ),
                              ui.PressRegion(
                                onTap: testing
                                    ? null
                                    : () => _testGroup(g.name),
                                child: SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: Center(
                                    child: testing
                                        ? const ui.ActivityIndicator(size: 14)
                                        : ui.GlyphIcon(
                                            AppIcons.bolt,
                                            size: 16,
                                            color: cs.primary,
                                          ),
                                  ),
                                ),
                              ),
                              AnimatedRotation(
                                turns: expanded ? 0.25 : 0.0,
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOutCubic,
                                child: ui.GlyphIcon(
                                  AppIcons.chevronRight,
                                  size: 15,
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: expanded && children.isNotEmpty
                            ? Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const ui.Divider(height: 1),
                                    const SizedBox(height: 10),
                                    LayoutBuilder(
                                      builder: (context, constraints) {
                                        const gap = 8.0;
                                        final itemW =
                                            (constraints.maxWidth -
                                                gap * (cols - 1)) /
                                            cols;
                                        return Wrap(
                                          spacing: gap,
                                          runSpacing: gap,
                                          children: [
                                            for (final node in children)
                                              SizedBox(
                                                width: itemW,
                                                height: cols == 1 ? 66 : 82,
                                                child: _ProxyNodeCard(
                                                  key:
                                                      isPrimaryGroup &&
                                                          g.now == node.name
                                                      ? _selectedNodeKey
                                                      : ValueKey(
                                                          '${g.name}::${node.name}',
                                                        ),
                                                  ctrl: ctrl,
                                                  node: node,
                                                  selected: g.now == node.name,
                                                  compact: cols == 3,
                                                  singleRow: cols == 1,
                                                  nestedInCard: true,
                                                  onSelect:
                                                      ctrl.canSelectProxyGroup(
                                                        g,
                                                      )
                                                      ? () =>
                                                            _selectNode(g, node)
                                                      : null,
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _InlineLeafDelay extends StatelessWidget {
  const _InlineLeafDelay({required this.ctrl, required this.nodeName});
  final OpenClashController ctrl;
  final String nodeName;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ValueListenableBuilder<int?>(
      valueListenable: ctrl.delayNotifierFor(nodeName),
      builder: (context, delay, _) {
        if (delay == null) return const SizedBox.shrink();
        if (delay <= 0) {
          return Text(
            tr("超时"),
            style: ui.AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: cs.destructive),
          );
        }
        final color = delay < 200
            ? cs.success
            : (delay < 600 ? cs.warning : cs.destructive);
        return Text(
          '$delay ms',
          style: ui.AppTextStyle.caption2
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: color),
        );
      },
    );
  }
}

class _GroupJumpSheet extends StatefulWidget {
  const _GroupJumpSheet({required this.ctrl, required this.onSelect});

  final OpenClashController ctrl;
  final ValueChanged<String> onSelect;

  @override
  State<_GroupJumpSheet> createState() => _GroupJumpSheetState();
}

class _GroupJumpSheetState extends State<_GroupJumpSheet> {
  final TextEditingController _filterCtrl = TextEditingController();

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final q = _filterCtrl.text.trim().toLowerCase();
    final groups = widget.ctrl.orderedGroups;
    final filtered = q.isEmpty
        ? groups
        : groups
              .where(
                (g) =>
                    g.name.toLowerCase().contains(q) ||
                    g.now.toLowerCase().contains(q),
              )
              .toList();

    return FlClashSheetScaffold(
      title: tr("快速切换策略组 ({0})", [groups.length]),
      children: [
        ui.SearchField(
          controller: _filterCtrl,
          hintText: tr("搜索策略组名称或当前节点…"),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                tr("没有匹配的策略组"),
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          SheetSectionCard(
            padding: EdgeInsets.zero,
            children: [
              for (var i = 0; i < filtered.length; i++) ...[
                if (i > 0)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: ui.Divider(height: 1),
                  ),
                Builder(
                  builder: (context) {
                    final g = filtered[i];
                    final selected = g.name == widget.ctrl.selectedGroupName;
                    final iconUrl = widget.ctrl.resolveGroupIcon(g);
                    return GestureDetector(
                      onLongPress: () async {
                        await _showGroupActions(context, widget.ctrl, g);
                        if (mounted) setState(() {});
                      },
                      child: ui.PressRegion(
                        onTap: () {
                          widget.onSelect(g.name);
                          Navigator.of(context).pop();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            spacing: 10,
                            children: [
                              if (iconUrl != null)
                                ProxyGroupIconAvatar(
                                  url: iconUrl,
                                  size: widget.ctrl.proxyGroupIconSize
                                      .toDouble(),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Row(
                                      spacing: 6,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            g.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ui.AppTextStyle.subheadline
                                                .of(context, emphasized: true),
                                          ),
                                        ),
                                        StatusPill(
                                          label: g.displayType,
                                          tone: StatusTone.muted,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                    if (g.now.isNotEmpty)
                                      Text(
                                        g.now,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ui.AppTextStyle.caption1
                                            .of(context)
                                            .copyWith(color: cs.primary),
                                      ),
                                  ],
                                ),
                              ),
                              if (widget.ctrl.isGroupPinned(g.name))
                                ui.GlyphIcon(
                                  ui.Glyphs.pin,
                                  color: cs.primary,
                                  size: 15,
                                ),
                              if (selected) _SelectedCheckBadge(cs: cs),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
      ],
    );
  }
}

/// FlClash Screenshot-2 exact Bento proxy node card:
/// Top-left title, top-right circular primary checkmark when selected,
/// protocol subtitle, bottom-left tappable latency lightning / ms badge.
class _ProxyNodeCard extends StatelessWidget {
  const _ProxyNodeCard({
    super.key,
    required this.ctrl,
    required this.node,
    required this.selected,
    required this.onSelect,
    this.compact = false,
    this.singleRow = false,
    this.nestedInCard = false,
  });

  final OpenClashController ctrl;
  final MihomoProxyNode node;
  final bool selected;
  final VoidCallback? onSelect;
  final bool compact;
  final bool singleRow;
  final bool nestedInCard;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final fill = selected
        ? (dark
              ? cs.primary.withValues(alpha: 0.16)
              : cs.primaryContainer.withValues(alpha: 0.50))
        : (nestedInCard
              ? cs.onSurface.withValues(alpha: dark ? 0.055 : 0.04)
              : ui.SurfaceLevel.card.colorOf(cs));
    final radius = nestedInCard ? 14.0 : 18.0;
    final shape = ui.AppShape.all(radius);

    final delayListenable = ctrl.delayNotifierFor(node.name);
    final subtitle = node.isGroup && node.now.isNotEmpty
        ? node.now
        : node.displayType;

    final delayWidget = ValueListenableBuilder<Set<String>>(
      valueListenable: ctrl.testingNodes,
      builder: (context, testingSet, _) {
        final testing = testingSet.contains(node.name);
        return ValueListenableBuilder<int?>(
          valueListenable: delayListenable,
          builder: (context, delay, _) {
            return ui.PressRegion(
              onTap: testing || node.isBuiltin
                  ? null
                  : () => unawaited(() async {
                      final res = await ctrl.testSingleProxyDelayAction(
                        node.name,
                      );
                      if (context.mounted && !res.ok) {
                        showActionToast(context, res);
                      }
                    }()),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                child: _buildDelayIndicator(context, testing, delay),
              ),
            );
          },
        );
      },
    );

    final Widget inner = singleRow
        ? Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 3,
                  children: [
                    Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    Row(
                      spacing: 6,
                      children: [
                        Flexible(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        if (node.udp)
                          Text(
                            'UDP',
                            style: ui.AppTextStyle.caption2
                                .of(context, emphasized: true)
                                .copyWith(
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.72,
                                  ),
                                ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              delayWidget,
              if (selected) _SelectedCheckBadge(cs: cs),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 6,
                children: [
                  Expanded(
                    child: Text(
                      node.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          (compact
                                  ? ui.AppTextStyle.footnote
                                  : ui.AppTextStyle.subheadline)
                              .of(context, emphasized: true),
                    ),
                  ),
                  if (selected) _SelectedCheckBadge(cs: cs),
                ],
              ),
              Row(
                spacing: 4,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(
                            color: cs.onSurfaceVariant.withValues(alpha: 0.85),
                          ),
                    ),
                  ),
                  delayWidget,
                ],
              ),
            ],
          );

    return DecoratedBox(
      decoration: ShapeDecoration(shape: shape, color: const Color(0x00000000)),
      child: ui.PressSurface(
        fill: fill,
        shape: shape,
        onPressed: onSelect,
        child: Container(
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(
                color: selected
                    ? cs.primary.withValues(alpha: 0.58)
                    : (nestedInCard
                          ? cs.onSurface.withValues(alpha: dark ? 0.08 : 0.06)
                          : const Color(0x00000000)),
                width: selected ? 1.2 : 0.6,
              ),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            compact ? 9 : 11,
            compact ? 9 : 10,
            compact ? 7 : 9,
            compact ? 7 : 8,
          ),
          child: inner,
        ),
      ),
    );
  }

  Widget _buildDelayIndicator(BuildContext context, bool testing, int? delay) {
    final cs = context.colorScheme;
    if (testing) {
      return const ui.ActivityIndicator(size: 14);
    }
    if (delay == null) {
      return ui.GlyphIcon(AppIcons.bolt, size: 15, color: cs.primary);
    }
    if (delay <= 0) {
      return Text(
        tr("超时"),
        style: ui.AppTextStyle.caption1
            .of(context, emphasized: true)
            .copyWith(color: cs.destructive),
      );
    }
    final color = delay < 200
        ? cs.success
        : (delay < 600 ? cs.warning : cs.destructive);
    return Text(
      '$delay ms',
      style: ui.AppTextStyle.caption1
          .of(context, emphasized: true)
          .toTabular
          .copyWith(color: color),
    );
  }
}

class _SelectedCheckBadge extends StatelessWidget {
  const _SelectedCheckBadge({required this.cs});
  final ui.ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: ShapeDecoration(color: cs.primary, shape: ui.AppShape.full),
      alignment: Alignment.center,
      child: ui.GlyphIcon(ui.Glyphs.check, size: 13, color: cs.onPrimary),
    );
  }
}
