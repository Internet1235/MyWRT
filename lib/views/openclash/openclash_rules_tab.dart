import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../../data/openclash_controller.dart';
import '../../data/openclash_models.dart';
import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import '../../ui/perf_utils.dart';
import 'openclash_sheets.dart';

import 'package:maofan_router/ui/language.dart';

/// Tab 3: Zashboard RulesPage (Routing Rules + Rule Providers) in native Prism UI.
///
/// Every `RuleSet` rule entry in the Rules tab AND every entry in Rule Providers
/// includes its own individual update button so rule sets can be refreshed in place.
class OpenClashRulesTab extends StatefulWidget {
  const OpenClashRulesTab({
    super.key,
    required this.ctrl,
    required this.scrollController,
    required this.searchVisible,
    required this.searchController,
    required this.onJumpOverview,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final OpenClashController ctrl;
  final ScrollController scrollController;
  final ValueNotifier<bool> searchVisible;
  final TextEditingController searchController;
  final VoidCallback onJumpOverview;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<OpenClashRulesTab> createState() => _OpenClashRulesTabState();
}

class _OpenClashRulesTabState extends State<OpenClashRulesTab> {
  int _section = 0; // 0 = rules, 1 = rule providers
  String _typeFilter = 'all';
  late TabVisibilityListenable _viewListenable;

  // Memoized rule filtering & provider lookup so unrelated rebuilds (keyboard
  // resize, status ticks) never rescan thousands of Clash rules.
  List<MihomoRule>? _cachedRulesRef;
  String _cachedRuleType = '';
  String _cachedRuleQuery = '';
  List<MihomoRule> _cachedFilteredRules = const [];

  List<MihomoRuleProvider>? _cachedProvidersRef;
  Map<String, MihomoRuleProvider> _cachedProviderByName = const {};

  Map<String, MihomoRuleProvider> _providerMapFor(
    List<MihomoRuleProvider> providers,
  ) {
    if (identical(_cachedProvidersRef, providers)) {
      return _cachedProviderByName;
    }
    _cachedProvidersRef = providers;
    _cachedProviderByName = {
      for (final p in providers) p.name.toLowerCase(): p,
    };
    return _cachedProviderByName;
  }

  List<MihomoRule> _filteredRulesFor(List<MihomoRule> rules, String query) {
    if (identical(_cachedRulesRef, rules) &&
        _cachedRuleType == _typeFilter &&
        _cachedRuleQuery == query) {
      return _cachedFilteredRules;
    }
    _cachedRulesRef = rules;
    _cachedRuleType = _typeFilter;
    _cachedRuleQuery = query;
    if (_typeFilter == 'all' && query.isEmpty) {
      _cachedFilteredRules = rules;
      return _cachedFilteredRules;
    }
    final out = <MihomoRule>[];
    for (final r in rules) {
      if (!_matchesTypeFilter(r)) continue;
      if (query.isNotEmpty &&
          !r.payload.toLowerCase().contains(query) &&
          !r.proxy.toLowerCase().contains(query) &&
          !r.type.toLowerCase().contains(query)) {
        continue;
      }
      out.add(r);
    }
    _cachedFilteredRules = out;
    return out;
  }

  static const _typeChoices = [
    ('all', '全部'),
    ('domain', 'Domain'),
    ('ip', 'IP'),
    ('ruleset', 'RuleSet'),
    ('geo', 'Geo'),
    ('process', 'Process'),
    ('match', 'Match'),
  ];

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [widget.ctrl.statusRevision, widget.ctrl.rulesRevision],
    pageController: widget.pageController,
    activeTabListenable: widget.activeTabListenable,
    tabIndex: widget.tabIndex,
  );

  @override
  void initState() {
    super.initState();
    _viewListenable = _createListenable();
    widget.searchController.addListener(_onSearchChanged);
    widget.searchVisible.addListener(_onSearchChanged);
  }

  @override
  void didUpdateWidget(covariant OpenClashRulesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ctrl != widget.ctrl ||
        oldWidget.pageController != widget.pageController ||
        oldWidget.activeTabListenable != widget.activeTabListenable ||
        oldWidget.tabIndex != widget.tabIndex) {
      _viewListenable.dispose();
      _viewListenable = _createListenable();
    }
  }

