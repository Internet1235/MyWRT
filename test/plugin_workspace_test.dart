import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/openclash_controller.dart';
import 'package:maofan_router/data/openclash_models.dart';
import 'package:maofan_router/data/plugin_runtime.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/ui/localizations.dart';
import 'package:maofan_router/views/openclash/flclash_components.dart';
import 'package:maofan_router/views/openclash/openclash_workspace.dart';
import 'package:maofan_router/views/plugin_runtime_page.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  test('sing-box advertises exact mode names; copy preserves list', () {
    final config = MihomoConfigs.fromJson({
      'mode': 'Rule',
      'mode-list': ['Rule', 'Global', 'Direct', 'Global', '', null],
    });
    expect(config.modeList, ['Rule', 'Global', 'Direct']);
    expect(config.copyWith(mode: 'Global').modeList, config.modeList);
    expect(config.copyWith(mode: 'Global').normalizedMode, 'global');
  });

  for (final (id, known, conflict) in [
    ('nikki', true, false),
    ('nikkic', true, false),
    ('momo', true, false),
    ('nikki', false, false),
    ('momo', false, false),
    ('nikki', false, true),
  ]) {
    testWidgets(
      '$id known=$known conflict=$conflict entry always opens shared workspace',
      (tester) async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        final plugin = PluginRuntime(
          id,
          manageable: known,
          enabled: false,
          conflict: conflict,
        );
        store.plugins = [plugin];
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final scheme = ui.ColorScheme.fromSeed(
          seedColor: const Color(0xFF007AFF),
          brightness: Brightness.light,
        );
        await tester.pumpWidget(
          ui.PrismApp(
            theme: ui.ThemeData(colorScheme: scheme),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              MaofanLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
            ],
            builder: (context, child) => ui.ViewScope(
              size: MediaQuery.sizeOf(context),
              isMobile: true,
              child: ui.KeyboardInsetHold(child: child!),
            ),
            home: ui.PrismScaffold(
              bar: const PreferredSize(
                preferredSize: Size.zero,
                child: SizedBox.shrink(),
              ),
              body: ListView(
                children: [
                  PluginEntry(
                    store: store,
                    plugin: plugin,
                    busy: false,
                    control: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('控制面板'));
        await tester.pumpAndSettle();
        expect(find.byType(OpenClashPage), findsOneWidget);
        expect(find.byType(ui.NavigationDock), findsOneWidget);
        expect(find.byType(FlClashStartToggleButton), findsOneWidget);
        expect(
          tester
                  .widget<FlClashStartToggleButton>(
                    find.byType(FlClashStartToggleButton),
                  )
                  .onPressed !=
              null,
          known && !conflict,
        );
        expect(find.text('概览'), findsOneWidget);
        expect(find.text('代理'), findsOneWidget);
        expect(find.text('实时连接'), findsOneWidget);
        expect(find.text('规则'), findsOneWidget);
        expect(find.byTooltip('OpenClash 设置'), findsNothing);
        expect(find.text(plugin.title), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  test(
    'shared controller uses independent demo backend for each plugin',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final store = RouterStore(prefs: PrefsStore.inMemory());
      addTearDown(store.dispose);
      expect((await store.enterDemoMode()).ok, isTrue);
      await store.refreshApps();
      final nikki = store.plugins.singleWhere((p) => p.id == 'nikki');
      final momo = store.plugins.singleWhere((p) => p.id == 'momo');
      final nc = OpenClashController(store: store, initialPlugin: nikki);
      final mc = OpenClashController(store: store, initialPlugin: momo);
      addTearDown(nc.dispose);
      addTearDown(mc.dispose);
      await nc.init();
      await mc.init();
      expect(nc.mihomoConnected, isTrue);
      expect(mc.mihomoConnected, isTrue);
      expect(mc.outboundModes, contains('global'));
      mc.version = const MihomoVersion(version: 'sing-box 1.12.25');
      expect(mc.pluginVersionLabel, 'sing-box 1.12.25');
      const automatic = MihomoProxyNode(
        name: 'Auto',
        type: 'URLTest',
        all: ['x'],
      );
      const selector = MihomoProxyNode(
        name: 'Manual',
        type: 'Selector',
        all: ['x'],
      );
      expect(mc.canSelectProxyGroup(automatic), isFalse);
      expect(mc.canSelectProxyGroup(selector), isTrue);
      expect(nc.canSelectProxyGroup(automatic), isTrue);
      expect(mc.supportsProviderActions, isFalse);
      expect(mc.supportsFixedAutoGroup, isFalse);
      expect((await mc.unfixGroup('Auto')).ok, isFalse);
      expect((await mc.reloadCoreConfig()).ok, isFalse);
      expect((await mc.updateProxyProvider('missing')).ok, isFalse);
      expect((await mc.updateRuleProvider('missing')).ok, isFalse);
      final nikkiMode = nc.configs.mode;
      expect((await mc.setOutboundMode('global')).ok, isTrue);
      expect(mc.configs.normalizedMode, 'global');
      expect(nc.configs.mode, nikkiMode);
      final before = mc.plugin!;
      expect(
        (await mc.controlService('stop', expectedPlugin: before)).ok,
        isTrue,
      );
      expect(mc.serviceRunning, isFalse);
      expect(mc.mihomoConnected, isFalse);
      expect(nc.serviceRunning, isTrue);
      expect(
        (await mc.controlService('start', expectedPlugin: before)).ok,
        isFalse,
      );
      expect(
        (await mc.controlService('start', expectedPlugin: mc.plugin)).ok,
        isTrue,
      );
      expect(mc.serviceRunning, isTrue);
      expect(mc.mihomoConnected, isTrue);
    },
  );
}
