import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'ios_control.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/lens_content.dart';
import 'package:prism_ui/liquid_glass.dart';
import 'package:prism_ui/shape.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/theme_data.dart';

/// On iOS the system UISwitch alone owns the visual appearance and tracking.
/// The original Prism drawing remains on platforms without that control.
class Switch extends StatelessWidget {
  const Switch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    this.zoomSource = false,
  });

  final bool value;
  final FutureOr<void> Function(bool)? onChanged;
  final String? semanticLabel;

  /// A source card reparented into a zoom animation must use the real UIKit
  /// control's still frame while that separately composited view cannot move.
  /// All ordinary rows and native sheet switches remain live UIKit throughout.
  final bool zoomSource;

  static const trackWidth = 52.0;
  static const trackHeight = 32.0;

  /// M3's layout: 4 dp either side of the track, as tall as a tap target.
  static const edgeInset = 4.0;

  @override
  Widget build(BuildContext context) => IOSControl.enabled
      ? _UIKitSwitch(
          value: value,
          onChanged: onChanged,
          semanticLabel: semanticLabel,
          zoomSource: zoomSource,
        )
      : _PrismSwitch(
          value: value,
          onChanged: onChanged,
          semanticLabel: semanticLabel,
        );
}

/// No custom switch drawing or Flutter animation controller is used on iOS.
/// The predicted value stays until the owner finishes applying it, rather than
/// sending the old router value back over an in-progress UIKit transition.
class _UIKitSwitch extends StatefulWidget {
  const _UIKitSwitch({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    required this.zoomSource,
  });

  final bool value;
  final FutureOr<void> Function(bool)? onChanged;
  final String? semanticLabel;
  final bool zoomSource;

  @override
  State<_UIKitSwitch> createState() => _UIKitSwitchState();
}

class _UIKitSwitchState extends State<_UIKitSwitch> {
  bool? _requested;
  bool _finished = false;
  int _request = 0;
  ui.Image? _restFrame;
  int _imageRequest = 0;

