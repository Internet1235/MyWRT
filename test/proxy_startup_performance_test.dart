import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/mihomo_client.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/plugin_runtime.dart';
import 'package:maofan_router/data/ssh_service.dart';
import 'package:maofan_router/data/ubus_client.dart';

class _Channel extends Fake implements SSHSession {
  _Channel(this.reply, {this.gate}) {
    _sink.stream.listen((chunk) => script.addAll(chunk));
  }
  final List<int> script = [];
  final StreamController<Uint8List> _sink = StreamController();
  final String reply;
  final Completer<void>? gate;
  bool ended = false;
  @override
  StreamSink<Uint8List> get stdin => _sink.sink;
  @override
  Stream<Uint8List> get stdout async* {
    if (gate != null) await gate!.future;
    yield Uint8List.fromList(utf8.encode(reply));
  }

  @override
  Stream<Uint8List> get stderr => const Stream.empty();
  @override
  Future<void> get done => Future.value();
  @override
  int? get exitCode => 0;
  @override
  void close() {
    ended = true;
  }
}

class _Session extends Fake implements SSHClient {
  final requests = <String>[];
  final channels = <_Channel>[];
  bool ended = false;
  String reply =
      'root 555\ncandidate 555\nowner 555 111 mark\nlisten 127.0.0.1:9090\nfd 222\ntcp 0100007F:2382 222\nlocal 127.0.0.1\ndone\n';
  Completer<void>? gate;
  @override
  Future<SSHSession> execute(
    String cmd, {
    SSHPtyConfig? pty,
    SSHX11Config? x11,
    Map<String, String>? environment,
  }) async {
    requests.add(cmd);
    final c = _Channel(reply, gate: gate);
    channels.add(c);
    return c;
  }

  @override
  bool get isClosed => ended;
  @override
  Future<void> close() async {
    ended = true;
  }
}

class _Service extends SshService {
  final sessions = <_Session>[];
  @override
  Future<SSHClient> connectClient(
    RouterProfile profile, {
    Duration timeout = const Duration(seconds: 9),
    bool persistHostKey = true,
  }) async {
    final c = _Session();
    sessions.add(c);
    return c;
  }
}

class _RcFixture extends UbusClient {
  _RcFixture(this.mode);
  final String mode;
  final requests = <String?>[];
  static const rows = <String, dynamic>{
    'openclash': {'enabled': true, 'running': true},
    'nikki': {'enabled': false, 'running': false},
    'momo': {'enabled': true, 'running': false},
    'firewall': {'enabled': true, 'running': true},
  };
  @override
  Future<Map<String, dynamic>> call(
    String object,
    String method, [
    Map<String, dynamic> args = const {},
  ]) async {
    expect((object, method), ('rc', 'list'));
    final name = args['name'] as String?;
    requests.add(name);
    if (mode == 'deny') throw const UbusException('not allowed', code: 6);
    if (mode == 'invalid' && name != null) {
      throw const UbusException('unsupported parameter', code: 2);
    }
    if (mode == 'ignore' || name == null) return rows;
    return {if (rows.containsKey(name)) name: rows[name]};
  }
}

