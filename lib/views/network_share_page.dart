import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/models.dart';
import '../data/app_logger.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

/// Native OpenWrt Network Share (Samba4 / ksmbd / Samba) management page.
///
/// Mirrors OpenWrt LuCI `luci-app-samba4` / `luci-app-ksmbd` directly via
/// `/ubus` UCI + `rc.init`, presented with clean Prism UI hero & cards.
class NetworkSharePage extends StatefulWidget {
  const NetworkSharePage({super.key, required this.store});

  final RouterStore store;

  @override
  State<NetworkSharePage> createState() => _NetworkSharePageState();
}

class _NetworkSharePageState extends State<NetworkSharePage> {
  final TextEditingController _workgroupCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _ifaceCtrl = TextEditingController();
  bool _allowLegacy = false;
  bool _dirty = false;
  bool _hydrating = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    AppLogger.instance.event('share.page.open');
    _workgroupCtrl.addListener(_markDirty);
    _descCtrl.addListener(_markDirty);
    _ifaceCtrl.addListener(_markDirty);
    _syncGlobalsFromState(widget.store.networkShare);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    AppLogger.instance.event('share.page.close');
    _workgroupCtrl.removeListener(_markDirty);
    _descCtrl.removeListener(_markDirty);
    _ifaceCtrl.removeListener(_markDirty);
    _workgroupCtrl.dispose();
    _descCtrl.dispose();
    _ifaceCtrl.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (_hydrating) return;
    _dirty = true;
  }

  void _syncGlobalsFromState(NetworkShareState ns, {bool force = false}) {
    if (!force && _dirty) return;
    _hydrating = true;
    try {
      _workgroupCtrl.text = ns.workgroup;
      _descCtrl.text = ns.description;
      _ifaceCtrl.text = ns.interfaceName;
      _allowLegacy = ns.allowLegacyProtocols;
      _dirty = false;
    } finally {
      _hydrating = false;
    }
  }

  Future<void> _refresh() async {
    await widget.store.refreshApps(showIndicator: true);
    if (!mounted) return;
    setState(() {
      _syncGlobalsFromState(widget.store.networkShare);
    });
  }

  Future<void> _control(String action) async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    final res = await widget.store.controlNetworkShare(action);
    if (!mounted) return;
    setState(() => _busy = false);
    showActionToast(context, res);
  }

  Future<void> _saveGlobals() async {
    dismissKeyboardFocus();
    setState(() => _busy = true);
    final res = await widget.store.saveNetworkShareGlobals(
      workgroup: _workgroupCtrl.text.trim().isEmpty
          ? 'WORKGROUP'
          : _workgroupCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      interfaceName: _ifaceCtrl.text.trim(),
      allowLegacyProtocols: _allowLegacy,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res.ok) {
        _syncGlobalsFromState(widget.store.networkShare, force: true);
      }
    });
    showActionToast(context, res);
  }

  Future<void> _openShareEditor([NetworkShareItem? item]) async {
    dismissKeyboardFocus();
    await ui.showSnapSheet<void>(
      context,
      builder: (_, _) => _ShareItemEditorSheet(
        store: widget.store,
        initial: item,
      ),
    );
  }

  Future<void> _deleteShare(NetworkShareItem item) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("删除共享目录"),
      message: tr("确定移除共享目录「{0}」吗？\n不会删除磁盘上的实际文件。", [item.name.isEmpty ? item.path : item.name]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final res = await widget.store.deleteNetworkShareItem(
      item.section,
      item.name.isEmpty ? item.path : item.name,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    showActionToast(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final store = widget.store;
    final hostIp = store.activeProfile?.cleanHost ??
        store.host.replaceFirst(RegExp(r'^https?://'), '');

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("网络共享")),
        loading: store.busyNotifier,
        pillActions: [
          ui.IconButton(
            tooltip: tr("添加共享目录"),
            onPressed: _busy ? null : () => _openShareEditor(),
            icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
          ),
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () => unawaited(_refresh()),
          ),
        ],
      ),
      body: Builder(
        builder: (bodyCtx) {
          final topPad = MediaQuery.paddingOf(bodyCtx).top + 8;
          final bottomPad = MediaQuery.paddingOf(bodyCtx).bottom + 28;
          return ListenableBuilder(
            listenable: store.appsRevision,
            builder: (context, _) {
              final ns = store.networkShare;
              return ui.FilledInputTheme(
                borderRadius: ui.AppRadius.all(14),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, topPad, 16, bottomPad),
                  children: [
                    // 1. Hero Status Card
                    DashboardCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 14,
                        children: [
                          Row(
                            spacing: 14,
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: ShapeDecoration(
                                  color: const Color(0xFF10B981).withValues(
                                    alpha: 0.16,
                                  ),
                                  shape: ui.AppShape.all(16),
                                ),
                                alignment: Alignment.center,
                                child: const ui.GlyphIcon(
                                  AppIcons.folderShare,
                                  size: 24,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 4,
                                  children: [
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          tr("SMB 文件共享"),
                                          style: ui.AppTextStyle.headline.of(
                                            context,
                                          ),
                                        ),
                                        StatusPill(
                                          label: ns.backend.label,
                                          tone: StatusTone.info,
                                          compact: true,
                                        ),
                                        StatusPill(
                                          label: ns.running ? tr("运行中") : tr("已停止"),
                                          tone: ns.running
                                              ? StatusTone.success
                                              : StatusTone.muted,
                                          showDot: true,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                    Text(
                                      tr("工作组 {0} · {1} 个共享目录", [ns.workgroup, ns.shares.length]),
                                      style: ui.AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          // Quick copy SMB address row
                          DashboardBlock(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 2,
                                    children: [
                                      Text(
                                        tr("局域网访问地址"),
                                        style: ui.AppTextStyle.caption2
                                            .of(context)
                                            .copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                      ),
                                      Text(
                                        'smb://$hostIp   (\\\\$hostIp)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ui.AppTextStyle.caption1
                                            .of(context, emphasized: true)
                                            .toTabular,
                                      ),
                                    ],
                                  ),
                                ),
                                ui.TonalButton(
                                  label: tr("复制"),
                                  glyph: AppIcons.copy,
                                  size: ui.TonalButtonSize.compact,
                                  onPressed: () => copyWithToast(
                                    context,
                                    tr("SMB 地址"),
                                    'smb://$hostIp',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                child: ui.FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _control(
                                          ns.running ? 'stop' : 'start',
                                        ),
                                  child: Text(
                                    _busy
                                        ? tr("处理中…")
                                        : (ns.running ? tr("停止共享服务") : tr("启动共享服务")),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: ui.TonalButton(
                                  label: tr("重启服务"),
                                  glyph: AppIcons.refresh,
                                  size: ui.TonalButtonSize.section,
                                  onPressed: _busy
                                      ? null
                                      : () => _control('restart'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 2. Shared Directories
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr("共享目录 ({0})", [ns.shares.length]),
                            style: ui.AppTextStyle.headline.of(context),
                          ),
                        ),
                        ui.TonalButton(
                          label: tr("添加目录"),
                          glyph: AppIcons.plus,
                          size: ui.TonalButtonSize.compact,
                          onPressed: _busy ? null : () => _openShareEditor(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (ns.shares.isEmpty)
                      DashboardCard(
                        padding: const EdgeInsets.symmetric(
                          vertical: 28,
                          horizontal: 20,
                        ),
                        child: Column(
                          spacing: 10,
                          children: [
                            ui.GlyphIcon(
                              AppIcons.folderShare,
                              size: 28,
                              color: cs.onSurfaceVariant,
                            ),
                            Text(
                              tr("暂未配置共享目录"),
                              style: ui.AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            Text(
                              tr("点击“添加目录”即可将挂载的 U 盘或硬盘路径共享给局域网设备"),
                              textAlign: TextAlign.center,
                              style: ui.AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                            ui.FilledButton(
                              onPressed: _busy ? null : () => _openShareEditor(),
                              child: Text(tr("+ 添加共享目录")),
                            ),
                          ],
                        ),
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          for (final s in ns.shares)
                            DashboardCard(
                              radius: 20,
                              padding: const EdgeInsets.all(14),
                              onPressed: () => _openShareEditor(s),
                              child: Row(
                                spacing: 10,
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: ShapeDecoration(
                                      color: cs.primaryContainer.withValues(
                                        alpha: 0.65,
                                      ),
                                      shape: ui.AppShape.all(13),
                                    ),
                                    alignment: Alignment.center,
                                    child: ui.GlyphIcon(
                                      AppIcons.folderShare,
                                      size: 20,
                                      color: cs.onPrimaryContainer,
                                    ),
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      spacing: 4,
                                      children: [
                                        Row(
                                          spacing: 6,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                s.name.isEmpty
                                                    ? s.section
                                                    : s.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: ui
                                                    .AppTextStyle.subheadline
                                                    .of(
                                                      context,
                                                      emphasized: true,
                                                    ),
                                              ),
                                            ),
                                            StatusPill(
                                              label: s.readOnly ? tr("只读") : tr("可读写"),
                                              tone: s.readOnly
                                                  ? StatusTone.warning
                                                  : StatusTone.success,
                                              compact: true,
                                            ),
                                            if (s.guestOk)
                                              StatusPill(
                                                label: tr("匿名"),
                                                tone: StatusTone.info,
                                                compact: true,
                                              ),
                                            if (!s.browseable)
                                              StatusPill(
                                                label: tr("隐藏"),
                                                tone: StatusTone.muted,
                                                compact: true,
                                              ),
                                          ],
                                        ),
                                        Text(
                                          s.path.isEmpty ? tr("未指定路径") : s.path,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: ui.AppTextStyle.caption1
                                              .of(context)
                                              .copyWith(
                                                fontFamily: 'monospace',
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                        if (s.users.isNotEmpty)
                                          Text(
                                            tr("允许用户：{0}", [s.users]),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ui.AppTextStyle.caption2
                                                .of(context)
                                                .copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  RowIconButton(
                                    key: ValueKey(s.section),
                                    tooltip: tr("删除目录"),
                                    enabled: !_busy,
                                    onPressed: () => _deleteShare(s),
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
                      ),
                    const SizedBox(height: 16),

                    // 3. Global Settings
                    SheetSectionCard(
                      title: tr("常规全局设置"),
                      children: [
                        SheetFieldLabel(tr("工作组 (Workgroup)")),
                        ui.TextField(
                          controller: _workgroupCtrl,
                          decoration: const ui.InputDecoration(
                            hintText: 'WORKGROUP',
                          ),
                        ),
                        const SizedBox(height: 10),
                        SheetFieldLabel(tr("服务器描述")),
                        ui.TextField(
                          controller: _descCtrl,
                          decoration: const ui.InputDecoration(
                            hintText: 'OpenWrt Network Share',
                          ),
                        ),
                        const SizedBox(height: 10),
                        SheetFieldLabel(tr("监听接口（空格分隔，如 lan）")),
                        ui.TextField(
                          controller: _ifaceCtrl,
                          decoration: const ui.InputDecoration(hintText: 'lan'),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final preset in const ['lan', 'lan wg0', ''])
                              ui.Chip(
                                label: preset.isEmpty ? tr("全部接口") : preset,
                                selected: _ifaceCtrl.text.trim() == preset,
                                onPressed: () => setState(() {
                                  _dirty = true;
                                  _ifaceCtrl.text = preset;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const ui.Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(tr("允许旧版协议 (SMBv1)")),
                                    Text(
                                      tr("仅老旧电视/播放器无法连接时开启"),
                                      style: ui.AppTextStyle.caption2
                                          .of(context)
                                          .copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              ui.Switch(
                                value: _allowLegacy,
                                onChanged: (v) => setState(() {
                                  _dirty = true;
                                  _allowLegacy = v;
                                }),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        ui.FilledButton(
                          onPressed: _busy ? null : _saveGlobals,
                          child: Text(_busy ? tr("保存中…") : tr("保存并重载共享服务")),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ShareItemEditorSheet extends StatefulWidget {
  const _ShareItemEditorSheet({required this.store, this.initial});

  final RouterStore store;
  final NetworkShareItem? initial;

  @override
  State<_ShareItemEditorSheet> createState() => _ShareItemEditorSheetState();
}

class _ShareItemEditorSheetState extends State<_ShareItemEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _pathCtrl;
  late final TextEditingController _usersCtrl;
  late final TextEditingController _createMaskCtrl;
  late final TextEditingController _dirMaskCtrl;
  late bool _readOnly;
  late bool _guestOk;
  late bool _browseable;
  late bool _forceRoot;
  late bool _inheritOwner;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final item =
        widget.initial ??
        const NetworkShareItem(section: '', name: '', path: '');
    _nameCtrl = TextEditingController(text: item.name);
    _pathCtrl = TextEditingController(
      text: item.path.isEmpty ? '/mnt' : item.path,
    );
    _usersCtrl = TextEditingController(text: item.users);
    _createMaskCtrl = TextEditingController(text: item.createMask);
    _dirMaskCtrl = TextEditingController(text: item.dirMask);
    _readOnly = item.readOnly;
    _guestOk = item.guestOk;
    _browseable = item.browseable;
    _forceRoot = item.forceRoot;
    _inheritOwner = item.inheritOwner;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pathCtrl.dispose();
    _usersCtrl.dispose();
    _createMaskCtrl.dispose();
    _dirMaskCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    final name = _nameCtrl.text.trim();
    final path = _pathCtrl.text.trim();
    if (name.isEmpty || path.isEmpty) {
      showToast(context, tr("共享名称和路径均不能为空"), level: ui.BannerLevel.warning);
      return;
    }
    setState(() => _saving = true);
    final base =
        widget.initial ??
        const NetworkShareItem(section: '', name: '', path: '');
    final res = await widget.store.saveNetworkShareItem(
      base.copyWith(
        name: name,
        path: path,
        users: _usersCtrl.text.trim(),
        readOnly: _readOnly,
        guestOk: _guestOk,
        browseable: _browseable,
        forceRoot: _forceRoot,
        inheritOwner: _inheritOwner,
        createMask: _createMaskCtrl.text.trim().isEmpty
            ? '0666'
            : _createMaskCtrl.text.trim(),
        dirMask: _dirMaskCtrl.text.trim().isEmpty
            ? '0777'
            : _dirMaskCtrl.text.trim(),
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    showActionToast(context, res);
    if (res.ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final quickPaths = <String>{
      '/mnt',
      for (final m in widget.store.packageMounts)
        if (m.mount.startsWith('/mnt') || m.mount.startsWith('/opt')) m.mount,
    }.toList();

    return FlClashSheetScaffold(
      title: widget.initial == null ? tr("添加共享目录") : tr("编辑共享目录"),
      accentAction: GlassCircleButton(
        tooltip: tr("保存共享目录"),
        isSelected: true,
        onPressed: _saving ? null : _save,
        icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
      ),
      children: [
        ui.FilledInputTheme(
          borderRadius: ui.AppRadius.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SheetSectionCard(
                title: tr("目录信息"),
                children: [
                  SheetFieldLabel(tr("共享名称")),
                  ui.TextField(
                    controller: _nameCtrl,
                    decoration: ui.InputDecoration(
                      hintText: tr("例如：NAS / USB / Movies"),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SheetFieldLabel(tr("路由器挂载路径")),
                  ui.TextField(
                    controller: _pathCtrl,
                    decoration: const ui.InputDecoration(
                      hintText: '/mnt/sda1',
                    ),
                  ),
                  if (quickPaths.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final p in quickPaths.take(6))
                          ui.Chip(
                            label: p,
                            selected: _pathCtrl.text.trim() == p,
                            onPressed: () => setState(() => _pathCtrl.text = p),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  SheetFieldLabel(tr("允许访问用户（可选，留空不限制）")),
                  ui.TextField(
                    controller: _usersCtrl,
                    decoration: ui.InputDecoration(
                      hintText: tr("如 root（多个用户以空格分隔）"),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              SheetSectionCard(
                title: tr("访问权限"),
                children: [
                  _ShareSwitchRow(
                    label: tr("只读模式 (Read Only)"),
                    value: _readOnly,
                    onChanged: (v) => setState(() => _readOnly = v),
                  ),
                  const ui.Divider(height: 1),
                  _ShareSwitchRow(
                    label: tr("允许匿名访问 (Guest OK)"),
                    value: _guestOk,
                    onChanged: (v) => setState(() => _guestOk = v),
                  ),
                  const ui.Divider(height: 1),
                  _ShareSwitchRow(
                    label: tr("在网络邻居可见 (Browseable)"),
                    value: _browseable,
                    onChanged: (v) => setState(() => _browseable = v),
                  ),
                  const ui.Divider(height: 1),
                  _ShareSwitchRow(
                    label: tr("强制 Root 权限 (Force Root)"),
                    value: _forceRoot,
                    onChanged: (v) => setState(() => _forceRoot = v),
                  ),
                  const ui.Divider(height: 1),
                  _ShareSwitchRow(
                    label: tr("继承所有者 (Inherit Owner)"),
                    value: _inheritOwner,
                    onChanged: (v) => setState(() => _inheritOwner = v),
                  ),
                ],
              ),
              SheetSectionCard(
                title: tr("文件权限掩码"),
                children: [
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SheetFieldLabel(tr("文件掩码")),
                            ui.TextField(controller: _createMaskCtrl),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SheetFieldLabel(tr("目录掩码")),
                            ui.TextField(controller: _dirMaskCtrl),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
              SizedBox(
                height: 48,
                child: ui.FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? tr("保存中…") : tr("保存共享目录")),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ShareSwitchRow extends StatelessWidget {
  const _ShareSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          ui.Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
