import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/ui/scale_fade_pages.dart';
import 'package:maofan_router/views/apps_view.dart';
import 'package:maofan_router/views/ssh_terminal_page.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  testWidgets('iPhone edge swipe returns from SSH and paged app panels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 874);
    tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    final prefs = PrefsStore.inMemory();
    await prefs.setString('language', 'zh_CN');
    final store = RouterStore(prefs: prefs);
    addTearDown(store.dispose);
    await store.init();
    await store.enterDemoMode();
    await store.refreshApps();
    await tester.pumpWidget(MaofanRouterApp(store: store));
    Future<void> settle() async {
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
    }

    await settle();
    tester
        .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
        .onSelected(2);
    await settle();
    final dockPages = tester.widget<ScaleFadePageView>(
      find.byType(ScaleFadePageView),
    );
    expect(dockPages.children, hasLength(4));
    final ssh = find.text('SSH 命令行');
    final sshCard = tester.widget<ui.OpenContainer<void>>(
      find
          .ancestor(of: ssh, matching: find.byType(ui.OpenContainer<void>))
          .first,
    );
    expect(sshCard.transition, ui.OpenContainerTransition.zoom);
    expect(ui.pageToolbarHeight, 44);
    expect(tester.getTopLeft(ssh).dy, inInclusiveRange(114, 146));
    await tester.tap(ssh);
    await settle();
    expect(find.byType(SshTerminalPage), findsOneWidget);
    Future<void> swipeBack() async {
      await tester.timedDragFrom(
        const Offset(4, 430),
        const Offset(236, -36),
        const Duration(milliseconds: 340),
      );
      await settle();
    }

    await swipeBack();
    expect(find.byType(SshTerminalPage), findsNothing);
    await tester.tap(find.text('OpenClash').first);
    await settle();
    expect(find.byType(OpenClashPage), findsOneWidget);
    final pages = tester
        .widget<PageView>(
          find
              .descendant(
                of: find.byType(OpenClashPage),
                matching: find.byType(PageView),
              )
              .first,
        )
        .controller!;
    expect(pages, isNot(isA<ScaleFadePageController>()));
    await tester.flingFrom(const Offset(305, 410), const Offset(-235, 0), 950);
    await settle();
    expect(pages.page, 1);
    await tester.timedDragFrom(
      const Offset(4, 430),
      const Offset(36, 1),
      const Duration(milliseconds: 400),
    );
    await settle();
    expect(find.byType(OpenClashPage), findsOneWidget);
    expect(pages.page, 1);
    await swipeBack();
    expect(find.byType(OpenClashPage), findsNothing);
    expect(ssh.hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