  @override
  void dispose() {
    _viewListenable.dispose();
    widget.searchController.removeListener(_onSearchChanged);
    widget.searchVisible.removeListener(_onSearchChanged);
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  bool _isRuleSet(MihomoRule r) {
    final t = r.type.toLowerCase();
    return t.contains('ruleset') || t.contains('rule-set');
  }

  bool _matchesTypeFilter(MihomoRule r) {
    if (_typeFilter == 'all') return true;
    final t = r.type.toLowerCase();
    return switch (_typeFilter) {
      'domain' => t.contains('domain'),
      'ip' => t.contains('ip') && !t.contains('geoip'),
      'ruleset' => _isRuleSet(r),
      'geo' => t.contains('geo'),
      'process' => t.contains('process'),
      'match' => t == 'match',
      _ => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final cs = context.colorScheme;
    final topPad = MediaQuery.paddingOf(context).top;

    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        if (!ctrl.mihomoConnected) {
          return ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, 114),
            children: [
              DashboardCard(
                padding: const EdgeInsets.symmetric(
                  vertical: 32,
                  horizontal: 20,
                ),
                child: Column(
                  spacing: 12,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.rules,
                      size: 30,
                      color: cs.onSurfaceVariant,
                    ),
                    Text(
                      tr("未连接到控制面板"),
                      style: ui.AppTextStyle.headline.of(context),
                    ),
                    ui.FilledButton(
                      onPressed: widget.onJumpOverview,
                      child: Text(tr("前往概览")),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        final query = widget.searchVisible.value
            ? widget.searchController.text.trim().toLowerCase()
            : '';

        final providerByName = _providerMapFor(ctrl.ruleProviders);

        final filteredRules = _section == 0
            ? _filteredRulesFor(ctrl.rules, query)
            : const <MihomoRule>[];

        final filteredProviders = <MihomoRuleProvider>[];
        if (_section == 1) {
          for (final p in ctrl.ruleProviders) {
            if (query.isNotEmpty &&
                !p.name.toLowerCase().contains(query) &&
                !p.behavior.toLowerCase().contains(query)) {
              continue;
            }
            filteredProviders.add(p);
          }
        }

        return CustomScrollView(
          controller: widget.scrollController,
          slivers: [
            SliverPadding(padding: EdgeInsets.only(top: topPad + 8)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: ui.SegmentedControl<int>(
                  value: _section,
                  onChanged: (v) => setState(() => _section = v),
                  segments: [
                    (
                      0,
                      tr("分流规则 ({0})", [
                        ctrl.rulesLoaded ? ctrl.rules.length : '—',
                      ]),
                    ),
                    (1, tr("规则集合 ({0})", [ctrl.ruleProviders.length])),
                  ],
                ),
              ),
            ),
            if (_section == 0) ...[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _typeChoices.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, idx) {
                      final item = _typeChoices[idx];
                      return FlClashFilterPill(
                        label: item.$2,
                        selected: _typeFilter == item.$1,
                        onTap: () => setState(() => _typeFilter = item.$1),
                      );
                    },
                  ),
                ),
              ),
              const SliverPadding(padding: EdgeInsets.only(top: 10)),
              if (ctrl.loadingRules && ctrl.rules.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: ui.ActivityIndicator(size: 24)),
                  ),
                )
              else if (filteredRules.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 114),
                    child: DashboardCard(
                      radius: 22,
                      padding: const EdgeInsets.symmetric(
                        vertical: 28,
                        horizontal: 18,
                      ),
                      child: Center(
                        child: Text(
                          ctrl.rulesUnreported
                              ? tr("内核未提供分流规则列表")
                              : tr("没有匹配的分流规则"),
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 114),
                  sliver: SliverList.separated(
                    itemCount: filteredRules.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final r = filteredRules[idx];
                      final isSet = _isRuleSet(r);
                      final matchedProvider = isSet
                          ? providerByName[r.payload.toLowerCase()]
                          : null;
                      final providerName =
                          matchedProvider?.name ??
                          (isSet && r.payload.isNotEmpty ? r.payload : null);
                      final canUpdate =
                          ctrl.supportsProviderActions &&
                          providerName != null &&
                          (matchedProvider == null ||
                              matchedProvider.vehicleType.toLowerCase() !=
                                  'inline');
                      final busy =
                          providerName != null &&
                          ctrl.updatingRuleProviders.contains(providerName);

                      return _RuleCard(
                        rule: r,
                        provider: matchedProvider,
                        updating: busy,
                        onUpdateRuleSet: canUpdate
                            ? () async {
                                final res = await ctrl.updateRuleProvider(
                                  providerName,
                                );
                                if (context.mounted) {
                                  showActionToast(context, res);
                                }
                              }
                            : null,
                      );
                    },
                  ),
                ),
            ] else ...[
              if (filteredProviders.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 114),
                    child: DashboardCard(
                      radius: 22,
                      padding: const EdgeInsets.symmetric(
                        vertical: 28,
                        horizontal: 18,
                      ),
                      child: Center(
                        child: Text(
                          tr("当前配置未包含规则集合 (Rule Providers)"),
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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 114),
                  sliver: SliverList.separated(
                    itemCount: filteredProviders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final p = filteredProviders[idx];
                      final busy = ctrl.updatingRuleProviders.contains(p.name);
                      final canUpdate =
                          ctrl.supportsProviderActions &&
                          p.vehicleType.toLowerCase() != 'inline';
                      return _RuleProviderCard(
                        provider: p,
                        busy: busy,
                        onUpdate: canUpdate
                            ? () async {
                                final res = await ctrl.updateRuleProvider(
                                  p.name,
                                );
                                if (context.mounted) {
                                  showActionToast(context, res);
                                }
                              }
                            : null,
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

class _RuleCard extends StatelessWidget {
  const _RuleCard({
    required this.rule,
    this.provider,
    this.updating = false,
    this.onUpdateRuleSet,
  });

  final MihomoRule rule;
  final MihomoRuleProvider? provider;
  final bool updating;
  final VoidCallback? onUpdateRuleSet;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final proxyTone = switch (rule.proxy.toUpperCase()) {
      'DIRECT' => StatusTone.success,
      'REJECT' || 'REJECT-DROP' => StatusTone.error,
      _ => StatusTone.info,
    };

    return DashboardCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      onPressed: () => copyWithToast(
        context,
        tr("规则内容"),
        rule.payload.isEmpty
            ? '${rule.type},${rule.proxy}'
            : '${rule.type},${rule.payload},${rule.proxy}',
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              Text(
                '#${rule.index}',
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(color: cs.onSurfaceVariant),
              ),
              Expanded(
                child: Text(
                  rule.payload.isEmpty ? tr("(全部兜底匹配)") : rule.payload,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.subheadline.of(
                    context,
                    emphasized: true,
                  ),
                ),
              ),
              StatusPill(label: rule.proxy, tone: proxyTone, compact: true),
            ],
          ),
          Row(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusPill(
                      label: rule.type,
                      tone: onUpdateRuleSet != null
                          ? StatusTone.info
                          : StatusTone.muted,
                      compact: true,
                    ),
                    if (rule.size >= 0)
                      StatusPill(
                        label: tr("{0} 条目", [rule.size]),
                        tone: StatusTone.muted,
                        compact: true,
                      )
                    else if (provider != null && provider!.ruleCount > 0)
                      StatusPill(
                        label: tr("{0} 条目", [provider!.ruleCount]),
                        tone: StatusTone.muted,
                        compact: true,
                      ),
                    if (provider?.updatedAt != null)
                      StatusPill(
                        label: _relativeTime(provider!.updatedAt!),
                        tone: StatusTone.muted,
                        compact: true,
                      ),
                    if (rule.hitCount != null && rule.hitCount! > 0)
                      StatusPill(
                        label: tr("命中 {0}", [rule.hitCount]),
                        tone: StatusTone.warning,
                        compact: true,
                      ),
                  ],
                ),
              ),
              if (onUpdateRuleSet != null)
                ui.TonalButton(
                  label: updating ? tr("更新中") : tr("更新"),
                  glyph: updating ? null : AppIcons.refresh,
                  size: ui.TonalButtonSize.compact,
                  onPressed: updating ? null : onUpdateRuleSet,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RuleProviderCard extends StatelessWidget {
  const _RuleProviderCard({
    required this.provider,
    required this.busy,
    this.onUpdate,
  });

  final MihomoRuleProvider provider;
  final bool busy;
  final VoidCallback? onUpdate;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final updatedLabel = provider.updatedAt != null
        ? _relativeTime(provider.updatedAt!)
        : tr("本地文件");

    return DashboardCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Text(
                  provider.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.subheadline.of(
                    context,
                    emphasized: true,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusPill(
                      label: provider.behavior,
                      tone: StatusTone.info,
                      compact: true,
                    ),
                    StatusPill(
                      label: tr("{0} 条", [provider.ruleCount]),
                      tone: StatusTone.muted,
                      compact: true,
                    ),
                    StatusPill(
                      label: provider.format.toUpperCase(),
                      tone: StatusTone.muted,
                      compact: true,
                    ),
                  ],
                ),
                Text(
                  '${provider.vehicleType} · $updatedLabel',
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (onUpdate != null)
            ui.TonalButton(
              label: busy ? tr("更新中") : tr("更新"),
              glyph: busy ? null : AppIcons.refresh,
              size: ui.TonalButtonSize.compact,
              onPressed: busy ? null : onUpdate,
            ),
        ],
      ),
    );
  }
}

String _relativeTime(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60) return tr("刚刚更新");
  if (diff.inMinutes < 60) return tr("{0} 分钟前", [diff.inMinutes]);
  if (diff.inHours < 24) return tr("{0} 小时前", [diff.inHours]);
  return tr("{0} 天前", [diff.inDays]);
}
