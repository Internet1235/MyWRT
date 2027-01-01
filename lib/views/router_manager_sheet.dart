import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/models.dart';
import '../data/router_store.dart';
import '../data/ssh_service.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

/// Opens FlClash-style elevated bottom sheet to switch between saved routers,
/// edit credentials/SSH keys, test uBus/SSH connectivity, and add new routers
/// without logging out of the currently connected router.
Future<void> showRouterManagerSheet(BuildContext context, RouterStore store) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    nativePresentation: true,
    builder: (_, _) => ui.NestedPagedSheet(
      builder: (_) => _RouterListPage(store: store),
    ),
  );
}

Future<void> showTerminalEditor(BuildContext context, RouterStore store) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) => _RouterProfileEditorPage(
      store: store,
      initial: store.terminalProfile,
      terminalOnly: true,
    ),
  );
}

class _RouterListPage extends StatefulWidget {
  const _RouterListPage({required this.store});

  final RouterStore store;

  @override
  State<_RouterListPage> createState() => _RouterListPageState();
}

class _RouterListPageState extends State<_RouterListPage> {
  late final Listenable _listenable;
  bool _managing = false;

  @override
  void initState() {
    super.initState();
    _listenable = Listenable.merge([
      widget.store.profilesRevision,
      widget.store.snapshotRevision,
      widget.store.busyNotifier,
    ]);
  }

  void _openEditor(BuildContext context, RouterProfile? initial) {
    Navigator.of(context).push(
      ui.PagedSheetRoute<void>(
        builder: (_) => _RouterProfileEditorPage(
          store: widget.store,
          initial: initial,
        ),
      ),
    );
  }

  Future<void> _switchTo(BuildContext context, RouterProfile profile) async {
    dismissKeyboardFocus();
    final sheetNav = Navigator.of(context, rootNavigator: true);
    final res = await widget.store.switchRouterProfile(profile);
    if (!context.mounted) return;
    if (res.ok) {
      sheetNav.maybePop();
    }
    showActionToast(context, res);
  }

  Future<void> _addDemoRouter(BuildContext context) async {
    dismissKeyboardFocus();
    final demo = await widget.store.addDemoRouterProfile();
    if (!context.mounted) return;
    showToast(
      context,
      tr("已添加 {0}，点击即可切换体验全部模拟功能", [demo.name]),
      level: ui.BannerLevel.success,
    );
  }

