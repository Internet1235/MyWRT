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
import '../ui/perf_utils.dart';

/// Bottom-sheet entry point for OpenWrt Package Manager (triggered from Apps `+`).
Future<void> showPackageManagerSheet(BuildContext context, RouterStore store) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    builder: (_, _) => ui.NestedPagedSheet(
      builder: (_) => _PackageManagerSheetPage(store: store),
    ),
  );
}

class _PackageManagerSheetPage extends StatelessWidget {
  const _PackageManagerSheetPage({required this.store});

  final RouterStore store;

  @override
  Widget build(BuildContext context) {
    return FlClashSheetScaffold(
      title: '软件包管理',
      loading: store.busyNotifier,
      pillActions: [
        BarRefreshIconButton(
          busy: store.busyNotifier,
          onPressed: () =>
              unawaited(store.refreshPackages(showIndicator: true)),
        ),
      ],
      body: _PackageManagerContent(store: store, inSheet: true),
    );
  }
}

/// Full-size secondary Package Manager page (pushed from `配置` -> `软件包`).
class PackagesPage extends StatelessWidget {
  const PackagesPage({super.key, required this.store});

  final RouterStore store;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('软件包'),
        loading: store.busyNotifier,
        pillActions: [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () =>
                unawaited(store.refreshPackages(showIndicator: true)),
          ),
        ],
      ),
      body: _PackageManagerContent(store: store, inSheet: false),
    );
  }
}

class _PackageManagerContent extends StatefulWidget {
  const _PackageManagerContent({required this.store, required this.inSheet});

  final RouterStore store;
  final bool inSheet;

  @override
  State<_PackageManagerContent> createState() => _PackageManagerContentState();
}

class _PackageManagerContentState extends State<_PackageManagerContent> {
  final TextEditingController _installNameCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _filterTab = 'installed'; // installed | available | updates | all
  String _query = '';
  bool _runningCmd = false;
  late MergedListenable _viewListenable;

  // Memoized package filter & counters so scrolling or busy toggles never
  // re-scan hundreds/thousands of packages on every rebuild.
  List<RouterPackage>? _cachedPkgsRef;
  String _cachedFilterTab = '';
  String _cachedQuery = '';
  int _cachedInstalledCount = 0;
  int _cachedUpdatesCount = 0;
  List<RouterPackage> _cachedFiltered = const [];

  MergedListenable _createListenable() => MergedListenable([
    widget.store.packagesRevision,
    widget.store.busyNotifier,
  ]);

