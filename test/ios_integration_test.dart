import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/format_utils.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/ui/language.dart';
import 'package:maofan_router/ui/qr_code.dart';
import 'package:maofan_router/ui/wifi_qr_sheet.dart';
import 'package:maofan_router/views/dashboard_view.dart';
import 'package:prism_ui/text_selection_menu.dart';

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  const bridge = MethodChannel('maofan_router/prefs');

  test(
    'device labels localize known values and preserve custom router labels',
    () {
      final previous = appLanguage;
      addTearDown(() => appLanguage = previous);
      appLanguage = const Locale('en');
      expect(FormatUtils.accountingPeriodLabel('近 7 天'), '7 days');
      expect(
        FormatUtils.accountingPeriodLabel('billing cycle'),
        'billing cycle',
      );
      expect(
        FormatUtils.formatClientAccessShort(
          ClientInfo.fromJson({'access': '有线'}),
        ),
        'Wired',
      );
      expect(
        FormatUtils.formatClientAccessShort(
          ClientInfo.fromJson({'access': 'LAN 2'}),
        ),
        'LAN 2',
      );
      appLanguage = const Locale('zh', 'CN');
      expect(FormatUtils.accountingPeriodLabel('近 7 天'), '近7天');
    },
  );

  testWidgets('use the iOS edit menu only on supported editable fields', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'MyWRT');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    for (final readOnly in [false, true]) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(supportsShowingSystemContextMenu: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: EditableText(
              readOnly: readOnly,
              controller: controller,
              focusNode: focus,
              style: const TextStyle(),
              cursorColor: const Color(0xff000000),
              backgroundCursorColor: const Color(0xffffffff),
            ),
          ),
        ),
      );
      focus.requestFocus();
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 5,
      );
      await tester.pump();
      final state = tester.state<EditableTextState>(find.byType(EditableText));
      expect(
        TextSelectionMenu.editableText(state.context, state),
        readOnly ? isA<TextSelectionMenu>() : isA<SystemContextMenu>(),
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: ios);

  testWidgets(
    'iOS status bar respects sheets and Wi-Fi sharing needs confirmation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final prefs = PrefsStore.inMemory();
      await prefs.setString('language', 'zh_CN');
      final store = RouterStore(prefs: prefs);
      addTearDown(store.dispose);
      await store.init();
      await store.enterDemoMode();
      await store.refreshNetwork();
      await tester.pumpWidget(MaofanRouterApp(store: store));
      await tester.pump(const Duration(seconds: 1));
      final dashboard = find.byType(DashboardView);
      final scroll = tester.widget<DashboardView>(dashboard).controller;
      final messenger = tester.binding.defaultBinaryMessenger;
      final shares = <MethodCall>[];
      messenger.setMockMethodCallHandler(bridge, (call) async {
        shares.add(call);
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));

      Future<void> statusTap() async {
        const channel = SystemChannels.statusBar;
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('handleScrollToTop')),
          null,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      Future<void> settle() async {
        for (var i = 0; i < 10; ++i) {
          await tester.pump(const Duration(milliseconds: 90));
        }
      }

      scroll.jumpTo(120);
      await tester.pump();
      await statusTap();
      expect(scroll.offset, 0);
      scroll.jumpTo(120);
      await tester.pump();
      showWifiQrSheet(tester.element(dashboard), store);
      await settle();
      await statusTap();
      expect(scroll.offset, 120);
      final qr = find.byType(QrCodeView);
      expect(qr.hitTestable(), findsOneWidget);
      await tester.longPress(qr);
      await settle();
      expect(find.text('打开分享面板'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await settle();
      expect(shares, isEmpty);
      await tester.longPress(qr);
      await settle();
      await tester.tap(find.text('打开分享面板'));
      await settle();
      for (var i = 0; i < 20 && shares.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(shares.single.method, 'shareWifiCode');
      final args = shares.single.arguments as Map;
      expect(args.keys, unorderedEquals(['png', 'title', 'anchor', 'dark']));
      expect((args['png'] as Uint8List).take(4), [137, 80, 78, 71]);
      expect((args['anchor'] as List).skip(2), [214, 214]);
      await tester.pumpWidget(const SizedBox.shrink());
      store.stopPolling();
    },
    variant: ios,
  );

  testWidgets('iOS login and dashboard survive rotation and iPad resizing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prefs = PrefsStore.inMemory();
    await prefs.setString('language', 'zh_CN');
    final store = RouterStore(prefs: prefs);
    addTearDown(store.dispose);
    await store.init();
    tester.view.physicalSize = const Size(375, 667);
    await tester.pumpWidget(MaofanRouterApp(store: store));
    Future<void> resize() async {
      for (final size in const [
        Size(375, 667),
        Size(844, 390),
        Size(820, 1180),
        Size(1194, 834),
        Size(507, 834),
      ]) {
        tester.view.physicalSize = size;
        final insets = size.height == 390
            ? const FakeViewPadding(left: 47, right: 47, bottom: 21)
            : const FakeViewPadding(top: 24, bottom: 20);
        tester.view.viewPadding = insets;
        tester.view.padding = insets;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
        expect(tester.takeException(), isNull, reason: size.toString());
        if (store.loggedIn) {
          expect(find.byType(DashboardView), findsOneWidget);
        } else {
          expect(find.text('测试模式').hitTestable(), findsOneWidget);
        }
      }
    }

    await resize();
    await store.enterDemoMode();
    await tester.pump();
    await resize();
    await tester.pumpWidget(const SizedBox.shrink());
    store.stopPolling();
  }, variant: ios);
}
