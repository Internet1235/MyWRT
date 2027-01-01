import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/perf_utils.dart';
import 'flclash_components.dart';
import 'openclash_sheets.dart';

import 'package:maofan_router/ui/language.dart';

/// Dedicated pushed page for OpenClash logs (launched from the top-right `[⋮]`
/// menu), featuring FlClash's bouncy spring search bar with inline `.*` regex
/// toggle and lazy WebSocket streaming (only connected while this page is open).
class OpenClashLogsPage extends StatefulWidget {
  const OpenClashLogsPage({super.key, required this.ctrl});

  final OpenClashController ctrl;

  @override
  State<OpenClashLogsPage> createState() => _OpenClashLogsPageState();
}

class _OpenClashLogsPageState extends State<OpenClashLogsPage> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<bool> _searchVisible = ValueNotifier<bool>(false);
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<bool> _regexMode = ValueNotifier<bool>(false);
  late MergedListenable _barListenable;

  MergedListenable _createBarListenable() => MergedListenable([
    widget.ctrl.statusRevision,
    widget.ctrl.logsUiRevision,
    _searchVisible,
    _regexMode,
  ]);

  @override
  void initState() {
    super.initState();
    _barListenable = _createBarListenable();
    widget.ctrl.setLogsPageActive(true);
  }

  @override
  void didUpdateWidget(covariant OpenClashLogsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ctrl != widget.ctrl) {
      _barListenable.dispose();
      _barListenable = _createBarListenable();
    }
  }

  @override
  void dispose() {
    widget.ctrl.setLogsPageActive(false);
    _barListenable.dispose();
    _scrollController.dispose();
    _searchVisible.dispose();
    _searchController.dispose();
    _regexMode.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    final next = !_searchVisible.value;
    _searchVisible.value = next;
    if (!next) {
      _searchController.clear();
      dismissKeyboardFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final ctrl = widget.ctrl;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: FlClashSearchScaffoldBar(
        title: Text(tr("运行日志")),
        searchOpen: _searchVisible,
        searchController: _searchController,
        searchHint: _regexMode.value ? tr("输入正则表达式过滤日志…") : tr("搜索日志关键词…"),
        onCloseSearch: _toggleSearch,
        listenable: _barListenable,
        loading: ctrl.busyNotifier,
        searchTrailing: ValueListenableBuilder<bool>(
          valueListenable: _regexMode,
          builder: (context, isRegex, _) => Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FlClashFilterPill(
              label: '.*',
              selected: isRegex,
              onTap: () => _regexMode.value = !isRegex,
            ),
          ),
        ),
        pillActionsBuilder: (_) => [
          ui.IconButton(
            tooltip: tr("搜索日志"),
            onPressed: _toggleSearch,
            icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
          ),
          if (ctrl.logSourceIndex == 0)
            ui.IconButton(
              tooltip: ctrl.logsPaused ? tr("恢复日志流") : tr("暂停日志流"),
              onPressed: ctrl.mihomoConnected ? ctrl.toggleLogsPaused : null,
              icon: ui.GlyphIcon(
                ctrl.logsPaused ? AppIcons.play : AppIcons.pause,
                size: 19,
              ),
            )
          else
            BarRefreshIconButton(
              busy: ctrl.busyNotifier,
              onPressed: () => unawaited(ctrl.refreshOpenClashRunLog()),
            ),
        ],
        menuBuilder: (_) =>
            () => [
              if (ctrl.logSourceIndex == 0)
                ui.PopupMenuItem(
                  label: tr("日志流级别"),
                  glyph: AppIcons.filter,
                  subItems: [
                    for (final lv in const [
                      MihomoLogLevel.debug,
                      MihomoLogLevel.info,
                      MihomoLogLevel.warning,
                      MihomoLogLevel.error,
                    ])
                      ui.PopupMenuItem(
                        label: lv.label,
                        checked: ctrl.logStreamLevel == lv,
                        onPressed: () => unawaited(ctrl.setLogStreamLevel(lv)),
                      ),
                  ],
                ),
              ui.PopupMenuItem(
                label: ctrl.logSourceIndex == 0
                    ? tr("清空内存日志")
                    : tr("清空 OpenClash 日志"),
                glyph: AppIcons.trash,
                section: const ui.PopupMenuSection(),
                danger: true,
                onPressed: () async {
                  if (ctrl.logSourceIndex == 0) {
                    ctrl.clearCoreLogs();
                    showToast(
                      this.context,
                      tr("已清空当前日志缓冲"),
                      level: ui.BannerLevel.info,
                    );
                  } else {
                    final res = await ctrl.clearOpenClashRunLog();
                    if (mounted) showActionToast(this.context, res);
                  }
                },
              ),
            ],
      ),
      body: Builder(
        builder: (bodyCtx) => OpenClashLogsTab(
          ctrl: ctrl,
          scrollController: _scrollController,
          searchVisible: _searchVisible,
          searchController: _searchController,
          regexMode: _regexMode,
          onJumpOverview: () => Navigator.of(bodyCtx).maybePop(),
        ),
      ),
    );
  }
}

