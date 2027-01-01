import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/format_utils.dart';
import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../data/ubus_openclash_ext.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';

import 'package:maofan_router/ui/language.dart';

// ==================== 1. Config Profiles Bottom Sheet ====================

Future<void> showOpenClashConfigsSheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) =>
        ui.NestedPagedSheet(builder: (_) => _ConfigsSheetPage(ctrl: ctrl)),
  );
}

class _ConfigsSheetPage extends StatefulWidget {
  const _ConfigsSheetPage({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_ConfigsSheetPage> createState() => _ConfigsSheetPageState();
}

class _ConfigsSheetPageState extends State<_ConfigsSheetPage> {
  String? _busyPath;

  Future<void> _switch(OpenClashConfigProfile profile, bool restart) async {
    setState(() => _busyPath = profile.path);
    final res = await widget.ctrl.switchConfigFile(
      profile.path,
      restartService: restart,
    );
    if (mounted) {
      setState(() => _busyPath = null);
      showActionToast(context, res);
    }
  }

  Future<void> _delete(OpenClashConfigProfile profile) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("删除配置文件"),
      message: tr("确定要从路由器删除 {0} 吗？此操作不可撤销。", [profile.name]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busyPath = profile.path);
    final res = await widget.ctrl.deleteConfigFile(profile.path);
    if (mounted) {
      setState(() => _busyPath = null);
      showActionToast(context, res);
    }
  }

  void _openViewer(OpenClashConfigProfile profile) {
    Navigator.of(context).push(
      ui.PagedSheetRoute<void>(
        builder: (_) =>
            _ConfigYamlEditorPage(ctrl: widget.ctrl, profile: profile),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl.statusRevision, ctrl.busyNotifier]),
      builder: (context, _) {
        final files = ctrl.uci.configFiles;
        return FlClashSheetScaffold(
          title: ctrl.loadingConfigInventory ? tr("配置文件管理") : tr("配置文件 ({0})", [files.length]),
          loading: ctrl.busyNotifier,
          pillActions: [
            BarRefreshIconButton(
              busy: ctrl.busyNotifier,
              onPressed: () => unawaited(ctrl.refreshUciConfig()),
            ),
          ],
          children: [
            if (ctrl.loadingConfigInventory)
              const Center(child: ui.ActivityIndicator())
            else if (files.isEmpty)
              DashboardCard(
                radius: 22,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 18,
                ),
                child: Column(
                  spacing: 8,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.logs,
                      size: 28,
                      color: cs.onSurfaceVariant,
                    ),
                    Text(
                      tr("未在 /etc/openclash/config 找到配置文件"),
                      style: ui.AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              )
            else
              SheetSectionCard(
                title: tr("点击切换配置，右侧可查看或编辑 YAML"),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                children: [
                  for (var i = 0; i < files.length; i++) ...[
                    if (i > 0) const ui.Divider(height: 1),
                    _buildFileRow(context, files[i]),
                  ],
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _buildFileRow(BuildContext context, OpenClashConfigProfile profile) {
    final cs = context.colorScheme;
    final busy = _busyPath == profile.path;
    final meta = <String>[
      FormatUtils.formatBytes(profile.size),
      if (profile.mtime != null && profile.mtime! > 0)
        _formatDate(DateTime.fromMillisecondsSinceEpoch(profile.mtime! * 1000)),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: ui.PressRegion(
              onTap: busy || profile.active
                  ? null
                  : () => _switch(profile, widget.ctrl.uci.running),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Row(
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          profile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.AppTextStyle.subheadline.of(
                            context,
                            emphasized: profile.active,
                          ),
                        ),
                      ),
                      if (profile.active)
                        StatusPill(
                          label: tr("当前"),
                          tone: StatusTone.success,
                          compact: true,
                        ),
                    ],
                  ),
                  Text(
                    meta,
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
          ),
          ui.IconButton(
            tooltip: tr("查看 / 编辑 YAML"),
            onPressed: busy ? null : () => _openViewer(profile),
            icon: const ui.GlyphIcon(AppIcons.edit, size: 18),
          ),
          if (!profile.active)
            ui.IconButton(
              tooltip: tr("删除配置"),
              onPressed: busy ? null : () => _delete(profile),
              icon: ui.GlyphIcon(
                AppIcons.trash,
                size: 18,
                color: cs.destructive,
              ),
            ),
        ],
      ),
    );
  }
}

class _ConfigYamlEditorPage extends StatefulWidget {
  const _ConfigYamlEditorPage({required this.ctrl, required this.profile});
  final OpenClashController ctrl;
  final OpenClashConfigProfile profile;

  @override
  State<_ConfigYamlEditorPage> createState() => _ConfigYamlEditorPageState();
}

class _ConfigYamlEditorPageState extends State<_ConfigYamlEditorPage> {
  final TextEditingController _editor = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (!widget.ctrl.sessionCurrent) throw StateError(tr('路由器已切换'));
      final text = await widget.ctrl.store.client.readOpenClashConfigYaml(
        widget.profile.path,
        sshProfile: widget.ctrl.store.activeProfile,
        sshService: widget.ctrl.store.sshService,
      );
      if (!widget.ctrl.sessionCurrent) throw StateError(tr('路由器已切换'));
      if (mounted) {
        _editor.text = text;
        setState(() {
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    setState(() => _saving = true);
    try {
      if (!widget.ctrl.sessionCurrent) throw StateError(tr('路由器已切换'));
      if (!widget.ctrl.serviceCurrent)
        throw StateError(tr('无法确认 OpenClash 服务归属'));
      await widget.ctrl.store.client.saveOpenClashConfigYaml(
        widget.profile.path,
        _editor.text,
        expected: widget.ctrl.uci.owner,
        sshProfile: widget.ctrl.store.activeProfile,
        sshService: widget.ctrl.store.sshService,
      );
      if (!widget.ctrl.sessionCurrent) throw StateError(tr('路由器已切换'));
      if (mounted) {
        showToast(
          context,
          tr("已保存 {0}", [widget.profile.name]),
          level: ui.BannerLevel.success,
        );
        await widget.ctrl.refreshUciConfig();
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
    return FlClashSheetScaffold(
      title: widget.profile.name,
      showBack: true,
      pillActions: [
        ui.IconButton(
          tooltip: tr("保存 YAML"),
          onPressed: _loading || _saving ? null : _save,
          icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        ),
      ],
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: ui.ActivityIndicator(size: 26)),
          )
        else if (_error != null)
          DashboardCard(
            radius: 20,
            child: Text(
              tr("读取配置失败：{0}", [_error]),
              style: ui.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.destructive),
            ),
          )
        else
          ui.TextField(
            controller: _editor,
            maxLines: 18,
            minLines: 12,
            style: ui.AppTextStyle.caption1
                .of(context)
                .copyWith(fontFamily: 'monospace', height: 1.4),
            decoration: ui.InputDecoration(hintText: tr("YAML 配置内容")),
          ),
      ],
    );
  }
}

// ==================== 2. Subscriptions Manager Sheet ====================

Future<void> showOpenClashSubscriptionsSheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) => ui.NestedPagedSheet(
      builder: (_) => _SubscriptionsSheetPage(ctrl: ctrl),
    ),
  );
}

