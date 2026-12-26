import 'dart:ui';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'catalog.dart';

const appLocales = [
  Locale('zh', 'CN'),
  Locale('zh', 'TW'),
  Locale('ja'),
  Locale('en'),
];

Locale resolveLanguage(String preference, List<Locale> system) {
  for (final locale in appLocales) {
    if (preference == locale.toString()) return locale;
  }
  for (final locale in system) {
    switch (locale.languageCode) {
      case 'zh':
        final traditional =
            locale.scriptCode == 'Hant' ||
            (locale.scriptCode != 'Hans' &&
                const {'HK', 'TW', 'MO'}.contains(locale.countryCode));
        return appLocales[traditional ? 1 : 0];
      case 'ja':
        return appLocales[2];
      case 'en':
        return appLocales[3];
    }
  }
  return appLocales.first;
}

// The app has a single locale, also used by router action messages without a BuildContext.
Locale appLanguage = appLocales.first;
final _placeholder = RegExp(r'\{(\d+)\}');

// Keep iOS corrections separate until the shared translations are updated.
// The imported strings include literal %1 markers and duplicated parentheses.
const _iosFormats = <String, ({String en, String ja})>{
  '共享目录 ({0})': (en: 'Shared Directory ({0})', ja: '共有ディレクトリ ({0})'),
  '指示灯状态 ({0})': (en: 'Indicator Light Status ({0})', ja: 'インジケータライトの状態 ({0})'),
  '活动连接 ({0})': (en: 'Active Connections ({0})', ja: 'アクティブ接続 ({0})'),
  '清空订阅节点 ({0})': (
    en: 'Clear Subscription Nodes ({0})',
    ja: 'サブスクリプションノードをクリア ({0})',
  ),
  '登录失败 ({0}, code={1})': (
    en: 'Login Failed ({0}, code={1})',
    ja: 'ログイン失敗 ({0}, code={1})',
  ),
  '订阅管理 ({0})': (en: 'Subscription Management ({0})', ja: 'サブスクリプション管理 ({0})'),
  '路由器密码 ({0})': (en: 'Router Password ({0})', ja: 'ルーターのパスワード ({0})'),
  '连接成功 ({0}) · {1} · {2}ms': (
    en: 'Connected ({0}) · {1} · {2} ms',
    ja: '接続成功 ({0}) · {1} · {2} ms',
  ),
};

String tr(String source, [List<Object?> values = const []]) {
  final translations = appLanguage == appLocales.first ? null : catalog[source];
  final format =
      translations != null &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS
      ? _iosFormats[source]
      : null;
  final label = translations == null
      ? source
      : switch (appLanguage.languageCode) {
          'ja' => format?.ja ?? translations.ja,
          'en' => format?.en ?? translations.en,
          _ => translations.tw,
        };
  if (values.isEmpty) return label;
  return label.replaceAllMapped(
    _placeholder,
    (m) => values[int.parse(m[1]!)].toString(),
  );
}
