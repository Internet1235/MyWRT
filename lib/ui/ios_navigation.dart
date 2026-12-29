import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';

/// Bound only while the authenticated shell is mounted. The Prism dock owns
/// rendering and animation, including feedback during its own drag gesture.
class IOSNavigation {
  IOSNavigation(this.onSelect) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'select') _select(call.arguments);
    });
  }

  static const _channel = OptionalMethodChannel('mywrt/navigation');
  static const _ids = ['home', 'devices', 'apps', 'config'];
  final void Function(int) onSelect;
  Locale? _locale;
  bool _disposed = false;

  void _select(Object? id) {
    if (_disposed || id is! String) return;
    final index = _ids.indexOf(id);
    if (index >= 0) onSelect(index);
  }

  Future<void> attach(Locale locale, List<String> labels) async {
    if (_disposed || _locale == locale) return;
    _locale = locale;
    final initial = await _channel.invokeMethod<String>('attach', labels);
    _select(initial);
  }

  void pageChanged() {
    unawaited(_channel.invokeMethod<void>('pageChanged'));
  }

  void dispose() {
    _disposed = true;
    _channel.setMethodCallHandler(null);
    unawaited(_channel.invokeMethod<void>('detach'));
  }
}
