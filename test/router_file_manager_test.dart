import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_file_service.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/views/router_file_manager_page.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

void main() {
  test('file edits preserve UTF-8 BOM, CRLF and concurrent updates', () async {
    final files = {
      '/etc/demo.conf': utf8.encode('\uFEFF首行\r\n末行\r\n'),
      '/etc/raw.bin': Uint8List.fromList([0, 255, 128, 65]),
    };
    final service = DemoRouterFileService({}, files);
    final document = await service.readText('/etc/demo.conf');
    expect(document.text, '首行\n末行\n');
    await service.saveText(document, '更改\n末行\n');
    expect(files['/etc/demo.conf'], utf8.encode('\uFEFF更改\r\n末行\r\n'));
    await expectLater(
      service.saveText(document, '过期内容'),
      throwsA(isA<RouterFileException>()),
    );
    await expectLater(
      service.readText('/etc/raw.bin'),
      throwsA(isA<RouterFileException>()),
    );
  });

  test('file operations preserve exact bytes and reject collisions', () async {
    final scratch = await Directory.systemTemp.createTemp('mywrt-files-test-');
    addTearDown(() => scratch.delete(recursive: true));
    final source = File('${scratch.path}/input.bin');
    final destination = File('${scratch.path}/output.bin');
    final bytes = Uint8List.fromList([0, 255, 13, 10, 32, 127]);
    await source.writeAsBytes(bytes);
    final service = DemoRouterFileService({}, {});
    await service.createDirectory('/tmp/示例');
    final original = RouterFilePath.child('/tmp/示例', 'a b.bin');
    await service.upload(source, original);
    await expectLater(
      service.createFile(original),
      throwsA(isA<RouterFileException>()),
    );
    await service.copy(original, '/tmp/copied.bin');
    await expectLater(
      service.move(await service.inspect(original), '/tmp/copied.bin'),
      throwsA(isA<RouterFileException>()),
    );
    await service.move(await service.inspect(original), '/tmp/示例/renamed.bin');
    await service.download('/tmp/copied.bin', destination);
    expect(await destination.readAsBytes(), bytes);
    final dir = await service.inspect('/tmp/示例');
    await expectLater(service.delete(dir), throwsA(isA<RouterFileException>()));
    final entries = await service.list('/tmp/示例');
    expect(entries.single.name, 'renamed.bin');
    await service.delete(entries.single);
    await service.delete(dir);
    expect((await service.list('/tmp')).map((entry) => entry.name), [
      'copied.bin',
    ]);
  });

  testWidgets('Apps opens the file manager and saves edited router text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = RouterStore(prefs: PrefsStore.inMemory());
    addTearDown(store.dispose);
    await store.init();
    store.languageKey = 'zh_CN';
    await store.enterDemoMode();

    Future<void> settleRoute() async {
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
    }

    await tester.pumpWidget(MaofanRouterApp(store: store));
    await settleRoute();
    await tester.tap(
      find
          .descendant(
            of: find.byType(ui.NavigationDock),
            matching: find.text('应用'),
          )
          .first,
    );
    await settleRoute();
    final terminal = find.text('SSH 命令行');
    final manager = find.text('文件管理');
    expect(
      tester.getCenter(terminal).dy,
      lessThan(tester.getCenter(manager).dy),
    );
    await tester.tap(manager);
    await settleRoute();
    expect(find.byType(RouterFileManagerPage), findsOneWidget);
    await tester.tap(find.text('tmp'));
    await settleRoute();
    expect(find.text('/tmp'), findsOneWidget);
    await tester.tap(find.text('openclash.log'));
    await settleRoute();
    final editor = find.byType(EditableText);
    expect(
      tester.widget<EditableText>(editor).controller.text,
      contains('OpenClash'),
    );
    await tester.enterText(editor, '已验证保存\n');
    await tester.pump();
    await tester.tap(find.byTooltip('保存到路由器'));
    await settleRoute();
    final doc = await store.activeDemoBackend!.fileManager.readText(
      '/tmp/openclash.log',
    );
    expect(doc.text, '已验证保存\n');
    expect(find.byType(EditableText), findsNothing);
      await tester.binding.handlePopRoute();
      await settleRoute();
      expect(find.byType(RouterFileManagerPage), findsNothing);
      expect(terminal, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