  Future<void> _rememberRestFrame(Uint8List data) async {
    final request = ++_imageRequest;
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(data);
      final image = (await codec.getNextFrame()).image;
      if (!mounted || request != _imageRequest) {
        image.dispose();
        return;
      }
      final old = _restFrame;
      setState(() => _restFrame = image);
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    } catch (_) {
      // Keep the last real UIKit frame if a compositor capture disappears.
      // Never manufacture a replacement switch appearance.
    } finally {
      codec?.dispose();
    }
  }

  @override
  void dispose() {
    _restFrame?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_UIKitSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_requested != null &&
        (widget.value == _requested ||
            (_finished && widget.onChanged != null))) {
      _requested = null;
    }
  }

  Future<void> _change(bool value) async {
    final action = widget.onChanged;
    if (action == null || value == (_requested ?? widget.value)) return;
    final request = ++_request;
    setState(() {
      _requested = value;
      _finished = false;
    });
    var waitedForOperation = false;
    try {
      // A router operation can return a Future even from ValueChanged<bool>.
      // Preserve the native switch's accepted gesture until that operation has
      // completed and its resulting model has had a chance to rebuild.
      final result = action(value);
      waitedForOperation = result is Future;
      await result;
    } finally {
      if (mounted && request == _request) {
        WidgetsBinding.instance.ensureVisualUpdate();
        await WidgetsBinding.instance.endOfFrame;
        if (mounted && request == _request) {
          setState(() {
            _finished = true;
            if (waitedForOperation || widget.onChanged != null) {
              _requested = null;
            }
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = switch (Theme.of(context).tapTargetSize) {
      TapTargetSize.padded => kMinInteractiveDimension,
      TapTargetSize.shrinkWrap => kMinInteractiveDimension - 8,
    };
    Widget native(BuildContext context) => IOSControl(
      'switch',
      {
        'label': widget.semanticLabel,
        'value': _requested ?? widget.value,
        'enabled': widget.onChanged != null,
        'tint': context.colorScheme.primary.toARGB32(),
        if (widget.zoomSource) 'captureRest': true,
      },
      horizontal: true,
      onEvent: (event, value) {
        if (event == 'change' && value is bool) unawaited(_change(value));
        if (event == 'restImage' && value is Uint8List) {
          unawaited(_rememberRestFrame(value));
        }
      },
    );
    return SizedBox(
      width: Switch.trackWidth + Switch.edgeInset * 2,
      height: height,
      // Extra compositor room for UIKit's own system lens, without scaling the
      // switch or changing its row's original layout slot.
      child: OverflowBox(
        minWidth: 80,
        maxWidth: 80,
        minHeight: height,
        maxHeight: height,
        child: widget.zoomSource
            ? IOSRouteControl(
                zoomOnly: true,
                native: native,
                // This is the actual UIKit renderer's pixels, not a second
                // drawing of the switch. It is never interactive or animated.
                inPage: (_) => RawImage(
                  image: _restFrame,
                  width: 80,
                  height: height,
                  fit: BoxFit.contain,
                ),
              )
            : native(context),
      ),
    );
  }
}

class _PrismSwitch extends StatefulWidget {
  const _PrismSwitch({
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final FutureOr<void> Function(bool)? onChanged;
  final String? semanticLabel;

  @override
  State<_PrismSwitch> createState() => _SwitchState();
}

class _SwitchState extends State<_PrismSwitch> with TickerProviderStateMixin {
  static const _inset = Switch.edgeInset;
  static const _thumb = 24.0;
  static const _midThumb = Size(34, 22);
  static const _heldThumb = 40.0;
  static const _heldStretch = Offset(10, -2);
  static const _toggleDuration = Duration(milliseconds: 300);
  static const _pressDuration = Duration(milliseconds: 150);
  static const _tapLift = Duration(milliseconds: 200);

  late final _toggle = AnimationController(
    vsync: this,
    duration: _toggleDuration,
    value: widget.value ? 1 : 0,
  );
  late final _position = CurvedAnimation(
    parent: _toggle,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeOutBack.flipped,
  );
  late final _pressController = AnimationController(
    vsync: this,
    duration: _pressDuration,
  );
  late final _press = CurvedAnimation(
    parent: _pressController,
    curve: Curves.easeOutCubic,
  );
  late final _motion = Listenable.merge([_position, _press]);

  Timer? _tapLiftTimer;
  var _dragging = false;
  var _focused = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _toggle.duration = context.motionDuration(_toggleDuration);
    _pressController.duration = context.motionDuration(_pressDuration);
  }

  @override
  void didUpdateWidget(_PrismSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      if (_toggle.isDismissed || _toggle.isCompleted) {
        _position
          ..curve = Curves.easeOutBack
          ..reverseCurve = Curves.easeOutBack.flipped;
      }
      // A drag hands over its flip with the thumb already past halfway.
      final across = (_toggle.value - (widget.value ? 1 : 0)).abs() > 0.5;
      if (across && widget.onChanged != null) {
        _liftAcross();
      }
      _settle();
    }
  }

  @override
  void dispose() {
    _tapLiftTimer?.cancel();
    _position.dispose();
    _press.dispose();
    _toggle.dispose();
    _pressController.dispose();
    super.dispose();
  }

  void _settle() => widget.value ? _toggle.forward() : _toggle.reverse();

  void _flip() {
    final change = widget.onChanged;
    if (change == null) return;
    change(!widget.value);
  }

  void _handlePress() {
    _tapLiftTimer?.cancel();
    _pressController.forward();
  }

  void _liftAcross() {
    _handlePress();
    _tapLiftTimer = Timer(
      context.motionDuration(_tapLift),
      _pressController.reverse,
    );
  }

  void _handleDragStart() {
    _handlePress();
    _dragging = true;
    _position
      ..curve = Curves.linear
      ..reverseCurve = Curves.linear;
  }

  void _handleDrag(double dx) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _toggle.value +=
        (rtl ? -dx : dx) / (Switch.trackWidth - Switch.trackHeight);
  }

  void _handleRelease() {
    if (!_dragging) {
      _flip();
      _liftAcross();
      return;
    }
    _pressController.reverse();
    _dragging = false;
    if (_toggle.value >= 0.5 == widget.value) {
      _settle();
      return;
    }
    _flip();
    // The flipped value arrives with the next build, if the owner takes it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _settle();
      }
    });
  }

  void _handleCancel() {
    _pressController.reverse();
    if (_dragging) {
      _dragging = false;
      _settle();
    }
  }

  Rect _thumbIn(Rect track, bool rtl) {
    final on = _toggle.value;
    final stretch = math.sin(math.pi * on.clamp(0.0, 1.0));
    final size = Size.lerp(
      Size.lerp(const Size.square(_thumb), _midThumb, stretch),
      const Size.square(_heldThumb) + _heldStretch * stretch,
      _press.value,
    )!;
    final along =
        track.height / 2 + (track.width - track.height) * _position.value;
    return Rect.fromCenter(
      center: Offset(
        rtl ? track.right - along : track.left + along,
        track.center.dy,
      ),
      width: size.width,
      height: size.height,
    );
  }

  Widget _buildParts(BuildContext context, Size size) {
    final colorScheme = context.colorScheme;
    final enabled = widget.onChanged != null;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final on = _toggle.value.clamp(0.0, 1.0);
    final lift = _press.value;
    final track = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: Switch.trackWidth,
      height: Switch.trackHeight,
    );
    final trackColor = enabled
        ? Color.lerp(
            colorScheme.surfaceContainerHighest,
            colorScheme.primary,
            on,
          )
        : Color.lerp(
            colorScheme.surfaceContainerHighest.withValues(alpha: 0.12),
            colorScheme.onSurface.withValues(alpha: 0.12),
            on,
          );
    final thumbColor = enabled
        ? Color.lerp(colorScheme.outline, colorScheme.onPrimary, on)!
        : Color.lerp(
            colorScheme.onSurface.withValues(alpha: 0.38),
            colorScheme.surface,
            on,
          )!;
    BoxShadow shadow(double strength) => BoxShadow(
      color: colorScheme.shadow.withValues(alpha: 0.2 * strength),
      offset: const Offset(0, 2),
      blurRadius: 6,
    );
    final thumb = LiquidGlassScope.of(context)
        ? LensGlass(lift: lift, fill: thumbColor, shadow: shadow(1))
        : DecoratedBox(
            decoration: ShapeDecoration(
              color: Color.lerp(thumbColor, Colors.white, lift),
              shape: AppShape.full,
              shadows: [if (lift > 0) shadow(lift)],
            ),
          );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: track,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: trackColor,
              shape: AppShape.full,
            ),
          ),
        ),
        Positioned.fromRect(rect: _thumbIn(track, rtl), child: thumb),
        if (_focused)
          Positioned.fromRect(
            rect: track,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: AppShape.full.copyWith(
                  side: focusRingSide(colorScheme, standsOff: true),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final size = Size(Switch.trackWidth + _inset * 2, switch (Theme.of(
      context,
    ).tapTargetSize) {
      TapTargetSize.padded => kMinInteractiveDimension,
      TapTargetSize.shrinkWrap => kMinInteractiveDimension - 8,
    });
    return Semantics(
      label: widget.semanticLabel,
      toggled: widget.value,
      enabled: enabled,
      onTap: enabled ? _flip : null,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _flip(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: enabled ? (_) => _handleDragStart() : null,
          onHorizontalDragUpdate: enabled
              ? (details) => _handleDrag(details.primaryDelta!)
              : null,
          onHorizontalDragEnd: enabled ? (_) => _handleRelease() : null,
          onHorizontalDragCancel: enabled ? _handleCancel : null,
          child: _buildTapTarget(
            enabled: enabled,
            child: SizedBox.fromSize(
              size: size,
              child: AnimatedBuilder(
                animation: _motion,
                builder: (context, _) => _buildParts(context, size),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTapTarget({required bool enabled, required Widget child}) {
    if (!enabled) {
      return child;
    }
    return GestureDetector(
      excludeFromSemantics: true,
      onTapDown: (_) => _handlePress(),
      onTap: _handleRelease,
      onTapCancel: _handleCancel,
      child: child,
    );
  }
}