/// Logs content body (Live Core WS Logs with Regex filter + OpenClash native
/// plugin run log `/tmp/openclash.log`).
class OpenClashLogsTab extends StatefulWidget {
  const OpenClashLogsTab({
    super.key,
    required this.ctrl,
    required this.scrollController,
    required this.searchVisible,
    required this.searchController,
    required this.onJumpOverview,
    this.regexMode,
  });

  final OpenClashController ctrl;
  final ScrollController scrollController;
  final ValueNotifier<bool> searchVisible;
  final TextEditingController searchController;
  final ValueNotifier<bool>? regexMode;
  final VoidCallback onJumpOverview;

  @override
  State<OpenClashLogsTab> createState() => _OpenClashLogsTabState();
}

class _OpenClashLogsTabState extends State<OpenClashLogsTab> {
  static const _levelPills = [
    ('all', '全部'),
    ('debug', 'Debug'),
    ('info', 'Info'),
    ('warning', 'Warn'),
    ('error', 'Error'),
  ];

  // Cached compiled regex & filtered log lists to avoid recompiling RegExp
  // and rescanning all log lines on every unrelated build/scroll frame.
  String _cachedRegexQuery = '';
  bool _cachedRegexFlag = false;
  RegExp? _cachedRegex;
  String? _cachedRegexError;

  int _cachedLogsRev = -1;
  int _cachedSourceIdx = -1;
  String _cachedLevel = '';
  String _cachedFilterQuery = '';
  bool _cachedFilterRegex = false;
  List<MihomoLogEntry> _cachedCoreLogs = const [];
  List<String> _cachedRunLogs = const [];
  late MergedListenable _bodyListenable;

  MergedListenable _createBodyListenable() =>
      MergedListenable([widget.ctrl.statusRevision, widget.ctrl.logsRevision]);

  @override
  void initState() {
    super.initState();
    _bodyListenable = _createBodyListenable();
    widget.searchController.addListener(_onSearchChanged);
    widget.searchVisible.addListener(_onSearchChanged);
    widget.regexMode?.addListener(_onSearchChanged);
  }