  void _ensureFilteredCache(List<RouterPackage> pkgs, String q) {
    if (!identical(_cachedPkgsRef, pkgs)) {
      _cachedPkgsRef = pkgs;
      var installed = 0;
      var updates = 0;
      for (final p in pkgs) {
        if (p.installed) installed++;
        if (p.upgradable) updates++;
      }
      _cachedInstalledCount = installed;
      _cachedUpdatesCount = updates;
      _cachedFilterTab = '';
      _cachedQuery = '';
    }
    if (_cachedFilterTab == _filterTab && _cachedQuery == q) return;
    _cachedFilterTab = _filterTab;
    _cachedQuery = q;
    _cachedFiltered = pkgs.where((p) {
      switch (_filterTab) {
        case 'installed':
          if (!p.installed) return false;
        case 'available':
          if (p.installed) return false;
        case 'updates':
          if (!p.upgradable) return false;
      }
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.description.toLowerCase().contains(q);
    }).toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _viewListenable = _createListenable();
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (mounted) unawaited(widget.store.refreshPackages(showIndicator: true));
    });
  }

  @override
  void didUpdateWidget(covariant _PackageManagerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      _viewListenable.dispose();
      _viewListenable = _createListenable();
    }
  }

  @override
  void dispose() {
    _viewListenable.dispose();
    _installNameCtrl.dispose();
    _searchFocus.dispose();
    Future.microtask(widget.store.trimPackagesMemory);
    super.dispose();
  }

  Future<void> _runAction(
    String title,
    String action, [
    String? packageName,
  ]) async {
    dismissKeyboardFocus();
    if (_runningCmd) return;
    setState(() => _runningCmd = true);
    try {
      final res = await widget.store.client.runPackageAction(
        action,
        packageName,
      );
      if (!mounted) return;
      await widget.store.refreshPackages(showIndicator: true);
      unawaited(widget.store.refreshApps());
      if (!mounted) return;
      _showCommandResultDialog(title, res);
    } catch (e) {
      if (mounted) {
        showToast(context, '执行失败：$e', level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _runningCmd = false);
    }
  }

  Future<void> _installNamedOrUrl() async {
    final target = _installNameCtrl.text.trim();
    if (target.isEmpty) {
      showToast(context, '请输入软件包名或 URL', level: ui.BannerLevel.warning);
      return;
    }
    await _runAction('安装 $target', 'install', target);
  }

  Future<void> _uploadAndInstall() async {
    dismissKeyboardFocus();
    final picked = await widget.store.prefs.pickFile();
    if (picked == null || !mounted) return;
    final isApk =
        picked.name.toLowerCase().endsWith('.apk') ||
        widget.store.packageBackend == PackageBackend.apk;
    var allowUntrusted = false;
    if (isApk) {
      final confirmed = await showConfirmDialog(
        context,
        title: '安装本地 APK 软件包',
        message:
            '本地上传的「${picked.name}」未经远端仓库签名验证，安装时将启用 --allow-untrusted。\n请确认该安装包来源可信后继续。',
        confirmLabel: '信任并安装',
      );
      if (!confirmed || !mounted) return;
      allowUntrusted = true;
    }
    final targetClient = widget.store.client;
    final targetGen = widget.store.sessionGen;
    setState(() => _runningCmd = true);
    try {
      final file = File(picked.path);
      final len = await file.length();
      final ext = picked.name.toLowerCase().endsWith('.apk') ? 'apk' : 'ipk';
      final remote = '/tmp/mywrt-upload.$ext';
      await targetClient.uploadCgiFile(
        remotePath: remote,
        openStream: file.openRead,
        byteLength: len,
        fileName: picked.name,
      );
      if (!mounted || widget.store.sessionGen != targetGen) return;
      final res = await targetClient.installUploadedPackage(
        remotePath: remote,
        allowUntrusted: allowUntrusted,
      );
      if (!mounted || widget.store.sessionGen != targetGen) return;
      await widget.store.refreshPackages(showIndicator: true);
      unawaited(widget.store.refreshApps());
      if (!mounted || widget.store.sessionGen != targetGen) return;
      _showCommandResultDialog('安装 ${picked.name}', res);
    } catch (e) {
      if (mounted) {
        showToast(context, '上传安装失败：$e', level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _runningCmd = false);
    }
  }

  void _openFeedsEditor() {
    dismissKeyboardFocus();
    if (widget.inSheet) {
      Navigator.of(context).push(
        ui.PagedSheetRoute<void>(
          builder: (_) => _FeedsConfigView(
            store: widget.store,
            showBack: true,
            asSheet: true,
          ),
        ),
      );
    } else {
      Navigator.of(context).push(
        ui.CardPageRoute<void>(
          builder: (_) => _FeedsConfigView(
            store: widget.store,
            showBack: true,
            asSheet: false,
          ),
        ),
      );
    }
  }

  void _showCommandResultDialog(String title, CommandExecResult res) {
    final output = [
      if (res.stdout.trim().isNotEmpty) res.stdout.trim(),
      if (res.stderr.trim().isNotEmpty) res.stderr.trim(),
    ].join('\n');
    ui.showFloatingDialog<void>(
      context: context,
      child: ui.AlertDialog(
        title: '$title（退出码 ${res.code}）',
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Text(
              output.isEmpty ? (res.ok ? '执行完成' : '未返回输出') : output,
              style: ui.AppTextStyle.caption1
                  .of(context)
                  .toTabular,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;

    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        final topPad = widget.inSheet
            ? sheetBodyTopInset(context)
            : (MediaQuery.paddingOf(context).top + 8);
        final bottomPad = MediaQuery.paddingOf(context).bottom;
        final pkgs = store.routerPackages;
        final q = _query.trim().toLowerCase();
        _ensureFilteredCache(pkgs, q);
        final filtered = _cachedFiltered;
        final installedCount = _cachedInstalledCount;
        final updatesCount = _cachedUpdatesCount;
        final rawMounts = store.packageMounts;
        final displayMounts = rawMounts.any((m) => m.mount == '/overlay' || m.mount == '/')
            ? rawMounts.where((m) => m.mount != '/rom').toList()
            : rawMounts;

        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, topPad, 16, 12),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    // 1. Storage & Backend Hero Summary
                    DashboardCard(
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
                                width: 42,
                                height: 42,
                                decoration: ShapeDecoration(
                                  color: cs.primary.withValues(alpha: 0.14),
                                  shape: ui.AppShape.all(14),
                                ),
                                alignment: Alignment.center,
                                child: ui.GlyphIcon(
                                  AppIcons.packageBox,
                                  size: 21,
                                  color: cs.primary,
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
                                        Text(
                                          '软件包与存储空间',
                                          style: ui.AppTextStyle.headline.of(
                                            context,
                                          ),
                                        ),
                                        StatusPill(
                                          label: store.packageBackend.label,
                                          tone: StatusTone.info,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                    Text(
                                      '已安装 $installedCount · 可升级 $updatesCount · 索引 ${pkgs.length}',
                                      style: ui.AppTextStyle.caption1
                                          .of(context)
                                          .toTabular
                                          .copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (displayMounts.isNotEmpty)
                            for (final m in displayMounts.take(2))
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 4,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    spacing: 8,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${m.mount} (${m.device})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: ui.AppTextStyle.caption1
                                              .of(context)
                                              .toTabular
                                              .copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                      ),
                                      Text(
                                        '可用 ${FormatUtils.formatBytes(m.freeBytes)} / ${FormatUtils.formatBytes(m.sizeBytes)}',
                                        maxLines: 1,
                                        style: ui.AppTextStyle.caption1
                                            .of(context, emphasized: true)
                                            .toTabular,
                                      ),
                                    ],
                                  ),
                                  MiniMetricBar(
                                    fraction: m.usedRatio,
                                    color: m.usedRatio > 0.85
                                        ? cs.destructive
                                        : cs.primary,
                                  ),
                                ],
                              ),
                        ],
                      ),
                    ),

                    // 2. OpenWrt Software Operation Row
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ui.TonalButton(
                          label: _runningCmd ? '处理中' : '更新列表',
                          glyph: AppIcons.refresh,
                          size: ui.TonalButtonSize.section,
                          onPressed: _runningCmd
                              ? null
                              : () => _runAction('更新软件包列表', 'update'),
                        ),
                        ui.TonalButton(
                          label: '上传安装',
                          glyph: AppIcons.backupCloud,
                          size: ui.TonalButtonSize.section,
                          onPressed: _runningCmd ? null : _uploadAndInstall,
                        ),
                        ui.TonalButton(
                          label: '配置软件源',
                          glyph: AppIcons.edit,
                          size: ui.TonalButtonSize.section,
                          onPressed: _openFeedsEditor,
                        ),
                      ],
                    ),

                    // 3. Direct install by package name / URL
                    DashboardCard(
                      radius: 18,
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: ui.TextField(
                              controller: _installNameCtrl,
                              decoration: const ui.InputDecoration(
                                hintText: '输入包名或 .ipk / .apk 链接安装',
                              ),
                            ),
                          ),
                          ui.FilledButton(
                            onPressed: _runningCmd ? null : _installNamedOrUrl,
                            child: const Text('安装'),
                          ),
                        ],
                      ),
                    ),

                    // 4. Filter search & tabs
                    ui.SearchField(
                      focusNode: _searchFocus,
                      hintText: '过滤软件包名称或描述',
                      fill: ui.SurfaceLevel.card.colorOf(cs),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    ui.SegmentedControl<String>(
                      value: _filterTab,
                      segments: [
                        ('installed', '已安装 ($installedCount)'),
                        ('available', '可安装'),
                        ('updates', '可升级 ($updatesCount)'),
                        ('all', '全部'),
                      ],
                      onChanged: (v) {
                        dismissKeyboardFocus();
                        setState(() => _filterTab = v);
                      },
                    ),
                  ],
                ),
              ),
            ),
            if (store.loadingPackages && pkgs.isEmpty)
              const SliverPadding(
                padding: EdgeInsets.all(24),
                sliver: SliverToBoxAdapter(
                  child: Center(child: ui.ActivityIndicator.page()),
                ),
              )
            else if (store.packagesError != null && pkgs.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: DashboardCard(
                    child: Text(
                      '读取软件包失败：${store.packagesError}',
                      style: ui.AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.destructive),
                    ),
                  ),
                ),
              )
            else if (filtered.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: DashboardCard(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(
                      child: Text(
                        _filterTab == 'available'
                            ? '当前列表为空，请先点击“更新列表”拉取索引'
                            : '没有匹配的软件包',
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
                padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad + 28),
                sliver: ui.SliverPrismList(
                  itemCount: filtered.length,
                  gap: 8,
                  estimatedItemExtent: 76,
                  addAutomaticKeepAlives: false,
                  itemBuilder: (context, index) {
                    final pkg = filtered[index];
                    return DashboardCard(
                      radius: 18,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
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
                                        pkg.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ui.AppTextStyle.subheadline.of(
                                          context,
                                          emphasized: true,
                                        ),
                                      ),
                                    ),
                                    if (pkg.upgradable)
                                      StatusPill(
                                        label: '可升级',
                                        color: cs.warning,
                                        compact: true,
                                      ),
                                  ],
                                ),
                                Text(
                                  [
                                    pkg.version,
                                    if (pkg.upgradable &&
                                        pkg.availableVersion != null)
                                      '→ ${pkg.availableVersion}',
                                    if (pkg.sizeBytes > 0)
                                      FormatUtils.formatBytes(pkg.sizeBytes),
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ui.AppTextStyle.caption1
                                      .of(context)
                                      .toTabular
                                      .copyWith(color: cs.onSurfaceVariant),
                                ),
                                if (pkg.description.isNotEmpty)
                                  Text(
                                    pkg.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: ui.AppTextStyle.caption1
                                        .of(context)
                                        .copyWith(color: cs.onSurfaceVariant),
                                  ),
                              ],
                            ),
                          ),
                          if (pkg.upgradable)
                            ui.FilledButton(
                              onPressed: _runningCmd
                                  ? null
                                  : () => _runAction(
                                        '升级 ${pkg.name}',
                                        'upgrade',
                                        pkg.name,
                                      ),
                              child: const Text('升级'),
                            ),
                          if (pkg.installed)
                            ui.TonalChip(
                              label: '卸载',
                              color: cs.errorContainer,
                              foregroundColor: cs.onErrorContainer,
                              onPressed: _runningCmd
                                  ? null
                                  : () async {
                                      final ok = await showConfirmDialog(
                                        context,
                                        title: '确认卸载软件包',
                                        message: '确定卸载 ${pkg.name}？',
                                        confirmLabel: '卸载',
                                        destructive: true,
                                      );
                                      if (ok && mounted) {
                                        await _runAction(
                                          '卸载 ${pkg.name}',
                                          'remove',
                                          pkg.name,
                                        );
                                      }
                                    },
                            )
                          else
                            ui.TonalChip(
                              label: '安装',
                              color: cs.primaryContainer,
                              foregroundColor: cs.onPrimaryContainer,
                              onPressed: _runningCmd
                                  ? null
                                  : () => _runAction(
                                        '安装 ${pkg.name}',
                                        'install',
                                        pkg.name,
                                      ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FeedsConfigView extends StatefulWidget {
  const _FeedsConfigView({
    required this.store,
    required this.showBack,
    required this.asSheet,
  });

  final RouterStore store;
  final bool showBack;
  final bool asSheet;

  @override
  State<_FeedsConfigView> createState() => _FeedsConfigViewState();
}

class _FeedsConfigViewState extends State<_FeedsConfigView> {
  final TextEditingController _distCtrl = TextEditingController();
  final TextEditingController _customCtrl = TextEditingController();
  PackageBackend _backend = PackageBackend.unknown;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _distCtrl.dispose();
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await widget.store.client.fetchPackageFeeds();
      if (!mounted) return;
      _distCtrl.text = res.distFeeds;
      _customCtrl.text = res.customFeeds;
      setState(() {
        _backend = res.backend;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showToast(context, '读取软件源失败：$e', level: ui.BannerLevel.error);
      }
    }
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    setState(() => _saving = true);
    try {
      await widget.store.client.savePackageFeeds(
        _backend,
        distFeeds: _distCtrl.text,
        customFeeds: _customCtrl.text,
      );
      if (!mounted) return;
      showToast(context, '软件源配置已保存', level: ui.BannerLevel.success);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        showToast(context, '保存失败：$e', level: ui.BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final children = [
      if (_loading)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(child: ui.ActivityIndicator.page()),
        )
      else ...[
        SheetSectionCard(
          title: '发行版软件源 (${_backend.label})',
          children: [
            ui.TextField(
              controller: _distCtrl,
              minLines: 5,
              maxLines: 10,
            ),
            const SizedBox(height: 8),
          ],
        ),
        const SizedBox(height: 14),
        SheetSectionCard(
          title: '自定义软件源',
          children: [
            ui.TextField(
              controller: _customCtrl,
              minLines: 4,
              maxLines: 8,
            ),
            const SizedBox(height: 8),
          ],
        ),
        const SizedBox(height: 16),
        ui.FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中...' : '保存软件源配置'),
        ),
      ],
    ];

    if (widget.asSheet) {
      return FlClashSheetScaffold(
        title: '配置软件源',
        showBack: widget.showBack,
        children: children,
      );
    }
    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        title: const Text('配置软件源'),
        showBack: true,
      ),
      body: Builder(
        builder: (bodyCtx) => ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.paddingOf(bodyCtx).top + 8,
            16,
            MediaQuery.paddingOf(bodyCtx).bottom + 28,
          ),
          children: children,
        ),
      ),
    );
  }
}
