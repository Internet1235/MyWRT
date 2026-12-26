import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/router_store.dart';
import '../../data/ubus_homeproxy_ext.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../openclash/openclash_sheets.dart';
import 'package:maofan_router/ui/language.dart';

/// Multi-select URLTest node group editor for HomeProxy's standard modes
/// (`main_urltest_*` / `main_udp_urltest_*` in `/etc/config/homeproxy`).
class HomeProxyUrltestSheet extends StatefulWidget {
  const HomeProxyUrltestSheet({
    super.key,
    required this.store,
    required this.config,
    required this.isUdp,
    this.activateUrltest = false,
    this.latencies = const {},
    required this.onSaved,
  });

  final RouterStore store;
  final HomeProxyConfig config;
  final bool isUdp;
  final bool activateUrltest;
  final Map<String, int> latencies;
  final void Function({
    required List<String> nodeIds,
    required String interval,
    required String tolerance,
    required bool activated,
  })
  onSaved;

  @override
  State<HomeProxyUrltestSheet> createState() => _HomeProxyUrltestSheetState();
}

class _HomeProxyUrltestSheetState extends State<HomeProxyUrltestSheet> {
  late Set<String> _selected;
  late final TextEditingController _intervalCtrl;
  late final TextEditingController _toleranceCtrl;
  late final TextEditingController _searchCtrl;
  String _group = tr("全部");
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.config;
    final initialIds = widget.isUdp
        ? c.mainUdpUrltestNodes
        : c.mainUrltestNodes;
    final validIds = {for (final n in c.nodes) n.section};
    _selected = {
      for (final id in initialIds)
        if (validIds.contains(id)) id,
    };
    _intervalCtrl = TextEditingController(
      text: widget.isUdp ? c.mainUdpUrltestInterval : c.mainUrltestInterval,
    );
    _toleranceCtrl = TextEditingController(
      text: widget.isUdp ? c.mainUdpUrltestTolerance : c.mainUrltestTolerance,
    );
    _searchCtrl = TextEditingController()..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _intervalCtrl.dispose();
    _toleranceCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<HomeProxyNode> _filteredNodes() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return widget.config.nodes.where((n) {
      if (_group != '全部' && n.groupLabel != _group) return false;
      if (q.isEmpty) return true;
      return n.displayLabel.toLowerCase().contains(q) ||
          n.protocolBadge.toLowerCase().contains(q) ||
          n.address.toLowerCase().contains(q) ||
          n.groupLabel.toLowerCase().contains(q);
    }).toList();
  }

  String? _validateUint(String raw, String label) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final v = int.tryParse(s);
    if (v == null || v <= 0) return tr("{0}须为正整数", [label]);
    return null;
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    final activeNow =
        widget.activateUrltest ||
        (widget.isUdp
            ? widget.config.mainUdpNode == 'urltest'
            : widget.config.mainNode == 'urltest');
    if (activeNow && _selected.isEmpty) {
      showToast(context, tr("请至少选择一个参与 URLTest 的节点"), level: ui.BannerLevel.warning);
      return;
    }
    final errInt = _validateUint(_intervalCtrl.text, tr("测速间隔"));
    if (errInt != null) {
      showToast(context, errInt, level: ui.BannerLevel.warning);
      return;
    }
    final errTol = _validateUint(_toleranceCtrl.text, tr("切换容差"));
    if (errTol != null) {
      showToast(context, errTol, level: ui.BannerLevel.warning);
      return;
    }

    // Preserve node ordering from UCI node list for deterministic config diffs.
    final ordered = [
      for (final n in widget.config.nodes)
        if (_selected.contains(n.section)) n.section,
    ];
    final interval = _intervalCtrl.text.trim();
    final tolerance = _toleranceCtrl.text.trim();

    setState(() => _saving = true);
    try {
      await widget.store.client.saveHomeProxyUrltestConfig(
        isUdp: widget.isUdp,
        nodeIds: ordered,
        interval: interval,
        tolerance: tolerance,
        activateUrltest: widget.activateUrltest,
        restart: false,
      );
      widget.onSaved(
        nodeIds: ordered,
        interval: interval,
        tolerance: tolerance,
        activated: widget.activateUrltest,
      );
      if (mounted) {
        showToast(
          context,
          tr("URLTest 节点组已保存（{0} 个节点）", [ordered.length]),
          level: ui.BannerLevel.success,
        );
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
    final cs = context.colorScheme;
    final groups = <String>[tr("全部"), ...widget.config.nodeGroups];
    if (!groups.contains(_group)) _group = tr("全部");
    final visible = _filteredNodes();
    final allVisibleSelected =
        visible.isNotEmpty && visible.every((n) => _selected.contains(n.section));

    return FlClashSheetScaffold(
      title: widget.isUdp ? tr("UDP URLTest 节点组") : tr("TCP URLTest 节点组"),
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
                  BentoTwoColumn(
                    gap: 10,
                    left: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SheetFieldLabel(tr("测速间隔 (秒)")),
                        ui.TextField(
                          controller: _intervalCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const ui.InputDecoration(hintText: '180'),
                        ),
                      ],
                    ),
                    right: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SheetFieldLabel(tr("切换容差 (ms)")),
                        ui.TextField(
                          controller: _toleranceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const ui.InputDecoration(hintText: '50'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ui.TextField(
                    controller: _searchCtrl,
                    decoration: ui.InputDecoration(
                      hintText: tr("筛选节点名称、协议或地址…"),
                    ),
                  ),
                  if (groups.length > 1) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: groups.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) {
                          final g = groups[idx];
                          return FlClashFilterPill(
                            label: g,
                            selected: _group == g,
                            onTap: () => setState(() => _group = g),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr("已选 {0} / {1} 个节点", [_selected.length, widget.config.nodes.length]),
                          style: ui.AppTextStyle.footnote
                              .of(context, emphasized: true)
                              .toTabular
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                      ui.TextButton(
                        onPressed: visible.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  if (allVisibleSelected) {
                                    for (final n in visible) {
                                      _selected.remove(n.section);
                                    }
                                  } else {
                                    for (final n in visible) {
                                      _selected.add(n.section);
                                    }
                                  }
                                });
                              },
                        child: Text(allVisibleSelected ? tr("取消当前组") : tr("全选当前")),
                      ),
                      if (_selected.isNotEmpty)
                        ui.TextButton(
                          onPressed: () => setState(() => _selected.clear()),
                          child: Text(tr("清空")),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (visible.isEmpty)
                    DashboardBlock(
                      radius: 16,
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      child: Center(
                        child: Text(
                          widget.config.nodes.isEmpty
                              ? tr("暂无可选代理节点，请先更新订阅")
                              : tr("没有匹配的节点"),
                          style: ui.AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    )
                  else
                    SheetSectionCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      children: [
                        for (var i = 0; i < visible.length; i++) ...[
                          if (i > 0) const ui.Divider(height: 1),
                          _SelectableNodeRow(
                            node: visible[i],
                            selected: _selected.contains(visible[i].section),
                            latencyMs: widget.latencies[visible[i].section],
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() {
                                final sec = visible[i].section;
                                if (!_selected.remove(sec)) {
                                  _selected.add(sec);
                                }
                              });
                            },
                          ),
                        ],
                      ],
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ui.FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(
                        _saving
                            ? tr("应用中…")
                            : (widget.activateUrltest
                                  ? tr("保存并启用 URLTest")
                                  : tr("保存并应用")),
                      ),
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

/// Editor sheet for a `config routing_node` outbound group in HomeProxy's
/// `custom` routing mode (supports single node, URLTest group, and chained
/// upstream outbound).
class HomeProxyRoutingNodeSheet extends StatefulWidget {
  const HomeProxyRoutingNodeSheet({
    super.key,
    required this.store,
    required this.config,
    this.routingNode,
    this.latencies = const {},
    required this.onSaved,
    this.onDeleted,
  });

  final RouterStore store;
  final HomeProxyConfig config;
  final HomeProxyRoutingNode? routingNode;
  final Map<String, int> latencies;
  final void Function(HomeProxyRoutingNode saved) onSaved;
  final void Function(String deletedSection)? onDeleted;

  @override
  State<HomeProxyRoutingNodeSheet> createState() =>
      _HomeProxyRoutingNodeSheetState();
}

class _HomeProxyRoutingNodeSheetState extends State<HomeProxyRoutingNodeSheet> {
  late final TextEditingController _labelCtrl;
  late final TextEditingController _intervalCtrl;
  late final TextEditingController _toleranceCtrl;
  late final TextEditingController _searchCtrl;
  late bool _enabled;
  late bool _useUrltest;
  late String _selectedNode;
  late Set<String> _urltestNodes;
  late String _outbound;
  String _group = tr("全部");
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final rn = widget.routingNode;
    final validIds = {for (final n in widget.config.nodes) n.section};
    _labelCtrl = TextEditingController(text: rn?.label ?? '');
    _intervalCtrl = TextEditingController(text: rn?.urltestInterval ?? '');
    _toleranceCtrl = TextEditingController(text: rn?.urltestTolerance ?? '');
    _searchCtrl = TextEditingController()..addListener(() => setState(() {}));
    _enabled = rn?.enabled ?? true;
    _useUrltest = rn?.isUrltest ?? false;
    _selectedNode = (rn != null && !rn.isUrltest)
        ? rn.node
        : (widget.config.nodes.isNotEmpty
              ? widget.config.nodes.first.section
              : '');
    _urltestNodes = {
      for (final id in rn?.urltestNodes ?? const <String>[])
        if (validIds.contains(id)) id,
    };
    _outbound = rn?.outbound ?? '';
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _intervalCtrl.dispose();
    _toleranceCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<HomeProxyNode> _filteredNodes() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return widget.config.nodes.where((n) {
      if (_group != '全部' && n.groupLabel != _group) return false;
      if (q.isEmpty) return true;
      return n.displayLabel.toLowerCase().contains(q) ||
          n.protocolBadge.toLowerCase().contains(q) ||
          n.address.toLowerCase().contains(q) ||
          n.groupLabel.toLowerCase().contains(q);
    }).toList();
  }

  List<HomeProxyRoutingNode> _availableUpstreamOutbounds() {
    final selfSec = widget.routingNode?.section;
    return widget.config.routingNodes.where((other) {
      if (!other.enabled) return false;
      if (selfSec != null && other.section == selfSec) return false;
      // Avoid direct cycle (`other.outbound == selfSec`) and URLTest self-reference.
      if (selfSec != null && other.outbound == selfSec) return false;
      if (other.isUrltest &&
          _selectedNode.isNotEmpty &&
          other.urltestNodes.contains(_selectedNode)) {
        return false;
      }
      return true;
    }).toList();
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    final label = _labelCtrl.text.trim();
    if (label.isEmpty) {
      showToast(context, tr("请输入出站组名称"), level: ui.BannerLevel.warning);
      return;
    }
    final selfSec = widget.routingNode?.section;
    final duplicateLabel = widget.config.routingNodes.any(
      (r) =>
          r.section != selfSec &&
          r.label.trim().toLowerCase() == label.toLowerCase(),
    );
    if (duplicateLabel) {
      showToast(context, tr("已存在同名的出站组"), level: ui.BannerLevel.warning);
      return;
    }
    if (_useUrltest) {
      if (_urltestNodes.isEmpty) {
        showToast(context, tr("请至少选择一个 URLTest 测速节点"), level: ui.BannerLevel.warning);
        return;
      }
    } else if (_selectedNode.isEmpty) {
      showToast(context, tr("请选择一个绑定的代理节点"), level: ui.BannerLevel.warning);
      return;
    }

    final interval = _intervalCtrl.text.trim();
    final tolerance = _toleranceCtrl.text.trim();
    if (_useUrltest &&
        interval.isNotEmpty &&
        (int.tryParse(interval) ?? 0) <= 0) {
      showToast(context, tr("测速间隔须为正整数"), level: ui.BannerLevel.warning);
      return;
    }
    if (_useUrltest &&
        tolerance.isNotEmpty &&
        (int.tryParse(tolerance) ?? 0) <= 0) {
      showToast(context, tr("切换容差须为正整数"), level: ui.BannerLevel.warning);
      return;
    }

    final orderedUrltest = [
      for (final n in widget.config.nodes)
        if (_urltestNodes.contains(n.section)) n.section,
    ];
    final nodeValue = _useUrltest ? 'urltest' : _selectedNode;
    final outboundValue = _useUrltest ? '' : _outbound;

    setState(() => _saving = true);
    try {
      final section = await widget.store.client.saveHomeProxyRoutingNode(
        section: selfSec,
        label: label,
        enabled: _enabled,
        node: nodeValue,
        outbound: outboundValue,
        urltestNodes: orderedUrltest,
        urltestInterval: interval,
        urltestTolerance: tolerance,
        restart: false,
      );
      final saved = HomeProxyRoutingNode(
        section: section,
        label: label,
        enabled: _enabled,
        node: nodeValue,
        outbound: outboundValue,
        urltestNodes: _useUrltest ? orderedUrltest : const [],
        urltestInterval: _useUrltest ? interval : '',
        urltestTolerance: _useUrltest ? tolerance : '',
        domainStrategy: widget.routingNode?.domainStrategy ?? '',
        bindInterface: widget.routingNode?.bindInterface ?? '',
      );
      widget.onSaved(saved);
      if (mounted) {
        showToast(
          context,
          tr("出站组「{0}」已保存", [label]),
          level: ui.BannerLevel.success,
        );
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

  Future<void> _delete() async {
    final rn = widget.routingNode;
    if (rn == null) return;
    final ok = await showConfirmDialog(
      context,
      title: tr("删除出站组"),
      message: tr("确定要删除自定义出站组「{0}」吗？若默认出站指向它，将自动切回直连。", [rn.displayLabel]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.store.client.deleteHomeProxyRoutingNode(
        rn.section,
        config: widget.config,
        restart: false,
      );
      widget.onDeleted?.call(rn.section);
      if (mounted) {
        showToast(context, tr("已删除出站组「{0}」", [rn.displayLabel]), level: ui.BannerLevel.success);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("删除失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final rn = widget.routingNode;
    final groups = <String>[tr("全部"), ...widget.config.nodeGroups];
    if (!groups.contains(_group)) _group = tr("全部");
    final visible = _filteredNodes();
    final upstreams = _availableUpstreamOutbounds();
    final allVisibleSelected =
        visible.isNotEmpty &&
        visible.every((n) => _urltestNodes.contains(n.section));

    return FlClashSheetScaffold(
      title: rn == null ? tr("新建出站规则组") : tr("编辑：{0}", [rn.displayLabel]),
      pillActions: [
        if (rn != null)
          ui.IconButton(
            tooltip: tr("删除出站组"),
            onPressed: _saving ? null : _delete,
            icon: ui.GlyphIcon(AppIcons.trash, size: 18, color: cs.destructive),
          ),
      ],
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
                  SheetFieldLabel(tr("出站组名称")),
                  ui.TextField(
                    controller: _labelCtrl,
                    decoration: ui.InputDecoration(
                      hintText: tr("例如：香港自动、流媒体出口、AI 专线"),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SheetSectionCard(
                    children: [
                      SettingsToggleRow(
                        label: tr("启用此出站组"),
                        subtitle: tr("启用后可供默认出站与分流规则引用"),
                        value: _enabled,
                        onChanged: (v) => setState(() => _enabled = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetFieldLabel(tr("节点绑定方式")),
                  ui.SegmentedControl<bool>(
                    value: _useUrltest,
                    segments: [
                      (false, tr("指定单节点")),
                      (true, tr("URLTest 自动测速")),
                    ],
                    onChanged: (v) => setState(() => _useUrltest = v),
                  ),
                  if (_useUrltest) ...[
                    const SizedBox(height: 12),
                    BentoTwoColumn(
                      gap: 10,
                      left: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SheetFieldLabel(tr("测速间隔 (秒)")),
                          ui.TextField(
                            controller: _intervalCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const ui.InputDecoration(hintText: '180'),
                          ),
                        ],
                      ),
                      right: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SheetFieldLabel(tr("切换容差 (ms)")),
                          ui.TextField(
                            controller: _toleranceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const ui.InputDecoration(hintText: '50'),
                          ),
                        ],
                      ),
                    ),
                  ] else if (upstreams.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SheetFieldLabel(tr("链式前置出站（可选）")),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ui.Chip(
                          label: tr("直连"),
                          selected: _outbound.isEmpty,
                          onPressed: () => setState(() => _outbound = ''),
                        ),
                        for (final up in upstreams)
                          ui.Chip(
                            label: up.displayLabel,
                            selected: _outbound == up.section,
                            onPressed: () =>
                                setState(() => _outbound = up.section),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  ui.TextField(
                    controller: _searchCtrl,
                    decoration: ui.InputDecoration(
                      hintText: tr("筛选节点名称、协议或地址…"),
                    ),
                  ),
                  if (groups.length > 1) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: groups.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) {
                          final g = groups[idx];
                          return FlClashFilterPill(
                            label: g,
                            selected: _group == g,
                            onTap: () => setState(() => _group = g),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _useUrltest
                              ? tr("已选 {0} / {1} 个测速节点", [_urltestNodes.length, widget.config.nodes.length])
                              : tr("选择绑定节点"),
                          style: ui.AppTextStyle.footnote
                              .of(context, emphasized: true)
                              .toTabular
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                      if (_useUrltest) ...[
                        ui.TextButton(
                          onPressed: visible.isEmpty
                              ? null
                              : () {
                                  setState(() {
                                    if (allVisibleSelected) {
                                      for (final n in visible) {
                                        _urltestNodes.remove(n.section);
                                      }
                                    } else {
                                      for (final n in visible) {
                                        _urltestNodes.add(n.section);
                                      }
                                    }
                                  });
                                },
                          child: Text(allVisibleSelected ? tr("取消当前组") : tr("全选当前")),
                        ),
                        if (_urltestNodes.isNotEmpty)
                          ui.TextButton(
                            onPressed: () =>
                                setState(() => _urltestNodes.clear()),
                            child: Text(tr("清空")),
                          ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (visible.isEmpty)
                    DashboardBlock(
                      radius: 16,
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      child: Center(
                        child: Text(
                          widget.config.nodes.isEmpty
                              ? tr("暂无可选代理节点，请先更新订阅")
                              : tr("没有匹配的节点"),
                          style: ui.AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    )
                  else
                    SheetSectionCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      children: [
                        for (var i = 0; i < visible.length; i++) ...[
                          if (i > 0) const ui.Divider(height: 1),
                          _SelectableNodeRow(
                            node: visible[i],
                            selected: _useUrltest
                                ? _urltestNodes.contains(visible[i].section)
                                : _selectedNode == visible[i].section,
                            latencyMs: widget.latencies[visible[i].section],
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setState(() {
                                final sec = visible[i].section;
                                if (_useUrltest) {
                                  if (!_urltestNodes.remove(sec)) {
                                    _urltestNodes.add(sec);
                                  }
                                } else {
                                  _selectedNode = sec;
                                }
                              });
                            },
                          ),
                        ],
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

class _SelectableNodeRow extends StatelessWidget {
  const _SelectableNodeRow({
    required this.node,
    required this.selected,
    required this.latencyMs,
    required this.onTap,
  });

  final HomeProxyNode node;
  final bool selected;
  final int? latencyMs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressRegion(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            if (selected)
              const ui.SelectionBadge(size: 20)
            else
              SizedBox.square(
                dimension: 20,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: ui.AppShape.circle.copyWith(
                      side: BorderSide(
                        color: cs.outlineVariant.withValues(alpha: 0.7),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    node.displayLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.subheadline.of(
                      context,
                      emphasized: selected,
                    ),
                  ),
                  Text(
                    node.subtitle,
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
            if (latencyMs != null)
              StatusPill(
                label: latencyMs! >= 0 ? '${latencyMs}ms' : tr("超时"),
                tone: latencyMs! < 0
                    ? StatusTone.error
                    : latencyMs! <= 200
                    ? StatusTone.success
                    : StatusTone.warning,
                compact: true,
              ),
          ],
        ),
      ),
    );
  }
}