  @override
  void didUpdateWidget(covariant OpenClashLogsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ctrl != widget.ctrl) {
      _bodyListenable.dispose();
      _bodyListenable = _createBodyListenable();
    }
  }

  @override
  void dispose() {
    _bodyListenable.dispose();
    widget.searchController.removeListener(_onSearchChanged);
    widget.searchVisible.removeListener(_onSearchChanged);
    widget.regexMode?.removeListener(_onSearchChanged);
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _ensureCompiledRegex(String rawQuery, bool isRegex) {
    if (rawQuery == _cachedRegexQuery && isRegex == _cachedRegexFlag) return;
    _cachedRegexQuery = rawQuery;
    _cachedRegexFlag = isRegex;
    _cachedRegex = null;
    _cachedRegexError = null;
    if (isRegex && rawQuery.isNotEmpty) {
      try {
        _cachedRegex = RegExp(rawQuery, caseSensitive: false);
      } catch (_) {
        _cachedRegexError = tr("正则表达式语法错误");
      }
    }
  }

  bool _matchesQuery(
    String text,
    String rawQuery,
    String lowerQuery,
    bool isRegex,
    RegExp? compiled,
  ) {
    if (rawQuery.isEmpty) return true;
    if (isRegex) {
      if (compiled != null) return compiled.hasMatch(text);
      return true;
    }
    return text.toLowerCase().contains(lowerQuery);
  }

  void _ensureFilteredLists(
    OpenClashController ctrl,
    String rawQuery,
    bool isRegex,
  ) {
    _ensureCompiledRegex(rawQuery, isRegex);
    final rev = ctrl.logsRevision.value;
    final srcIdx = ctrl.logSourceIndex;
    final level = ctrl.logFilterLevel;
    if (rev == _cachedLogsRev &&
        srcIdx == _cachedSourceIdx &&
        level == _cachedLevel &&
        rawQuery == _cachedFilterQuery &&
        isRegex == _cachedFilterRegex) {
      return;
    }
    _cachedLogsRev = rev;
    _cachedSourceIdx = srcIdx;
    _cachedLevel = level;
    _cachedFilterQuery = rawQuery;
    _cachedFilterRegex = isRegex;

    final lowerQuery = rawQuery.toLowerCase();
    final compiled = _cachedRegex;
    if (srcIdx == 0) {
      final out = <MihomoLogEntry>[];
      for (final entry in ctrl.coreLogs) {
        if (level != 'all' && entry.level.apiValue != level) {
          continue;
        }
        if (!_matchesQuery(
          entry.payload,
          rawQuery,
          lowerQuery,
          isRegex,
          compiled,
        )) {
          continue;
        }
        out.add(entry);
      }
      _cachedCoreLogs = out;
      _cachedRunLogs = const [];
    } else {
      final out = <String>[];
      for (var i = ctrl.openClashRunLog.length - 1; i >= 0; i--) {
        final line = ctrl.openClashRunLog[i];
        if (_matchesQuery(line, rawQuery, lowerQuery, isRegex, compiled)) {
          out.add(line);
        }
      }
      _cachedRunLogs = out;
      _cachedCoreLogs = const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return ListenableBuilder(
      listenable: _bodyListenable,
      builder: (context, _) {
        final rawQuery = widget.searchVisible.value
            ? widget.searchController.text.trim()
            : '';
        final isRegex = widget.regexMode?.value ?? false;
        _ensureFilteredLists(ctrl, rawQuery, isRegex);
        final regexError = _cachedRegexError;
        final isCore = ctrl.logSourceIndex == 0;
        final filteredCore = _cachedCoreLogs;
        final filteredRun = _cachedRunLogs;

        return CustomScrollView(
          controller: widget.scrollController,
          slivers: [
            SliverPadding(padding: EdgeInsets.only(top: topPad + 8)),
            if (regexError != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    regexError,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: cs.destructive),
                  ),
                ),
              ),
            if (!ctrl.isPlugin)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: ui.SegmentedControl<int>(
                    value: ctrl.logSourceIndex,
                    onChanged: ctrl.setLogSourceIndex,
                    segments: [(0, tr("内核实时日志")), (1, tr("OpenClash 日志"))],
                  ),
                ),
              ),
            if (isCore) ...[
              if (!ctrl.mihomoConnected)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 6, 16, bottomPad),
                    child: DashboardCard(
                      padding: const EdgeInsets.symmetric(
                        vertical: 30,
                        horizontal: 20,
                      ),
                      child: Column(
                        spacing: 10,
                        children: [
                          ui.GlyphIcon(
                            AppIcons.logs,
                            size: 28,
                            color: cs.onSurfaceVariant,
                          ),
                          Text(
                            ctrl.isPlugin
                                ? tr("尚未连接到控制面板")
                                : tr("内核未连接，可切换至“OpenClash 日志”查看启动记录"),
                            textAlign: TextAlign.center,
                            style: ui.AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          if (!ctrl.isPlugin)
                            ui.FilledButton(
                              onPressed: () => ctrl.setLogSourceIndex(1),
                              child: Text(tr("查看 OpenClash 日志")),
                            ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        StatusPill(
                          label: ctrl.logsPaused ? tr("已暂停") : tr("流式接收"),
                          tone: ctrl.logsPaused
                              ? StatusTone.warning
                              : StatusTone.success,
                          showDot: true,
                          compact: true,
                        ),
                        const SizedBox(width: 8),
                        for (final item in _levelPills) ...[
                          FlClashFilterPill(
                            label: item.$2,
                            selected: ctrl.logFilterLevel == item.$1,
                            onTap: () => ctrl.setLogFilterLevel(item.$1),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ),
                const SliverPadding(padding: EdgeInsets.only(top: 10)),
                if (filteredCore.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
                      child: DashboardCard(
                        radius: 22,
                        padding: const EdgeInsets.symmetric(
                          vertical: 28,
                          horizontal: 18,
                        ),
                        child: Center(
                          child: Text(
                            ctrl.logsPaused ? tr("日志流已暂停") : tr("等待内核输出新日志…"),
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
                    padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
                    sliver: SliverList.separated(
                      itemCount: filteredCore.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final entry = filteredCore[idx];
                        return _CoreLogRow(entry: entry);
                      },
                    ),
                  ),
              ],
            ] else ...[
              if (ctrl.loadingRunLog && ctrl.openClashRunLog.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: ui.ActivityIndicator(size: 24)),
                  ),
                )
              else if (filteredRun.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
                    child: DashboardCard(
                      radius: 22,
                      padding: const EdgeInsets.symmetric(
                        vertical: 28,
                        horizontal: 18,
                      ),
                      child: Column(
                        spacing: 10,
                        children: [
                          Text(
                            tr("暂无 OpenClash 运行日志 (/tmp/openclash.log)"),
                            style: ui.AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          ui.TonalButton(
                            label: tr("重新读取"),
                            glyph: AppIcons.refresh,
                            size: ui.TonalButtonSize.section,
                            onPressed: () =>
                                unawaited(ctrl.refreshOpenClashRunLog()),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
                  sliver: SliverList.separated(
                    itemCount: filteredRun.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, idx) {
                      final line = filteredRun[idx];
                      final lower = line.toLowerCase();
                      final isErr =
                          lower.contains('error') || lower.contains('失败');
                      final isWarn =
                          lower.contains('warn') || lower.contains('警告');
                      return DashboardCard(
                        radius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onPressed: () =>
                            copyWithToast(context, tr("日志行"), line),
                        child: Text(
                          line,
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .copyWith(
                                fontFamily: 'monospace',
                                height: 1.38,
                                color: isErr
                                    ? cs.destructive
                                    : (isWarn ? cs.warning : cs.onSurface),
                              ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _CoreLogRow extends StatelessWidget {
  const _CoreLogRow({required this.entry});
  final MihomoLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tone = switch (entry.level) {
      MihomoLogLevel.error => StatusTone.error,
      MihomoLogLevel.warning => StatusTone.warning,
      MihomoLogLevel.info => StatusTone.info,
      _ => StatusTone.muted,
    };
    final t = entry.time;
    final ts =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

    return DashboardCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      onPressed: () => copyWithToast(context, tr("内核日志"), entry.payload),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          Row(
            spacing: 6,
            children: [
              StatusPill(
                label: entry.level.label.toUpperCase(),
                tone: tone,
                compact: true,
              ),
              Text(
                ts,
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          Text(
            entry.payload,
            style: ui.AppTextStyle.caption1
                .of(context)
                .copyWith(fontFamily: 'monospace', height: 1.36),
          ),
        ],
      ),
    );
  }
}
