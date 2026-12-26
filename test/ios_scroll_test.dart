import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/ios_scroll.dart';

void main() {
  testWidgets('iOS flings advance on frame ticks and allow taps', (
    tester,
  ) async {
    IOSControl.registered = true;
    final controller = PageListController();
    addTearDown(() {
      controller.dispose();
      IOSControl.registered = false;
    });
    var taps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView.builder(
          controller: controller,
          itemExtent: 80,
          itemCount: 80,
          itemBuilder: (_, index) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: Text('$index'),
          ),
        ),
      ),
    );
    const point = Offset(150, 350);
    await tester.tapAt(point);
    expect(taps, 1);
    await tester.flingFrom(point, const Offset(0, -200), 1200);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      final previous = controller.offset;
      await tester.pump(const Duration(microseconds: 8333));
      expect(controller.offset, greaterThan(previous));
    }
    await tester.tapAt(point);
    final stopped = controller.offset;
    await tester.pumpAndSettle();
    expect(controller.offset, stopped);
    expect(taps, 2);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
