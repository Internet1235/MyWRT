import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/app.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/navigator.dart';
import 'package:prism_ui/sheet_navigator.dart';

void main() {
  testWidgets(
    'the sheet list covers its platform switch only during an editor push and pop',
    (tester) async {
      final previous = IOSControl.registered;
      IOSControl.registered = true;
      addTearDown(() => IOSControl.registered = previous);
      final sheet = GlobalKey<NavigatorState>();
      const frame = ValueKey('switchFrame');
      const live = ValueKey('liveSwitch');
      await tester.pumpWidget(
        PrismApp(
          home: SheetPagesNavigator(
            key: sheet,
            onGenerateInitialRoutes: (_, _) => [
              PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => Center(
                  child: IOSRouteControl(
                    zoomOnly: true,
                    native: (_) =>
                        const SizedBox.square(key: live, dimension: 44),
                    inPage: (_) => const SizedBox.expand(key: frame),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(frame), findsNothing);
      final original = tester.element(find.byKey(live));
      sheet.currentState!.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const Text('editor'),
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: const Duration(milliseconds: 300),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(frame), findsOneWidget);
      await tester.pumpAndSettle();
      sheet.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(frame), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(frame), findsNothing);
      expect(tester.element(find.byKey(live)), same(original));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
  testWidgets(
    'glass is sampled at rest and after scrolling, never on route ticks',
    (tester) async {
      final previous = IOSControl.registered;
      IOSControl.registered = true;
      addTearDown(() => IOSControl.registered = previous);
      final messenger = tester.binding.defaultBinaryMessenger;
      final channels = <MethodChannel>[];
      var samples = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final channel = MethodChannel(
            "mywrt/control/${call.arguments['id']}",
          );
          channels.add(channel);
          messenger.setMockMethodCallHandler(channel, (method) async {
            if (method.method == 'chromeFrame') samples++;
            return null;
          });
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
        for (final channel in channels) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        PrismApp(
          navigatorKey: nav,
          home: ScrollNotificationObserver(
            child: Column(
              children: [
                SizedBox.square(
                  dimension: 44,
                  child: IOSRouteControl(
                    pageChrome: true,
                    native: (_) => const IOSControl('toolbar', {}),
                    inPage: (_) =>
                        const SizedBox.expand(key: ValueKey('preview')),
                  ),
                ),
                Expanded(
                  child: ListView(children: const [SizedBox(height: 1800)]),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(samples, 1);
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(samples, 2);
      nav.currentState!.push<void>(
        CardPageRoute(builder: (_) => const SizedBox.expand()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(find.byKey(const ValueKey('preview')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(samples, 2);
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(samples, 3);
      expect(channels, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'only covered chrome switches surfaces, and returns on the last frame',
    (tester) async {
      final previous = IOSControl.registered;
      IOSControl.registered = true;
      addTearDown(() => IOSControl.registered = previous);
      final nav = GlobalKey<NavigatorState>();
      Widget page(String id) => Center(
        child: IOSRouteControl(
          pageChrome: true,
          native: (_) => ColoredBox(
            key: ValueKey('live $id'),
            color: const Color(0xffeeeeee),
            child: const SizedBox.square(dimension: 44),
          ),
          inPage: (_) => SizedBox.expand(key: ValueKey('still $id')),
        ),
      );
      await tester.pumpWidget(PrismApp(navigatorKey: nav, home: page('home')));
      await tester.pumpAndSettle();
      nav.currentState!.push<void>(
        CardPageRoute(builder: (_) => page('detail')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(const ValueKey('still home')), findsOneWidget);
      expect(find.byKey(const ValueKey('still detail')), findsNothing);
      final detail = tester.element(find.byKey(const ValueKey('live detail')));
      await tester.pumpAndSettle();
      expect(
        tester.element(find.byKey(const ValueKey('live detail'))),
        same(detail),
      );
      nav.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const ValueKey('still home')), findsOneWidget);
      expect(find.byKey(const ValueKey('still detail')), findsNothing);
      expect(
        tester.element(find.byKey(const ValueKey('live detail'))),
        same(detail),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('still home')), findsNothing);
      expect(
        find.byKey(const ValueKey('live home')).hitTestable(),
        findsOneWidget,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'native route controls retain the live view and build a moving fallback only once per transition',
    (tester) async {
      final previous = IOSControl.registered;
      IOSControl.registered = true;
      addTearDown(() => IOSControl.registered = previous);
      final nav = GlobalKey<NavigatorState>();
      var liveBuilds = 0;
      var fallbackBuilds = 0;
      Widget live(BuildContext context) {
        liveBuilds++;
        return const SizedBox(width: 40, height: 40);
      }

      Widget fallback(BuildContext context) {
        fallbackBuilds++;
        return const ColoredBox(color: Color(0xff00ff00));
      }

      await tester.pumpWidget(
        WidgetsApp(
          navigatorKey: nav,
          color: const Color(0xff000000),
          home: const SizedBox.shrink(),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      );
      nav.currentState!.push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          pageBuilder: (_, _, _) => Center(
            child: IOSRouteControl(native: live, inPage: fallback),
          ),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 33; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(find.byType(IOSControlVisibility), findsOneWidget);
      expect(
        tester
            .widget<IOSControlVisibility>(find.byType(IOSControlVisibility))
            .visible,
        isTrue,
      );
      final openFallback = fallbackBuilds;
      final openLive = liveBuilds;
      nav.currentState!.pop();
      await tester.pump();
      for (var i = 0; i < 33; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      // The moving layers should build only when first inserted, not for
      // the 32 animation updates. Route status/ancestor rebuilds can add one.
      debugPrint(
        'IOS_ROUTE_GATE openFallback=$openFallback openLive=$openLive totalFallback=$fallbackBuilds totalLive=$liveBuilds',
      );
      expect(openFallback, lessThanOrEqualTo(3));
      expect(fallbackBuilds, lessThanOrEqualTo(6));
      expect(openLive, lessThanOrEqualTo(3));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
  testWidgets(
    'zoom-source UISwitch never requests a still during an ordinary route motion',
    (tester) async {
      final previous = IOSControl.registered;
      IOSControl.registered = true;
      addTearDown(() => IOSControl.registered = previous);
      final nav = GlobalKey<NavigatorState>();
      var stills = 0;
      await tester.pumpWidget(
        WidgetsApp(
          navigatorKey: nav,
          color: const Color(0xff000000),
          home: const SizedBox.shrink(),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      );
      nav.currentState!.push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (_, _, _) => Center(
            child: IOSRouteControl(
              zoomOnly: true,
              native: (_) => const SizedBox(width: 40, height: 40),
              inPage: (_) {
                stills++;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      for (var i = 0; i < 31; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      nav.currentState!.pop();
      await tester.pumpAndSettle();
      expect(stills, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