  Future<void> _deleteInManageMode(
    BuildContext context,
    RouterProfile profile,
  ) async {
    final store = widget.store;
    if (store.routerProfiles.length <= 1) {
      showToast(context, tr("至少需要保留一个路由器配置"), level: ui.BannerLevel.info);
      return;
    }
    if (profile.id == store.activeProfileId) {
      showToast(context, tr("请先切换到其他路由器再删除当前项"), level: ui.BannerLevel.info);
      return;
    }
    final label = profile.name.trim().isNotEmpty
        ? profile.name.trim()
        : profile.displayAddress;
    final confirmed = await showConfirmDialog(
      context,
      title: tr("删除路由器配置"),
      message: tr("确定移除 {0}？", [label]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final res = await store.deleteRouterProfile(profile.id);
    if (!context.mounted) return;
    showActionToast(context, res);
  }

  String _hostnameFor(RouterProfile profile, String activeId) {
    final store = widget.store;
    if (profile.id == activeId) {
      if (store.snapshot?.board.model.trim().isNotEmpty == true) {
        return store.snapshot!.board.model.trim();
      }
      return store.snapshot?.board.hostname ?? '';
    }
    return profile.routerModel;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final cs = context.colorScheme;
        final profiles = store.routerProfiles;
        final activeId = store.activeProfileId;

        if (_managing) {
          return FlClashSheetScaffold(
            title: tr("管理路由器"),
            loading: store.busyNotifier,
            accentAction: GlassCircleButton(
              tooltip: tr("完成"),
              isSelected: true,
              onPressed: () => setState(() => _managing = false),
              icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
            ),
            body: Builder(
              builder: (context) {
                final bottomPad = MediaQuery.paddingOf(context).bottom;
                return CustomScrollView(
                  primary: true,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        sheetBodyTopInset(context),
                        16,
                        10,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          tr("按住左侧手柄拖动排序，点击右侧图标删除"),
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad + 20),
                      sliver: SliverReorderableList(
                        itemCount: profiles.length,
                        onReorderItem: (oldIndex, newIndex) {
                          HapticFeedback.lightImpact();
                          unawaited(
                            store.reorderRouterProfiles(oldIndex, newIndex),
                          );
                        },
                        proxyDecorator: (child, index, animation) {
                          return AnimatedBuilder(
                            animation: animation,
                            builder: (context, _) {
                              final t = Curves.easeOutCubic.transform(
                                animation.value,
                              );
                              return Transform.scale(
                                scale: 1.0 + 0.02 * t,
                                child: child,
                              );
                            },
                          );
                        },
                        itemBuilder: (context, index) {
                          final profile = profiles[index];
                          final isActive = profile.id == activeId;
                          return KeyedSubtree(
                            key: ValueKey(profile.id),
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _RouterProfileTile(
                                profile: profile,
                                isActive: isActive,
                                busy: store.busyNotifier.value,
                                hostname: _hostnameFor(profile, activeId),
                                managing: true,
                                reorderIndex: index,
                                canDelete:
                                    !isActive && profiles.length > 1,
                                onTap: () {},
                                onEdit: () {},
                                onDelete: () =>
                                    _deleteInManageMode(context, profile),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        }

        return FlClashSheetScaffold(
          title: tr("路由器列表"),
          loading: store.busyNotifier,
          pillActions: [
            ui.IconButton(
              tooltip: tr("添加路由器"),
              onPressed: () => _openEditor(context, null),
              icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
            ),
          ],
          fuseMenuInPill: true,
          menuGlyph: AppIcons.listLines,
          menuTooltip: tr("管理"),
          menuItemsBuilder: () => [
            ui.PopupMenuItem(
              label: tr("管理"),
              glyph: AppIcons.edit,
              onPressed: () {
                if (mounted) setState(() => _managing = true);
              },
            ),
            ui.PopupMenuItem(
              label: tr("测试模式"),
              glyph: AppIcons.flask,
              section: const ui.PopupMenuSection(),
              onPressed: () => unawaited(_addDemoRouter(context)),
            ),
          ],
          children: [
            for (final profile in profiles) ...[
              _RouterProfileTile(
                profile: profile,
                isActive: profile.id == activeId,
                busy: store.busyNotifier.value,
                hostname: _hostnameFor(profile, activeId),
                onTap: () => _switchTo(context, profile),
                onEdit: () => _openEditor(context, profile),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            DashboardBlock(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              onPressed: () => _openEditor(context, null),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  ui.GlyphIcon(AppIcons.plus, size: 18, color: cs.primary),
                  Text(
                    tr("添加新路由器"),
                    style: ui.AppTextStyle.body
                        .of(context, emphasized: true)
                        .copyWith(color: cs.primary),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RouterProfileTile extends StatelessWidget {
  const _RouterProfileTile({
    required this.profile,
    required this.isActive,
    required this.busy,
    required this.hostname,
    required this.onTap,
    required this.onEdit,
    this.managing = false,
    this.reorderIndex = 0,
    this.canDelete = false,
    this.onDelete,
  });

  final RouterProfile profile;
  final bool isActive;
  final bool busy;
  final String hostname;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final bool managing;
  final int reorderIndex;
  final bool canDelete;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final accent = Color(profile.colorArgb);
    final title = profile.name.trim().isNotEmpty
        ? profile.name.trim()
        : (hostname.isNotEmpty ? hostname : profile.displayAddress);
    final routerNameLabel = hostname.trim().isNotEmpty
        ? hostname.trim()
        : (profile.routerModel.trim().isNotEmpty
              ? profile.routerModel.trim()
              : profile.displayAddress);
    final subtitleText = profile.isDemo
        ? tr("本地模拟路由器 · 支持全部功能体验")
        : (routerNameLabel == title ? profile.displayAddress : routerNameLabel);

    final identityRow = Row(
      spacing: 12,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: ShapeDecoration(
            color: accent.withValues(alpha: 0.16),
            shape: ui.AppShape.all(14),
          ),
          child: Center(
            child: ui.GlyphIcon(
              AppIcons.forRouterLogo(profile.logoKey),
              size: 22,
              color: accent,
            ),
          ),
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
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.headline.of(context),
                    ),
                  ),
                  if (profile.isDemo)
                    StatusPill(
                      label: tr("测试"),
                      color: accent,
                      compact: true,
                    ),
                  if (isActive)
                    StatusPill(
                      label: tr("当前"),
                      color: cs.success,
                      compact: true,
                    ),
                ],
              ),
              Text(
                subtitleText,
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
      ],
    );

    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: ui.AppShape.all(22),
        color: isActive
            ? accent.withValues(alpha: 0.10)
            : ui.SurfaceLevel.card.colorOf(cs),
        shadows: cs.brightness == Brightness.dark ? null : DashboardShadows.e1,
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: isActive
              ? Border.all(color: accent.withValues(alpha: 0.55), width: 1.4)
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(managing ? 8 : 14, 12, 10, 12),
          child: Row(
            spacing: managing ? 8 : 12,
            children: [
              if (managing)
                ReorderableDragStartListener(
                  index: reorderIndex,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    child: ui.GlyphIcon(
                      AppIcons.dragHandle,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              Expanded(
                child: managing
                    ? identityRow
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: busy ? null : onTap,
                        child: identityRow,
                      ),
              ),
              if (managing)
                ui.IconButton(
                  tooltip: canDelete ? tr("删除路由器") : tr("无法删除当前项"),
                  onPressed: onDelete,
                  icon: ui.GlyphIcon(
                    AppIcons.trash,
                    size: 18,
                    color: canDelete
                        ? cs.destructive
                        : cs.onSurfaceVariant.withValues(alpha: 0.38),
                  ),
                )
              else
                ui.IconButton(
                  tooltip: tr("编辑路由器"),
                  onPressed: onEdit,
                  icon: const ui.GlyphIcon(AppIcons.edit, size: 18),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouterProfileEditorPage extends StatefulWidget {
  const _RouterProfileEditorPage({
    required this.store,
    this.initial,
    this.terminalOnly = false,
  });

  final RouterStore store;
  final RouterProfile? initial;
  final bool terminalOnly;

  @override
  State<_RouterProfileEditorPage> createState() =>
      _RouterProfileEditorPageState();
}

class _RouterProfileEditorPageState extends State<_RouterProfileEditorPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _sshPortCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _passphraseCtrl;

  late bool _useHttps;
  late SshAuthMode _sshAuthMode;
  late String _logoKey;
  late int _colorArgb;
  late String _tlsCertSha256;
  late String _sshHostKeySha256;

  late final int _sessionGen;
  bool _testing = false;
  bool _saving = false;
  bool _resettingDemo = false;
  RouterConnectionTestResult? _testResult;

  bool get _isEditing => widget.initial != null;
  bool get _isDemo => widget.initial?.isDemo == true;
  bool get _isCurrentActive =>
      widget.initial != null &&
      widget.initial!.id == widget.store.activeProfileId;

  @override
  void initState() {
    super.initState();
    _sessionGen = widget.store.sessionGen;
    final init = widget.initial;
    _useHttps = init?.useHttps ?? false;
    _sshAuthMode = init?.sshAuthMode ?? SshAuthMode.password;
    _logoKey = init?.logoKey ?? 'router';
    _colorArgb = init?.colorArgb ?? widget.store.seedArgb;
    _tlsCertSha256 = init?.tlsCertSha256 ?? '';
    _sshHostKeySha256 = init?.sshHostKeySha256 ?? '';
    _nameCtrl = TextEditingController(text: init?.name ?? '');
    _hostCtrl = TextEditingController(text: widget.terminalOnly ? init!.sshHost : init?.cleanHost ?? '10.0.0.1');
    _portCtrl = TextEditingController(
      text: '${init?.port ?? (_useHttps ? 443 : 80)}',
    );
    _sshPortCtrl = TextEditingController(text: '${init?.sshPort ?? 22}');
    _userCtrl = TextEditingController(text: init?.username ?? 'root');
    _passCtrl = TextEditingController(text: init?.password ?? '');
    _keyCtrl = TextEditingController(text: init?.sshPrivateKey ?? '');
    _passphraseCtrl = TextEditingController(text: init?.sshPassphrase ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _sshPortCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _keyCtrl.dispose();
    _passphraseCtrl.dispose();
    super.dispose();
  }

  RouterProfile _buildDraft() {
    final rawHost = _hostCtrl.text.trim();
    final cleanHost = RouterProfile(id: '', name: '', host: rawHost).cleanHost;
    final defaultPort = _useHttps ? 443 : 80;
    final parsedPort = int.tryParse(_portCtrl.text.trim()) ?? defaultPort;
    final parsedSshPort = int.tryParse(_sshPortCtrl.text.trim()) ?? 22;
    final hostChanged =
        widget.initial != null && widget.initial!.cleanHost != cleanHost;
    final tlsEndpointChanged = hostChanged || (widget.initial != null &&
        (widget.initial!.effectivePort != parsedPort.clamp(1,65535) ||
         widget.initial!.useHttps != _useHttps));
    final sshEndpointChanged = hostChanged || (widget.initial != null &&
        widget.initial!.sshPort != parsedSshPort.clamp(1,65535));
    return RouterProfile(
      id: widget.initial?.id ?? '',
      name: _nameCtrl.text.trim(),
      host: cleanHost,
      port: parsedPort.clamp(1, 65535),
      useHttps: _useHttps,
      sshPort: parsedSshPort.clamp(1, 65535),
      username: _userCtrl.text.trim().isEmpty ? 'root' : _userCtrl.text.trim(),
      password: _passCtrl.text,
      sshAuthMode: _sshAuthMode,
      sshPrivateKey: _keyCtrl.text.trim(),
      sshPassphrase: _passphraseCtrl.text,
      logoKey: _logoKey,
      colorArgb: _colorArgb,
      routerModel: widget.initial?.routerModel ?? '',
      tlsCertSha256: tlsEndpointChanged ? '' : _tlsCertSha256,
      sshHostKeySha256: sshEndpointChanged ? '' : _sshHostKeySha256,
      isDemo: widget.initial?.isDemo ?? false,
    );
  }

  Future<void> _importPrivateKeyFile() async {
    dismissKeyboardFocus();
    final picked = await widget.store.prefs.pickFile();
    if (picked == null) return;
    final copy = File(picked.path);
    try {
      if (!mounted) return;
      final text = await copy.readAsString();
      if (!mounted) return;
      _keyCtrl.text = text.trim();
      setState(() => _testResult = null);
      showToast(
        context,
        tr("已导入私钥文件 {0}", [picked.name]),
        level: ui.BannerLevel.success,
      );
    } catch (e) {
      if (mounted) {
        showToast(context, tr("读取私钥文件失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      try {
        await copy.delete();
      } on FileSystemException {
        // The OS may already have removed the temporary import.
      }
    }
  }

  Future<void> _runTest() async {
    dismissKeyboardFocus();
    final draft = _buildDraft();
    if (draft.cleanHost.isEmpty) {
      showToast(context, tr("请先填写路由器 IP 或域名"), level: ui.BannerLevel.error);
      return;
    }
    if (draft.sshAuthMode == SshAuthMode.privateKey) {
      final keyErr = SshService.validatePrivateKey(
        draft.sshPrivateKey,
        draft.sshPassphrase,
      );
      if (keyErr != null) {
        showToast(context, keyErr, level: ui.BannerLevel.error);
        return;
      }
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final res = await widget.store.testRouterProfile(draft);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = res;
    });
    if (!res.ubusOk) {
      maybeShowErrorCodeDialog(context, message: res.ubusMessage);
    }
  }

  Future<void> _save({required bool switchNow}) async {
    dismissKeyboardFocus();
    final draft = _buildDraft();
    if (draft.cleanHost.isEmpty) {
      showToast(context, tr("请输入路由器 IP 或域名"), level: ui.BannerLevel.error);
      return;
    }
    setState(() => _saving = true);
    if (switchNow) {
      final res = await widget.store.switchRouterProfile(draft);
      if (!mounted) return;
      setState(() => _saving = false);
      if (res.ok) {
        Navigator.of(context, rootNavigator: true).maybePop();
      }
      showActionToast(context, res);
      return;
    }

    try {
      await widget.store.saveRouterProfile(draft);
      if (!mounted) return;
      setState(() => _saving = false);
      Navigator.of(context).pop();
      showToast(context, tr("已保存路由器配置"), level: ui.BannerLevel.success);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, e.toString(), level: ui.BannerLevel.error);
    }
  }

  Future<void> _resetDemoState() async {
    final init = widget.initial;
    if (init == null || !init.isDemo || _resettingDemo) return;
    final confirmed = await showConfirmDialog(
      context,
      title: tr("重置模拟数据"),
      message: tr("将清除所有模拟开关、Wi-Fi、防火墙、软件包与 OpenClash 改动并恢复初始状态，是否继续？"),
      confirmLabel: tr("重置"),
    );
    if (!confirmed || !mounted) return;
    setState(() => _resettingDemo = true);
    final res = await widget.store.resetDemoRouterState(init.id);
    if (!mounted) return;
    setState(() => _resettingDemo = false);
    showActionToast(context, res);
  }

  Future<void> _deleteProfile() async {
    final init = widget.initial;
    if (init == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: tr("删除路由器配置"),
      message: tr("确定移除 {0}？", [init.name.isNotEmpty ? init.name : init.displayAddress]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final res = await widget.store.deleteRouterProfile(init.id);
    if (!mounted) return;
    if (res.ok) {
      Navigator.of(context).pop();
    }
    showActionToast(context, res);
  }

  List<Widget> _authFields(BuildContext context) {
    final cs = context.colorScheme;
    return [
      SheetFieldLabel(tr("SSH 登录方式")),
      ui.SegmentedControl<SshAuthMode>(
        value: _sshAuthMode,
        segments: [
          (SshAuthMode.password, tr("密码登录")),
          (SshAuthMode.privateKey, tr("私钥登录")),
        ],
        onChanged: (m) => setState(() {
          _sshAuthMode = m;
          _testResult = null;
        }),
      ),
      if (widget.terminalOnly && _sshAuthMode == SshAuthMode.password) ...[
        const SizedBox(height: 12),
        SheetFieldLabel(tr("SSH 密码")),
        ui.SecretTextFormField(controller: _passCtrl),
      ],
      if (_sshAuthMode == SshAuthMode.privateKey) ...[
        const SizedBox(height: 12),
        Row(
          spacing: 8,
          children: [
            Expanded(child: SheetFieldLabel(tr("SSH 私钥内容 (OpenSSH / PEM)"))),
            ui.TonalChip(
              label: tr("从文件导入"),
              color: cs.primaryContainer,
              foregroundColor: cs.onPrimaryContainer,
              onPressed: _importPrivateKeyFile,
            ),
          ],
        ),
        ui.TextField(
          controller: _keyCtrl,
          decoration: const ui.InputDecoration(
            hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
          ),
          minLines: 4,
          maxLines: 6,
        ),
        const SizedBox(height: 10),
        SheetFieldLabel(tr("私钥口令 Passphrase（无加密可留空）")),
        ui.SecretTextFormField(
          controller: _passphraseCtrl,
          decoration: ui.InputDecoration(hintText: tr("可选密钥解密口令")),
        ),
      ],
    ];
  }

  Future<void> _saveTerminal({bool reset = false}) async {
    if (_saving || widget.store.sessionGen != _sessionGen) return;
    dismissKeyboardFocus();
    RouterProfile? draft;
    if (!reset) {
      final port = int.tryParse(_sshPortCtrl.text.trim());
      final host = _hostCtrl.text.trim();
      final initial = widget.initial!;
      draft = _buildDraft();
      if (host.isEmpty ||
          host.contains(RegExp(r'[\s/@?#]')) ||
          draft.parsedHostPort.embeddedPort != null ||
          (host.contains(':') &&
              InternetAddress.tryParse(draft.sshHost) == null)) {
        showToast(context, tr("请填写 IP 或域名，端口单独填写"), level: ui.BannerLevel.warning);
        return;
      }
      if (port == null || port < 1 || port > 65535) {
        showToast(context, tr("SSH 端口范围为 1–65535"), level: ui.BannerLevel.warning);
        return;
      }
      if (draft.sshAuthMode == SshAuthMode.privateKey) {
        final error = SshService.validatePrivateKey(
          draft.sshPrivateKey,
          draft.sshPassphrase,
        );
        if (error != null) {
          showToast(context, error, level: ui.BannerLevel.warning);
          return;
        }
      }
      final sameServer =
          initial.sshHost == draft.sshHost && initial.sshPort == port;
      draft = draft.copyWith(
        host: draft.sshHost,
        sshHostKeySha256: sameServer ? initial.sshHostKeySha256 : '',
      );
    }
    setState(() => _saving = true);
    try {
      await widget.store.saveTerminalProfile(draft);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showToast(context, e.toString(), level: ui.BannerLevel.error);
      }
    }
  }

  Widget _terminalEditor() {
    return FlClashSheetScaffold(
      title: tr("SSH 连接设置"),
      accentAction: GlassCircleButton(
        tooltip: tr("保存"),
        icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
        onPressed: _saving ? null : _saveTerminal,
      ),
      children: [
        ui.FilledInputTheme(
          borderRadius: ui.AppRadius.all(14),
          child: SheetSectionCard(
            padding: const EdgeInsets.all(16),
            children: [
              SheetFieldLabel(tr("SSH 地址")),
              ui.TextField(
                controller: _hostCtrl,
                keyboardType: TextInputType.url,
                decoration: ui.InputDecoration(hintText: tr("IP 或域名")),
                onChanged: (value) {
                  if (value.trim() != widget.initial!.sshHost &&
                      _passCtrl.text == widget.initial!.password) {
                    _passCtrl.clear();
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SheetFieldLabel(tr("用户名")),
                        ui.TextField(
                          controller: _userCtrl,
                          decoration: const ui.InputDecoration(
                            hintText: 'root',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SheetFieldLabel(tr("SSH 端口")),
                        ui.TextField(
                          controller: _sshPortCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const ui.InputDecoration(hintText: '22'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ..._authFields(context),
            ],
          ),
        ),
        if (widget.initial!.id.startsWith('terminal:'))
          ui.TextButton(
            onPressed: _saving ? null : () => _saveTerminal(reset: true),
            child: Text(tr("恢复路由器默认连接")),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    if (widget.terminalOnly) return _terminalEditor();
    final selectedColor = Color(_colorArgb);

    return FlClashSheetScaffold(
      title: _isEditing ? tr("编辑路由器") : tr("添加路由器"),
      showBack: true,
      children: [
        SheetSectionCard(
          title: tr("外观与标识"),
          children: [
            SheetFieldLabel(tr("显示名称")),
            ui.TextField(
              controller: _nameCtrl,
              decoration: ui.InputDecoration(hintText: tr("例如：主路由 / 客厅 AP")),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 14),
            SheetFieldLabel(tr("Logo 样式")),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final choice in AppIcons.routerLogoChoices)
                  GestureDetector(
                    onTap: () => setState(() => _logoKey = choice.key),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: _logoKey == choice.key
                            ? selectedColor.withValues(alpha: 0.18)
                            : cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                        border: _logoKey == choice.key
                            ? Border.all(color: selectedColor, width: 1.4)
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          ui.GlyphIcon(
                            choice.glyph,
                            size: 16,
                            color: _logoKey == choice.key
                                ? selectedColor
                                : cs.onSurfaceVariant,
                          ),
                          Text(
                            choice.label,
                            style: ui.AppTextStyle.caption1.of(context),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SheetFieldLabel(tr("Logo 主题色")),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final argb in AppIcons.routerColorChoices)
                  GestureDetector(
                    onTap: () => setState(() => _colorArgb = argb),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Color(argb),
                        shape: BoxShape.circle,
                        border: _colorArgb == argb
                            ? Border.all(color: cs.onSurface, width: 2.5)
                            : null,
                      ),
                      child: _colorArgb == argb
                          ? const Center(
                              child: ui.GlyphIcon(
                                ui.Glyphs.check,
                                size: 15,
                                color: Color(0xFFFFFFFF),
                              ),
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
        ),
        const SizedBox(height: 14),
        if (_isDemo)
          SheetSectionCard(
            title: tr("测试模式说明"),
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Text(
                  tr("此路由器运行在本地离线模拟环境中，主页图表、终端管理、Wi-Fi、接口、防火墙、UPnP、软件包、Samba 共享、OpenClash 面板与 SSH 终端均可自由开关设置，不会影响任何真实网络设备。"),
                  style: ui.AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant, height: 1.45),
                ),
              ),
              ui.OutlinedButton(
                onPressed: (_saving || _resettingDemo) ? null : _resetDemoState,
                child: Text(_resettingDemo ? tr("重置中...") : tr("重置模拟数据")),
              ),
              const SizedBox(height: 10),
            ],
          )
        else
          SheetSectionCard(
            title: tr("连接设置"),
          children: [
            SheetFieldLabel(tr("连接协议")),
            ui.SegmentedControl<bool>(
              value: _useHttps,
              segments: const [
                (false, 'HTTP'),
                (true, 'HTTPS'),
              ],
              onChanged: (v) {
                setState(() {
                  _useHttps = v;
                  final currentPort = _portCtrl.text.trim();
                  if (v && currentPort == '80') _portCtrl.text = '443';
                  if (!v && currentPort == '443') _portCtrl.text = '80';
                  _testResult = null;
                });
              },
            ),
            const SizedBox(height: 12),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetFieldLabel(tr("IP / 域名")),
                      ui.TextField(
                        controller: _hostCtrl,
                        decoration: const ui.InputDecoration(hintText: '10.0.0.1'),
                        keyboardType: TextInputType.url,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetFieldLabel(tr("Web 端口")),
                      ui.TextField(
                        controller: _portCtrl,
                        decoration: ui.InputDecoration(
                          hintText: _useHttps ? '443' : '80',
                        ),
                        keyboardType: TextInputType.number,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetFieldLabel(tr("用户名")),
                      ui.TextField(
                        controller: _userCtrl,
                        decoration: const ui.InputDecoration(hintText: 'root'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetFieldLabel(tr("SSH 端口")),
                      ui.TextField(
                        controller: _sshPortCtrl,
                        decoration: const ui.InputDecoration(hintText: '22'),
                        keyboardType: TextInputType.number,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SheetFieldLabel(tr("路由器管理密码（uBus / SSH）")),
            ui.SecretTextFormField(
              controller: _passCtrl,
              decoration: ui.InputDecoration(hintText: tr("输入管理密码")),
            ),
            const SizedBox(height: 12),
            ..._authFields(context),
            if (_tlsCertSha256.isNotEmpty || _sshHostKeySha256.isNotEmpty) ...[
              const SizedBox(height: 12),
              DashboardBlock(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr("已信任安全指纹 (TOFU)"),
                            style: ui.AppTextStyle.caption1.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        ),
                        ui.TonalButton(
                          label: tr("重置指纹"),
                          size: ui.TonalButtonSize.compact,
                          onPressed: () async {
                            final id = widget.initial?.id ?? '';
                            if (id.isNotEmpty) {
                              await widget.store
                                  .clearProfileTrustedFingerprints(id);
                            }
                            if (!mounted) return;
                            setState(() {
                              _tlsCertSha256 = '';
                              _sshHostKeySha256 = '';
                              _testResult = null;
                            });
                            showToast(
                              this.context,
                              tr("已清除本地安全指纹，下次连接将重新记录"),
                              level: ui.BannerLevel.info,
                            );
                          },
                        ),
                      ],
                    ),
                    if (_tlsCertSha256.isNotEmpty)
                      Text(
                        'TLS: ${_tlsCertSha256.length > 24 ? '${_tlsCertSha256.substring(0, 24)}…' : _tlsCertSha256}',
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .toTabular
                            .copyWith(
                              fontFamily: 'monospace',
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    if (_sshHostKeySha256.isNotEmpty)
                      Text(
                        'SSH: ${_sshHostKeySha256.length > 24 ? '${_sshHostKeySha256.substring(0, 24)}…' : _sshHostKeySha256}',
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .toTabular
                            .copyWith(
                              fontFamily: 'monospace',
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
          ],
        ),
        if (_testResult != null) ...[
          const SizedBox(height: 12),
          DashboardCard(
            radius: 18,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    StatusPill(
                      label: _testResult!.ubusOk ? tr("uBus 正常") : tr("uBus 失败"),
                      color: _testResult!.ubusOk ? cs.success : cs.destructive,
                      compact: true,
                    ),
                    Expanded(
                      child: Text(
                        _testResult!.ubusMessage,
                        style: ui.AppTextStyle.caption1.of(context),
                      ),
                    ),
                    if (!_testResult!.ubusOk &&
                        ErrorCodeHint.resolve(_testResult!.ubusMessage) != null)
                      StatusPill(
                        label: tr("排查提示"),
                        tone: StatusTone.error,
                        compact: true,
                        onPressed: () => showErrorCodeDialog(
                          context,
                          message: _testResult!.ubusMessage,
                        ),
                      ),
                  ],
                ),
                if (_testResult!.hasSshResult)
                  Row(
                    spacing: 8,
                    children: [
                      StatusPill(
                        label: _testResult!.sshOk ? tr("SSH 正常") : tr("SSH 失败"),
                        color: _testResult!.sshOk ? cs.success : cs.destructive,
                        compact: true,
                      ),
                      Expanded(
                        child: Text(
                          _testResult!.sshMessage,
                          style: ui.AppTextStyle.caption1.of(context),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (_isDemo)
          SizedBox(
            height: 48,
            child: ui.FilledButton(
              onPressed: (_saving || _resettingDemo)
                  ? null
                  : () => _save(switchNow: !_isCurrentActive),
              child: Text(
                _saving
                    ? tr("保存中...")
                    : (_isCurrentActive ? tr("保存更新") : tr("保存并切换")),
              ),
            ),
          )
        else
          BentoTwoColumn(
            left: ui.OutlinedButton(
              onPressed: (_testing || _saving) ? null : _runTest,
              child: Text(_testing ? tr("测试中...") : tr("测试连接")),
            ),
            right: ui.FilledButton(
              onPressed: (_testing || _saving)
                  ? null
                  : () => _save(switchNow: !_isCurrentActive),
              child: Text(
                _saving
                    ? tr("保存中...")
                    : (_isCurrentActive ? tr("保存更新") : tr("保存并切换")),
              ),
            ),
          ),
        if (_isEditing && !_isCurrentActive) ...[
          const SizedBox(height: 10),
          ui.TextButton(
            onPressed: _saving ? null : _deleteProfile,
            child: Text(
              tr("删除此路由器配置"),
              style: TextStyle(color: cs.destructive),
            ),
          ),
        ],
      ],
    );
  }
}
