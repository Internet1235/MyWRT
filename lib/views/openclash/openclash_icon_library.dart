import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

/// Lightweight in-memory decoded cache for `data:image/...;base64,...` icons.
final Map<String, Uint8List?> _decodedDataUriCache = <String, Uint8List?>{};

Uint8List? _decodeDataImageUri(String uri) {
  if (_decodedDataUriCache.containsKey(uri)) {
    return _decodedDataUriCache[uri];
  }
  Uint8List? bytes;
  final comma = uri.indexOf(',');
  if (comma > 0 && comma + 1 < uri.length) {
    final header = uri.substring(0, comma).toLowerCase();
    if (header.contains('base64') && !header.contains('svg')) {
      try {
        bytes = base64Decode(uri.substring(comma + 1).trim());
      } catch (_) {
        bytes = null;
      }
    }
  }
  if (_decodedDataUriCache.length >= 128) {
    _decodedDataUriCache.remove(_decodedDataUriCache.keys.first);
  }
  _decodedDataUriCache[uri] = bytes;
  return bytes;
}

/// Renders a proxy group's icon from an HTTP(S) URL or `data:image/...;base64`
/// URI with superellipse clipping, decoded-size caching, and zero-jank fallback.
class ProxyGroupIconAvatar extends StatelessWidget {
  const ProxyGroupIconAvatar({
    super.key,
    required this.url,
    this.size = 24,
    this.radius,
    this.showPlaceholder = false,
  });

  final String? url;
  final double size;
  final double? radius;
  final bool showPlaceholder;

