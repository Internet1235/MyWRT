import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/views/apps_view.dart';
import 'package:prism_ui/prism_ui.dart' as ui;
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/ubus_client.dart';

Future<UbusClient> connect(
  List<Object?> Function(String method, Map<String, dynamic> params) reply,
) async {
  final client = UbusClient(
    postOverride: (_, body) async {
      final req = jsonDecode(body);
      final p = req['params'];
      final rpc = '${p[1]}.${p[2]}';
      final result = rpc == 'session.login'
          ? [
              0,
              {'ubus_rpc_session': 'session'},
            ]
          : reply(rpc, p[3]);
      return jsonEncode({'id': req['id'], 'result': result});
    },
  );
  addTearDown(client.dispose);
  await client.login(
    baseUrl: 'http://router',
    username: 'root',
    password: 'test',
  );
  return client;
}

void main() {
  testWidgets('iOS Apps shows standard UU and additional LuCI apps', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final prefs = PrefsStore.inMemory();
    await prefs.setString('language', 'zh_CN');
    final store = RouterStore(prefs: prefs);
    addTearDown(store.dispose);
    await store.init();
    await store.enterDemoMode();
    store.stopPolling();
    await tester.pumpWidget(MaofanRouterApp(store: store));
    await tester.pump(const Duration(seconds: 1));
    tester
        .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
        .onSelected(2);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    store.uuBooster = const UuBooster(
      configName: 'uugamebooster',
      section: 'cfg01',
      running: true,
    );
    store.notifyAppsUpdated();
    await tester.pump();
    final scroll = tester.widget<AppsView>(find.byType(AppsView)).controller!;
    for (
      var i = 0;
      i < 10 && find.text('uugamebooster').evaluate().isEmpty;
      i++
    ) {
      scroll.jumpTo(scroll.offset + 210);
      await tester.pump();
    }
    expect(find.text('uugamebooster'), findsOneWidget);
    await Scrollable.ensureVisible(
      tester.element(find.text('管理加速器')),
      alignment: 0.5,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('其他已装应用'), findsOneWidget);
    await tester.tap(find.text('管理加速器'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 90));
    }
    expect(find.text('启用加速器'), findsOneWidget);
    expect(find.text('代理共存'), findsNothing);
    expect(find.text('保存并应用'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  const standard = RouterService(
    name: 'uugamebooster',
    enabled: true,
    running: true,
  );
  const legacy = RouterService(
    name: 'uuplugin',
    enabled: false,
    running: false,
  );

  test('Standard UU uses the actual section even with a stale uuplugin service or missing rc.list', () async {
    final writes = <Map<String, dynamic>>[];
    final client = await connect((method, p) {
      if (method == 'uci.get') {
        if (p['config'] != standard.name) return [4];
        return [
          0,
          {
            'values': {
              'cfg0199': {'.type': standard.name, 'enabled': '1'},
            },
          },
        ];
      }
      writes.add(p);
      return [0, {}];
    });
    for (final services in <List<RouterService>>[
      [standard],
      [legacy, standard],
      [],
    ]) {
      final uu = await client.fetchUuBooster(services);
      expect(uu.isUuPlugin, isFalse);
      expect(uu.running, isTrue);
      writes.clear();
      await client.applyUuBooster(UuBooster.fromJson(uu.toJson()), {
        'enabled': '0',
        'arch': 'oem',
      });
      expect(writes, [
        {
          'config': standard.name,
          'section': 'cfg0199',
          'values': {'enabled': '0'},
        },
        {'config': standard.name},
        {'name': standard.name, 'action': 'stop'},
      ]);
    }
  });

  test(
    'A service without readable UU settings never writes a guessed UCI section',
    () async {
      final writes = <String>[];
      final client = await connect((method, p) {
        if (method == 'uci.get') return [4];
        writes.add("$method ${p['name']} ${p['action']}");
        return [0, {}];
      });
      final uu = await client.fetchUuBooster([standard]);
      expect(uu.serviceOnly, isTrue);
      await client.applyUuBooster(uu, {'enabled': '0'});
      expect(writes, ['rc.init uugamebooster stop']);
    },
  );

  test('LuCI app discovery merges menu and Lua entries, preserves routes and actual service names', () async {
    final client = await connect((method, p) {
      final path = p['path'] as String;
      if (method == 'file.list') {
        final files = path.endsWith('menu.d')
            ? [
                'luci-app-uugamebooster.json',
                'luci-app-firewall.json',
                'luci-app-testnas.json',
                'luci-app-broken.json',
              ]
            : ['testnas.lua', 'legacy.lua', 'uuplugin.lua'];
        return [
          0,
          {
            'entries': [
              for (final name in files) {'name': name},
            ],
          },
        ];
      }
      if (path.endsWith('legacy.lua')) {
        return [
          0,
          {'data': 'entry({"admin","vpn","old"}, cbi("legacy"), _("Legacy"))'},
        ];
      }
      if (path.endsWith('broken.json')) {
        return [
          0,
          {'data': '{'},
        ];
      }
      return [
        0,
        {
          'data': jsonEncode({
            'admin/nas/configure': {'title': 'Test NAS'},
          }),
        },
      ];
    });
    final apps = await client.fetchInstalledRouterApps([
      standard,
      legacy,
      const RouterService(name: 'TestNAS', enabled: false, running: true),
      const RouterService(name: 'dockerd', enabled: true, running: false),
    ]);
    expect(
      apps.map((a) => a.id),
      unorderedEquals(['testnas', 'dockerman', 'broken', 'legacy']),
    );
    expect(apps.first.serviceName, 'TestNAS');
    expect(apps.first.luciPath, 'admin/nas/configure');
    final legacyApp = apps.singleWhere((a) => a.id == 'legacy');
    expect(legacyApp.hasService, isFalse);
    expect(legacyApp.luciPath, 'admin/vpn/old');
    expect(apps.singleWhere((a) => a.id == 'dockerman').serviceName, 'dockerd');
  });
}
