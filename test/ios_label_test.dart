import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/ui/language.dart';

void main() {
  testWidgets('iOS localized labels insert each parameter once', (_) async {
    final old = appLanguage;
    addTearDown(() => appLanguage = old);
    for (final language in ['en', 'ja']) {
      appLanguage = Locale(language);
      for (final source in const [
        '共享目录 ({0})',
        '订阅管理 ({0})',
        '路由器密码 ({0})',
        '活动连接 ({0})',
        '清空订阅节点 ({0})',
        '指示灯状态 ({0})',
      ]) {
        final text = tr(source, [12]);
        expect(text, endsWith(' (12)'));
        expect(text, isNot(matches(RegExp(r'%1|Presentation|プレゼンテーション'))));
      }
      expect(tr('登录失败 ({0}, code={1})', ['ERR', 7]), endsWith('(ERR, code=7)'));
      expect(
        tr('连接成功 ({0}) · {1} · {2}ms', ['A', 'B', 24]),
        endsWith('(A) · B · 24 ms'),
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
