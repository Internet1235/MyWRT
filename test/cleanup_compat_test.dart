import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/data/ssh_service.dart';
import 'package:maofan_router/data/ubus_client.dart';

class _RecordingSsh extends SshService {
  final commands = <String>[];
  final timeouts = <Duration>[];

  @override
  Future<({bool ok, int exitCode, String stdout, String stderr})> runCommand(
    RouterProfile profile,
    String command, {
    String? stdinText,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    commands.add(command);
    timeouts.add(timeout);
    if (command.startsWith("'/bin/false'")) {
      return (ok: false, exitCode: 23, stdout: 'out', stderr: 'err');
    }
    return (ok: true, exitCode: 0, stdout: '  fixture contents\n', stderr: '');
  }
}

class _ReadCountingPrefs extends PrefsStore {
  _ReadCountingPrefs() : super.inMemory();
  int snapshotReads = 0;
  int appsReads = 0;

  @override
  String getString(String key, {String fallback = ''}) {
    if (key.startsWith('snapshotCache_')) snapshotReads++;
    if (key.startsWith('appsCache_')) appsReads++;
    return super.getString(key, fallback: fallback);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previousHttpOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = previousHttpOverrides);

  test('shared SSH fallback preserves exit/status, exact option scope, and staged commit', () async {
    // Local JSON-RPC fixture only. All SSH commands are recorded in a mock;
    // no SSH server or router is contacted.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      final json = jsonDecode(raw) as Map;
      final rpc = json['params'] as List;
      final isLogin = rpc[1] == 'session' && rpc[2] == 'login';
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'jsonrpc': '2.0', 'id': json['id'],
        'result': isLogin
            ? [0, {'ubus_rpc_session': 'fixture', 'acls': {'ubus': {'session': ['login'], 'uci': ['get']}}}]
            : [6],
      }));
      await request.response.close();
    });
    final c = UbusClient();
    addTearDown(c.dispose);
    final ssh = _RecordingSsh();
    c.sshService = ssh;
    c.sshProfileProvider = () => const RouterProfile(
      id: 'fixture', name: 'Fixture', host: '127.0.0.1', password: 'fixture',
    );
    await c.login(
      baseUrl: 'http://127.0.0.1:${server.port}',
      username: 'root', password: 'fixture',
    );
    final exec = await c.call('file', 'exec', {'command': '/bin/false', 'params': ['a b']});
    expect(exec, {'code': 23, 'stdout': 'out', 'stderr': 'err'});
    expect(ssh.timeouts.single, const Duration(seconds: 90));
    final read = await c.call('file', 'read', {'path': '/etc/fixture'});
    expect(read['data'], '  fixture contents\n');
    expect(ssh.commands.last, "cat '/etc/fixture'");
    expect(ssh.timeouts.last, const Duration(seconds: 20));
    final count = ssh.commands.length;
    await c.call('uci', 'delete', {'config': 'fixture', 'section': 'test', 'options': []});
    expect(ssh.commands.length, count);
    await c.call('uci', 'delete', {
      'config': 'fixture', 'section': 'test', 'options': ['alpha', 'beta'],
    });
    final delete = ssh.commands.last;
    expect(delete, contains("'fixture.test.alpha'"));
    expect(delete, contains("'fixture.test.beta'"));
    expect(delete, isNot(contains("delete 'fixture.test';")));
    await c.call('uci', 'commit', {'config': 'fixture'});
    expect(ssh.commands.last, "uci commit 'fixture'");
    expect(ssh.commands.length, count + 2);
  });

  test('successful live login does not decode and discard cached Home data', () async {
    final prefs = _ReadCountingPrefs();
    await prefs.setString('snapshotCache_fixture', jsonEncode({
      'board': {'model': 'Stale'}, 'time': 1, 'uptime': 1,
    }));
    await prefs.setString('appsCache_fixture', '{}');
    final transport = UbusClient(postOverride: (uri, body) async {
      final j = jsonDecode(body) as Map;
      final p = j['params'] as List;
      return jsonEncode({'id': j['id'], 'result': [0,
        if (p[1]=='session' && p[2]=='login') {'ubus_rpc_session':'fixture'}
        else if (p[1]=='maofan' && p[2]=='snapshot')
          {'board': {'model':'Live'}, 'time': 20, 'uptime': 20}
        else <String,dynamic>{},
      ]});
    });
    final store = RouterStore(client: transport, prefs: prefs);
    addTearDown(store.dispose);
    const profile = RouterProfile(id:'fixture',name:'Fixture',host:'127.0.0.1');
    store.routerProfiles=[profile];
    store.activeProfileId=profile.id;
    expect((await store.login(baseUrl:profile.normalizedBaseUrl,user:'root',
        password:'fixture', remember:true, profileId:profile.id)).ok,true);
    expect(store.snapshot!.board.model, 'Live');
    expect(prefs.snapshotReads, 0);
    expect(prefs.appsReads, 1);
    store.stopPolling();
  });

  test('shared ordinary preference writer preserves exact native method names and values', () async {
    const channel = MethodChannel('maofan_router/prefs');
    final calls = <MethodCall>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final prefs = PrefsStore();
    await prefs.setString('example', 'text');
    await prefs.setInt('number', 42);
    await prefs.setBool('flag', true);
    await prefs.remove('example');
    expect(calls.map((c) => c.method), ['setString', 'setInt', 'setBool', 'remove']);
    expect(calls.map((c) => c.arguments), [
      {'key':'example','value':'text'}, {'key':'number','value':42},
      {'key':'flag','value':true}, {'key':'example'},
    ]);
    expect(prefs.getString('example'), '');
    expect(prefs.getInt('number'), 42);
    expect(prefs.getBool('flag'), true);
  });
}
