import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  for (final push in [true, false]) {
    testWidgets(
      'cancelled iOS zoom accepts immediate ${push ? "push" : "pop"} during spring',
      (tester) async {
        final registered = IOSControl.registered;
        addTearDown(() => IOSControl.registered = registered);
        IOSControl.registered = true;
        final key = GlobalKey<NavigatorState>();
        const page = ValueKey('zoom');
        await tester.pumpWidget(
          ui.PrismApp(
            navigatorKey: key,
            home: Center(
              child: ui.OpenContainer<void>(
                transition: ui.OpenContainerTransition.zoom,
                closedBuilder: (_, open) =>
                    GestureDetector(onTap: open, child: const Text('open')),
                openBuilder: (context, close) => GestureDetector(
                  key: page,
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (push) {
                      Navigator.of(context).push(
                        ui.CardPageRoute<void>(
                          builder: (_) => const Center(child: Text('detail')),
                        ),
                      );
                    } else {
                      close();
                    }
                  },
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final nav = key.currentState!;
        final zoom = find.byKey(page);
        final rect = tester.getRect(zoom);
        final drag = await tester.startGesture(rect.center);
        await drag.moveBy(const Offset(0, 48));
        await tester.pump(const Duration(milliseconds: 100));
        await drag.moveBy(const Offset(0, 8));
        await tester.pump(const Duration(milliseconds: 100));
        expect(nav.userGestureInProgress, isTrue);
        await drag.up();
        await tester.pump();
        expect(nav.userGestureInProgress, isFalse);
        expect(tester.binding.hasScheduledFrame, isTrue);
        await tester.tap(zoom);
        await tester.pumpAndSettle();
        if (push) {
          expect(find.text('detail'), findsOneWidget);
          nav.pop();
          await tester.pumpAndSettle();
          expect(tester.getRect(zoom), rect);
          nav.pop();
          await tester.pumpAndSettle();
        }
        expect(nav.canPop(), isFalse);
        expect(find.text('open'), findsOneWidget);
        expect(nav.userGestureInProgress, isFalse);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
