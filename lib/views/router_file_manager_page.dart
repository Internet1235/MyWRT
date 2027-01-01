import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/router_file_service.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

class RouterFileManagerPage extends StatefulWidget {
  const RouterFileManagerPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<RouterFileManagerPage> createState() => _RouterFileManagerPageState();
}

class _RouterFileManagerPageState extends State<RouterFileManagerPage> {
  late final RouterFileService _files;
  final _scrollController = ScrollController();
  String _path = '/';
  List<RouterFileEntry>? _entries;
  String? _loadError;
  bool _busy = false;
  late final int _session;
  late final String _endpoint;
  bool _bindingInvalid = false;
  String _currentEndpoint() {
    final p = widget.store.terminalProfile;
    return '${p.id}|${p.sshHost}|${p.sshPort}|${p.username}|${p.sshAuthMode}';
  }
  bool get _bindingCurrent => !_bindingInvalid &&
      !widget.store.isDisposed && widget.store.sessionGen == _session &&
      _currentEndpoint() == _endpoint;
  void _validateBinding() {
    if (!mounted || _bindingCurrent || _bindingInvalid) return;
    _bindingInvalid = true;
    _files.close();
    setState(() {
      _entries = null;
      _loadError = tr("路由器连接已切换，请重新打开文件管理");
    });
  }

  @override
  void initState() {
    super.initState();
    final store = widget.store;
    _session = store.sessionGen;
    _endpoint = _currentEndpoint();
    _files =
        store.activeDemoBackend?.fileManager ??
        SftpRouterFileService(store.sshService, () {
          if (!_bindingCurrent) {
            throw RouterFileException(tr("路由器连接已切换，请重新打开文件管理"));
          }
          return store.terminalProfile;
        });
    store.sessionRevision.addListener(_validateBinding);
    store.profilesRevision.addListener(_validateBinding);
    unawaited(_load(_path));
  }

  @override
  void dispose() {
    widget.store.sessionRevision.removeListener(_validateBinding);
    widget.store.profilesRevision.removeListener(_validateBinding);
    _files.close();
    _scrollController.dispose();
    super.dispose();
  }

