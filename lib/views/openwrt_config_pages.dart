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
import 'package:maofan_router/ui/language.dart';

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
      if (mounted) {
        showToast(context, successMsg, level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, tr("操作失败：{0}", [e]), level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSection(String section, String title) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("删除规则"),
      message: tr("确定删除「{0}」并重载防火墙？", [title]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _runMutation(
      () => widget.store.client.deleteFirewallSection(section),
      tr("已删除并重载防火墙"),
    );
  }

  Future<void> _editZone(FirewallZone zone) async {
    var draft = zone;
    final ok = await ui.showFloatingDialog<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setLocal) => ui.AlertDialog(
          title: tr("区域设置 · {0}", [zone.name]),
          actions: [
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr("取消")),
            ),
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr("保存")),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              _PolicyPickerRow(
                label: tr("入站数据"),
                value: draft.input,
                onChanged: (v) =>
                    setLocal(() => draft = draft.copyWith(input: v)),
              ),
              _PolicyPickerRow(
                label: tr("出站数据"),
                value: draft.output,
                onChanged: (v) =>
                    setLocal(() => draft = draft.copyWith(output: v)),
              ),
              _PolicyPickerRow(
                label: tr("转发策略"),
                value: draft.forward,
                onChanged: (v) =>
                    setLocal(() => draft = draft.copyWith(forward: v)),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: Text(tr("IP 动态伪装 (MASQ)"))),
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
                  Text(tr("MSS 钳制")),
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
        tr("区域规则已更新"),
      );
    }
  }

  Future<void> _addForwarding() async {
    final zones = _fw.zones.map((z) => z.name).toList();
    if (zones.length < 2) {
      showToast(context, tr("至少需要两个防火墙区域"), level: ui.BannerLevel.warning);
      return;
    }
    var src = zones.first;
    var dest = zones[1];
    final ok = await ui.showFloatingDialog<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setLocal) => ui.AlertDialog(
          title: tr("添加区域转发"),
          actions: [
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr("取消")),
            ),
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr("添加")),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              SheetFieldLabel(tr("源区域")),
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
              SheetFieldLabel(tr("目标区域")),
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
        tr("已添加区域转发 {0} → {1}", [src, dest]),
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
        tr("端口转发规则已保存"),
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
        tr("通信规则已保存"),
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
        tr("NAT 规则已保存"),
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
        title: Text(tr("防火墙")),
        pillActions: [
          if (_tab == 1)
            ui.IconButton(
              tooltip: tr("新增端口转发"),
              onPressed: _busy ? null : () => _editRedirect(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            )
          else if (_tab == 2)
            ui.IconButton(
              tooltip: tr("新增通信规则"),
              onPressed: _busy ? null : () => _editTrafficRule(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            )
          else if (_tab == 3)
            ui.IconButton(
              tooltip: tr("新增 NAT 规则"),
              onPressed: _busy ? null : () => _editNatRule(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            ),
          ui.IconButton(
            tooltip: tr("刷新"),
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
                  tr("读取防火墙配置失败：{0}", [_error]),
                  style: TextStyle(color: cs.destructive),
                ),
              ),
            )
          : Padding(
              padding: EdgeInsets.only(top: topPad + 6),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ui.SegmentedControl<int>(
                      value: _tab,
                      segments: [
                        (0, tr("常规")),
                        (1, tr("端口转发")),
                        (2, tr("通信规则")),
                        (3, 'NAT'),
                      ],
                      onChanged: (v) {
                        dismissKeyboardFocus();
                        setState(() => _tab = v);
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: _busy,
                      child: ListView(
                        key: PageStorageKey('firewall-$_tab'),
                        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad + 28),
                        children: [
                          if (_tab == 0)
                            _buildGeneralAndZones(cs)
                          else
                            _buildRuleList(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildGeneralAndZones(ui.ColorScheme cs) {
    final defaults = _draftDefaults;
    final offload = !defaults.flowOffloading
        ? 0
        : defaults.flowOffloadingHw
        ? 2
        : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        SheetSectionCard(
          title: tr("防护与加速"),
          children: [
            SettingsToggleRow(
              label: tr("SYN Flood 防护"),
              value: defaults.synFlood,
              onChanged: (v) => setState(
                () => _draftDefaults = defaults.copyWith(synFlood: v),
              ),
            ),
            const ui.Divider(height: 1),
            SettingsToggleRow(
              label: tr("丢弃无效数据包"),
              value: defaults.dropInvalid,
              onChanged: (v) => setState(
                () => _draftDefaults = defaults.copyWith(dropInvalid: v),
              ),
            ),
            const ui.Divider(height: 1),
            _FirewallChoice<int>(
              label: tr("流量分载"),
              value: offload,
              segments: [(0, tr("关闭")), (1, tr("软件")), (2, tr("硬件"))],
              onChanged: (v) => setState(
                () => _draftDefaults = defaults.copyWith(
                  flowOffloading: v != 0,
                  flowOffloadingHw: v == 2,
                ),
              ),
            ),
          ],
        ),
        SheetSectionCard(
          title: tr("默认策略"),
          children: [
            _PolicyPickerRow(
              label: tr("入站"),
              value: defaults.input,
              onChanged: (v) =>
                  setState(() => _draftDefaults = defaults.copyWith(input: v)),
            ),
            const ui.Divider(height: 1),
            _PolicyPickerRow(
              label: tr("出站"),
              value: defaults.output,
              onChanged: (v) =>
                  setState(() => _draftDefaults = defaults.copyWith(output: v)),
            ),
            const ui.Divider(height: 1),
            _PolicyPickerRow(
              label: tr("转发"),
              value: defaults.forward,
              onChanged: (v) => setState(
                () => _draftDefaults = defaults.copyWith(forward: v),
              ),
            ),
          ],
        ),
        ui.FilledButton(
          onPressed: _busy
              ? null
              : () => _runMutation(
                  () =>
                      widget.store.client.saveFirewallDefaults(_draftDefaults),
                  tr("基本设置已保存并重载防火墙"),
                ),
          child: Text(_busy ? tr("保存中…") : tr("保存并应用")),
        ),
        SheetSectionCard(
          title: tr("防火墙区域 · {0}", [_fw.zones.length]),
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
                              tr("入站 {0} · 出站 {1} · 转发 {2}", [_policyLabel(_fw.zones[i].input), _policyLabel(_fw.zones[i].output), _policyLabel(_fw.zones[i].forward)]),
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
          title: tr("区域间转发 · {0}", [_fw.forwardings.length]),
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
                    tooltip: tr("删除"),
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
              child: Text(tr("添加区域间转发")),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ],
    );
  }

  Widget _buildRuleList() {
    final (title, total, enabled) = switch (_tab) {
      1 => (
        tr("端口转发"),
        _fw.redirects.length,
        _fw.redirects.where((r) => r.enabled).length,
      ),
      2 => (tr("通信规则"), _fw.rules.length, _fw.rules.where((r) => r.enabled).length),
      _ => (tr("NAT 规则"), _fw.nats.length, _fw.nats.where((r) => r.enabled).length),
    };
    if (total == 0) {
      return DashboardCard(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
        child: Column(
          spacing: 12,
          children: [
            ui.GlyphIcon(
              AppIcons.firewall,
              size: 32,
              color: context.colorScheme.onSurfaceVariant,
            ),
            Text(tr("暂无{0}", [title]), style: ui.AppTextStyle.headline.of(context)),
            ui.TonalButton(
              label: tr("新增{0}", [title]),
              onPressed: switch (_tab) {
                1 => () => _editRedirect(),
                2 => () => _editTrafficRule(),
                _ => () => _editNatRule(),
              },
            ),
          ],
        ),
      );
    }
    return SheetSectionCard(
      title: tr("{0} · 已启用 {1} / {2}", [title, enabled, total]),
      padding: const EdgeInsets.fromLTRB(16, 2, 4, 2),
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const ui.Divider(height: 1),
          _ruleAt(i),
        ],
      ],
    );
  }

  Widget _ruleAt(int index) {
    if (_tab == 1) {
      final r = _fw.redirects[index];
      final port = r.destPort.isEmpty ? r.srcDport : r.destPort;
      return _ruleRow(
        section: r.section,
        name: r.name,
        description:
            '${r.proto.toUpperCase()} · ${r.src}:${r.srcDport} → ${r.destIp}:$port',
        enabled: r.enabled,
        edit: () => _editRedirect(r),
        save: (v) =>
            widget.store.client.saveFirewallRedirect(r.copyWith(enabled: v)),
      );
    }
    if (_tab == 2) {
      final r = _fw.rules[index];
      final source = r.src.isEmpty ? '*' : r.src;
      final destination = r.dest.isEmpty ? tr("本机") : r.dest;
      return _ruleRow(
        section: r.section,
        name: r.name,
        description:
            '${_policyLabel(r.target)} · $source → $destination · ${r.proto.toUpperCase()} ${r.destPort}'
                .trim(),
        enabled: r.enabled,
        edit: () => _editTrafficRule(r),
        save: (v) =>
            widget.store.client.saveFirewallRule(r.copyWith(enabled: v)),
      );
    }
    final n = _fw.nats[index];
    return _ruleRow(
      section: n.section,
      name: n.name,
      description:
          '${n.src} · ${n.proto.toUpperCase()} · ${n.target} ${n.snatIp}'
              .trim(),
      enabled: n.enabled,
      edit: () => _editNatRule(n),
      save: (v) =>
          widget.store.client.saveFirewallNatRule(n.copyWith(enabled: v)),
    );
  }

  Widget _ruleRow({
    required String section,
    required String name,
    required String description,
    required bool enabled,
    required VoidCallback edit,
    required Future<void> Function(bool) save,
  }) {
    final cs = context.colorScheme;
    final title = name.isEmpty ? section : name;
    return Row(
      children: [
        Expanded(
          child: ui.PressRegion(
            onTap: edit,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 14, 10, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text(
                    title,
                    style: ui.AppTextStyle.subheadline.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                  Text(
                    description,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .toTabular
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
        ui.Switch(
          value: enabled,
          onChanged: _busy
              ? null
              : (v) => _runMutation(() => save(v), v ? tr("已启用规则") : tr("已停用规则")),
        ),
        ui.PopupAnchor(
          targetBuilder: (open) => ui.IconButton(
            tooltip: tr("规则操作"),
            onPressed: _busy ? null : open,
            icon: ui.GlyphIcon(
              ui.Glyphs.more,
              size: 18,
              color: cs.onSurfaceVariant,
            ),
          ),
          popupBuilder: (_) => ui.PopupMenu(
            items: [
              ui.PopupMenuItem(
                label: tr("编辑"),
                glyph: AppIcons.edit,
                onPressed: edit,
              ),
              ui.PopupMenuItem(
                label: tr("删除"),
                glyph: AppIcons.trash,
                danger: true,
                onPressed: () => _deleteSection(section, title),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

const _policies = [('ACCEPT', '接受'), ('REJECT', '拒绝'), ('DROP', '丢弃')];

String _policyLabel(String policy) {
  for (final (key, label) in _policies) {
    if (key == policy) return label;
  }
  return policy;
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
  Widget build(BuildContext context) => _FirewallChoice<String>(
    label: label,
    value: value,
    segments: _policies,
    onChanged: onChanged,
  );
}

class _FirewallChoice<T> extends StatelessWidget {
  const _FirewallChoice({
    required this.label,
    required this.value,
    required this.segments,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T, String)> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final caption = Text(label, style: ui.AppTextStyle.subheadline.of(context));
    final picker = ui.SegmentedControl<T>(
      value: value,
      segments: segments,
      onChanged: onChanged,
    );
    final stacked =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(340);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [caption, picker],
            )
          : Row(
              children: [
                SizedBox(width: 80, child: caption),
                Expanded(child: picker),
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
        showToast(context, tr("读取定时任务失败：{0}", [e]), level: ui.BannerLevel.error);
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
          showToast(context, tr("定时重启计划已保存并生效"), level: ui.BannerLevel.success);
        }
      } catch (e) {
        if (mounted) {
          showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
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
          enabled ? tr("已启用定时重启计划") : tr("已暂停定时重启计划"),
          level: ui.BannerLevel.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("切换状态失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAutorebootRule(AutorebootRule rule) async {
    final confirmed = await ui.showFloatingDialog<bool>(
      context: context,
      child: ui.AlertDialog(
        title: tr("删除定时重启计划"),
        destructive: true,
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr("取消")),
          ),
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr("删除")),
          ),
        ],
        child: Text(tr("确定删除「{0} {1}」吗？", [rule.weekLabel, rule.timeText])),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.client.deleteAutorebootRule(rule.section);
      await _load();
      if (mounted) {
        showToast(context, tr("定时重启计划已删除"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("删除失败：{0}", [e]), level: ui.BannerLevel.error);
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
        showToast(context, tr("计划任务已保存并重载 Cron"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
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
        title: Text(tr("定时重启")),
        pillActions: [
          if (_state.hasAutoreboot)
            ui.IconButton(
              tooltip: tr("新增重启计划"),
              onPressed: _busy ? null : () => _editAutorebootRule(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            ),
          ui.IconButton(
            tooltip: tr("刷新"),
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
                  title: tr("定时重启与计划任务"),
                  subtitle: _state.cronRunning
                      ? tr("系统 Cron 守护进程运行正常，将按计划自动执行任务")
                      : tr("系统 Cron 服务当前未运行，保存计划时将自动重载"),
                  statusLabel: _state.cronRunning ? tr("Cron 运行中") : tr("Cron 未运行"),
                  statusTone: _state.cronRunning
                      ? StatusTone.success
                      : StatusTone.warning,
                  stats: [
                    _ConfigHeroStat(
                      label: tr("重启计划"),
                      value:
                          tr("{0}/{1} 启用", [_state.rules.where((r) => r.enabled).length, _state.rules.length]),
                      accent: cs.primary,
                    ),
                    _ConfigHeroStat(
                      label: tr("Crontab 任务"),
                      value:
                          tr("{0} 条", [_state.crontabText.split('\n').where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#')).length]),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_state.hasAutoreboot) ...[
                  SheetSectionCard(
                    title: tr("定时重启计划 (Autoreboot)"),
                    children: [
                      if (_state.rules.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: ui.OutlinedButton(
                            onPressed: _busy ? null : () => _editAutorebootRule(),
                            child: Text(tr("+ 添加定时重启计划")),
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
                                                ? tr("自动执行重启")
                                                : tr("已暂停"),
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
                                tooltip: tr("删除"),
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
                      tr("计划任务 (Crontab · {0})", [_state.cronRunning ? tr("运行中") : tr("未运行")]),
                  children: [
                    const SizedBox(height: 6),
                    ui.TextField(
                      controller: _cronCtrl,
                      minLines: 6,
                      maxLines: 12,
                      decoration: ui.InputDecoration(
                        hintText: tr("# 例如每天凌晨 4 点重启\n0 4 * * * sleep 5 && touch /etc/banner && reboot"),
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
                            child: Text(tr("插入凌晨4点重启")),
                          ),
                        ),
                        Expanded(
                          child: ui.FilledButton(
                            onPressed: _busy ? null : _saveCron,
                            child: Text(_busy ? tr("保存中...") : tr("保存并重载")),
                          ),
                        ),
                      ],
                    ),
                    if (_state.hasAutoreboot) ...[
                      const SizedBox(height: 8),
                      Text(
                        tr("提示：带 #autoreboot_ 标记的条目由上方定时重启计划自动同步管理。"),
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
        showToast(context, tr("读取系统设置失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _syncClock() async {
    try {
      await widget.store.client.syncRouterClock();
      await _load();
      if (mounted) showToast(context, tr("已同步本机时间"), level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, tr("同步失败：{0}", [e]), level: ui.BannerLevel.error);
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
            title: tr("选择时区"),
            hasFields: true,
            actions: [
              ui.TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr("关闭")),
              ),
            ],
            child: SizedBox(
              height: 340,
              child: Column(
                spacing: 8,
                children: [
                  ui.SearchField(
                    hintText: tr("搜索时区（如 Asia/Shanghai）"),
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
        showToast(context, tr("系统设置已保存并应用"), level: ui.BannerLevel.success);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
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
        title: Text(tr("系统")),
        accentAction: GlassCircleButton(
          tooltip: tr("保存并应用"),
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
                    title: _data.hostname.isEmpty ? tr("OpenWrt 系统") : _data.hostname,
                    subtitle: tr("当前时区 {0} · 本地时钟 {1}", [_data.zonename, timeStr]),
                    statusLabel: _data.ntpEnabled ? tr("NTP 已同步") : tr("手动校时"),
                    statusTone: _data.ntpEnabled
                        ? StatusTone.success
                        : StatusTone.muted,
                    trailing: ui.TonalButton(
                      label: tr("校时"),
                      glyph: AppIcons.timer,
                      size: ui.TonalButtonSize.compact,
                      onPressed: _syncClock,
                    ),
                    stats: [
                      _ConfigHeroStat(
                        label: tr("日志缓冲"),
                        value: '${_data.logSizeKiB} KiB',
                      ),
                      _ConfigHeroStat(
                        label: tr("NTP 源"),
                        value: tr("{0} 个", [_data.ntpServers.length]),
                        accent: cs.primary,
                      ),
                      _ConfigHeroStat(
                        label: tr("指示灯"),
                        value: tr("{0} 组", [_data.leds.length]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: tr("常规属性"),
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
                                    tr("本地时间"),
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
                              label: tr("与手机同步"),
                              color: cs.primaryContainer,
                              foregroundColor: cs.onPrimaryContainer,
                              onPressed: _syncClock,
                            ),
                          ],
                        ),
                      ),
                      const ui.Divider(height: 8),
                      SheetFieldLabel(tr("主机名")),
                      ui.TextField(controller: _hostCtrl),
                      const SizedBox(height: 10),
                      SheetFieldLabel(tr("描述")),
                      ui.TextField(controller: _descCtrl),
                      const SizedBox(height: 10),
                      SheetFieldLabel(tr("备注")),
                      ui.TextField(controller: _notesCtrl, minLines: 2, maxLines: 4),
                      const SizedBox(height: 10),
                      ui.PressRegion(
                        onTap: _pickTimezone,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(child: Text(tr("时区"))),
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
                    title: tr("日志设置"),
                    children: [
                      SheetFieldLabel(tr("系统日志缓冲区大小 (KiB)")),
                      ui.TextField(
                        controller: _logSizeCtrl,
                        keyboardType: TextInputType.number,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: Text(tr("外发远程日志"))),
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
                                decoration: ui.InputDecoration(
                                  hintText: tr("远程日志服务器 IP"),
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
                    title: tr("时间同步 (NTP)"),
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(tr("启用 NTP 客户端"))),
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
                          Expanded(child: Text(tr("作为 NTP 服务器提供同步"))),
                          ui.Switch(
                            value: _data.ntpServe,
                            onChanged: (v) => setState(
                              () => _data = _data.copyWith(ntpServe: v),
                            ),
                          ),
                        ],
                      ),
                      SheetFieldLabel(tr("NTP 服务器列表（每行一个）")),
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
                      title: tr("指示灯状态 ({0})", [_data.leds.length]),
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
                      child: Text(_saving ? tr("保存中...") : tr("保存并应用")),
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
        showToast(context, tr("读取管理权配置失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _changePassword() async {
    dismissKeyboardFocus();
    final p1 = _pw1Ctrl.text;
    final p2 = _pw2Ctrl.text;
    if (p1.isEmpty) {
      showToast(context, tr("请输入新密码"), level: ui.BannerLevel.warning);
      return;
    }
    if (p1 != p2) {
      showToast(context, tr("两次输入的密码不一致"), level: ui.BannerLevel.error);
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
      showToast(context, tr("管理员密码已修改并同步至本地配置"), level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, tr("修改失败：{0}", [e]), level: ui.BannerLevel.error);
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
          showToast(context, tr("SSH 实例已保存并重启"), level: ui.BannerLevel.success);
        }
      } catch (e) {
        if (mounted) showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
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
      showToast(context, tr("已追加公钥 {0}", [picked.name]), level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, tr("读取公钥失败：{0}", [e]), level: ui.BannerLevel.error);
    }
  }

  Future<void> _saveKeys() async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    try {
      await widget.store.client.saveAuthorizedKeys(_keysCtrl.text);
      await _load();
      if (mounted) {
        showToast(context, tr("SSH 公钥列表已保存"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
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
        title: Text(tr("管理权")),
        pillActions: [
          ui.IconButton(
            tooltip: tr("新增 SSH 实例"),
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
                    title: tr("管理权与 SSH 访问"),
                    subtitle: tr("管理路由器 Root 密码、Dropbear SSH 端口与免密登录公钥"),
                    statusLabel:
                        _admin.dropbearInstances.any((d) => d.enabled)
                        ? tr("SSH 已开启")
                        : tr("SSH 已停用"),
                    statusTone:
                        _admin.dropbearInstances.any((d) => d.enabled)
                        ? StatusTone.success
                        : StatusTone.muted,
                    stats: [
                      _ConfigHeroStat(
                        label: tr("SSH 实例"),
                        value:
                            '${_admin.dropbearInstances.where((d) => d.enabled).length}/${_admin.dropbearInstances.length}',
                        accent: cs.primary,
                      ),
                      _ConfigHeroStat(
                        label: tr("授权公钥"),
                        value:
                            tr("{0} 条", [_admin.authorizedKeysText.split('\n').where((l) => l.trim().isNotEmpty && !l.trim().startsWith('#')).length]),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: tr("路由器密码 ({0})", [widget.store.username]),
                    children: [
                      SheetFieldLabel(tr("新密码")),
                      ui.SecretTextFormField(
                        controller: _pw1Ctrl,
                        decoration: ui.InputDecoration(hintText: tr("输入新管理员密码")),
                      ),
                      const SizedBox(height: 10),
                      SheetFieldLabel(tr("确认新密码")),
                      ui.SecretTextFormField(
                        controller: _pw2Ctrl,
                        decoration: ui.InputDecoration(hintText: tr("再次输入确认")),
                      ),
                      const SizedBox(height: 12),
                      ui.FilledButton(
                        onPressed: _busy ? null : _changePassword,
                        child: Text(tr("更改密码")),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: tr("SSH 访问 (Dropbear · {0})", [_admin.dropbearInstances.length]),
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
                                                  ? tr("全部接口 :{0}", [d.port])
                                                  : '${d.interfaceName} :${d.port}',
                                              style: ui.AppTextStyle.headline.of(
                                                context,
                                              ),
                                            ),
                                            StatusPill(
                                              label: d.enabled ? tr("已启用") : tr("已停用"),
                                              tone: d.enabled
                                                  ? StatusTone.success
                                                  : StatusTone.muted,
                                              compact: true,
                                            ),
                                          ],
                                        ),
                                        Text(
                                          tr("密码登录:{0} · Root密码:{1}", [d.passwordAuth ? tr("开") : tr("关"), d.rootPasswordAuth ? tr("开") : tr("关")]),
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
                                  tooltip: tr("删除实例"),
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
                    title: tr("SSH 公钥 (/etc/dropbear/authorized_keys)"),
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
                              child: Text(tr("导入 .pub 公钥")),
                            ),
                          ),
                          Expanded(
                            child: ui.FilledButton(
                              onPressed: _busy ? null : _saveKeys,
                              child: Text(tr("保存公钥")),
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
        showToast(context, tr("读取备份信息失败：{0}", [e]), level: ui.BannerLevel.error);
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
              ? tr("已保存配置备份 {0} ({1})", [name, FormatUtils.formatBytes(bytes.length)])
              : tr("已取消保存"),
          level: saved ? ui.BannerLevel.success : ui.BannerLevel.info,
        );
      }
    } catch (e) {
      if (mounted) showToast(context, tr("生成备份失败：{0}", [e]), level: ui.BannerLevel.error);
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
        title: tr("确认恢复配置备份"),
        message: tr("备份归档包含 {0} 个文件，恢复后路由器将自动重启。确定继续？", [entries.length]),
        confirmLabel: tr("恢复并重启"),
        destructive: true,
      );
      if (!confirmed || !mounted) return;
      setState(() => _busy = true);
      await widget.store.client.restoreBackupArchive(remotePath);
      if (mounted) {
        showToast(context, tr("配置已恢复，路由器正在重启"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, tr("恢复备份失败：{0}", [e]), level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _performReset() async {
    final confirmed = await showConfirmDialog(
      context,
      title: tr("恢复出厂设置"),
      message: tr("将清空 Overlay 中的全部个人配置与已安装软件并立即重启路由器，此操作不可撤销！"),
      confirmLabel: tr("确认重置"),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.client.performFirstbootReset();
      if (mounted) {
        showToast(context, tr("已执行恢复出厂并重启路由器"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, tr("重置失败：{0}", [e]), level: ui.BannerLevel.error);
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
      if (mounted) showToast(context, tr("保留文件配置已保存"), level: ui.BannerLevel.success);
    } catch (e) {
      if (mounted) showToast(context, tr("保存失败：{0}", [e]), level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showBackupListDialog() {
    ui.showFloatingDialog<void>(
      context: context,
      child: ui.AlertDialog(
        title: tr("将被保留的配置文件 ({0})", [_backupFiles.length]),
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr("关闭")),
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
      if (mounted) showToast(context, tr("固件上传或校验失败：{0}", [e]), level: ui.BannerLevel.error);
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
      showToast(context, tr("镜像校验未通过，若确信兼容请先打开“强制刷写”"), level: ui.BannerLevel.warning);
      return;
    }
    final targetClient = widget.store.client;
    final targetGen = widget.store.sessionGen;
    final ok = await showConfirmDialog(
      context,
      title: tr("确认刷写新固件"),
      message: tr("刷机期间请勿断电！完成后路由器可能需要 2–3 分钟重建系统并重启。"),
      confirmLabel: tr("开始刷机"),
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
        showToast(context, tr("已下发刷机指令，路由器正在升级重启"), level: ui.BannerLevel.success);
      }
    } catch (e) {
      if (mounted) showToast(context, tr("刷机失败：{0}", [e]), level: ui.BannerLevel.error);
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
        title: Text(tr("备份与更新")),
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
                    title: tr("系统备份与固件刷写"),
                    subtitle: (widget.store.snapshot?.board.model ?? '').isNotEmpty
                        ? '${widget.store.snapshot!.board.model} · ${widget.store.snapshot!.board.release}'
                        : tr("导出/恢复配置归档、恢复出厂或刷入 Sysupgrade 固件镜像"),
                    statusLabel: _firmwareCheck == null
                        ? tr("就绪")
                        : (_firmwareCheck!.valid ? tr("镜像有效") : tr("待确认")),
                    statusTone: _firmwareCheck == null
                        ? StatusTone.info
                        : (_firmwareCheck!.valid
                              ? StatusTone.success
                              : StatusTone.warning),
                    stats: [
                      _ConfigHeroStat(
                        label: tr("保留清单"),
                        value: tr("{0} 项文件", [_backupFiles.length]),
                        accent: cs.primary,
                      ),
                      _ConfigHeroStat(
                        label: tr("刷机保留配置"),
                        value: _keepSettings ? tr("开启") : tr("关闭"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: tr("配置备份与出厂重置"),
                    children: [
                      const SizedBox(height: 6),
                      BentoTwoColumn(
                        left: ui.FilledButton(
                          onPressed: _busy ? null : _downloadBackup,
                          child: Text(tr("下载备份")),
                        ),
                        right: ui.OutlinedButton(
                          onPressed: _busy ? null : _uploadAndRestoreBackup,
                          child: Text(tr("上传恢复")),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ui.OutlinedButton(
                        onPressed: _busy ? null : _performReset,
                        child: Text(
                          tr("执行出厂重置 (Firstboot)"),
                          style: TextStyle(color: cs.destructive),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: tr("保留文件清单 (/etc/sysupgrade.conf)"),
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
                          child: Text(tr("查看列表 ({0})", [_backupFiles.length])),
                        ),
                        right: ui.FilledButton(
                          onPressed: _busy ? null : _saveKeepConf,
                          child: Text(tr("保存清单")),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    title: tr("刷入新固件 (Sysupgrade)"),
                    children: [
                      const SizedBox(height: 6),
                      ui.FilledButton(
                        onPressed: _busy ? null : _uploadAndValidateFirmware,
                        child: Text(_busy ? tr("处理中...") : tr("上传固件并校验")),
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
                            label: tr("大小"),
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
                            Expanded(child: Text(tr("保留当前配置"))),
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
                                  tr("强制刷写 (-F)"),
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
                          child: Text(tr("确认刷写固件")),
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
      title: widget.initial == null ? tr("新增端口转发") : tr("编辑端口转发"),
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr("取消")),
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
          child: Text(tr("保存")),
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
              decoration: ui.InputDecoration(hintText: tr("名称（如 Web）")),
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
                    decoration: ui.InputDecoration(hintText: tr("外部端口")),
                  ),
                ),
                Expanded(
                  child: ui.TextField(
                    controller: _destPortCtrl,
                    decoration: ui.InputDecoration(hintText: tr("内部端口")),
                  ),
                ),
              ],
            ),
            ui.TextField(
              controller: _destIpCtrl,
              decoration: ui.InputDecoration(hintText: tr("内部 IP 地址")),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(tr("启用 NAT 回环")),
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
      title: widget.initial == null ? tr("新增通信规则") : tr("编辑通信规则"),
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr("取消")),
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
          child: Text(tr("保存")),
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
              decoration: ui.InputDecoration(hintText: tr("规则名称")),
            ),
            SheetFieldLabel(tr("源区域")),
            Wrap(
              spacing: 6,
              children: [
                for (final z in widget.zones)
                  ui.Chip(
                    label: z.isEmpty ? tr("任意") : z,
                    selected: _src == z,
                    onPressed: () => setState(() => _src = z),
                  ),
              ],
            ),
            SheetFieldLabel(tr("目标区域（留空=设备本机）")),
            Wrap(
              spacing: 6,
              children: [
                for (final z in widget.zones)
                  ui.Chip(
                    label: z.isEmpty ? tr("路由器本机") : z,
                    selected: _dest == z,
                    onPressed: () => setState(() => _dest = z),
                  ),
              ],
            ),
            SheetFieldLabel(tr("协议与端口")),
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
                    decoration: ui.InputDecoration(hintText: tr("源端口")),
                  ),
                ),
                Expanded(
                  child: ui.TextField(
                    controller: _destPortCtrl,
                    decoration: ui.InputDecoration(hintText: tr("目标端口")),
                  ),
                ),
              ],
            ),
            SheetFieldLabel(tr("动作")),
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
      title: widget.initial == null ? tr("新增 NAT 规则") : tr("编辑 NAT 规则"),
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr("取消")),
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
          child: Text(tr("保存")),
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
              decoration: ui.InputDecoration(hintText: tr("NAT 规则名称")),
            ),
            ui.TextField(
              controller: _srcIpCtrl,
              decoration: ui.InputDecoration(hintText: tr("源地址 CIDR（可选）")),
            ),
            ui.TextField(
              controller: _destIpCtrl,
              decoration: ui.InputDecoration(hintText: tr("目标地址 CIDR（可选）")),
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
                      decoration: ui.InputDecoration(hintText: tr("重写 IP")),
                    ),
                  ),
                  Expanded(
                    child: ui.TextField(
                      controller: _snatPortCtrl,
                      decoration: ui.InputDecoration(hintText: tr("端口")),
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
      title: widget.initial == null ? tr("添加定时重启") : tr("编辑定时重启"),
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr("取消")),
        ),
        ui.TextButton(
          onPressed: () {
            final h = (int.tryParse(_hourCtrl.text.trim()) ?? 4).clamp(0, 23);
            final m = (int.tryParse(_minCtrl.text.trim()) ?? 0).clamp(0, 59);
            Navigator.of(context).pop(_rule.copyWith(hour: h, minute: m));
          },
          child: Text(tr("保存")),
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
              Text(tr("启用该任务")),
              ui.Switch(
                value: _rule.enabled,
                onChanged: (v) =>
                    setState(() => _rule = _rule.copyWith(enabled: v)),
              ),
            ],
          ),
          SheetFieldLabel(tr("星期")),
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
                    SheetFieldLabel(tr("小时 (0-23)")),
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
                    SheetFieldLabel(tr("分钟 (0-59)")),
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
      title: widget.initial == null ? tr("新增 SSH 实例") : tr("编辑 Dropbear"),
      hasFields: true,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr("取消")),
        ),
        ui.TextButton(
          onPressed: () {
            final port = (int.tryParse(_portCtrl.text.trim()) ?? 22).clamp(
              1,
              65535,
            );
            Navigator.of(context).pop(_inst.copyWith(port: port));
          },
          child: Text(tr("保存")),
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
                Text(tr("启用 SSH 服务")),
                ui.Switch(
                  value: _inst.enabled,
                  onChanged: (v) =>
                      setState(() => _inst = _inst.copyWith(enabled: v)),
                ),
              ],
            ),
            SheetFieldLabel(tr("监听接口")),
            Wrap(
              spacing: 6,
              children: [
                for (final iface in widget.availableInterfaces)
                  ui.Chip(
                    label: iface.isEmpty ? tr("未指定（全部）") : iface,
                    selected: _inst.interfaceName == iface,
                    onPressed: () => setState(
                      () => _inst = _inst.copyWith(interfaceName: iface),
                    ),
                  ),
              ],
            ),
            SheetFieldLabel(tr("端口")),
            ui.TextField(
              controller: _portCtrl,
              keyboardType: TextInputType.number,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(tr("密码验证")),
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
                Text(tr("允许 root 密码登录")),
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
                Text(tr("网关端口转发")),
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
