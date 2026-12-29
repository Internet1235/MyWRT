import 'package:flutter/widgets.dart';

import 'icons/glyph.dart';
import 'ios_control.dart';
import 'popup.dart';

class IOSMenu {
  // Resolve the original lazy builder when UIKit opens the menu. Keep that
  // snapshot's handlers even when a background refresh rebuilds the source.
  final _commands = <int, VoidCallback>{};
  int _nextCommand = 0;

  void invoke(int id) => _commands[id]?.call();

  Future<List<Map<String, Object?>>> encodeItems(
    List<PopupMenuItem> items,
  ) async {
    final icons = <(Glyph, double)>[];
    void collect(List<PopupMenuItem> entries) {
      for (final item in entries) {
        if (item.glyph case final glyph?) icons.add((glyph, 0));
        collect(item.subItems);
      }
    }

    collect(items);
    final masks = (await IOSGlyphs.masks(icons)).iterator;
    _commands.clear();
    List<Map<String, Object?>> encode(List<PopupMenuItem> entries) {
      return entries.map((item) {
        final id = _nextCommand++;
        if (item.onPressed case final callback?) _commands[id] = callback;
        return <String, Object?>{
          'id': id,
          'title': [item.label, ?item.detail].join(' '),
          'subtitle': item.subtitle,
          'enabled': item.onPressed != null,
          'checked': item.checked,
          'keep': item.keepsOpen,
          'danger': item.danger,
          if (item.section != null) 'section': item.section!.title ?? '',
          if (item.glyph != null && masks.moveNext()) 'icon': masks.current,
          if (item.subItems.isNotEmpty) 'children': encode(item.subItems),
        };
      }).toList();
    }

    return encode(items);
  }
}
