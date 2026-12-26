import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  testWidgets('iOS header protects the title only while scrolled', (
    tester,
  ) async {
    final registered = IOSControl.registered;
    IOSControl.registered = true;
    addTearDown(() => IOSControl.registered = registered);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: ScrollNotificationObserver(
            child: Stack(
              children: [
                SingleChildScrollView(
                  controller: controller,
                  child: const SizedBox(height: 2000),
                ),
                const ui.FloatingHeader(
                  backgroundColor: Color(0xffd0d0ff),
                  overhang: 16,
                  child: SizedBox(width: double.infinity, height: 106),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final scrim = find.descendant(
      of: find.byType(ui.FloatingHeader),
      matching: find.byType(DecoratedBox),
    );
    expect(scrim, findsNothing);
    controller.jumpTo(80);
    await tester.pump();
    expect(scrim, findsOneWidget);
    controller.jumpTo(0);
    await tester.pump();
    expect(scrim, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
