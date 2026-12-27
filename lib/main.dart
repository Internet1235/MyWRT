import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/ios_scroll.dart';

import 'data/app_logger.dart';
import 'data/router_store.dart';
import 'ui/app_icons.dart';
import 'ui/dashboard_chrome.dart';
import 'ui/localizations.dart';
import 'ui/language.dart';
import 'ui/ios_navigation.dart';
import 'ui/perf_utils.dart';
import 'views/apps_view.dart';
import 'views/clients_view.dart';
import 'views/config_view.dart';
import 'views/dashboard_view.dart';
import 'views/login_view.dart';
import 'views/openclash/flclash_components.dart';
import 'views/packages_view.dart';
import 'views/router_manager_sheet.dart';
import 'views/settings_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  IOSControl.registered = defaultTargetPlatform == TargetPlatform.iOS;
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  final prevFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    prevFlutterError?.call(details);
    // Settings observes the log. Notifying its listeners during build would
    // recursively report setState-during-build errors and mask the first error.
    final message = details.exceptionAsString();
    scheduleMicrotask(() => AppLogger.instance.error(
      'Flutter', message, null, details.stack,
    ));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.instance.error('Zone', tr("未捕获异常"), error, stack);
    return false;
  };
  runApp(const MaofanRouterApp());
}

class MaofanRouterApp extends StatefulWidget {
  const MaofanRouterApp({super.key, this.store});

  final RouterStore? store;

  @override
  State<MaofanRouterApp> createState() => _MaofanRouterAppState();
}

class _MaofanRouterAppState extends State<MaofanRouterApp>
    with WidgetsBindingObserver {
  late final RouterStore _store = widget.store ?? RouterStore();
  late final bool _ownsStore = widget.store == null;

  // Cached ThemeData so background snapshot ticks never re-run HCT color math
  // or trigger ThemeCrossFade snapshots.
  (int, String, bool)? _cachedThemeKey;
  late ui.ThemeData _lightTheme;
  late ui.ThemeData _darkTheme;
  double? _iosCornerRadius;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ensureThemes();
    if (IOSControl.enabled) {
      // Prepare the four masks alongside startup so UIKit never needs to
      // lay out a label-only home bar before its icons arrive.
      unawaited(IOSGlyphs.masks(const [
        (AppIcons.dashboard, 1.0),
        (AppIcons.devices, 1.0),
        (AppIcons.apps, 1.0),
        (AppIcons.config, 1.0),
      ]));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_readDisplayRadius());
      });
    }
    if (!_store.initialized) {
      unawaited(_store.init());
    }
  }

  Future<void> _readDisplayRadius() async {
    try {
      final radius = await const MethodChannel('maofan_router/prefs')
          .invokeMethod<double>('displayCornerRadius');
      if (mounted && radius != null && radius > 0 && radius.isFinite) {
        setState(() => _iosCornerRadius = radius);
      }
    } on MissingPluginException {
      // Hosts without the iOS bridge use the safe-area estimate below.
    } on PlatformException {
      // A window may be unavailable while the scene is changing.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsStore) {
      _store.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_store.languageKey == 'system') setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      AppLogger.instance.info('Lifecycle', tr("应用进入后台，刷新日志持久化"));
      unawaited(AppLogger.instance.flush());
    } else if (state == AppLifecycleState.resumed) {
      AppLogger.instance.info('Lifecycle', tr("应用回到前台"));
    }
    if (!_store.loggedIn) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(_store.refreshSnapshot());
      _store.startPolling();
    } else if (state == AppLifecycleState.paused) {
      _store.stopPolling();
    }
  }

  @override
  void didHaveMemoryPressure() {
    AppLogger.instance.warn('Lifecycle', tr("收到系统内存紧张通知，清理图片与列表缓存"));
    _store.handleMemoryPressure();
    PaintingBinding.instance.imageCache.clear();
  }

  void _ensureThemes() {
    final key = (_store.seedArgb, _store.colorStyleKey, _store.pureBlack);
    if (_cachedThemeKey == key) return;
    _cachedThemeKey = key;
    final lightScheme = ui.ColorScheme.fromSeed(
      seedColor: _store.seedColor,
      brightness: Brightness.light,
      style: _store.colorStyle,
    );
    final baseDarkScheme = ui.ColorScheme.fromSeed(
      seedColor: _store.seedColor,
      brightness: Brightness.dark,
      style: _store.colorStyle,
    );
    final darkScheme = _store.pureBlack
        ? baseDarkScheme.toPureBlack(true)
        : baseDarkScheme;
    _lightTheme = ui.ThemeData(colorScheme: lightScheme);
    // Keep bottom sheets cleanly elevated above dark / pureBlack surfaces
    // matching FlClash's visual separation.
    _darkTheme = ui.ThemeData(colorScheme: darkScheme);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store.appRevision,
      builder: (context, _) {
        _ensureThemes();
        final locale = resolveLanguage(_store.languageKey, WidgetsBinding.instance.platformDispatcher.locales);
        appLanguage = locale;
        return ui.PrismApp(
          title: 'MyWRT',
          debugShowCheckedModeBanner: false,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          themeMode: _store.themeMode,
          liquidGlass: _store.liquidGlassQuality,
          locale: locale,
          supportedLocales: appLocales,
          localizationsDelegates: const [
            MaofanLocalizationsDelegate(),
            GlobalWidgetsLocalizations.delegate,
          ],
          builder: (context, child) {
            final size = MediaQuery.sizeOf(context);
            final content = ui.ViewScope(
              size: size,
              isMobile: size.width < 700,
              child: ui.KeyboardInsetHold(child: child!),
            );
            if (!IOSControl.enabled) return content;
            final media = MediaQuery.of(context);
            if (media.displayCornerRadii != null) return content;
            final top = media.viewPadding.top;
            final radius = _iosCornerRadius ??
                (top >= 59 ? top : top >= 44 ? 44.0 : 0.0);
            return MediaQuery(
              data: media.applyDisplayCornerRadii(BorderRadius.circular(radius)),
              child: content,
            );
          },
          home: !_store.initialized
              ? const ui.Surface(
                  child: Center(child: ui.ActivityIndicator.page()),
                )
              : !_store.loggedIn
              ? LoginView(store: _store)
              : RouterShell(store: _store),
        );
      },
    );
  }
}

