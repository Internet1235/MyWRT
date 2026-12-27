import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/metrics.dart';
import 'package:prism_ui/scroll_behavior.dart';
import 'package:prism_ui/shape.dart';

import 'inherited.dart';
import 'ios_control.dart';
import 'sheet_navigator.dart';
import 'package:prism_ui/surface.dart';

class SheetDragHandle extends StatelessWidget {
  const SheetDragHandle({super.key});

  static const height = _topPadding + _thickness;

  static const _topPadding = 6.0;
  static const _thickness = 4.0;
  static const _width = 28.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: _topPadding),
      child: Container(
        alignment: Alignment.center,
        height: _thickness,
        width: _width,
        decoration: ShapeDecoration(
          color: context.colorScheme.onSurfaceVariant,
          shape: AppShape.all(_thickness / 2),
        ),
      ),
    );
  }
}

/// A drag handle, or its space, over [appBar], together exactly
/// [sheetAppBarHeight] tall.
class SheetToolBar extends StatelessWidget {
  const SheetToolBar({super.key, required this.appBar, this.dragHandle = true});

  static const _trailing =
      sheetAppBarHeight - SheetDragHandle.height - sheetToolbarHeight;

  final Widget appBar;
  final bool dragHandle;

  @override
  Widget build(BuildContext context) {
    final bar = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A paged sheet holds its handle still over the pages it moves.
        dragHandle && !isSheetPage(context)
            ? const SheetDragHandle()
            : const SizedBox(height: SheetDragHandle.height),
        appBar,
        const SizedBox(height: _trailing),
      ],
    );
    return dragHandle
        ? GestureDetector(behavior: HitTestBehavior.opaque, child: bar)
        : bar;
  }
}

/// Fades the surface behind [child] toward its foot so content reads through,
/// easing out over [overhang] past the foot so the fade shows no edge.
class FloatingHeader extends StatelessWidget {
  const FloatingHeader({
    super.key,
    required this.backgroundColor,
    this.fadeStart = 0.5,
    this.overhang = 0,
    required this.child,
  });

  static const _alpha = 0.9;
  static const _fadeSteps = 8;

  final Color backgroundColor;
  final double fadeStart;
  final double overhang;
  final Widget child;

  Gradient _scrimOf(double height, [double? underlap]) {
    // Keep native controls below the status icons and title fully covered.
    final fade = underlap == null ? fadeStart : (1 + fadeStart) / 2;
    final start = (height - overhang) * fade / height;
    final stops = <double>[0];
    final alpha = underlap ?? _alpha;
    final colors = <Color>[backgroundColor.withValues(alpha: alpha)];
    for (var i = 0; i <= _fadeSteps; i++) {
      final t = i / _fadeSteps;
      stops.add(start + (1 - start) * t);
      colors.add(
        backgroundColor.withValues(
          alpha: alpha * (1 - Curves.easeInOut.transform(t)),
        ),
      );
    }
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: stops,
      colors: colors,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          bottom: -overhang,
          child: IgnorePointer(
            child: IOSControl.enabled
                ? _HeaderBlur(
                    scrim:
                        overhang > 0 ||
                            SheetProvider.of(context)?.nativePresentation ==
                                true
                        ? _scrimOf
                        : null,
                  )
                : LayoutBuilder(
                    builder: (_, constraints) => DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: _scrimOf(constraints.maxHeight),
                      ),
                    ),
                  ),
          ),
        ),
        child,
      ],
    );
  }
}

class _HeaderBlur extends StatefulWidget {
  const _HeaderBlur({required this.scrim});

  final Gradient Function(double, double)? scrim;

  @override
  State<_HeaderBlur> createState() => _HeaderBlurState();
}

class _HeaderBlurState extends State<_HeaderBlur> {
  static final _program = ui.FragmentProgram.fromAsset(
    'packages/prism_ui/shaders/header_blur.frag',
  );
  ui.FragmentShader? _horizontal;
  ui.FragmentShader? _vertical;
  ScrollNotificationObserverState? _observer;
  final _underlap = ValueNotifier<double>(0);

