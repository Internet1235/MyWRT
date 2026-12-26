import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/ui/ios_navigation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('mywrt/navigation');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const labels = ['主页', '终端', '应用', '配置'];
  const locale = Locale('zh', 'CN');

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('cold start, live tab switching and locale changes', () async {
    final events = <String>[];
    final selected = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      events.add(call.method);
      if (call.method == 'attach' && events.length == 1) {
        expect(call.arguments, labels);
        return 'devices';
      }
      return null;
    });
    final nav = IOSNavigation(selected.add);
    await nav.attach(locale, labels);
    await nav.attach(locale, labels);
    for (final id in ['apps', 'unknown', 'config', 'home']) {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('select', id)),
        null,
      );
    }
    expect(selected, [1, 2, 3, 0]);
    await nav.attach(const Locale('en'), ['Home', 'Devices', 'Apps', 'Config']);
    nav.pageChanged();
    nav.dispose();
    expect(events, ['attach', 'attach', 'pageChanged', 'detach']);
  });

  test('ignore late native reply after logout', () async {
    final reply = Completer<String>();
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'attach' ? await reply.future : null,
    );
    final nav = IOSNavigation((_) => fail('Selected a tab after logout'));
    final result = nav.attach(locale, labels);
    nav.dispose();
    reply.complete('devices');
    await result;
  });
}
