import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/ios_scroll.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/openclash_controller.dart';
import '../../data/plugin_runtime.dart';
import '../../data/openclash_models.dart';
import '../../data/app_logger.dart';
import '../../data/router_store.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/perf_utils.dart';
import 'flclash_components.dart';
import 'openclash_connections_tab.dart';
import 'openclash_icon_library.dart';
import 'openclash_logs_tab.dart';
import 'openclash_overview_tab.dart';
import 'openclash_proxies_tab.dart';
import 'openclash_rules_tab.dart';
import 'openclash_sheets.dart';

import 'package:maofan_router/ui/language.dart';

/// Full FlClash + Zashboard OpenClash Control Workspace.
///
/// Features a Liquid Glass 4-tab `NavigationDock` (`概览 | 代理 | 连接 | 规则`),
/// FlClash bouncy spring search bar (`FlClashSearchScaffoldBar`), per-tab
/// fused glass bar actions & `[⋮]` PopupMenu, direct OpenWrt `/ubus` controls, and lazy-streaming
/// Mihomo REST/WebSocket APIs.
class OpenClashPage extends StatefulWidget {
  const OpenClashPage({
    super.key,
    required this.store,
    this.mihomoClientFactory,
    this.plugin,
    this.verifyAtEntry = false,
  });

  final RouterStore store;
  final PluginRuntime? plugin;
  final bool verifyAtEntry;
  final MihomoClientFactory? mihomoClientFactory;

  @override
  State<OpenClashPage> createState() => _OpenClashPageState();
}