  Widget _fallback(BuildContext context) {
    if (!showPlaceholder) return const SizedBox.shrink();
    final cs = context.colorScheme;
    final r = radius ?? (size * 0.28).clamp(5.0, 10.0);
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: ui.SurfaceLevel.inset.colorOf(cs),
        shape: ui.AppShape.all(r),
      ),
      alignment: Alignment.center,
      child: ui.GlyphIcon(
        AppIcons.palette,
        size: (size * 0.56).clamp(11.0, 18.0),
        color: cs.onSurfaceVariant.withValues(alpha: 0.72),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final raw = (url ?? '').trim();
    if (raw.isEmpty ||
        !ProxyIconUrlHelper.isValidIconSource(raw) ||
        ProxyIconUrlHelper.isSvgUrl(raw)) {
      return _fallback(context);
    }

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (size * dpr).round().clamp(24, 192);
    final r = radius ?? (size * 0.28).clamp(5.0, 10.0);

    Widget img;
    if (raw.toLowerCase().startsWith('data:image/')) {
      final bytes = _decodeDataImageUri(raw);
      if (bytes == null || bytes.isEmpty) {
        return _fallback(context);
      }
      img = Image.memory(
        bytes,
        width: size,
        height: size,
        cacheWidth: cachePx,
        cacheHeight: cachePx,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    } else {
      img = Image.network(
        raw,
        width: size,
        height: size,
        cacheWidth: cachePx,
        cacheHeight: cachePx,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    }

    return ClipRSuperellipse(
      borderRadius: ui.AppRadius.all(r),
      child: SizedBox(width: size, height: size, child: img),
    );
  }
}

/// Opens the native Prism UI Zashboard-compatible Proxy Group Icon Library sheet.
Future<void> showOpenClashIconLibrarySheet(
  BuildContext context,
  OpenClashController ctrl,
) {
  dismissKeyboardFocus();
  return ui.showSheet<void>(
    context: context,
    builder: (_) => _OpenClashIconLibrarySheet(ctrl: ctrl),
  );
}

/// Opens a direct visual icon picker for a single proxy group.
Future<void> showProxyGroupIconPickerSheet(
  BuildContext context,
  OpenClashController ctrl,
  MihomoProxyNode group,
) {
  dismissKeyboardFocus();
  return ui.showSheet<void>(
    context: context,
    builder: (_) => _GroupIconPickerSheet(ctrl: ctrl, group: group),
  );
}

class _OpenClashIconLibrarySheet extends StatefulWidget {
  const _OpenClashIconLibrarySheet({required this.ctrl});
  final OpenClashController ctrl;

  @override
  State<_OpenClashIconLibrarySheet> createState() =>
      _OpenClashIconLibrarySheetState();
}

class _OpenClashIconLibrarySheetState
    extends State<_OpenClashIconLibrarySheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _ruleNameCtrl = TextEditingController();
  final TextEditingController _ruleIconCtrl = TextEditingController();
  bool _ruleIsRegex = false;
  bool _showRuleForm = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _ruleNameCtrl.dispose();
    _ruleIconCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadUrl() async {
    dismissKeyboardFocus();
    final res = await widget.ctrl.loadIconLibraryFromUrl(_urlCtrl.text);
    if (!mounted) return;
    showActionToast(context, res);
    if (res.ok) {
      _urlCtrl.clear();
    }
  }

  Future<void> _loadPreset(ProxyIconLibraryPreset preset) async {
    dismissKeyboardFocus();
    final res = await widget.ctrl.loadIconLibraryFromUrl(
      preset.url,
      fallbackUrl: preset.fallbackUrl,
      nameOverride: preset.name,
    );
    if (mounted) showActionToast(context, res);
  }

  Future<void> _openImportJsonSheet() async {
    dismissKeyboardFocus();
    final jsonCtrl = TextEditingController();
    await ui.showSheet<void>(
      context: context,
      builder: (sheetCtx) => FlClashSheetScaffold(
        title: tr("导入图标库 / Zashboard JSON"),
        children: [
          Text(
            tr("支持粘贴或导入 Orz-3 / Qure 图标库 JSON、Zashboard 导出的 icon-reflect-list 或完整设置备份 JSON。"),
            style: ui.AppTextStyle.footnote
                .of(sheetCtx)
                .copyWith(color: sheetCtx.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          ui.TextField(
            controller: jsonCtrl,
            minLines: 6,
            maxLines: 12,
            decoration: ui.InputDecoration(
              hintText: tr("粘贴 JSON 内容…"),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: ui.TonalButton(
                  label: tr("选择本地 JSON 文件"),
                  glyph: AppIcons.folderShare,
                  onPressed: () async {
                    final picked = await widget.ctrl.store.prefs.pickFile();
                    if (picked == null || !sheetCtx.mounted) return;
                    try {
                      final content = await File(picked.path).readAsString();
                      final res = await widget.ctrl.importIconJson(
                        content,
                        fallbackName: picked.name.replaceFirst(
                          RegExp(r'\.json$', caseSensitive: false),
                          '',
                        ),
                      );
                      if (!sheetCtx.mounted) return;
                      showActionToast(sheetCtx, res);
                      if (res.ok) Navigator.of(sheetCtx).pop();
                    } catch (e) {
                      if (sheetCtx.mounted) {
                        showToast(
                          sheetCtx,
                          tr("读取文件失败：{0}", [e]),
                          level: ui.BannerLevel.error,
                        );
                      }
                    }
                  },
                ),
              ),
              Expanded(
                child: ui.FilledButton(
                  onPressed: () async {
                    final res = await widget.ctrl.importIconJson(jsonCtrl.text);
                    if (!sheetCtx.mounted) return;
                    showActionToast(sheetCtx, res);
                    if (res.ok) Navigator.of(sheetCtx).pop();
                  },
                  child: Text(tr("确认导入")),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    jsonCtrl.dispose();
  }

  Future<void> _addCustomRule() async {
    dismissKeyboardFocus();
    final name = _ruleNameCtrl.text.trim();
    final icon = _ruleIconCtrl.text.trim();
    if (name.isEmpty || !ProxyIconUrlHelper.isValidIconSource(icon)) {
      showToast(
        context,
        tr("请填写策略组名/关键词以及有效的图标链接"),
        level: ui.BannerLevel.warning,
      );
      return;
    }
    await widget.ctrl.upsertIconReflectRule(
      name: name,
      icon: icon,
      isRegex: _ruleIsRegex,
    );
    if (!mounted) return;
    setState(() {
      _ruleNameCtrl.clear();
      _ruleIconCtrl.clear();
      _ruleIsRegex = false;
      _showRuleForm = false;
    });
    showToast(context, tr("已保存节点组图标映射"), level: ui.BannerLevel.success);
  }

  String _iconSourceLabel(MihomoProxyNode g, String? resolvedUrl) {
    if (resolvedUrl == null || resolvedUrl.isEmpty) return tr("未匹配");
    final ctrl = widget.ctrl;
    final lowerName = g.name.trim().toLowerCase();
    for (final r in ctrl.iconReflectRules) {
      final rn = r.name.trim();
      if (rn.isEmpty) continue;
      if (!r.isRegex && rn.toLowerCase() == lowerName) return tr("自定义");
      if (r.isRegex || (rn.length >= 3 && rn.startsWith('/') && rn.endsWith('/'))) {
        final pattern =
            (rn.length >= 3 && rn.startsWith('/') && rn.endsWith('/'))
                ? rn.substring(1, rn.length - 1)
                : rn;
        try {
          if (RegExp(pattern, caseSensitive: false).hasMatch(g.name)) {
            return tr("自定义");
          }
        } catch (_) {}
      } else if (lowerName.contains(rn.toLowerCase())) {
        return tr("自定义");
      }
    }
    if (!ctrl.preferIconLibraryOverConfig &&
        ProxyIconUrlHelper.isValidIconSource(g.icon)) {
      return tr("配置自带");
    }
    if (ctrl.totalLoadedIcons > 0) return tr("图标库");
    return tr("配置自带");
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;

    return ListenableBuilder(
      listenable: ctrl.proxiesRevision,
      builder: (context, _) {
        final groups = ctrl.orderedGroups;
        final matchedCount = ctrl.matchedGroupIconCount;

        return FlClashSheetScaffold(
          title: tr("节点组图标库"),
          children: [
            // Summary strip
            DashboardBlock(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: ShapeDecoration(
                      color: cs.primaryContainer,
                      shape: ui.AppShape.all(12),
                    ),
                    alignment: Alignment.center,
                    child: ui.GlyphIcon(
                      AppIcons.palette,
                      size: 20,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          ctrl.totalLoadedIcons > 0
                              ? tr("已加载 {0} 个图标库 · {1} 个图标", [ctrl.iconLibraries.length, ctrl.totalLoadedIcons])
                              : tr("加载在线图标库或 Zashboard 映射"),
                          style: ui.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          groups.isNotEmpty
                              ? tr("当前已匹配 {0} / {1} 个策略组 · {2} 条自定义规则", [matchedCount, groups.length, ctrl.iconReflectRules.length])
                              : tr("支持 Orz-3、Qure 与 Zashboard icon-reflect-list"),
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section 1: Display & Behavior
            SheetSectionCard(
              title: tr("显示与加载设置"),
              children: [
                _IconToggleRow(
                  title: tr("在节点组显示图标"),
                  subtitle: tr("同时作用于分组列表、顶部胶囊与快速定位"),
                  value: ctrl.showGroupIcons,
                  onChanged: (v) => unawaited(ctrl.setShowGroupIcons(v)),
                ),
                const ui.Divider(height: 1),
                _IconToggleRow(
                  title: tr("图标库优先覆盖配置自带图标"),
                  subtitle: tr("开启后优先使用本地加载的图标库替换订阅中的 icon"),
                  value: ctrl.preferIconLibraryOverConfig,
                  onChanged: (v) =>
                      unawaited(ctrl.setPreferIconLibraryOverConfig(v)),
                ),
                const ui.Divider(height: 1),
                _IconToggleRow(
                  title: tr("GitHub 图标 CDN 加速"),
                  subtitle: tr("自动将 raw.githubusercontent.com 转为 jsDelivr 加速"),
                  value: ctrl.iconCdnAcceleration,
                  onChanged: (v) => unawaited(ctrl.setIconCdnAcceleration(v)),
                ),
                const ui.Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(
                        tr("图标尺寸"),
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final sz in const [20, 24, 28, 32])
                            ui.Chip(
                              label: '${sz}px',
                              selected: ctrl.proxyGroupIconSize == sz,
                              onPressed: () =>
                                  unawaited(ctrl.setProxyGroupIconSize(sz)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Section 2: Load Remote Icon Library or Import JSON
            SheetSectionCard(
              title: tr("添加在线图标库"),
              padding: const EdgeInsets.all(14),
              children: [
                ui.FilledInputTheme(
                  borderRadius: ui.AppRadius.all(14),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: ui.TextField(
                          controller: _urlCtrl,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => unawaited(_loadUrl()),
                          decoration: ui.InputDecoration(
                            hintText: tr("输入图标库 JSON 链接（Orz-3 / Qure / Zashboard）"),
                          ),
                        ),
                      ),
                      ui.FilledButton(
                        onPressed: ctrl.loadingIconLibrary ? null : _loadUrl,
                        child: ctrl.loadingIconLibrary
                            ? const ui.ActivityIndicator(size: 16)
                            : Text(tr("加载")),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr("一键加载常用图标库"),
                  style: ui.AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in ProxyIconLibraryPreset.presets)
                      Builder(
                        builder: (context) {
                          final loaded = ctrl.iconLibraries.any(
                            (l) =>
                                l.url == preset.url ||
                                (preset.fallbackUrl != null &&
                                    l.url == preset.fallbackUrl) ||
                                l.name == preset.name,
                          );
                          return ui.Chip(
                            label: loaded ? '${preset.name} ✓' : preset.name,
                            selected: loaded,
                            onPressed: ctrl.loadingIconLibrary
                                ? null
                                : () => unawaited(_loadPreset(preset)),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: ui.TonalButton(
                        label: tr("导入 JSON / 备份"),
                        glyph: AppIcons.download,
                        onPressed: _openImportJsonSheet,
                      ),
                    ),
                    if (ctrl.iconReflectRules.isNotEmpty)
                      Expanded(
                        child: ui.TonalButton(
                          label: tr("导出 Zashboard 映射"),
                          glyph: AppIcons.copy,
                          onPressed: () => copyWithToast(
                            context,
                            tr("Zashboard 图标映射 JSON"),
                            ctrl.exportZashboardReflectListJson(),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),

            // Loaded Libraries List
            if (ctrl.iconLibraries.isNotEmpty) ...[
              const SizedBox(height: 14),
              SheetSectionCard(
                title: tr("已加载图标库 ({0})", [ctrl.iconLibraries.length]),
                children: [
                  for (var i = 0; i < ctrl.iconLibraries.length; i++) ...[
                    if (i > 0) const ui.Divider(height: 1),
                    Builder(
                      builder: (context) {
                        final lib = ctrl.iconLibraries[i];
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
                                      lib.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.subheadline.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                    Text(
                                      tr("{0} 个图标{1}", [lib.icons.length, lib.url.isEmpty ? tr(" · 本地导入") : '']),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              if (lib.url.isNotEmpty)
                                ui.IconButton(
                                  tooltip: tr("更新图标库"),
                                  onPressed: ctrl.loadingIconLibrary
                                      ? null
                                      : () async {
                                          final res = await ctrl
                                              .refreshIconLibrary(lib.id);
                                          if (context.mounted) {
                                            showActionToast(context, res);
                                          }
                                        },
                                  icon: const ui.GlyphIcon(
                                    AppIcons.refresh,
                                    size: 18,
                                  ),
                                ),
                              ui.IconButton(
                                tooltip: tr("移除图标库"),
                                onPressed: () =>
                                    unawaited(ctrl.removeIconLibrary(lib.id)),
                                icon: ui.GlyphIcon(
                                  AppIcons.trash,
                                  size: 18,
                                  color: cs.destructive,
                                ),
                              ),
                              ui.Switch(
                                value: lib.enabled,
                                onChanged: (v) => unawaited(
                                  ctrl.toggleIconLibraryEnabled(lib.id, v),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ],

            // Section 3: Strategy Group Live Preview & Binding
            if (groups.isNotEmpty) ...[
              const SizedBox(height: 14),
              SheetSectionCard(
                title: tr("策略组图标绑定（点击从图标库挑选）"),
                padding: EdgeInsets.zero,
                children: [
                  for (var i = 0; i < groups.length; i++) ...[
                    if (i > 0)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14),
                        child: ui.Divider(height: 1),
                      ),
                    Builder(
                      builder: (context) {
                        final g = groups[i];
                        final resolved = ctrl.resolveGroupIconByName(
                          g.name,
                          configIcon: g.icon,
                        );
                        final sourceLabel = _iconSourceLabel(g, resolved);
                        final tone = switch (sourceLabel) {
                          '自定义' => StatusTone.info,
                          '图标库' => StatusTone.success,
                          '配置自带' => StatusTone.muted,
                          _ => StatusTone.warning,
                        };
                        return ui.PressRegion(
                          onTap: () => showProxyGroupIconPickerSheet(
                            context,
                            ctrl,
                            g,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              spacing: 10,
                              children: [
                                ProxyGroupIconAvatar(
                                  url: resolved,
                                  size: 28,
                                  showPlaceholder: true,
                                ),
                                Expanded(
                                  child: Text(
                                    g.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ui.AppTextStyle.subheadline.of(
                                      context,
                                      emphasized: true,
                                    ),
                                  ),
                                ),
                                StatusPill(
                                  label: sourceLabel,
                                  tone: tone,
                                  compact: true,
                                ),
                                ui.GlyphIcon(
                                  AppIcons.chevronRight,
                                  size: 14,
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ],

            // Section 4: Custom Zashboard icon-reflect-list rules
            const SizedBox(height: 14),
            SheetSectionCard(
              title: tr("自定义映射规则 ({0})", [ctrl.iconReflectRules.length]),
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: ui.TonalButton(
                        label: _showRuleForm ? tr("收起表单") : tr("添加映射规则"),
                        glyph: AppIcons.plus,
                        onPressed: () =>
                            setState(() => _showRuleForm = !_showRuleForm),
                      ),
                    ),
                    if (ctrl.iconReflectRules.isNotEmpty)
                      ui.TonalButton(
                        label: tr("清空"),
                        onPressed: () async {
                          final ok = await showConfirmDialog(
                            context,
                            title: tr("清空自定义图标映射"),
                            message:
                                tr("确定移除全部 {0} 条自定义映射规则？", [ctrl.iconReflectRules.length]),
                            confirmLabel: tr("清空"),
                            destructive: true,
                          );
                          if (ok) await ctrl.clearIconReflectRules();
                        },
                      ),
                  ],
                ),
                if (_showRuleForm) ...[
                  const SizedBox(height: 12),
                  ui.FilledInputTheme(
                    borderRadius: ui.AppRadius.all(14),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        ui.TextField(
                          controller: _ruleNameCtrl,
                          decoration: ui.InputDecoration(
                            hintText: tr("策略组名称、关键词或正则（如 香港 / OpenAI）"),
                          ),
                        ),
                        ui.TextField(
                          controller: _ruleIconCtrl,
                          keyboardType: TextInputType.url,
                          decoration: ui.InputDecoration(
                            hintText: tr("图标 URL（https://...png 或 data:image/...）"),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr("作为正则表达式匹配"),
                                style: ui.AppTextStyle.footnote.of(context),
                              ),
                            ),
                            ui.Switch(
                              value: _ruleIsRegex,
                              onChanged: (v) =>
                                  setState(() => _ruleIsRegex = v),
                            ),
                          ],
                        ),
                        ui.FilledButton(
                          onPressed: _addCustomRule,
                          child: Text(tr("保存映射规则")),
                        ),
                      ],
                    ),
                  ),
                ],
                if (ctrl.iconReflectRules.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (var i = 0; i < ctrl.iconReflectRules.length; i++) ...[
                    if (i > 0) const ui.Divider(height: 1),
                    Builder(
                      builder: (context) {
                        final rule = ctrl.iconReflectRules[i];
                        final resolved = ProxyIconUrlHelper.resolveDisplayUrl(
                          rule.icon,
                          cdnAcceleration: ctrl.iconCdnAcceleration,
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            spacing: 10,
                            children: [
                              ProxyGroupIconAvatar(
                                url: resolved,
                                size: 26,
                                showPlaceholder: true,
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Row(
                                      spacing: 6,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            rule.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ui.AppTextStyle.footnote.of(
                                              context,
                                              emphasized: true,
                                            ),
                                          ),
                                        ),
                                        if (rule.isRegex)
                                          StatusPill(
                                            label: tr("正则"),
                                            tone: StatusTone.info,
                                            compact: true,
                                          ),
                                      ],
                                    ),
                                    Text(
                                      rule.icon,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.caption2
                                          .of(context)
                                          .copyWith(color: cs.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              ui.IconButton(
                                tooltip: tr("删除规则"),
                                onPressed: () => unawaited(
                                  ctrl.removeIconReflectRule(rule.id),
                                ),
                                icon: ui.GlyphIcon(
                                  AppIcons.trash,
                                  size: 17,
                                  color: cs.destructive,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

class _IconToggleRow extends StatelessWidget {
  const _IconToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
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
                Text(
                  title,
                  style: ui.AppTextStyle.subheadline.of(
                    context,
                    emphasized: true,
                  ),
                ),
                Text(
                  subtitle,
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

class _GroupIconPickerSheet extends StatefulWidget {
  const _GroupIconPickerSheet({required this.ctrl, required this.group});

  final OpenClashController ctrl;
  final MihomoProxyNode group;

  @override
  State<_GroupIconPickerSheet> createState() => _GroupIconPickerSheetState();
}

class _GroupIconPickerSheetState extends State<_GroupIconPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final TextEditingController _customUrlCtrl;

  @override
  void initState() {
    super.initState();
    final existing = _existingExactRule();
    _customUrlCtrl = TextEditingController(text: existing?.icon ?? '');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _customUrlCtrl.dispose();
    super.dispose();
  }

  ProxyIconReflectRule? _existingExactRule() {
    final target = widget.group.name.trim().toLowerCase();
    for (final r in widget.ctrl.iconReflectRules) {
      if (!r.isRegex && r.name.trim().toLowerCase() == target) {
        return r;
      }
    }
    return null;
  }

  Future<void> _applyIcon(String iconUrl) async {
    dismissKeyboardFocus();
    if (!ProxyIconUrlHelper.isValidIconSource(iconUrl)) {
      showToast(context, tr("请输入有效的图标链接"), level: ui.BannerLevel.warning);
      return;
    }
    await widget.ctrl.upsertIconReflectRule(
      id: _existingExactRule()?.id,
      name: widget.group.name,
      icon: iconUrl.trim(),
    );
    if (!mounted) return;
    showToast(
      context,
      tr("已为「{0}」绑定图标", [widget.group.name]),
      level: ui.BannerLevel.success,
    );
    Navigator.of(context).pop();
  }

  Future<void> _clearBinding() async {
    final existing = _existingExactRule();
    if (existing == null) return;
    await widget.ctrl.removeIconReflectRule(existing.id);
    if (!mounted) return;
    showToast(context, tr("已恢复自动匹配"), level: ui.BannerLevel.info);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final ctrl = widget.ctrl;
    final allIcons = ctrl.allEnabledLibraryIcons;
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? allIcons
        : allIcons
              .where(
                (e) =>
                    e.name.toLowerCase().contains(q) ||
                    e.normalizedKey.contains(normalizeIconKey(q)),
              )
              .toList();
    final displayIcons = filtered.take(120).toList();
    final existing = _existingExactRule();

    return FlClashSheetScaffold(
      title: tr("选择图标 · {0}", [widget.group.name]),
      children: [
        ui.FilledInputTheme(
          borderRadius: ui.AppRadius.all(14),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: ui.TextField(
                  controller: _customUrlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: ui.InputDecoration(
                    hintText: tr("直接填写图标 URL（https://...png）"),
                  ),
                ),
              ),
              ui.FilledButton(
                onPressed: () => unawaited(_applyIcon(_customUrlCtrl.text)),
                child: Text(tr("应用")),
              ),
            ],
          ),
        ),
        if (existing != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ui.TonalButton(
              label: tr("清除当前自定义绑定（恢复自动匹配）"),
              size: ui.TonalButtonSize.compact,
              onPressed: () => unawaited(_clearBinding()),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (allIcons.isEmpty)
          DashboardBlock(
            padding: const EdgeInsets.all(16),
            child: Text(
              tr("当前尚未加载在线图标库，你可以直接在上方输入图标 URL，或返回上一页一键加载 Orz-3 / Qure 图标库后可视化挑选。"),
              style: ui.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          )
        else ...[
          ui.SearchField(
            controller: _searchCtrl,
            hintText: tr("搜索图标名称（如 HK、Netflix、OpenAI、Proxy…）"),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Text(
            filtered.length > displayIcons.length
                ? tr("匹配 {0} 个图标（显示前 {1} 个，可输入关键词缩小范围）", [filtered.length, displayIcons.length])
                : tr("共 {0} 个可选图标", [displayIcons.length]),
            style: ui.AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              const cols = 4;
              const gap = 8.0;
              final tileW = (constraints.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final icon in displayIcons)
                    SizedBox(
                      width: tileW,
                      child: DashboardBlock(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                        radius: 16,
                        onPressed: () => unawaited(_applyIcon(icon.url)),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            ProxyGroupIconAvatar(
                              url: icon.url,
                              size: 30,
                              showPlaceholder: true,
                            ),
                            Text(
                              icon.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: ui.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