Future<void> _until(bool Function() f) async {
  for (int i = 0; i < 500 && !f(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  expect(f(), isTrue);
}

void main() {
  test('rc.list is scoped on the router, preserves the full-table fallback and never guesses on ACL failure', () async {
    final fast = _RcFixture('exact');
    final only = await fast.fetchInitRows({'openclash'});
    expect(only.single.running, isTrue);
    expect(fast.requests, ['openclash']);
    final plugins = await fast.fetchInitRows({'nikki', 'nikkic', 'momo'});
    expect(plugins.map((s) => s.name).toSet(), {'nikki', 'momo'});
    expect(fast.requests, ['openclash', 'nikki', 'nikkic', 'momo']);
    final ignored = _RcFixture('ignore');
    expect(
      (await ignored.fetchInitRows({'nikki', 'nikkic', 'momo'})).length,
      2,
    );
    expect(ignored.requests, ['nikki']);
    final legacy = _RcFixture('invalid');
    expect((await legacy.fetchInitRows({'openclash'})).single.enabled, isTrue);
    expect(legacy.requests, ['openclash', null]);
    final denied = _RcFixture('deny');
    await expectLater(
      denied.fetchInitRows({'openclash'}),
      throwsA(isA<UbusException>()),
    );
    expect(denied.requests, ['openclash']);
  });

  test('proofs share only waiting callers in the same phase; in-flight or post-response needs fresh observation', () async {
    final gates = <Completer<void>>[];
    final q = FreshControllerProofs(() {
      final c = Completer<void>();
      gates.add(c);
      return c.future;
    }, batch: Duration.zero);
    final first = q.require(ControllerProofStage.connectedPeer);
    final also = q.require(ControllerProofStage.connectedPeer);
    expect(identical(first, also), isTrue);
    await _until(() => gates.length == 1);
    final late = q.require(ControllerProofStage.connectedPeer);
    final post = q.require(ControllerProofStage.afterResponse);
    expect(identical(late, first), isFalse);
    expect(identical(late, post), isFalse);
    expect(q.pending, isTrue);
    gates[0].complete();
    await first;
    await _until(() => gates.length == 2);
    final failed = expectLater(late, throwsStateError);
    gates[1].completeError(StateError('owner changed'));
    await failed;
    await _until(() => gates.length == 3);
    gates[2].complete();
    await post;
    expect(q.pending, isFalse);
    final next = q.require(ControllerProofStage.watchdog);
    await _until(() => gates.length == 4);
    gates.last.complete();
    await next;
  });

  final previous = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = null);
  tearDownAll(() => HttpOverrides.global = previous);
  test('real HTTP RPC 6: current private-session witness and host pin reuse SSH only; failed/stale identity and logout refuse credentials', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final ssh = _Service();
    final client = UbusClient()..sshService = ssh;
    addTearDown(client.dispose);
    final base = 'http://127.0.0.1:${server.port}';
    final profile = RouterProfile(
      id: 'local-fixture',
      name: 'fixture',
      host: '127.0.0.1',
      port: server.port,
      username: 'tester',
      password: 'fixture-only',
      sshHostKeySha256: '00' * 32,
    );
    client.sshProfileProvider = () => profile;
    int logins = 0, denials = 0, anonymous = 0, authenticated = 0;
    String active = '';
    bool expired = false, publicBoard = false, rejectLogin = false;
    server.listen((request) async {
      final req = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      final p = req['params'] as List;
      Object result;
      switch ('${p[1]}.${p[2]}') {
        case 'session.login':
          if (rejectLogin) {
            result = [6];
            break;
          }
          active = (++logins).toString().padLeft(32, 'b');
          result = [
            0,
            {
              'ubus_rpc_session': active,
              'acls': {
                'ubus': {
                  'file': ['exec'],
                },
              },
            },
          ];
        case 'session.destroy':
          result = [0, {}];
        case 'uci.get':
        case 'file.list':
          result = [6];
        case 'file.exec':
          denials++;
          result = [6];
        case 'system.board':
          if (p[0] == '0' * 32) {
            anonymous++;
            result = publicBoard
                ? [
                    0,
                    {'model': 'public-board'},
                  ]
                : [6];
          } else {
            authenticated++;
            result = (!expired && p[0] == active)
                ? [
                    0,
                    {'model': 'test-board'},
                  ]
                : [6];
          }
        default:
          result = [4];
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({'jsonrpc': '2.0', 'id': req['id'], 'result': result}),
      );
      await request.response.close();
    });
    await client.login(
      baseUrl: base,
      username: 'tester',
      password: 'fixture-only',
    );
    expect(await client.openClashOwner('127.0.0.1', 9090), isNotNull);
    expect(logins, 1);
    expect(denials, 1);
    expect(ssh.sessions.length, 1);
    final sess = ssh.sessions.single;
    expect(sess.requests.single, "/bin/sh -s -- 'openclash'");
    expect(
      utf8.decode(sess.channels.single.script),
      contains('service_roots()'),
    );
    sess.gate = Completer<void>();
    final activeProof = client.openClashOwner('127.0.0.1', 9090);
    await _until(() => sess.channels.length == 2);
    // A concurrent read-only RPC with no SSH fallback must not rotate an
    // authenticated SID or abort the current profile's other proofs.
    await expectLater(
      client.call('file', 'list', {'path': '/fixture'}),
      throwsA(isA<UbusException>()),
    );
    await expectLater(
      client.call('uci', 'get', {'config': 'denied-fixture'}),
      throwsA(isA<UbusException>()),
    );
    expect(logins, 1);
    sess.gate!.complete();
    sess.gate = null;
    expect(await activeProof, isNotNull);
    expect(denials, 1);
    expect(logins, 1);
    expect(ssh.sessions.length, 1);
    expect(sess.channels.length, 2);
    expect(anonymous, 4);
    expect(authenticated, 4);

    // New check must read the current fd/process, not return the previous answer.
    sess.reply = 'root 555\ncandidate 555\nowner 555 111 mark\nlisten 127.0.0.1:9090\nfd 222\ntcp 0100007F:2382 333\nlocal 127.0.0.1\ndone\n';
    expect(await client.openClashOwner('127.0.0.1', 9090), isNull);
    expect(sess.channels.length, 3);

    sess.gate = Completer();
    final pending = client.openClashOwner('127.0.0.1', 9090);
    await _until(() => sess.channels.length == 4);
    await client.logout();
    expect(sess.ended, isTrue);
    expired = true;
    sess.gate!.complete();
    expect(await pending, isNull);
    expect(client.hasSession, isFalse);
    expect(ssh.sessions.length, 1);

    // A public system.board is not an authentication witness. If rpcd also
    // rejects renewal, not even a previously working SSH connection may run.
    await client.login(
      baseUrl: base,
      username: 'tester',
      password: 'fixture-only',
    );
    expired = false;
    publicBoard = true;
    rejectLogin = true;
    expect(await client.openClashOwner('127.0.0.1', 9090), isNull);
    expect(ssh.sessions.length, 1);
  });

  test('lease refuses unpinned or changed account, separates channels and expires when idle', () async {
    final ssh = _Service(),
        lease = RuntimeSshLease(idle: const Duration(milliseconds: 12));
    addTearDown(lease.clear);
    const unpinned = RouterProfile(id: 'fixture', name: 'A', host: '127.0.0.1');
    final p = unpinned.copyWith(sshHostKeySha256: 'aa' * 32);
    var current = true;
    Future<void> issue(RouterProfile profile, String sid) async {
      await lease.run(
        service: ssh,
        profile: profile,
        binding: RuntimeSshLease.scope(profile, sid, 'http://127.0.0.1'),
        current: () => current,
        command: 'fixture',
        timeout: const Duration(seconds: 2),
      );
    }

    await expectLater(
      issue(unpinned, 'one'),
      throwsA(isA<SshServiceException>()),
    );
    expect(ssh.sessions, isEmpty);
    await Future.wait([issue(p, 'one'), issue(p, 'one')]);
    expect(ssh.sessions.length, 1);
    expect(ssh.sessions[0].channels.length, 2);
    await issue(p, 'two');
    expect(ssh.sessions[0].ended, isTrue);
    expect(ssh.sessions.length, 2);
    await _until(() => ssh.sessions[1].ended);
    current = false;
    await expectLater(issue(p, 'two'), throwsA(isA<SshServiceException>()));
  });
}
