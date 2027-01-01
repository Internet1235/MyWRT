import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/mihomo_client.dart';
import 'package:maofan_router/data/openclash_controller.dart';
import 'package:maofan_router/data/openclash_models.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/data/ubus_client.dart';
import 'package:maofan_router/data/ubus_openclash_ext.dart';
import 'package:maofan_router/ui/localizations.dart';
import 'package:maofan_router/views/openclash/openclash_icon_library.dart';
import 'package:maofan_router/views/openclash/openclash_workspace.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

/// Real loopback HTTP + WebSocket mock Mihomo external-controller server
/// matching Zashboard's expected REST & WS endpoints.
class _MockMihomoServer {
  late final HttpServer server;
  String mode = 'rule';
  bool allowLan = true;
  bool ipv6 = false;
  bool sniffing = true;
  String selectedProxy = 'HK-01';
  bool groupFixed = true;
  bool fakeIpFlushed = false;
  bool dnsFlushed = false;
  bool configReloaded = false;
  final List<String> updatedProviders = [];
  final List<String> closedConnectionIds = [];
  final Set<WebSocket> _sockets = {};
  bool includeSecondConnection = true;
  Completer<void>? holdHeavyData;
  final heldPaths=<String>{};

  String get baseUrl => 'http://127.0.0.1:${server.port}';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handleRequest);
  }

  Future<void> close() async {
    for (final ws in _sockets.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _sockets.clear();
    await server.close(force: true);
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final path = req.uri.path;
    final method = req.method;

    // Verify Bearer secret or query token when secret is expected.
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final qToken = req.uri.queryParameters['token'] ?? '';
    if (auth != 'Bearer test-secret' && qToken != 'test-secret') {
      req.response.statusCode = 401;
      req.response.write(jsonEncode({'message': 'Unauthorized'}));
      await req.response.close();
      return;
    }

    if (method=='GET' && const {'/rules','/providers/proxies','/providers/rules'}.contains(path) && holdHeavyData != null) {
      heldPaths.add(path);
      await holdHeavyData!.future;
    }

    if (WebSocketTransformer.isUpgradeRequest(req)) {
      final ws = await WebSocketTransformer.upgrade(req);
      _sockets.add(ws);
      ws.done.then((_) => _sockets.remove(ws));
      if (path == '/traffic') {
        ws.add(
          jsonEncode({
            'up': 45000,
            'down': 620000,
            'upTotal': 12000000,
            'downTotal': 98000000,
          }),
        );
        ws.add(
          jsonEncode({
            'up': 52000,
            'down': 840000,
            'upTotal': 12052000,
            'downTotal': 98840000,
          }),
        );
      } else if (path == '/memory') {
        ws.add(jsonEncode({'inuse': 38400000, 'oslimit': 0}));
      } else if (path == '/connections') {
        ws.add(jsonEncode(_connectionsPayload(tick: 1)));
        Future<void>.delayed(const Duration(milliseconds: 60), () {
          if (ws.readyState == WebSocket.open) {
            includeSecondConnection = false;
            ws.add(jsonEncode(_connectionsPayload(tick: 2)));
          }
        });
      } else if (path == '/logs') {
        ws.add(
          jsonEncode({
            'type': 'info',
            'payload': '[TCP] 10.0.0.21:53011 --> google.com:443 match RuleSet(google) using PROXY[HK-01]',
          }),
        );
        ws.add(
          jsonEncode({
            'type': 'warning',
            'payload': '[DNS] fallback timeout for example.org',
          }),
        );
      }
      return;
    }

    final bodyText = await utf8.decodeStream(req);
    final bodyJson = bodyText.trim().isNotEmpty
        ? jsonDecode(bodyText) as Map<String, dynamic>
        : <String, dynamic>{};

    Future<void> writeJson(Object data, {int status = 200}) async {
      req.response.statusCode = status;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(data));
      await req.response.close();
    }

    Future<void> writeNoContent() async {
      req.response.statusCode = 204;
      await req.response.close();
    }

    if (method == 'GET' && path == '/version') {
      await writeJson({'meta': true, 'version': 'Meta v1.19.3'});
      return;
    }
    if (method == 'GET' && path == '/configs') {
      await writeJson({
        'mode': mode,
        'port': 7890,
        'socks-port': 7891,
        'mixed-port': 7893,
        'allow-lan': allowLan,
        'ipv6': ipv6,
        'sniffing': sniffing,
        'log-level': 'info',
        'tun': {'enable': true, 'stack': 'system'},
      });
      return;
    }
    if (method == 'PATCH' && path == '/configs') {
      if (bodyJson['mode'] != null) mode = bodyJson['mode'].toString();
      if (bodyJson['allow-lan'] is bool)
        allowLan = bodyJson['allow-lan'] as bool;
      if (bodyJson['ipv6'] is bool) ipv6 = bodyJson['ipv6'] as bool;
      if (bodyJson['sniffing'] is bool) sniffing = bodyJson['sniffing'] as bool;
      await writeNoContent();
      return;
    }
    if (method == 'PUT' && path == '/configs') {
      configReloaded = true;
      await writeNoContent();
      return;
    }
    if (method == 'POST' && path == '/cache/fakeip/flush') {
      fakeIpFlushed = true;
      await writeNoContent();
      return;
    }
    if (method == 'POST' && path == '/cache/dns/flush') {
      dnsFlushed = true;
      await writeNoContent();
      return;
    }
    if (method == 'POST' && path == '/upgrade/geo') {
      await writeNoContent();
      return;
    }
    if (method == 'POST' && path == '/restart') {
      await writeNoContent();
      return;
    }
    if (method == 'GET' && path == '/dns/query') {
      final qName = req.uri.queryParameters['name'] ?? 'google.com';
      await writeJson({
        'Status': 0,
        'Question': [
          {'Name': '$qName.', 'Qtype': 1},
        ],
        'Answer': [
          {'Name': '$qName.', 'Type': 1, 'TTL': 180, 'data': '142.250.190.46'},
        ],
      });
      return;
    }
    if (method == 'GET' && path == '/proxies') {
      await writeJson({
        'proxies': {
          'GLOBAL': {
            'name': 'GLOBAL',
            'type': 'Selector',
            'now': 'PROXY',
            'all': ['PROXY', '自动选择', 'DIRECT'],
          },
          'PROXY': {
            'name': 'PROXY',
            'type': 'Selector',
            'now': selectedProxy,
            'all': ['自动选择', 'HK-01', 'JP-Hysteria2', 'US-Timeout', 'DIRECT'],
          },
          '节点选择': {
            'name': '节点选择',
            'type': 'Selector',
            'now': '🇭🇰 香港 / IEPL 01',
            'all': ['🇭🇰 香港 / IEPL 01', 'DIRECT'],
          },
          '🇭🇰 香港 / IEPL 01': {
            'name': '🇭🇰 香港 / IEPL 01',
            'type': 'Vless',
            'udp': true,
            'alive': true,
          },
          '自动选择': {
            'name': '自动选择',
            'type': 'URLTest',
            'now': 'HK-01',
            'fixed': groupFixed ? 'HK-01' : '',
            'all': ['HK-01', 'JP-Hysteria2'],
          },
          'HK-01': {
            'name': 'HK-01',
            'type': 'Vless',
            'udp': true,
            'alive': true,
            'history': [
              {'time': '2026-12-06T12:00:00Z', 'delay': 42},
            ],
          },
          'JP-Hysteria2': {
            'name': 'JP-Hysteria2',
            'type': 'Hysteria2',
            'udp': true,
            'alive': true,
            'history': [
              {'time': '2026-12-06T12:00:00Z', 'delay': 78},
            ],
          },
          'US-Timeout': {
            'name': 'US-Timeout',
            'type': 'Trojan',
            'udp': true,
            'alive': false,
            'history': [
              {'time': '2026-12-06T12:00:00Z', 'delay': 0},
            ],
          },
          'DIRECT': {'name': 'DIRECT', 'type': 'Direct', 'udp': true},
        },
      });
      return;
    }
    if (method == 'PUT' && path.startsWith('/proxies/')) {
      final group = Uri.decodeComponent(path.substring('/proxies/'.length));
      if (group == 'PROXY' && bodyJson['name'] != null) {
        selectedProxy = bodyJson['name'].toString();
      }
      await writeNoContent();
      return;
    }
    if (method == 'DELETE' && path.startsWith('/proxies/')) {
      groupFixed = false;
      await writeNoContent();
      return;
    }
    if (method == 'GET' &&
        path.startsWith('/group/') &&
        path.endsWith('/delay')) {
      final rawName = path.substring(
        '/group/'.length,
        path.length - '/delay'.length,
      );
      final decodedName = Uri.decodeComponent(rawName);
      // Reject double-encoded paths (%25...) just like real Mihomo!
      if (decodedName.contains('%')) {
        await writeJson({'message': 'group not found'}, status: 404);
        return;
      }
      if (decodedName == '节点选择') {
        await writeJson({'🇭🇰 香港 / IEPL 01': 29});
        return;
      }
      await writeJson({'HK-01': 38, 'JP-Hysteria2': 72, 'US-Timeout': 0});
      return;
    }
    if (method == 'GET' &&
        path.startsWith('/proxies/') &&
        path.endsWith('/delay')) {
      final rawName = path.substring(
        '/proxies/'.length,
        path.length - '/delay'.length,
      );
      final decodedName = Uri.decodeComponent(rawName);
      if (decodedName.contains('%')) {
        await writeJson({'message': 'proxy not found'}, status: 404);
        return;
      }
      if (decodedName == '🇭🇰 香港 / IEPL 01') {
        await writeJson({'delay': 29});
        return;
      }
      await writeJson({'delay': 55});
      return;
    }
    if (method == 'GET' && path == '/providers/proxies') {
      await writeJson({
        'providers': {
          'MainAirport': {
            'name': 'MainAirport',
            'vehicleType': 'HTTP',
            'updatedAt': '2026-12-06T11:30:00Z',
            'subscriptionInfo': {
              'Upload': 5368709120,
              'Download': 42949672960,
              'Total': 107374182400,
              'Expire':
                  DateTime.now()
                      .add(const Duration(days: 28))
                      .millisecondsSinceEpoch ~/
                  1000,
            },
            'proxies': [
              {'name': 'HK-01', 'type': 'Vless', 'udp': true},
              {'name': 'JP-Hysteria2', 'type': 'Hysteria2', 'udp': true},
            ],
          },
        },
      });
      return;
    }
    if (method == 'PUT' && path.startsWith('/providers/proxies/')) {
      updatedProviders.add(
        Uri.decodeComponent(path.substring('/providers/proxies/'.length)),
      );
      await writeNoContent();
      return;
    }
    if (method == 'GET' &&
        path.startsWith('/providers/proxies/') &&
        path.endsWith('/healthcheck')) {
      await writeNoContent();
      return;
    }
    if (method == 'GET' && path == '/rules') {
      await writeJson({
        'rules': [
          {
            'type': 'DomainSuffix',
            'payload': 'openai.com',
            'proxy': 'PROXY',
            'size': -1,
            'hitCount': 18,
          },
          {
            'type': 'RuleSet',
            'payload': 'google',
            'proxy': 'PROXY',
            'size': 420,
            'hitCount': 64,
          },
          {
            'type': 'GeoIP',
            'payload': 'CN',
            'proxy': 'DIRECT',
            'size': 8200,
            'hitCount': 512,
          },
          {'type': 'Match', 'payload': '', 'proxy': 'PROXY', 'size': -1},
        ],
      });
      return;
    }
    if (method == 'GET' && path == '/providers/rules') {
      await writeJson({
        'providers': {
          'google': {
            'name': 'google',
            'behavior': 'domain',
            'format': 'mrs',
            'vehicleType': 'HTTP',
            'ruleCount': 420,
            'updatedAt': '2026-12-06T10:00:00Z',
          },
        },
      });
      return;
    }
    if (method == 'PUT' && path.startsWith('/providers/rules/')) {
      updatedProviders.add(
        'rule:${Uri.decodeComponent(path.substring('/providers/rules/'.length))}',
      );
      await writeNoContent();
      return;
    }
    if (method == 'GET' && path == '/connections') {
      await writeJson(_connectionsPayload(tick: 1));
      return;
    }
    if (method == 'DELETE' && path == '/connections') {
      closedConnectionIds.add('*');
      await writeNoContent();
      return;
    }
    if (method == 'DELETE' && path.startsWith('/connections/')) {
      closedConnectionIds.add(
        Uri.decodeComponent(path.substring('/connections/'.length)),
      );
      await writeNoContent();
      return;
    }

    req.response.statusCode = 404;
    await req.response.close();
  }

  Map<String, dynamic> _connectionsPayload({required int tick}) {
    final baseTime = DateTime.now()
        .subtract(const Duration(seconds: 25))
        .toUtc()
        .toIso8601String();
    final conns = <Map<String, dynamic>>[
      {
        'id': 'conn-1',
        'metadata': {
          'network': 'tcp',
          'type': 'TProxy',
          'sourceIP': '10.0.0.21',
          'sourcePort': '53120',
          'destinationIP': '142.250.190.46',
          'destinationPort': '443',
          'host': 'www.google.com',
          'sniffHost': 'www.google.com',
          'dnsMode': 'fake-ip',
        },
        'upload': tick == 1 ? 10240 : 25600,
        'download': tick == 1 ? 204800 : 1204800,
        'start': baseTime,
        'chains': ['HK-01', 'PROXY'],
        'rule': 'RuleSet',
        'rulePayload': 'google',
      },
      if (includeSecondConnection)
        {
          'id': 'conn-2',
          'metadata': {
            'network': 'udp',
            'type': 'TUN',
            'sourceIP': '10.0.0.35',
            'sourcePort': '61001',
            'destinationIP': '223.5.5.5',
            'destinationPort': '443',
            'host': 'dns.alidns.com',
          },
          'upload': 2048,
          'download': 8192,
          'start': baseTime,
          'chains': ['DIRECT'],
          'rule': 'GeoIP',
          'rulePayload': 'CN',
        },
    ];
    return {
      'downloadTotal': tick == 1 ? 98000000 : 99000000,
      'uploadTotal': tick == 1 ? 12000000 : 12015000,
      'memory': 38400000,
      'connections': conns,
    };
  }
}

