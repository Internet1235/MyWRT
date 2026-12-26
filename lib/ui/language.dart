import 'dart:ui';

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

String tr(String source, [List<Object?> values = const []]) {
  final translations = appLanguage == appLocales.first ? null : catalog[source];
  final label = translations == null
      ? source
      : switch (appLanguage.languageCode) {
          'ja' => translations.ja,
          'en' => translations.en,
          _ => translations.tw,
        };
  if (values.isEmpty) return label;
  return label.replaceAllMapped(
    _placeholder,
    (m) => values[int.parse(m[1]!)].toString(),
  );
}
