import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/plugin_runtime.dart';
import 'package:maofan_router/data/ubus_client.dart';
import 'package:maofan_router/data/ubus_openclash_ext.dart';

const _router = '192.0.2.2';

String _evidence(
  int pid,
  int port,
  int inode, {
  String mark = 'meta-12-34-56',
}) {
  final hexPort = port.toRadixString(16).padLeft(4, '0').toUpperCase();
  return 'root $pid\ncandidate $pid\nowner $pid 123 $mark\n'
      'listen $_router:$port\nfd $inode\n'
      'tcp 020200C0:$hexPort $inode\nlocal $_router\ndone';
}

class _RouterFixture {
  final running = <String, bool>{};
  final probes = <String, (int, String)>{};
  int secretReads = 0;
  int setCount = 0, commitCount = 0, restarts = 0;
  bool applyReload = false;
  String yaml = 'external-controller: 192.0.2.2:9090';
  (int, String) secretResult = (1, '');
  String? afterCommitProbe;

  Future<UbusClient> connect({String host = _router}) async {
    final client = UbusClient(
      postOverride: (_, body) async {
        final request = jsonDecode(body) as Map<String, dynamic>;
        final params = request['params'] as List<dynamic>;
        final rpc = '${params[1]}.${params[2]}';
        final arguments = params[3] as Map<String, dynamic>;
        Map<String, dynamic> reply = {};
        switch (rpc) {
          case 'session.login':
            reply = {
              'ubus_rpc_session': 'test-session',
              if (applyReload)
                'acls': {
                  'ubus': {
                    'uci': ['get', 'set', 'apply'],
                  },
                },
            };
          case 'rc.list':
            reply = {
              for (final service in running.entries)
                service.key: {'enabled': true, 'running': service.value},
            };
          case 'uci.get':
            final service = arguments['config'];
            reply = {
              'values': {
                if (running.containsKey(service))
                  'config': {'enabled': '1', 'profile': 'fixture'},
              },
            };
          case 'uci.set':
            setCount++;
          case 'uci.apply':
          case 'uci.commit':
            commitCount++;
            if (afterCommitProbe != null)
              probes['openclash'] = (0, afterCommitProbe!);
          case 'rc.init':
            if (arguments['action'] == 'restart') restarts++;
          case 'file.read':
            reply = {'data': yaml};
          case 'file.exec':
            final args = arguments['params'] as List<dynamic>;
            final command = arguments['command'];
            if (command == '/bin/sh' &&
                args.length == 2 &&
                args[0] == '-c' &&
                (args[1] as String).contains('for s in nikki nikkic momo')) {
              reply = {'code': 0, 'stdout': '${running.keys.join('\n')}\ndone'};
            } else if (command == '/bin/sh' &&
                args.length == 4 &&
                args[2] == 'mywrt') {
              final probe = probes[args[3]] ?? (1, '');
              reply = {'code': probe.$1, 'stdout': probe.$2};
            } else {
              secretReads++;
              reply = {'code': secretResult.$1, 'stdout': secretResult.$2};
            }
        }
        return jsonEncode({
          'id': request['id'],
          'result': [0, reply],
        });
      },
    );
    addTearDown(client.dispose);
    await client.login(
      baseUrl: 'http://$host',
      username: 'root',
      password: 'test',
    );
    return client;
  }

  List<RouterService> get services => [
    for (final service in running.entries)
      RouterService(name: service.key, enabled: true, running: service.value),
  ];
}

