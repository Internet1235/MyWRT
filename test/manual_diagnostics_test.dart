import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/app_logger.dart';
import 'package:maofan_router/data/ubus_client.dart';

void main() {
  final log = AppLogger.instance;
  Future<String> discard(String path, String name) async => name;

  tearDown(() async {
    if (log.active) await log.stop(discard);
    if (log.state.value == CaptureState.retry) await log.retry(discard);
  });

  test('only recorded events survive a failed save and retry, including the first of 600', () async {
    log.event('before');
    await log.start('test');
    for (var i = 0; i < 600; ++i) {
      log.event('sample', {'sample': i});
    }
    late String staged;
    await log.stop((path, name) async {
      staged = path;
      throw const FileSystemException('no space');
    });
    expect(log.state.value, CaptureState.retry);
    expect(log.active, isFalse);
    log.event('after');
    await log.start('another');
    expect(log.state.value, CaptureState.retry);
    await log.retry((path, name) async {
      expect(path, staged);
      expect(name, endsWith('.log'));
      final lines = await File(path).readAsLines();
      final records = lines.map((line) => jsonDecode(line) as Map).toList();
      expect(records.length, 602);
      expect(records.first['event'], 'capture.start');
      expect(records[1]['data']['sample'], 0);
      expect(records[600]['data']['sample'], 599);
      expect(records.last['event'], 'capture.end');
      return 'Download/$name';
    });
    expect(log.state.value, CaptureState.idle);
    expect(await File(staged).exists(), isFalse);
  });

  test(
    'uBus spans record configuration sync without credentials or free text',
    () async {
      final client = UbusClient(
        postOverride: (_, body) async {
          final call = jsonDecode(body)['params'];
          return jsonEncode({
            'result': [
              0,
              if (call[1] == 'session')
                {'ubus_rpc_session': 'sensitive-session'}
              else
                {
                  'values': {
                    'wireless': {'key': 'sensitive-key'},
                  },
                  'stdout': 'sensitive-output',
                },
            ],
          });
        },
      );
      addTearDown(client.dispose);
      await log.start('test');
      await client.login(
        baseUrl: 'http://router',
        username: 'sensitive-user',
        password: 'sensitive-pass',
      );
      await client.call('uci', 'set', {
        'config': 'wireless',
        'values': {'key': 'sensitive-password'},
      });
      String content = '';
      await log.stop((path, name) async {
        content = await File(path).readAsString();
        return name;
      });
      expect(content, isNot(contains('sensitive-')));
      expect(content, contains('"config":"wireless"'));
      expect(content, contains('ubus.response'));
      expect(content, contains('durationUs'));
      expect(content, contains('"span":'));
    },
  );

  test(
    'a request completing after stop cannot finish in another capture',
    () async {
      final gate = Completer<void>();
      await log.start('first');
      final pending = log.trace('old', () => gate.future);
      await log.stop(discard);
      await log.start('second');
      gate.complete();
      await pending;
      String content = '';
      await log.stop((path, name) async {
        content = await File(path).readAsString();
        return name;
      });
      expect(content, isNot(contains('old.end')));
      expect(content, contains('"inFlight":0'));
    },
  );
}