class _SubscriptionsSheetPage extends StatefulWidget {
  const _SubscriptionsSheetPage({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_SubscriptionsSheetPage> createState() =>
      _SubscriptionsSheetPageState();
}

class _SubscriptionsSheetPageState extends State<_SubscriptionsSheetPage> {
  bool _updating = false;

  void _openEditor([OpenClashSubscription? existing]) {
    Navigator.of(context).push(
      ui.PagedSheetRoute<void>(
        builder: (_) =>
            _SubscriptionEditorPage(ctrl: widget.ctrl, existing: existing),
      ),
    );
  }

  Future<void> _updateAll() async {
    setState(() => _updating = true);
    final res = await widget.ctrl.runOpenClashScript(
      'openclash.sh',
      tr("更新订阅配置"),
    );
    if (mounted) {
      setState(() => _updating = false);
      showActionToast(context, res);
    }
  }

  Future<void> _toggleEnabled(OpenClashSubscription sub, bool enabled) async {
    final res = await widget.ctrl.saveSubscription(
      sub.copyWith(enabled: enabled),
    );
    if (mounted) showActionToast(context, res);
  }

  Future<void> _delete(OpenClashSubscription sub) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("删除订阅"),
      message: tr("确定要删除订阅 \"{0}\" 吗？", [sub.name]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final res = await widget.ctrl.deleteSubscription(sub.section, sub.name);
    if (mounted) showActionToast(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl.statusRevision, ctrl.busyNotifier]),
      builder: (context, _) {
        final subs = ctrl.uci.subscriptions;
        return FlClashSheetScaffold(
          title: tr("订阅管理 ({0})", [subs.length]),
          loading: ctrl.busyNotifier,
          pillActions: [
            ui.IconButton(
              tooltip: tr("新增订阅"),
              onPressed: () => _openEditor(),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            ),
            ui.IconButton(
              tooltip: tr("立即更新订阅"),
              onPressed: _updating ? null : _updateAll,
              icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
            ),
          ],
          children: [
            if (subs.isEmpty)
              DashboardCard(
                radius: 22,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 18,
                ),
                child: Column(
                  spacing: 12,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.link,
                      size: 28,
                      color: cs.onSurfaceVariant,
                    ),
                    Text(
                      tr("暂无配置订阅，点击右上角 + 添加"),
                      style: ui.AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    ui.FilledButton(
                      onPressed: () => _openEditor(),
                      child: Text(tr("新增订阅")),
                    ),
                  ],
                ),
              )
            else ...[
              SheetSectionCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                children: [
                  for (var i = 0; i < subs.length; i++) ...[
                    if (i > 0) const ui.Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: ui.PressRegion(
                              onTap: () => _openEditor(subs[i]),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 3,
                                children: [
                                  Row(
                                    spacing: 6,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          subs[i].name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: ui.AppTextStyle.subheadline.of(
                                            context,
                                            emphasized: true,
                                          ),
                                        ),
                                      ),
                                      if (subs[i].subConvert)
                                        StatusPill(
                                          label: tr("订阅转换"),
                                          tone: StatusTone.info,
                                          compact: true,
                                        ),
                                    ],
                                  ),
                                  Text(
                                    subs[i].address.isEmpty
                                        ? tr("未填写订阅链接")
                                        : subs[i].address,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ui.AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          ui.Switch(
                            value: subs[i].enabled,
                            onChanged: (v) => _toggleEnabled(subs[i], v),
                          ),
                          ui.IconButton(
                            tooltip: tr("删除订阅"),
                            onPressed: () => _delete(subs[i]),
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
              const SizedBox(height: 12),
              ui.FilledButton(
                onPressed: _updating ? null : _updateAll,
                child: Text(_updating ? tr("正在更新订阅…") : tr("立即更新全部已启用订阅")),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SubscriptionEditorPage extends StatefulWidget {
  const _SubscriptionEditorPage({required this.ctrl, this.existing});
  final OpenClashController ctrl;
  final OpenClashSubscription? existing;

  @override
  State<_SubscriptionEditorPage> createState() =>
      _SubscriptionEditorPageState();
}

class _SubscriptionEditorPageState extends State<_SubscriptionEditorPage> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final TextEditingController _address = TextEditingController(
    text: widget.existing?.address ?? '',
  );
  late final TextEditingController _ua = TextEditingController(
    text: widget.existing?.subUa ?? '',
  );
  late final TextEditingController _convertAddr = TextEditingController(
    text: widget.existing?.convertAddress ?? '',
  );
  late final TextEditingController _keyword = TextEditingController(
    text: widget.existing?.keyword ?? '',
  );
  late final TextEditingController _exKeyword = TextEditingController(
    text: widget.existing?.exKeyword ?? '',
  );
  late bool _enabled = widget.existing?.enabled ?? true;
  late bool _subConvert = widget.existing?.subConvert ?? false;
  late bool _emoji = widget.existing?.emoji ?? false;
  late bool _udp = widget.existing?.udp ?? true;
  late bool _skipCert = widget.existing?.skipCertVerify ?? false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _ua.dispose();
    _convertAddr.dispose();
    _keyword.dispose();
    _exKeyword.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    final name = _name.text.trim();
    final addr = _address.text.trim();
    if (name.isEmpty || addr.isEmpty) {
      showToast(context, tr("请填写订阅名称和链接地址"), level: ui.BannerLevel.warning);
      return;
    }
    setState(() => _saving = true);
    final sub = OpenClashSubscription(
      section: widget.existing?.section ?? '',
      name: name,
      address: addr,
      enabled: _enabled,
      subUa: _ua.text.trim(),
      subConvert: _subConvert,
      convertAddress: _convertAddr.text.trim(),
      keyword: _keyword.text.trim(),
      exKeyword: _exKeyword.text.trim(),
      emoji: _emoji,
      udp: _udp,
      skipCertVerify: _skipCert,
    );
    final res = await widget.ctrl.saveSubscription(sub);
    if (mounted) {
      setState(() => _saving = false);
      showActionToast(context, res);
      if (res.ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlClashSheetScaffold(
      title: widget.existing == null ? tr("新增订阅") : tr("编辑订阅"),
      showBack: true,
      pillActions: [
        ui.IconButton(
          tooltip: tr("保存订阅"),
          onPressed: _saving ? null : _save,
          icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        ),
      ],
      children: [
        SheetFieldLabel(tr("配置文件名称")),
        ui.TextField(
          controller: _name,
          decoration: ui.InputDecoration(hintText: tr("例如：MyAirport")),
        ),
        const SizedBox(height: 12),
        SheetFieldLabel(tr("订阅链接地址")),
        ui.TextField(
          controller: _address,
          maxLines: 3,
          minLines: 2,
          decoration: const ui.InputDecoration(hintText: 'https://...'),
        ),
        const SizedBox(height: 12),
        SheetFieldLabel(tr("自定义 User-Agent（可选）")),
        ui.TextField(
          controller: _ua,
          decoration: const ui.InputDecoration(hintText: 'clash.meta'),
        ),
        const SizedBox(height: 12),
        SheetSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          children: [
            _SwitchItem(
              label: tr("启用此订阅"),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            const ui.Divider(height: 1),
            _SwitchItem(
              label: tr("启用在线订阅转换"),
              value: _subConvert,
              onChanged: (v) => setState(() => _subConvert = v),
            ),
            const ui.Divider(height: 1),
            _SwitchItem(
              label: tr("启用 UDP 转发"),
              value: _udp,
              onChanged: (v) => setState(() => _udp = v),
            ),
            const ui.Divider(height: 1),
            _SwitchItem(
              label: tr("跳过证书校验"),
              value: _skipCert,
              onChanged: (v) => setState(() => _skipCert = v),
            ),
            const ui.Divider(height: 1),
            _SwitchItem(
              label: tr("节点添加 Emoji"),
              value: _emoji,
              onChanged: (v) => setState(() => _emoji = v),
            ),
          ],
        ),
        if (_subConvert) ...[
          const SizedBox(height: 12),
          SheetFieldLabel(tr("转换后端地址")),
          ui.TextField(
            controller: _convertAddr,
            decoration: const ui.InputDecoration(
              hintText: 'https://api.v1.mk/sub',
            ),
          ),
        ],
        const SizedBox(height: 12),
        SheetFieldLabel(tr("保留节点关键词（可选）")),
        ui.TextField(
          controller: _keyword,
          decoration: ui.InputDecoration(hintText: tr("香港|日本|新加坡")),
        ),
        const SizedBox(height: 12),
        SheetFieldLabel(tr("排除节点关键词（可选）")),
        ui.TextField(
          controller: _exKeyword,
          decoration: ui.InputDecoration(hintText: tr("过期|流量|官网")),
        ),
        const SizedBox(height: 16),
        ui.FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? tr("保存中…") : tr("保存订阅")),
        ),
      ],
    );
  }
}

// ==================== 3. Core & Plugin Maintenance Sheet ====================

Future<void> showOpenClashMaintenanceSheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) => _MaintenanceSheet(ctrl: ctrl),
  );
}

class _MaintenanceSheet extends StatefulWidget {
  const _MaintenanceSheet({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_MaintenanceSheet> createState() => _MaintenanceSheetState();
}

class _MaintenanceSheetState extends State<_MaintenanceSheet> {
  String? _runningTask;

  Future<void> _run(
    String key,
    Future<({bool ok, String message})> Function() task,
  ) async {
    setState(() => _runningTask = key);
    final res = await task();
    if (mounted) {
      setState(() => _runningTask = null);
      showActionToast(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final busy = _runningTask != null || ctrl.checkingUpdate;
    final connected = ctrl.mihomoConnected;

    return FlClashSheetScaffold(
      title: tr("内核与规则维护"),
      loading: ctrl.busyNotifier,
      children: [
        SheetSectionCard(
          title: tr("Mihomo 内核快捷操作"),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          children: [
            _ActionRow(
              glyph: AppIcons.refresh,
              label: tr("热重载当前配置"),
              subtitle: 'PUT /configs?force=true',
              busy: _runningTask == 'reload',
              enabled: connected && !busy,
              onTap: () => _run('reload', ctrl.reloadCoreConfig),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.trash,
              label: tr("清空 Fake-IP 缓存"),
              subtitle: tr("清除域名映射池，解决异常解析"),
              busy: _runningTask == 'fakeip',
              enabled: connected && !busy,
              onTap: () => _run('fakeip', ctrl.flushFakeIp),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.bolt,
              label: tr("清空内核 DNS 缓存"),
              subtitle: tr("刷新 Mihomo 内存 DNS 缓存"),
              busy: _runningTask == 'dns',
              enabled: connected && !busy,
              onTap: () => _run('dns', ctrl.flushDnsCache),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.globe,
              label: tr("内核在线更新 GEO 数据库"),
              subtitle: 'POST /upgrade/geo (GeoIP / GeoSite)',
              busy: _runningTask == 'geo',
              enabled: connected && !busy,
              onTap: () => _run('geo', ctrl.upgradeGeo),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.reset,
              label: tr("重启 Mihomo 内核"),
              subtitle: tr("仅重载内核进程，保留 OpenClash 规则"),
              busy: _runningTask == 'restartCore',
              enabled: connected && !busy,
              onTap: () => _run('restartCore', ctrl.restartCore),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SheetSectionCard(
          title: tr("OpenClash 路由器脚本任务"),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          children: [
            _ActionRow(
              glyph: AppIcons.link,
              label: tr("更新全部订阅配置"),
              subtitle: '/usr/share/openclash/openclash.sh',
              busy: _runningTask == 'sub',
              enabled: !busy,
              onTap: () => _run(
                'sub',
                () => ctrl.runOpenClashScript('openclash.sh', tr("更新订阅配置")),
              ),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.globe,
              label: tr("更新 GeoIP 数据库"),
              subtitle: 'openclash_geoip.sh',
              busy: _runningTask == 'oc_geoip',
              enabled: !busy,
              onTap: () => _run(
                'oc_geoip',
                () => ctrl.runOpenClashScript(
                  'openclash_geoip.sh',
                  tr("更新 GeoIP"),
                ),
              ),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.rules,
              label: tr("更新 GeoSite 数据库"),
              subtitle: 'openclash_geosite.sh',
              busy: _runningTask == 'oc_geosite',
              enabled: !busy,
              onTap: () => _run(
                'oc_geosite',
                () => ctrl.runOpenClashScript(
                  'openclash_geosite.sh',
                  tr("更新 GeoSite"),
                ),
              ),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.shield,
              label: tr("更新大陆白名单 (Chnroute)"),
              subtitle: 'openclash_chnroute.sh',
              busy: _runningTask == 'oc_chn',
              enabled: !busy,
              onTap: () => _run(
                'oc_chn',
                () => ctrl.runOpenClashScript(
                  'openclash_chnroute.sh',
                  tr("更新大陆白名单"),
                ),
              ),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.packageBox,
              label: tr("更新第三方规则集"),
              subtitle: 'openclash_rule.sh',
              busy: _runningTask == 'oc_rule',
              enabled: !busy,
              onTap: () => _run(
                'oc_rule',
                () => ctrl.runOpenClashScript('openclash_rule.sh', tr("更新规则集")),
              ),
            ),
            const ui.Divider(height: 1),
            _ActionRow(
              glyph: AppIcons.power,
              label: tr("重启 OpenClash 服务"),
              subtitle: '/etc/init.d/openclash restart',
              busy: _runningTask == 'svc_restart',
              enabled: !busy,
              danger: true,
              onTap: () =>
                  _run('svc_restart', () => ctrl.controlService('restart')),
            ),
          ],
        ),
      ],
    );
  }
}

// ==================== 4. DNS Query Tool Sheet (Zashboard) ====================

Future<void> showOpenClashDnsQuerySheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSheet<void>(
    context: context,
    builder: (_) => _DnsQuerySheet(ctrl: ctrl),
  );
}

class _DnsQuerySheet extends StatefulWidget {
  const _DnsQuerySheet({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_DnsQuerySheet> createState() => _DnsQuerySheetState();
}

class _DnsQuerySheetState extends State<_DnsQuerySheet> {
  final TextEditingController _domain = TextEditingController(
    text: 'www.google.com',
  );
  String _recordType = 'A';
  bool _loading = false;
  String? _error;
  MihomoDnsResult? _result;

  @override
  void dispose() {
    _domain.dispose();
    super.dispose();
  }

  Future<void> _query() async {
    dismissKeyboardFocus();
    final name = _domain.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.ctrl.queryDns(name, _recordType);
      if (mounted) {
        setState(() {
          _result = res;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return FlClashSheetScaffold(
      title: tr("DNS 解析查询"),
      children: [
        SheetFieldLabel(tr("查询域名")),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: ui.TextField(
                controller: _domain,
                onSubmitted: (_) => _query(),
                decoration: const ui.InputDecoration(hintText: 'example.com'),
              ),
            ),
            ui.FilledButton(
              onPressed: _loading ? null : _query,
              child: Text(_loading ? tr("查询中") : tr("查询")),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ui.SegmentedControl<String>(
          value: _recordType,
          onChanged: (v) => setState(() => _recordType = v),
          segments: const [
            ('A', 'A'),
            ('AAAA', 'AAAA'),
            ('CNAME', 'CNAME'),
            ('TXT', 'TXT'),
            ('HTTPS', 'HTTPS'),
          ],
        ),
        const SizedBox(height: 14),
        if (_error != null)
          DashboardCard(
            radius: 20,
            child: Text(
              _error!,
              style: ui.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.destructive),
            ),
          )
        else if (_result != null)
          SheetSectionCard(
            title: tr("返回 {0} 条记录 · RCODE {1}", [
              _result!.answers.length,
              _result!.status,
            ]),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            children: [
              if (_result!.answers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    tr("无解析记录"),
                    style: ui.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                )
              else
                for (var i = 0; i < _result!.answers.length; i++) ...[
                  if (i > 0) const ui.Divider(height: 1),
                  ui.PressRegion(
                    onTap: () => copyWithToast(
                      context,
                      tr("解析结果"),
                      _result!.answers[i].data,
                    ),
                    child: Padding(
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
                                  _result!.answers[i].data,
                                  style: ui.AppTextStyle.subheadline
                                      .of(context, emphasized: true)
                                      .copyWith(fontFamily: 'monospace'),
                                ),
                                Text(
                                  _result!.answers[i].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ui.AppTextStyle.caption1
                                      .of(context)
                                      .copyWith(color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          StatusPill(
                            label: 'TTL ${_result!.answers[i].ttl}s',
                            tone: StatusTone.muted,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
            ],
          ),
      ],
    );
  }
}

// ==================== 5. Speedtest Settings Sheet ====================

Future<void> showOpenClashSpeedtestConfigSheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSheet<void>(
    context: context,
    builder: (_) => _SpeedtestConfigSheet(ctrl: ctrl),
  );
}

class _SpeedtestConfigSheet extends StatefulWidget {
  const _SpeedtestConfigSheet({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_SpeedtestConfigSheet> createState() => _SpeedtestConfigSheetState();
}

class _SpeedtestConfigSheetState extends State<_SpeedtestConfigSheet> {
  late final TextEditingController _url = TextEditingController(
    text: widget.ctrl.delayTestUrl,
  );
  late final TextEditingController _timeout = TextEditingController(
    text: widget.ctrl.delayTimeoutMs.toString(),
  );

  static const _presets = [
    ('GStatic', 'https://www.gstatic.com/generate_204'),
    ('Cloudflare', 'http://cp.cloudflare.com/generate_204'),
    ('Apple', 'http://captive.apple.com/hotspot-detect.html'),
    ('GitHub', 'https://github.com/favicon.ico'),
  ];

  @override
  void dispose() {
    _url.dispose();
    _timeout.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    final ms = int.tryParse(_timeout.text.trim()) ?? 5000;
    await widget.ctrl.setDelayTestConfig(_url.text.trim(), ms);
    if (mounted) {
      showToast(context, tr("测速配置已保存"), level: ui.BannerLevel.success);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FlClashSheetScaffold(
      title: tr("节点测速配置"),
      pillActions: [
        ui.IconButton(
          tooltip: tr("保存"),
          onPressed: _save,
          icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        ),
      ],
      children: [
        SheetFieldLabel(tr("测速 URL")),
        ui.TextField(
          controller: _url,
          decoration: const ui.InputDecoration(
            hintText: 'https://www.gstatic.com/generate_204',
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in _presets)
              ui.TonalButton(
                label: p.$1,
                size: ui.TonalButtonSize.compact,
                onPressed: () => setState(() => _url.text = p.$2),
              ),
          ],
        ),
        const SizedBox(height: 14),
        SheetFieldLabel(tr("超时时间（毫秒）")),
        ui.TextField(
          controller: _timeout,
          keyboardType: TextInputType.number,
          decoration: const ui.InputDecoration(hintText: '5000'),
        ),
        const SizedBox(height: 16),
        ui.FilledButton(onPressed: _save, child: Text(tr("保存配置"))),
      ],
    );
  }
}

// ==================== 6. Proxy Providers Sheet (Zashboard) ====================

Future<void> showOpenClashProxyProvidersSheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) => _ProxyProvidersSheet(ctrl: ctrl),
  );
}

// ==================== 6b. OpenClash Check & Update Sheet ====================

Future<void> showOpenClashUpdateSheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) => _OpenClashUpdateSheet(ctrl: ctrl),
  );
}

class _OpenClashUpdateSheet extends StatefulWidget {
  const _OpenClashUpdateSheet({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_OpenClashUpdateSheet> createState() => _OpenClashUpdateSheetState();
}

class _OpenClashUpdateSheetState extends State<_OpenClashUpdateSheet> {
  String? _runningTask;
  String? _outputLog;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.ctrl.checkForUpdates());
    });
  }

  Future<void> _runUpdate(String script, String label) async {
    setState(() {
      _runningTask = script;
      _outputLog = null;
    });
    final res = await widget.ctrl.runOpenClashScript(script, label);
    if (mounted) {
      setState(() {
        _runningTask = null;
        _outputLog = res.message;
      });
      showActionToast(context, res);
      unawaited(widget.ctrl.refreshAll());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl.statusRevision, ctrl.busyNotifier]),
      builder: (context, _) {
        final curPlugin =
            ctrl.uci.pluginVersion ??
            ctrl.store.openClash.pluginVersion ??
            tr("未知");
        final latestPlugin = ctrl.latestPluginVersion ?? tr("未获取");
        final curCore = ctrl.version?.version ?? tr("未运行/未知");
        final latestCore = ctrl.latestCoreVersion ?? tr("未获取");
        final busy = _runningTask != null || ctrl.checkingUpdate;

        Widget versionStatus({required bool known, required bool newer}) {
          if (ctrl.checkingUpdate || !known) {
            return StatusPill(
              label: ctrl.checkingUpdate ? tr("检查中") : tr("待确认"),
              tone: StatusTone.muted,
              compact: true,
            );
          }
          return StatusPill(
            label: newer ? tr("有新版本") : tr("已是最新"),
            tone: newer ? StatusTone.warning : StatusTone.success,
            compact: true,
          );
        }

        return FlClashSheetScaffold(
          title: tr("检查与更新 OpenClash"),
          loading: ctrl.busyNotifier,
          pillActions: [
            ui.IconButton(
              tooltip: tr("重新检查更新"),
              onPressed: ctrl.checkingUpdate
                  ? null
                  : () => unawaited(ctrl.checkForUpdates()),
              icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
            ),
          ],
          children: [
            if (ctrl.updateCheckError != null) ...[
              DashboardCard(
                radius: 18,
                padding: const EdgeInsets.all(14),
                child: Text(
                  ctrl.updateCheckError!,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.destructive),
                ),
              ),
              const SizedBox(height: 12),
            ],
            SheetSectionCard(
              title: tr("OpenClash 插件 · {0}", [ctrl.updateChannelLabel]),
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  spacing: 8,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          Text(
                            tr("当前版本：{0}", [curPlugin]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            ctrl.checkingUpdate
                                ? tr("正在检查更新…")
                                : tr("最新版本：{0}", [latestPlugin]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    versionStatus(
                      known:
                          ctrl.latestPluginVersion != null && curPlugin != '未知',
                      newer: ctrl.pluginUpdateAvailable,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ui.FilledButton(
                  onPressed: busy
                      ? null
                      : () => _runUpdate(
                          'openclash_update.sh',
                          tr("更新 OpenClash 插件"),
                        ),
                  child: Text(
                    _runningTask == 'openclash_update.sh'
                        ? tr("正在下载并安装插件…")
                        : tr("一键更新 OpenClash 插件"),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SheetSectionCard(
              title: tr("Mihomo 内核 · {0}{1}", [
                ctrl.updateChannelLabel,
                ctrl.isSmartCore ? ' Smart' : '',
              ]),
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 3,
                        children: [
                          Text(
                            tr("当前内核：{0}", [curCore]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            ctrl.checkingUpdate
                                ? tr("正在检查最新内核…")
                                : tr("最新版本：{0}", [latestCore]),
                            style: ui.AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    versionStatus(
                      known:
                          ctrl.latestCoreVersion != null &&
                          ctrl.version != null,
                      newer: ctrl.coreUpdateAvailable,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ui.TonalButton(
                  label: _runningTask == 'openclash_core.sh'
                      ? tr("正在更新内核…")
                      : tr("一键更新 Mihomo 内核"),
                  glyph: AppIcons.bolt,
                  size: ui.TonalButtonSize.section,
                  onPressed: busy
                      ? null
                      : () =>
                            _runUpdate('openclash_core.sh', tr("更新 Mihomo 内核")),
                ),
              ],
            ),
            if (_outputLog != null && _outputLog!.isNotEmpty) ...[
              const SizedBox(height: 12),
              DashboardBlock(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _outputLog!,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(fontFamily: 'monospace'),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ProxyProvidersSheet extends StatelessWidget {
  const _ProxyProvidersSheet({required this.ctrl});
  final OpenClashController ctrl;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([ctrl.proxiesRevision, ctrl.busyNotifier]),
      builder: (context, _) {
        final list = ctrl.proxyProviders;
        return FlClashSheetScaffold(
          title: tr("代理集合 ({0})", [list.length]),
          loading: ctrl.busyNotifier,
          pillActions: [
            ui.IconButton(
              tooltip: tr("全部更新"),
              onPressed: () async {
                final res = await ctrl.updateAllProxyProviders();
                if (context.mounted) showActionToast(context, res);
              },
              icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
            ),
          ],
          children: [
            if (list.isEmpty)
              DashboardCard(
                radius: 22,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 18,
                ),
                child: Column(
                  spacing: 8,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.packageBox,
                      size: 28,
                      color: cs.onSurfaceVariant,
                    ),
                    Text(
                      tr("当前配置未包含外部代理集合 (Proxy Providers)"),
                      style: ui.AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < list.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                ProxyProviderCard(ctrl: ctrl, provider: list[i]),
              ],
          ],
        );
      },
    );
  }
}

/// Reusable Zashboard-style Proxy Provider card with subscription traffic bar,
/// expiry date, node count, update & healthcheck actions.
class ProxyProviderCard extends StatelessWidget {
  const ProxyProviderCard({
    super.key,
    required this.ctrl,
    required this.provider,
  });

  final OpenClashController ctrl;
  final MihomoProxyProvider provider;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final sub = provider.subscriptionInfo;
    final busy = ctrl.updatingProxyProviders.contains(provider.name);
    final isRemote = provider.vehicleType.toLowerCase() == 'http';

    String expireLabel = '';
    StatusTone expireTone = StatusTone.muted;
    if (sub != null && sub.expire > 0) {
      final exp = DateTime.fromMillisecondsSinceEpoch(sub.expire * 1000);
      final days = exp.difference(DateTime.now()).inDays;
      if (days < 0) {
        expireLabel = tr("已过期");
        expireTone = StatusTone.error;
      } else if (days <= 7) {
        expireLabel = tr("剩 {0} 天", [days]);
        expireTone = StatusTone.warning;
      } else {
        expireLabel =
            '${exp.year}-${exp.month.toString().padLeft(2, '0')}-${exp.day.toString().padLeft(2, '0')}';
        expireTone = StatusTone.muted;
      }
    }

    return DashboardCard(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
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
                            provider.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.headline.of(context),
                          ),
                        ),
                        StatusPill(
                          label: tr("{0} 节点", [provider.proxies.length]),
                          tone: StatusTone.info,
                          compact: true,
                        ),
                      ],
                    ),
                    Text(
                      [
                        provider.vehicleType,
                        if (provider.updatedAt != null)
                          tr("更新于 {0}", [
                            _formatRelativeTime(provider.updatedAt!),
                          ]),
                      ].join(' · '),
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (expireLabel.isNotEmpty)
                StatusPill(label: expireLabel, tone: expireTone, compact: true),
            ],
          ),
          if (sub != null && sub.hasQuota) ...[
            MiniMetricBar(
              fraction: sub.ratio,
              color: sub.ratio > 0.9
                  ? cs.destructive
                  : (sub.ratio > 0.75 ? cs.warning : cs.primary),
              height: 7,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  tr("已用 {0} / {1}", [
                    FormatUtils.formatBytes(sub.used),
                    FormatUtils.formatBytes(sub.total),
                  ]),
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
                Text(
                  '${(sub.ratio * 100).toStringAsFixed(1)}%',
                  style: ui.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(color: cs.primary),
                ),
              ],
            ),
          ],
          Row(
            spacing: 8,
            children: [
              if (isRemote)
                Expanded(
                  child: ui.TonalButton(
                    label: busy ? tr("更新中…") : tr("更新订阅"),
                    glyph: AppIcons.refresh,
                    size: ui.TonalButtonSize.section,
                    onPressed: busy
                        ? null
                        : () async {
                            final res = await ctrl.updateProxyProvider(
                              provider.name,
                            );
                            if (context.mounted) showActionToast(context, res);
                          },
                  ),
                ),
              Expanded(
                child: ui.TonalButton(
                  label: busy ? tr("测速中…") : tr("健康检查"),
                  glyph: AppIcons.bolt,
                  size: ui.TonalButtonSize.section,
                  onPressed: busy
                      ? null
                      : () async {
                          final res = await ctrl.healthcheckProxyProvider(
                            provider.name,
                          );
                          if (context.mounted) showActionToast(context, res);
                        },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ==================== 7. OpenClash & Panel Settings Full Page ====================

class OpenClashSettingsPage extends StatefulWidget {
  const OpenClashSettingsPage({super.key, required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<OpenClashSettingsPage> createState() => _OpenClashSettingsPageState();
}

class _OpenClashSettingsPageState extends State<OpenClashSettingsPage> {
  // Panel endpoint override controllers
  late final TextEditingController _panelHost;
  late final TextEditingController _panelPort;
  late final TextEditingController _panelSecret;
  late bool _panelHttps;
  late bool _preferTunnel;
  bool _testingPanel = false;
  ({bool ok, String message})? _panelTestRes;

  // OpenClash UCI fields
  late String _enMode;
  late String _operationMode;
  late String _logLevel;
  late String _findProcessMode;
  late bool _enableMetaCore;
  late bool _enableUdpProxy;
  late bool _ipv6Enable;
  late bool _ipv6Dns;
  late bool _disableQuic;
  late bool _tcpConcurrent;
  late bool _smallFlash;
  late bool _intranetAllowed;
  late bool _customDns;
  late final TextEditingController _uciCnPort;
  late final TextEditingController _uciDashSecret;
  late final TextEditingController _uciMixedPort;
  late final TextEditingController _uciHttpPort;
  late final TextEditingController _uciSocksPort;
  bool _savingUci = false;

  static const _enModes = [
    ('fake-ip', 'Fake-IP (增强)'),
    ('fake-ip-tun', 'Fake-IP (TUN)'),
    ('fake-ip-mix', 'Fake-IP (混合)'),
    ('redir-host', 'Redir-Host (兼容)'),
    ('redir-host-tun', 'Redir-Host (TUN)'),
    ('redir-host-mix', 'Redir-Host (混合)'),
  ];

  @override
  void initState() {
    super.initState();
    final ctrl = widget.ctrl;
    final ov = ctrl.endpointOverride;
    final uci = ctrl.uci;

    _panelHost = TextEditingController(text: ov.customHost);
    _panelPort = TextEditingController(
      text: ov.customPort != null ? ov.customPort.toString() : '',
    );
    _panelSecret = TextEditingController(text: ov.customSecret);
    _panelHttps = ov.useHttps;
    _preferTunnel = ov.preferSshTunnel;

    _enMode = uci.enMode;
    _operationMode = uci.operationMode;
    _logLevel = uci.logLevel;
    _findProcessMode = uci.findProcessMode;
    _enableMetaCore = uci.enableMetaCore;
    _enableUdpProxy = uci.enableUdpProxy;
    _ipv6Enable = uci.ipv6Enable;
    _ipv6Dns = uci.ipv6Dns;
    _disableQuic = uci.disableUdpQuic;
    _tcpConcurrent = uci.enableTcpConcurrent;
    _smallFlash = uci.smallFlashMemory;
    _intranetAllowed = uci.intranetAllowed;
    _customDns = uci.enableCustomDns;

    _uciCnPort = TextEditingController(text: uci.cnPort.toString());
    _uciDashSecret = TextEditingController(text: uci.dashboardPassword);
    _uciMixedPort = TextEditingController(text: uci.mixedPort.toString());
    _uciHttpPort = TextEditingController(text: uci.httpPort.toString());
    _uciSocksPort = TextEditingController(text: uci.socksPort.toString());
  }

  @override
  void dispose() {
    _panelHost.dispose();
    _panelPort.dispose();
    _panelSecret.dispose();
    _uciCnPort.dispose();
    _uciDashSecret.dispose();
    _uciMixedPort.dispose();
    _uciHttpPort.dispose();
    _uciSocksPort.dispose();
    super.dispose();
  }

  OpenClashEndpointOverride _draftEndpoint() {
    return OpenClashEndpointOverride(
      customHost: _panelHost.text.trim(),
      customPort: int.tryParse(_panelPort.text.trim()),
      customSecret: _panelSecret.text,
      useHttps: _panelHttps,
      preferSshTunnel: _preferTunnel,
    );
  }

  Future<void> _testPanel() async {
    dismissKeyboardFocus();
    setState(() {
      _testingPanel = true;
      _panelTestRes = null;
    });
    final res = await widget.ctrl.testEndpoint(_draftEndpoint());
    if (mounted) {
      setState(() {
        _testingPanel = false;
        _panelTestRes = (ok: res.ok, message: res.message);
      });
    }
  }

  Future<void> _savePanel() async {
    dismissKeyboardFocus();
    final result = await widget.ctrl.saveEndpointOverride(_draftEndpoint());
    if (mounted) {
      setState(() => _panelTestRes = result);
      showActionToast(context, result);
    }
  }

  Future<void> _resetPanel() async {
    dismissKeyboardFocus();
    _panelHost.clear();
    _panelPort.clear();
    _panelSecret.clear();
    setState(() {
      _panelHttps = false;
      _preferTunnel = false;
      _panelTestRes = null;
    });
    final result = await widget.ctrl.saveEndpointOverride(
      const OpenClashEndpointOverride(),
    );
    if (mounted) {
      showActionToast(context, result);
    }
  }

  Future<void> _saveUci({required bool restart}) async {
    dismissKeyboardFocus();
    setState(() => _savingUci = true);
    final values = <String, dynamic>{
      'en_mode': _enMode,
      'operation_mode': _operationMode,
      'log_level': _logLevel,
      'find_process_mode': _findProcessMode,
      'enable_meta_core': _enableMetaCore ? '1' : '0',
      'enable_udp_proxy': _enableUdpProxy ? '1' : '0',
      'ipv6_enable': _ipv6Enable ? '1' : '0',
      'ipv6_dns': _ipv6Dns ? '1' : '0',
      'disable_udp_quic': _disableQuic ? '1' : '0',
      'enable_tcp_concurrent': _tcpConcurrent ? '1' : '0',
      'small_flash_memory': _smallFlash ? '1' : '0',
      'intranet_allowed': _intranetAllowed ? '1' : '0',
      'enable_custom_dns': _customDns ? '1' : '0',
      if (_uciCnPort.text.trim().isNotEmpty) 'cn_port': _uciCnPort.text.trim(),
      'dashboard_password': _uciDashSecret.text.trim(),
      if (_uciMixedPort.text.trim().isNotEmpty)
        'mixed_port': _uciMixedPort.text.trim(),
      if (_uciHttpPort.text.trim().isNotEmpty)
        'http_port': _uciHttpPort.text.trim(),
      if (_uciSocksPort.text.trim().isNotEmpty)
        'socks_port': _uciSocksPort.text.trim(),
    };
    final res = await widget.ctrl.saveUciSettings(
      values,
      restartService: restart,
    );
    if (mounted) {
      setState(() => _savingUci = false);
      showActionToast(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    final autoTarget = ctrl.resolveTargetEndpoint(
      const OpenClashEndpointOverride(),
    );

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("OpenClash 设置")),
        loading: ctrl.busyNotifier,
      ),
      body: ListenableBuilder(
        listenable: ctrl.statusRevision,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          final bottomPad = MediaQuery.paddingOf(context).bottom;
          final cfg = ctrl.configs;

          return ListView(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, bottomPad + 28),
            children: [
              // 1. Mihomo Control Panel Connection
              SheetSectionCard(
                title: tr("控制面板连接 (Mihomo API)"),
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      StatusPill(
                        label: tr("自动识别"),
                        tone: StatusTone.info,
                        compact: true,
                      ),
                      Expanded(
                        child: Text(
                          '${autoTarget.host}:${autoTarget.port}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .toTabular
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SheetFieldLabel(tr("自定义主机地址（留空则自动使用当前路由器 IP）")),
                  ui.TextField(
                    controller: _panelHost,
                    decoration: ui.InputDecoration(hintText: autoTarget.host),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("控制端口")),
                            ui.TextField(
                              controller: _panelPort,
                              keyboardType: TextInputType.number,
                              decoration: ui.InputDecoration(
                                hintText: autoTarget.port.toString(),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("面板密钥 (Secret)")),
                            ui.TextField(
                              controller: _panelSecret,
                              obscureText: true,
                              decoration: ui.InputDecoration(
                                hintText: autoTarget.secret.isEmpty
                                    ? tr("留空自动读取 UCI")
                                    : tr("已从路由器自动读取"),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _SwitchItem(
                    label: tr("使用 HTTPS / WSS 连接"),
                    subtitle: tr("尚未验证 TLS 控制器的独立证书，不会发送密钥"),
                    value: _panelHttps,
                    onChanged: (v) {
                      if (v && !widget.ctrl.store.client.isDemo) {
                        showToast(context, tr("尚未验证 TLS 控制器的独立证书，不会发送密钥"));
                        return;
                      }
                      setState(() => _panelHttps = v);
                    },
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("通过 SSH 端口转发隧道连接"),
                    subtitle: tr("面板仅监听 127.0.0.1 或被防火墙拦截时开启"),
                    value: _preferTunnel,
                    onChanged: (v) => setState(() => _preferTunnel = v),
                  ),
                  if (_panelTestRes != null) ...[
                    const SizedBox(height: 8),
                    DashboardBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Text(
                        _panelTestRes!.message,
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .copyWith(
                              color: _panelTestRes!.ok
                                  ? cs.success
                                  : cs.destructive,
                            ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: ui.TonalButton(
                          label: _testingPanel ? tr("测试中…") : tr("测试连接"),
                          size: ui.TonalButtonSize.section,
                          onPressed: _testingPanel ? null : _testPanel,
                        ),
                      ),
                      Expanded(
                        child: ui.FilledButton(
                          onPressed: _savePanel,
                          child: Text(tr("应用面板设置")),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ui.TextButton(
                    onPressed: _resetPanel,
                    child: Text(tr("恢复自动读取路由器面板配置")),
                  ),
                ],
              ),

              // 2. Live Core Switches (when connected)
              if (ctrl.mihomoConnected) ...[
                const SizedBox(height: 16),
                SheetSectionCard(
                  title: tr("内核实时开关 (立即生效)"),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  children: [
                    _SwitchItem(
                      label: tr("允许局域网连接 (allow-lan)"),
                      value: cfg.allowLan,
                      onChanged: (v) async {
                        final res = await ctrl.patchCoreConfig({
                          'allow-lan': v,
                        }, v ? tr("已开启局域网代理") : tr("已关闭局域网代理"));
                        if (context.mounted) showActionToast(context, res);
                      },
                    ),
                    const ui.Divider(height: 1),
                    _SwitchItem(
                      label: tr("内核 IPv6 开关"),
                      value: cfg.ipv6,
                      onChanged: (v) async {
                        final res = await ctrl.patchCoreConfig({
                          'ipv6': v,
                        }, v ? tr("已开启内核 IPv6") : tr("已关闭内核 IPv6"));
                        if (context.mounted) showActionToast(context, res);
                      },
                    ),
                    const ui.Divider(height: 1),
                    _SwitchItem(
                      label: tr("域名嗅探 (Sniffing)"),
                      value: cfg.sniffing,
                      onChanged: (v) async {
                        final res = await ctrl.patchCoreConfig({
                          'sniffing': v,
                        }, v ? tr("已开启域名嗅探") : tr("已关闭域名嗅探"));
                        if (context.mounted) showActionToast(context, res);
                      },
                    ),
                  ],
                ),
              ],

              // 3. OpenClash Plugin UCI Settings
              const SizedBox(height: 16),
              SheetSectionCard(
                title: tr("OpenClash 插件配置 (/etc/config/openclash)"),
                padding: const EdgeInsets.all(16),
                children: [
                  SheetFieldLabel(tr("代理运行模式 (en_mode)")),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final item in _enModes)
                        FlClashFilterPill(
                          label: item.$2,
                          selected: _enMode == item.$1,
                          onTap: () => setState(() => _enMode = item.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetFieldLabel(tr("默认出站模式")),
                  ui.SegmentedControl<String>(
                    value: _operationMode,
                    onChanged: (v) => setState(() => _operationMode = v),
                    segments: [
                      ('rule', tr("规则")),
                      ('global', tr("全局")),
                      ('direct', tr("直连")),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _SwitchItem(
                    label: tr("启用 Meta (Mihomo) 内核"),
                    value: _enableMetaCore,
                    onChanged: (v) => setState(() => _enableMetaCore = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("启用 UDP 流量代理"),
                    value: _enableUdpProxy,
                    onChanged: (v) => setState(() => _enableUdpProxy = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("启用 IPv6 流量代理"),
                    value: _ipv6Enable,
                    onChanged: (v) => setState(() => _ipv6Enable = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("允许 IPv6 DNS 解析"),
                    value: _ipv6Dns,
                    onChanged: (v) => setState(() => _ipv6Dns = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("禁用 UDP QUIC（推荐）"),
                    value: _disableQuic,
                    onChanged: (v) => setState(() => _disableQuic = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("启用 TCP 并发连接"),
                    value: _tcpConcurrent,
                    onChanged: (v) => setState(() => _tcpConcurrent = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("小闪存模式 (Small Flash)"),
                    value: _smallFlash,
                    onChanged: (v) => setState(() => _smallFlash = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("启用自定义上游 DNS"),
                    value: _customDns,
                    onChanged: (v) => setState(() => _customDns = v),
                  ),
                  const ui.Divider(height: 1),
                  _SwitchItem(
                    label: tr("仅允许内网访问代理端口"),
                    value: _intranetAllowed,
                    onChanged: (v) => setState(() => _intranetAllowed = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("控制端口")),
                            ui.TextField(
                              controller: _uciCnPort,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("控制面板密码")),
                            ui.TextField(
                              controller: _uciDashSecret,
                              decoration: ui.InputDecoration(
                                hintText: tr("留空则无密码"),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("Mixed 端口")),
                            ui.TextField(
                              controller: _uciMixedPort,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("HTTP 端口")),
                            ui.TextField(
                              controller: _uciHttpPort,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("SOCKS 端口")),
                            ui.TextField(
                              controller: _uciSocksPort,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: ui.TonalButton(
                          label: _savingUci ? tr("保存中…") : tr("仅保存"),
                          size: ui.TonalButtonSize.section,
                          onPressed: _savingUci
                              ? null
                              : () => _saveUci(restart: false),
                        ),
                      ),
                      Expanded(
                        child: ui.FilledButton(
                          onPressed: _savingUci
                              ? null
                              : () => _saveUci(restart: true),
                          child: Text(_savingUci ? tr("应用中…") : tr("保存并重启")),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

// ==================== Shared Compact Sheet Sub-Widgets ====================

class _SwitchItem extends StatelessWidget {
  const _SwitchItem({
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(label, style: ui.AppTextStyle.subheadline.of(context)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          ui.Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.glyph,
    required this.label,
    required this.subtitle,
    required this.onTap,
    this.busy = false,
    this.enabled = true,
    this.danger = false,
  });

  final ui.Glyph glyph;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final bool busy;
  final bool enabled;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final fg = danger ? cs.destructive : cs.onSurface;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: ui.PressRegion(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            spacing: 12,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: ShapeDecoration(
                  color: danger
                      ? cs.errorContainer
                      : ui.SurfaceLevel.inset.colorOf(cs),
                  shape: ui.AppShape.all(11),
                ),
                alignment: Alignment.center,
                child: busy
                    ? const ui.ActivityIndicator(size: 16)
                    : ui.GlyphIcon(
                        glyph,
                        size: 18,
                        color: danger ? cs.onErrorContainer : cs.primary,
                      ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      label,
                      style: ui.AppTextStyle.subheadline
                          .of(context, emphasized: true)
                          .copyWith(color: fg),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              ui.GlyphIcon(
                ui.Glyphs.chevronForward,
                size: 15,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatDate(DateTime dt) {
  return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

String _formatRelativeTime(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60) return tr("刚刚");
  if (diff.inMinutes < 60) return tr("{0} 分钟前", [diff.inMinutes]);
  if (diff.inHours < 24) return tr("{0} 小时前", [diff.inHours]);
  if (diff.inDays < 30) return tr("{0} 天前", [diff.inDays]);
  return '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}

/// FlClash Screenshot-2 style capsule pill chip (`PROXY`, filters, etc.).
class FlClashFilterPill extends StatelessWidget {
  const FlClashFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
    this.leading,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final fill = selected ? cs.primary : ui.SurfaceLevel.card.colorOf(cs);
    final fg = selected ? cs.onPrimary : cs.onSurface;
    return ui.ElasticPress(
      child: ui.PressSurface(
        fill: fill,
        shape: ui.AppShape.full,
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              ?leading,
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: fg),
              ),
              if (badge != null && badge!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: ShapeDecoration(
                    color: selected
                        ? cs.onPrimary.withValues(alpha: 0.2)
                        : ui.SurfaceLevel.inset.colorOf(cs),
                    shape: ui.AppShape.full,
                  ),
                  child: Text(
                    badge!,
                    style: ui.AppTextStyle.caption2
                        .of(context, emphasized: true)
                        .toTabular
                        .copyWith(
                          color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                        ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
