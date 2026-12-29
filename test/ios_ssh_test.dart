import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/views/dashboard_view.dart';
import 'package:maofan_router/views/ssh_terminal_page.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  testWidgets(
    'SSH fits the iPhone viewport and follows output above keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);
      final store = RouterStore(prefs: PrefsStore.inMemory());
      addTearDown(store.dispose);
      await store.init();
      await store.enterDemoMode();
      await tester.pumpWidget(MaofanRouterApp(store: store));
      await tester.pump(const Duration(seconds: 1));
      Navigator.of(tester.element(find.byType(DashboardView))).push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => SshTerminalPage(store: store),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final rows = find.descendant(
        of: find.byType(SshTerminalPage),
        matching: find.byType(ListView),
      );
      final controller = tester.widget<ListView>(rows).controller!;
      expect(ui.Theme.brightnessOf(tester.element(rows)), Brightness.dark);
      expect(controller.position.maxScrollExtent, 0);
      final paintedRows = find.descendant(
        of: rows,
        matching: find.byType(CustomPaint),
      );
      void expectCursor() {
        expect(
          tester.renderObjectList(paintedRows),
          contains(paints..rect(color: const Color(0xCC61AFEF))),
        );
      }

      expectCursor();
      expect(
        tester.getTopLeft(rows).dy,
        greaterThanOrEqualTo(59 + ui.pageToolbarHeight),
      );
      await tester.tap(rows);
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      tester.view.padding = const FakeViewPadding(top: 59);
      await tester.pump();
      await tester.pump();
      expect(tester.getBottomLeft(find.text('ESC')).dy, lessThan(504));
      for (var i = 0; i < 4; i++) {
        tester.testTextInput.enterText('     help\r');
        await tester.pump();
        await tester.pump();
      }
      expect(controller.position.maxScrollExtent, greaterThan(0));
      expect(controller.offset, controller.position.maxScrollExtent);
      expectCursor();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      await tester.pump();
      expect(controller.offset, controller.position.maxScrollExtent);
      expectCursor();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
}
