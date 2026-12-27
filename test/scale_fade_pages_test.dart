import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/ui/scale_fade_pages.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  void expectCenteredFade(WidgetTester tester, Finder finder) {
    final box = tester.renderObject<RenderBox>(finder);
    final center = box.localToGlobal(box.size.center(Offset.zero));
    expect(center.dx, closeTo(400, 0.1));
    expect(center.dy, closeTo(300, 0.1));
    final width =
        box.localToGlobal(Offset(box.size.width, 0)).dx -
        box.localToGlobal(Offset.zero).dx;
    expect(width, inExclusiveRange(750, 800));
    final opacities = tester.widgetList<Opacity>(
      find.ancestor(of: finder, matching: find.byType(Opacity)),
    );
    expect(opacities.any((o) => o.opacity > 0 && o.opacity < 1), isTrue);
  }

  testWidgets('fast dock taps skip intermediate tabs, swipes stay centered', (
    tester,
  ) async {
    final controller = ScaleFadePageController(vsync: tester);
    addTearDown(controller.dispose);
    final swipes = <int>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ScaleFadePageView(
          controller: controller,
          onPageChanged: swipes.add,
          children: [
            for (var i = 0; i < 4; i++) SizedBox.expand(key: ValueKey(i)),
          ],
        ),
      ),
    );
    final first = controller.switchTo(2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 42));
    expectCenteredFade(tester, find.byKey(const ValueKey(0)));
    final last = controller.switchTo(3);
    await tester.pumpAndSettle();
    expect(await first, isFalse);
    expect(await last, isTrue);
    expect(controller.page, 3);
    expect(swipes, isEmpty);

    final drag = await tester.startGesture(const Offset(80, 300));
    await drag.moveBy(const Offset(50, 0));
    await tester.pump();
    await drag.moveBy(const Offset(300, 0));
    await tester.pump();
    expectCenteredFade(tester, find.byKey(const ValueKey(2)));
    expectCenteredFade(tester, find.byKey(const ValueKey(3)));
    await drag.moveBy(const Offset(210, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    expect(swipes, [2]);
  });

  testWidgets('detail routes slide on push and pop without scaling', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    const detail = ValueKey('detail');
    await tester.pumpWidget(
      ui.PrismApp(navigatorKey: nav, home: const SizedBox.expand()),
    );
    await tester.pumpAndSettle();
    nav.currentState!.push<void>(
      ui.CardPageRoute(builder: (_) => const SizedBox.expand(key: detail)),
    );
    Future<void> expectSlide() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      final page = find.byKey(detail);
      final left = tester.getTopLeft(page);
      expect(left.dx, inExclusiveRange(0, 800));
      expect(left.dy, 0);
      expect(tester.getTopRight(page).dx - left.dx, closeTo(800, 0.1));
      await tester.pumpAndSettle();
    }

    await expectSlide();
    expect(tester.getTopLeft(find.byKey(detail)), Offset.zero);
    nav.currentState!.pop();
    await expectSlide();
    expect(find.byKey(detail), findsNothing);
  });
}