  Future<T?> _perform<T>(Future<T> Function() operation) async {
    if (_busy || !mounted || !_bindingCurrent) return null;
    setState(() {
      _busy = true;
      _loadError = null;
    });
    try {
      return await operation();
    } catch (error) {
      if (!mounted) return null;
      if (_entries == null) {
        setState(() => _loadError = error.toString());
      } else {
        showToast(context, error.toString(), level: ui.BannerLevel.error);
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _readDirectory(String path) async {
    final entries = await _files.list(path);
    if (!mounted || !_bindingCurrent) return;
    if (path != _path && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() {
      _path = path;
      _entries = entries;
    });
  }

  Future<void> _load(String path) => _perform(() => _readDirectory(path));

  void _goUp() => unawaited(_load(RouterFilePath.parent(_path)));

  Future<void> _goToPath() async {
    final destination = await _promptPath(
      title: tr("前往文件夹"),
      initialValue: _path,
      resolve: RouterFilePath.absolute,
    );
    if (destination != null) await _load(destination);
  }

  Future<void> _open(RouterFileEntry entry) async {
    final document = await _perform(() async {
      final kind = entry.kind == RouterFileKind.link
          ? (await _files.inspect(entry.path)).kind
          : entry.kind;
      if (kind == RouterFileKind.directory) {
        await _readDirectory(entry.path);
        return null;
      }
      return _files.readText(entry.path);
    });
    if (!mounted || document == null) return;
    final saved = await Navigator.of(context).push<bool>(
      ui.CardPageRoute<bool>(
        builder: (_) => _RouterTextEditor(
          title: entry.name,
          document: document,
          files: _files,
        ),
      ),
    );
    if (saved == true && mounted) {
      showToast(context, tr("已保存到路由器"), level: ui.BannerLevel.success);
      await _load(_path);
    }
  }

  Future<void> _create({required bool directory}) async {
    final base = _path;
    final destination = await _promptPath(
      title: directory ? tr("新建文件夹") : tr("新建文本文件"),
      hintText: directory ? tr("文件夹名称") : tr("文件名称"),
      resolve: (name) => RouterFilePath.child(base, name),
    );
    if (destination == null) return;
    final created = await _perform(() async {
      if (directory) {
        await _files.createDirectory(destination);
      } else {
        await _files.createFile(destination);
      }
      await _readDirectory(base);
      return true;
    });
    if (created == true && mounted && !directory) {
      await _open(RouterFileEntry(destination, RouterFileKind.file));
    }
  }

  Future<void> _relocate(
    RouterFileEntry entry, {
    required String title,
    required bool absolutePath,
    bool copy = false,
  }) async {
    final base = _path;
    final initial = absolutePath ? entry.path : entry.name;
    final destination = await _promptPath(
      title: title,
      initialValue: initial,
      hintText: absolutePath ? tr("目标完整路径（含文件名）") : tr("新名称"),
      resolve: absolutePath
          ? RouterFilePath.absolute
          : (name) => RouterFilePath.child(base, name),
    );
    if (destination == null || destination == entry.path) return;
    await _perform(() async {
      if (copy) {
        await _files.copy(entry.path, destination);
      } else {
        await _files.move(entry, destination);
      }
      await _readDirectory(base);
    });
  }

  Future<void> _delete(RouterFileEntry entry) async {
    final confirmed = await showConfirmDialog(
      context,
      title: tr("删除{0}", [entry.kind == RouterFileKind.directory ? tr("文件夹") : tr("文件")]),
      message: tr("确定删除「{0}」？此操作无法撤销。", [entry.name]),
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _perform(() async {
      await _files.delete(entry);
      await _readDirectory(_path);
    });
  }

  Future<void> _upload() => _perform(() async {
    final picked = await widget.store.prefs.pickFile();
    if (picked == null) return;
    final temp = File(picked.path);
    try {
      if (!mounted) return;
      final destination = RouterFilePath.child(_path, picked.name);
      await _files.upload(temp, destination);
      await _readDirectory(_path);
    } finally {
      try {
        await temp.delete();
      } on FileSystemException {
        // The system picker can reclaim its cache separately.
      }
    }
  });

  Future<void> _download(RouterFileEntry entry) => _perform(() async {
    final prefs = widget.store.prefs;
    final cache = await Directory.systemTemp.createTemp('mywrt-file-');
    try {
      final temp = File('${cache.path}/download');
      await _files.download(entry.path, temp);
      if (!mounted) return;
      final saved = await prefs.saveFile(
        srcPath: temp.path,
        fileName: entry.name,
        mimeType: 'application/octet-stream',
      );
      if (!mounted) return;
      showToast(
        context,
        saved ? tr("文件已保存到本地") : tr("文件未保存"),
        level: saved ? ui.BannerLevel.success : ui.BannerLevel.info,
      );
    } finally {
      try {
        await cache.delete(recursive: true);
      } on FileSystemException {
        // The cache may have been reclaimed by the system.
      }
    }
  });

  Future<String?> _promptPath({
    required String title,
    required String Function(String) resolve,
    String initialValue = '',
    String? hintText,
  }) => ui.showFloatingDialog<String>(
    context: context,
    child: _FilePathDialog(
      title: title,
      resolve: resolve,
      initialValue: initialValue,
      hintText: hintText,
    ),
  );

  List<ui.PopupMenuItem> _entryActions(RouterFileEntry entry) {
    final file =
        entry.kind == RouterFileKind.file || entry.kind == RouterFileKind.link;
    return [
      if (file)
        ui.PopupMenuItem(
          label: tr("保存到本地"),
          glyph: AppIcons.download,
          onPressed: () => unawaited(_download(entry)),
        ),
      ui.PopupMenuItem(
        label: tr("重命名"),
        glyph: AppIcons.edit,
        onPressed: () =>
            unawaited(_relocate(entry, title: tr("重命名"), absolutePath: false)),
      ),
      ui.PopupMenuItem(
        label: tr("移动"),
        glyph: AppIcons.folderShare,
        onPressed: () =>
            unawaited(_relocate(entry, title: tr("移动"), absolutePath: true)),
      ),
      if (file)
        ui.PopupMenuItem(
          label: tr("复制文件"),
          glyph: ui.Glyphs.copy,
          onPressed: () => unawaited(
            _relocate(entry, title: tr("复制文件"), absolutePath: true, copy: true),
          ),
        ),
      ui.PopupMenuItem(
        label: tr("删除"),
        glyph: AppIcons.trash,
        danger: true,
        section: const ui.PopupMenuSection(),
        onPressed: () => unawaited(_delete(entry)),
      ),
    ];
  }

  Widget _buildEntry(BuildContext context, RouterFileEntry entry) {
    final cs = context.colorScheme;
    final (glyph, detail) = switch (entry.kind) {
      RouterFileKind.directory => (AppIcons.folderShare, null),
      RouterFileKind.file => (
        AppIcons.logs,
        FormatUtils.formatBytes(entry.size),
      ),
      RouterFileKind.link => (AppIcons.link, tr("符号链接")),
      RouterFileKind.other => (AppIcons.logs, tr("特殊文件")),
    };
    return DashboardCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 5, 8),
      onPressed: _busy || entry.kind == RouterFileKind.other
          ? null
          : () => unawaited(_open(entry)),
      child: Row(
        spacing: 11,
        children: [
          ui.GlyphIcon(glyph, size: 22, color: cs.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (detail != null)
                  Text(
                    detail,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (!_busy && IOSControl.enabled)
            RowIconButton(
              key: ValueKey(entry.path),
              icon: const ui.GlyphIcon(ui.Glyphs.more),
              tooltip: tr("{0} 的操作", [entry.name]),
              menuItems: () => _entryActions(entry),
            )
          else if (!_busy)
            ui.AppBarActionButton(
              data: ui.IconButtonData(
                glyph: ui.Glyphs.more,
                tooltip: tr("{0} 的操作", [entry.name]),
                onPressed: null,
                menuItems: () => _entryActions(entry),
              ),
            )
          else
            const SizedBox(width: 40),
        ],
      ),
    );
  }

  Widget _buildContents(BuildContext context) {
    final entries = _entries;
    if (entries == null || entries.isEmpty) {
      return Center(
        child: _busy
            ? ui.ActivityIndicator(semanticLabel: tr("正在读取文件夹"))
            : Text(_loadError ?? tr("此文件夹为空"), textAlign: TextAlign.center),
      );
    }
    return ListView.separated(
      controller: _scrollController,
      padding: EdgeInsets.zero,
      itemCount: entries.length,
      itemBuilder: (context, index) => _buildEntry(context, entries[index]),
      separatorBuilder: (_, _) => const SizedBox(height: 7),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      canPop: !_busy,
      child: ui.PrismScaffold(
        topBackdrop: const TopThemeGradient(),
        bar: RouterScaffoldBar(
          title: Text(tr("文件管理")),
          showBack: true,
          pillActions: [
            ui.IconButton(
              tooltip: tr("刷新文件列表"),
              onPressed: _busy ? null : () => unawaited(_load(_path)),
              icon: _busy
                  ? ui.ActivityIndicator(size: 18, semanticLabel: tr("处理中"))
                  : const ui.GlyphIcon(AppIcons.refresh, size: 20),
            ),
          ],
          menuItemsBuilder: _busy || _entries == null
              ? null
              : () => [
                  ui.PopupMenuItem(
                    label: tr("新建文件夹"),
                    glyph: AppIcons.folderShare,
                    onPressed: () => unawaited(_create(directory: true)),
                  ),
                  ui.PopupMenuItem(
                    label: tr("新建文本文件"),
                    glyph: AppIcons.plus,
                    onPressed: () => unawaited(_create(directory: false)),
                  ),
                  ui.PopupMenuItem(
                    label: tr("上传本地文件"),
                    glyph: AppIcons.backupCloud,
                    onPressed: () => unawaited(_upload()),
                  ),
                ],
        ),
        body: Builder(
          builder: (context) {
            final insets = MediaQuery.paddingOf(context);
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                insets.top + 8,
                16,
                insets.bottom + 12,
              ),
              child: Column(
                spacing: 10,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      if (_path != '/')
                        ui.TonalButton(
                          size: ui.TonalButtonSize.compact,
                          label: tr("上一级"),
                          onPressed: _busy ? null : _goUp,
                        ),
                      Expanded(
                        child: DashboardCard(
                          radius: DashboardCorner.block,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          onPressed: _busy ? null : _goToPath,
                          child: Row(
                            spacing: 8,
                            children: [
                              const ui.GlyphIcon(
                                AppIcons.folderShare,
                                size: 17,
                              ),
                              Expanded(
                                child: Text(
                                  _path,
                                  textDirection: TextDirection.ltr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ui.AppTextStyle.footnote
                                      .of(context)
                                      .toTabular,
                                ),
                              ),
                              const ui.GlyphIcon(AppIcons.edit, size: 16),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Expanded(child: _buildContents(context)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FilePathDialog extends StatefulWidget {
  const _FilePathDialog({
    required this.title,
    required this.resolve,
    required this.initialValue,
    this.hintText,
  });

  final String title;
  final String Function(String) resolve;
  final String initialValue;
  final String? hintText;

  @override
  State<_FilePathDialog> createState() => _FilePathDialogState();
}

class _FilePathDialogState extends State<_FilePathDialog> {
  late final _input = TextEditingController(text: widget.initialValue);
  String? _error;
  bool _focused = true;

  void _pathEvent(String event, dynamic value) {
    if (ModalRoute.isCurrentOf(context) != true) return;
    switch (event) {
      case 'focus':
        if (_focused != value) setState(() => _focused = value as bool);
      case 'edit':
      case 'submit':
        _input.text = value as String;
        if (event == 'submit') _submit();
    }
  }

  Widget _nativePathField(BuildContext context) {
    final colors = context.colorScheme;
    const body = ui.AppTextStyle.body;
    final font = MediaQuery.textScalerOf(context).scale(body.size);
    final cursor = DefaultSelectionStyle.of(context).cursorColor ?? colors.primary;
    return Stack(
      children: [
        ExcludeSemantics(
          child: ValueListenableBuilder(
            valueListenable: _input,
            builder: (context, value, _) => ui.InputDecorator(
              decoration: ui.InputDecoration(hintText: widget.hintText),
              isFocused: _focused,
              isEmpty: value.text.isEmpty,
              child: SizedBox(height: font * body.leading / body.size),
            ),
          ),
        ),
        Positioned.fill(
          child: IOSControl('pathField', {
            'initial': widget.initialValue,
            'label': widget.hintText ?? widget.title,
            'inset': ui.AlertDialog.fieldTextInset,
            'font': font,
            'ink': colors.onSurface.toARGB32(),
            'tint': cursor.toARGB32(),
          }, onEvent: _pathEvent),
        ),
      ],
    );
  }

  void _submit() {
    try {
      final path = widget.resolve(_input.text);
      Navigator.of(context).pop(path);
    } on RouterFileException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ui.AlertDialog(
    title: widget.title,
    hasFields: true,
    actions: [
      ui.TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(tr("取消")),
      ),
      ui.TextButton(onPressed: _submit, child: Text(tr("确定"))),
    ],
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        if (IOSControl.enabled)
          Builder(builder: _nativePathField)
        else
          ui.TextField(
            controller: _input,
            decoration: ui.InputDecoration(hintText: widget.hintText),
            textInputAction: TextInputAction.done,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => _submit(),
          ),
        if (_error != null)
          Text(_error!, style: TextStyle(color: context.colorScheme.error)),
      ],
    ),
  );
}

class _RouterTextEditor extends StatefulWidget {
  const _RouterTextEditor({
    required this.title,
    required this.document,
    required this.files,
  });

  final String title;
  final RouterTextFile document;
  final RouterFileService files;

  @override
  State<_RouterTextEditor> createState() => _RouterTextEditorState();
}

class _RouterTextEditorState extends State<_RouterTextEditor> {
  late final _text = TextEditingController(text: widget.document.text);
  bool _changed = false;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving || !_changed) return;
    dismissKeyboardFocus();
    setState(() => _saving = true);
    try {
      await widget.files.saveText(widget.document, _text.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      showToast(context, tr("保存失败：{0}", [error]), level: ui.BannerLevel.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ui.PopGuard(
    onPop: _saving
        ? (_) => false
        : _changed
        ? (context) => showConfirmDialog(
            context,
            title: tr("放弃修改？"),
            message: tr("返回后会丢失本次未保存的内容。"),
            confirmLabel: tr("放弃"),
            destructive: true,
          )
        : null,
    child: ui.PrismScaffold(
      topBackdrop: const TopThemeGradient(),
      resizeToAvoidBottomInset: true,
      bar: RouterScaffoldBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        showBack: true,
        accentAction: GlassCircleButton(
          tooltip: tr("保存到路由器"),
          isSelected: _changed && !_saving,
          onPressed: _changed && !_saving ? _save : null,
          icon: _saving
              ? ui.ActivityIndicator(size: 18, semanticLabel: tr("正在保存"))
              : const ui.GlyphIcon(ui.Glyphs.check, size: 21),
        ),
      ),
      body: Builder(
        builder: (context) {
          final safe = MediaQuery.paddingOf(context);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              safe.top + 8,
              14,
              safe.bottom + 12,
            ),
            child: ui.TextField(
              controller: _text,
              readOnly: _saving,
              expands: true,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              style: ui.AppTextStyle.footnote
                  .of(context)
                  .copyWith(fontFamily: 'monospace', height: 1.45),
              onChanged: (value) {
                final changed = value != widget.document.text;
                if (_changed != changed) setState(() => _changed = changed);
              },
            ),
          );
        },
      ),
    ),
  );
}
