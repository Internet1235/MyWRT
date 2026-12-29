import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/ui/qr_code.dart';
import 'package:maofan_router/ui/wifi_qr_sheet.dart';
import 'package:maofan_router/views/dashboard_view.dart';
import 'package:prism_ui/ios_control.dart';

void main() {
  testWidgets('cold native QR sheet refreshes after the dashboard builds', (
    tester,
  ) async {
    final registered = IOSControl.registered;
    IOSControl.registered = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 874);
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('maofan_router/prefs');
    final dismissed = Completer<bool>();
    var presented = false;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'prepareNativeSheet') return true;
      if (call.method == 'presentNativeSheet') {
        presented = true;
        return dismissed.future;
      }
      return null;
    });
    addTearDown(() {
      tester.view.reset();
      IOSControl.registered = registered;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      messenger.setMockMethodCallHandler(channel, null);
    });
    final store = RouterStore(prefs: PrefsStore.inMemory());
    addTearDown(store.dispose);
    await store.init();
    await store.enterDemoMode();
    await tester.pumpWidget(MaofanRouterApp(store: store));
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 90));
      }
    }

    await settle();
    store.wifiConfigs = const [];
    final home = find.byType(DashboardView);
    final sheet = showWifiQrSheet(tester.element(home), store);
    await settle();
    expect(presented, isTrue);
    expect(store.wifiConfigs, isNotEmpty);
    expect(find.byType(QrCodeView), findsOneWidget);
    dismissed.complete(true);
    await settle();
    await sheet;
    expect(home, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