/// Fake UbusClient serving full OpenClash UCI, config profiles, subscriptions,
/// `/tmp/openclash.log`, and service controls.
class _FakeOpenClashUbusClient extends UbusClient {
  _FakeOpenClashUbusClient({required this.cnPort}) {
    configureCredentials(
      baseUrl: 'http://127.0.0.1',
      username: 'root',
      password: 'test',
    );
  }

  Completer<void>? holdVersion, holdInventory, holdInitRows;
  bool waitingOnVersion = false, waitingOnInventory = false;
  bool advertiseUnrelated = false;
  final int cnPort;
  bool running = true;
  String activeConfigPath = '/etc/openclash/config/main.yaml';
  final Map<String, String> yamlFiles = {
    '/etc/openclash/config/main.yaml': 'port: 7890\nmode: rule\n',
    '/etc/openclash/config/backup.yaml': 'port: 7890\nmode: global\n',
  };
  final Map<String, Map<String, dynamic>> subscriptions = {
    'cfg01sub': {
      '.type': 'config_subscribe',
      'name': 'MainAirport',
      'address': 'https://sub.example.com/clash',
      'enabled': '1',
      'udp': '1',
    },
  };
  String runLog =
      '2026-12-06 12:00:01 OpenClash Start Successful!\n'
      '2026-12-06 12:00:02 Info: Mihomo Meta core started on :9090\n';
  final List<String> executedScripts = [];