  // Flutter's shader cannot blur a live UIKit switch behind the status bar.
  // Fade in the existing page scrim only while content scrolls under it.
  void _onScroll(ScrollNotification notice) {
    final metrics = notice.metrics;
    if (metrics.axisDirection != AxisDirection.down ||
        notice is! ScrollUpdateNotification) {
      return;
    }
    _underlap.value = (metrics.extentBefore / pageToolbarHeight).clamp(
      0.0,
      1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = ScrollNotificationObserver.maybeOf(context);
    if (observer == _observer) return;
    _observer?.removeListener(_onScroll);
    _observer = observer?..addListener(_onScroll);
  }

  @override
  void initState() {
    super.initState();
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    _program.then((program) {
      if (!mounted) return;
      setState(() {
        _horizontal = program.fragmentShader();
        _vertical = program.fragmentShader();
      });
    }, onError: (Object error) => debugPrint('Header blur: $error'));
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    _underlap.dispose();
    _horizontal?.dispose();
    _vertical?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.devicePixelRatioOf(context);
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          ui.ImageFilter pass(ui.FragmentShader shader, double x, double y) {
            // The engine supplies the input texture dimensions at indices 0–1.
            shader
              ..setFloat(2, x * scale)
              ..setFloat(3, y * scale)
              ..setFloat(4, constraints.maxHeight * scale);
            return ui.ImageFilter.shader(
              shader,
              filterQuality: FilterQuality.low,
            );
          }

          final filter = _horizontal == null
              ? ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2)
              : ui.ImageFilter.compose(
                  inner: pass(_horizontal!, 3.5, 0),
                  outer: pass(_vertical!, 0, 3.5),
                );
          final scrim = widget.scrim;
          return BackdropFilter(
            filter: filter,
            child: scrim == null
                ? const SizedBox.expand()
                : ValueListenableBuilder<double>(
                    valueListenable: _underlap,
                    child: const SizedBox.expand(),
                    builder: (_, strength, child) => strength == 0
                        ? child!
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: scrim(constraints.maxHeight, strength),
                            ),
                            child: child,
                          ),
                  ),
          );
        },
      ),
    );
  }
}

/// Floats [header] over [body], fading it out so content reads through it
/// as it scrolls past; [footer] sits on its own surface.
class FloatingHeaderBody extends StatelessWidget {
  const FloatingHeaderBody({
    super.key,
    required this.backgroundColor,
    required this.header,
    required this.body,
    this.footer,
  });

  final Color backgroundColor;
  final Widget header;
  final Widget body;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final frame = Stack(
      children: [
        RepaintBoundary(
          child: ScrollConfiguration(
            behavior: const ShowBarScrollBehavior(),
            child: body,
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: RepaintBoundary(
            child: FloatingHeader(
              backgroundColor: backgroundColor,
              child: header,
            ),
          ),
        ),
        if (footer != null)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: RepaintBoundary(
              child: SheetOverhangLift(
                child: RepaintBoundary(
                  child: Surface.transparent(child: footer!),
                ),
              ),
            ),
          ),
      ],
    );
    // Compact sheets bypass the page's scroll observer. Keep the same
    // title protection when QR codes and live switches scroll underneath.
    return SheetProvider.of(context)?.nativePresentation == true
        ? ScrollNotificationObserver(child: frame)
        : frame;
  }
}

/// Holds its child clear of the part of the sheet that hangs below the screen
/// while the sheet is dragged below its shortest detent.
class SheetOverhangLift extends SingleChildRenderObjectWidget {
  const SheetOverhangLift({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSheetOverhangLift(overhang: SheetOverhangScope.of(context));
  }

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSheetOverhangLift).overhang = SheetOverhangScope.of(
      context,
    );
  }
}

class _RenderSheetOverhangLift extends RenderTransform {
  _RenderSheetOverhangLift({required ValueListenable<double>? overhang})
    : _overhang = overhang,
      super(transform: Matrix4.identity(), transformHitTests: true) {
    _overhang?.addListener(_syncTransform);
  }

  ValueListenable<double>? _overhang;

  set overhang(ValueListenable<double>? value) {
    if (_overhang == value) {
      return;
    }
    _overhang?.removeListener(_syncTransform);
    _overhang = value;
    _overhang?.addListener(_syncTransform);
    _syncTransform();
  }

  @override
  void performLayout() {
    super.performLayout();
    _syncTransform();
  }

  @override
  void dispose() {
    _overhang?.removeListener(_syncTransform);
    super.dispose();
  }

  void _syncTransform() {
    transform = Matrix4.translationValues(0, -(_overhang?.value ?? 0), 0);
  }
}
