import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

/// Custom 24x24 geometric vector glyphs built on Prism UI's native Glyph engine
/// (zero Material icon font dependency, full Liquid Glass & NavigationDock support).
abstract final class AppIcons {
  // ---- Navigation Dock Tabs (3 clean destinations) ----

  /// FlClash Bento Home glyph (wide top card + 2 lower cards).
  static const dashboard = Glyph([
    GlyphBox(3.5, 3.6, 20.5, 11.0, 2.6),
    GlyphBox(3.5, 13.4, 11.0, 20.4, 2.4),
    GlyphBox(13.0, 13.4, 20.5, 20.4, 2.4),
  ]);

  static const devices = Glyph([
    GlyphBox(2.8, 5.0, 14.5, 16.2, 2.2),
    GlyphPolyline([
      GlyphVertex(5.8, 19.2),
      GlyphVertex(11.5, 19.2),
    ], role: GlyphRole.line),
    GlyphBox(15.4, 8.2, 21.4, 19.2, 1.8),
  ]);

  /// Apps hub glyph (3 superellipse tiles + 1 accent circular module).
  static const apps = Glyph([
    GlyphBox(3.6, 3.6, 10.6, 10.6, 2.4),
    GlyphCircle(17.0, 7.1, 3.5),
    GlyphBox(3.6, 13.4, 10.6, 20.4, 2.4),
    GlyphBox(13.4, 13.4, 20.4, 20.4, 2.4),
  ]);

  // ---- Top Bar Circular Button Glyphs ----