  @override
  Future<Map<String, dynamic>> call(
    String object,
    String method, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (object == 'rc' && method == 'list') {
      if (holdInitRows != null) await holdInitRows!.future;
      return {
        if (advertiseUnrelated) ...{
          'firewall':{'running':true},'homeproxy':{'running':true},
        },
        'openclash': {'start': 99, 'enabled': true, 'running': running},
      };
    }
    if (object == 'rc' && method == 'init') {
      final act = args['action']?.toString() ?? '';
      if (act == 'stop') running = false;
      if (act == 'start' || act == 'restart') running = true;
      return {};
    }
    if (object == 'uci' && method == 'get' && args['config'] == 'openclash') {
      final mainSec = <String, dynamic>{
        '.type': 'openclash',
        'release_branch': 'dev',
        'enable': running ? '1' : '0',
        'en_mode': 'fake-ip-tun',
        'operation_mode': 'rule',
        'cn_port': cnPort.toString(),
        'dashboard_password': 'test-secret',
        'config_path': activeConfigPath,
        'enable_meta_core': '1',
        'enable_udp_proxy': '1',
        'disable_udp_quic': '1',
        'http_port': '7890',
        'socks_port': '7891',
        'mixed_port': '7893',
      };
      if (args['section'] == 'config') {
        return {'values': mainSec};
      }
      return {
        'values': {'config': mainSec, ...subscriptions},
      };
    }
    if (object == 'uci' && method == 'set' && args['config'] == 'openclash') {
      final sec = args['section']?.toString() ?? '';
      final vals = (args['values'] as Map?)?.cast<String, dynamic>() ?? {};
      if (sec == 'config' && vals['config_path'] != null) {
        activeConfigPath = vals['config_path'].toString();
      } else if (subscriptions.containsKey(sec)) {
        subscriptions[sec] = {...subscriptions[sec]!, ...vals};
      }
      return {};
    }
    if (object == 'uci' && method == 'add' && args['config'] == 'openclash') {
      final id = 'cfg0${subscriptions.length + 1}sub';
      final vals = (args['values'] as Map?)?.cast<String, dynamic>() ?? {};
      subscriptions[id] = {'.type': args['type'], ...vals};
      return {'section': id};
    }
    if (object == 'uci' &&
        method == 'delete' &&
        args['config'] == 'openclash') {
      final sec = args['section']?.toString() ?? '';
      final opts = args['options'];
      final opt = args['option']?.toString() ?? '';
      if (opts is List && opts.isNotEmpty) {
        final cur = subscriptions[sec];
        if (cur != null) {
          for (final o in opts) {
            cur.remove(o.toString());
          }
        }
      } else if (opt.isNotEmpty) {
        subscriptions[sec]?.remove(opt);
      } else {
        subscriptions.remove(sec);
      }
      return {};
    }
    if (object == 'uci' && method == 'commit') {
      return {};
    }
    if (object == 'file' &&
        method == 'list' &&
        args['path'] == '/etc/openclash/config') {
      if (holdInventory != null) {
        waitingOnInventory = true;
        await holdInventory!.future;
      }
      return {
        'entries': [
          for (final entry in yamlFiles.entries)
            {
              'name': entry.key.split('/').last,
              'type': 'file',
              'size': entry.value.length,
              'mtime': 1765000000,
            },
        ],
      };
    }
    if (object == 'file' && method == 'read') {
      final p = args['path']?.toString() ?? '';
      if (p == '/tmp/openclash.log') return {'data': runLog};
      if (p == '/etc/openclash/openclash_version') {
        if (holdVersion != null) {
          waitingOnVersion = true;
          await holdVersion!.future;
        }
        return {'data': 'v0.46.086-beta'};
      }
      if (yamlFiles.containsKey(p)) return {'data': yamlFiles[p]!};
      return {'data': ''};
    }
    if (object == 'file' && method == 'write') {
      final p = args['path']?.toString() ?? '';
      final data = args['data']?.toString() ?? '';
      if (p == '/tmp/openclash.log') {
        runLog = data;
      } else if (p.startsWith('/etc/openclash/config/')) {
        yamlFiles[p] = data;
      }
      return {};
    }
    if (object == 'file' && method == 'exec') {
      final cmd = args['command']?.toString() ?? '';
      final params =
          (args['params'] as List?)?.map((e) => e.toString()).toList() ?? [];
      if (cmd == '/bin/sh' &&
          params.length == 4 &&
          params[0] == '-c' &&
          params[2] == 'mywrt' &&
          params[3] == 'openclash') {
        final portHex = cnPort.toRadixString(16).padLeft(4, '0').toUpperCase();
        return {
          'code': 0,
          'stdout': [
            if (running) ...[
              'root 901',
              'candidate 902',
              'owner 902 1234 8-100-700',
              'listen 127.0.0.1:$cnPort',
              'fd 10001',
              'tcp 0100007F:$portHex 10001',
            ],
            'local 127.0.0.1',
            'done',
          ].join('\n'),
          'stderr': '',
        };
      }
      if (cmd == '/bin/rm' && params.length >= 2) {
        yamlFiles.remove(params.last);
        return {'code': 0, 'stdout': '', 'stderr': ''};
      }
      if (cmd.startsWith('/usr/share/openclash/')) {
        executedScripts.add(cmd);
        return {'code': 0, 'stdout': 'ok', 'stderr': ''};
      }
      if (cmd == '/bin/sh' && params.isNotEmpty) {
        executedScripts.add(params.first);
        return {'code': 0, 'stdout': 'ok', 'stderr': ''};
      }
    }
    return {};
  }
}

