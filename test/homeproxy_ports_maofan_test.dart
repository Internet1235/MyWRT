import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/demo_router_backend.dart';
import 'package:maofan_router/data/format_utils.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/data/security_utils.dart';
import 'package:maofan_router/data/ubus_client.dart';
import 'package:maofan_router/data/ubus_homeproxy_ext.dart';
import 'package:maofan_router/ui/app_icons.dart';
import 'package:maofan_router/ui/localizations.dart';
import 'package:maofan_router/views/clients_view.dart';
import 'package:maofan_router/views/connections_flow_graph.dart';
import 'package:maofan_router/views/connections_view.dart';
import 'package:maofan_router/views/dashboard_view.dart';
import 'package:maofan_router/views/homeproxy/homeproxy_workspace.dart';
import 'package:maofan_router/views/network_view.dart';
import 'package:maofan_router/views/ports_page.dart';
import 'package:maofan_router/views/settings_view.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

Widget _wrapApp(Widget home, {Brightness brightness = Brightness.light}) {
  final scheme = ui.ColorScheme.fromSeed(
    seedColor: const Color(0xFF2F6BFF),
    brightness: brightness,
  );
  return ui.PrismApp(
    title: 'MyWRT Feature Test',
    theme: ui.ThemeData(colorScheme: scheme),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: const [
      MaofanLocalizationsDelegate(),
      GlobalWidgetsLocalizations.delegate,
    ],
    builder: (context, child) {
      final size = MediaQuery.sizeOf(context);
      return ui.ViewScope(
        size: size,
        isMobile: size.width < 700,
        child: child!,
      );
    },
    home: home,
  );
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 10}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 65));
  }
}