class RouterShell extends StatefulWidget {
  const RouterShell({super.key, required this.store});

  final RouterStore store;

  @override
  State<RouterShell> createState() => _RouterShellState();
}

class _RouterShellState extends State<RouterShell> with WidgetsBindingObserver {
  final PageController _pageController = PageController();
  final List<ScrollController> _scrolls = List.generate(
    4,
    (_) => PageListController(),
  );
  final ValueNotifier<int> _tabNotifier = ValueNotifier(0);
  final ValueNotifier<int> _titleRevision = ValueNotifier(0);
  final ValueNotifier<bool> _idleSearchVisible = ValueNotifier(false);
  final TextEditingController _idleSearchCtrl = TextEditingController();
  final ValueNotifier<bool> _clientsSearchVisible = ValueNotifier(false);
  final TextEditingController _clientsSearchCtrl = TextEditingController();
  final DockScrollCollapseController _dockCollapse =
      DockScrollCollapseController();
  late MergedListenable _barListenable;
  String _lastRouterTitle = '';
  int _selected = 0;
  bool _animatingToPage = false;
  int _tabTransition = 0;
  bool _appsLoaded = false;
  bool _configLoaded = false;
  IOSNavigation? _iosNavigation;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    final locale = Localizations.localeOf(context);
    final navigation = _iosNavigation ??= IOSNavigation((index) {
      // Never dismiss an editor or a confirmation dialog for a shortcut.
      if (mounted && _pageController.hasClients &&
          ModalRoute.of(context)?.isCurrent == true &&
          !widget.store.dashboardEditing) {
        _selectTab(index);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        navigation.attach(locale, [tr("主页"), tr("终端"), tr("应用"), tr("配置")]);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastRouterTitle = widget.store.activeRouterDisplayName;
    widget.store.snapshotRevision.addListener(_syncRouterTitleFromSnapshot);
    _barListenable = _createBarListenable(widget.store);
  }

  @override
  void didUpdateWidget(covariant RouterShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.snapshotRevision.removeListener(
        _syncRouterTitleFromSnapshot,
      );
      _barListenable.dispose();
      _lastRouterTitle = widget.store.activeRouterDisplayName;
      widget.store.snapshotRevision.addListener(_syncRouterTitleFromSnapshot);
      _barListenable = _createBarListenable(widget.store);
    }
  }

  MergedListenable _createBarListenable(RouterStore store) {
    return MergedListenable([
      _tabNotifier,
      _titleRevision,
      _clientsSearchVisible,
      store.dashboardLayoutRevision,
      store.clientsFilterRevision,
      store.appRevision,
      store.appsRevision,
      store.profilesRevision,
    ]);
  }

  void _syncRouterTitleFromSnapshot() {
    final next = widget.store.activeRouterDisplayName;
    if (next != _lastRouterTitle) {
      _lastRouterTitle = next;
      _titleRevision.value++;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _iosNavigation?.dispose();
    widget.store.snapshotRevision.removeListener(_syncRouterTitleFromSnapshot);
    _barListenable.dispose();
    _titleRevision.dispose();
    _idleSearchVisible.dispose();
    _idleSearchCtrl.dispose();
    _clientsSearchVisible.dispose();
    _clientsSearchCtrl.dispose();
    _dockCollapse.dispose();
    _pageController.dispose();
    for (final c in _scrolls) {
      c.dispose();
    }
    _tabNotifier.dispose();
    super.dispose();
  }

  void _closeClientsSearch() {
    if (_clientsSearchVisible.value) {
      _clientsSearchVisible.value = false;
      _clientsSearchCtrl.clear();
    }
    dismissKeyboardFocus();
  }

  void _toggleClientsSearch() {
    final next = !_clientsSearchVisible.value;
    _clientsSearchVisible.value = next;
    if (!next) {
      _clientsSearchCtrl.clear();
      dismissKeyboardFocus();
    }
  }

  @override
  void handleStatusBarTap() {
    if (_iosNavigation == null ||
        _animatingToPage ||
        ModalRoute.of(context)?.isCurrent != true ||
        widget.store.dashboardEditing) {
      return;
    }
    _dockCollapse.expand();
    _scrollToTop(_selected);
  }

  void _scrollToTop(int index) {
    final c = _scrolls[index];
    if (c.positions.length == 1 && c.offset > 0) {
      c.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _selectTab(int index) {
    _closeClientsSearch();
    _dockCollapse.expand();
    if (index == _selected) {
      _scrollToTop(index);
      return;
    }
    if (widget.store.dashboardEditing) {
      widget.store.setDashboardEditing(false);
    }
    setState(() => _selected = index);
    _tabNotifier.value = index;
    _animatingToPage = true;
    final transition = ++_tabTransition;
    final distance = (index - (_pageController.page?.round() ?? index)).abs();
    final future = distance > 1
        ? (() {
            _pageController.jumpToPage(index);
            return Future<void>.value();
          })()
        : _pageController.animateToPage(
            index,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
    unawaited(
      future.whenComplete(() {
        // An interrupted page animation also completes. Only the latest
        // tap may release the selection lock or start loading its page.
        if (!mounted || transition != _tabTransition) return;
        _animatingToPage = false;
        _onTabSettled(index);
      }),
    );
  }

  void _onPageChanged(int index) {
    _closeClientsSearch();
    _dockCollapse.expand();
    if (_animatingToPage) return;
    if (widget.store.dashboardEditing && index != 0) {
      widget.store.setDashboardEditing(false);
    }
    if (_selected != index) {
      _iosNavigation?.pageChanged();
      setState(() => _selected = index);
      _tabNotifier.value = index;
    }
    // Defer any lazy fetch slightly so fling deceleration stays locked at 120fps.
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      if (mounted && _selected == index) _onTabSettled(index);
    });
  }

  void _onTabSettled(int index) {
    if (index == 2 && !_appsLoaded) {
      _appsLoaded = true;
      unawaited(
        widget.store.refreshApps(showIndicator: !widget.store.appsEverLoaded),
      );
    } else if (index == 3 && !_configLoaded) {
      _configLoaded = true;
      unawaited(widget.store.refreshNetwork(showIndicator: true));
    }
  }

  void _refreshActiveTab() {
    dismissKeyboardFocus();
    switch (_selected) {
      case 0:
      case 1:
        unawaited(widget.store.refreshSnapshot(showIndicator: true));
      case 2:
        unawaited(
          widget.store.refreshApps(showIndicator: true, forceVersionProbe: true),
        );
      case 3:
        unawaited(widget.store.refreshSnapshot(showIndicator: true));
        unawaited(widget.store.refreshNetwork());
        unawaited(widget.store.refreshSystem());
    }
  }

  void _openAppSettings() {
    dismissKeyboardFocus();
    Navigator.of(context).push(
      ui.CardPageRoute<void>(
        builder: (_) => AppSettingsPage(store: widget.store),
      ),
    );
  }

  void _openRouterSwitcher() {
    dismissKeyboardFocus();
    showRouterManagerSheet(context, widget.store);
  }

  void _openPackageManagerSheet() {
    dismissKeyboardFocus();
    showPackageManagerSheet(context, widget.store);
  }

  Widget _buildHomeTitleWidget(BuildContext context) {
    final store = widget.store;
    if (store.dashboardEditing) {
      return Text(tr("编辑主页"), maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final cs = context.colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openRouterSwitcher,
      child: ui.ElasticPress(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Flexible(
                child: Text(
                  store.activeRouterDisplayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ui.GlyphIcon(
                AppIcons.chevronDown,
                size: 14,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTitleForTab(BuildContext context, int tab) {
    if (tab == 0) return _buildHomeTitleWidget(context);
    final label = switch (tab) {
      1 => tr("终端"),
      2 => tr("应用"),
      _ => tr("配置"),
    };
    return Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
  }

  List<ui.PopupMenuItem> _homeMenuItems(BuildContext context) {
    final store = widget.store;
    return [
      ui.PopupMenuItem(
        label: tr("编辑卡片"),
        glyph: AppIcons.edit,
        onPressed: () => store.setDashboardEditing(true),
      ),
      ui.PopupMenuItem(
        label: tr("添加卡片"),
        glyph: AppIcons.plus,
        onPressed: () => showAddDashboardCardSheet(context, store),
      ),
      ui.PopupMenuItem(
        label: tr("外观模式"),
        glyph: AppIcons.palette,
        section: const ui.PopupMenuSection(),
        subItems: [
          for (final entry in [
            ('system', tr("跟随系统")),
            ('light', tr("浅色模式")),
            ('dark', tr("深色模式")),
          ])
            ui.PopupMenuItem(
              label: entry.$2,
              checked: store.themeModeKey == entry.$1,
              onPressed: () => unawaited(store.setThemeModeKey(entry.$1)),
            ),
        ],
      ),
      ui.PopupMenuItem(
        label: tr("刷新频率"),
        glyph: AppIcons.timer,
        subItems: [
          for (final sec in const [2, 3, 5, 10])
            ui.PopupMenuItem(
              label: tr("{0} 秒", [sec]),
              checked: store.refreshSeconds == sec,
              onPressed: () => unawaited(store.setRefreshSeconds(sec)),
            ),
        ],
      ),
      ui.PopupMenuItem(
        label: tr("恢复默认布局"),
        glyph: AppIcons.reset,
        section: const ui.PopupMenuSection(),
        onPressed: () {
          unawaited(store.resetDashboardCards());
          showToast(context, tr("已恢复默认卡片布局"), level: ui.BannerLevel.success);
        },
      ),
    ];
  }

  List<ui.PopupMenuItem> _clientsMenuItems() {
    final store = widget.store;
    return buildClientFilterMenuItems(store, includeStatusAndDirection: true);
  }

  List<ui.PopupMenuItem> _appsMenuItems(BuildContext context) {
    final store = widget.store;
    return [
      ui.PopupMenuItem(
        label: tr("刷新应用状态"),
        glyph: AppIcons.refresh,
        onPressed: () => unawaited(store.refreshApps(showIndicator: true)),
      ),
      ui.PopupMenuItem(
        label: tr("软件包管理"),
        glyph: AppIcons.packageBox,
        section: const ui.PopupMenuSection(),
        onPressed: _openPackageManagerSheet,
      ),
    ];
  }

  List<ui.PopupMenuItem> _configMenuItems(BuildContext context) {
    final store = widget.store;
    return [
      ui.PopupMenuItem(
        label: tr("刷新全部配置"),
        glyph: AppIcons.refresh,
        onPressed: () {
          unawaited(store.refreshSnapshot(showIndicator: true));
          unawaited(store.refreshNetwork());
          unawaited(store.refreshSystem());
        },
      ),
      ui.PopupMenuItem(
        label: tr("重启路由器"),
        glyph: AppIcons.power,
        danger: true,
        section: const ui.PopupMenuSection(),
        onPressed: () async {
          final confirmed = await showConfirmDialog(
            context,
            title: tr("确认重启路由器"),
            message: tr("路由器将断开所有网络连接并重新启动，通常需要 60–90 秒恢复。"),
            confirmLabel: tr("立即重启"),
            destructive: true,
          );
          if (!confirmed || !context.mounted) return;
          final res = await store.rebootRouter();
          if (context.mounted) showActionToast(context, res);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: FlClashSearchScaffoldBar(
        showBack: false,
        listenable: _barListenable,
        loading: store.busyNotifier,
        searchOpen: _selected == 1 ? _clientsSearchVisible : _idleSearchVisible,
        searchController: _selected == 1 ? _clientsSearchCtrl : _idleSearchCtrl,
        searchHint: tr("搜索设备、IP、MAC…"),
        onCloseSearch: _closeClientsSearch,
        titleBuilder: (barCtx) {
          final title = Align(
            key: ValueKey(
              'tab_title_${_selected}_${store.dashboardEditing}_${store.activeProfileId}',
            ),
            alignment: AlignmentDirectional.centerStart,
            child: _buildTitleForTab(barCtx, _selected),
          );
          // The title shares the same frame as the new native button group.
          if (IOSControl.enabled) return title;
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: title,
          );
        },
        pillActionsBuilder: (barCtx) {
          if (_selected == 0 && store.dashboardEditing) {
            return [
              ui.IconButton(
                tooltip: tr("添加卡片"),
                onPressed: () => showAddDashboardCardSheet(barCtx, store),
                icon: const ui.GlyphIcon(AppIcons.plus, size: 20),
              ),
              ui.IconButton(
                tooltip: tr("恢复默认"),
                onPressed: () {
                  unawaited(store.resetDashboardCards());
                  showToast(
                    barCtx,
                    tr("已恢复默认卡片布局"),
                    level: ui.BannerLevel.success,
                  );
                },
                icon: const ui.GlyphIcon(AppIcons.reset, size: 19),
              ),
            ];
          }
          return [
            BarRefreshIconButton(
              busy: store.busyNotifier,
              onPressed: _refreshActiveTab,
            ),
            ui.IconButton(
              tooltip: tr("应用设置"),
              onPressed: _openAppSettings,
              icon: const ui.GlyphIcon(AppIcons.settings, size: 20),
            ),
          ];
        },
        standaloneActions: switch (_selected) {
          1 when !store.maofanMissing => [
            GlassCircleButton(
              tooltip: tr("搜索终端"),
              onPressed: _toggleClientsSearch,
              icon: const ui.GlyphIcon(ui.Glyphs.search, size: 20),
            ),
          ],
          _ => const [],
        },
        actions: _selected == 2
            ? [
                ui.ElasticPress(
                  child: ui.IconButton(
                    tooltip: tr("软件包管理"),
                    onPressed: _openPackageManagerSheet,
                    icon: const ui.GlyphIcon(AppIcons.plus, size: 19),
                  ),
                ),
              ]
            : const [],
        menuBuilder: (barCtx) {
          if (_selected == 0 && store.dashboardEditing) return null;
          return switch (_selected) {
            0 => () => _homeMenuItems(barCtx),
            1 => store.maofanMissing ? null : _clientsMenuItems,
            2 => () => _appsMenuItems(barCtx),
            _ => () => _configMenuItems(barCtx),
          };
        },
        accentActionBuilder: (_) {
          if (_selected == 0 && store.dashboardEditing) {
            return GlassCircleButton(
              tooltip: tr("完成编辑"),
              isSelected: true,
              onPressed: () => store.setDashboardEditing(false),
              icon: const ui.GlyphIcon(ui.Glyphs.check, size: 20),
            );
          }
          return null;
        },
      ),
      body: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: _dockCollapse.handleScrollNotification,
            child: PageView(
              controller: _pageController,
            physics: const PageScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            onPageChanged: _onPageChanged,
            children: [
              ui.KeepScope(
                child: ExcludeFocus(
                  excluding: _selected != 0,
                  child: FocusScope(
                    child: RepaintBoundary(
                      child: DashboardView(
                        store: store,
                        controller: _scrolls[0],
                        onJumpTab: _selectTab,
                        pageController: _pageController,
                        activeTabListenable: _tabNotifier,
                        tabIndex: 0,
                      ),
                    ),
                  ),
                ),
              ),
              ui.KeepScope(
                child: ExcludeFocus(
                  excluding: _selected != 1,
                  child: FocusScope(
                    child: RepaintBoundary(
                      child: ClientsView(
                        store: store,
                        controller: _scrolls[1],
                        searchVisible: _clientsSearchVisible,
                        searchController: _clientsSearchCtrl,
                        pageController: _pageController,
                        activeTabListenable: _tabNotifier,
                        tabIndex: 1,
                      ),
                    ),
                  ),
                ),
              ),
              ui.KeepScope(
                child: ExcludeFocus(
                  excluding: _selected != 2,
                  child: FocusScope(
                    child: RepaintBoundary(
                      child: AppsView(
                        store: store,
                        controller: _scrolls[2],
                        pageController: _pageController,
                        activeTabListenable: _tabNotifier,
                        tabIndex: 2,
                      ),
                    ),
                  ),
                ),
              ),
              ui.KeepScope(
                child: ExcludeFocus(
                  excluding: _selected != 3,
                  child: FocusScope(
                    child: RepaintBoundary(
                      child: ConfigTabView(
                        store: store,
                        controller: _scrolls[3],
                        pageController: _pageController,
                        activeTabListenable: _tabNotifier,
                        tabIndex: 3,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<bool>(
              valueListenable: _dockCollapse,
              builder: (_, compact, _) => ui.NavigationDock(
                compact: compact,
                destinations: [
                  ui.NavigationDockDestination(
                    glyph: AppIcons.dashboard,
                    label: tr("主页"),
                  ),
                  ui.NavigationDockDestination(
                    glyph: AppIcons.devices,
                    label: tr("终端"),
                  ),
                  ui.NavigationDockDestination(
                    glyph: AppIcons.apps,
                    label: tr("应用"),
                  ),
                  ui.NavigationDockDestination(
                    glyph: AppIcons.config,
                    label: tr("配置"),
                  ),
                ],
                selectedIndex: _selected,
                onSelected: _selectTab,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