void main() {
  test(
    'MoMo secret preserves exact JSON string and failed read is not empty',
    () async {
      final fixture = _RouterFixture()
        ..running['momo'] = true
        ..probes['momo'] = (0, _evidence(200, 9091, 2000))
        ..secretResult = (0, '{"secret":" keep spaces "}');
      final client = await fixture.connect();
      final state = (await client.pluginStates(fixture.services)).single;
      expect(
        await client.pluginControllerSecret(state, () => true),
        ' keep spaces ',
      );
      fixture.secretResult = (1, '');
      await expectLater(
        client.pluginControllerSecret(state, () => true),
        throwsA(isA<UbusException>()),
      );
      fixture.secretResult = (0, '{}');
      expect(await client.pluginControllerSecret(state, () => true), '');
    },
  );

  test(
    'unbound hostname and unverified TLS have explicit unavailable state',
    () async {
      final fixture = _RouterFixture()
        ..running['nikki'] = true
        ..probes['nikki'] = (0, _evidence(100, 9090, 1000));
      final named = await fixture.connect(host: 'router.lan');
      final state = (await named.pluginStates(fixture.services)).single;
      expect(state.manageable, isTrue);
      expect(state.hasController, isFalse);
      expect(state.message, contains('域名'));
      fixture.probes['nikki'] = (
        0,
        _evidence(
          100,
          9090,
          1000,
        ).replaceFirst('listen $_router:9090', 'unsupported tls'),
      );
      final numeric = await fixture.connect();
      final tls = (await numeric.pluginStates(fixture.services)).single;
      expect(tls.manageable, isTrue);
      expect(tls.hasController, isFalse);
      expect(tls.message, contains('TLS'));
    },
  );

  test(
    'OpenClash apply reload revalidates new owner, without a second restart',
    () async {
      final fixture = _RouterFixture()
        ..running['openclash'] = true
        ..probes['openclash'] = (0, _evidence(100, 9090, 1000))
        ..applyReload = true
        ..afterCommitProbe = _evidence(200, 9090, 2000);
      final client = await fixture.connect();
      final old = (await client.openClashState(fixture.services.single)).owner!;
      await client.saveOpenClashUciOptions(
        {'operation_mode': 'rule'},
        expected: old,
        restartService: true,
      );
      expect(fixture.commitCount, 1);
      expect(fixture.restarts, 0);
    },
  );

  test(
    'OpenClash plain commit restarts freshly verified config generation',
    () async {
      final fixture = _RouterFixture()
        ..running['openclash'] = true
        ..probes['openclash'] = (0, _evidence(100, 9090, 1000))
        ..afterCommitProbe = _evidence(100, 9090, 1000, mark: 'new-config');
      final client = await fixture.connect();
      final old = (await client.openClashState(fixture.services.single)).owner!;
      await client.saveOpenClashUciOptions(
        {'operation_mode': 'rule'},
        expected: old,
        restartService: true,
      );
      expect(fixture.commitCount, 1);
      expect(fixture.restarts, 1);
    },
  );

  test('flow-style and aliased YAML ports cannot bypass occupancy check', () async {
    final fixture = _RouterFixture()
      ..running['openclash'] = true
      ..probes['openclash'] = (
        0,
        _evidence(
          100,
          9090,
          1000,
        ).replaceFirst('done', 'tcp 020200C0:2383 2000\ndone'),
      );
    final client = await fixture.connect();
    final old = (await client.openClashState(fixture.services.single)).owner!;
    for (final yaml in [
      '{"external-controller": "192.0.2.2:9091"}',
      'base: &controller "192.0.2.2:9091"\nexternal-controller: *controller',
    ]) {
      fixture.yaml = yaml;
      await expectLater(
        client.switchOpenClashConfigProfile(
          '/etc/openclash/config/test.yaml',
          expected: old,
          restartService: false,
        ),
        throwsA(isA<UbusException>()),
      );
    }
    expect(fixture.setCount, 0);
    expect(fixture.commitCount, 0);
  });

  test('Nikki and MoMo each need their own verified listening inode', () async {
    final fixture = _RouterFixture()
      ..running.addAll({'nikki': true, 'momo': true})
      ..probes.addAll({
        'nikki': (0, _evidence(100, 9090, 1000)),
        'momo': (0, _evidence(200, 9091, 2000, mark: 'hash-8-${'a' * 64}')),
      });
    final client = await fixture.connect();
    final states = await client.pluginStates(fixture.services);
    final nikki = states.singleWhere((p) => p.id == 'nikki');
    final momo = states.singleWhere((p) => p.id == 'momo');
    expect(nikki.title, 'Nikki');
    expect(nikki.hasController, isTrue);
    expect(nikki.controller, Uri.parse('http://$_router:9090'));
    expect(momo.hasController, isTrue);
    expect(momo.controller, Uri.parse('http://$_router:9091'));
    expect(momo.owner?.pid, 200);
  });

  test(
    'occupied port without owned socket never reads controller secret',
    () async {
      final fixture = _RouterFixture()
        ..running['momo'] = true
        ..probes['momo'] = (
          0,
          _evidence(200, 9090, 2000).replaceAll('fd 2000', 'fd 9999'),
        );
      final client = await fixture.connect();
      final state = (await client.pluginStates(fixture.services)).single;
      expect(state.running, isTrue);
      expect(state.manageable, isTrue);
      expect(state.hasController, isFalse);
      await expectLater(
        client.pluginControllerSecret(state, () => true),
        throwsA(isA<UbusException>()),
      );
      expect(fixture.secretReads, 0);
    },
  );

  test('same-port conflicting listener is not a verified controller', () async {
    final fixture = _RouterFixture()
      ..running['nikki'] = true
      ..probes['nikki'] = (
        0,
        _evidence(
          100,
          9090,
          1000,
        ).replaceFirst('done', 'tcp 0100007F:2382 2000\ndone'),
      );
    final client = await fixture.connect();
    expect(
      (await client.pluginStates(fixture.services)).single.hasController,
      isFalse,
    );
  });

  test(
    'running services with incomplete or unowned probe results fail closed',
    () async {
      final fixture = _RouterFixture()
        ..running.addAll({'nikki': true, 'momo': true})
        ..probes.addAll({
          'nikki': (0, 'root 100\ndone'),
          'momo': (1, 'root 200\ncandidate 200'),
        });
      final client = await fixture.connect();
      for (final state in await client.pluginStates(fixture.services)) {
        expect(state.manageable, isFalse);
        expect(state.hasController, isFalse);
      }
    },
  );

  test(
    'a stopped service remains manageable when another daemon owns its port',
    () async {
      final fixture = _RouterFixture()
        ..running['momo'] = false
        ..probes['momo'] = (0, 'tcp 020200C0:2382 1000\nlocal $_router\ndone');
      final client = await fixture.connect();
      final state = (await client.pluginStates(fixture.services)).single;
      expect(state.manageable, isTrue);
      expect(state.running, isFalse);
      expect(state.hasController, isFalse);
    },
  );

  test(
    'configuration replacement invalidates the old controller generation',
    () async {
      final fixture = _RouterFixture()
        ..running['momo'] = true
        ..probes['momo'] = (
          0,
          _evidence(200, 9090, 2000, mark: 'hash-8-${'a' * 64}'),
        );
      final client = await fixture.connect();
      final state = (await client.pluginStates(fixture.services)).single;
      fixture.probes['momo'] = (
        0,
        _evidence(200, 9090, 2000, mark: 'hash-8-${'b' * 64}'),
      );
      await expectLater(
        client.checkPluginController(state, () => true),
        throwsA(isA<UbusException>()),
      );
      await expectLater(
        client.pluginControllerSecret(state, () => true),
        throwsA(isA<UbusException>()),
      );
      expect(fixture.secretReads, 0);
    },
  );

  test('Nikki Concord shares display title, never silently selects two running variants', () async {
    final fixture = _RouterFixture()
      ..running.addAll({'nikki': false, 'nikkic': true})
      ..probes.addAll({
        'nikki': (0, 'done'),
        'nikkic': (0, _evidence(300, 9090, 3000)),
      });
    final client = await fixture.connect();
    final selected = (await client.pluginStates(fixture.services)).single;
    expect(selected.title, 'Nikki');
    expect(selected.core, 'Concord');
    expect(selected.id, 'nikkic');
    expect(selected.hasController, isTrue);
    fixture.running['nikki'] = true;
    fixture.probes['nikki'] = (0, _evidence(100, 9091, 1000));
    final conflicted = (await client.pluginStates(fixture.services)).single;
    expect(conflicted.title, 'Nikki');
    expect(conflicted.conflict, isTrue);
    expect(conflicted.manageable, isFalse);
    expect(conflicted.hasController, isFalse);
  });

  // Run the actual embedded shell probe against a synthetic procfs. Mock just
  // router/kernel interfaces; use real shell, ls, awk, sed and sha256sum. This
  // covers the former canonical-exe and missing-stat bugs before live QA.
  final shell = Platform.isWindows
      ? r'C:\Program Files\Git\bin\bash.exe'
      : '/bin/sh';
  for (final service in ['nikki', 'momo']) {
    test('shell probe verifies $service without stat', () async {
      final source = File('lib/data/plugin_runtime.dart').readAsStringSync();
      final probe = RegExp(r"const _inspect = r'''([\s\S]*?)''';")
          .firstMatch(source)!
          .group(1)!;
      final normalized = probe
          .replaceAll('/proc/', r'$fixture/proc/')
          .replaceAll('/etc/', r'$fixture/etc/')
          .replaceAll('/usr/', r'$fixture/usr/')
          .replaceAll('/var/', r'$fixture/var/')
          .replaceAll('/tmp/', r'$fixture/tmp/');
      final dir = Directory.systemTemp.createTempSync('mywrt-probe-fixture-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final fixture = dir.path.replaceAll('\\', '/');
      void write(String path, String data) {
        final file = File('${dir.path}/$path');
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(data);
      }

      final core = service == 'nikki' ? 'mihomo' : 'sing-box';
      final actual = service == 'nikki'
          ? 'usr/libexec/mihomo'
          : 'usr/bin/sing-box';
      write('etc/init.d/$service', '#!/bin/sh\nexit 0\n');
      write('etc/config/$service', 'config $service\n');
      write('usr/bin/$core', '#!/bin/sh\nexit 0\n');
      write(actual, '#!/bin/sh\nexit 0\n');
      write('proc/1/comm', 'init\n');
      write('proc/1/status', 'PPid:\t0\n');
      write('proc/555/comm', '$core\n');
      write(
        'proc/555/stat',
        '555 ($core) S ${List.filled(18, '0').join(' ')} 12345\n',
      );
      write(
        'proc/555/cmdline',
        '$fixture/usr/bin/$core\u0000-d\u0000$fixture/etc/$service/run\u0000${service == 'momo' ? 'run\u0000' : ''}',
      );
      Directory('${dir.path}/proc/555/fd').createSync(recursive: true);
      write(
        'proc/net/tcp',
        '0: 020200C0:2382 00000000:0000 0A 00:00 00:00 00 0 0 2222\n',
      );
      write(
        'etc/$service/run/${service == 'nikki' ? 'config.yaml' : 'config.json'}',
        service == 'nikki'
            ? 'external-controller: $_router:9090\nsecret: private-test\n'
            : '{"experimental":{"clash_api":{"external_controller":"$_router:9090","secret":"private-test"}}}',
      );
      // Windows's Git Bash launcher truncates a single long -c argument.
      // Execute a fixture script file, not the launcher command-line buffer.
      write(
        'probe.sh',
        r'''
id() { echo 0; }
ubus() { echo '{}'; }
jsonfilter() {
  case "$*" in
    *instances.*.pid*) echo 555;;
    *external_controller*) [ "$parser_ok" != no ] || return 127; echo '192.0.2.2:9090';;
    *) cat >/dev/null; echo '{}';;
  esac
}
ip() { echo 'inet 192.0.2.2/24'; }
stat() { if [ "$core" = sing-box ]; then echo '1-2-3'; else return 127; fi; }
yq() {
  [ "$parser_ok" != no ] || return 127
  case "$*" in
    *external-controller-tls*) printf '192.0.2.2:9090\tfalse\n';;
    *external-controller*) echo '192.0.2.2:9090';;
    *) return 1;;
  esac
}
readlink() {
  case "$*" in
    "$fixture/proc/555/exe"|"-f $fixture/usr/bin/"*|"-f $fixture/usr/libexec/"*) echo "$fixture/$actual";;
    "$fixture/proc/555/fd/9") echo "socket:[${record_fd:-2222}]";;
    *) return 1;;
  esac
}
ls() {
  if [ "$*" = "-l $fixture/proc/555/fd/" ]; then
    [ "$scan_ok" != no ] || return 1
    echo 'lrwx------ 1 root root 64 Jan 1 00:00 9 -> socket:[2222]'
  else
    command ls "$@"
  fi
}
chmod +x "$fixture/etc/init.d/$1" "$fixture/usr/bin/$core" "$fixture/$actual" || exit 99
''' +
            normalized,
      );
      final result = await Process.run(
        shell,
        ['$fixture/probe.sh', service],
        environment: {'fixture': fixture, 'actual': actual, 'core': core},
      );
      expect(result.exitCode, 0, reason: '${result.stderr}\n${result.stdout}');
      final output = result.stdout as String;
      expect(output, contains('candidate 555'));
      expect(output, contains('owner 555 12345 hash-'));
      expect(output, contains('listen $_router:9090'));
      expect(output, contains('fd 2222'));
      expect(output.trim().endsWith('done'), isTrue);
      expect(output, isNot(contains('private-test')));
      final mark=RegExp(r'^owner 555 12345 (hash-[0-9]+-[0-9a-f]{64})$',multiLine:true)
          .firstMatch(output.replaceAll('\r',''))!.group(1)!;
      final script=File('${dir.path}/probe.sh').readAsStringSync();
      final warm=script.replaceFirst('hint_mark=; hint_addr=; hint_pid=; hint_start=; hint_fd=; hint_sock=',
          'hint_mark=$mark; hint_addr=192.0.2.2:9090; hint_pid=555; hint_start=12345; hint_fd=9; hint_sock=2222');
      write('warm.sh',warm);
      Future<String> inspect(Map<String,String> flags) async {
        final r=await Process.run(shell,['$fixture/warm.sh',service],environment:{
          'fixture':fixture,'actual':actual,'core':core,'scan_ok':'no','parser_ok':'no',...flags});
        expect(r.exitCode,0);
        return r.stdout as String;
      }
      // No process, socket, or owner result was cached. Only the expensive
      // parser and fd enumeration can be skipped with the same proof.
      final hit=await inspect({});
      expect(hit,contains('listen $_router:9090')); expect(hit,contains('fd 2222'));
      final replaced=await inspect({'record_fd':'3333'});
      expect(replaced,isNot(contains('fd 2222')));
      final config=File('${dir.path}/etc/$service/run/${service == 'nikki' ? 'config.yaml' : 'config.json'}');
      config.writeAsStringSync(config.readAsStringSync().replaceFirst('private-test','changed-test'));
      final changed=await inspect({});
      expect(changed,isNot(contains('listen $_router:9090')));
      expect(changed,isNot(contains('fd 2222')));
      expect(changed,isNot(contains('changed-test')));
    }, skip: !File(shell).existsSync());
  }
}
