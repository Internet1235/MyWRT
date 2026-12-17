import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../data/ubus_openwrt_ext.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';

// ============================================================================
// Shared Visual Hero Summary Card for OpenWrt Management Pages
// ============================================================================

class _ConfigHeroStat {
  const _ConfigHeroStat({
    required this.label,
    required this.value,
    this.accent,
  });

  final String label;
  final String value;
  final Color? accent;
}

class _ConfigPageHeroCard extends StatelessWidget {
  const _ConfigPageHeroCard({
    required this.glyph,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    this.statusLabel,
    this.statusTone = StatusTone.info,
    this.stats = const [],
    this.trailing,
  });

  final ui.Glyph glyph;
  final Color accentColor;
  final String title;
  final String subtitle;
  final String? statusLabel;
  final StatusTone statusTone;
  final List<_ConfigHeroStat> stats;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 12,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  shape: ui.AppShape.all(14),
                ),
                alignment: Alignment.center,
                child: ui.GlyphIcon(glyph, size: 22, color: accentColor),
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
                        Text(
                          title,
                          style: ui.AppTextStyle.headline.of(context),
                        ),
                        if (statusLabel != null)
                          StatusPill(
                            label: statusLabel!,
                            tone: statusTone,
                            showDot: statusTone == StatusTone.success,
                            compact: true,
                          ),
                      ],
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (stats.isNotEmpty)
            Row(
              spacing: 8,
              children: [
                for (final st in stats)
                  Expanded(
                    child: DashboardBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            st.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          Text(
                            st.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.subheadline
                                .of(context, emphasized: true)
                                .toTabular
                                .copyWith(color: st.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 1. OpenWrt Native Firewall Page (luci-app-firewall)
// ============================================================================

class FirewallPage extends StatefulWidget {
  const FirewallPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<FirewallPage> createState() => _FirewallPageState();
}

class _FirewallPageState extends State<FirewallPage> {
  int _tab = 0; // 0: 基本与区域, 1: 端口转发, 2: 通信规则, 3: NAT规则
  FirewallState _fw = const FirewallState();
  FirewallDefaults _draftDefaults = const FirewallDefaults();
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final state = await widget.store.client.fetchFirewallState();
      if (!mounted) return;
      setState(() {
        _fw = state;
        _draftDefaults = state.defaults;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _runMutation(
    Future<void> Function() task,
    String successMsg,
  ) async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    try {
      await task();
      await _load();
      if (mounted) showToast(context, successMsg, level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, '操作失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSection(String section, String title) async {
    final ok = await showConfirmDialog(
      context,
      title: '删除规则',
      message: '确定删除「$title」并重载防火墙？',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _runMutation(
      () => widget.store.client.deleteFirewallSection(section),
      '已删除并重载防火墙',
    );
  }

  Future<void> _editZone(FirewallZone zone) async {
    var draft = zone;
    final ok = await ui.showFloatingDialog<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setLocal) => ui.AlertDialog(
          title: '区域设置 · ${zone.name}',
          actions: [
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              _PolicyPickerRow(
                label: '入站数据',
                value: draft.input,
                onChanged: (v) => setLocal(() => draft = draft.copyWith(input: v)),
              ),
              _PolicyPickerRow(
                label: '出站数据',
                value: draft.output,
                onChanged: (v) => setLocal(() => draft = draft.copyWith(output: v)),
              ),
              _PolicyPickerRow(
                label: '转发策略',
                value: draft.forward,
                onChanged: (v) =>
                    setLocal(() => draft = draft.copyWith(forward: v)),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('IP 动态伪装 (MASQ)'),
                  ui.Switch(
                    value: draft.masq,
                    onChanged: (v) =>
                        setLocal(() => draft = draft.copyWith(masq: v)),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('MSS 钳制'),
                  ui.Switch(
                    value: draft.mtuFix,
                    onChanged: (v) =>
                        setLocal(() => draft = draft.copyWith(mtuFix: v)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      await _runMutation(
        () => widget.store.client.saveFirewallZone(draft),
        '区域规则已更新',
      );
    }
  }

  Future<void> _addForwarding() async {
    final zones = _fw.zones.map((z) => z.name).toList();
    if (zones.length < 2) {
      showToast(context, '至少需要两个防火墙区域', level: ui.BannerLevel.warning);
      return;
    }
    var src = zones.first;
    var dest = zones[1];
    final ok = await ui.showFloatingDialog<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setLocal) => ui.AlertDialog(
          title: '添加区域转发',
          actions: [
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('添加'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              const SheetFieldLabel('源区域'),
              Wrap(
                spacing: 6,
                children: [
                  for (final z in zones)
                    ui.Chip(
                      label: z,
                      selected: src == z,
                      onPressed: () => setLocal(() => src = z),
                    ),
                ],
              ),
              const SheetFieldLabel('目标区域'),
              Wrap(
                spacing: 6,
                children: [
                  for (final z in zones)
                    ui.Chip(
                      label: z,
                      selected: dest == z,
                      onPressed: () => setLocal(() => dest = z),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      await _runMutation(
        () => widget.store.client.addFirewallForwarding(src, dest),
        '已添加区域转发 $src → $dest',
      );
    }
  }

  Future<void> _editRedirect([FirewallRedirect? init]) async {
    final result = await ui.showFloatingDialog<FirewallRedirect>(
      context: context,
      child: _RedirectEditorDialog(initial: init),
    );
    if (result != null && mounted) {
      await _runMutation(
        () => widget.store.client.saveFirewallRedirect(result),
        '端口转发规则已保存',
      );
    }
  }

  Future<void> _editTrafficRule([FirewallRule? init]) async {
    final zones = ['', ..._fw.zones.map((z) => z.name)];
    final result = await ui.showFloatingDialog<FirewallRule>(
      context: context,
      child: _TrafficRuleEditorDialog(initial: init, zones: zones),
    );
    if (result != null && mounted) {
      await _runMutation(
        () => widget.store.client.saveFirewallRule(result),
        '通信规则已保存',
      );
    }
  }

  Future<void> _editNatRule([FirewallNatRule? init]) async {
    final result = await ui.showFloatingDialog<FirewallNatRule>(
      context: context,
      child: _NatRuleEditorDialog(initial: init),
    );
    if (result != null && mounted) {
      await _runMutation(
        () => widget.store.client.saveFirewallNatRule(result),
        'NAT 规则已保存',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top + ui.pageToolbarHeight + 8;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('防火墙'),
        pillActions: [
          if (_tab == 1)
            ui.IconButton(
              tooltip: '新增端口转发',
              onPressed: _busy ? null : () => _editRedirect(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            )
          else if (_tab == 2)
            ui.IconButton(
              tooltip: '新增通信规则',
              onPressed: _busy ? null : () => _editTrafficRule(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            )
          else if (_tab == 3)
            ui.IconButton(
              tooltip: '新增 NAT 规则',
              onPressed: _busy ? null : () => _editNatRule(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            ),
          ui.IconButton(
            tooltip: '刷新',
            onPressed: _busy ? null : _load,
            icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: ui.ActivityIndicator.page())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '读取防火墙配置失败：$_error',
                  style: TextStyle(color: cs.destructive),
                ),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(16, topPad + 6, 16, bottomPad + 28),
              children: [
                _ConfigPageHeroCard(
                  glyph: AppIcons.firewall,
                  accentColor: const Color(0xFF3B82F6),
                  title: '防火墙安全中心',
                  subtitle: _draftDefaults.flowOffloadingHw
                      ? '已启用硬件流量分载 (HW Offload) · 高速转发'
                      : (_draftDefaults.flowOffloading
                            ? '已启用软件流量分载 (Flow Offloading)'
                            : '标准 Netfilter 转发引擎 · 支持精细规则过滤'),
                  statusLabel: _draftDefaults.synFlood ? 'SYN 防御开' : '基础防护',
                  statusTone: _draftDefaults.synFlood
                      ? StatusTone.success
                      : StatusTone.info,
                  stats: [
                    _ConfigHeroStat(
                      label: '防火墙区域',
                      value: '${_fw.zones.length} 个',
                    ),
                    _ConfigHeroStat(
                      label: '端口转发',
                      value:
                          '${_fw.redirects.where((r) => r.enabled).length}/${_fw.redirects.length}',
                      accent: cs.primary,
                    ),
                    _ConfigHeroStat(
                      label: '规则 / NAT',
                      value: '${_fw.rules.length + _fw.nats.length} 条',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ui.SegmentedControl<int>(
                  value: _tab,
                  segments: [
                    (0, '常规区域'),
                    (1, '端口转发 (${_fw.redirects.length})'),
                    (2, '通信规则 (${_fw.rules.length})'),
                    (3, 'NAT (${_fw.nats.length})'),
                  ],
                  onChanged: (v) {
                    dismissKeyboardFocus();
                    setState(() => _tab = v);
                  },
                ),
                const SizedBox(height: 14),
                if (_tab == 0) _buildGeneralAndZones(cs),
                if (_tab == 1) _buildRedirects(cs),
                if (_tab == 2) _buildRules(cs),
                if (_tab == 3) _buildNats(cs),
              ],
            ),
    );
  }

  Widget _buildGeneralAndZones(ui.ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        SheetSectionCard(
          title: '基本设置',
          children: [
            Row(
              children: [
                const Expanded(child: Text('启用 SYN-flood 防御')),
                ui.Switch(
                  value: _draftDefaults.synFlood,
                  onChanged: (v) => setState(
                    () => _draftDefaults = _draftDefaults.copyWith(synFlood: v),
                  ),
                ),
              ],
            ),
            const ui.Divider(height: 8),
            Row(
              children: [
                const Expanded(child: Text('丢弃无效数据包')),
                ui.Switch(
                  value: _draftDefaults.dropInvalid,
                  onChanged: (v) => setState(
                    () =>
                        _draftDefaults = _draftDefaults.copyWith(dropInvalid: v),
                  ),
                ),
              ],
            ),
            const ui.Divider(height: 8),
            _PolicyPickerRow(
              label: '默认入站策略',
              value: _draftDefaults.input,
              onChanged: (v) => setState(
                () => _draftDefaults = _draftDefaults.copyWith(input: v),
              ),
            ),
            const ui.Divider(height: 8),
            _PolicyPickerRow(
              label: '默认出站策略',
              value: _draftDefaults.output,
              onChanged: (v) => setState(
                () => _draftDefaults = _draftDefaults.copyWith(output: v),
              ),
            ),
            const ui.Divider(height: 8),
            _PolicyPickerRow(
              label: '默认转发策略',
              value: _draftDefaults.forward,
              onChanged: (v) => setState(
                () => _draftDefaults = _draftDefaults.copyWith(forward: v),
              ),
            ),
            const ui.Divider(height: 8),
            Row(
              children: [
                const Expanded(child: Text('软件流量分载 (Flow Offloading)')),
                ui.Switch(
                  value: _draftDefaults.flowOffloading,
                  onChanged: (v) => setState(
                    () => _draftDefaults = _draftDefaults.copyWith(
                      flowOffloading: v,
                      flowOffloadingHw:
                          v ? _draftDefaults.flowOffloadingHw : false,
                    ),
                  ),
                ),
              ],
            ),
            if (_draftDefaults.flowOffloading) ...[
              const ui.Divider(height: 8),
              Row(
                children: [
                  const Expanded(child: Text('硬件流量分载 (HW Offload)')),
                  ui.Switch(
                    value: _draftDefaults.flowOffloadingHw,
                    onChanged: (v) => setState(
                      () => _draftDefaults =
                          _draftDefaults.copyWith(flowOffloadingHw: v),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            ui.FilledButton(
              onPressed: _busy
                  ? null
                  : () => _runMutation(
                        () => widget.store.client
                            .saveFirewallDefaults(_draftDefaults),
                        '基本设置已保存并重载防火墙',
                      ),
              child: Text(_busy ? '保存中...' : '保存并应用基本设置'),
            ),
            const SizedBox(height: 6),
          ],
        ),
        SheetSectionCard(
          title: '防火墙区域 (${_fw.zones.length})',
          children: [
            for (var i = 0; i < _fw.zones.length; i++) ...[
              if (i > 0) const ui.Divider(height: 1),
              ui.PressRegion(
                onTap: () => _editZone(_fw.zones[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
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
                                    _fw.zones[i].name.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ui.AppTextStyle.headline.of(context),
                                  ),
                                ),
                                if (_fw.zones[i].masq)
                                  StatusPill(
                                    label: 'MASQ',
                                    tone: StatusTone.info,
                                    compact: true,
                                  ),
                                if (_fw.zones[i].mtuFix)
                                  StatusPill(
                                    label: 'MSS',
                                    tone: StatusTone.muted,
                                    compact: true,
                                  ),
                              ],
                            ),
                            Text(
                              '入 ${_fw.zones[i].input} · 出 ${_fw.zones[i].output} · 转发 ${_fw.zones[i].forward}',
                              style: ui.AppTextStyle.caption1
                                  .of(context)
                                  .toTabular
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      ui.GlyphIcon(
                        AppIcons.edit,
                        size: 17,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        SheetSectionCard(
          title: '区域间转发 (${_fw.forwardings.length})',
          children: [
            for (var i = 0; i < _fw.forwardings.length; i++) ...[
              if (i > 0) const ui.Divider(height: 1),
              Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '${_fw.forwardings[i].src.toUpperCase()}  →  ${_fw.forwardings[i].dest.toUpperCase()}',
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                  ),
                  ui.IconButton(
                    tooltip: '删除',
                    onPressed: _busy
                        ? null
                        : () => _deleteSection(
                              _fw.forwardings[i].section,
                              '${_fw.forwardings[i].src}→${_fw.forwardings[i].dest}',
                            ),
                    icon: ui.GlyphIcon(
                      AppIcons.trash,
                      size: 17,
                      color: cs.destructive,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            ui.OutlinedButton(
              onPressed: _busy ? null : _addForwarding,
              child: const Text('+ 添加区域间转发'),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ],
    );
  }

  Widget _buildRedirects(ui.ColorScheme cs) {
    if (_fw.redirects.isEmpty) {
      return DashboardCard(
        padding: const EdgeInsets.all(28),
        child: Column(
          spacing: 12,
          children: [
            Text('暂无端口转发规则', style: TextStyle(color: cs.onSurfaceVariant)),
            ui.FilledButton(
              onPressed: _busy ? null : () => _editRedirect(),
              child: const Text('+ 新增端口转发'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final r in _fw.redirects)
          DashboardCard(
            radius: 20,
            padding: const EdgeInsets.all(14),
            onPressed: () => _editRedirect(r),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        r.name.isEmpty ? r.section : r.name,
                        style: ui.AppTextStyle.headline.of(context),
                      ),
                      Text(
                        '${r.proto.toUpperCase()} · ${r.src}:${r.srcDport} → ${r.destIp}:${r.destPort.isEmpty ? r.srcDport : r.destPort}',
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ui.Switch(
                  value: r.enabled,
                  onChanged: _busy
                      ? null
                      : (v) => _runMutation(
                            () => widget.store.client
                                .saveFirewallRedirect(r.copyWith(enabled: v)),
                            v ? '已启用规则' : '已停用规则',
                          ),
                ),
                ui.IconButton(
                  tooltip: '删除',
                  onPressed: _busy
                      ? null
                      : () => _deleteSection(
                            r.section,
                            r.name.isEmpty ? r.section : r.name,
                          ),
                  icon: ui.GlyphIcon(
                    AppIcons.trash,
                    size: 17,
                    color: cs.destructive,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRules(ui.ColorScheme cs) {
    if (_fw.rules.isEmpty) {
      return DashboardCard(
        padding: const EdgeInsets.all(28),
        child: Column(
          spacing: 12,
          children: [
            Text('暂无通信规则', style: TextStyle(color: cs.onSurfaceVariant)),
            ui.FilledButton(
              onPressed: _busy ? null : () => _editTrafficRule(),
              child: const Text('+ 新增通信规则'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final r in _fw.rules)
          DashboardCard(
            radius: 20,
            padding: const EdgeInsets.all(14),
            onPressed: () => _editTrafficRule(r),
            child: Row(
              children: [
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
                              r.name.isEmpty ? r.section : r.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.headline.of(context),
                            ),
                          ),
                          StatusPill(
                            label: r.target,
                            color: r.target == 'ACCEPT'
                                ? cs.success
                                : cs.destructive,
                            compact: true,
                          ),
                        ],
                      ),
                      Text(
                        '${r.src.isEmpty ? '*' : r.src} → ${r.dest.isEmpty ? '本机' : r.dest} · ${r.proto} ${r.destPort}',
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ui.Switch(
                  value: r.enabled,
                  onChanged: _busy
                      ? null
                      : (v) => _runMutation(
                            () => widget.store.client
                                .saveFirewallRule(r.copyWith(enabled: v)),
                            v ? '已启用规则' : '已停用规则',
                          ),
                ),
                ui.IconButton(
                  tooltip: '删除',
                  onPressed: _busy
                      ? null
                      : () => _deleteSection(
                            r.section,
                            r.name.isEmpty ? r.section : r.name,
                          ),
                  icon: ui.GlyphIcon(
                    AppIcons.trash,
                    size: 17,
                    color: cs.destructive,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildNats(ui.ColorScheme cs) {
    if (_fw.nats.isEmpty) {
      return DashboardCard(
        padding: const EdgeInsets.all(28),
        child: Column(
          spacing: 12,
          children: [
            Text('暂无 NAT 规则', style: TextStyle(color: cs.onSurfaceVariant)),
            ui.FilledButton(
              onPressed: _busy ? null : () => _editNatRule(),
              child: const Text('+ 新增 NAT 规则'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        for (final n in _fw.nats)
          DashboardCard(
            radius: 20,
            padding: const EdgeInsets.all(14),
            onPressed: () => _editNatRule(n),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        n.name.isEmpty ? n.section : n.name,
                        style: ui.AppTextStyle.headline.of(context),
                      ),
                      Text(
                        '${n.src} · ${n.target} ${n.snatIp}',
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ui.Switch(
                  value: n.enabled,
                  onChanged: _busy
                      ? null
                      : (v) => _runMutation(
                            () => widget.store.client
                                .saveFirewallNatRule(n.copyWith(enabled: v)),
                            v ? '已启用 NAT' : '已停用 NAT',
                          ),
                ),
                ui.IconButton(
                  tooltip: '删除',
                  onPressed: _busy
                      ? null
                      : () => _deleteSection(
                            n.section,
                            n.name.isEmpty ? n.section : n.name,
                          ),
                  icon: ui.GlyphIcon(
                    AppIcons.trash,
                    size: 17,
                    color: cs.destructive,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PolicyPickerRow extends StatelessWidget {
  const _PolicyPickerRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Text(
            label,
            style: ui.AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          ui.SegmentedControl<String>(
            value: value,
            segments: const [
              ('ACCEPT', '接受'),
              ('REJECT', '拒绝'),
              ('DROP', '丢弃'),
            ],
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. Scheduled Reboot & Crontab Page (luci-app-autoreboot + crontabs)
// ============================================================================

class ScheduledRebootPage extends StatefulWidget {
  const ScheduledRebootPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<ScheduledRebootPage> createState() => _ScheduledRebootPageState();
}

class _ScheduledRebootPageState extends State<ScheduledRebootPage> {
  ScheduledRebootState _state = const ScheduledRebootState();
  final TextEditingController _cronCtrl = TextEditingController();
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _cronCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.store.client.fetchScheduledReboot();
      if (!mounted) return;
      _cronCtrl.text = res.crontabText;
      setState(() {
        _state = res;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showToast(context, '读取定时任务失败：$e', level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _editAutorebootRule([AutorebootRule? init]) async {
    final result = await ui.showFloatingDialog<AutorebootRule>(
      context: context,
      child: _AutorebootEditorDialog(initial: init, schema: _state.schema),
    );
    if (result != null && mounted) {
      setState(() => _busy = true);
      try {
        await widget.store.client.saveAutorebootRule(
          result,
          schema: _state.schema,
        );
        await _load();
        if (mounted) {
          showToast(context, '定时重启计划已保存并生效', level: ui.BannerLevel.success);
        }
      } catch (e) {
        if (mounted) {
          showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleAutorebootRule(AutorebootRule rule, bool enabled) async {
    setState(() => _busy = true);
    try {
      await widget.store.client.saveAutorebootRule(
        rule.copyWith(enabled: enabled),
        schema: _state.schema,
      );
      await _load();
      if (mounted) {
        showToast(
          context,
          enabled ? '已启用定时重启计划' : '已暂停定时重启计划',
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, '切换状态失败：$e', level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAutorebootRule(AutorebootRule rule) async {
    final confirmed = await ui.showFloatingDialog<bool>(
      context: context,
      child: ui.AlertDialog(
        title: '删除定时重启计划',
        destructive: true,
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
        child: Text('确定删除「${rule.weekLabel} ${rule.timeText}」吗？'),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.client.deleteAutorebootRule(rule.section);
      await _load();
      if (mounted) {
        showToast(context, '定时重启计划已删除', level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, '删除失败：$e', level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveCron() async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    try {
      await widget.store.client.saveCrontab(_cronCtrl.text);
      await _load();
      if (mounted) {
        showToast(context, '计划任务已保存并重载 Cron', level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top + ui.pageToolbarHeight + 8;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('定时重启'),
        pillActions: [
          if (_state.hasAutoreboot)
            ui.IconButton(
              tooltip: '新增重启计划',
              onPressed: _busy ? null : () => _editAutorebootRule(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            ),
          ui.IconButton(
            tooltip: '刷新',
            onPressed: _busy ? null : _load,
            icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: ui.ActivityIndicator.page())
          : ListView(
              padding: EdgeInsets.fromLTRB(16, topPad + 6, 16, bottomPad + 28),
              children: [
                _ConfigPageHeroCard(
                  glyph: AppIcons.scheduleClock,
                  accentColor: const Color(0xFFF59E0B),
                  title: '定时重启与计划任务',
                  subtitle: _state.cronRunning
                      ? '系统 Cron 守护进程运行正常，将按计划自动执行任务'
                      : '系统 Cron 服务当前未运行，保存计划时将自动重载',
                  statusLabel: _state.cronRunning ? 'Cron 运行中' : 'Cron 未运行',
                  statusTone: _state.cronRunning
                      ? StatusTone.success
                      : StatusTone.warning,
                  stats: [
                    _ConfigHeroStat(
                      label: '重启计划',
                      value:
                          '${_state.rules.where((r) => r.enabled).length}/${_state.rules.length} 启用',
                      accent: cs.primary,
                    ),
                    _ConfigHeroStat(
                      label: 'Crontab 任务',
                      value:
                          '${_state.crontabText.split('\n').where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#')).length} 条',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_state.hasAutoreboot) ...[
                  SheetSectionCard(
                    title: '定时重启计划 (Autoreboot)',
                    children: [
                      if (_state.rules.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: ui.OutlinedButton(
                            onPressed: _busy ? null : () => _editAutorebootRule(),
                            child: const Text('+ 添加定时重启计划'),
                          ),
                        )
                      else
                        for (var i = 0; i < _state.rules.length; i++) ...[
                          if (i > 0) const ui.Divider(height: 1),
                          Row(
                            children: [
                              Expanded(
                                child: ui.PressRegion(
                                  onTap: _busy
                                      ? null
                                      : () =>
                                            _editAutorebootRule(_state.rules[i]),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 3,
                                      children: [
                                        Text(
                                          '${_state.rules[i].weekLabel} ${_state.rules[i].timeText}',
                                          style: ui.AppTextStyle.headline.of(
                                            context,
                                          ),
                                        ),
                                        Text(
                                          [
                                            _state.rules[i].enabled
                                                ? '自动执行重启'
                                                : '已暂停',
                                            if (_state
                                                .rules[i]
                                                .dateConstraintText
                                                .isNotEmpty)
                                              _state
                                                  .rules[i]
                                                  .dateConstraintText,
                                          ].join(' · '),
                                          style: ui.AppTextStyle.caption1
                                              .of(context)
                                              .copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              ui.Switch(
                                value: _state.rules[i].enabled,
                                onChanged: _busy
                                    ? null
                                    : (v) => _toggleAutorebootRule(
                                        _state.rules[i],
                                        v,
                                      ),
                              ),
                              ui.IconButton(
                                tooltip: '删除',
                                onPressed: _busy
                                    ? null
                                    : () => _deleteAutorebootRule(
                                        _state.rules[i],
                                      ),
                                icon: ui.GlyphIcon(
                                  AppIcons.trash,
                                  size: 17,
                                  color: cs.destructive,
                                ),
                              ),
                            ],
                          ),
                        ],
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                SheetSectionCard(
                  title:
                      '计划任务 (Crontab · ${_state.cronRunning ? '运行中' : '未运行'})',
                  children: [
                    const SizedBox(height: 6),
                    ui.TextField(
                      controller: _cronCtrl,
                      minLines: 6,
                      maxLines: 12,
                      decoration: const ui.InputDecoration(
                        hintText: '# 例如每天凌晨 4 点重启\n0 4 * * * sleep 5 && touch /etc/banner && reboot',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: ui.OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () {
                                    const line =
                                        '0 4 * * * sleep 5 && touch /etc/banner && reboot';
                                    if (!_cronCtrl.text.contains(line)) {
                                      _cronCtrl.text =
                                          _cronCtrl.text.trim().isEmpty
                                              ? line
                                              : '${_cronCtrl.text.trim()}\n$line';
                                    }
                                  },
                            child: const Text('插入凌晨4点重启'),
                          ),
                        ),
                        Expanded(
                          child: ui.FilledButton(
                            onPressed: _busy ? null : _saveCron,
                            child: Text(_busy ? '保存中...' : '保存并重载'),
                          ),
                        ),
                      ],
                    ),
                    if (_state.hasAutoreboot) ...[
                      const SizedBox(height: 8),
                      Text(
                        '提示：带 #autoreboot_ 标记的条目由上方定时重启计划自动同步管理。',
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
              ],
            ),
    );
  }
}

// ============================================================================
// 3. System Settings Page (luci-mod-system -> System)
// ============================================================================

class SystemSettingsPage extends StatefulWidget {
  const SystemSettingsPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<SystemSettingsPage> createState() => _SystemSettingsPageState();
}

class _SystemSettingsPageState extends State<SystemSettingsPage> {
  SystemSettingsData _data = const SystemSettingsData();
  final TextEditingController _hostCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _logSizeCtrl = TextEditingController();
  final TextEditingController _logIpCtrl = TextEditingController();
  final TextEditingController _logPortCtrl = TextEditingController();
  final TextEditingController _ntpServersCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _descCtrl.dispose();
    _notesCtrl.dispose();
    _logSizeCtrl.dispose();
    _logIpCtrl.dispose();
    _logPortCtrl.dispose();
    _ntpServersCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.store.client.fetchSystemSettings();
      if (!mounted) return;
      _hostCtrl.text = res.hostname;
      _descCtrl.text = res.description;
      _notesCtrl.text = res.notes;
      _logSizeCtrl.text = '${res.logSizeKiB}';
      _logIpCtrl.text = res.logIp;
      _logPortCtrl.text = '${res.logPort}';
      _ntpServersCtrl.text = res.ntpServers.join('\n');
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showToast(context, '读取系统设置失败：$e', level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _syncClock() async {
    try {
      await widget.store.client.syncRouterClock();
      await _load();
      if (mounted) showToast(context, '已同步本机时间', level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, '同步失败：$e', level: ui.BannerLevel.error);
    }
  }

  Future<void> _pickTimezone() async {
    var filter = '';
    final chosen = await ui.showFloatingDialog<String>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setLocal) {
          final zones = _data.availableZonenames
              .where(
                (z) => filter.isEmpty ||
                    z.toLowerCase().contains(filter.toLowerCase()),
              )
              .take(80)
              .toList();
          return ui.AlertDialog(
            title: '选择时区',
            hasFields: true,
            actions: [
              ui.TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
            child: SizedBox(
              height: 340,
              child: Column(
                spacing: 8,
                children: [
                  ui.SearchField(
                    hintText: '搜索时区（如 Asia/Shanghai）',
                    onChanged: (v) => setLocal(() => filter = v),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: zones.length,
                      itemBuilder: (_, idx) {
                        final z = zones[idx];
                        return ui.PressRegion(
                          onTap: () => Navigator.of(ctx).pop(z),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Expanded(child: Text(z)),
                                if (z == _data.zonename)
                                  const ui.GlyphIcon(ui.Glyphs.check, size: 16),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _data = _data.copyWith(zonename: chosen));
    }
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    setState(() => _saving = true);
    try {
      final updated = _data.copyWith(
        hostname: _hostCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        notes: _notesCtrl.text.trim(),
        logSizeKiB: int.tryParse(_logSizeCtrl.text.trim()) ?? 64,
        logIp: _logIpCtrl.text.trim(),
        logPort: int.tryParse(_logPortCtrl.text.trim()) ?? 514,
        ntpServers: _ntpServersCtrl.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      );
      await widget.store.client.saveSystemSettings(updated);
      unawaited(widget.store.refreshSnapshot());
      if (mounted) {
        showToast(context, '系统设置已保存并应用', level: ui.BannerLevel.success);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top + ui.pageToolbarHeight + 8;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final dt = DateTime.fromMillisecondsSinceEpoch(_data.localUnixTime * 1000);
    final timeStr =
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('系统'),
        accentAction: GlassCircleButton(
          tooltip: '保存并应用',
          isSelected: true,
          onPressed: _saving ? null : _save,
          icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        ),
      ),
      body: _loading
          ? const Center(child: ui.ActivityIndicator.page())
          : ui.FilledInputTheme(
              borderRadius: ui.AppRadius.all(14),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topPad + 6, 16, bottomPad + 28),
                children: [
                  _ConfigPageHeroCard(
                    glyph: AppIcons.system,
                    accentColor: const Color(0xFF10B981),
                    title: _data.hostname.isEmpty ? 'OpenWrt 系统' : _data.hostname,
                    subtitle: '当前时区 ${_data.zonename} · 本地时钟 $timeStr',
                    statusLabel: _data.ntpEnabled ? 'NTP 已同步' : '手动校时',
                    statusTone: _data.ntpEnabled
                        ? StatusTone.success
                        : StatusTone.muted,
                    trailing: ui.TonalButton(
                      label: '校时',
                      glyph: AppIcons.timer,
                      size: ui.TonalButtonSize.compact,
                      onPressed: _syncClock,
                    ),
                    stats: [
                      _ConfigHeroStat(
                        label: '日志缓冲',
                        value: '${_data.logSizeKiB} KiB',
                      ),
                      _ConfigHeroStat(
                        label: 'NTP 源',
                        value: '${_data.ntpServers.length} 个',
                        accent: cs.primary,
                      ),
                      _ConfigHeroStat(
                        label: '指示灯',
                        value: '${_data.leds.length} 组',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '常规属性',
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '本地时间',
                                    style: ui.AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(color: cs.onSurfaceVariant),
                                  ),
                                  Text(
                                    timeStr,
                                    style: ui.AppTextStyle.subheadline
                                        .of(context, emphasized: true)
                                        .toTabular,
                                  ),
                                ],
                              ),
                            ),
                            ui.TonalChip(
                              label: '与手机同步',
                              color: cs.primaryContainer,
                              foregroundColor: cs.onPrimaryContainer,
                              onPressed: _syncClock,
                            ),
                          ],
                        ),
                      ),
                      const ui.Divider(height: 8),
                      const SheetFieldLabel('主机名'),
                      ui.TextField(controller: _hostCtrl),
                      const SizedBox(height: 10),
                      const SheetFieldLabel('描述'),
                      ui.TextField(controller: _descCtrl),
                      const SizedBox(height: 10),
                      const SheetFieldLabel('备注'),
                      ui.TextField(controller: _notesCtrl, minLines: 2, maxLines: 4),
                      const SizedBox(height: 10),
                      ui.PressRegion(
                        onTap: _pickTimezone,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              const Expanded(child: Text('时区')),
                              Text(
                                _data.zonename,
                                style: TextStyle(color: cs.primary),
                              ),
                              const SizedBox(width: 4),
                              ui.GlyphIcon(
                                ui.Glyphs.chevronForward,
                                size: 16,
                                color: cs.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '日志设置',
                    children: [
                      const SheetFieldLabel('系统日志缓冲区大小 (KiB)'),
                      ui.TextField(
                        controller: _logSizeCtrl,
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Expanded(child: Text('外发远程日志')),
                          ui.Switch(
                            value: _data.logRemote,
                            onChanged: (v) => setState(
                              () => _data = _data.copyWith(logRemote: v),
                            ),
                          ),
                        ],
                      ),
                      if (_data.logRemote) ...[
                        const SizedBox(height: 8),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              flex: 2,
                              child: ui.TextField(
                                controller: _logIpCtrl,
                                decoration: const ui.InputDecoration(
                                  hintText: '远程日志服务器 IP',
                                ),
                              ),
                            ),
                            Expanded(
                              child: ui.TextField(
                                controller: _logPortCtrl,
                                keyboardType: TextInputType.number,
                                decoration:
                                    const ui.InputDecoration(hintText: '514'),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '时间同步 (NTP)',
                    children: [
                      Row(
                        children: [
                          const Expanded(child: Text('启用 NTP 客户端')),
                          ui.Switch(
                            value: _data.ntpEnabled,
                            onChanged: (v) => setState(
                              () => _data = _data.copyWith(ntpEnabled: v),
                            ),
                          ),
                        ],
                      ),
                      const ui.Divider(height: 8),
                      Row(
                        children: [
                          const Expanded(child: Text('作为 NTP 服务器提供同步')),
                          ui.Switch(
                            value: _data.ntpServe,
                            onChanged: (v) => setState(
                              () => _data = _data.copyWith(ntpServe: v),
                            ),
                          ),
                        ],
                      ),
                      const SheetFieldLabel('NTP 服务器列表（每行一个）'),
                      ui.TextField(
                        controller: _ntpServersCtrl,
                        minLines: 3,
                        maxLines: 6,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  if (_data.leds.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    SheetSectionCard(
                      title: '指示灯状态 (${_data.leds.length})',
                      children: [
                        for (var i = 0; i < _data.leds.length; i++) ...[
                          if (i > 0) const ui.Divider(height: 1),
                          KeyValueRow(
                            label: _data.leds[i].name,
                            value: _data.leds[i].trigger,
                          ),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ui.FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? '保存中...' : '保存并应用'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

// ============================================================================
// 4. Administration Page (luci-mod-system -> Admin / Dropbear / SSH Keys)
// ============================================================================

class AdminPage extends StatefulWidget {
  const AdminPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final TextEditingController _pw1Ctrl = TextEditingController();
  final TextEditingController _pw2Ctrl = TextEditingController();
  final TextEditingController _keysCtrl = TextEditingController();
  AdminSettingsData _admin = const AdminSettingsData();
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _pw1Ctrl.dispose();
    _pw2Ctrl.dispose();
    _keysCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.store.client.fetchAdminSettings();
      if (!mounted) return;
      _keysCtrl.text = res.authorizedKeysText;
      setState(() {
        _admin = res;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showToast(context, '读取管理权配置失败：$e', level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _changePassword() async {
    dismissKeyboardFocus();
    final p1 = _pw1Ctrl.text;
    final p2 = _pw2Ctrl.text;
    if (p1.isEmpty) {
      showToast(context, '请输入新密码', level: ui.BannerLevel.warning);
      return;
    }
    if (p1 != p2) {
      showToast(context, '两次输入的密码不一致', level: ui.BannerLevel.error);
      return;
    }
    final targetClient = widget.store.client;
    final targetUser = widget.store.username;
    final targetProfileId = widget.store.activeProfile?.id ?? '';
    setState(() => _busy = true);
    try {
      await targetClient.changeRouterPassword(targetUser, p1);
      if (targetProfileId.isNotEmpty) {
        RouterProfile? targetProfile;
        for (final p in widget.store.routerProfiles) {
          if (p.id == targetProfileId) {
            targetProfile = p;
            break;
          }
        }
        if (targetProfile != null) {
          await widget.store.saveRouterProfile(
            targetProfile.copyWith(password: p1),
          );
        }
      }
      if (!mounted) return;
      _pw1Ctrl.clear();
      _pw2Ctrl.clear();
      showToast(context, '管理员密码已修改并同步至本地配置', level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, '修改失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDropbear([DropbearInstance? init]) async {
    final result = await ui.showFloatingDialog<DropbearInstance>(
      context: context,
      child: _DropbearEditorDialog(
        initial: init,
        availableInterfaces: _admin.availableInterfaces,
      ),
    );
    if (result != null && mounted) {
      setState(() => _busy = true);
      try {
        await widget.store.client.saveDropbearInstance(result);
        await _load();
        if (mounted) {
          showToast(context, 'SSH 实例已保存并重启', level: ui.BannerLevel.success);
        }
      } catch (e) {
        if (mounted) showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _importPublicKeyFile() async {
    final picked = await widget.store.prefs.pickFile();
    if (picked == null || !mounted) return;
    try {
      final content = (await File(picked.path).readAsString()).trim();
      if (!mounted || content.isEmpty) return;
      _keysCtrl.text = _keysCtrl.text.trim().isEmpty
          ? content
          : '${_keysCtrl.text.trim()}\n$content';
      showToast(context, '已追加公钥 ${picked.name}', level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, '读取公钥失败：$e', level: ui.BannerLevel.error);
    }
  }

  Future<void> _saveKeys() async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    try {
      await widget.store.client.saveAuthorizedKeys(_keysCtrl.text);
      await _load();
      if (mounted) {
        showToast(context, 'SSH 公钥列表已保存', level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top + ui.pageToolbarHeight + 8;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('管理权'),
        pillActions: [
          ui.IconButton(
            tooltip: '新增 SSH 实例',
            onPressed: _busy ? null : () => _editDropbear(),
            icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: ui.ActivityIndicator.page())
          : ui.FilledInputTheme(
              borderRadius: ui.AppRadius.all(14),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topPad + 6, 16, bottomPad + 28),
                children: [
                  _ConfigPageHeroCard(
                    glyph: AppIcons.keyShield,
                    accentColor: const Color(0xFF8B5CF6),
                    title: '管理权与 SSH 访问',
                    subtitle: '管理路由器 Root 密码、Dropbear SSH 端口与免密登录公钥',
                    statusLabel:
                        _admin.dropbearInstances.any((d) => d.enabled)
                        ? 'SSH 已开启'
                        : 'SSH 已停用',
                    statusTone:
                        _admin.dropbearInstances.any((d) => d.enabled)
                        ? StatusTone.success
                        : StatusTone.muted,
                    stats: [
                      _ConfigHeroStat(
                        label: 'SSH 实例',
                        value:
                            '${_admin.dropbearInstances.where((d) => d.enabled).length}/${_admin.dropbearInstances.length}',
                        accent: cs.primary,
                      ),
                      _ConfigHeroStat(
                        label: '授权公钥',
                        value:
                            '${_admin.authorizedKeysText.split('\n').where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#')).length} 条',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '路由器密码 (${widget.store.username})',
                    children: [
                      const SheetFieldLabel('新密码'),
                      ui.SecretTextFormField(
                        controller: _pw1Ctrl,
                        decoration: const ui.InputDecoration(hintText: '输入新管理员密码'),
                      ),
                      const SizedBox(height: 10),
                      const SheetFieldLabel('确认新密码'),
                      ui.SecretTextFormField(
                        controller: _pw2Ctrl,
                        decoration: const ui.InputDecoration(hintText: '再次输入确认'),
                      ),
                      const SizedBox(height: 12),
                      ui.FilledButton(
                        onPressed: _busy ? null : _changePassword,
                        child: const Text('更改密码'),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: 'SSH 访问 (Dropbear · ${_admin.dropbearInstances.length})',
                    children: [
                      for (var i = 0; i < _admin.dropbearInstances.length; i++) ...[
                        if (i > 0) const ui.Divider(height: 1),
                        () {
                          final d = _admin.dropbearInstances[i];
                          return Row(
                            children: [
                              Expanded(
                                child: ui.PressRegion(
                                  onTap: () => _editDropbear(d),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 3,
                                      children: [
                                        Row(
                                          spacing: 6,
                                          children: [
                                            Text(
                                              d.interfaceName.isEmpty
                                                  ? '全部接口 :${d.port}'
                                                  : '${d.interfaceName} :${d.port}',
                                              style: ui.AppTextStyle.headline.of(
                                                context,
                                              ),
                                            ),
                                            StatusPill(
                                              label: d.enabled ? '已启用' : '已停用',
                                              tone: d.enabled
                                                  ? StatusTone.success
                                                  : StatusTone.muted,
                                              compact: true,
                                            ),
                                          ],
                                        ),
                                        Text(
                                          '密码登录:${d.passwordAuth ? '开' : '关'} · Root密码:${d.rootPasswordAuth ? '开' : '关'}',
                                          style: ui.AppTextStyle.caption1
                                              .of(context)
                                              .copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (_admin.dropbearInstances.length > 1)
                                ui.IconButton(
                                  tooltip: '删除实例',
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          setState(() => _busy = true);
                                          await widget.store.client
                                              .deleteDropbearInstance(d.section);
                                          await _load();
                                          if (mounted) {
                                            setState(() => _busy = false);
                                          }
                                        },
                                  icon: ui.GlyphIcon(
                                    AppIcons.trash,
                                    size: 17,
                                    color: cs.destructive,
                                  ),
                                ),
                            ],
                          );
                        }(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: 'SSH 公钥 (/etc/dropbear/authorized_keys)',
                    children: [
                      const SizedBox(height: 6),
                      ui.TextField(
                        controller: _keysCtrl,
                        minLines: 4,
                        maxLines: 9,
                        decoration: const ui.InputDecoration(
                          hintText: 'ssh-ed25519 AAAA... user@host',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: ui.OutlinedButton(
                              onPressed: _busy ? null : _importPublicKeyFile,
                              child: const Text('导入 .pub 公钥'),
                            ),
                          ),
                          Expanded(
                            child: ui.FilledButton(
                              onPressed: _busy ? null : _saveKeys,
                              child: const Text('保存公钥'),
                            ),
                          ),
                        ],
                      ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ],
                ),
              ),
    );
  }
}

// ============================================================================
// 5. Backup & Flash Firmware Page (luci-mod-system -> Flashops)
// ============================================================================

class BackupFlashPage extends StatefulWidget {
  const BackupFlashPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<BackupFlashPage> createState() => _BackupFlashPageState();
}

class _BackupFlashPageState extends State<BackupFlashPage> {
  final TextEditingController _keepConfCtrl = TextEditingController();
  List<String> _backupFiles = const [];
  String? _uploadedFirmwareRemote;
  FirmwareValidationResult? _firmwareCheck;
  int _firmwareUploadToken = 0;
  int? _forceFlashApprovedToken;
  bool _keepSettings = true;
  bool _forceFlash = false;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _keepConfCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.store.client.fetchSysupgradeBackupConfig();
      if (!mounted) return;
      _keepConfCtrl.text = res.keepConfigText;
      setState(() {
        _backupFiles = res.files;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showToast(context, '读取备份信息失败：$e', level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _downloadBackup() async {
    setState(() => _busy = true);
    try {
      final bytes = await widget.store.client.createAndDownloadConfigBackup();
      if (!mounted) return;
      final now = DateTime.now();
      final name =
          'backup-MyWRT-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.tar.gz';
      final tmpFile = File('${Directory.systemTemp.path}/$name');
      await tmpFile.writeAsBytes(bytes, flush: true);
      bool saved = false;
      try {
        saved = await widget.store.prefs.saveFile(
          srcPath: tmpFile.path,
          fileName: name,
        );
      } finally {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      if (mounted) {
        showToast(
          context,
          saved
              ? '已保存配置备份 $name (${FormatUtils.formatBytes(bytes.length)})'
              : '已取消保存',
          level: saved ? ui.BannerLevel.success : ui.BannerLevel.info,
        );
      }
    } catch (e) {
      if (mounted) showToast(context, '生成备份失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadAndRestoreBackup() async {
    final picked = await widget.store.prefs.pickFile();
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    try {
      const remotePath = '/tmp/mywrt-restore.tar.gz';
      final file = File(picked.path);
      final len = await file.length();
      await widget.store.client.uploadCgiFile(
        remotePath: remotePath,
        openStream: file.openRead,
        byteLength: len,
        fileName: picked.name,
      );
      final entries = await widget.store.client.inspectUploadedBackupArchive(
        remotePath,
      );
      if (!mounted) return;
      setState(() => _busy = false);

      final confirmed = await showConfirmDialog(
        context,
        title: '确认恢复配置备份',
        message: '备份归档包含 ${entries.length} 个文件，恢复后路由器将自动重启。确定继续？',
        confirmLabel: '恢复并重启',
        destructive: true,
      );
      if (!confirmed || !mounted) return;
      setState(() => _busy = true);
      await widget.store.client.restoreBackupArchive(remotePath);
      if (mounted) {
        showToast(context, '配置已恢复，路由器正在重启', level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, '恢复备份失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _performReset() async {
    final confirmed = await showConfirmDialog(
      context,
      title: '恢复出厂设置',
      message: '将清空 Overlay 中的全部个人配置与已安装软件并立即重启路由器，此操作不可撤销！',
      confirmLabel: '确认重置',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.client.performFirstbootReset();
      if (mounted) {
        showToast(context, '已执行恢复出厂并重启路由器', level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, '重置失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveKeepConf() async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    try {
      await widget.store.client.saveSysupgradeKeepConf(_keepConfCtrl.text);
      await _load();
      if (mounted) showToast(context, '保留文件配置已保存', level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showBackupListDialog() {
    ui.showFloatingDialog<void>(
      context: context,
      child: ui.AlertDialog(
        title: '将被保留的配置文件 (${_backupFiles.length})',
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: SizedBox(
          height: 320,
          width: double.maxFinite,
          child: ListView.builder(
            itemCount: _backupFiles.length,
            itemBuilder: (_, idx) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                _backupFiles[idx],
                style: ui.AppTextStyle.caption1.of(context).toTabular,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _uploadAndValidateFirmware() async {
    final picked = await widget.store.prefs.pickFile();
    if (picked == null || !mounted) return;
    final targetClient = widget.store.client;
    final targetGen = widget.store.sessionGen;
    final uploadToken = ++_firmwareUploadToken;
    setState(() {
      _busy = true;
      _uploadedFirmwareRemote = null;
      _firmwareCheck = null;
      _forceFlash = false;
      _forceFlashApprovedToken = null;
    });
    try {
      const remotePath = '/tmp/firmware.img';
      final file = File(picked.path);
      final len = await file.length();
      await targetClient.uploadCgiFile(
        remotePath: remotePath,
        openStream: file.openRead,
        byteLength: len,
        fileName: picked.name,
      );
      final val = await targetClient.validateFirmwareImage(remotePath);
      if (!mounted ||
          uploadToken != _firmwareUploadToken ||
          widget.store.sessionGen != targetGen) {
        return;
      }
      setState(() {
        _uploadedFirmwareRemote = remotePath;
        _firmwareCheck = val;
        _keepSettings = val.allowBackup;
        _forceFlash = false;
        _forceFlashApprovedToken = null;
      });
    } catch (e) {
      if (mounted) showToast(context, '固件上传或校验失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _executeFlash() async {
    final remote = _uploadedFirmwareRemote;
    final val = _firmwareCheck;
    final uploadToken = _firmwareUploadToken;
    if (remote == null || val == null) return;
    final forceAllowed =
        _forceFlash &&
        _forceFlashApprovedToken == uploadToken &&
        !val.valid &&
        val.forceable;
    if (!val.valid && !forceAllowed) {
      showToast(context, '镜像校验未通过，若确信兼容请先打开“强制刷写”', level: ui.BannerLevel.warning);
      return;
    }
    final targetClient = widget.store.client;
    final targetGen = widget.store.sessionGen;
    final ok = await showConfirmDialog(
      context,
      title: '确认刷写新固件',
      message: '刷机期间请勿断电！完成后路由器可能需要 2–3 分钟重建系统并重启。',
      confirmLabel: '开始刷机',
      destructive: true,
    );
    if (!ok || !mounted || widget.store.sessionGen != targetGen) return;
    setState(() => _busy = true);
    try {
      await targetClient.flashFirmware(
        remotePath: remote,
        keepSettings: _keepSettings,
        force: forceAllowed,
      );
      if (mounted) {
        showToast(context, '已下发刷机指令，路由器正在升级重启', level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, '刷机失败：$e', level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top + ui.pageToolbarHeight + 8;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('备份与更新'),
      ),
      body: _loading
          ? const Center(child: ui.ActivityIndicator.page())
          : ui.FilledInputTheme(
              borderRadius: ui.AppRadius.all(14),
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, topPad + 6, 16, bottomPad + 28),
                children: [
                  _ConfigPageHeroCard(
                    glyph: AppIcons.backupCloud,
                    accentColor: const Color(0xFF0EA5E9),
                    title: '系统备份与固件刷写',
                    subtitle: (widget.store.snapshot?.board.model ?? '').isNotEmpty
                        ? '${widget.store.snapshot!.board.model} · ${widget.store.snapshot!.board.release}'
                        : '导出/恢复配置归档、恢复出厂或刷入 Sysupgrade 固件镜像',
                    statusLabel: _firmwareCheck == null
                        ? '就绪'
                        : (_firmwareCheck!.valid ? '镜像有效' : '待确认'),
                    statusTone: _firmwareCheck == null
                        ? StatusTone.info
                        : (_firmwareCheck!.valid
                              ? StatusTone.success
                              : StatusTone.warning),
                    stats: [
                      _ConfigHeroStat(
                        label: '保留清单',
                        value: '${_backupFiles.length} 项文件',
                        accent: cs.primary,
                      ),
                      _ConfigHeroStat(
                        label: '刷机保留配置',
                        value: _keepSettings ? '开启' : '关闭',
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '配置备份与出厂重置',
                    children: [
                      const SizedBox(height: 6),
                      BentoTwoColumn(
                        left: ui.FilledButton(
                          onPressed: _busy ? null : _downloadBackup,
                          child: const Text('下载备份'),
                        ),
                        right: ui.OutlinedButton(
                          onPressed: _busy ? null : _uploadAndRestoreBackup,
                          child: const Text('上传恢复'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ui.OutlinedButton(
                        onPressed: _busy ? null : _performReset,
                        child: Text(
                          '执行出厂重置 (Firstboot)',
                          style: TextStyle(color: cs.destructive),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '保留文件清单 (/etc/sysupgrade.conf)',
                    children: [
                      const SizedBox(height: 6),
                      ui.TextField(
                        controller: _keepConfCtrl,
                        minLines: 4,
                        maxLines: 8,
                        decoration: const ui.InputDecoration(
                          hintText: '/etc/config/\n/etc/dropbear/',
                        ),
                      ),
                      const SizedBox(height: 10),
                      BentoTwoColumn(
                        left: ui.OutlinedButton(
                          onPressed: _showBackupListDialog,
                          child: Text('查看列表 (${_backupFiles.length})'),
                        ),
                        right: ui.FilledButton(
                          onPressed: _busy ? null : _saveKeepConf,
                          child: const Text('保存清单'),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: '刷入新固件 (Sysupgrade)',
                    children: [
                      const SizedBox(height: 6),
                      ui.FilledButton(
                        onPressed: _busy ? null : _uploadAndValidateFirmware,
                        child: Text(_busy ? '处理中...' : '上传固件并校验'),
                      ),
                      if (_firmwareCheck != null) ...[
                        const SizedBox(height: 12),
                        StatusPill(
                          label: _firmwareCheck!.message,
                          color: _firmwareCheck!.valid
                              ? cs.success
                              : cs.warning,
                        ),
                        const SizedBox(height: 6),
                        if (_firmwareCheck!.sizeBytes > 0)
                          KeyValueRow(
                            label: '大小',
                            value: FormatUtils.formatBytes(
                              _firmwareCheck!.sizeBytes,
                            ),
                          ),
                        if (_firmwareCheck!.sha256.isNotEmpty)
                          KeyValueRow(
                            label: 'SHA-256',
                            value: _firmwareCheck!.sha256,
                            mono: true,
                          ),
                        const ui.Divider(height: 8),
                        Row(
                          children: [
                            const Expanded(child: Text('保留当前配置')),
                            ui.Switch(
                              value: _keepSettings,
                              onChanged: (v) =>
                                  setState(() => _keepSettings = v),
                            ),
                          ],
                        ),
                        if (!_firmwareCheck!.valid && _firmwareCheck!.forceable)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '强制刷写 (-F)',
                                  style: TextStyle(color: cs.destructive),
                                ),
                              ),
                              ui.Switch(
                                value: _forceFlash &&
                                    _forceFlashApprovedToken ==
                                        _firmwareUploadToken,
                                onChanged: (v) => setState(() {
                                  _forceFlash = v;
                                  _forceFlashApprovedToken =
                                      v ? _firmwareUploadToken : null;
                                }),
                              ),
                            ],
                          ),
                        const SizedBox(height: 8),
                        ui.FilledButton(
                          style: ui.ButtonStyle.from(
                            backgroundColor: cs.destructive,
                            foregroundColor: const Color(0xFFFFFFFF),
                          ),
                          onPressed: _busy ? null : _executeFlash,
                          child: const Text('确认刷写固件'),
                        ),
                      ],
                        const SizedBox(height: 8),
                      ],
                    ),
                  ],
                ),
              ),
    );
  }
}

// ==================== Properly Disposed Editor Dialogs ====================

class _RedirectEditorDialog extends StatefulWidget {
  const _RedirectEditorDialog({this.initial});

  final FirewallRedirect? initial;

  @override
  State<_RedirectEditorDialog> createState() => _RedirectEditorDialogState();
}

class _RedirectEditorDialogState extends State<_RedirectEditorDialog> {
  late final FirewallRedirect _base;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _srcDportCtrl;
  late final TextEditingController _destIpCtrl;
  late final TextEditingController _destPortCtrl;
  late String _proto;
  late String _src;
  late String _dest;
  late bool _reflection;

  @override
  void initState() {
    super.initState();
    _base = widget.initial ?? const FirewallRedirect(section: '');
    _nameCtrl = TextEditingController(text: _base.name);
    _srcDportCtrl = TextEditingController(text: _base.srcDport);
    _destIpCtrl = TextEditingController(text: _base.destIp);
    _destPortCtrl = TextEditingController(text: _base.destPort);
    _proto = _base.proto.isEmpty ? 'tcp udp' : _base.proto;
    _src = _base.src.isEmpty ? 'wan' : _base.src;
    _dest = _base.dest.isEmpty ? 'lan' : _base.dest;
    _reflection = _base.reflection;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _srcDportCtrl.dispose();
    _destIpCtrl.dispose();
    _destPortCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ui.AlertDialog(
      title: widget.initial == null ? '新增端口转发' : '编辑端口转发',
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(
            _base.copyWith(
              name: _nameCtrl.text,
              src: _src,
              dest: _dest,
              proto: _proto,
              srcDport: _srcDportCtrl.text,
              destIp: _destIpCtrl.text,
              destPort: _destPortCtrl.text,
              reflection: _reflection,
            ),
          ),
          child: const Text('保存'),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ui.TextField(
              controller: _nameCtrl,
              decoration: const ui.InputDecoration(hintText: '名称（如 Web）'),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final p in const ['tcp udp', 'tcp', 'udp'])
                  ui.Chip(
                    label: p.toUpperCase(),
                    selected: _proto == p,
                    onPressed: () => setState(() => _proto = p),
                  ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ui.TextField(
                    controller: _srcDportCtrl,
                    decoration: const ui.InputDecoration(hintText: '外部端口'),
                  ),
                ),
                Expanded(
                  child: ui.TextField(
                    controller: _destPortCtrl,
                    decoration: const ui.InputDecoration(hintText: '内部端口'),
                  ),
                ),
              ],
            ),
            ui.TextField(
              controller: _destIpCtrl,
              decoration: const ui.InputDecoration(hintText: '内部 IP 地址'),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('启用 NAT 回环'),
                ui.Switch(
                  value: _reflection,
                  onChanged: (v) => setState(() => _reflection = v),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TrafficRuleEditorDialog extends StatefulWidget {
  const _TrafficRuleEditorDialog({this.initial, required this.zones});

  final FirewallRule? initial;
  final List<String> zones;

  @override
  State<_TrafficRuleEditorDialog> createState() =>
      _TrafficRuleEditorDialogState();
}

class _TrafficRuleEditorDialogState extends State<_TrafficRuleEditorDialog> {
  late final FirewallRule _base;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _srcPortCtrl;
  late final TextEditingController _destPortCtrl;
  late String _src;
  late String _dest;
  late String _proto;
  late String _target;

  @override
  void initState() {
    super.initState();
    _base = widget.initial ?? const FirewallRule(section: '');
    _nameCtrl = TextEditingController(text: _base.name);
    _srcPortCtrl = TextEditingController(text: _base.srcPort);
    _destPortCtrl = TextEditingController(text: _base.destPort);
    _src = _base.src.isEmpty ? 'wan' : _base.src;
    _dest = _base.dest;
    _proto = _base.proto.isEmpty ? 'tcp udp' : _base.proto;
    _target = _base.target;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _srcPortCtrl.dispose();
    _destPortCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ui.AlertDialog(
      title: widget.initial == null ? '新增通信规则' : '编辑通信规则',
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(
            _base.copyWith(
              name: _nameCtrl.text,
              src: _src,
              dest: _dest,
              proto: _proto,
              srcPort: _srcPortCtrl.text,
              destPort: _destPortCtrl.text,
              target: _target,
            ),
          ),
          child: const Text('保存'),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ui.TextField(
              controller: _nameCtrl,
              decoration: const ui.InputDecoration(hintText: '规则名称'),
            ),
            const SheetFieldLabel('源区域'),
            Wrap(
              spacing: 6,
              children: [
                for (final z in widget.zones)
                  ui.Chip(
                    label: z.isEmpty ? '任意' : z,
                    selected: _src == z,
                    onPressed: () => setState(() => _src = z),
                  ),
              ],
            ),
            const SheetFieldLabel('目标区域（留空=设备本机）'),
            Wrap(
              spacing: 6,
              children: [
                for (final z in widget.zones)
                  ui.Chip(
                    label: z.isEmpty ? '路由器本机' : z,
                    selected: _dest == z,
                    onPressed: () => setState(() => _dest = z),
                  ),
              ],
            ),
            const SheetFieldLabel('协议与端口'),
            Wrap(
              spacing: 6,
              children: [
                for (final p in const ['tcp udp', 'tcp', 'udp', 'icmp', 'all'])
                  ui.Chip(
                    label: p.toUpperCase(),
                    selected: _proto == p,
                    onPressed: () => setState(() => _proto = p),
                  ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: ui.TextField(
                    controller: _srcPortCtrl,
                    decoration: const ui.InputDecoration(hintText: '源端口'),
                  ),
                ),
                Expanded(
                  child: ui.TextField(
                    controller: _destPortCtrl,
                    decoration: const ui.InputDecoration(hintText: '目标端口'),
                  ),
                ),
              ],
            ),
            const SheetFieldLabel('动作'),
            Wrap(
              spacing: 6,
              children: [
                for (final act in const ['ACCEPT', 'REJECT', 'DROP'])
                  ui.Chip(
                    label: act,
                    selected: _target == act,
                    onPressed: () => setState(() => _target = act),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NatRuleEditorDialog extends StatefulWidget {
  const _NatRuleEditorDialog({this.initial});

  final FirewallNatRule? initial;

  @override
  State<_NatRuleEditorDialog> createState() => _NatRuleEditorDialogState();
}

class _NatRuleEditorDialogState extends State<_NatRuleEditorDialog> {
  late final FirewallNatRule _base;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _srcIpCtrl;
  late final TextEditingController _destIpCtrl;
  late final TextEditingController _snatIpCtrl;
  late final TextEditingController _snatPortCtrl;
  late String _src;
  late String _target;

  @override
  void initState() {
    super.initState();
    _base = widget.initial ?? const FirewallNatRule(section: '');
    _nameCtrl = TextEditingController(text: _base.name);
    _srcIpCtrl = TextEditingController(text: _base.srcIp);
    _destIpCtrl = TextEditingController(text: _base.destIp);
    _snatIpCtrl = TextEditingController(text: _base.snatIp);
    _snatPortCtrl = TextEditingController(text: _base.snatPort);
    _src = _base.src.isEmpty ? 'wan' : _base.src;
    _target = _base.target;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _srcIpCtrl.dispose();
    _destIpCtrl.dispose();
    _snatIpCtrl.dispose();
    _snatPortCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ui.AlertDialog(
      title: widget.initial == null ? '新增 NAT 规则' : '编辑 NAT 规则',
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(
            _base.copyWith(
              name: _nameCtrl.text,
              src: _src,
              srcIp: _srcIpCtrl.text,
              destIp: _destIpCtrl.text,
              target: _target,
              snatIp: _snatIpCtrl.text,
              snatPort: _snatPortCtrl.text,
            ),
          ),
          child: const Text('保存'),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            ui.TextField(
              controller: _nameCtrl,
              decoration: const ui.InputDecoration(hintText: 'NAT 规则名称'),
            ),
            ui.TextField(
              controller: _srcIpCtrl,
              decoration: const ui.InputDecoration(hintText: '源地址 CIDR（可选）'),
            ),
            ui.TextField(
              controller: _destIpCtrl,
              decoration: const ui.InputDecoration(hintText: '目标地址 CIDR（可选）'),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final act in const ['MASQUERADE', 'SNAT', 'ACCEPT'])
                  ui.Chip(
                    label: act,
                    selected: _target == act,
                    onPressed: () => setState(() => _target = act),
                  ),
              ],
            ),
            if (_target == 'SNAT')
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    flex: 2,
                    child: ui.TextField(
                      controller: _snatIpCtrl,
                      decoration: const ui.InputDecoration(hintText: '重写 IP'),
                    ),
                  ),
                  Expanded(
                    child: ui.TextField(
                      controller: _snatPortCtrl,
                      decoration: const ui.InputDecoration(hintText: '端口'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _AutorebootEditorDialog extends StatefulWidget {
  const _AutorebootEditorDialog({
    this.initial,
    this.schema = AutorebootSchema.schedule,
  });

  final AutorebootRule? initial;
  final AutorebootSchema schema;

  @override
  State<_AutorebootEditorDialog> createState() =>
      _AutorebootEditorDialogState();
}

class _AutorebootEditorDialogState extends State<_AutorebootEditorDialog> {
  static const _weeks = [
    ('*', '每天'),
    ('1', '周一'),
    ('2', '周二'),
    ('3', '周三'),
    ('4', '周四'),
    ('5', '周五'),
    ('6', '周六'),
    ('0', '周日'),
  ];

  late AutorebootRule _rule;
  late final TextEditingController _hourCtrl;
  late final TextEditingController _minCtrl;

  @override
  void initState() {
    super.initState();
    _rule =
        widget.initial ??
        AutorebootRule(
          section: '',
          sectionType: widget.schema.sectionType,
        );
    _hourCtrl = TextEditingController(text: '${_rule.hour}');
    _minCtrl = TextEditingController(text: '${_rule.minute}');
  }

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final presetWeeks = {for (final (w, _) in _weeks) w};
    final hasCustomWeek = !presetWeeks.contains(_rule.week);

    return ui.AlertDialog(
      title: widget.initial == null ? '添加定时重启' : '编辑定时重启',
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ui.TextButton(
          onPressed: () {
            final h = (int.tryParse(_hourCtrl.text.trim()) ?? 4).clamp(0, 23);
            final m = (int.tryParse(_minCtrl.text.trim()) ?? 0).clamp(0, 59);
            Navigator.of(context).pop(_rule.copyWith(hour: h, minute: m));
          },
          child: const Text('保存'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('启用该任务'),
              ui.Switch(
                value: _rule.enabled,
                onChanged: (v) =>
                    setState(() => _rule = _rule.copyWith(enabled: v)),
              ),
            ],
          ),
          const SheetFieldLabel('星期'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (w, label) in _weeks)
                ui.Chip(
                  label: label,
                  selected: _rule.week == w,
                  onPressed: () =>
                      setState(() => _rule = _rule.copyWith(week: w)),
                ),
              if (hasCustomWeek)
                ui.Chip(
                  label: _rule.weekLabel,
                  selected: true,
                  onPressed: () {},
                ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    const SheetFieldLabel('小时 (0-23)'),
                    ui.TextField(
                      controller: _hourCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const ui.InputDecoration(hintText: '0-23'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    const SheetFieldLabel('分钟 (0-59)'),
                    ui.TextField(
                      controller: _minCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const ui.InputDecoration(hintText: '0-59'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DropbearEditorDialog extends StatefulWidget {
  const _DropbearEditorDialog({
    this.initial,
    required this.availableInterfaces,
  });

  final DropbearInstance? initial;
  final List<String> availableInterfaces;

  @override
  State<_DropbearEditorDialog> createState() => _DropbearEditorDialogState();
}

class _DropbearEditorDialogState extends State<_DropbearEditorDialog> {
  late DropbearInstance _inst;
  late final TextEditingController _portCtrl;

  @override
  void initState() {
    super.initState();
    _inst = widget.initial ?? const DropbearInstance(section: '');
    _portCtrl = TextEditingController(text: '${_inst.port}');
  }

  @override
  void dispose() {
    _portCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ui.AlertDialog(
      title: widget.initial == null ? '新增 SSH 实例' : '编辑 Dropbear',
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ui.TextButton(
          onPressed: () {
            final port = (int.tryParse(_portCtrl.text.trim()) ?? 22).clamp(
              1,
              65535,
            );
            Navigator.of(context).pop(_inst.copyWith(port: port));
          },
          child: const Text('保存'),
        ),
      ],
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('启用 SSH 服务'),
                ui.Switch(
                  value: _inst.enabled,
                  onChanged: (v) =>
                      setState(() => _inst = _inst.copyWith(enabled: v)),
                ),
              ],
            ),
            const SheetFieldLabel('监听接口'),
            Wrap(
              spacing: 6,
              children: [
                for (final iface in widget.availableInterfaces)
                  ui.Chip(
                    label: iface.isEmpty ? '未指定（全部）' : iface,
                    selected: _inst.interfaceName == iface,
                    onPressed: () => setState(
                      () => _inst = _inst.copyWith(interfaceName: iface),
                    ),
                  ),
              ],
            ),
            const SheetFieldLabel('端口'),
            ui.TextField(
              controller: _portCtrl,
              keyboardType: TextInputType.number,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('密码验证'),
                ui.Switch(
                  value: _inst.passwordAuth,
                  onChanged: (v) =>
                      setState(() => _inst = _inst.copyWith(passwordAuth: v)),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('允许 root 密码登录'),
                ui.Switch(
                  value: _inst.rootPasswordAuth,
                  onChanged: (v) => setState(
                    () => _inst = _inst.copyWith(rootPasswordAuth: v),
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('网关端口转发'),
                ui.Switch(
                  value: _inst.gatewayPorts,
                  onChanged: (v) => setState(
                    () => _inst = _inst.copyWith(gatewayPorts: v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