void main() {
  final prevHttpOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = prevHttpOverrides);

  group('OpenClash & Mihomo End-to-End Integration', () {
    testWidgets(
      'first frame has a read-only overview skeleton even with pending router RPC',
      (tester) async {
        final fake = _FakeOpenClashUbusClient(cnPort: 9090);
        final store = RouterStore(client: fake, prefs: PrefsStore.inMemory())
          ..host = 'http://127.0.0.1'
          ..loggedIn = true
          ..initialized = true;
        addTearDown(store.dispose);
        store.openClash = await fake.fetchOpenClashSummary(null);
        final blocked = fake.holdInitRows = Completer<void>();
        final scheme = ui.ColorScheme.fromSeed(
          seedColor: const Color(0xff2763cc),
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
            builder: (ctx, child) => ui.ViewScope(
              size: MediaQuery.sizeOf(ctx),
              isMobile: true,
              child: child!,
            ),
            home: OpenClashPage(store: store, verifyAtEntry: true),
          ),
        );
        await tester.pump();
        expect(find.text('正在验证服务归属'), findsOneWidget);
        expect(find.text('上行'), findsOneWidget);
        expect(find.text('main.yaml'), findsNothing);
        expect(find.text('OpenClash 常用管理'), findsNothing);
        expect(find.text('面板已连接'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        fake.running = false;
        blocked.complete();
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    test('verified overview receives real WS samples while the inactive rules/providers stay blocked', () async {
      final server = _MockMihomoServer()..holdHeavyData = Completer<void>();
      await server.start();
      addTearDown(server.close);
      final fake = _FakeOpenClashUbusClient(cnPort: server.server.port);
      final store = RouterStore(client: fake, prefs: PrefsStore.inMemory())
        ..host = 'http://127.0.0.1'
        ..loggedIn = true
        ..initialized = true;
      addTearDown(store.dispose);
      store.openClash = await fake.fetchOpenClashSummary(null);
      expect(OpenClashController.canShowManagementShell(store), isTrue);
      fake.advertiseUnrelated = true;
      fake.holdInventory = Completer<void>();
      fake.holdVersion = Completer<void>();
      final ctrl = OpenClashController(store: store, verifyAtEntry: true);
      addTearDown(ctrl.dispose);
      expect(ctrl.entry.value, ManagementEntry.verifying);
      var finished = false;
      final progress = ctrl.init().then((_) {
        finished = true;
      });
      try {
        final stop = DateTime.now().add(const Duration(seconds: 4));
        while ((ctrl.trafficHistory.isEmpty ||
                ctrl.memory.inuse != 38400000 ||
                server.heldPaths.length < 2) &&
            DateTime.now().isBefore(stop)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ctrl.entry.value, ManagementEntry.ready);
        expect(ctrl.mihomoConnected, isTrue);
        expect(server.heldPaths, containsAll(['/rules', '/providers/proxies']));
        expect(finished, isFalse);
        expect(fake.waitingOnVersion && fake.waitingOnInventory, isTrue);
        expect(ctrl.loadingConfigInventory, isTrue);
        expect(ctrl.uci.configFiles, isEmpty);
        expect(
          fake.executedScripts.any((line) => line.contains('__MYWRT_FW4__')),
          isFalse,
        );
        expect(ctrl.trafficHistory, isNotEmpty);
        expect(ctrl.memory.inuse, 38400000);
        ctrl.setActiveTab(3);
        expect(ctrl.rules, isEmpty);
      } finally {
        server.holdHeavyData!.complete();
        fake.holdVersion!.complete();
        fake.holdInventory!.complete();
        await progress;
      }
      expect(ctrl.activeTab, 3);
      expect(ctrl.loadingConfigInventory, isFalse);
      expect(ctrl.uci.configFiles.length, 2);
      expect(ctrl.uci.pluginVersion, 'v0.46.086-beta');
      expect(ctrl.rules.length, 4);
      expect(ctrl.proxyProviders.length, 1);
      expect(ctrl.ruleProviders.length, 1);
    });

    test('UbusOpenClashExtensions & OpenClashController cover all REST/WS/UCI operations', () async {
      final mihomoServer = _MockMihomoServer();
      await mihomoServer.start();
      addTearDown(mihomoServer.close);

      final fakeUbus = _FakeOpenClashUbusClient(
        cnPort: mihomoServer.server.port,
      );
      final store = RouterStore(client: fakeUbus, prefs: PrefsStore.inMemory())
        ..host = 'http://127.0.0.1'
        ..loggedIn = true
        ..initialized = true;
      addTearDown(store.dispose);

      final ctrl = OpenClashController(store: store);
      addTearDown(ctrl.dispose);

      await ctrl.init();

      // 1. Verify OpenClash UCI + Mihomo initial connection
      expect(ctrl.uci.installed, isTrue);
      expect(ctrl.uci.running, isTrue);
      expect(ctrl.openClashReleaseBranch, 'dev');
      expect(ctrl.updateChannelLabel, '测试版');
      expect(ctrl.uci.enMode, 'fake-ip-tun');
      expect(ctrl.uci.configFiles.length, 2);
      expect(ctrl.uci.subscriptions.length, 1);
      expect(ctrl.mihomoConnected, isTrue);
      expect(ctrl.version?.version, 'Meta v1.19.3');
      expect(
        ctrl.orderedGroups.map((g) => g.name),
        containsAll(['PROXY', '自动选择']),
      );
      final originalOrder = ctrl.orderedGroups.map((g) => g.name).toList();
      await ctrl.toggleGroupPin(originalOrder.last);
      expect(ctrl.orderedGroups.first.name, originalOrder.last);
      await ctrl.toggleGroupPin(originalOrder.last);
      expect(ctrl.orderedGroups.map((g) => g.name), originalOrder);
      expect(ctrl.proxyProviders.length, 1);
      expect(ctrl.rules.length, 4);
      expect(ctrl.ruleProviders.length, 1);

      // 2. Verify live /traffic & /memory WS on Tab 0
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(ctrl.trafficHistory.length, greaterThanOrEqualTo(1));
      expect(ctrl.memory.inuse, 38400000);

      // 3. Verify Outbound Mode switch & Proxies switch + delay test + unfix
      final modeRes = await ctrl.setOutboundMode('global');
      expect(modeRes.ok, isTrue);
      expect(mihomoServer.mode, 'global');
      expect(ctrl.orderedGroups.first.name, 'GLOBAL');
      await ctrl.setOutboundMode('rule');

      final selRes = await ctrl.selectProxy('PROXY', 'JP-Hysteria2');
      expect(selRes.ok, isTrue);
      expect(mihomoServer.selectedProxy, 'JP-Hysteria2');

      final delayRes = await ctrl.testGroupDelay('PROXY');
      expect(delayRes.ok, isTrue);
      expect(ctrl.delayNotifierFor('HK-01').value, 38);
      expect(ctrl.delayNotifierFor('US-Timeout').value, 0);

      // Verify Unicode / Emoji / Space / Slash node & group names are NOT double-encoded!
      final singleEmojiDelay = await ctrl.testSingleProxyDelay(
        '🇭🇰 香港 / IEPL 01',
      );
      expect(singleEmojiDelay, 29);
      final cnGroupDelay = await ctrl.testGroupDelay('节点选择');
      expect(cnGroupDelay.ok, isTrue);
      expect(ctrl.delayNotifierFor('🇭🇰 香港 / IEPL 01').value, 29);

      final unfixRes = await ctrl.unfixGroup('自动选择');
      expect(unfixRes.ok, isTrue);
      expect(mihomoServer.groupFixed, isFalse);

      // 4. Verify Connections WS live speed diff & closed connections archive
      ctrl.setActiveTab(2);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(ctrl.activeConnections.length, 1);
      expect(ctrl.activeConnections.first.downloadSpeed, greaterThan(0));
      expect(ctrl.closedConnections.length, 1);
      expect(ctrl.closedConnections.first.id, 'conn-2');

      final closeRes = await ctrl.closeConnection('conn-1');
      expect(closeRes.ok, isTrue);
      expect(mihomoServer.closedConnectionIds, contains('conn-1'));

      // 5. Verify Rules & Rule Provider update
      final rpRes = await ctrl.updateRuleProvider('google');
      expect(rpRes.ok, isTrue);
      expect(mihomoServer.updatedProviders, contains('rule:google'));

      // 6. Verify Core WS Logs (lazy-connected via LogsPage) & OpenClash /tmp/openclash.log
      ctrl.setLogsPageActive(true);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(ctrl.coreLogs.length, greaterThanOrEqualTo(2));
      ctrl.setLogsPageActive(false);
      await ctrl.refreshOpenClashRunLog();
      expect(ctrl.openClashRunLog.length, 2);

      // 7. Verify Core Maintenance, DNS query, Config switch, Subscription CRUD, Script exec
      expect((await ctrl.flushFakeIp()).ok, isTrue);
      expect(mihomoServer.fakeIpFlushed, isTrue);
      expect((await ctrl.flushDnsCache()).ok, isTrue);
      expect(mihomoServer.dnsFlushed, isTrue);
      expect((await ctrl.reloadCoreConfig()).ok, isTrue);
      expect(mihomoServer.configReloaded, isTrue);

      final dns = await ctrl.queryDns('www.google.com', 'A');
      expect(dns.answers.first.data, '142.250.190.46');

      expect(
        (await ctrl.switchConfigFile(
          '/etc/openclash/config/backup.yaml',
          restartService: false,
        )).ok,
        isTrue,
      );
      expect(fakeUbus.activeConfigPath, '/etc/openclash/config/backup.yaml');

      final subRes = await ctrl.saveSubscription(
        const OpenClashSubscription(
          section: '',
          name: 'BackupSub',
          address: 'https://backup.example.com/sub',
        ),
      );
      expect(subRes.ok, isTrue);
      expect(ctrl.uci.subscriptions.length, 2);

      final scriptRes = await ctrl.runOpenClashScript('openclash.sh', '更新订阅');
      expect(scriptRes.ok, isTrue);
      expect(
        fakeUbus.executedScripts,
        contains('/usr/share/openclash/openclash.sh'),
      );
    });

    testWidgets(
      'OpenClashPage renders 4-tab FlClash+Zashboard workspace, Logs menu page, RuleSet updates & sheets',
      (tester) async {
        await tester.runAsync(() async {
          final mihomoServer = _MockMihomoServer();
          await mihomoServer.start();
          addTearDown(mihomoServer.close);

          final fakeUbus = _FakeOpenClashUbusClient(
            cnPort: mihomoServer.server.port,
          );
          final store =
              RouterStore(client: fakeUbus, prefs: PrefsStore.inMemory())
                ..host = 'http://127.0.0.1'
                ..loggedIn = true
                ..initialized = true;
          addTearDown(store.dispose);

          tester.view.physicalSize = const Size(390 * 3, 844 * 3);
          tester.view.devicePixelRatio = 3.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final darkScheme = ui.ColorScheme.fromSeed(
            seedColor: const Color(0xFF2F6BFF),
            brightness: Brightness.dark,
          );

          await tester.pumpWidget(
            ui.PrismApp(
              theme: ui.ThemeData(colorScheme: darkScheme),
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
                  child: ui.KeyboardInsetHold(child: child!),
                );
              },
              home: OpenClashPage(store: store),
            ),
          );

          Future<void> settleFrames([int steps = 16]) async {
            for (var i = 0; i < steps; i++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
          }

          await Future<void>.delayed(const Duration(milliseconds: 250));
          await settleFrames();

          // Tab 0: Overview + OpenClash Homepage
          expect(find.text('Meta v1.19.3'), findsOneWidget);
          expect(find.text('出站模式'), findsOneWidget);
          expect(find.text('实时流量与内存'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Open Config Profiles bottom sheet & close
          await tester.tap(find.text('main.yaml'));
          await settleFrames();
          expect(find.text('配置文件 (2)'), findsOneWidget);
          expect(find.text('backup.yaml'), findsOneWidget);
          await tester.tap(find.byTooltip('关闭'));
          await settleFrames();
          expect(tester.takeException(), isNull);

          // Scroll Overview down to verify Provider Subscription Quota card & Homepage actions
          await tester.drag(find.byType(ListView).first, const Offset(0, -450));
          await settleFrames(10);
          expect(find.text('MainAirport'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Open OpenClash & Panel Settings full secondary page & back
          await tester.tap(find.byTooltip('OpenClash 设置'));
          await settleFrames();
          expect(find.text('OpenClash 设置'), findsOneWidget);
          expect(find.text('控制面板连接 (Mihomo API)'), findsOneWidget);
          await tester.tap(find.byTooltip('返回').last);
          await settleFrames();
          expect(tester.takeException(), isNull);

          // Scroll further to open Subscriptions, Maintenance, DNS Query & Proxy Providers sheets
          await tester.drag(find.byType(ListView).first, const Offset(0, -450));
          await settleFrames(10);
          for (final entry in const [
            ('订阅管理与更新', '订阅管理 (1)'),
            ('内核与规则维护', 'Mihomo 内核快捷操作'),
            ('DNS 解析诊断', 'DNS 解析查询'),
            ('代理集合 (Providers)', '代理集合 (1)'),
          ]) {
            await tester.tap(find.text(entry.$1));
            await settleFrames();
            expect(find.text(entry.$2), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.tap(find.byTooltip('关闭'));
            await settleFrames();
            expect(tester.takeException(), isNull);
          }

          // Switch to Tab 1: Proxies (all groups start cleanly collapsed by default)
          await tester.tap(
            find.descendant(
              of: find.byType(ui.NavigationDock),
              matching: find.bySemanticsLabel('代理'),
            ),
          );
          await settleFrames();
          expect(find.text('PROXY'), findsAtLeastNWidgets(1));
          expect(find.text('JP-Hysteria2'), findsNothing);

          await tester.tap(find.byTooltip('更多'));
          await settleFrames();
          expect(find.text('滚动到已选').hitTestable(), findsOneWidget);
          expect(find.text('节点组图标库').hitTestable(), findsOneWidget);
          expect(find.text('运行日志'), findsNothing);
          await tester.tapAt(const Offset(10, 360));
          await settleFrames();

          // Tap PROXY header to expand its nodes
          await tester.tap(find.text('PROXY').first);
          await settleFrames(10);
          expect(find.text('HK-01'), findsAtLeastNWidgets(1));
          expect(find.text('JP-Hysteria2'), findsOneWidget);

          // Open FlClash bouncy search bar & close
          await tester.tap(find.byTooltip('搜索节点'));
          await settleFrames(12);
          expect(find.byTooltip('关闭搜索'), findsOneWidget);
          await tester.tap(find.byTooltip('关闭搜索'));
          await settleFrames(12);
          expect(tester.takeException(), isNull);

          // Tap node card to switch proxy
          await tester.tap(find.text('JP-Hysteria2'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await settleFrames(8);
          expect(mihomoServer.selectedProxy, 'JP-Hysteria2');

          // Tap top-right lightning icon to delay test group
          await tester.tap(find.byTooltip('测试当前策略组延迟'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await settleFrames(8);
          expect(find.text('38 ms'), findsAtLeastNWidgets(1));

          // Switch to Tab 2: Connections & open Connection Detail bottom sheet
          await tester.tap(find.text('实时连接'));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 220));
          await settleFrames();
          expect(find.text('www.google.com:443'), findsOneWidget);
          await tester.tap(find.text('www.google.com:443'));
          await settleFrames();
          expect(find.text('连接详情'), findsOneWidget);
          await tester.tap(find.byTooltip('关闭'));
          await settleFrames();
          expect(tester.takeException(), isNull);

          // Switch to Tab 3: Rules (verify per-RuleSet individual update button!) & Rule Providers
          await tester.tap(find.text('规则'));
          await settleFrames();
          expect(find.text('openai.com'), findsOneWidget);
          expect(find.text('google'), findsOneWidget);
          expect(find.text('更新'), findsOneWidget);
          await tester.tap(find.text('更新'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await settleFrames(8);
          expect(mihomoServer.updatedProviders, contains('rule:google'));

          await tester.tap(find.textContaining('规则集合'));
          await settleFrames(10);
          expect(find.text('google'), findsOneWidget);

          // Dismiss any queued top action toast banners (e.g., delay test + rule update).
          for (var i = 0; i < 3; i++) {
            await tester.flingFrom(
              const Offset(195, 28),
              const Offset(0, -140),
              1400,
            );
            await settleFrames(6);
          }

          // Open Logs page from top-right `[⋮]` menu (no longer in bottom dock)
          await tester.tap(find.byTooltip('更多'));
          await settleFrames();
          expect(find.text('运行日志'), findsOneWidget);
          await tester.tap(find.text('运行日志'));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 180));
          await settleFrames();
          expect(find.text('OpenClash 日志'), findsOneWidget);
          await tester.tap(find.text('OpenClash 日志'));
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await settleFrames(10);
          expect(
            find.textContaining('OpenClash Start Successful'),
            findsOneWidget,
          );
          await tester.tap(find.byTooltip('返回').last);
          await settleFrames();

          // Open Check-for-Updates sheet from top-right `[⋮]` menu
          await tester.tap(find.byTooltip('更多'));
          await settleFrames();
          await tester.tap(find.textContaining('检查与更新'));
          await settleFrames();
          expect(find.text('检查与更新 OpenClash'), findsOneWidget);
          await tester.tap(find.byTooltip('关闭'));
          await settleFrames();

          expect(tester.takeException(), isNull);
        });
      },
    );

    test('Mihomo models tolerate out-of-range timestamps and testProxyDelay surfaces HTTP 401', () async {
      final conn = MihomoConnection.fromJson({
        'id': 'bad-ts',
        'start': 999999999999999999,
      });
      expect(conn.start, isNull);
      final rp = MihomoRuleProvider.fromJson('fallback', {
        'name': '  keep-spaces  ',
        'updatedAt': -999999999999999999,
      });
      expect(rp.name, '  keep-spaces  ');
      expect(rp.updatedAt, isNull);

      final authServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => authServer.close(force: true));
      authServer.listen((req) async {
        req.response.statusCode = 401;
        req.response.write('{"message":"unauthorized"}');
        await req.response.close();
      });

      final mc = MihomoClient(
        baseUrl: 'http://127.0.0.1:${authServer.port}',
        secret: 'wrong',
      );
      addTearDown(mc.close);
      await expectLater(
        mc.testProxyDelay(
          'HK-01',
          testUrl: 'https://www.gstatic.com/generate_204',
        ),
        throwsA(
          isA<MihomoException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('Mihomo alpha decoupled proxy-providers merge, healthcheck routing, and 404 diagnostics', () async {
      final rootDelayHits = <String>[];
      final providerHealthHits = <String>[];
      final seenTestUrls = <String>[];

      final alphaServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => alphaServer.close(force: true));
      alphaServer.listen((req) async {
        final path = req.uri.path;
        final method = req.method;

        Future<void> writeJson(Object data, {int status = 200}) async {
          req.response.statusCode = status;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(data));
          await req.response.close();
        }

        if (method == 'GET' && path == '/version') {
          await writeJson({'meta': true, 'version': 'alpha-gbc76c13'});
          return;
        }
        if (method == 'GET' && path == '/configs') {
          await writeJson({'mode': 'rule', 'mixed-port': 7893});
          return;
        }
        if (method == 'GET' && path == '/proxies') {
          // Mihomo v1.19.29+/alpha omits proxy-provider nodes from /proxies.
          await writeJson({
            'proxies': {
              'GLOBAL': {
                'name': 'GLOBAL',
                'type': 'Selector',
                'now': '节点选择',
                'all': ['节点选择', '香港聚合', 'DIRECT'],
              },
              '节点选择': {
                'name': '节点选择',
                'type': 'Selector',
                'now': '香港聚合',
                'all': ['香港聚合', '🇭🇰 香港专线 01 ', 'SG-Provider-01', 'DIRECT'],
              },
              '香港聚合': {
                'name': '香港聚合',
                'type': 'URLTest',
                'now': '🇭🇰 香港专线 01 ',
                'testUrl': 'http://dead.example/204',
                'all': ['🇭🇰 香港专线 01 ', 'SG-Provider-01'],
              },
              'DIRECT': {'name': 'DIRECT', 'type': 'Direct', 'udp': true},
            },
          });
          return;
        }
        if (method == 'GET' && path == '/providers/proxies') {
          await writeJson({
            'providers': {
              'AirportA': {
                'name': 'AirportA',
                'vehicleType': 'HTTP',
                'proxies': [
                  {
                    'name': '🇭🇰 香港专线 01 ',
                    'type': 'Vless',
                    'udp': true,
                    'alive': true,
                    'history': [
                      {'time': '2026-12-07T10:00:00Z', 'delay': 65535},
                    ],
                  },
                  {
                    'name': 'SG-Provider-01',
                    'type': 'Hysteria2',
                    'udp': true,
                    'alive': true,
                  },
                ],
              },
            },
          });
          return;
        }
        if (method == 'GET' &&
            path.startsWith('/providers/proxies/') &&
            path.endsWith('/healthcheck')) {
          final inner = path.substring(
            '/providers/proxies/'.length,
            path.length - '/healthcheck'.length,
          );
          final slash = inner.indexOf('/');
          if (slash > 0) {
            final prov = Uri.decodeComponent(inner.substring(0, slash));
            final node = Uri.decodeComponent(inner.substring(slash + 1));
            providerHealthHits.add('$prov/$node');
            final u = req.uri.queryParameters['url'];
            if (u != null) seenTestUrls.add(u);
            if (prov == 'AirportA' && node == '🇭🇰 香港专线 01 ') {
              await writeJson({'delay': 34});
              return;
            }
            if (prov == 'AirportA' && node == 'SG-Provider-01') {
              await writeJson({'delay': 52});
              return;
            }
          }
          await writeJson({'message': 'resource not found'}, status: 404);
          return;
        }
        if (method == 'GET' &&
            path.startsWith('/proxies/') &&
            path.endsWith('/delay')) {
          final rawName = path.substring(
            '/proxies/'.length,
            path.length - '/delay'.length,
          );
          final decoded = Uri.decodeComponent(rawName);
          rootDelayHits.add(decoded);
          await writeJson({'message': 'resource not found'}, status: 404);
          return;
        }
        if (method == 'GET' &&
            path.startsWith('/group/') &&
            path.endsWith('/delay')) {
          final rawName = path.substring(
            '/group/'.length,
            path.length - '/delay'.length,
          );
          final decoded = Uri.decodeComponent(rawName);
          if (decoded == '节点选择') {
            // Simulate fast 504 on nested/provider group.
            await writeJson({
              'message': 'An error occurred in the delay test',
            }, status: 504);
            return;
          }
          await writeJson({'message': 'group not found'}, status: 404);
          return;
        }
        await writeJson({'message': 'not found'}, status: 404);
      });

      final alphaUbus = _FakeOpenClashUbusClient(cnPort: alphaServer.port);
      final store = RouterStore(prefs: PrefsStore.inMemory(), client: alphaUbus)
        ..host = 'http://127.0.0.1';
      await store.prefs.init();
      final ctrl = OpenClashController(
        store: store,
        clientFactory: (baseUrl, secret) => MihomoClient(
          baseUrl: 'http://127.0.0.1:${alphaServer.port}',
          secret: secret,
        ),
      );
      addTearDown(ctrl.dispose);

      await ctrl.init();
      expect(ctrl.mihomoConnected, isTrue);

      // Provider-only nodes must be merged into proxies with exact trailing space preserved.
      expect(ctrl.leafProxyCount, 2);
      final hk = ctrl.proxies['🇭🇰 香港专线 01 '];
      expect(hk, isNotNull);
      expect(hk!.name, '🇭🇰 香港专线 01 ');
      expect(hk.type, 'Vless');
      expect(hk.providerName, 'AirportA');
      // Sentinel 65535 delay must normalize to 0.
      expect(hk.latestDelay, 0);

      // Single-node tap on a provider-only node must hit provider healthcheck directly (0 root 404 hits).
      final singleRes = await ctrl.testSingleProxyDelayAction('🇭🇰 香港专线 01 ');
      expect(singleRes.ok, isTrue);
      expect(ctrl.delayNotifierFor('🇭🇰 香港专线 01 ').value, 34);
      expect(rootDelayHits, isEmpty);
      expect(providerHealthHits, contains('AirportA/🇭🇰 香港专线 01 '));

      // Missing node returning HTTP 404 must surface error (ok == false) without faking 0ms timeout.
      final missingRes = await ctrl.testSingleProxyDelayAction('Missing-Node');
      expect(missingRes.ok, isFalse);
      expect(missingRes.message, contains('404'));
      expect(ctrl.delayNotifierFor('Missing-Node').value, isNull);

      // Custom speedtest URL must override YAML group.testUrl and provider fallback must succeed.
      await ctrl.setDelayTestConfig(
        'http://cp.cloudflare.com/generate_204',
        4000,
      );
      seenTestUrls.clear();
      final aggGroupRes = await ctrl.testGroupDelay('香港聚合');
      expect(aggGroupRes.ok, isTrue);
      expect(ctrl.delayNotifierFor('🇭🇰 香港专线 01 ').value, 34);
      expect(ctrl.delayNotifierFor('SG-Provider-01').value, 52);
      expect(
        seenTestUrls,
        everyElement('http://cp.cloudflare.com/generate_204'),
      );

      // Fast 504 on nested selector group must fall back to per-node / resolved-leaf provider testing.
      final selectorRes = await ctrl.testGroupDelay('节点选择');
      expect(selectorRes.ok, isTrue);
      expect(ctrl.delayNotifierFor('香港聚合').value, 34);
      expect(ctrl.delayNotifierFor('🇭🇰 香港专线 01 ').value, 34);
      expect(ctrl.delayNotifierFor('SG-Provider-01').value, 52);
    });

    test('OpenClash plugin version parsing (APK/OPKG) & Mihomo Alpha channel detection', () {
      expect(
        UbusOpenClashExtensions.extractOpenClashVersionFromPackageData(
          'P:base-files\nV:1654\n\nP:luci-app-openclash\nV:0.46.086-r1\nT:OpenClash\n',
        ),
        'v0.46.086-r1',
      );
      expect(
        UbusOpenClashExtensions.extractOpenClashVersionFromPackageData(
          'Package: luci-app-openclash\nVersion: 0.46.086-beta\nStatus: install ok\n',
        ),
        'v0.46.086-beta',
      );
      expect(
        UbusOpenClashExtensions.extractOpenClashVersionFromPackageData(
          '[{"name":"luci-app-openclash","version":"0.46.090-r2"}]',
        ),
        'v0.46.090-r2',
      );
      expect(
        UbusOpenClashExtensions.extractOpenClashVersionFromPackageData(
          'luci-app-openclash-0.46.088-r1',
        ),
        'v0.46.088-r1',
      );

      final alphaVer = UbusOpenClashExtensions.extractMihomoAlphaVersion({
        'tag_name': 'Prerelease-Alpha',
        'assets': [
          {'name': 'checksums.txt'},
          {'name': 'mihomo-linux-arm64-alpha-8800161.gz'},
        ],
      });
      expect(alphaVer, 'alpha-8800161');

      const masterCoreVer = 'alpha-gbc76c13\nalpha-smart-gdaf3ad0\n';
      expect(
        UbusOpenClashExtensions.extractOpenClashCoreVersion(masterCoreVer),
        'alpha-gbc76c13',
      );
      expect(
        UbusOpenClashExtensions.extractOpenClashCoreVersion(
          masterCoreVer,
          smart: true,
        ),
        'alpha-smart-gdaf3ad0',
      );

      final store = RouterStore(prefs: PrefsStore.inMemory());
      final ctrl = OpenClashController(store: store);
      addTearDown(ctrl.dispose);
      ctrl.version = const MihomoVersion(meta: true, version: 'alpha-gbc76c13');
      expect(ctrl.isAlphaCore, isTrue);
      // Stable 1.19.34 must NOT be treated as newer than Alpha core.
      ctrl.latestCoreVersion = 'v1.19.34';
      expect(ctrl.coreUpdateAvailable, isFalse);
      // Exact OpenClash master core_version match -> already latest.
      ctrl.latestCoreVersion = 'alpha-gbc76c13';
      expect(ctrl.coreUpdateAvailable, isFalse);
      // Matching alpha commit hash (with/without 'g' prefix) -> already latest.
      ctrl.latestCoreVersion = 'alpha-bc76c13';
      expect(ctrl.coreUpdateAvailable, isFalse);
      // Newer alpha commit hash -> update available.
      ctrl.latestCoreVersion = 'alpha-8800161';
      expect(ctrl.coreUpdateAvailable, isTrue);
    });

    test('Zero Material 3 imports anywhere in lib/', () {
      final libDir = Directory('lib');
      final dartFiles = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          content.contains('package:flutter/material.dart'),
          isFalse,
          reason: '${file.path} must not import Material 3',
        );
      }
    });

    test('Zashboard proxy group icon library parses gallery & reflect-list, matches bilingual groups, and persists', () async {
      const sampleOrz3Json = '''
{
  "name": "Orz-3 Mini Color",
  "description": "Test Icon Pack",
  "icons": [
    {"name": "HK.png", "url": "https://raw.githubusercontent.com/Orz-3/mini/master/Color/HK.png"},
    {"name": "OpenAI.png", "url": "https://raw.githubusercontent.com/Orz-3/mini/master/Color/OpenAI.png"},
    {"name": "Netflix.png", "url": "https://raw.githubusercontent.com/Orz-3/mini/master/Color/Netflix.png"},
    {"name": "Proxy.png", "url": "https://raw.githubusercontent.com/Orz-3/mini/master/Color/Proxy.png"},
    {"name": "Direct.png", "url": "https://raw.githubusercontent.com/Orz-3/mini/master/Color/Direct.png"}
  ]
}
''';
      final prefs = PrefsStore.inMemory();
      final store = RouterStore(prefs: prefs);
      var fetchCalls = 0;
      final ctrl = OpenClashController(
        store: store,
        iconUrlFetcher: (uri) async {
          fetchCalls++;
          if (uri.host == 'primary-down.example') {
            throw const SocketException('unreachable');
          }
          return sampleOrz3Json;
        },
      );
      addTearDown(ctrl.dispose);

      ctrl.proxies = {
        'GLOBAL': const MihomoProxyNode(
          name: 'GLOBAL',
          type: 'Selector',
          all: ['🚀 节点选择', '🇭🇰 香港节点', '💬 OpenAI', '🎬 奈飞视频', '🎯 全球直连'],
        ),
        '🚀 节点选择': const MihomoProxyNode(
          name: '🚀 节点选择',
          type: 'Selector',
          all: ['🇭🇰 香港节点'],
        ),
        '🇭🇰 香港节点': const MihomoProxyNode(
          name: '🇭🇰 香港节点',
          type: 'URLTest',
          icon: 'https://config.example/hk.png',
          all: ['HK-01'],
        ),
        '💬 OpenAI': const MihomoProxyNode(
          name: '💬 OpenAI',
          type: 'Selector',
          all: ['HK-01'],
        ),
        '🎬 奈飞视频': const MihomoProxyNode(
          name: '🎬 奈飞视频',
          type: 'Selector',
          all: ['HK-01'],
        ),
        '🎯 全球直连': const MihomoProxyNode(
          name: '🎯 全球直连',
          type: 'Selector',
          all: ['DIRECT'],
        ),
      };

      // Load with primary failure -> automatically retries fallback URL.
      final res = await ctrl.loadIconLibraryFromUrl(
        'https://primary-down.example/miniColor.json',
        fallbackUrl: 'https://fallback.example/miniColor.json',
        nameOverride: 'Orz-3 彩色',
      );
      expect(res.ok, isTrue);
      expect(fetchCalls, 2);
      expect(ctrl.iconLibraries.length, 1);
      expect(ctrl.totalLoadedIcons, 5);

      // GitHub raw URL rewritten to jsDelivr CDN when acceleration is on.
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['💬 OpenAI']!),
        'https://testingcf.jsdelivr.net/gh/Orz-3/mini@master/Color/OpenAI.png',
      );
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['🎬 奈飞视频']!),
        'https://testingcf.jsdelivr.net/gh/Orz-3/mini@master/Color/Netflix.png',
      );
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['🚀 节点选择']!),
        'https://testingcf.jsdelivr.net/gh/Orz-3/mini@master/Color/Proxy.png',
      );
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['🎯 全球直连']!),
        'https://testingcf.jsdelivr.net/gh/Orz-3/mini@master/Color/Direct.png',
      );

      // Config native icon takes precedence by default.
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['🇭🇰 香港节点']!),
        'https://config.example/hk.png',
      );

      // Switching preferIconLibraryOverConfig overrides config icon with library.
      await ctrl.setPreferIconLibraryOverConfig(true);
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['🇭🇰 香港节点']!),
        'https://testingcf.jsdelivr.net/gh/Orz-3/mini@master/Color/HK.png',
      );

      // Turning CDN acceleration off preserves original raw.githubusercontent.com URL.
      await ctrl.setIconCdnAcceleration(false);
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['💬 OpenAI']!),
        'https://raw.githubusercontent.com/Orz-3/mini/master/Color/OpenAI.png',
      );

      // Import Zashboard settings backup JSON (`config/icon-reflect-list`).
      final zashboardBackup = jsonEncode({
        'config/icon-reflect-list': jsonEncode([
          {
            'name': '💬 OpenAI',
            'icon': 'https://custom.example/chatgpt-v2.png',
            'uuid': 'z-rule-1',
          },
        ]),
      });
      final impRes = await ctrl.importIconJson(zashboardBackup);
      expect(impRes.ok, isTrue);
      expect(
        ctrl.resolveGroupIcon(ctrl.proxies['💬 OpenAI']!),
        'https://custom.example/chatgpt-v2.png',
      );

      // Export Zashboard JSON round-trip.
      final exported =
          jsonDecode(ctrl.exportZashboardReflectListJson()) as List;
      expect(exported.length, 1);
      expect((exported.first as Map)['name'], '💬 OpenAI');

      // Re-hydrate from persisted prefs in a brand-new controller.
      final ctrl2 = OpenClashController(store: store);
      addTearDown(ctrl2.dispose);
      await ctrl2.init();
      expect(ctrl2.iconLibraries.length, 1);
      expect(ctrl2.iconReflectRules.length, 1);
      expect(ctrl2.preferIconLibraryOverConfig, isTrue);
      expect(ctrl2.iconCdnAcceleration, isFalse);
    });

    testWidgets(
      'OpenClash Icon Library sheet & ProxyGroupIconAvatar render cleanly without overflow',
      (WidgetTester tester) async {
        // Valid 1x1 transparent PNG data URI (no real network needed in widget test).
        const tinyPngDataUri =
            'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2dIAAAAASUVORK5CYII=';

        final store = RouterStore(prefs: PrefsStore.inMemory());
        final ctrl = OpenClashController(store: store);
        addTearDown(ctrl.dispose);

        ctrl.proxies = {
          'GLOBAL': const MihomoProxyNode(
            name: 'GLOBAL',
            type: 'Selector',
            all: ['🇭🇰 香港节点'],
          ),
          '🇭🇰 香港节点': const MihomoProxyNode(
            name: '🇭🇰 香港节点',
            type: 'URLTest',
            all: ['HK-01'],
          ),
        };
        await ctrl.importIconJson(
          jsonEncode({
            'name': 'Test Pack',
            'icons': [
              {'name': 'HK.png', 'url': tinyPngDataUri},
            ],
          }),
        );

        late BuildContext hostCtx;
        final scheme = ui.ColorScheme.fromSeed(
          seedColor: const Color(0xFF007AFF),
          brightness: Brightness.light,
        );
        await tester.pumpWidget(
          ui.PrismApp(
            title: 'Icon Test',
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
            home: Builder(
              builder: (context) {
                hostCtx = context;
                return ui.Surface(
                  child: Center(
                    child: ProxyGroupIconAvatar(
                      url: ctrl.resolveGroupIcon(ctrl.proxies['🇭🇰 香港节点']!),
                      size: 28,
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(Image), findsOneWidget);

        // Open the Icon Library management sheet and verify core UI controls.
        showOpenClashIconLibrarySheet(hostCtx, ctrl);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('节点组图标库'), findsOneWidget);
        expect(find.text('在节点组显示图标'), findsOneWidget);
        expect(find.text('Orz-3 彩色'), findsOneWidget);
        expect(find.text('Test Pack'), findsOneWidget);
      },
    );
  });
}