  /// Sleek clockwise circular arrow (Lucide/SF geometry, balanced at 20-24dp).
  static const refresh = Glyph([
    GlyphArc(
      12,
      12,
      6.6,
      math.pi * 0.15,
      math.pi * 1.60,
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(16.67, 4.05),
      GlyphVertex(16.67, 7.33, 0.35),
      GlyphVertex(13.38, 7.33),
    ], role: GlyphRole.line),
  ]);

  /// Crisp 6-tooth geometric settings gear.
  static const settings = Glyph([
    GlyphPath(
      'M12.22 2.8 h-.44 a1.8 1.8 0 0 0-1.8 1.8 v.16 a1.8 1.8 0 0 1-.9 1.56 '
      'l-.39.22 a1.8 1.8 0 0 1-1.8 0 l-.14-.07 a1.8 1.8 0 0 0-2.46.66 '
      'l-.2.34 a1.8 1.8 0 0 0 .66 2.46 l.14.09 a1.8 1.8 0 0 1 .9 1.55 '
      'v.46 a1.8 1.8 0 0 1-.9 1.57 l-.14.08 a1.8 1.8 0 0 0-.66 2.46 '
      'l.2.34 a1.8 1.8 0 0 0 2.46.66 l.14-.07 a1.8 1.8 0 0 1 1.8 0 '
      'l.39.22 a1.8 1.8 0 0 1 .9 1.56 v.16 a1.8 1.8 0 0 0 1.8 1.8 '
      'h.44 a1.8 1.8 0 0 0 1.8-1.8 v-.16 a1.8 1.8 0 0 1 .9-1.56 '
      'l.39-.22 a1.8 1.8 0 0 1 1.8 0 l.14.07 a1.8 1.8 0 0 0 2.46-.66 '
      'l.2-.35 a1.8 1.8 0 0 0-.66-2.46 l-.14-.07 a1.8 1.8 0 0 1-.9-1.57 '
      'v-.45 a1.8 1.8 0 0 1 .9-1.57 l.14-.08 a1.8 1.8 0 0 0 .66-2.46 '
      'l-.2-.34 a1.8 1.8 0 0 0-2.46-.66 l-.14.07 a1.8 1.8 0 0 1-1.8 0 '
      'l-.39-.22 a1.8 1.8 0 0 1-.9-1.56 v-.16 a1.8 1.8 0 0 0-1.8-1.8 z',
      role: GlyphRole.line,
    ),
    GlyphCircle(12, 12, 2.8, role: GlyphRole.line),
  ]);

  // ---- Feature & Action Glyphs ----

  static const connections = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 8.5),
      GlyphVertex(19.5, 8.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(15.2, 4.5),
      GlyphVertex(19.5, 8.5, 0.3),
      GlyphVertex(15.2, 12.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(19.5, 15.5),
      GlyphVertex(4.5, 15.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.8, 11.5),
      GlyphVertex(4.5, 15.5, 0.3),
      GlyphVertex(8.8, 19.5),
    ], role: GlyphRole.line),
  ]);

  static const wifi = Glyph([
    GlyphArc(
      12,
      18.2,
      11.2,
      -math.pi * 0.78,
      math.pi * 0.56,
      role: GlyphRole.line,
    ),
    GlyphArc(
      12,
      18.2,
      7.2,
      -math.pi * 0.77,
      math.pi * 0.54,
      role: GlyphRole.line,
    ),
    GlyphArc(
      12,
      18.2,
      3.6,
      -math.pi * 0.75,
      math.pi * 0.50,
      role: GlyphRole.line,
    ),
    GlyphCircle(12, 18.4, 1.6, solid: true, role: GlyphRole.line),
  ]);

  static const system = Glyph([
    GlyphPolyline([
      GlyphVertex(4, 7),
      GlyphVertex(20, 7),
    ], role: GlyphRole.line),
    GlyphCircle(9, 7, 2.2, solid: true),
    GlyphPolyline([
      GlyphVertex(4, 12),
      GlyphVertex(20, 12),
    ], role: GlyphRole.line),
    GlyphCircle(15.5, 12, 2.2, solid: true),
    GlyphPolyline([
      GlyphVertex(4, 17),
      GlyphVertex(20, 17),
    ], role: GlyphRole.line),
    GlyphCircle(10.5, 17, 2.2, solid: true),
  ]);

  /// OpenClash emblem (shielded proxy bolt).
  static const openclash = Glyph([
    GlyphPath(
      'M12 3.0 L19.4 5.8 V11.4 C19.4 16.0 16.2 19.5 12 21.0 C7.8 19.5 4.6 16.0 4.6 11.4 V5.8 Z',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M13.0 7.2 L8.8 12.6 H12.1 L11.1 16.8 L15.2 11.4 H11.9 Z',
    ),
  ]);

  static const plus = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 5.2),
      GlyphVertex(12, 18.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(5.2, 12),
      GlyphVertex(18.8, 12),
    ], role: GlyphRole.line),
  ]);

  static const filter = Glyph([
    GlyphPath(
      'M4.2 5.6 H19.8 L14.0 12.2 V18.6 L10.0 16.6 V12.2 Z',
      role: GlyphRole.line,
    ),
  ]);

  static const timer = Glyph([
    GlyphCircle(12, 13, 7.2, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 13),
      GlyphVertex(12, 9.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 13),
      GlyphVertex(14.8, 14.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.6, 3.6),
      GlyphVertex(14.4, 3.6),
    ], role: GlyphRole.line),
  ]);

  static const copy = Glyph([
    GlyphBox(8.6, 8.6, 19.6, 19.6, 2.2, role: GlyphRole.line),
    GlyphPath(
      'M6.4 15.4 H5.8 A1.6 1.6 0 0 1 4.2 13.8 V5.8 A1.6 1.6 0 0 1 5.8 4.2 H13.8 A1.6 1.6 0 0 1 15.4 5.8 V6.4',
      role: GlyphRole.line,
    ),
  ]);

  static const reset = Glyph([
    GlyphArc(
      12,
      12,
      6.6,
      -math.pi * 0.85,
      math.pi * 1.55,
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(7.3, 4.4),
      GlyphVertex(7.3, 7.8, 0.35),
      GlyphVertex(10.7, 7.8),
    ], role: GlyphRole.line),
  ]);

  static const power = Glyph([
    GlyphArc(
      12,
      12.6,
      7.2,
      -math.pi * 0.28,
      math.pi * 1.56,
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(12, 4),
      GlyphVertex(12, 12),
    ], role: GlyphRole.line),
  ]);

  static const globe = Glyph([
    GlyphCircle(12, 12, 8.5, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.8, 12),
      GlyphVertex(20.2, 12),
    ], role: GlyphRole.line),
    GlyphPath('M12 3.5 C15.2 6.5 15.2 17.5 12 20.5', role: GlyphRole.line),
    GlyphPath('M12 3.5 C8.8 6.5 8.8 17.5 12 20.5', role: GlyphRole.line),
  ]);

  static const shield = Glyph([
    GlyphPath(
      'M12 3.2 L19.2 6.0 V11.5 C19.2 16.0 16.1 19.3 12 20.8 C7.9 19.3 4.8 16.0 4.8 11.5 V6.0 Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(8.8, 12.1),
      GlyphVertex(11.1, 14.4),
      GlyphVertex(15.5, 9.8),
    ], role: GlyphRole.line),
  ]);

  static const bolt = Glyph([
    GlyphPath('M13.2 3.2 L5.8 13.0 H11.6 L10.6 20.8 L18.2 11.0 H12.4 Z'),
  ]);

  static const cpu = Glyph([
    GlyphBox(6.8, 6.8, 17.2, 17.2, 2.2),
    GlyphBox(9.8, 9.8, 14.2, 14.2, 1.0, role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(9.5, 3.6),
      GlyphVertex(9.5, 6.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(14.5, 3.6),
      GlyphVertex(14.5, 6.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.5, 17.2),
      GlyphVertex(9.5, 20.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(14.5, 17.2),
      GlyphVertex(14.5, 20.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.6, 9.5),
      GlyphVertex(6.8, 9.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.6, 14.5),
      GlyphVertex(6.8, 14.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(17.2, 9.5),
      GlyphVertex(20.4, 9.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(17.2, 14.5),
      GlyphVertex(20.4, 14.5),
    ], role: GlyphRole.line),
  ]);

  static const thermometer = Glyph([
    GlyphPath(
      'M10 5.5 A2 2 0 0 1 14 5.5 V13.2 A4.2 4.2 0 1 1 10 13.2 Z',
      role: GlyphRole.line,
    ),
    GlyphCircle(12, 16.6, 1.8, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 9.5),
      GlyphVertex(12, 15.0),
    ], role: GlyphRole.line),
  ]);

  static const ethernet = Glyph([
    GlyphBox(4, 5, 20, 17, 2.5, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.5, 5.2),
      GlyphVertex(8.5, 9.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 5.2),
      GlyphVertex(12, 9.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(15.5, 5.2),
      GlyphVertex(15.5, 9.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9, 17),
      GlyphVertex(9, 19.8),
      GlyphVertex(15, 19.8),
      GlyphVertex(15, 17),
    ], role: GlyphRole.line),
  ]);

  static const usb = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 4),
      GlyphVertex(12, 19.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.5, 6.8),
      GlyphVertex(12, 4),
      GlyphVertex(14.5, 6.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 15),
      GlyphVertex(7.5, 12.2),
      GlyphVertex(7.5, 9.8),
    ], role: GlyphRole.line),
    GlyphCircle(7.5, 9.2, 1.3, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 13.5),
      GlyphVertex(16.5, 10.8),
      GlyphVertex(16.5, 8.8),
    ], role: GlyphRole.line),
    GlyphCircle(16.5, 8.4, 1.3, solid: true, role: GlyphRole.line),
    GlyphCircle(12, 19.6, 1.8, solid: true, role: GlyphRole.line),
  ]);

  static const pause = Glyph([
    GlyphBox(6.2, 5, 10.2, 19, 1.4),
    GlyphBox(13.8, 5, 17.8, 19, 1.4),
  ]);

  static const play = Glyph([
    GlyphPolyline([
      GlyphVertex(7.2, 5.2, 1.2),
      GlyphVertex(18.8, 12, 1.2),
      GlyphVertex(7.2, 18.8, 1.2),
    ], closed: true),
  ]);

  static const edit = Glyph([
    GlyphPath(
      'M4.5 19.5 L6.2 14.3 L15.6 4.9 A1.8 1.8 0 0 1 18.1 4.9 L19.1 5.9 A1.8 1.8 0 0 1 19.1 8.4 L9.7 17.8 Z',
      role: GlyphRole.line,
    ),
  ]);

  static const trash = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 6.8),
      GlyphVertex(19.5, 6.8),
    ], role: GlyphRole.line),
    GlyphPath(
      'M9 6.8 V4.8 A1.2 1.2 0 0 1 10.2 3.6 H13.8 A1.2 1.2 0 0 1 15 4.8 V6.8',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M6.5 6.8 L7.4 19.2 A1.8 1.8 0 0 0 9.2 20.8 H14.8 A1.8 1.8 0 0 0 16.6 19.2 L17.5 6.8',
      role: GlyphRole.line,
    ),
  ]);

  static const lock = Glyph([
    GlyphBox(5.2, 10.5, 18.8, 20.2, 2.5, role: GlyphRole.line),
    GlyphPath(
      'M8.2 10.5 V7.8 A3.8 3.8 0 0 1 15.8 7.8 V10.5',
      role: GlyphRole.line,
    ),
  ]);

  static const logout = Glyph([
    GlyphPath(
      'M10.5 4.5 H6.5 A2 2 0 0 0 4.5 6.5 V17.5 A2 2 0 0 0 6.5 19.5 H10.5',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(10, 12),
      GlyphVertex(19.5, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(15.8, 8.2),
      GlyphVertex(19.5, 12),
      GlyphVertex(15.8, 15.8),
    ], role: GlyphRole.line),
  ]);

  static const terminal = Glyph([
    GlyphBox(3.5, 4.8, 20.5, 19.2, 2.6, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.2, 9.2),
      GlyphVertex(10.5, 12),
      GlyphVertex(7.2, 14.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12.2, 15.2),
      GlyphVertex(16.6, 15.2),
    ], role: GlyphRole.line),
  ]);

  static const router = Glyph([
    GlyphBox(3.5, 12.2, 20.5, 19.2, 2.4, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.5, 12.2),
      GlyphVertex(6.0, 5.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(16.5, 12.2),
      GlyphVertex(18.0, 5.2),
    ], role: GlyphRole.line),
    GlyphCircle(7.8, 15.7, 1.1, solid: true, role: GlyphRole.line),
    GlyphCircle(11.4, 15.7, 1.1, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(15, 15.7),
      GlyphVertex(17.5, 15.7),
    ], role: GlyphRole.line),
  ]);

  static const palette = Glyph([
    GlyphPath(
      'M12 3.5 A8.5 8.5 0 1 0 12 20.5 A2.2 2.2 0 0 0 14.2 18.3 '
      'A2.0 2.0 0 0 1 16.2 16.3 H17.4 A3.1 3.1 0 0 0 20.5 13.2 '
      'A8.5 8.5 0 0 0 12 3.5 Z',
      role: GlyphRole.line,
    ),
    GlyphCircle(8.4, 10.6, 1.1, solid: true, role: GlyphRole.line),
    GlyphCircle(11.5, 7.8, 1.1, solid: true, role: GlyphRole.line),
    GlyphCircle(15.4, 9.2, 1.1, solid: true, role: GlyphRole.line),
  ]);

  // ---- Device Category Glyphs ----

  static const phone = Glyph([
    GlyphBox(7.2, 3.2, 16.8, 20.8, 2.4, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(10.5, 18.2),
      GlyphVertex(13.5, 18.2),
    ], role: GlyphRole.line),
  ]);

  static const laptop = Glyph([
    GlyphBox(4.8, 5.2, 19.2, 15.6, 1.8, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(2.6, 18.5),
      GlyphVertex(21.4, 18.5),
    ], role: GlyphRole.line),
  ]);

  static const tablet = Glyph([
    GlyphBox(5.2, 3.4, 18.8, 20.6, 2.4, role: GlyphRole.line),
    GlyphCircle(12, 18.0, 0.9, solid: true, role: GlyphRole.line),
  ]);

  static const tv = Glyph([
    GlyphBox(3.2, 4.8, 20.8, 16.2, 2.2, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.5, 19.2),
      GlyphVertex(15.5, 19.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 16.2),
      GlyphVertex(12, 19.2),
    ], role: GlyphRole.line),
  ]);

  static const nas = Glyph([
    GlyphBox(5.0, 4.0, 19.0, 10.6, 2.0, role: GlyphRole.line),
    GlyphBox(5.0, 13.4, 19.0, 20.0, 2.0, role: GlyphRole.line),
    GlyphCircle(8.4, 7.3, 1.0, solid: true, role: GlyphRole.line),
    GlyphCircle(8.4, 16.7, 1.0, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12.2, 7.3),
      GlyphVertex(16.0, 7.3),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12.2, 16.7),
      GlyphVertex(16.0, 16.7),
    ], role: GlyphRole.line),
  ]);

  static const speaker = Glyph([
    GlyphBox(6.2, 3.6, 17.8, 20.4, 2.4, role: GlyphRole.line),
    GlyphCircle(12, 8.2, 1.4, solid: true, role: GlyphRole.line),
    GlyphCircle(12, 14.8, 3.0, role: GlyphRole.line),
  ]);

  static const game = Glyph([
    GlyphBox(3.4, 7.0, 20.6, 17.4, 4.2, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.4, 10.2),
      GlyphVertex(8.4, 14.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(6.4, 12.2),
      GlyphVertex(10.4, 12.2),
    ], role: GlyphRole.line),
    GlyphCircle(15.2, 11.2, 1.0, solid: true, role: GlyphRole.line),
    GlyphCircle(17.2, 13.2, 1.0, solid: true, role: GlyphRole.line),
  ]);

  static const iot = Glyph([
    GlyphCircle(12, 12, 3.2, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 3.6),
      GlyphVertex(12, 6.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 17.6),
      GlyphVertex(12, 20.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.6, 12),
      GlyphVertex(6.4, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(17.6, 12),
      GlyphVertex(20.4, 12),
    ], role: GlyphRole.line),
    GlyphCircle(12, 3.6, 1.2, solid: true, role: GlyphRole.line),
    GlyphCircle(12, 20.4, 1.2, solid: true, role: GlyphRole.line),
    GlyphCircle(3.6, 12, 1.2, solid: true, role: GlyphRole.line),
    GlyphCircle(20.4, 12, 1.2, solid: true, role: GlyphRole.line),
  ]);

  static const desktop = Glyph([
    GlyphBox(2.8, 4.8, 15.6, 14.0, 1.8, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.2, 14.0),
      GlyphVertex(9.2, 17.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(6.4, 17.8),
      GlyphVertex(12.0, 17.8),
    ], role: GlyphRole.line),
    GlyphBox(17.4, 4.2, 21.4, 18.8, 1.4, role: GlyphRole.line),
    GlyphCircle(19.4, 8.2, 0.85, solid: true, role: GlyphRole.line),
  ]);

  static const camera = Glyph([
    GlyphBox(3.0, 6.2, 16.0, 17.8, 2.2, role: GlyphRole.line),
    GlyphPath('M16.0 10.2 L20.8 7.4 V16.6 L16.0 13.8', role: GlyphRole.line),
    GlyphCircle(9.5, 12.0, 2.4, role: GlyphRole.line),
  ]);

  static const printer = Glyph([
    GlyphPath('M6.8 9.2 V4.2 H17.2 V9.2', role: GlyphRole.line),
    GlyphBox(3.2, 9.2, 20.8, 16.8, 2.0, role: GlyphRole.line),
    GlyphBox(6.8, 13.8, 17.2, 19.8, 1.0, role: GlyphRole.line),
    GlyphCircle(17.4, 11.8, 0.85, solid: true, role: GlyphRole.line),
  ]);

  static const ac = Glyph([
    GlyphBox(3.0, 4.4, 21.0, 12.8, 2.0, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(6.2, 9.4),
      GlyphVertex(17.8, 9.4),
    ], role: GlyphRole.line),
    GlyphPath('M8.0 15.6 C8.0 17.0 7.0 18.0 7.0 19.6', role: GlyphRole.line),
    GlyphPath('M12.0 15.6 C12.0 17.0 11.0 18.0 11.0 19.6', role: GlyphRole.line),
    GlyphPath('M16.0 15.6 C16.0 17.0 15.0 18.0 15.0 19.6', role: GlyphRole.line),
  ]);

  static const docker = Glyph([
    GlyphBox(3.6, 5.2, 20.4, 18.8, 2.4, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.6, 9.4),
      GlyphVertex(20.4, 9.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.2, 9.4),
      GlyphVertex(9.2, 18.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(14.8, 9.4),
      GlyphVertex(14.8, 18.8),
    ], role: GlyphRole.line),
    GlyphCircle(6.6, 7.3, 0.85, solid: true, role: GlyphRole.line),
    GlyphCircle(9.4, 7.3, 0.85, solid: true, role: GlyphRole.line),
  ]);

  static Glyph forDeviceCategory(String key) => switch (key) {
    'phone' => phone,
    'laptop' => laptop,
    'desktop' => desktop,
    'tablet' => tablet,
    'tv' => tv,
    'nas' => nas,
    'router' => router,
    'speaker' => speaker,
    'game' => game,
    'camera' => camera,
    'printer' => printer,
    'ac' => ac,
    'docker' => docker,
    'iot' => iot,
    _ => devices,
  };

  /// Distinct, saturated per-category icon accents for the Clients list.
  static Color colorForDeviceCategory(String key, ui.ColorScheme cs) =>
      switch (key) {
        'phone' => const Color(0xFF3B82F6),
        'laptop' => const Color(0xFF8B5CF6),
        'desktop' => const Color(0xFF2563EB),
        'tablet' => const Color(0xFF06B6D4),
        'tv' => const Color(0xFFF97316),
        'nas' => const Color(0xFF10B981),
        'router' => const Color(0xFF6366F1),
        'speaker' => const Color(0xFFEC4899),
        'game' => const Color(0xFFEF4444),
        'camera' => const Color(0xFFF59E0B),
        'printer' => const Color(0xFF64748B),
        'ac' => const Color(0xFF0EA5E9),
        'docker' => const Color(0xFF0284C7),
        'iot' => const Color(0xFF14B8A6),
        _ => cs.primary,
      };

  static const config = system;

  static const ssh = Glyph([
    GlyphBox(3.2, 4.6, 20.8, 19.4, 3.0, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.4, 9.2),
      GlyphVertex(10.6, 12.0, 0.2),
      GlyphVertex(7.4, 14.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12.2, 15.0),
      GlyphVertex(16.6, 15.0),
    ], role: GlyphRole.line),
  ]);

  static const packageBox = Glyph([
    GlyphPath(
      'M12 3.2 L19.6 7.4 V16.6 L12 20.8 L4.4 16.6 V7.4 Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(4.8, 7.6),
      GlyphVertex(12, 11.6),
      GlyphVertex(19.2, 7.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 11.6),
      GlyphVertex(12, 20.5),
    ], role: GlyphRole.line),
  ]);

  static const firewall = Glyph([
    GlyphPath(
      'M12 3.0 L19.2 5.8 V11.4 C19.2 15.8 16.0 19.3 12 20.8 C8.0 19.3 4.8 15.8 4.8 11.4 V5.8 Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(9.4, 11.8),
      GlyphVertex(11.3, 13.7, 0.2),
      GlyphVertex(15.0, 9.6),
    ], role: GlyphRole.line),
  ]);

  static const scheduleClock = Glyph([
    GlyphCircle(12, 12.5, 8.0, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 8.2),
      GlyphVertex(12, 12.6, 0.2),
      GlyphVertex(15.2, 14.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.5, 3.0),
      GlyphVertex(14.5, 3.0),
    ], role: GlyphRole.line),
  ]);

  static const keyShield = Glyph([
    GlyphCircle(8.4, 12.0, 3.6, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12.0, 12.0),
      GlyphVertex(20.2, 12.0),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(17.2, 12.0),
      GlyphVertex(17.2, 15.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(20.0, 12.0),
      GlyphVertex(20.0, 14.6),
    ], role: GlyphRole.line),
  ]);

  static const backupCloud = Glyph([
    GlyphBox(4.4, 13.2, 19.6, 19.6, 2.4, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 4.0),
      GlyphVertex(12, 11.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.8, 8.2),
      GlyphVertex(12, 11.4, 0.25),
      GlyphVertex(15.2, 8.2),
    ], role: GlyphRole.line),
  ]);

  static const realtimeChart = Glyph([
    GlyphPolyline([
      GlyphVertex(3.4, 13.0),
      GlyphVertex(7.4, 13.0),
      GlyphVertex(9.8, 6.2),
      GlyphVertex(13.8, 17.6),
      GlyphVertex(16.4, 10.6),
      GlyphVertex(20.6, 10.6),
    ], role: GlyphRole.line),
  ]);

  static const homeHub = Glyph([
    GlyphPath(
      'M4.2 11.0 L12 4.2 L19.8 11.0 V19.0 A1.4 1.4 0 0 1 18.4 20.4 H5.6 A1.4 1.4 0 0 1 4.2 19.0 Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(9.6, 20.4),
      GlyphVertex(9.6, 13.8),
      GlyphVertex(14.4, 13.8),
      GlyphVertex(14.4, 20.4),
    ], role: GlyphRole.line),
  ]);

  static const List<({String key, String label, Glyph glyph})> routerLogoChoices = [
    (key: 'router', label: '路由器', glyph: router),
    (key: 'wifi', label: '无线网', glyph: wifi),
    (key: 'globe', label: '网关', glyph: globe),
    (key: 'cpu', label: '高性能', glyph: cpu),
    (key: 'shield', label: '安全墙', glyph: firewall),
    (key: 'server', label: '服务器', glyph: nas),
    (key: 'ssh', label: '极客', glyph: ssh),
    (key: 'home', label: '家庭', glyph: homeHub),
    (key: 'flask', label: '测试', glyph: flask),
  ];

  static const List<int> routerColorChoices = [
    0xFF2F6BFF,
    0xFF0EA5E9,
    0xFF10B981,
    0xFF7C5CFF,
    0xFFF43F5E,
    0xFFF59E0B,
    0xFFEC4899,
    0xFF14B8A6,
  ];

  static const chevronDown = Glyph([
    GlyphPolyline([
      GlyphVertex(6.5, 9.5),
      GlyphVertex(12.0, 15.0, 0.2),
      GlyphVertex(17.5, 9.5),
    ], role: GlyphRole.line),
  ]);

  static const chevronRight = Glyph([
    GlyphPolyline([
      GlyphVertex(9.5, 6.5),
      GlyphVertex(15.0, 12.0, 0.2),
      GlyphVertex(9.5, 17.5),
    ], role: GlyphRole.line),
  ]);

  /// Routing rules glyph (branching paths with directional arrows).
  static const rules = Glyph([
    GlyphCircle(6.2, 6.4, 2.0, role: GlyphRole.line),
    GlyphCircle(6.2, 17.6, 2.0, role: GlyphRole.line),
    GlyphCircle(17.8, 12.0, 2.0, role: GlyphRole.line),
    GlyphPath('M8.2 6.4 H12.2 C14.0 6.4 14.0 12.0 15.8 12.0', role: GlyphRole.line),
    GlyphPath('M8.2 17.6 H12.2 C14.0 17.6 14.0 12.0 15.8 12.0', role: GlyphRole.line),
  ]);

  /// Document / logs glyph.
  static const logs = Glyph([
    GlyphBox(4.4, 3.6, 19.6, 20.4, 2.4, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.0, 8.6),
      GlyphVertex(16.0, 8.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.0, 12.2),
      GlyphVertex(16.0, 12.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.0, 15.8),
      GlyphVertex(13.2, 15.8),
    ], role: GlyphRole.line),
  ]);

  /// Target / crosshair glyph (FlClash "Scroll to selected").
  static const locate = Glyph([
    GlyphCircle(12, 12, 5.8, role: GlyphRole.line),
    GlyphCircle(12, 12, 1.8, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 3.4),
      GlyphVertex(12, 6.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 17.8),
      GlyphVertex(12, 20.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.4, 12),
      GlyphVertex(6.2, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(17.8, 12),
      GlyphVertex(20.6, 12),
    ], role: GlyphRole.line),
  ]);

  /// Grid layout glyph (FlClash "Layout").
  static const grid = Glyph([
    GlyphBox(4.0, 4.0, 10.6, 10.6, 2.0, role: GlyphRole.line),
    GlyphBox(13.4, 4.0, 20.0, 10.6, 2.0, role: GlyphRole.line),
    GlyphBox(4.0, 13.4, 10.6, 20.0, 2.0, role: GlyphRole.line),
    GlyphBox(13.4, 13.4, 20.0, 20.0, 2.0, role: GlyphRole.line),
  ]);

  /// List style glyph (FlClash "Style").
  static const listLines = Glyph([
    GlyphCircle(5.4, 7.0, 1.2, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.4, 7.0),
      GlyphVertex(19.6, 7.0),
    ], role: GlyphRole.line),
    GlyphCircle(5.4, 12.0, 1.2, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.4, 12.0),
      GlyphVertex(19.6, 12.0),
    ], role: GlyphRole.line),
    GlyphCircle(5.4, 17.0, 1.2, solid: true, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.4, 17.0),
      GlyphVertex(19.6, 17.0),
    ], role: GlyphRole.line),
  ]);

  /// Subscription / cloud link glyph.
  static const link = Glyph([
    GlyphPath(
      'M10.4 13.6 L13.6 10.4',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M8.6 15.4 L6.8 17.2 A3.6 3.6 0 1 1 11.9 12.1',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M15.4 8.6 L17.2 6.8 A3.6 3.6 0 1 0 12.1 11.9',
      role: GlyphRole.line,
    ),
  ]);

  /// Download / update check glyph.
  static const download = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 4.2),
      GlyphVertex(12, 14.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.2, 11.2),
      GlyphVertex(12, 15.0, 0.25),
      GlyphVertex(15.8, 11.2),
    ], role: GlyphRole.line),
    GlyphPath(
      'M4.5 16.0 V18.2 A1.8 1.8 0 0 0 6.3 20.0 H17.7 A1.8 1.8 0 0 0 19.5 18.2 V16.0',
      role: GlyphRole.line,
    ),
  ]);

  /// Shared network folder (Samba / ksmbd) glyph.
  static const folderShare = Glyph([
    GlyphPath(
      'M3.8 7.0 A1.8 1.8 0 0 1 5.6 5.2 H9.6 L11.4 7.4 H18.4 A1.8 1.8 0 0 1 20.2 9.2 V15.4 A1.8 1.8 0 0 1 18.4 17.2 H5.6 A1.8 1.8 0 0 1 3.8 15.4 Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(12, 17.2),
      GlyphVertex(12, 20.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.2, 20.4),
      GlyphVertex(16.8, 20.4),
    ], role: GlyphRole.line),
    GlyphCircle(12, 20.4, 1.3, solid: true, role: GlyphRole.line),
  ]);

  /// Minimalist drag-to-reorder grip handle.
  static const dragHandle = Glyph([
    GlyphPolyline([
      GlyphVertex(5.5, 9.2),
      GlyphVertex(18.5, 9.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(5.5, 14.8),
      GlyphVertex(18.5, 14.8),
    ], role: GlyphRole.line),
  ]);

  /// Minimalist lab flask glyph for Test / Demo Mode.
  static const flask = Glyph([
    GlyphPolyline([
      GlyphVertex(9.0, 4.0),
      GlyphVertex(15.0, 4.0),
    ], role: GlyphRole.line),
    GlyphPath(
      'M10.2 4.0 V9.2 L5.4 17.4 A2.0 2.0 0 0 0 7.1 20.4 H16.9 A2.0 2.0 0 0 0 18.6 17.4 L13.8 9.2 V4.0',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(7.6, 15.2),
      GlyphVertex(16.4, 15.2),
    ], role: GlyphRole.line),
  ]);

  /// Crisp 24x24 QR code glyph (3 corner finder squares + bottom-right data dots).
  static const qrCode = Glyph([
    GlyphBox(3.4, 3.4, 10.0, 10.0, 1.8, role: GlyphRole.line),
    GlyphBox(5.8, 5.8, 7.6, 7.6, 0.5),
    GlyphBox(14.0, 3.4, 20.6, 10.0, 1.8, role: GlyphRole.line),
    GlyphBox(16.4, 5.8, 18.2, 7.6, 0.5),
    GlyphBox(3.4, 14.0, 10.0, 20.6, 1.8, role: GlyphRole.line),
    GlyphBox(5.8, 16.4, 7.6, 18.2, 0.5),
    GlyphBox(14.0, 14.0, 16.6, 16.6, 0.6),
    GlyphBox(18.0, 14.0, 20.6, 16.6, 0.6),
    GlyphBox(14.0, 18.0, 16.6, 20.6, 0.6),
    GlyphBox(18.0, 18.0, 20.6, 20.6, 0.6),
  ]);

  /// Warning triangle with exclamation mark.
  static const warning = Glyph([
    GlyphPath(
      'M10.4 4.2 L2.9 17.6 A1.8 1.8 0 0 0 4.5 20.3 H19.5 A1.8 1.8 0 0 0 21.1 17.6 L13.6 4.2 A1.8 1.8 0 0 0 10.4 4.2 Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(12.0, 9.2),
      GlyphVertex(12.0, 13.8),
    ], role: GlyphRole.line),
    GlyphCircle(12.0, 16.8, 1.0, solid: true),
  ]);

  /// HomeProxy glyph: minimalist house roof & walls enclosing a forwarding bolt.
  static const homeProxy = Glyph([
    GlyphPath(
      'M3.6 11.2 L12.0 4.2 L20.4 11.2',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M5.8 9.8 V18.2 A1.8 1.8 0 0 0 7.6 20.0 H16.4 A1.8 1.8 0 0 0 18.2 18.2 V9.8',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(12.6, 10.0),
      GlyphVertex(9.8, 13.8, 0.12),
      GlyphVertex(12.2, 13.8, 0.12),
      GlyphVertex(11.4, 17.4),
      GlyphVertex(14.2, 13.6, 0.12),
      GlyphVertex(11.8, 13.6, 0.12),
      GlyphVertex(12.6, 10.0),
    ], role: GlyphRole.line),
  ]);

  /// Minimalist downward arrow (RX / receive).
  static const arrowDown = Glyph([
    GlyphPolyline([
      GlyphVertex(12.0, 5.0),
      GlyphVertex(12.0, 18.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.2, 13.8),
      GlyphVertex(12.0, 18.6, 0.2),
      GlyphVertex(16.8, 13.8),
    ], role: GlyphRole.line),
  ]);

  /// Minimalist upward arrow (TX / transmit).
  static const arrowUp = Glyph([
    GlyphPolyline([
      GlyphVertex(12.0, 19.0),
      GlyphVertex(12.0, 5.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.2, 10.2),
      GlyphVertex(12.0, 5.4, 0.2),
      GlyphVertex(16.8, 10.2),
    ], role: GlyphRole.line),
  ]);

  static Glyph forRouterLogo(String key) {
    for (final item in routerLogoChoices) {
      if (item.key == key) return item.glyph;
    }
    return router;
  }
}