Future<void> _unmountCleanly(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('Shared utilities & parsers', () {
    test('md5Hex matches RFC 1321 test vectors', () {
      expect(md5Hex(utf8.encode('')), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(md5Hex(utf8.encode('abc')), '900150983cd24fb0d6963f7d28e17f72');
      expect(
        md5Hex(utf8.encode('message digest')),
        'f96b697d7cb7938d525a2f31aaf161d0',
      );
    });

    test(
      'extractPackageVersionFromData parses APK, OPKG, JSON and list outputs',
      () {
        const apkDb = '''
P:luci-app-homeproxy
V:2026.03.10~abc123-r1

P:sing-box
V:1.11.4-r1
''';
        expect(
          UbusClient.extractPackageVersionFromData(apkDb, 'luci-app-homeproxy'),
          '2026.03.10~abc123-r1',
        );
        expect(
          UbusClient.extractPackageVersionFromData(apkDb, 'missing-pkg'),
          isNull,
        );

        const opkgStatus = '''
Package: luci-app-passwall
Version: 25.1.1-r2
Status: install user installed
''';
        expect(
          UbusClient.extractPackageVersionFromData(
            opkgStatus,
            'luci-app-passwall',
          ),
          '25.1.1-r2',
        );

        const jsonList =
            '[{"name":"luci-theme-maofan","version":"1.3.0-r1"},{"name":"other","version":"1.0"}]';
        expect(
          UbusClient.extractPackageVersionFromData(
            jsonList,
            'luci-theme-maofan',
          ),
          '1.3.0-r1',
        );

        expect(
          UbusClient.extractPackageVersionFromData(
            'luci-app-openclash - 0.46.086-beta\n',
            'luci-app-openclash',
          ),
          '0.46.086-beta',
        );
      },
    );

    test('parseProcNetDev extracts RX/TX bytes, packets, errors and drops', () {
      const proc = '''
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo:   12345     100    0    0    0     0          0         0    12345     100    0    0    0     0       0          0
  eth1: 9876543210  5000000   3   12    0     0          0         0 1234567890  2000000   1    4    0     0       0          0
''';
      final parsed = UbusClient.parseProcNetDev(proc);
      expect(parsed.containsKey('eth1'), isTrue);
      final eth1 = parsed['eth1']!;
      expect(eth1.rxBytes, 9876543210);
      expect(eth1.rxPackets, 5000000);
      expect(eth1.rxErrors, 3);
      expect(eth1.rxDropped, 12);
      expect(eth1.txBytes, 1234567890);
      expect(eth1.txPackets, 2000000);
      expect(eth1.txErrors, 1);
      expect(eth1.txDropped, 4);
      expect(eth1.totalErrors, 4);
      expect(eth1.totalDropped, 16);
    });

    test('describeCongestion aligns with MaoFan v1.3.0 semantics', () {
      final bbr = FormatUtils.describeCongestion(
        const FeatureItem(enabled: true, label: 'BBR', mode: 'bbr'),
      );
      expect(bbr.isBbr, isTrue);
      expect(bbr.tone, 'success');

      final cubic = FormatUtils.describeCongestion(
        const FeatureItem(enabled: false, label: 'CUBIC', mode: 'cubic'),
      );
      expect(cubic.isBbr, isFalse);
      expect(cubic.tone, 'info');

      final other = FormatUtils.describeCongestion(
        const FeatureItem(enabled: false, label: 'reno', mode: 'reno'),
      );
      expect(other.isBbr, isFalse);
      expect(other.tone, 'muted');
    });
  });

  group('HomeProxy backend & UI', () {
    test(
      'UbusHomeProxyExtensions manages nodes, MD5 groups, settings, checks, resources, logs and service',
      () async {
        final demo = DemoRouterBackend(profileName: 'HP Test');
        final client = UbusClient(demoBackend: demo);
        addTearDown(client.dispose);

        await client.login(
          baseUrl: 'http://demo.mywrt.local',
          username: 'root',
          password: '',
        );

        final svcs = await client.fetchServices();
        final summary = await client.fetchHomeProxySummary(svcs);
        expect(summary.installed, isTrue);
        expect(summary.running, isTrue);
        expect(summary.coreVersion, '1.11.4');
        expect(summary.nodeCount, 6);
        expect(summary.subscriptionCount, 2);
        expect(summary.routingMode, 'bypass_mainland_china');
        expect(summary.mainNodeId, 'hp_hk_01');
        expect(summary.mainNodeLabel, contains('香港 IEPL 01'));

        var cfg = await client.fetchHomeProxyConfig();
        expect(cfg.features.loaded, isTrue);
        expect(cfg.nodeById('hp_hk_01')?.groupLabel, '高速专线订阅');
        expect(cfg.nodeById('hp_sg_01')?.groupLabel, '流媒体订阅');
        expect(cfg.nodeById('hp_manual_01')?.groupLabel, '手动节点');
        expect(cfg.subscriptionNodeCount, 5);

        // Switch TCP/UDP nodes & routing mode
        await client.selectHomeProxyNode(
          mainNode: 'hp_jp_01',
          mainUdpNode: 'hp_sg_01',
          restart: false,
        );
        await client.setHomeProxyRoutingMode('gfwlist', restart: false);
        await client.saveHomeProxySettings(
          proxyMode: 'tun',
          routingPort: 'all',
          dnsServer: '1.1.1.1',
          chinaDnsServer: '119.29.29.29',
          ipv6Support: false,
          logLevel: 'info',
          restart: false,
        );
        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.mainNode, 'hp_jp_01');
        expect(cfg.mainUdpNode, 'hp_sg_01');
        expect(cfg.routingMode, 'gfwlist');
        expect(cfg.proxyMode, 'tun');
        expect(cfg.ipv6Support, isFalse);

        // Connectivity check reflects running state
        expect(await client.checkHomeProxyConnection('baidu'), isTrue);
        expect(await client.checkHomeProxyConnection('google'), isTrue);
        await client.controlHomeProxyService('stop');
        expect(await client.checkHomeProxyConnection('google'), isFalse);
        await client.controlHomeProxyService('start');
        expect(await client.checkHomeProxyConnection('google'), isTrue);

        // Resources & update (0 = updated, 3 = already latest)
        final resources = await client.fetchHomeProxyResources();
        expect(resources.length, 4);
        final upd1 = await client.updateHomeProxyResource('china_ip4');
        expect(upd1.ok, isTrue);
        expect(upd1.status, 0);
        final upd2 = await client.updateHomeProxyResource('china_ip4');
        expect(upd2.ok, isTrue);
        expect(upd2.status, 3);

        // Logs & clear
        final logsBefore = await client.fetchHomeProxyRunLog(type: 'homeproxy');
        expect(logsBefore, isNotEmpty);
        await client.clearHomeProxyRunLog(type: 'homeproxy');
        final logsAfter = await client.fetchHomeProxyRunLog(type: 'homeproxy');
        expect(logsAfter, isEmpty);

        // Subscriptions save, update, and cleanup (keeps manual node & resets main_node)
        await client.saveHomeProxySubscriptions(
          urls: const [
            'https://demo.sub.mywrt.local/homeproxy/main#高速专线订阅',
            'https://demo.sub.mywrt.local/homeproxy/stream#流媒体订阅',
            'https://demo.sub.mywrt.local/homeproxy/extra#备用订阅',
          ],
          autoUpdate: true,
          autoUpdateTime: '4',
          updateViaProxy: true,
          allowInsecure: false,
          filterNodes: 'blacklist',
        );
        final subOut = await client.updateHomeProxySubscriptions();
        expect(subOut, contains('订阅更新完成'));
        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.subscriptions.length, 3);

        final removed = await client.removeHomeProxySubscriptionNodes(cfg);
        expect(removed, 5);
        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.nodes.length, 1);
        expect(cfg.nodes.single.section, 'hp_manual_01');
        expect(cfg.mainNode, 'nil');
        expect(cfg.mainUdpNode, 'nil');
      },
    );

    test(
      'RouterStore.controlHomeProxy blocks start when mainNode is nil and logout clears proxy state',
      () async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();
        await store.refreshApps();
        expect(store.passWall.installed, isTrue);
        expect(store.homeProxy.installed, isTrue);

        // Set HomeProxy main_node to nil & stop
        await store.client.selectHomeProxyNode(mainNode: 'nil', restart: false);
        await store.client.controlHomeProxyService('stop');
        await store.refreshApps();
        expect(store.homeProxy.mainNodeId, 'nil');

        final blocked = await store.controlHomeProxy('start');
        expect(blocked.ok, isFalse);
        expect(blocked.message, contains('主节点'));

        // Logout clears both PassWall and HomeProxy cached session summaries
        await store.logout();
        expect(store.loggedIn, isFalse);
        expect(store.passWall.installed, isFalse);
        expect(store.homeProxy.installed, isFalse);
        expect(store.deviceStatuses, isEmpty);
      },
    );

    test(
      'HomeProxy fast switch caches static metadata and skips duplicate restart after uci.apply',
      () async {
        final calls = <String>[];
        final client = UbusClient(
          postOverride: (uri, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List<dynamic>;
            final obj = params[1] as String;
            final method = params[2] as String;
            final id = req['id'];
            calls.add('$obj.$method');
            if (obj == 'session' && method == 'login') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {
                    'ubus_rpc_session': 'sid-hp-fast',
                    'acls': {
                      'ubus': {
                        'uci': ['get', 'set', 'apply'],
                        'rc': ['list', 'init'],
                        'service': ['list'],
                        'luci.homeproxy': [
                          'singbox_get_features',
                          'resources_get_version',
                        ],
                      },
                    },
                  },
                ],
              });
            }
            if (obj == 'uci' && method == 'get') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {
                    'values': {
                      'config': {
                        '.type': 'homeproxy',
                        'main_node': 'hp_hk_01',
                        'main_udp_node': 'same',
                        'routing_mode': 'bypass_mainland_china',
                        'proxy_mode': 'redirect_tproxy',
                      },
                      'hp_hk_01': {
                        '.type': 'node',
                        'label': 'HK 01',
                        'type': 'vless',
                        'address': '1.2.3.4',
                        'port': '443',
                      },
                    },
                  },
                ],
              });
            }
            if (obj == 'service' && method == 'list') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {
                    'homeproxy': {
                      'instances': {
                        'sing-box-c': {'running': true},
                      },
                    },
                  },
                ],
              });
            }
            if (obj == 'luci.homeproxy' && method == 'singbox_get_features') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {'version': '1.11.4', 'hp_has_tproxy': true},
                ],
              });
            }
            if (obj == 'luci.homeproxy' && method == 'resources_get_version') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {'version': '20261216'},
                ],
              });
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, <String, dynamic>{}],
            });
          },
        );
        addTearDown(client.dispose);
        await client.login(
          baseUrl: 'http://hp-fast.mywrt.local',
          username: 'root',
          password: 'pw',
        );

        final initial = await client.fetchHomeProxyConfig();
        expect(initial.installed, isTrue);
        expect(initial.features.loaded, isTrue);
        expect(initial.resources.length, 4);

        // Lightweight refresh skips rc.list, singbox_get_features, resources_get_version & file.read
        calls.clear();
        final fast = await client.fetchHomeProxyConfig(
          previous: initial.copyWith(version: '2026.12'),
          includeStatic: false,
        );
        expect(fast.features.version, '1.11.4');
        expect(fast.version, '2026.12');
        expect(fast.resources.length, 4);
        expect(calls, unorderedEquals(['uci.get', 'service.list']));

        // Switching node when ACL uses uci.apply does NOT trigger duplicate rc.init restart
        calls.clear();
        await client.selectHomeProxyNode(mainNode: 'hp_hk_01', restart: true);
        expect(client.lastUciCommitTriggeredReload, isTrue);
        expect(calls, contains('uci.apply'));
        expect(calls, isNot(contains('rc.init')));
      },
    );

    test(
      'HomeProxy URLTest node lists and custom routing_node CRUD round-trip cleanly via UCI',
      () async {
        final demo = DemoRouterBackend(profileName: 'HP Groups Test');
        final client = UbusClient(demoBackend: demo);
        addTearDown(client.dispose);
        await client.login(
          baseUrl: 'http://demo.mywrt.local',
          username: 'root',
          password: '',
        );

        // Configure TCP & UDP URLTest node lists
        await client.saveHomeProxyUrltestConfig(
          isUdp: false,
          nodeIds: const ['hp_hk_01', 'hp_jp_01'],
          interval: '120',
          tolerance: '35',
          activateUrltest: true,
          restart: false,
        );
        await client.saveHomeProxyUrltestConfig(
          isUdp: true,
          nodeIds: const ['hp_sg_01'],
          interval: '90',
          tolerance: '40',
          activateUrltest: true,
          restart: false,
        );
        var cfg = await client.fetchHomeProxyConfig();
        expect(cfg.mainNode, 'urltest');
        expect(cfg.mainUrltestNodes, ['hp_hk_01', 'hp_jp_01']);
        expect(cfg.mainUrltestInterval, '120');
        expect(cfg.mainUrltestTolerance, '35');
        expect(cfg.activeMainNodeLabel, 'URLTest (2 节点)');
        expect(cfg.mainUdpNode, 'urltest');
        expect(cfg.mainUdpUrltestNodes, ['hp_sg_01']);
        expect(cfg.activeUdpNodeLabel, 'URLTest (1 节点)');

        // Create a custom routing_node (URLTest outbound group) and set as default_outbound
        final sec = await client.saveHomeProxyRoutingNode(
          label: '香港自动组',
          enabled: true,
          node: 'urltest',
          urltestNodes: const ['hp_hk_01', 'hp_jp_01'],
          urltestInterval: '150',
          urltestTolerance: '30',
          restart: false,
        );
        await client.setHomeProxyRoutingMode('custom', restart: false);
        await client.setHomeProxyDefaultOutbound(sec, restart: false);

        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.routingMode, 'custom');
        expect(cfg.routingNodes.length, 1);
        final rn = cfg.routingNodes.single;
        expect(rn.section, sec);
        expect(rn.displayLabel, '香港自动组');
        expect(rn.isUrltest, isTrue);
        expect(rn.urltestNodes, ['hp_hk_01', 'hp_jp_01']);
        expect(cfg.defaultOutbound, sec);
        expect(cfg.defaultOutboundLabel, '香港自动组');
        expect(cfg.activeMainNodeLabel, '自定义 · 香港自动组');

        // Toggle & update to single node, then delete (default_outbound falls back to direct-out)
        await client.toggleHomeProxyRoutingNode(sec, false, restart: false);
        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.routingNodes.single.enabled, isFalse);

        await client.saveHomeProxyRoutingNode(
          section: sec,
          label: '香港单节点',
          enabled: true,
          node: 'hp_hk_01',
          restart: false,
        );
        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.routingNodes.single.isUrltest, isFalse);
        expect(cfg.routingNodes.single.node, 'hp_hk_01');
        expect(cfg.routingNodeTargetLabel(cfg.routingNodes.single), contains('香港'));

        await client.deleteHomeProxyRoutingNode(sec, config: cfg, restart: false);
        cfg = await client.fetchHomeProxyConfig();
        expect(cfg.routingNodes, isEmpty);
        expect(cfg.defaultOutbound, 'direct-out');
      },
    );

    testWidgets(
      'HomeProxyPage renders Overview & Nodes tabs below AppBar, searches and selects node',
      (tester) async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();
        await store.refreshApps();

        await tester.pumpWidget(_wrapApp(HomeProxyPage(store: store)));
        await _pumpFrames(tester, count: 10);

        expect(find.byType(HomeProxyBrandIcon), findsOneWidget);
        expect(
          tester.getTopLeft(find.byType(HomeProxyBrandIcon)).dy,
          greaterThanOrEqualTo(ui.pageToolbarHeight),
        );
        expect(find.text('HomeProxy'), findsOneWidget);
        expect(find.text('路由模式'), findsOneWidget);
        expect(find.text('6'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Nodes tab
        await tester.tap(find.text('节点'));
        await _pumpFrames(tester, count: 10);
        expect(find.text('TCP 主节点'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('TCP 主节点')).dy,
          greaterThanOrEqualTo(ui.pageToolbarHeight),
        );
        expect(find.byTooltip('搜索节点'), findsOneWidget);
        expect(find.textContaining('东京原生 01'), findsOneWidget);

        // Open search field and filter to manual node
        await tester.tap(find.byTooltip('搜索节点'));
        await _pumpFrames(tester, count: 6);
        await tester.enterText(find.byType(EditableText).first, 'WireGuard');
        await _pumpFrames(tester, count: 6);
        expect(find.textContaining('自建 WireGuard 出口'), findsOneWidget);
        expect(find.textContaining('东京原生 01'), findsNothing);

        // Select manual node
        await tester.tap(find.textContaining('自建 WireGuard 出口'));
        await _pumpFrames(tester, count: 12);
        expect(store.homeProxy.mainNodeId, 'hp_manual_01');
        expect(tester.takeException(), isNull);

        await tester.pump(const Duration(seconds: 5));
        await _unmountCleanly(tester);
      },
    );
  });

  group('Interfaces RX/TX & redesigned PortsPage', () {
    testWidgets(
      'InterfacesPage displays RX/TX traffic counters, packets, MTU and MAC',
      (tester) async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();
        await store.refreshInterfacesAndDevices();

        expect(store.deviceStatuses.containsKey('eth1'), isTrue);
        final wan = store.interfaces.firstWhere((i) => i.name == 'wan');
        expect(wan.stats, isNotNull);
        expect(wan.stats!.rxBytes, greaterThan(0));
        expect(wan.stats!.txBytes, greaterThan(0));

        await tester.pumpWidget(_wrapApp(InterfacesPage(store: store)));
        await _pumpFrames(tester, count: 10);

        expect(find.text('接收 RX'), findsWidgets);
        expect(find.text('发送 TX'), findsWidgets);
        expect(find.textContaining('包'), findsWidgets);
        expect(find.textContaining('MTU '), findsWidgets);
        expect(find.text('MAC'), findsWidgets);
        expect(tester.takeException(), isNull);

        await _unmountCleanly(tester);
      },
    );

    testWidgets(
      'DashboardView ports card navigates to redesigned PortsPage with expandable details',
      (tester) async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();
        await store.refreshInterfacesAndDevices();

        final scrollCtrl = ScrollController();
        addTearDown(scrollCtrl.dispose);
        await tester.pumpWidget(
          _wrapApp(
            DashboardView(
              store: store,
              controller: scrollCtrl,
              onJumpTab: (_) {},
            ),
          ),
        );
        await _pumpFrames(tester, count: 10);

        await tester.scrollUntilVisible(
          find.text('网口与加速'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await _pumpFrames(tester, count: 6);
        await tester.tap(find.text('网口与加速'));
        await _pumpFrames(tester, count: 14);

        expect(find.byType(PortsPage), findsOneWidget);
        expect(find.text('在线网口'), findsOneWidget);
        expect(find.text('接收 RX'), findsWidgets);
        expect(find.text('发送 TX'), findsWidgets);
        expect(tester.takeException(), isNull);

        // Tap WAN slot on chassis to expand its detailed specs card
        final wanFinder = find.descendant(
          of: find.byType(PortsPage),
          matching: find.text('WAN'),
        );
        expect(wanFinder, findsWidgets);
        await tester.tap(wanFinder.first);
        await _pumpFrames(tester, count: 8);
        expect(find.text('MAC 地址'), findsOneWidget);
        expect(find.text('MTU'), findsOneWidget);
        expect(find.text('错误 / 丢包'), findsOneWidget);

        // Scroll to acceleration section
        await tester.scrollUntilVisible(
          find.text('TCP 拥塞控制'),
          200,
          scrollable: find
              .descendant(
                of: find.byType(PortsPage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('流量加速'), findsWidgets);
        expect(find.text('TCP 拥塞控制'), findsOneWidget);
        expect(find.text('FullCone NAT'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _unmountCleanly(tester);
      },
    );
  });

  group('MaoFan v1.3.0 adaptation & bug fixes', () {
    test(
      'exportMaofanConfig / importMaofanConfig round-trip in demo mode and handle unsupported ubus code 3',
      () async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();

        final exported = await store.exportMaofanConfig();
        expect(exported.ok, isTrue);
        expect(exported.unsupported, isFalse);
        expect(exported.jsonText, isNotNull);
        final decoded = jsonDecode(exported.jsonText!) as Map<String, dynamic>;
        expect(decoded['schema'], 'maofan-backup-v1');
        expect(decoded['settings'], isA<Map>());

        // Modify brand_title and re-import
        final settings = Map<String, dynamic>.from(decoded['settings'] as Map);
        settings['brand_title'] = 'RestoredRouter';
        decoded['settings'] = settings;
        final imported = await store.importMaofanConfig(jsonEncode(decoded));
        expect(imported.ok, isTrue);
        expect(store.snapshot?.settings.brandTitle, 'RestoredRouter');

        // Unsupported MaoFan (< 1.3.0) returns ubus code 3
        final oldClient = UbusClient(
          postOverride: (uri, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List<dynamic>;
            final obj = params[1] as String;
            final method = params[2] as String;
            final id = req['id'];
            if (obj == 'session' && method == 'login') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {'ubus_rpc_session': 'sid-old-mf'},
                ],
              });
            }
            if (obj == 'maofan' &&
                (method == 'config_export' || method == 'config_import')) {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [3], // Method not found
              });
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, <String, dynamic>{}],
            });
          },
        );
        addTearDown(oldClient.dispose);
        await oldClient.login(
          baseUrl: 'http://old.mywrt.local',
          username: 'root',
          password: 'pw',
        );
        final expOld = await oldClient.exportMaofanConfig();
        expect(expOld.ok, isFalse);
        expect(expOld.unsupported, isTrue);
        final impOld = await oldClient.importMaofanConfig('{}');
        expect(impOld.ok, isFalse);
        expect(impOld.unsupported, isTrue);
      },
    );

    test(
      'refreshConnections marks maofanMissing without logging out when maofan object is absent',
      () async {
        final client = UbusClient(
          postOverride: (uri, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List<dynamic>;
            final obj = params[1] as String;
            final method = params[2] as String;
            final id = req['id'];
            if (obj == 'session' && method == 'login') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {'ubus_rpc_session': 'sid-no-mf'},
                ],
              });
            }
            if (obj == 'maofan') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [4],
              });
            }
            if (obj == 'system' && method == 'board') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [
                  0,
                  {
                    'hostname': 'OpenWrt',
                    'model': 'Generic',
                    'kernel': '6.6.0',
                    'release': {'description': 'OpenWrt 24.10'},
                  },
                ],
              });
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, <String, dynamic>{}],
            });
          },
        );
        final store = RouterStore(prefs: PrefsStore.inMemory(), client: client);
        addTearDown(store.dispose);
        await store.init();
        final loginRes = await store.login(
          baseUrl: 'http://plain.mywrt.local',
          user: 'root',
          password: 'pw',
          remember: false,
        );
        expect(loginRes.ok, isTrue);
        expect(store.loggedIn, isTrue);

        await store.refreshConnections();
        expect(store.loggedIn, isTrue);
        expect(store.maofanMissing, isTrue);
      },
    );

    test(
      'buildLocalConnectionsGraphFallback aggregates entries and filters private scope',
      () {
        const entries = [
          ConnectionEntry(
            proto: 'tcp',
            state: 'ESTABLISHED',
            stateGroup: 'established',
            srcIp: '192.168.1.10',
            dstIp: '1.1.1.1',
            dstPort: 443,
            service: 'HTTPS',
            deviceName: 'Laptop',
            bytes: 4096,
            packets: 20,
          ),
          ConnectionEntry(
            proto: 'udp',
            state: 'ACTIVE',
            stateGroup: 'established',
            srcIp: '192.168.1.10',
            dstIp: '192.168.1.1',
            dstPort: 53,
            deviceName: 'Laptop',
            bytes: 512,
            packets: 4,
          ),
        ];

        final extOnly = buildLocalConnectionsGraphFallback(
          entries,
          groupBy: 'ip_port',
          scope: 'external',
          weight: 'bytes',
        );
        expect(extOnly.left.length, 1);
        expect(extOnly.right.length, 1);
        expect(extOnly.right.single.id, '1.1.1.1:443');
        expect(extOnly.edges.single.bytes, 4096);

        final allScope = buildLocalConnectionsGraphFallback(
          entries,
          groupBy: 'subnet',
          scope: 'all',
          weight: 'count',
        );
        expect(allScope.right.length, 2);
      },
    );

    testWidgets(
      'ConnectionsPage switches cleanly between single list/graph control without duplicate toggle',
      (tester) async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();

        await tester.pumpWidget(_wrapApp(ConnectionsPage(store: store)));
        await _pumpFrames(tester, count: 12);
        store.stopPolling();

        // Single view toggle bar + TCP/UDP summary visible in both modes
        expect(find.text('连接列表'), findsOneWidget);
        expect(find.text('流向关系图'), findsOneWidget);
        expect(find.text('TCP'), findsWidgets);

        await tester.tap(find.text('流向关系图'));
        await _pumpFrames(tester, count: 12);
        expect(store.connViewMode, 'graph');
        expect(find.byType(ConnectionsFlowGraphView), findsOneWidget);
        expect(store.connections?.graph, isNotNull);
        expect(find.text('连接列表'), findsOneWidget);
        expect(find.text('流向关系图'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _unmountCleanly(tester);
      },
    );

    testWidgets(
      'ClientsPage filters Wi-Fi bands (2.4g / 5g / 6g) and MaofanSettingsPage shows backup card',
      (tester) async {
        final store = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();

        await tester.pumpWidget(_wrapApp(ClientsPage(store: store)));
        await _pumpFrames(tester, count: 10);

        store.setClientAccessFilter('5g');
        await _pumpFrames(tester, count: 6);
        expect(find.text('5 GHz ×'), findsOneWidget);

        store.setClientAccessFilter('2.4g');
        await _pumpFrames(tester, count: 6);
        expect(find.text('2.4 GHz ×'), findsOneWidget);

        store.setClientAccessFilter('6g');
        await _pumpFrames(tester, count: 6);
        expect(find.text('6 GHz ×'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(_wrapApp(MaofanSettingsPage(store: store)));
        await _pumpFrames(tester, count: 10);
        await tester.scrollUntilVisible(
          find.text('配置备份与恢复 (v1.3.0+)'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('导出备份'), findsOneWidget);
        expect(find.text('恢复备份'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _unmountCleanly(tester);
      },
    );
  });
}