class _OpenClashPageState extends State<OpenClashPage>
    with WidgetsBindingObserver {
  late final OpenClashController _ctrl = OpenClashController(
    store: widget.store,
    clientFactory: widget.mihomoClientFactory,
    initialPlugin: widget.plugin,
    verifyAtEntry: widget.verifyAtEntry,
  );
  late final PageController _pageController = PageController();
  final List<ScrollController> _scrolls = List.generate(
    4,
    (_) => PageListController(),
  );

  // Per-tab search state (tabs 1, 2, 3) driving FlClashSearchScaffoldBar.
  final ValueNotifier<bool> _idleSearchVisible = ValueNotifier<bool>(false);
  final TextEditingController _idleSearchCtrl = TextEditingController();

  final ValueNotifier<bool> _proxiesSearchVisible = ValueNotifier<bool>(false);
  final TextEditingController _proxiesSearchCtrl = TextEditingController();
  final GlobalKey<OpenClashProxiesTabState> _proxiesKey = GlobalKey();

  final ValueNotifier<bool> _connsSearchVisible = ValueNotifier<bool>(false);
  final TextEditingController _connsSearchCtrl = TextEditingController();

  final ValueNotifier<bool> _rulesSearchVisible = ValueNotifier<bool>(false);
  final TextEditingController _rulesSearchCtrl = TextEditingController();
  final ValueNotifier<int> _tabNotifier = ValueNotifier<int>(0);
  final DockScrollCollapseController _dockCollapse =
      DockScrollCollapseController();
  late final MergedListenable _barListenable;

  int _selected = 0;
  Animation<double>? _navigation;
  bool _navigationReported = false;
  bool _trustedFrameScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = ModalRoute.of(context)?.animation;
    if (identical(next, _navigation)) return;
    _navigation?.removeStatusListener(_navigationStatus);
    _navigation = next;
    next?.addStatusListener(_navigationStatus);
    if (next != null) _navigationStatus(next.status);
  }

  void _navigationStatus(AnimationStatus status) {
    if (_navigationReported || status != AnimationStatus.completed) return;
    _navigationReported = true;
    AppLogger.instance.event('openclash.page.navigationComplete');
  }

  List<String> get _tabTitles => [
    _ctrl.panelTitle,
    tr('代理'),
    tr('实时连接'),
    tr('规则'),
  ];

  @override
  void initState() {
    super.initState();
    AppLogger.instance.event('openclash.page.open', {
      'plugin': _ctrl.initialPlugin?.id ?? 'openclash',
    });
    _barListenable = MergedListenable([
      _ctrl.statusRevision,
      _ctrl.proxiesRevision,
      _ctrl.connectionsUiRevision,
      _proxiesSearchVisible,
      _connsSearchVisible,
      _rulesSearchVisible,
    ]);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppLogger.instance.event('openclash.page.firstFrame',
          {'entry':_ctrl.entry.value.name});
      }
    });
    unawaited(_ctrl.init());
  }

  @override
  void dispose() {
    AppLogger.instance.event('openclash.page.close', {
      'plugin': _ctrl.initialPlugin?.id ?? 'openclash',
    });
    _navigation?.removeStatusListener(_navigationStatus);
    WidgetsBinding.instance.removeObserver(this);
    _barListenable.dispose();
    _tabNotifier.dispose();
    _dockCollapse.dispose();
    _pageController.dispose();
    for (final s in _scrolls) {
      s.dispose();
    }
    _idleSearchVisible.dispose();
    _idleSearchCtrl.dispose();
    _proxiesSearchVisible.dispose();
    _proxiesSearchCtrl.dispose();
    _connsSearchVisible.dispose();
    _connsSearchCtrl.dispose();
    _rulesSearchVisible.dispose();
    _rulesSearchCtrl.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _ctrl.setAppPaused(true);
    } else if (state == AppLifecycleState.resumed) {
      _ctrl.setAppPaused(false);
    }
  }

  ValueNotifier<bool> get _activeSearchVisible => switch (_selected) {
    1 => _proxiesSearchVisible,
    2 => _connsSearchVisible,
    3 => _rulesSearchVisible,
    _ => _idleSearchVisible,
  };

  TextEditingController get _activeSearchCtrl => switch (_selected) {
    1 => _proxiesSearchCtrl,
    2 => _connsSearchCtrl,
    3 => _rulesSearchCtrl,
    _ => _idleSearchCtrl,
  };

  String get _activeSearchHint => switch (_selected) {
    1 => tr("搜索策略组、节点名称或协议…"),
    2 => tr("搜索域名、IP、规则、节点或进程…"),
    3 => tr("搜索域名、规则集、目标代理或类型…"),
    _ => tr("搜索…"),
  };

  void _closeActiveSearch() {
    final flag = _activeSearchVisible;
    if (flag.value) {
      flag.value = false;
      _activeSearchCtrl.clear();
    }
    dismissKeyboardFocus();
  }

  void _selectTab(int idx) {
    _closeActiveSearch();
    _dockCollapse.expand();
    if (idx == _selected) {
      final sc = _scrolls[idx];
      if (sc.hasClients && sc.offset > 0) {
        unawaited(
          sc.animateTo(
            0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      }
      return;
    }
    setState(() => _selected = idx);
    _tabNotifier.value = idx;
    _ctrl.setActiveTab(idx);
    unawaited(
      _pageController.animateToPage(
        idx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onPageChanged(int idx) {
    _closeActiveSearch();
    _dockCollapse.expand();
    if (_selected == idx) return;
    setState(() => _selected = idx);
    _tabNotifier.value = idx;
    _ctrl.setActiveTab(idx);
  }

  void _toggleSearch(
    ValueNotifier<bool> flag,
    TextEditingController controller,
  ) {
    final next = !flag.value;
    flag.value = next;
    if (!next) {
      controller.clear();
      dismissKeyboardFocus();
    }
  }

  void _openSettings() {
    dismissKeyboardFocus();
    Navigator.of(context).push(
      ui.CardPageRoute<void>(
        builder: (_) => OpenClashSettingsPage(ctrl: _ctrl),
      ),
    );
  }

  void _openLogsPage() {
    dismissKeyboardFocus();
    Navigator.of(context).push(
      ui.CardPageRoute<void>(builder: (_) => OpenClashLogsPage(ctrl: _ctrl)),
    );
  }

  void _openUpdateSheet() {
    dismissKeyboardFocus();
    showOpenClashUpdateSheet(context, _ctrl);
  }

  Future<void> _testActiveGroup() async {
    final groups = _ctrl.orderedGroups;
    if (groups.isEmpty) return;
    final groupName = _ctrl.selectedGroupName ?? groups.first.name;
    final res = await _ctrl.testGroupDelay(groupName);
    if (mounted) showActionToast(context, res);
  }

  List<Widget> _buildPillActions(BuildContext barCtx) {
    return switch (_selected) {
      0 => [
        BarRefreshIconButton(
          busy: _ctrl.busyNotifier,
          onPressed: () => unawaited(_ctrl.refreshAll(showIndicator: true)),
        ),
        if (!_ctrl.isPlugin)
          ui.IconButton(
            tooltip: tr("OpenClash 设置"),
            onPressed: _openSettings,
            icon: const ui.GlyphIcon(AppIcons.settings, size: 20),
          ),
      ],
      // FlClash Screenshot-2 exact fused glass capsule: `[🔍 ⚡]`
      1 => [
        ui.IconButton(
          tooltip: tr("搜索节点"),
          onPressed: () =>
              _toggleSearch(_proxiesSearchVisible, _proxiesSearchCtrl),
          icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
        ),
        ui.IconButton(
          tooltip: tr("测试当前策略组延迟"),
          onPressed: _ctrl.mihomoConnected ? _testActiveGroup : null,
          icon: const ui.GlyphIcon(AppIcons.bolt, size: 20),
        ),
      ],
      2 => [
        ui.IconButton(
          tooltip: tr("搜索连接"),
          onPressed: () => _toggleSearch(_connsSearchVisible, _connsSearchCtrl),
          icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
        ),
        ui.IconButton(
          tooltip: _ctrl.connectionsPaused ? tr("恢复实时刷新") : tr("暂停实时刷新"),
          onPressed: _ctrl.mihomoConnected
              ? _ctrl.toggleConnectionsPaused
              : null,
          icon: ui.GlyphIcon(
            _ctrl.connectionsPaused ? AppIcons.play : AppIcons.pause,
            size: 19,
          ),
        ),
      ],
      _ => [
        ui.IconButton(
          tooltip: tr("搜索规则"),
          onPressed: () => _toggleSearch(_rulesSearchVisible, _rulesSearchCtrl),
          icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
        ),
        BarRefreshIconButton(
          busy: _ctrl.busyNotifier,
          onPressed: () => unawaited(_ctrl.refreshRules()),
        ),
      ],
    };
  }

  ui.PopupMenuItem get _logsMenuItem => ui.PopupMenuItem(
    label: tr("运行日志"),
    glyph: AppIcons.logs,
    onPressed: _openLogsPage,
  );

  ui.PopupMenuItem get _updateMenuItem => ui.PopupMenuItem(
    label: _ctrl.hasAnyUpdate ? tr("检查与更新 (有新版本)") : tr("检查与更新"),
    glyph: AppIcons.download,
    onPressed: _openUpdateSheet,
  );

  List<ui.PopupMenuItem> _buildMenuItems(BuildContext barCtx) {
    if (_ctrl.isPlugin && _selected == 0) {
      return [
        _logsMenuItem,
        if (_ctrl.serviceStatusKnown && _ctrl.serviceRunning)
          ui.PopupMenuItem(
            label: tr("重启服务"),
            glyph: AppIcons.reset,
            section: const ui.PopupMenuSection(),
            onPressed: () async {
              final res = await _ctrl.controlService(
                'restart',
                expectedPlugin: _ctrl.plugin,
              );
              if (mounted) showActionToast(context, res);
            },
          ),
      ];
    }
    if (_ctrl.isPlugin && _selected == 3) return [_logsMenuItem];
    return switch (_selected) {
      0 => [
        _logsMenuItem,
        if (!_ctrl.isPlugin) _updateMenuItem,
        ui.PopupMenuItem(
          label: tr("配置文件管理"),
          glyph: AppIcons.config,
          section: const ui.PopupMenuSection(),
          onPressed: () => showOpenClashConfigsSheet(context, _ctrl),
        ),
        ui.PopupMenuItem(
          label: tr("订阅管理与更新"),
          glyph: AppIcons.link,
          onPressed: () => showOpenClashSubscriptionsSheet(context, _ctrl),
        ),
        ui.PopupMenuItem(
          label: tr("内核与规则维护"),
          glyph: AppIcons.bolt,
          section: const ui.PopupMenuSection(),
          onPressed: () => showOpenClashMaintenanceSheet(context, _ctrl),
        ),
        ui.PopupMenuItem(
          label: tr("DNS 解析查询"),
          glyph: AppIcons.globe,
          onPressed: () => showOpenClashDnsQuerySheet(context, _ctrl),
        ),
        if (_ctrl.uci.running)
          ui.PopupMenuItem(
            label: tr("重启 OpenClash"),
            glyph: AppIcons.reset,
            section: const ui.PopupMenuSection(),
            danger: true,
            onPressed: () async {
              final res = await _ctrl.controlService('restart');
              if (mounted) showActionToast(context, res);
            },
          ),
      ],
      1 => [
        ui.PopupMenuItem(
          label: tr("滚动到已选"),
          glyph: AppIcons.locate,
          onPressed: () => _proxiesKey.currentState?.scrollToSelected(),
        ),
        ui.PopupMenuItem(
          label: tr("显示方式"),
          glyph: AppIcons.grid,
          subItems: [
            for (final style in ProxyViewStyle.values)
              ui.PopupMenuItem(
                label: style.label,
                checked: _ctrl.proxyViewStyle == style,
                onPressed: () => unawaited(_ctrl.setProxyViewStyle(style)),
              ),
            for (final entry in [
              (1, tr("单列视图")),
              (2, tr("双列网格")),
              (3, tr("三列紧凑")),
            ])
              ui.PopupMenuItem(
                label: entry.$2,
                section: entry.$1 == 1 ? const ui.PopupMenuSection() : null,
                checked: _ctrl.proxyColumns == entry.$1,
                onPressed: () => unawaited(_ctrl.setProxyColumns(entry.$1)),
              ),
          ],
        ),
        ui.PopupMenuItem(
          label: tr("排序"),
          glyph: ui.Glyphs.sort,
          subItems: [
            for (final mode in ProxySortMode.values)
              ui.PopupMenuItem(
                label: mode.label,
                checked: _ctrl.proxySortMode == mode,
                onPressed: () => unawaited(_ctrl.setProxySortMode(mode)),
              ),
          ],
        ),
        ui.PopupMenuItem(
          label: tr("筛选"),
          glyph: AppIcons.filter,
          subItems: [
            ui.PopupMenuItem(
              label: tr("隐藏超时代理"),
              glyph: ui.Glyphs.eyeOff,
              checked: _ctrl.hideUnavailableProxies,
              onPressed: () => unawaited(
                _ctrl.setHideUnavailableProxies(!_ctrl.hideUnavailableProxies),
              ),
            ),
            ui.PopupMenuItem(
              label: tr("显示隐藏分组"),
              glyph: ui.Glyphs.eye,
              checked: _ctrl.showHiddenGroups,
              onPressed: () =>
                  unawaited(_ctrl.setShowHiddenGroups(!_ctrl.showHiddenGroups)),
            ),
          ],
        ),
        ui.PopupMenuItem(
          label: tr("测速设置"),
          glyph: AppIcons.timer,
          onPressed: () => showOpenClashSpeedtestConfigSheet(context, _ctrl),
        ),
        ui.PopupMenuItem(
          label: _ctrl.totalLoadedIcons > 0 || _ctrl.iconReflectRules.isNotEmpty
              ? tr("节点组图标库 ({0}/{1})", [
                  _ctrl.matchedGroupIconCount,
                  _ctrl.orderedGroups.length,
                ])
              : tr("节点组图标库"),
          glyph: AppIcons.palette,
          onPressed: () => showOpenClashIconLibrarySheet(context, _ctrl),
        ),
      ],
      2 => [
        ui.PopupMenuItem(
          label: tr("排序方式"),
          glyph: ui.Glyphs.sort,
          subItems: [
            for (final mode in ConnectionSortMode.values)
              ui.PopupMenuItem(
                label: mode.label,
                checked: _ctrl.connectionSortMode == mode,
                onPressed: () => _ctrl.setConnectionSort(mode),
              ),
          ],
        ),
        ui.PopupMenuItem(
          label: tr("排序方向"),
          glyph: AppIcons.connections,
          subItems: [
            ui.PopupMenuItem(
              label: tr("降序（高到低）"),
              checked: !_ctrl.connectionSortAsc,
              onPressed: () =>
                  _ctrl.setConnectionSort(_ctrl.connectionSortMode, asc: false),
            ),
            ui.PopupMenuItem(
              label: tr("升序（低到高）"),
              checked: _ctrl.connectionSortAsc,
              onPressed: () =>
                  _ctrl.setConnectionSort(_ctrl.connectionSortMode, asc: true),
            ),
          ],
        ),
        if (_ctrl.showClosedConnections)
          ui.PopupMenuItem(
            label: tr("清空已关闭历史"),
            glyph: AppIcons.trash,
            section: const ui.PopupMenuSection(),
            onPressed: _ctrl.clearClosedConnections,
          )
        else ...[
          ui.PopupMenuItem(
            label: tr("断开当前筛选连接"),
            glyph: ui.Glyphs.close,
            section: const ui.PopupMenuSection(),
            onPressed: () async {
              final targets = _ctrl.filteredConnections(
                query: _connsSearchVisible.value ? _connsSearchCtrl.text : '',
              );
              final res = await _ctrl.closeFilteredConnections(targets);
              if (mounted) showActionToast(context, res);
            },
          ),
          ui.PopupMenuItem(
            label: tr("断开全部连接"),
            glyph: AppIcons.trash,
            danger: true,
            onPressed: () async {
              final ok = await showConfirmDialog(
                context,
                title: tr("断开全部连接"),
                message: tr("确定要强制关闭当前全部活动代理连接吗？"),
                confirmLabel: tr("全部断开"),
                destructive: true,
              );
              if (!ok || !mounted) return;
              final res = await _ctrl.closeAllConnections();
              if (mounted) showActionToast(context, res);
            },
          ),
        ],
        ui.PopupMenuItem(
          label: tr("运行日志"),
          glyph: AppIcons.logs,
          section: const ui.PopupMenuSection(),
          onPressed: _openLogsPage,
        ),
        if (!_ctrl.isPlugin) _updateMenuItem,
      ],
      _ => [
        ui.PopupMenuItem(
          label: tr("更新全部远程规则集"),
          glyph: AppIcons.refresh,
          onPressed: () async {
            final res = await _ctrl.updateAllRuleProviders();
            if (mounted) showActionToast(context, res);
          },
        ),
        ui.PopupMenuItem(
          label: tr("热重载内核配置"),
          glyph: AppIcons.bolt,
          section: const ui.PopupMenuSection(),
          onPressed: () async {
            final res = await _ctrl.reloadCoreConfig();
            if (mounted) showActionToast(context, res);
          },
        ),
        ui.PopupMenuItem(
          label: tr("运行日志"),
          glyph: AppIcons.logs,
          section: const ui.PopupMenuSection(),
          onPressed: _openLogsPage,
        ),
        if (!_ctrl.isPlugin) _updateMenuItem,
      ],
    };
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ManagementEntry>(
    valueListenable: _ctrl.entry,
    builder: (context, state, _) {
      if (state == ManagementEntry.ready) {
        if (!_trustedFrameScheduled && widget.verifyAtEntry) {
          _trustedFrameScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _ctrl.entry.value == ManagementEntry.ready) {
              AppLogger.instance.event('openclash.page.trustedFrame');
            }
          });
        }
        return Semantics(
          container: true,
          explicitChildNodes: true,
          identifier: 'openclash_overview_ready',
          child: _workspace(context),
        );
      }
      // Never expose management menus, cached data or operations on a shell
      // awaiting its *own* fresh router/service proof.
      return ui.PrismScaffold(
        backgroundColor: ui.SurfaceLevel.page.colorOf(context.colorScheme),
        topBackdrop: const TopThemeGradient(),
        bar: FlClashSearchScaffoldBar(
          title: Text(_ctrl.panelTitle),
          searchOpen: _idleSearchVisible,
          searchController: _idleSearchCtrl,
          searchHint: '',
          onCloseSearch: () {},
          pillActionsBuilder: (_) => const [],
          menuBuilder: (_) => null,
        ),
        body: state == ManagementEntry.verifying
            ? _unverifiedOverview(context)
            : Center(child: Text(tr('无法确认 OpenClash 控制器归属'))),
      );
    },
  );

  List<ui.NavigationDockDestination> get _destinations => [
    ui.NavigationDockDestination(glyph: AppIcons.dashboard, label: tr("概览")),
    ui.NavigationDockDestination(glyph: AppIcons.globe, label: tr("代理")),
    ui.NavigationDockDestination(
      glyph: AppIcons.connections,
      label: tr("实时连接"),
    ),
    ui.NavigationDockDestination(glyph: AppIcons.rules, label: tr("规则")),
  ];

  /// Only geometry and fixed labels: the real workspace is not mounted,
  /// no service/network state can be painted, and no operation is reachable.
  Widget _unverifiedOverview(BuildContext context) {
    Widget metric(String title) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 5,
        children: [
          Text(tr(title), style: ui.AppTextStyle.caption1.of(context)),
          Text('—', style: ui.AppTextStyle.headline.of(context)),
        ],
      ),
    );
    return Semantics(
      container: true,
      identifier: 'openclash_verifying',
      explicitChildNodes: true,
      child: Stack(
        children: [
          ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.paddingOf(context).top + 8,
              16,
              114,
            ),
            children: [
              DashboardCard(
                radius: 24,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        const ui.ActivityIndicator(),
                        Expanded(
                          child: Text(
                            tr('正在验证服务归属'),
                            style: ui.AppTextStyle.headline.of(context),
                          ),
                        ),
                      ],
                    ),
                    Row(children: [metric('上行'), metric('下行'), metric('核心内存')]),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              DashboardCard(
                radius: 24,
                padding: const EdgeInsets.all(16),
                child: Row(children: [metric('出站模式'), metric('活动连接')]),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.65,
                  child: ui.NavigationDock(
                    destinations: _destinations,
                    selectedIndex: 0,
                    onSelected: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _workspace(BuildContext context) {
    final cs = context.colorScheme;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: FlClashSearchScaffoldBar(
        showBack: true,
        title: Text(_tabTitles[_selected]),
        searchOpen: _activeSearchVisible,
        searchController: _activeSearchCtrl,
        searchHint: _activeSearchHint,
        onCloseSearch: _closeActiveSearch,
        listenable: _barListenable,
        loading: _ctrl.busyNotifier,
        pillActionsBuilder: _buildPillActions,
        menuBuilder: (barCtx) =>
            () => _buildMenuItems(barCtx),
      ),
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _dockCollapse.handleScrollNotification,
            child: PageView(
              controller: _pageController,
              physics: const PageScrollPhysics(parent: ClampingScrollPhysics()),
              onPageChanged: _onPageChanged,
              children: [
                ui.KeepScope(
                  child: ExcludeFocus(
                    excluding: _selected != 0,
                    child: FocusScope(
                      child: RepaintBoundary(
                        child: OpenClashOverviewTab(
                          ctrl: _ctrl,
                          scrollController: _scrolls[0],
                          onJumpTab: _selectTab,
                          pageController: _pageController,
                          activeTabListenable: _tabNotifier,
                          tabIndex: 0,
                        ),
                      ),
                    ),
                  ),
                ),
                ui.KeepScope(
                  child: ExcludeFocus(
                    excluding: _selected != 1,
                    child: FocusScope(
                      child: RepaintBoundary(
                        child: OpenClashProxiesTab(
                          key: _proxiesKey,
                          ctrl: _ctrl,
                          scrollController: _scrolls[1],
                          searchVisible: _proxiesSearchVisible,
                          searchController: _proxiesSearchCtrl,
                          onJumpOverview: () => _selectTab(0),
                          pageController: _pageController,
                          activeTabListenable: _tabNotifier,
                          tabIndex: 1,
                        ),
                      ),
                    ),
                  ),
                ),
                ui.KeepScope(
                  child: ExcludeFocus(
                    excluding: _selected != 2,
                    child: FocusScope(
                      child: RepaintBoundary(
                        child: OpenClashConnectionsTab(
                          ctrl: _ctrl,
                          scrollController: _scrolls[2],
                          searchVisible: _connsSearchVisible,
                          searchController: _connsSearchCtrl,
                          onJumpOverview: () => _selectTab(0),
                          pageController: _pageController,
                          activeTabListenable: _tabNotifier,
                          tabIndex: 2,
                        ),
                      ),
                    ),
                  ),
                ),
                ui.KeepScope(
                  child: ExcludeFocus(
                    excluding: _selected != 3,
                    child: FocusScope(
                      child: RepaintBoundary(
                        child: OpenClashRulesTab(
                          ctrl: _ctrl,
                          scrollController: _scrolls[3],
                          searchVisible: _rulesSearchVisible,
                          searchController: _rulesSearchCtrl,
                          onJumpOverview: () => _selectTab(0),
                          pageController: _pageController,
                          activeTabListenable: _tabNotifier,
                          tabIndex: 3,
                        ),
                      ),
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
                destinations: _destinations,
                selectedIndex: _selected,
                onSelected: _selectTab,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