/// Official MyWRT / OpenWrt app logo adapting automatically to light & dark themes.
class MyWrtBrandIcon extends StatelessWidget {
  const MyWrtBrandIcon({
    super.key,
    this.size = 76,
    this.radius = 22,
    this.showShadow = true,
  });

  final double size;
  final double radius;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final style = dark ? 'dark' : 'light';
    final asset = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios/Runner/Assets.xcassets/AppIcon.appiconset/$style.png'
        : 'assets/images/mywrt_icon_$style.png';
    final image = ClipRSuperellipse(
      borderRadius: ui.AppRadius.all(radius),
      child: Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Container(
          width: size,
          height: size,
          color: cs.primaryContainer,
          alignment: Alignment.center,
          child: GlyphIcon(
            AppIcons.router,
            size: size * 0.48,
            color: cs.onPrimaryContainer,
          ),
        ),
      ),
    );
    if (!showShadow || dark) return image;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: ui.AppShape.all(radius),
        shadows: const [
          BoxShadow(
            color: Color(0x16000000),
            offset: Offset(0, 6),
            blurRadius: 18,
            spreadRadius: -3,
          ),
        ],
      ),
      child: image,
    );
  }
}

/// Official OpenClash brand logo widget backed by `assets/images/openclash_logo.png`.
class OpenClashBrandIcon extends StatelessWidget {
  const OpenClashBrandIcon({
    super.key,
    this.size = 28,
    this.radius = 8,
  });

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        'assets/images/openclash_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => SizedBox(
          width: size,
          height: size,
          child: const Center(
            child: GlyphIcon(AppIcons.openclash, size: 22),
          ),
        ),
      ),
    );
  }
}

/// Official PassWall brand logo widget backed by `assets/images/passwall_logo.png`.
class PassWallBrandIcon extends StatelessWidget {
  const PassWallBrandIcon({
    super.key,
    this.size = 28,
    this.radius = 8,
  });

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset(
        'assets/images/passwall_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => SizedBox(
          width: size,
          height: size,
          child: const Center(
            child: GlyphIcon(AppIcons.globe, size: 22),
          ),
        ),
      ),
    );
  }
}

/// Vector brand badge for ImmortalWrt HomeProxy (`sing-box` powered).
/// Upstream `immortalwrt/homeproxy` does not ship an image logo, so we render
/// a crisp superellipse gradient badge with [AppIcons.homeProxy].
class HomeProxyBrandIcon extends StatelessWidget {
  const HomeProxyBrandIcon({
    super.key,
    this.size = 28,
    this.radius = 8,
  });

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0EA5E9), Color(0xFF6366F1)],
        ),
        shape: ui.AppShape.all(radius),
      ),
      alignment: Alignment.center,
      child: GlyphIcon(
        AppIcons.homeProxy,
        size: size * 0.62,
        color: const Color(0xFFFFFFFF),
      ),
    );
  }
}
