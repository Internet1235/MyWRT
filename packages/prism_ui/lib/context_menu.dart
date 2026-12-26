import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/l10n.dart';

import 'focus.dart';
import 'ios_control.dart';
import 'ios_menu.dart';
import 'context.dart';
import 'popup.dart';
import 'sortable.dart';
import 'surface.dart';

const _touchDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
};

/// A touch long press, the menu key and, on a remote, a held select key keep
/// the menu clear of the row, which a finger or the focus highlight would
/// otherwise leave covered.
class ContextMenuRegion extends StatefulWidget {
  final List<PopupMenuItem>? menuItems;

  /// Builds the items only as the menu opens, for a region rebuilt far more
  /// often than its menu is asked for; no items, no menu.
  final List<PopupMenuItem> Function(BuildContext context)? menuBuilder;

  /// Stable identity for rows whose long-press menu can be presented by UIKit.
  final Object? nativeMenuId;
  final Widget child;

  const ContextMenuRegion({
    super.key,
    this.menuItems,
    this.menuBuilder,
    this.nativeMenuId,
    required this.child,
  }) : assert(menuItems == null || menuBuilder == null);

  @override
  State<ContextMenuRegion> createState() => _ContextMenuRegionState();
}

class _ContextMenuRegionState extends State<ContextMenuRegion> {
  static const _bridge = MethodChannel('maofan_router/prefs');
  static int _nextToken = 0;
  int? _nativeToken;
  Timer? _holdTimer;
  LogicalKeyboardKey? _heldKey;
  AnchoredPopupRoute<void>? _menu;

  bool get _enabled {
    final items = widget.menuItems;
    return (widget.menuBuilder != null ||
            (items != null && items.isNotEmpty)) &&
        !SortableItem.isSorting(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _closeUnlessEnabled();
  }

  @override
  void didUpdateWidget(ContextMenuRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nativeMenuId != oldWidget.nativeMenuId) _closeNativeMenu();
    _closeUnlessEnabled();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _closeMenu();
    super.dispose();
  }

  /// A row withdraws its menu while its item updates, which the open menu
  /// would otherwise still act on.
  void _closeUnlessEnabled() {
    if (_enabled) {
      return;
    }
    _holdTimer?.cancel();
    _heldKey = null;
    _closeMenu();
  }

  void _closeNativeMenu() {
    final token = _nativeToken;
    if (token == null) return;
    _nativeToken = null;
    unawaited(_bridge.invokeMethod<void>('dismissRowMenu', {'token': token}));
  }

  void _closeMenu() {
    _closeNativeMenu();
    final menu = _menu;
    if (menu == null) {
      return;
    }
    _menu = null;
    // This runs while the tree builds or unmounts, when nothing may pop.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (menu.isCurrent) {
        menu.navigator!.pop();
      }
    });
  }

  Future<void> _open(Offset globalPosition, {bool avoid = false}) async {
    if (_nativeToken != null) return;
    final items = widget.menuItems ?? widget.menuBuilder?.call(context);
    final navigator = Navigator.maybeOf(context);
    final navigatorBox = navigator?.context.findRenderObject();
    final box = context.findRenderObject();
    if (items == null ||
        items.isEmpty ||
        navigator == null ||
        navigatorBox is! RenderBox ||
        box is! RenderBox ||
        !box.hasSize) {
      return;
    }
    if (widget.nativeMenuId != null && IOSControl.enabled) {
      final token = _nativeToken = ++_nextToken;
      final menu = IOSMenu();
      try {
        final entries = await menu.encodeItems(items);
        if (!mounted || token != _nativeToken || !box.attached) return;
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
        final result = await _bridge.invokeMethod<int>('showRowMenu', {
          'token': token,
          'x': globalPosition.dx.clamp(rect.left, rect.right),
          'y': rect.top,
          'height': rect.height,
          'dark': context.colorScheme.brightness == Brightness.dark,
          'items': entries,
        });
        if (!mounted || token != _nativeToken) return;
        // Older systems have no public API for opening a button menu on demand.
        if (result != -1) {
          if (result != null) menu.invoke(result);
          return;
        }
      } on MissingPluginException {
        if (!mounted) return;
      } finally {
        if (_nativeToken == token) _nativeToken = null;
      }
      if (!box.attached || !navigatorBox.attached || !navigator.mounted) return;
    }
    final point = navigatorBox.globalToLocal(globalPosition);
    final rowRect = MatrixUtils.transformRect(
      box.getTransformTo(navigatorBox),
      Offset.zero & box.size,
    );
    final menu = _menu = AnchoredPopupRoute<void>(
      barrierLabel: UiLocalizations.of(context).close,
      placement: PopupPlacement.belowPoint,
      elevated: ElevatedSurfaceTheme.isIn(context),
      anchorOf: () => point & Size.zero,
      avoid: avoid ? rowRect : null,
      builder: (_) => PopupMenu(items: items),
    );
    unawaited(
      navigator.push(menu).whenComplete(() {
        if (identical(_menu, menu)) {
          _menu = null;
        }
      }),
    );
  }

  void _openAtRow() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      return;
    }
    _open(box.localToGlobal(box.size.bottomLeft(Offset.zero)), avoid: true);
  }

  // Swallows the rest of the hold, which would otherwise repeat into the menu
  // as presses of its first item.
  void _handleHold() {
    final key = _heldKey;
    _heldKey = null;
    KeyEventResult swallow(KeyEvent event) {
      if (event.logicalKey != key) {
        return KeyEventResult.ignored;
      }
      if (event is KeyUpEvent) {
        FocusManager.instance.removeEarlyKeyEventHandler(swallow);
      }
      return KeyEventResult.handled;
    }

    FocusManager.instance.addEarlyKeyEventHandler(swallow);
    _openAtRow();
  }

  KeyEventResult _handleRemoteSelect(KeyEvent event) {
    final key = event.logicalKey;
    switch (event) {
      case KeyDownEvent():
        _heldKey = key;
        _holdTimer?.cancel();
        _holdTimer = Timer(kLongPressTimeout, _handleHold);
      case KeyRepeatEvent():
        if (key != _heldKey) {
          return KeyEventResult.ignored;
        }
      case KeyUpEvent():
        if (key != _heldKey) {
          return KeyEventResult.ignored;
        }
        _heldKey = null;
        _holdTimer?.cancel();
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused != null) {
          Actions.maybeInvoke(focused, const ActivateIntent());
        }
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _handleKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.contextMenu ||
        (key == LogicalKeyboardKey.f10 &&
            HardwareKeyboard.instance.isShiftPressed)) {
      if (event is KeyDownEvent) {
        _openAtRow();
      }
      return KeyEventResult.handled;
    }
    if (remoteSelectKeys.contains(key) &&
        RemoteFocusAdapter.isEnabledOf(context)) {
      return _handleRemoteSelect(event);
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: enabled ? (_, event) => _handleKey(event) : null,
      child: RawGestureDetector(
        gestures: {
          if (enabled) ...{
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(debugOwner: this),
                  (recognizer) =>
                      recognizer.onSecondaryTapUp = (details) =>
                          _open(details.globalPosition),
                ),
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    debugOwner: this,
                    supportedDevices: _touchDevices,
                  ),
                  (recognizer) => recognizer.onLongPressStart = (details) {
                    Feedback.forLongPress(context);
                    _open(details.globalPosition, avoid: true);
                  },
                ),
          },
        },
        child: widget.child,
      ),
    );
  }
}
