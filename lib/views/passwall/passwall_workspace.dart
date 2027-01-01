import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/ios_scroll.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/app_logger.dart';
import '../../data/router_store.dart';
import '../../data/ubus_passwall_ext.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/proxy_components.dart';
import '../openclash/flclash_components.dart';
import '../openclash/openclash_sheets.dart';
import 'package:maofan_router/ui/language.dart';

/// Streamlined FlClash + PrismUI PassWall / PassWall 2 Control Workspace.
///
/// Mirrors OpenClash's visual architecture (wavy FlClash Hero card, morphing
/// Liquid Glass start/stop toggle, Bento node cards, floating 2-tab
/// `NavigationDock`, bouncy search bar) while keeping controls focused on
/// PassWall's lightweight UCI workflow (Overview, Nodes, Subscriptions, Logs).
class PassWallPage extends StatefulWidget {
  const PassWallPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<PassWallPage> createState() => _PassWallPageState();
}

class _PassWallPageState extends State<PassWallPage> {
  final PageController _pageController = PageController();
  final List<ScrollController> _scrolls = [
    PageListController(),
    PageListController(),
  ];
  final ValueNotifier<bool> _idleSearchVisible = ValueNotifier(false);
  final TextEditingController _idleSearchCtrl = TextEditingController();
  final ValueNotifier<bool> _nodeSearchVisible = ValueNotifier(false);
  final TextEditingController _nodeSearchCtrl = TextEditingController();
  final ValueNotifier<bool> _busyNotifier = ValueNotifier(false);
  final ValueNotifier<int> _rev = ValueNotifier(0);
  final DockScrollCollapseController _dockCollapse =
      DockScrollCollapseController();
  late final Listenable _barListenable = Listenable.merge([
    _rev,
    _nodeSearchVisible,
  ]);

  int _selected = 0;
  PassWallConfig _config = const PassWallConfig();
  bool _loading = true;
  bool _serviceBusy = false;
  bool _updatingSubs = false;
  String? _loadError;

  // Node tab state
  bool _editingUdp = false;
  String _selectedGroup = tr("全部");
  final Map<String, int> _nodeLatencies = {};
  final Set<String> _testingNodes = {};

