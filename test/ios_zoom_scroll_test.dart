import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  for (final edge in [true, false]) {
    testWidgets(
      'iOS ${edge ? "edge" : "downward"} dismissal follows the scrolling source card',
      (tester) async {
        final registered = IOSControl.registered;
        addTearDown(() => IOSControl.registered = registered);
        IOSControl.registered = true;
        final list = ScrollController();
        addTearDown(list.dispose);
        final key = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          ui.PrismApp(
            navigatorKey: key,
            home: SingleChildScrollView(
              controller: list,
              child: Column(
                children: [
                  const SizedBox(height: 310),
                  SizedBox(
                    width: 320,
                    height: 125,
                    child: ui.OpenContainer<void>(
                      transition: ui.OpenContainerTransition.zoom,
                      closedBuilder: (_, open) => GestureDetector(
                        onTap: open,
                        behavior: HitTestBehavior.opaque,
                        child: const Center(child: Text('card')),
                      ),
                      openBuilder: (_, close) =>
                          const Center(child: Text('detail')),
                    ),
                  ),
                  const SizedBox(height: 1000),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final card = find.text('card');
        final original = tester.getCenter(card);
        await tester.tap(card);
        await tester.pumpAndSettle();
        await tester.timedDragFrom(
          edge ? const Offset(4, 300) : const Offset(370, 120),
          edge ? const Offset(430, 5) : const Offset(4, 320),
          const Duration(milliseconds: 350),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 240));
        expect(key.currentState!.canPop(), isFalse);
        expect(find.text('detail', skipOffstage: false), findsOneWidget);
        final baseline = tester.getCenter(card);
        for (final offset in [105.0, 36.0, 130.0]) {
          list.jumpTo(offset);
          await tester.pump();
          expect(tester.getCenter(card).dy, closeTo(baseline.dy - offset, 2));
        }
        await tester.pumpAndSettle();
        expect(find.text('detail', skipOffstage: false), findsNothing);
        expect(tester.getCenter(card), original - const Offset(0, 130));
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.text('detail'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
