import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/ios_scroll.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/app_logger.dart';
import '../../data/router_store.dart';
import '../../data/ubus_homeproxy_ext.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/proxy_components.dart';
import '../openclash/flclash_components.dart';
import '../openclash/openclash_sheets.dart';
import 'homeproxy_groups_sheets.dart';
import 'package:maofan_router/ui/language.dart';

/// Streamlined FlClash + PrismUI HomeProxy (`immortalwrt/homeproxy`) Workspace.
///
/// Mirrors OpenClash & PassWall's visual language (wavy FlClash Hero card,
/// morphing Liquid Glass start/stop toggle, floating 2-tab `NavigationDock`
/// with scroll-up collapse, standalone node search button, Bento node grid)
/// backed directly by `/etc/config/homeproxy`, `service.list`, and `luci.homeproxy`.
class HomeProxyPage extends StatefulWidget {
  const HomeProxyPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<HomeProxyPage> createState() => _HomeProxyPageState();
}

class _HomeProxyPageState extends State<HomeProxyPage> {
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
  HomeProxyConfig _config = const HomeProxyConfig();
  bool _loading = true;
  bool _serviceBusy = false;
  bool _updatingSubs = false;
  String? _loadError;
  int _switchSeq = 0;
  Timer? _reloadTimer;
  bool _pendingRestartOnDispose = false;

  // Connectivity check state (`baidu` | `google`) -> null=unchecked, true/false
  final Map<String, bool?> _connResults = {'baidu': null, 'google': null};
  final Set<String> _connChecking = {};

  // Nodes tab state
  bool _editingUdp = false;
  String _selectedGroup = tr("全部");
  final Map<String, int> _nodeLatencies = {};
  final Set<String> _testingNodes = {};