  @override
  void initState() {
    super.initState();
    AppLogger.instance.event('passwall.page.open');
    final sum = widget.store.passWall;
    _config = PassWallConfig(
      backend: sum.backend.isEmpty ? 'passwall' : sum.backend,
      installed: sum.installed,
      running: sum.running,
      enabled: sum.enabled,
      version: sum.version,
      tcpNode: sum.tcpNodeId.isEmpty ? 'nil' : sum.tcpNodeId,
      udpNode: sum.udpNodeId.isEmpty ? 'same' : sum.udpNodeId,
      tcpProxyMode: sum.tcpProxyMode.isEmpty ? 'chnroute' : sum.tcpProxyMode,
    );
    _nodeSearchCtrl.addListener(_onSearchChanged);
    _nodeSearchVisible.addListener(_onSearchChanged);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    AppLogger.instance.event('passwall.page.close');
    _nodeSearchCtrl.removeListener(_onSearchChanged);
    _nodeSearchVisible.removeListener(_onSearchChanged);
    _pageController.dispose();
    for (final s in _scrolls) {
      s.dispose();
    }
    _idleSearchVisible.dispose();
    _idleSearchCtrl.dispose();
    _nodeSearchVisible.dispose();
    _nodeSearchCtrl.dispose();
    _busyNotifier.dispose();
    _rev.dispose();
    _dockCollapse.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _bump() {
    if (mounted) {
      _rev.value++;
      setState(() {});
    }
  }

  Future<void> _refresh({bool silent = false}) => AppLogger.instance.trace('passwall.refresh', () async {
    AppLogger.instance.event('passwall.sync', {'silent':silent});
    if (!silent) {
      _busyNotifier.value = true;
      _loadError = null;
      _bump();
    }
    try {
      final cfg = await widget.store.client.fetchPassWallConfig(
        backend: _config.backend,
      );
      if (!mounted) return;
      _config = cfg;
      _loading = false;
      widget.store.passWall = cfg.toSummary();
      widget.store.notifyAppsUpdated();
    } catch (e) {
      if (!mounted) return;
      _loading = false;
      _loadError = e.toString();
    } finally {
      if (mounted) {
        _busyNotifier.value = false;
        _bump();
      }
    }
  });

  void _closeSearch() {
    if (_nodeSearchVisible.value) {
      _nodeSearchVisible.value = false;
      _nodeSearchCtrl.clear();
    }
    dismissKeyboardFocus();
  }

  void _selectTab(int idx) {
    AppLogger.instance.event('passwall.tab', {'from': _selected, 'to': idx});
    _closeSearch();
    _dockCollapse.expand();
    if (idx == _selected) {
      final sc = _scrolls[idx];
      if (sc.hasClients && sc.offset > 0) {
        unawaited(
          sc.animateTo(
            0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      return;
    }
    setState(() => _selected = idx);
    _rev.value++;
    unawaited(
      _pageController.animateToPage(
        idx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onPageChanged(int idx) {
    _closeSearch();
    _dockCollapse.expand();
    if (_selected == idx) return;
    setState(() => _selected = idx);
    _rev.value++;
  }

  Future<void> _toggleService() async {
    final running = _config.running;
    if (running) {
      final ok = await showConfirmDialog(
        context,
        title: tr("停止 {0}", [_config.displayName]),
        message: tr("确定要停止路由器上的 {0} 代理服务吗？", [_config.displayName]),
        confirmLabel: tr("停止"),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _serviceBusy = true);
    try {
      await widget.store.client.controlPassWallService(
        backend: _config.backend,
        action: running ? 'stop' : 'start',
        globalSection: _config.globalSection,
      );
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _refresh(silent: true);
      if (mounted) {
        showToast(
          context,
          tr("{0} 已{1}", [_config.displayName, running ? tr("停止") : tr("启动")]),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          tr("{0} 操作失败：{1}", [_config.displayName, e]),
          level: ui.BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _restartService() async {
    setState(() => _serviceBusy = true);
    try {
      await widget.store.client.controlPassWallService(
        backend: _config.backend,
        action: 'restart',
        globalSection: _config.globalSection,
      );
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _refresh(silent: true);
      if (mounted) {
        showToast(
          context,
          tr("{0} 已重启", [_config.displayName]),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("重启失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _setProxyMode(String mode) async {
    if (mode == _config.tcpProxyMode) return;
    _busyNotifier.value = true;
    try {
      await widget.store.client.setPassWallProxyMode(
        backend: _config.backend,
        globalSection: _config.globalSection,
        tcpProxyMode: mode,
        restart: _config.running,
      );
      await _refresh(silent: true);
      if (mounted) {
        showToast(
          context,
          tr("已切换为{0}", [passWallProxyModeLabel(mode)]),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("切换模式失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) _busyNotifier.value = false;
    }
  }

  Future<void> _selectNode(String nodeId, {required bool isUdp}) async {
    unawaited(HapticFeedback.selectionClick());
    _busyNotifier.value = true;
    try {
      await widget.store.client.selectPassWallNode(
        backend: _config.backend,
        globalSection: _config.globalSection,
        tcpNode: isUdp ? null : nodeId,
        udpNode: isUdp ? nodeId : null,
        restart: _config.running,
      );
      await _refresh(silent: true);
      if (mounted) {
        final label = isUdp
            ? _config.activeUdpNodeLabel
            : _config.activeTcpNodeLabel;
        showToast(
          context,
          tr("已切换 {0} 节点：{1}", [isUdp ? 'UDP' : 'TCP', label]),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("切换节点失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) _busyNotifier.value = false;
    }
  }

  Future<void> _probeNode(PassWallNode node) async {
    if (_testingNodes.contains(node.section)) return;
    setState(() => _testingNodes.add(node.section));
    try {
      final ms = await widget.store.client.probePassWallNodeLatency(node);
      if (!mounted) return;
      setState(() {
        _nodeLatencies[node.section] = ms;
      });
    } finally {
      if (mounted) setState(() => _testingNodes.remove(node.section));
    }
  }

  Future<void> _probeVisibleNodes() async {
    final targets = _filteredNodes().take(24).toList();
    if (targets.isEmpty) return;
    showToast(context, tr("正在测试 {0} 个节点延迟…", [targets.length]));
    for (var i = 0; i < targets.length; i += 4) {
      if (!mounted) return;
      final batch = targets.skip(i).take(4);
      await Future.wait([for (final n in batch) _probeNode(n)]);
    }
  }

  Future<void> _updateAllSubscriptions() async {
    if (_updatingSubs) return;
    setState(() => _updatingSubs = true);
    _busyNotifier.value = true;
    try {
      final msg = await widget.store.client.updatePassWallSubscriptions(
        backend: _config.backend,
      );
      await _refresh(silent: true);
      if (mounted) {
        showToast(
          context,
          msg.split('\n').first,
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("更新订阅失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) {
        setState(() => _updatingSubs = false);
        _busyNotifier.value = false;
      }
    }
  }

  void _openSubscriptionsSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => _PassWallSubscriptionsSheet(
          store: widget.store,
          config: _config,
          onChanged: () => unawaited(_refresh(silent: true)),
        ),
      ),
    );
  }

  void _openSettingsSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => _PassWallSettingsSheet(
          store: widget.store,
          config: _config,
          onSaved: () => unawaited(_refresh(silent: true)),
        ),
      ),
    );
  }

  void _openLogsSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => _PassWallLogsSheet(
          store: widget.store,
          backend: _config.backend,
          displayName: _config.displayName,
        ),
      ),
    );
  }

  List<PassWallNode> _filteredNodes() {
    final q = _nodeSearchVisible.value
        ? _nodeSearchCtrl.text.trim().toLowerCase()
        : '';
    final allGroups = _selectedGroup == tr("全部");
    if (allGroups && q.isEmpty) return _config.nodes;
    return _config.nodes.where((n) {
      if (!allGroups && n.groupLabel != _selectedGroup) {
        return false;
      }
      if (q.isEmpty) return true;
      return n.displayLabel.toLowerCase().contains(q) ||
          n.address.toLowerCase().contains(q) ||
          n.protocolBadge.toLowerCase().contains(q) ||
          n.groupLabel.toLowerCase().contains(q);
    }).toList();
  }

  List<Widget> _buildStandaloneActions() {
    if (_selected != 1) return const [];
    return [
      GlassCircleButton(
        tooltip: tr("搜索节点"),
        onPressed: () {
          final next = !_nodeSearchVisible.value;
          _nodeSearchVisible.value = next;
          if (!next) {
            _nodeSearchCtrl.clear();
            dismissKeyboardFocus();
          }
        },
        icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
      ),
    ];
  }

  List<Widget> _buildPillActions(BuildContext barCtx) {
    if (_selected == 0) {
      return [
        BarRefreshIconButton(
          busy: _busyNotifier,
          onPressed: () => unawaited(_refresh()),
        ),
        ui.IconButton(
          tooltip: tr("基础设置"),
          onPressed: _openSettingsSheet,
          icon: const ui.GlyphIcon(AppIcons.settings, size: 20),
        ),
      ];
    }
    return [
      ui.IconButton(
        tooltip: tr("测速节点"),
        onPressed: _config.nodes.isEmpty ? null : _probeVisibleNodes,
        icon: const ui.GlyphIcon(AppIcons.bolt, size: 20),
      ),
    ];
  }

  List<ui.PopupMenuItem> _buildMenuItems(BuildContext barCtx) {
    return [
      ui.PopupMenuItem(
        label: tr("订阅管理 ({0})", [_config.subscriptions.length]),
        glyph: AppIcons.link,
        onPressed: _openSubscriptionsSheet,
      ),
      ui.PopupMenuItem(
        label: _updatingSubs ? tr("正在更新订阅…") : tr("更新全部订阅"),
        glyph: AppIcons.download,
        onPressed: _updatingSubs ? null : _updateAllSubscriptions,
      ),
      ui.PopupMenuItem(
        label: tr("基础设置"),
        glyph: AppIcons.settings,
        section: const ui.PopupMenuSection(),
        onPressed: _openSettingsSheet,
      ),
      ui.PopupMenuItem(
        label: tr("运行日志"),
        glyph: AppIcons.logs,
        onPressed: _openLogsSheet,
      ),
      if (_config.running)
        ui.PopupMenuItem(
          label: tr("重启 {0}", [_config.displayName]),
          glyph: AppIcons.reset,
          section: const ui.PopupMenuSection(),
          danger: true,
          onPressed: _restartService,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final title = _selected == 0 ? _config.displayName : tr("节点");

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: FlClashSearchScaffoldBar(
        showBack: true,
        title: Text(title),
        searchOpen: _selected == 1 ? _nodeSearchVisible : _idleSearchVisible,
        searchController: _selected == 1 ? _nodeSearchCtrl : _idleSearchCtrl,
        searchHint: tr("搜索节点名称、协议或地址…"),
        onCloseSearch: _closeSearch,
        listenable: _barListenable,
        loading: _busyNotifier,
        standaloneActions: _buildStandaloneActions(),
        pillActionsBuilder: _buildPillActions,
        menuBuilder: (barCtx) => () => _buildMenuItems(barCtx),
      ),
      body: Builder(
        builder: (bodyCtx) => Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _dockCollapse.handleScrollNotification,
              child: PageView(
                controller: _pageController,
              physics: const PageScrollPhysics(
                parent: ClampingScrollPhysics(),
              ),
              onPageChanged: _onPageChanged,
              children: [
                ui.KeepScope(
                  child: ExcludeFocus(
                    excluding: _selected != 0,
                    child: FocusScope(
                      child: RepaintBoundary(child: Builder(builder: _buildOverviewTab)),
                    ),
                  ),
                ),
                ui.KeepScope(
                  child: ExcludeFocus(
                    excluding: _selected != 1,
                    child: FocusScope(
                      child: RepaintBoundary(child: Builder(builder: _buildNodesTab)),
                    ),
                  ),
                ),
              ],
            ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: _dockCollapse,
                builder: (_, compact, _) => ui.NavigationDock(
                  compact: compact,
                  destinations: [
                    ui.NavigationDockDestination(
                      glyph: AppIcons.dashboard,
                      label: tr("概览"),
                    ),
                    ui.NavigationDockDestination(
                      glyph: AppIcons.globe,
                      label: tr("节点"),
                    ),
                  ],
                  selectedIndex: _selected,
                  onSelected: _selectTab,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== Tab 0: Overview (mirrors OpenClashOverviewTab) ====================

  Widget _buildOverviewTab(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;
    final running = _config.running;
    final currentMode = const [
      'chnroute',
      'gfwlist',
      'global',
      'disable',
    ].contains(_config.tcpProxyMode)
        ? _config.tcpProxyMode
        : 'chnroute';

    return ListView(
      controller: _scrolls[0],
      padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, 114),
      children: [
        if (_loadError != null) ...[
          DashboardBlock(
            fill: cs.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onPressed: ErrorCodeHint.resolve(_loadError!) != null
                ? () => showErrorCodeDialog(context, message: _loadError!)
                : null,
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    _loadError!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onErrorContainer),
                  ),
                ),
                ui.TextButton(
                  onPressed: () => unawaited(_refresh()),
                  child: Text(tr("重试")),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 1. FlClash Hero Card (exact same wavy decoration & glass start/stop button as OpenClash)
        FlClashHeroDecorationCard(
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
                            const PassWallBrandIcon(size: 26, radius: 7),
                            StatusPill(
                              label: running ? tr("运行中") : tr("已停止"),
                              tone: running
                                  ? StatusTone.success
                                  : StatusTone.muted,
                              showDot: true,
                              compact: true,
                            ),
                            if (_config.version != null &&
                                _config.version!.isNotEmpty)
                              StatusPill(
                                label: _config.version!,
                                tone: StatusTone.info,
                                compact: true,
                              ),
                          ],
                        ),
                        Text(
                          _config.activeTcpNodeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.AppTextStyle.title3.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          'UDP：${_config.activeUdpNodeLabel} · ${_config.dnsShunt}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  FlClashStartToggleButton(
                    running: running,
                    busy: _serviceBusy,
                    tooltip: running ? tr("停止服务") : tr("启动服务"),
                    onPressed: _serviceBusy ? null : _toggleService,
                  ),
                ],
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: ui.TonalButton(
                      label: _serviceBusy ? tr("处理中") : tr("重启服务"),
                      glyph: AppIcons.refresh,
                      size: ui.TonalButtonSize.section,
                      onPressed: _serviceBusy ? null : _restartService,
                    ),
                  ),
                  Expanded(
                    child: ui.TonalButton(
                      label: tr("切换节点"),
                      glyph: AppIcons.globe,
                      size: ui.TonalButtonSize.section,
                      onPressed: () => _selectTab(1),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Proxy Mode Switcher (mirrors OpenClash Outbound Mode card)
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
                        color: cs.primary,
                      ),
                      Text(
                        tr("TCP 代理模式"),
                        style: ui.AppTextStyle.footnote.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'UDP：${passWallProxyModeLabel(_config.udpProxyMode)}',
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              ui.SegmentedControl<String>(
                value: currentMode,
                onChanged: _setProxyMode,
                segments: [
                  ('chnroute', tr("绕过大陆")),
                  ('gfwlist', 'GFW'),
                  ('global', tr("全局")),
                  ('disable', tr("关闭")),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Bento 2-column quick counters
        BentoTwoColumn(
          left: SheetStatTile(
            value: _loading && _config.nodes.isEmpty
                ? '—'
                : '${_config.nodes.length}',
            label: tr("可用节点"),
            onPressed: () => _selectTab(1),
          ),
          right: SheetStatTile(
            value: '${_config.subscriptions.length}',
            label: tr("订阅列表"),
            onPressed: _openSubscriptionsSheet,
          ),
        ),
        const SizedBox(height: 12),

        // 4. Lightweight Controls Card (mirrors OpenClash Homepage Controls)
        DashboardCard(
          radius: 24,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              ProxyControlRow(
                glyph: AppIcons.link,
                title: tr("订阅管理与更新"),
                subtitle: _config.subscriptions.isEmpty
                    ? tr("添加机场订阅或手动更新节点")
                    : tr("已配置 {0} 个订阅", [_config.subscriptions.length]),
                trailing: _updatingSubs
                    ? const ui.ActivityIndicator(size: 16)
                    : null,
                onTap: _openSubscriptionsSheet,
              ),
              const ProxyInsetDivider(),
              ProxyControlRow(
                glyph: AppIcons.settings,
                title: tr("基础设置"),
                subtitle:
                    '${_config.localhostProxy ? tr("本机代理开") : tr("本机代理关")} · DNS ${_config.dnsShunt}',
                onTap: _openSettingsSheet,
              ),
              const ProxyInsetDivider(),
              ProxyControlRow(
                glyph: AppIcons.logs,
                title: tr("运行日志"),
                subtitle: tr("查看 /tmp/log/{0}.log", [_config.backend]),
                onTap: _openLogsSheet,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== Tab 1: Nodes (mirrors OpenClashProxiesTab) ====================

  Widget _buildNodesTab(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;
    final groups = <String>[tr("全部"), ..._config.nodeGroups];
    if (!groups.contains(_selectedGroup)) {
      _selectedGroup = tr("全部");
    }
    final visibleNodes = _filteredNodes();
    final activeId = _editingUdp ? _config.udpNode : _config.tcpNode;

    return CustomScrollView(
      controller: _scrolls[1],
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: topPad + 8)),
        // TCP / UDP target switcher
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: ui.SegmentedControl<bool>(
              value: _editingUdp,
              segments: [
                (false, tr("TCP 主节点")),
                (true, tr("UDP 节点")),
              ],
              onChanged: (v) => setState(() => _editingUdp = v),
            ),
          ),
        ),
        // Special UDP choices (`same` / `nil`)
        if (_editingUdp)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: BentoTwoColumn(
                left: ProxyQuickNodeCard(
                  title: tr("与 TCP 相同"),
                  subtitle: _config.activeTcpNodeLabel,
                  selected: _config.udpNode == 'same',
                  onTap: () => unawaited(_selectNode('same', isUdp: true)),
                ),
                right: ProxyQuickNodeCard(
                  title: tr("不代理 UDP"),
                  subtitle: tr("关闭 UDP 转发"),
                  selected: _config.udpNode == 'nil' || _config.udpNode.isEmpty,
                  onTap: () => unawaited(_selectNode('nil', isUdp: true)),
                ),
              ),
            ),
          ),
        // Group filter capsule pills
        if (groups.length > 1)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: groups.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final g = groups[idx];
                  return FlClashFilterPill(
                    label: g,
                    selected: _selectedGroup == g,
                    onTap: () => setState(() => _selectedGroup = g),
                  );
                },
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            16,
            groups.length > 1 ? 10 : 0,
            16,
            114,
          ),
          sliver: _loading && _config.nodes.isEmpty
              ? const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: ui.ActivityIndicator.page()),
                  ),
                )
              : visibleNodes.isEmpty
              ? SliverToBoxAdapter(
                  child: DashboardCard(
                    radius: 22,
                    padding: const EdgeInsets.symmetric(
                      vertical: 30,
                      horizontal: 18,
                    ),
                    child: Column(
                      spacing: 10,
                      children: [
                        Text(
                          _config.nodes.isEmpty
                              ? tr("暂未读取到 PassWall 节点")
                              : tr("没有匹配的节点"),
                          style: ui.AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                        if (_config.nodes.isEmpty)
                          ui.TonalButton(
                            label: tr("管理订阅并更新"),
                            onPressed: _openSubscriptionsSheet,
                          ),
                      ],
                    ),
                  ),
                )
              : SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: 98,
                  ),
                  delegate: SliverChildBuilderDelegate((context, idx) {
                    final node = visibleNodes[idx];
                    final selected = activeId == node.section;
                    final testing = _testingNodes.contains(node.section);
                    final latency = _nodeLatencies[node.section];
                    return ProxyNodeTile(
                      title: node.displayLabel,
                      badge: node.protocolBadge,
                      selected: selected,
                      testing: testing,
                      latencyMs: latency,
                      onSelect: () => unawaited(
                        _selectNode(node.section, isUdp: _editingUdp),
                      ),
                      onProbe: () => unawaited(_probeNode(node)),
                    );
                  }, childCount: visibleNodes.length),
                ),
        ),
      ],
    );
  }
}

// ==================== Subscriptions Sheet ====================

class _PassWallSubscriptionsSheet extends StatefulWidget {
  const _PassWallSubscriptionsSheet({
    required this.store,
    required this.config,
    required this.onChanged,
  });

  final RouterStore store;
  final PassWallConfig config;
  final VoidCallback onChanged;

  @override
  State<_PassWallSubscriptionsSheet> createState() =>
      _PassWallSubscriptionsSheetState();
}

class _PassWallSubscriptionsSheetState
    extends State<_PassWallSubscriptionsSheet> {
  late List<PassWallSubscription> _subs = [...widget.config.subscriptions];
  final TextEditingController _remarkCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  bool _showAdd = false;
  bool _busy = false;

  @override
  void dispose() {
    _remarkCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _reloadList() async {
    try {
      final cfg = await widget.store.client.fetchPassWallConfig(
        backend: widget.config.backend,
      );
      if (mounted) {
        setState(() => _subs = [...cfg.subscriptions]);
      }
      widget.onChanged();
    } catch (_) {}
  }

  Future<void> _addSub() async {
    dismissKeyboardFocus();
    final remark = _remarkCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (remark.isEmpty || url.isEmpty) {
      showToast(context, tr("请填写订阅备注与链接"), level: ui.BannerLevel.warning);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.store.client.savePassWallSubscription(
        backend: widget.config.backend,
        sub: PassWallSubscription(section: '', remark: remark, url: url),
      );
      _remarkCtrl.clear();
      _urlCtrl.clear();
      if (mounted) setState(() => _showAdd = false);
      await _reloadList();
      if (mounted) {
        showToast(context, tr("已添加订阅 {0}", [remark]), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("添加订阅失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSub(PassWallSubscription sub) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("删除订阅"),
      message: tr("确定移除订阅「{0}」？", [sub.remark]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.client.deletePassWallSubscription(
        backend: widget.config.backend,
        section: sub.section,
      );
      await _reloadList();
      if (mounted) {
        showToast(context, tr("已删除订阅 {0}", [sub.remark]), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("删除失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateAll() async {
    setState(() => _busy = true);
    try {
      final msg = await widget.store.client.updatePassWallSubscriptions(
        backend: widget.config.backend,
      );
      await _reloadList();
      if (mounted) {
        showToast(
          context,
          msg.split('\n').first,
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("更新订阅失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return FlClashSheetScaffold(
      title: tr("节点订阅管理"),
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: ui.FilledButton(
                onPressed: _busy ? null : _updateAll,
                child: _busy
                    ? const ui.ActivityIndicator(size: 16)
                    : Text(tr("更新全部订阅")),
              ),
            ),
            ui.TonalButton(
              label: _showAdd ? tr("收起") : tr("添加订阅"),
              glyph: AppIcons.plus,
              onPressed: () => setState(() => _showAdd = !_showAdd),
            ),
          ],
        ),
        if (_showAdd) ...[
          const SizedBox(height: 12),
          DashboardCard(
            radius: 20,
            padding: const EdgeInsets.all(14),
            child: ui.FilledInputTheme(
              borderRadius: ui.AppRadius.all(14),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  ui.TextField(
                    controller: _remarkCtrl,
                    decoration: ui.InputDecoration(hintText: tr("订阅名称 / 备注")),
                  ),
                  ui.TextField(
                    controller: _urlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: ui.InputDecoration(hintText: tr("订阅链接 URL")),
                  ),
                  ui.FilledButton(
                    onPressed: _busy ? null : _addSub,
                    child: Text(tr("保存订阅")),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (_subs.isEmpty)
          DashboardBlock(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: Text(
                tr("暂无订阅链接，点击上方「添加订阅」新增"),
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          SheetSectionCard(
            title: tr("已保存订阅 ({0})", [_subs.length]),
            children: [
              for (var i = 0; i < _subs.length; i++) ...[
                if (i > 0) const ui.Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              _subs[i].remark,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            Text(
                              _subs[i].url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      ui.IconButton(
                        tooltip: tr("删除订阅"),
                        onPressed: _busy ? null : () => _deleteSub(_subs[i]),
                        icon: ui.GlyphIcon(
                          AppIcons.trash,
                          size: 18,
                          color: cs.destructive,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

// ==================== Basic Settings Sheet ====================

class _PassWallSettingsSheet extends StatefulWidget {
  const _PassWallSettingsSheet({
    required this.store,
    required this.config,
    required this.onSaved,
  });

  final RouterStore store;
  final PassWallConfig config;
  final VoidCallback onSaved;

  @override
  State<_PassWallSettingsSheet> createState() => _PassWallSettingsSheetState();
}

class _PassWallSettingsSheetState extends State<_PassWallSettingsSheet> {
  late bool _localhostProxy = widget.config.localhostProxy;
  late bool _clientProxy = widget.config.clientProxy;
  late String _udpMode = const [
    'chnroute',
    'gfwlist',
    'global',
    'disable',
  ].contains(widget.config.udpProxyMode)
      ? widget.config.udpProxyMode
      : 'chnroute';
  late String _dnsShunt = const [
    'chinadns-ng',
    'dns2tcp',
    'udp',
  ].contains(widget.config.dnsShunt)
      ? widget.config.dnsShunt
      : 'chinadns-ng';
  late final TextEditingController _remoteDnsCtrl = TextEditingController(
    text: widget.config.remoteDns,
  );
  bool _saving = false;

  @override
  void dispose() {
    _remoteDnsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    setState(() => _saving = true);
    try {
      await widget.store.client.savePassWallSettings(
        backend: widget.config.backend,
        globalSection: widget.config.globalSection,
        localhostProxy: _localhostProxy,
        clientProxy: _clientProxy,
        udpProxyMode: _udpMode,
        dnsShunt: _dnsShunt,
        remoteDns: _remoteDnsCtrl.text,
        restart: widget.config.running,
      );
      widget.onSaved();
      if (mounted) {
        showToast(context, tr("PassWall 基础设置已保存"), level: ui.BannerLevel.success);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlClashSheetScaffold(
      title: tr("{0} 基础设置", [widget.config.displayName]),
      pillActions: [
        ui.IconButton(
          tooltip: tr("保存"),
          onPressed: _saving ? null : _save,
          icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        ),
      ],
      children: [
        SheetSectionCard(
          title: tr("代理开关"),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr("路由器本机代理"),
                      style: ui.AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ),
                  ui.Switch(
                    value: _localhostProxy,
                    onChanged: (v) => setState(() => _localhostProxy = v),
                  ),
                ],
              ),
            ),
            const ui.Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr("局域网客户端代理"),
                      style: ui.AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ),
                  ui.Switch(
                    value: _clientProxy,
                    onChanged: (v) => setState(() => _clientProxy = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SheetFieldLabel(tr("UDP 代理模式")),
        ui.SegmentedControl<String>(
          value: _udpMode,
          onChanged: (v) => setState(() => _udpMode = v),
          segments: [
            ('chnroute', tr("绕过大陆")),
            ('gfwlist', 'GFW'),
            ('global', tr("全局")),
            ('disable', tr("关闭")),
          ],
        ),
        const SizedBox(height: 14),
        SheetFieldLabel(tr("DNS 分流方式")),
        ui.SegmentedControl<String>(
          value: _dnsShunt,
          onChanged: (v) => setState(() => _dnsShunt = v),
          segments: const [
            ('chinadns-ng', 'ChinaDNS-NG'),
            ('dns2tcp', 'DNS2TCP'),
            ('udp', 'UDP'),
          ],
        ),
        const SizedBox(height: 14),
        SheetFieldLabel(tr("远程 DNS")),
        ui.FilledInputTheme(
          borderRadius: ui.AppRadius.all(14),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          child: ui.TextField(
            controller: _remoteDnsCtrl,
            decoration: const ui.InputDecoration(hintText: '1.1.1.1'),
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 46,
          child: ui.FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const ui.ActivityIndicator(size: 16)
                : Text(tr("保存并应用")),
          ),
        ),
      ],
    );
  }
}

// ==================== Run Logs Sheet ====================

class _PassWallLogsSheet extends StatefulWidget {
  const _PassWallLogsSheet({
    required this.store,
    required this.backend,
    required this.displayName,
  });

  final RouterStore store;
  final String backend;
  final String displayName;

  @override
  State<_PassWallLogsSheet> createState() => _PassWallLogsSheetState();
}

class _PassWallLogsSheetState extends State<_PassWallLogsSheet> {
  List<String> _lines = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final lines = await widget.store.client.fetchPassWallRunLog(
      backend: widget.backend,
    );
    if (mounted) {
      setState(() {
        _lines = lines;
        _loading = false;
      });
    }
  }

  Future<void> _clear() async {
    try {
      await widget.store.client.clearPassWallRunLog(backend: widget.backend);
      await _load();
      if (mounted) {
        showToast(context, tr("日志已清空"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("清空失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return FlClashSheetScaffold(
      title: tr("{0} 运行日志", [widget.displayName]),
      pillActions: [
        ui.IconButton(
          tooltip: tr("刷新"),
          onPressed: _load,
          icon: const ui.GlyphIcon(AppIcons.refresh, size: 18),
        ),
        ui.IconButton(
          tooltip: tr("复制全部"),
          onPressed: _lines.isEmpty
              ? null
              : () => copyWithToast(context, tr("PassWall 日志"), _lines.join('\n')),
          icon: const ui.GlyphIcon(ui.Glyphs.copy, size: 18),
        ),
      ],
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: ui.ActivityIndicator.page()),
          )
        else if (_lines.isEmpty)
          DashboardBlock(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: Text(
                tr("暂无运行日志"),
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else ...[
          Align(
            alignment: Alignment.centerRight,
            child: ui.TonalButton(
              label: tr("清空日志"),
              size: ui.TonalButtonSize.compact,
              onPressed: _clear,
            ),
          ),
          const SizedBox(height: 10),
          DashboardCard(
            radius: 18,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                for (final line in _lines.reversed)
                  Text(
                    line,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(
                          fontFamily: 'monospace',
                          color: cs.onSurfaceVariant,
                        ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
