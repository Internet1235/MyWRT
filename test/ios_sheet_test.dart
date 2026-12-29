import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as ui;
import 'package:prism_ui/ios_control.dart';

void main() {
  testWidgets('native shell lays out the original nested Flutter pages', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 472);
    addTearDown(tester.view.reset);
    final previous = IOSControl.registered;
    IOSControl.registered = true;
    addTearDown(() => IOSControl.registered = previous);
    const channel = MethodChannel('maofan_router/prefs');
    final dismissed = Completer<bool>();
    final methods = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return switch (call.method) {
        'prepareNativeSheet' => true,
        'presentNativeSheet' => dismissed.future,
        'dismissNativeSheet' => () {
          dismissed.complete(true);
          return null;
        }(),
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void>? result;
    await tester.pumpWidget(
      ui.PrismApp(
        builder: (context, child) => ui.ViewScope(
          size: MediaQuery.sizeOf(context),
          isMobile: true,
          child: child!,
        ),
        home: Builder(
          builder: (context) => Center(
            child: GestureDetector(
              onTap: () => result = ui.showSnapSheet<void>(
                context,
                nativePresentation: true,
                builder: (_, _) => ui.NestedPagedSheet(
                  builder: (sheetContext) => SizedBox.expand(
                    child: Column(
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.of(sheetContext).push(
                            ui.PagedSheetRoute<void>(
                              builder: (editorContext) => Center(
                                child: GestureDetector(
                                  onTap: () =>
                                      Navigator.of(editorContext).pop(),
                                  child: const Text('Original editor'),
                                ),
                              ),
                            ),
                          ),
                          child: const Text('Original card'),
                        ),
                        GestureDetector(
                          onTap: () =>
                              ui.SheetProvider.of(sheetContext)!
                                  .nestedNavigatorPop!(),
                          child: const Text('Close card'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('Open native shell'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open native shell'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(methods, contains('presentNativeSheet'));
    expect(find.text('Original card').hitTestable(), findsOneWidget);
    expect(find.byType(ui.SheetDragHandle), findsNothing);
    // UIKit expands by changing the Flutter controller's viewport.
    tester.view.physicalSize = const Size(402, 788);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Original card'));
    await tester.pumpAndSettle();
    expect(find.text('Original editor').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Original editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close card'));
    await tester.pumpAndSettle();
    await result;
    expect(
      methods,
      containsAllInOrder([
        'prepareNativeSheet',
        'presentNativeSheet',
        'dismissNativeSheet',
        'revealNativeSheetSource',
      ]),
    );
    expect(find.text('Open native shell').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone sheet has equal side and bottom gaps at both stops', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    const key = ValueKey('sheet');
    await tester.pumpWidget(
      WidgetsApp(
        navigatorKey: navigator,
        color: const Color(0xffffffff),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .applyDisplayCornerRadii(BorderRadius.circular(62)),
          child: child!,
        ),
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const SizedBox.expand(),
        ),
      ),
    );
    navigator.currentState!.push(
      ui.SnapSheetRoute<void>(
        builder: (_, _) => const ColoredBox(
          key: key,
          color: Color(0xffffffff),
          child: SizedBox.expand(),
        ),
        sheetBarrierColor: const Color(0x33000000),
        barrierLabel: 'Close',
      ),
    );
    await tester.pumpAndSettle();
    final sheet = find.byKey(key);
    void checkInsets() {
      final rect = tester.getRect(sheet);
      expect(rect.left, closeTo(8, 0.01));
      expect(390 - rect.right, closeTo(8, 0.01));
      final corners = ui.SheetCornersScope.maybeOf(tester.element(sheet))!;
      expect(corners.bottomLeft.x * rect.width / 390, closeTo(54, 0.01));
      expect(corners.bottomRight, corners.bottomLeft);
      final target = tester.renderObject(sheet);
      bool hit(double y, [double x = 195]) => tester
          .hitTestOnBinding(Offset(x, y))
          .path
          .any((entry) => entry.target == target);
      expect(hit(835), isTrue);
      expect(hit(837), isFalse);
      expect(hit(832, 12), isFalse);
      expect(hit(832, 378), isFalse);
      expect(hit(832, 65), isTrue);
    }

    checkInsets();
    final top = tester.getTopLeft(sheet).dy;
    await tester.dragFrom(const Offset(195, 650), const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(sheet).dy, lessThan(top - 100));
    checkInsets();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