  @override
  void initState() {
    super.initState();
    AppLogger.instance.event('homeproxy.page.open');
    final sum = widget.store.homeProxy;
    _config = HomeProxyConfig(
      installed: sum.installed,
      running: sum.running,
      statusKnown: sum.statusKnown,
      serverRunning: sum.serverRunning,
      enabled: sum.enabled,
      version: sum.version,
      features: HomeProxyFeatures(version: sum.coreVersion),
      mainNode: sum.mainNodeId.isEmpty ? 'nil' : sum.mainNodeId,
      mainUdpNode: sum.mainUdpNodeId.isEmpty ? 'same' : sum.mainUdpNodeId,
      routingMode: sum.routingMode.isEmpty
          ? 'bypass_mainland_china'
          : sum.routingMode,
      proxyMode: sum.proxyMode.isEmpty ? 'redirect_tproxy' : sum.proxyMode,
      ipv6Support: sum.ipv6Support,
    );
    _nodeSearchCtrl.addListener(_onSearchChanged);
    _nodeSearchVisible.addListener(_onSearchChanged);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    AppLogger.instance.event('homeproxy.page.close');
    _reloadTimer?.cancel();
    if (_pendingRestartOnDispose) {
      _pendingRestartOnDispose = false;
      unawaited(
        widget.store.client
            .controlHomeProxyService('restart')
            .catchError((_) {}),
      );
    }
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

  void _syncStoreSummary(HomeProxyConfig cfg) {
    _config = cfg;
    widget.store.homeProxy = cfg.toSummary();
    widget.store.notifyAppsUpdated();
  }

  Future<void> _refresh({
    bool silent = false,
    bool includeStatic = true,
  }) => AppLogger.instance.trace('homeproxy.refresh', () async {
    AppLogger.instance.event('homeproxy.sync', {
      'silent': silent, 'includeStatic': includeStatic,
    });
    if (!silent) {
      _busyNotifier.value = true;
      _loadError = null;
      _bump();
    }
    try {
      final cfg = await widget.store.client.fetchHomeProxyConfig(
        previous: _config,
        includeStatic: includeStatic,
      );
      if (!mounted) return;
      _loading = false;
      _syncStoreSummary(cfg);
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

  void _scheduleBackgroundReload(int seq, {required bool alreadyTriggered}) {
    AppLogger.instance.event('homeproxy.reloadScheduled', {
      'sequence':seq, 'restart':!alreadyTriggered, 'coalesced':_reloadTimer?.isActive ?? false,
    });
    _reloadTimer?.cancel();
    _pendingRestartOnDispose = !alreadyTriggered;
    final client = widget.store.client;

    Future<void> runReload() async {
      _pendingRestartOnDispose = false;
      if (!mounted || seq != _switchSeq) return;
      _busyNotifier.value = true;
      try {
        if (!alreadyTriggered) {
          await client.controlHomeProxyService('restart');
        }
        if (!mounted || seq != _switchSeq) return;
        await _refresh(silent: true, includeStatic: false);
      } catch (e) {
        if (mounted && seq == _switchSeq) {
          showToast(
            context,
            tr("HomeProxy 重载失败：{0}", [e]),
            level: ui.BannerLevel.error,
          );
        }
      } finally {
        if (mounted && seq == _switchSeq) {
          _busyNotifier.value = false;
        }
      }
    }

    if (client.isMocked) {
      unawaited(runReload());
      return;
    }

    // Coalesce rapid taps so switching through several nodes triggers only one
    // router reload; when `uci.apply` already fired `procd` reload_config, wait
    // briefly and perform a 2-RPC lightweight sync instead of restarting twice.
    _reloadTimer = Timer(
      Duration(milliseconds: alreadyTriggered ? 1400 : 260),
      () => unawaited(runReload()),
    );
  }

  void _closeSearch() {
    if (_nodeSearchVisible.value) {
      _nodeSearchVisible.value = false;
      _nodeSearchCtrl.clear();
    }
    dismissKeyboardFocus();
  }

  void _selectTab(int idx) {
    AppLogger.instance.event('homeproxy.tab', {'from': _selected, 'to': idx});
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
    if (!_config.statusKnown) return;
    final running = _config.running;
    if (running) {
      final ok = await showConfirmDialog(
        context,
        title: tr("停止 HomeProxy"),
        message: tr("确定要停止路由器上的 HomeProxy (sing-box) 代理服务吗？"),
        confirmLabel: tr("停止"),
        destructive: true,
      );
      if (!ok || !mounted) return;
    } else if (!_config.canStartClient && !_config.serverEnabled) {
      showToast(
        context,
        tr("请先在「节点」页选择一个主节点后再启动"),
        level: ui.BannerLevel.warning,
      );
      return;
    }
    setState(() => _serviceBusy = true);
    try {
      await widget.store.client.controlHomeProxyService(
        running ? 'stop' : 'start',
      );
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _refresh(silent: true, includeStatic: false);
      if (mounted) {
        showToast(
          context,
          tr("HomeProxy 已{0}", [running ? tr("停止") : tr("启动")]),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("HomeProxy 操作失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _restartService() async {
    if (!_config.statusKnown) return;
    if (!_config.canStartClient && !_config.serverEnabled) {
      showToast(context, tr("请先选择主节点"), level: ui.BannerLevel.warning);
      return;
    }
    setState(() => _serviceBusy = true);
    try {
      await widget.store.client.controlHomeProxyService('restart');
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await _refresh(silent: true, includeStatic: false);
      if (mounted) {
        showToast(context, tr("HomeProxy 已重启"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("重启失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _setRoutingMode(String mode) async {
    if (mode == _config.routingMode) return;
    final seq = ++_switchSeq;
    _reloadTimer?.cancel();
    final prev = _config;
    final optimistic = prev.copyWith(routingMode: mode);
    _syncStoreSummary(optimistic);
    _busyNotifier.value = true;
    _bump();
    try {
      await widget.store.client.setHomeProxyRoutingMode(mode, restart: false);
      if (!mounted || seq != _switchSeq) return;
      final alreadyTriggered =
          widget.store.client.lastUciCommitTriggeredReload;
      showToast(
        context,
        prev.running
            ? tr("已切换为{0}（正在应用）", [homeProxyRoutingModeLabel(mode)])
            : tr("已切换为{0}", [homeProxyRoutingModeLabel(mode)]),
        level: ui.BannerLevel.success,
      );
      if (prev.running) {
        _scheduleBackgroundReload(seq, alreadyTriggered: alreadyTriggered);
      } else {
        _busyNotifier.value = false;
      }
    } catch (e) {
      if (mounted && seq == _switchSeq) {
        _syncStoreSummary(prev);
        _busyNotifier.value = false;
        _bump();
        showToast(context, tr("切换路由模式失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _selectNode(String nodeId, {required bool isUdp}) async {
    if ((isUdp && nodeId == _config.mainUdpNode) ||
        (!isUdp && nodeId == _config.mainNode)) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    final seq = ++_switchSeq;
    _reloadTimer?.cancel();
    final prev = _config;
    final optimistic = isUdp
        ? prev.copyWith(mainUdpNode: nodeId)
        : prev.copyWith(mainNode: nodeId);
    _syncStoreSummary(optimistic);
    _busyNotifier.value = true;
    _bump();
    try {
      await widget.store.client.selectHomeProxyNode(
        mainNode: isUdp ? null : nodeId,
        mainUdpNode: isUdp ? nodeId : null,
        restart: false,
      );
      if (!mounted || seq != _switchSeq) return;
      final alreadyTriggered =
          widget.store.client.lastUciCommitTriggeredReload;
      final label = isUdp
          ? optimistic.activeUdpNodeLabel
          : optimistic.activeMainNodeLabel;
      showToast(
        context,
        prev.running
            ? tr("已切换 {0} 节点：{1}（正在应用）", [isUdp ? 'UDP' : 'TCP', label])
            : tr("已切换 {0} 节点：{1}", [isUdp ? 'UDP' : 'TCP', label]),
        level: ui.BannerLevel.success,
      );
      if (prev.running) {
        _scheduleBackgroundReload(seq, alreadyTriggered: alreadyTriggered);
      } else {
        _busyNotifier.value = false;
      }
    } catch (e) {
      if (mounted && seq == _switchSeq) {
        _syncStoreSummary(prev);
        _busyNotifier.value = false;
        _bump();
        showToast(context, tr("切换节点失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _checkSite(String site) async {
    if (_connChecking.contains(site)) return;
    setState(() => _connChecking.add(site));
    try {
      final ok = await widget.store.client.checkHomeProxyConnection(site);
      if (!mounted) return;
      setState(() => _connResults[site] = ok);
    } catch (_) {
      if (!mounted) return;
      setState(() => _connResults[site] = false);
    } finally {
      if (mounted) setState(() => _connChecking.remove(site));
    }
  }

  Future<void> _probeNode(HomeProxyNode node) async {
    if (_testingNodes.contains(node.section)) return;
    setState(() => _testingNodes.add(node.section));
    try {
      final ms = await widget.store.client.probeHomeProxyNodeLatency(node);
      if (!mounted) return;
      setState(() => _nodeLatencies[node.section] = ms);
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
    if (_config.subscriptions.isEmpty) {
      _openSubscriptionsSheet();
      return;
    }
    setState(() => _updatingSubs = true);
    _busyNotifier.value = true;
    try {
      final msg = await widget.store.client.updateHomeProxySubscriptions();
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

  Future<void> _setDefaultOutbound(String outbound) async {
    if (outbound == _config.defaultOutbound) return;
    unawaited(HapticFeedback.selectionClick());
    final seq = ++_switchSeq;
    _reloadTimer?.cancel();
    final prev = _config;
    final optimistic = prev.copyWith(defaultOutbound: outbound);
    _syncStoreSummary(optimistic);
    _busyNotifier.value = true;
    _bump();
    try {
      await widget.store.client.setHomeProxyDefaultOutbound(
        outbound,
        restart: false,
      );
      if (!mounted || seq != _switchSeq) return;
      final alreadyTriggered =
          widget.store.client.lastUciCommitTriggeredReload;
      showToast(
        context,
        prev.running
            ? tr("默认出站已切换：{0}（正在应用）", [optimistic.defaultOutboundLabel])
            : tr("默认出站已切换：{0}", [optimistic.defaultOutboundLabel]),
        level: ui.BannerLevel.success,
      );
      if (prev.running) {
        _scheduleBackgroundReload(seq, alreadyTriggered: alreadyTriggered);
      } else {
        _busyNotifier.value = false;
      }
    } catch (e) {
      if (mounted && seq == _switchSeq) {
        _syncStoreSummary(prev);
        _busyNotifier.value = false;
        _bump();
        showToast(context, tr("切换默认出站失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _toggleRoutingNode(HomeProxyRoutingNode rn, bool enabled) async {
    if (rn.enabled == enabled) return;
    unawaited(HapticFeedback.selectionClick());
    final seq = ++_switchSeq;
    _reloadTimer?.cancel();
    final prev = _config;
    final nextNodes = [
      for (final item in prev.routingNodes)
        item.section == rn.section ? item.copyWith(enabled: enabled) : item,
    ];
    final optimistic = prev.copyWith(routingNodes: nextNodes);
    _syncStoreSummary(optimistic);
    _busyNotifier.value = true;
    _bump();
    try {
      await widget.store.client.toggleHomeProxyRoutingNode(
        rn.section,
        enabled,
        restart: false,
      );
      if (!mounted || seq != _switchSeq) return;
      final alreadyTriggered =
          widget.store.client.lastUciCommitTriggeredReload;
      if (prev.running) {
        _scheduleBackgroundReload(seq, alreadyTriggered: alreadyTriggered);
      } else {
        _busyNotifier.value = false;
      }
    } catch (e) {
      if (mounted && seq == _switchSeq) {
        _syncStoreSummary(prev);
        _busyNotifier.value = false;
        _bump();
        showToast(context, tr("更新出站组失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  void _openUrltestSheet({
    required bool isUdp,
    bool activateUrltest = false,
  }) {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => HomeProxyUrltestSheet(
          store: widget.store,
          config: _config,
          isUdp: isUdp,
          activateUrltest: activateUrltest,
          latencies: _nodeLatencies,
          onSaved: ({
            required nodeIds,
            required interval,
            required tolerance,
            required activated,
          }) {
            final seq = ++_switchSeq;
            _reloadTimer?.cancel();
            final next = isUdp
                ? _config.copyWith(
                    mainUdpNode: activated ? 'urltest' : null,
                    mainUdpUrltestNodes: nodeIds,
                    mainUdpUrltestInterval: interval,
                    mainUdpUrltestTolerance: tolerance,
                  )
                : _config.copyWith(
                    mainNode: activated ? 'urltest' : null,
                    mainUrltestNodes: nodeIds,
                    mainUrltestInterval: interval,
                    mainUrltestTolerance: tolerance,
                  );
            _syncStoreSummary(next);
            _bump();
            if (_config.running) {
              _busyNotifier.value = true;
              _scheduleBackgroundReload(
                seq,
                alreadyTriggered:
                    widget.store.client.lastUciCommitTriggeredReload,
              );
            }
          },
        ),
      ),
    );
  }

  void _openRoutingNodeSheet([HomeProxyRoutingNode? routingNode]) {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => HomeProxyRoutingNodeSheet(
          store: widget.store,
          config: _config,
          routingNode: routingNode,
          latencies: _nodeLatencies,
          onSaved: (saved) {
            final seq = ++_switchSeq;
            _reloadTimer?.cancel();
            final exists = _config.routingNodes.any(
              (r) => r.section == saved.section,
            );
            final nextList = exists
                ? [
                    for (final r in _config.routingNodes)
                      r.section == saved.section ? saved : r,
                  ]
                : [..._config.routingNodes, saved];
            _syncStoreSummary(_config.copyWith(routingNodes: nextList));
            _bump();
            if (_config.running) {
              _busyNotifier.value = true;
              _scheduleBackgroundReload(
                seq,
                alreadyTriggered:
                    widget.store.client.lastUciCommitTriggeredReload,
              );
            }
          },
          onDeleted: (deletedSection) {
            final seq = ++_switchSeq;
            _reloadTimer?.cancel();
            final nextList = _config.routingNodes
                .where((r) => r.section != deletedSection)
                .toList();
            final nextDefault = _config.defaultOutbound == deletedSection
                ? 'direct-out'
                : _config.defaultOutbound;
            _syncStoreSummary(
              _config.copyWith(
                routingNodes: nextList,
                defaultOutbound: nextDefault,
              ),
            );
            _bump();
            if (_config.running) {
              _busyNotifier.value = true;
              _scheduleBackgroundReload(
                seq,
                alreadyTriggered:
                    widget.store.client.lastUciCommitTriggeredReload,
              );
            }
          },
        ),
      ),
    );
  }

  void _handleUrltestCardTap({required bool isUdp}) {
    final active = isUdp
        ? _config.mainUdpNode == 'urltest'
        : _config.mainNode == 'urltest';
    final selectedNodes = isUdp
        ? _config.mainUdpUrltestNodes
        : _config.mainUrltestNodes;
    if (active) {
      _openUrltestSheet(isUdp: isUdp);
      return;
    }
    if (selectedNodes.isEmpty) {
      _openUrltestSheet(isUdp: isUdp, activateUrltest: true);
      return;
    }
    unawaited(_selectNode('urltest', isUdp: isUdp));
  }

  String _urltestSummary({required bool isUdp}) {
    final ids = isUdp ? _config.mainUdpUrltestNodes : _config.mainUrltestNodes;
    if (ids.isEmpty) return tr("未选参与节点 · 点击配置");
    final interval = (isUdp
            ? _config.mainUdpUrltestInterval
            : _config.mainUrltestInterval)
        .trim();
    final tol = (isUdp
            ? _config.mainUdpUrltestTolerance
            : _config.mainUrltestTolerance)
        .trim();
    final sec = interval.isEmpty ? '180' : interval;
    final ms = tol.isEmpty ? '50' : tol;
    return tr("已选 {0} 个节点 · {1}s / {2}ms", [ids.length, sec, ms]);
  }

  void _openSubscriptionsSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => _HomeProxySubscriptionsSheet(
          store: widget.store,
          config: _config,
          onChanged: () => unawaited(_refresh(silent: true)),
        ),
      ),
    );
  }

  void _openResourcesSheet() {
    dismissKeyboardFocus();
    unawaited(
      ui.showSheet<void>(
        context: context,
        builder: (_) => _HomeProxyResourcesSheet(
          store: widget.store,
          initialResources: _config.resources,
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
        builder: (_) => _HomeProxySettingsSheet(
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
        builder: (_) => _HomeProxyLogsSheet(store: widget.store),
      ),
    );
  }

  List<HomeProxyNode> _filteredNodes() {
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
      BarRefreshIconButton(
        busy: _busyNotifier,
        onPressed: () => unawaited(_refresh()),
      ),
    ];
  }

  List<ui.PopupMenuItem> _buildMenuItems() {
    return [
      if (_config.routingMode == 'custom')
        ui.PopupMenuItem(
          label: tr("新建自定义出站组"),
          glyph: AppIcons.plus,
          onPressed: () => _openRoutingNodeSheet(),
        )
      else
        ui.PopupMenuItem(
          label: tr("URLTest 测速节点组"),
          glyph: AppIcons.bolt,
          onPressed: () => _openUrltestSheet(isUdp: _editingUdp),
        ),
      ui.PopupMenuItem(
        label: tr("订阅管理 ({0})", [_config.subscriptions.length]),
        glyph: AppIcons.link,
        section: const ui.PopupMenuSection(),
        onPressed: _openSubscriptionsSheet,
      ),
      ui.PopupMenuItem(
        label: _updatingSubs ? tr("正在更新订阅…") : tr("更新全部订阅"),
        glyph: AppIcons.download,
        onPressed: _updatingSubs ? null : _updateAllSubscriptions,
      ),
      ui.PopupMenuItem(
        label: tr("规则资源管理"),
        glyph: AppIcons.rules,
        onPressed: _openResourcesSheet,
      ),
      ui.PopupMenuItem(
        label: tr("基础与代理设置"),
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
          label: tr("重启 HomeProxy"),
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
    final title = _selected == 0 ? 'HomeProxy' : tr("节点");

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
        menuBuilder: (_) => _buildMenuItems,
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
                        child: RepaintBoundary(
                          child: _buildOverviewTab(bodyCtx),
                        ),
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

  Widget _buildOverviewTab(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;
    final running = _config.running;
    final coreVer = (_config.coreVersion ?? '').trim();
    final isPrimarySegment = const [
      'bypass_mainland_china',
      'gfwlist',
      'global',
      'custom',
    ].contains(_config.routingMode);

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

        // 1. FlClash Hero Card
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
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const HomeProxyBrandIcon(size: 26, radius: 7),
                            StatusPill(
                              label: !_config.statusKnown ? tr("状态未知") : running ? tr("运行中") : tr("已停止"),
                              tone: !_config.statusKnown
                                  ? StatusTone.warning
                                  : running ? StatusTone.success
                                  : StatusTone.muted,
                              showDot: true,
                              compact: true,
                            ),
                            if (coreVer.isNotEmpty)
                              StatusPill(
                                label: 'sing-box $coreVer',
                                tone: StatusTone.info,
                                compact: true,
                              ),
                            if (_config.serverRunning)
                              StatusPill(
                                label: tr("服务端"),
                                tone: StatusTone.success,
                                compact: true,
                              ),
                          ],
                        ),
                        Text(
                          _config.activeMainNodeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.AppTextStyle.title3.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          'UDP：${_config.activeUdpNodeLabel} · ${homeProxyProxyModeLabel(_config.proxyMode)}',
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
                    tooltip: running ? tr("停止 HomeProxy") : tr("启动 HomeProxy"),
                    onPressed: _serviceBusy || !_config.statusKnown ? null : _toggleService,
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
                      onPressed: _serviceBusy || !_config.statusKnown ? null : _restartService,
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

        // 2. Routing Mode Switcher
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
                        tr("路由模式"),
                        style: ui.AppTextStyle.footnote.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    homeProxyRoutingModeLabel(_config.routingMode),
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              ui.SegmentedControl<String>(
                value: isPrimarySegment
                    ? _config.routingMode
                    : 'bypass_mainland_china',
                onChanged: _setRoutingMode,
                segments: [
                  ('bypass_mainland_china', tr("绕过大陆")),
                  ('gfwlist', 'GFW'),
                  ('global', tr("全局")),
                  ('custom', tr("自定义")),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_config.routingMode == 'custom') ...[
          _buildCustomOutboundsCard(context),
          const SizedBox(height: 12),
        ],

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
            label: tr("订阅链接"),
            onPressed: _openSubscriptionsSheet,
          ),
        ),
        const SizedBox(height: 12),

        // 4. One-tap connectivity check (`luci.homeproxy.connection_check`)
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
                        AppIcons.bolt,
                        size: 16,
                        color: cs.primary,
                      ),
                      Text(
                        tr("连通性检测"),
                        style: ui.AppTextStyle.footnote.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ],
                  ),
                  ui.TextButton(
                    onPressed: _connChecking.isNotEmpty
                        ? null
                        : () {
                            unawaited(_checkSite('baidu'));
                            unawaited(_checkSite('google'));
                          },
                    child: Text(tr("全部检测")),
                  ),
                ],
              ),
              BentoTwoColumn(
                gap: 8,
                left: _ConnectivityTile(
                  label: tr("百度 (直连)"),
                  checking: _connChecking.contains('baidu'),
                  result: _connResults['baidu'],
                  onTap: () => unawaited(_checkSite('baidu')),
                ),
                right: _ConnectivityTile(
                  label: tr("Google (代理)"),
                  checking: _connChecking.contains('google'),
                  result: _connResults['google'],
                  onTap: () => unawaited(_checkSite('google')),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 5. Controls Card
        DashboardCard(
          radius: 24,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              if (_config.routingMode != 'custom') ...[
                ProxyControlRow(
                  glyph: AppIcons.bolt,
                  title: tr("URLTest 测速节点组"),
                  subtitle:
                      tr("TCP {0} 个 · UDP {1} 个", [_config.mainUrltestNodes.length, _config.mainUdpUrltestNodes.length]),
                  onTap: () => _openUrltestSheet(isUdp: false),
                ),
                const ProxyInsetDivider(),
              ],
              ProxyControlRow(
                glyph: AppIcons.link,
                title: tr("订阅管理与更新"),
                subtitle: _config.subscriptions.isEmpty
                    ? tr("添加订阅 URL 并同步节点")
                    : tr("已配置 {0} 个订阅 · {1}", [_config.subscriptions.length, _config.autoUpdate ? tr("每日 {0}:00 自动更新", [_config.autoUpdateTime]) : tr("手动更新")]),
                trailing: _updatingSubs
                    ? const ui.ActivityIndicator(size: 16)
                    : null,
                onTap: _openSubscriptionsSheet,
              ),
              const ProxyInsetDivider(),
              ProxyControlRow(
                glyph: AppIcons.rules,
                title: tr("规则资源管理"),
                subtitle: tr("China IP / 域名 / GFW 列表版本与更新"),
                onTap: _openResourcesSheet,
              ),
              const ProxyInsetDivider(),
              ProxyControlRow(
                glyph: AppIcons.settings,
                title: tr("基础与代理设置"),
                subtitle:
                    '${homeProxyProxyModeLabel(_config.proxyMode)} · IPv6 ${_config.ipv6Support ? tr("开") : tr("关")} · DNS ${_config.dnsServer}',
                onTap: _openSettingsSheet,
              ),
              const ProxyInsetDivider(),
              ProxyControlRow(
                glyph: AppIcons.logs,
                title: tr("运行日志"),
                subtitle: tr("查看 HomeProxy 与 sing-box 实时日志"),
                onTap: _openLogsSheet,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNodesTab(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;
    final groups = <String>[tr("全部"), ..._config.nodeGroups];
    if (!groups.contains(_selectedGroup)) {
      _selectedGroup = tr("全部");
    }
    final visibleNodes = _filteredNodes();
    final activeId = _editingUdp ? _config.mainUdpNode : _config.mainNode;

    return CustomScrollView(
      controller: _scrolls[1],
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: topPad + 8)),
        if (_config.routingMode == 'custom')
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: _buildCustomOutboundsCard(context),
            ),
          ),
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
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: _editingUdp
                ? Column(
                    spacing: 8,
                    children: [
                      BentoTwoColumn(
                        left: ProxyQuickNodeCard(
                          title: tr("与主节点相同"),
                          subtitle: _config.activeMainNodeLabel,
                          selected: _config.mainUdpNode == 'same',
                          onTap: () =>
                              unawaited(_selectNode('same', isUdp: true)),
                        ),
                        right: ProxyQuickNodeCard(
                          title: tr("不代理 UDP"),
                          subtitle: tr("关闭 UDP 转发"),
                          selected:
                              _config.mainUdpNode == 'nil' ||
                              _config.mainUdpNode.isEmpty,
                          onTap: () =>
                              unawaited(_selectNode('nil', isUdp: true)),
                        ),
                      ),
                      ProxyQuickNodeCard(
                        title: tr("URLTest 自动测速"),
                        subtitle: _urltestSummary(isUdp: true),
                        selected: _config.mainUdpNode == 'urltest',
                        onTap: () => _handleUrltestCardTap(isUdp: true),
                      ),
                      if (_config.mainUdpNode == 'urltest' ||
                          _config.mainUdpUrltestNodes.isNotEmpty)
                        _UrltestManageStrip(
                          count: _config.mainUdpUrltestNodes.length,
                          onTap: () => _openUrltestSheet(isUdp: true),
                        ),
                    ],
                  )
                : Column(
                    spacing: 8,
                    children: [
                      BentoTwoColumn(
                        left: ProxyQuickNodeCard(
                          title: tr("URLTest 自动"),
                          subtitle: _urltestSummary(isUdp: false),
                          selected: _config.mainNode == 'urltest',
                          onTap: () => _handleUrltestCardTap(isUdp: false),
                        ),
                        right: ProxyQuickNodeCard(
                          title: tr("停用主节点"),
                          subtitle: tr("不启用代理客户端"),
                          selected:
                              _config.mainNode == 'nil' ||
                              _config.mainNode.isEmpty,
                          onTap: () =>
                              unawaited(_selectNode('nil', isUdp: false)),
                        ),
                      ),
                      if (_config.mainNode == 'urltest' ||
                          _config.mainUrltestNodes.isNotEmpty)
                        _UrltestManageStrip(
                          count: _config.mainUrltestNodes.length,
                          onTap: () => _openUrltestSheet(isUdp: false),
                        ),
                    ],
                  ),
          ),
        ),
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
                              ? tr("暂未读取到 HomeProxy 节点")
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
                    return ProxyNodeTile(
                      title: node.displayLabel,
                      badge: node.protocolBadge,
                      selected: activeId == node.section,
                      testing: _testingNodes.contains(node.section),
                      latencyMs: _nodeLatencies[node.section],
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

  Widget _buildCustomOutboundsCard(BuildContext context) {
    final cs = context.colorScheme;
    final enabledGroups = _config.routingNodes.where((r) => r.enabled).toList();
    return DashboardCard(
      radius: 24,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              ui.GlyphIcon(AppIcons.grid, size: 16, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr("自定义出站组"),
                  style: ui.AppTextStyle.footnote.of(context, emphasized: true),
                ),
              ),
              ui.TextButton(
                onPressed: () => _openRoutingNodeSheet(),
                child: Text(tr("+ 新建")),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                tr("默认出站（未命中分流规则时）"),
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ui.Chip(
                    label: tr("直连"),
                    selected: _config.defaultOutbound == 'direct-out',
                    onPressed: () =>
                        unawaited(_setDefaultOutbound('direct-out')),
                  ),
                  ui.Chip(
                    label: tr("拦截"),
                    selected: _config.defaultOutbound == 'block-out',
                    onPressed: () =>
                        unawaited(_setDefaultOutbound('block-out')),
                  ),
                  for (final rn in enabledGroups)
                    ui.Chip(
                      label: rn.displayLabel,
                      selected: _config.defaultOutbound == rn.section,
                      onPressed: () =>
                          unawaited(_setDefaultOutbound(rn.section)),
                    ),
                ],
              ),
            ],
          ),
          if (_config.routingNodes.isEmpty)
            DashboardBlock(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Text(
                tr("路由器暂未配置自定义出站节点组（routing_node）。点击右上角「+ 新建」即可创建单节点或 URLTest 测速出站组。"),
                style: ui.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            )
          else
            Column(
              spacing: 6,
              children: [
                for (final rn in _config.routingNodes)
                  _RoutingNodeGroupRow(
                    routingNode: rn,
                    targetLabel: _config.routingNodeTargetLabel(rn),
                    upstreamLabel: rn.outbound.isEmpty
                        ? null
                        : (_config.routingNodeById(rn.outbound)?.displayLabel ??
                              rn.outbound),
                    isDefault: _config.defaultOutbound == rn.section,
                    onTap: () => _openRoutingNodeSheet(rn),
                    onToggle: (v) => unawaited(_toggleRoutingNode(rn, v)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _UrltestManageStrip extends StatelessWidget {
  const _UrltestManageStrip({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardBlock(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      onPressed: onTap,
      child: Row(
        spacing: 8,
        children: [
          ui.GlyphIcon(AppIcons.bolt, size: 15, color: cs.primary),
          Expanded(
            child: Text(
              count > 0
                  ? tr("编辑 URLTest 参与节点（已选 {0} 个）", [count])
                  : tr("选择参与 URLTest 自动测速的节点"),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.AppTextStyle.caption1.of(context, emphasized: true),
            ),
          ),
          ui.GlyphIcon(
            ui.Glyphs.chevronForward,
            size: 15,
            color: cs.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _RoutingNodeGroupRow extends StatelessWidget {
  const _RoutingNodeGroupRow({
    required this.routingNode,
    required this.targetLabel,
    required this.upstreamLabel,
    required this.isDefault,
    required this.onTap,
    required this.onToggle,
  });

  final HomeProxyRoutingNode routingNode;
  final String targetLabel;
  final String? upstreamLabel;
  final bool isDefault;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final subParts = <String>[
      targetLabel,
      if (upstreamLabel != null) tr("前置：{0}", [upstreamLabel]),
    ];
    return DashboardBlock(
      radius: 15,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      onPressed: onTap,
      child: Row(
        spacing: 10,
        children: [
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
                        routingNode.displayLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                    if (isDefault)
                      StatusPill(
                        label: tr("默认"),
                        tone: StatusTone.info,
                        compact: true,
                      ),
                    if (routingNode.isUrltest)
                      const StatusPill(
                        label: 'URLTest',
                        tone: StatusTone.success,
                        compact: true,
                      ),
                  ],
                ),
                Text(
                  subParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          ui.Switch(value: routingNode.enabled, onChanged: onToggle),
        ],
      ),
    );
  }
}

class _ConnectivityTile extends StatelessWidget {
  const _ConnectivityTile({
    required this.label,
    required this.checking,
    required this.result,
    required this.onTap,
  });

  final String label;
  final bool checking;
  final bool? result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardBlock(
      radius: 15,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onPressed: checking ? null : onTap,
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.AppTextStyle.footnote.of(context, emphasized: true),
            ),
          ),
          if (checking)
            const ui.ActivityIndicator(size: 14)
          else if (result == null)
            Text(
              tr("未检测"),
              style: ui.AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            )
          else
            StatusPill(
              label: result! ? tr("正常") : tr("失败"),
              tone: result! ? StatusTone.success : StatusTone.error,
              showDot: true,
              compact: true,
            ),
        ],
      ),
    );
  }
}

// ==================== Subscriptions Sheet ====================

class _HomeProxySubscriptionsSheet extends StatefulWidget {
  const _HomeProxySubscriptionsSheet({
    required this.store,
    required this.config,
    required this.onChanged,
  });

  final RouterStore store;
  final HomeProxyConfig config;
  final VoidCallback onChanged;

  @override
  State<_HomeProxySubscriptionsSheet> createState() =>
      _HomeProxySubscriptionsSheetState();
}

class _HomeProxySubscriptionsSheetState
    extends State<_HomeProxySubscriptionsSheet> {
  late List<String> _urls;
  late bool _autoUpdate;
  late String _autoUpdateTime;
  late bool _updateViaProxy;
  late bool _allowInsecure;
  late String _filterNodes;
  bool _saving = false;
  bool _updating = false;

  @override
  void initState() {
    super.initState();
    final c = widget.config;
    _urls = c.subscriptions.map((s) => s.rawUrl).toList();
    _autoUpdate = c.autoUpdate;
    _autoUpdateTime = c.autoUpdateTime;
    _updateViaProxy = c.updateViaProxy;
    _allowInsecure = c.allowInsecure;
    _filterNodes = c.filterNodes;
  }

  Future<void> _addUrlDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final ok = await ui.showFloatingDialog<bool>(
      context: context,
      child: ui.AlertDialog(
        title: tr("添加订阅链接"),
        hasFields: true,
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr("取消")),
          ),
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr("添加")),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            ui.TextField(
              controller: nameCtrl,
              decoration: ui.InputDecoration(hintText: tr("分组名称（可选）")),
            ),
            ui.TextField(
              controller: urlCtrl,
              decoration: const ui.InputDecoration(
                hintText: 'https://example.com/sub',
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      var raw = urlCtrl.text.trim();
      final remark = nameCtrl.text.trim();
      final parsed = Uri.tryParse(raw.split('#').first);
      if (raw.isEmpty || parsed == null || parsed.host.isEmpty) {
        showToast(context, tr("请输入有效的订阅 URL"), level: ui.BannerLevel.warning);
      } else {
        if (remark.isNotEmpty && !raw.contains('#')) {
          raw = '$raw#${Uri.encodeComponent(remark)}';
        }
        setState(() => _urls.add(raw));
      }
    }
    nameCtrl.dispose();
    urlCtrl.dispose();
  }

  Future<bool> _save({bool showSuccess = true}) async {
    setState(() => _saving = true);
    try {
      await widget.store.client.saveHomeProxySubscriptions(
        urls: _urls,
        autoUpdate: _autoUpdate,
        autoUpdateTime: _autoUpdateTime,
        updateViaProxy: _updateViaProxy,
        allowInsecure: _allowInsecure,
        filterNodes: _filterNodes,
      );
      widget.onChanged();
      if (mounted && showSuccess) {
        showToast(context, tr("订阅配置已保存"), level: ui.BannerLevel.success);
      }
      return true;
    } catch (e) {
      if (mounted) {
        showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAndUpdate() async {
    if (_urls.isEmpty) {
      showToast(context, tr("请先添加至少一个订阅链接"), level: ui.BannerLevel.warning);
      return;
    }
    setState(() => _updating = true);
    try {
      final saved = await _save(showSuccess: false);
      if (!saved || !mounted) return;
      final msg = await widget.store.client.updateHomeProxySubscriptions();
      widget.onChanged();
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
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _clearSubNodes() async {
    final count = widget.config.subscriptionNodeCount;
    if (count == 0) return;
    final ok = await showConfirmDialog(
      context,
      title: tr("清空订阅节点"),
      message: tr("将删除 {0} 个由订阅导入的节点（保留手动添加的节点），确定继续吗？", [count]),
      confirmLabel: tr("清空"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final removed = await widget.store.client
          .removeHomeProxySubscriptionNodes(widget.config);
      widget.onChanged();
      if (mounted) {
        showToast(
          context,
          tr("已移除 {0} 个订阅节点", [removed]),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("清空失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final parsed = [for (final u in _urls) HomeProxySubscription.parse(u)];
    final busy = _saving || _updating;
    return FlClashSheetScaffold(
      title: tr("订阅管理"),
      pillActions: [
        ui.IconButton(
          tooltip: tr("添加订阅"),
          onPressed: busy ? null : _addUrlDialog,
          icon: const ui.GlyphIcon(AppIcons.plus, size: 20),
        ),
      ],
      accentAction: GlassCircleButton(
        tooltip: tr("保存"),
        isSelected: true,
        onPressed: busy ? null : () => unawaited(_save()),
        icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
      ),
      children: [
        SheetSectionCard(
          title: tr("订阅链接 ({0})", [parsed.length]),
          padding: parsed.isEmpty
              ? const EdgeInsets.symmetric(vertical: 22, horizontal: 16)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          children: [
            if (parsed.isEmpty)
              Center(
                child: Text(
                  tr("暂无订阅，点击右上角 + 添加"),
                  style: ui.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              )
            else
              for (var i = 0; i < parsed.length; i++) ...[
                if (i > 0) const ui.Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              parsed[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            Text(
                              parsed[i].cleanUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontFamily: 'monospace',
                                  ),
                            ),
                          ],
                        ),
                      ),
                      ui.IconButton(
                        tooltip: tr("删除订阅"),
                        onPressed: busy
                            ? null
                            : () => setState(() => _urls.removeAt(i)),
                        icon: ui.GlyphIcon(
                          AppIcons.trash,
                          size: 16,
                          color: cs.destructive,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        ),
        const SizedBox(height: 14),
        SheetSectionCard(
          title: tr("更新选项"),
          children: [
            SettingsToggleRow(
              label: tr("自动更新订阅与规则"),
              subtitle: _autoUpdate ? tr("每日 {0}:00 自动执行", [_autoUpdateTime]) : null,
              value: _autoUpdate,
              onChanged: busy ? null : (v) => setState(() => _autoUpdate = v),
            ),
            const ui.Divider(height: 8),
            SettingsToggleRow(
              label: tr("通过代理更新"),
              value: _updateViaProxy,
              onChanged: busy
                  ? null
                  : (v) => setState(() => _updateViaProxy = v),
            ),
            const ui.Divider(height: 8),
            SettingsToggleRow(
              label: tr("允许不安全 TLS 证书"),
              value: _allowInsecure,
              onChanged: busy
                  ? null
                  : (v) => setState(() => _allowInsecure = v),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SheetFieldLabel(tr("节点过滤模式")),
        ui.SegmentedControl<String>(
          value: const ['disabled', 'blacklist', 'whitelist'].contains(
            _filterNodes,
          )
              ? _filterNodes
              : 'disabled',
          segments: [
            ('disabled', tr("关闭")),
            ('blacklist', tr("黑名单")),
            ('whitelist', tr("白名单")),
          ],
          onChanged: (v) => setState(() => _filterNodes = v),
        ),
        const SizedBox(height: 16),
        BentoTwoColumn(
          left: ui.TonalButton(
            label: _saving ? tr("保存中…") : tr("仅保存"),
            size: ui.TonalButtonSize.section,
            onPressed: busy ? null : () => unawaited(_save()),
          ),
          right: ui.FilledButton(
            onPressed: busy ? null : () => unawaited(_saveAndUpdate()),
            child: Text(_updating ? tr("更新中…") : tr("保存并更新")),
          ),
        ),
        if (widget.config.subscriptionNodeCount > 0) ...[
          const SizedBox(height: 10),
          ui.OutlinedButton(
            onPressed: busy ? null : () => unawaited(_clearSubNodes()),
            child: Text(tr("清空订阅节点 ({0})", [widget.config.subscriptionNodeCount])),
          ),
        ],
      ],
    );
  }
}

// ==================== Resources Sheet ====================

class _HomeProxyResourcesSheet extends StatefulWidget {
  const _HomeProxyResourcesSheet({
    required this.store,
    required this.initialResources,
    required this.onChanged,
  });

  final RouterStore store;
  final List<HomeProxyResourceInfo> initialResources;
  final VoidCallback onChanged;

  @override
  State<_HomeProxyResourcesSheet> createState() =>
      _HomeProxyResourcesSheetState();
}

class _HomeProxyResourcesSheetState extends State<_HomeProxyResourcesSheet> {
  late List<HomeProxyResourceInfo> _items;
  final Set<String> _updating = {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _items = widget.initialResources;
    if (_items.isEmpty) unawaited(_reload());
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await widget.store.client.fetchHomeProxyResources();
      if (mounted) setState(() => _items = list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateOne(HomeProxyResourceInfo item) async {
    if (_updating.contains(item.type)) return;
    setState(() => _updating.add(item.type));
    try {
      final res = await widget.store.client.updateHomeProxyResource(item.type);
      await _reload();
      widget.onChanged();
      if (mounted) {
        showToast(
          context,
          '${item.label}：${res.message}',
          level: res.ok ? ui.BannerLevel.success : ui.BannerLevel.error,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("更新失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _updating.remove(item.type));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return FlClashSheetScaffold(
      title: tr("规则资源管理"),
      pillActions: [
        ui.IconButton(
          tooltip: tr("刷新版本"),
          onPressed: _loading ? null : () => unawaited(_reload()),
          icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
        ),
      ],
      children: [
        if (_loading && _items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: ui.ActivityIndicator.page()),
          )
        else
          SheetSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            children: [
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) const ui.Divider(height: 1),
                () {
                  final item = _items[i];
                  final busy = _updating.contains(item.type);
                  return Padding(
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
                                item.label,
                                style: ui.AppTextStyle.subheadline.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                              Text(
                                item.version != null
                                    ? tr("版本 {0}", [item.version])
                                    : (item.error ?? tr("未安装")),
                                style: ui.AppTextStyle.caption2
                                    .of(context)
                                    .toTabular
                                    .copyWith(
                                      color: item.version != null
                                          ? cs.success
                                          : cs.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        ui.TonalButton(
                          label: busy ? tr("更新中") : tr("更新"),
                          size: ui.TonalButtonSize.compact,
                          onPressed: busy ? null : () => unawaited(_updateOne(item)),
                        ),
                      ],
                    ),
                  );
                }(),
              ],
            ],
          ),
      ],
    );
  }
}

// ==================== Settings Sheet ====================

class _HomeProxySettingsSheet extends StatefulWidget {
  const _HomeProxySettingsSheet({
    required this.store,
    required this.config,
    required this.onSaved,
  });

  final RouterStore store;
  final HomeProxyConfig config;
  final VoidCallback onSaved;

  @override
  State<_HomeProxySettingsSheet> createState() =>
      _HomeProxySettingsSheetState();
}

class _HomeProxySettingsSheetState extends State<_HomeProxySettingsSheet> {
  late String _proxyMode;
  late String _routingPortMode; // common | all
  late final TextEditingController _dnsCtrl;
  late final TextEditingController _chinaDnsCtrl;
  late bool _ipv6Support;
  late String _logLevel;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.config;
    _proxyMode = c.proxyMode;
    _routingPortMode = c.routingPort == 'common' ? 'common' : '';
    _dnsCtrl = TextEditingController(text: c.dnsServer);
    _chinaDnsCtrl = TextEditingController(text: c.chinaDnsServer);
    _ipv6Support = c.ipv6Support;
    _logLevel = c.logLevel;
  }

  @override
  void dispose() {
    _dnsCtrl.dispose();
    _chinaDnsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    setState(() => _saving = true);
    try {
      await widget.store.client.saveHomeProxySettings(
        proxyMode: _proxyMode,
        routingPort: _routingPortMode,
        dnsServer: _dnsCtrl.text.trim(),
        chinaDnsServer: _chinaDnsCtrl.text.trim(),
        ipv6Support: _ipv6Support,
        logLevel: _logLevel,
        restart: widget.config.running,
      );
      widget.onSaved();
      if (mounted) {
        showToast(context, tr("HomeProxy 设置已保存"), level: ui.BannerLevel.success);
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
    final f = widget.config.features;
    final proxyModes = <(String, String)>[
      ('redirect', 'Redirect TCP'),
      if (!f.loaded || f.hasTproxy) ('redirect_tproxy', 'Redirect + TProxy'),
      if (!f.loaded || (f.hasIpFull && f.hasTun)) ...[
        ('redirect_tun', 'Redirect + TUN'),
        ('tun', 'TUN TCP/UDP'),
      ],
    ];
    if (!proxyModes.any((m) => m.$1 == _proxyMode)) {
      proxyModes.add((_proxyMode, homeProxyProxyModeLabel(_proxyMode)));
    }
    const logLevels = ['debug', 'info', 'warn', 'error'];

    return FlClashSheetScaffold(
      title: tr("基础与代理设置"),
      accentAction: GlassCircleButton(
        tooltip: tr("保存并应用"),
        isSelected: true,
        onPressed: _saving ? null : _save,
        icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
      ),
      body: Builder(
        builder: (context) {
          final bottomPad = MediaQuery.paddingOf(context).bottom;
          return ui.FilledInputTheme(
            borderRadius: ui.AppRadius.all(14),
            child: SingleChildScrollView(
              primary: true,
              padding: EdgeInsets.fromLTRB(
                16,
                sheetBodyTopInset(context),
                16,
                bottomPad + 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetFieldLabel(tr("代理模式")),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (k, label) in proxyModes)
                        ui.Chip(
                          label: label,
                          selected: _proxyMode == k,
                          onPressed: () => setState(() => _proxyMode = k),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetFieldLabel(tr("路由端口范围")),
                  ui.SegmentedControl<String>(
                    value: _routingPortMode,
                    segments: [
                      ('common', tr("仅常用端口")),
                      ('', tr("全部端口")),
                    ],
                    onChanged: (v) => setState(() => _routingPortMode = v),
                  ),
                  const SizedBox(height: 14),
                  SheetFieldLabel(tr("远程 DNS 服务器")),
                  ui.TextField(
                    controller: _dnsCtrl,
                    decoration: const ui.InputDecoration(hintText: '8.8.8.8'),
                  ),
                  const SizedBox(height: 12),
                  SheetFieldLabel(tr("国内直连 DNS")),
                  ui.TextField(
                    controller: _chinaDnsCtrl,
                    decoration: const ui.InputDecoration(hintText: '223.5.5.5'),
                  ),
                  const SizedBox(height: 14),
                  SheetFieldLabel(tr("日志级别")),
                  ui.SegmentedControl<String>(
                    value: logLevels.contains(_logLevel) ? _logLevel : 'warn',
                    segments: const [
                      ('debug', 'Debug'),
                      ('info', 'Info'),
                      ('warn', 'Warn'),
                      ('error', 'Error'),
                    ],
                    onChanged: (v) => setState(() => _logLevel = v),
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    children: [
                      SettingsToggleRow(
                        label: tr("IPv6 代理支持"),
                        value: _ipv6Support,
                        onChanged: (v) => setState(() => _ipv6Support = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ui.FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? tr("应用中…") : tr("保存并应用")),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ==================== Logs Sheet ====================

class _HomeProxyLogsSheet extends StatefulWidget {
  const _HomeProxyLogsSheet({required this.store});

  final RouterStore store;

  @override
  State<_HomeProxyLogsSheet> createState() => _HomeProxyLogsSheetState();
}

class _HomeProxyLogsSheetState extends State<_HomeProxyLogsSheet> {
  String _logType = 'homeproxy';
  List<String> _lines = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await widget.store.client.fetchHomeProxyRunLog(
        type: _logType,
      );
      if (mounted) setState(() => _lines = list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _clear() async {
    try {
      await widget.store.client.clearHomeProxyRunLog(type: _logType);
      if (mounted) {
        setState(() => _lines = const []);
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
      title: tr("HomeProxy 日志"),
      pillActions: [
        ui.IconButton(
          tooltip: tr("复制日志"),
          onPressed: _lines.isEmpty
              ? null
              : () => copyWithToast(context, tr("HomeProxy 日志"), _lines.join('\n')),
          icon: const ui.GlyphIcon(ui.Glyphs.copy, size: 18),
        ),
        ui.IconButton(
          tooltip: tr("清空日志"),
          onPressed: _clear,
          icon: ui.GlyphIcon(AppIcons.trash, size: 18, color: cs.destructive),
        ),
        ui.IconButton(
          tooltip: tr("刷新"),
          onPressed: _load,
          icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
        ),
      ],
      children: [
        ui.SegmentedControl<String>(
          value: _logType,
          segments: [
            ('homeproxy', tr("主程序")),
            ('sing-box-c', tr("客户端")),
            ('sing-box-s', tr("服务端")),
          ],
          onChanged: (v) {
            setState(() => _logType = v);
            unawaited(_load());
          },
        ),
        const SizedBox(height: 12),
        if (_loading && _lines.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: ui.ActivityIndicator.page()),
          )
        else if (_lines.isEmpty)
          DashboardCard(
            radius: 20,
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                tr("暂无日志输出"),
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          )
        else
          DashboardBlock(
            radius: 18,
            padding: const EdgeInsets.all(12),
            child: Text(
              _lines.join('\n'),
              style: ui.AppTextStyle.caption2
                  .of(context)
                  .copyWith(fontFamily: 'monospace'),
            ),
          ),
      ],
    );
  }
}
