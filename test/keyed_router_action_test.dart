import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/ui/dashboard_chrome.dart';

void main() {
  testWidgets(
    'keyed actions deduplicate only the same busy key and clear after errors',
    (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (value) {
              context = value;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final busy = <String>{};
      var changes = 0;

      Future<void> run(String key, Future<ActionResult> Function() task) =>
          runKeyedRouterAction(
            context: context,
            busyKeys: busy,
            key: key,
            task: task,
            onBusyChanged: () => changes++,
          );

      final pending = Completer<ActionResult>();
      final first = run('nikki', () => pending.future);
      expect(busy, {'nikki'});
      await run(
        'nikki',
        () async => throw StateError('duplicate action executed'),
      );
      expect(changes, 1);
      await run('momo', () async => (ok: true, message: 'done'));
      expect(busy, {'nikki'});
      pending.complete((ok: true, message: 'done'));
      await first;
      expect(busy, isEmpty);
      expect(changes, 4);

      await expectLater(
        run('nikki', () async => throw StateError('fixture')),
        throwsStateError,
      );
      expect(busy, isEmpty);
      expect(changes, 6);
    },
  );

  testWidgets('finishing after disposal clears the key without rebuilding', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Builder(
          builder: (value) {
            context = value;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final busy = <String>{};
    var changes = 0;
    final pending = Completer<ActionResult>();
    final first = runKeyedRouterAction(
      context: context,
      busyKeys: busy,
      key: 'openclash',
      task: () => pending.future,
      onBusyChanged: () => changes++,
    );
    expect(changes, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(context.mounted, isFalse);
    pending.complete((ok: true, message: 'done'));
    await first;
    expect(busy, isEmpty);
    expect(changes, 1);
  });
}
