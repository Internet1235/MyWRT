import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/l10n.dart';
import 'package:prism_ui/color.dart';
import 'package:prism_ui/context.dart';
import 'package:prism_ui/inherited.dart';
import 'package:prism_ui/navigator.dart';
import 'package:prism_ui/paged_sheet.dart';
import 'package:prism_ui/shape.dart';
import 'package:prism_ui/surface.dart';
import 'package:prism_ui/theme_data.dart';
import 'package:prism_ui/view_scope.dart';

import 'form_sheet.dart';
import 'ios_control.dart';
import 'sheet_navigator.dart';
import 'side_sheet.dart';
import 'snap_sheet.dart';

@immutable
class SheetProps {
  final Color? backgroundColor;

  final List<double> detents;

  final double? sideMaxWidth;

  const SheetProps({
    this.backgroundColor,
    this.detents = snapSheetDetents,
    this.sideMaxWidth,
  });
}

@immutable
class ExtendProps {
  final bool forceFull;

  const ExtendProps({this.forceFull = false});
}

enum SheetType {
  page,
  bottomSheet,
  sideSheet,
  formSheet;

  bool get isCompact => this == bottomSheet || this == formSheet;
}

/// A sheet shrinks back about its top behind a sheet that rises over it, and
/// shows this much of itself above that one, as iOS 27's do.
const stackedSheetPeek = 10.0;
const stackedSheetScale = 0.9204;

const _sheetCorner = 38.0;

const sheetFloatInset = 8.0;

/// A foot rounder than a square display's corners would show beside it;
/// where the platform reports no corners, a floating foot matches the top.
BorderRadius floatingSheetRadius(
  BorderRadius? display,
  double float, {
  double scale = 1,
}) {
  final corners = display ?? BorderRadius.zero;
  if (defaultTargetPlatform == TargetPlatform.iOS && float > 0) {
    // The clip is drawn before the sheet is scaled. Keep its visible lower
    // corners concentric with the display at the same inset as the edges.
    Radius lower(Radius corner) => Radius.circular(
      math.max(_sheetCorner, corner.x - sheetFloatInset * float) / scale,
    );
    return BorderRadius.only(
      topLeft: Radius.circular(_sheetCorner / scale),
      topRight: Radius.circular(_sheetCorner / scale),
      bottomLeft: lower(corners.bottomLeft),
      bottomRight: lower(corners.bottomRight),
    );
  }
  Radius top(Radius corner) => Radius.circular(
    corner.x > 0 ? math.min(corner.x, _sheetCorner) : AppCorner.xxl,
  );
  Radius foot(Radius corner) => Radius.circular(
    lerpDouble(
      math.min(corner.x, _sheetCorner),
      corner.x > 0 ? _sheetCorner : AppCorner.xxl,
      float,
    )!,
  );
  return BorderRadius.only(
    topLeft: top(corners.topLeft),
    topRight: top(corners.topRight),
    bottomLeft: foot(corners.bottomLeft),
    bottomRight: foot(corners.bottomRight),
  );
}

BorderRadius bottomSheetRadiusOf(BuildContext context) =>
    floatingSheetRadius(MediaQuery.displayCornerRadiiOf(context), 0);

class SheetCornersScope
    extends InheritedNotifier<ValueListenable<BorderRadius>> {
  const SheetCornersScope({
    super.key,
    required ValueListenable<BorderRadius> corners,
    required super.child,
  }) : super(notifier: corners);

  static BorderRadius? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SheetCornersScope>()
      ?.notifier
      ?.value;
}

Future<T?> showSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  SheetProps props = const SheetProps(),
  bool nativePresentation = false,
}) async {
  if (context.isMobileView) {
    if (nativePresentation) {
      final native = await _showNativeSheet<T>(context, builder, props.detents);
      if (native.presented || !context.mounted) return native.result;
    }
    return _showBottomSheet<T>(context, builder: builder, props: props);
  }
  return _showSideSheet<T>(
    context,
    backgroundColor: props.backgroundColor,
    maxWidth: props.sideMaxWidth,
    builder: builder,
  );
}

const _systemSheetChannel = MethodChannel('maofan_router/prefs');
const _nativeSheetViewportChannel = MethodChannel(
  'mywrt/native-sheet-viewport',
);

/// A native sheet clips the same full-window Flutter drawable. Give the sheet
/// widgets the real visible constraints without asking the engine to resize
/// its backing surface on every detent animation frame.
class _NativeSheetViewport extends StatelessWidget {
  const _NativeSheetViewport({
    required this.viewport,
    required this.background,
    required this.child,
  });

  final ValueListenable<({Size size, EdgeInsets safe})?> viewport;
  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return ValueListenableBuilder(
      valueListenable: viewport,
      child: child,
      builder: (context, geometry, child) {
        final size = geometry?.size ?? media.size;
        final safe = geometry?.safe ?? media.viewPadding.copyWith(top: 0);
        final clippedHeight = math.max(0.0, media.size.height - size.height);
        final keyboard = math.max(0.0, media.viewInsets.bottom - clippedHeight);
        final insets = media.viewInsets.copyWith(top: 0, bottom: keyboard);
        final padding = safe.copyWith(
          bottom: math.max(0.0, safe.bottom - keyboard),
        );
        return ColoredBox(
          color: background,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: MediaQuery(
                data: media.copyWith(
                  size: size,
                  viewPadding: safe,
                  padding: padding,
                  viewInsets: insets,
                ),
                child: child!,
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<({bool presented, T? result})> _showNativeSheet<T>(
  BuildContext context,
  WidgetBuilder builder,
  List<double> detents,
) async {
  const unavailable = (presented: false, result: null);
  if (!IOSControl.enabled || SheetProvider.of(context) != null) {
    return unavailable;
  }

  try {
    final prepared = await _systemSheetChannel.invokeMethod<bool>(
      'prepareNativeSheet',
    );
    if (prepared != true) return unavailable;
  } on MissingPluginException {
    return unavailable;
  }
  if (!context.mounted) {
    await _systemSheetChannel.invokeMethod<void>('revealNativeSheetSource');
    return unavailable;
  }

  final navigator = sheetNavigatorOf(context);
  final dark = context.colorScheme.brightness == Brightness.dark;
  final overhang = ValueNotifier(0.0);
  final viewport = ValueNotifier<({Size size, EdgeInsets safe})?>(null);
  _nativeSheetViewportChannel.setMethodCallHandler((call) async {
    if (call.method == 'viewport' && call.arguments is Map) {
      final data = call.arguments as Map;
      double number(String key) => (data[key] as num?)?.toDouble() ?? 0;
      final size = Size(number('width'), number('height'));
      if (!size.isEmpty) {
        viewport.value = (
          size: size,
          safe: EdgeInsets.fromLTRB(
            number('left'),
            0,
            number('right'),
            number('bottom'),
          ),
        );
      }
    }
    return null;
  });
  final route = _NativeSheetRoute<T>(
    builder: (context) => ElevatedSurfaceTheme(
      child: Builder(
        builder: (context) {
          final color = SurfaceLevel.page.colorOf(context.colorScheme);
          return _NativeSheetViewport(
            viewport: viewport,
            background: color,
            child: Theme(
              data: Theme.of(context).copyWith(scaffoldBackgroundColor: color),
              child: Surface(
                color: color,
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: SheetProvider(
                    type: SheetType.bottomSheet,
                    nativePresentation: true,
                    child: SheetOverhangScope(
                      overhang: overhang,
                      child: Builder(builder: builder),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  final closed = navigator.push(route);
  bool? presented;
  try {
    // Leave the original page's snapshot onscreen while Flutter lays out the
    // original sheet content, then move the same Flutter controller into UIKit.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (route.isActive) {
      presented = await _systemSheetChannel.invokeMethod<bool>(
        'presentNativeSheet',
        {'detents': detents, 'dark': dark},
      );
    }
  } finally {
    if (navigator.mounted && route.isActive) {
      route.nativeDismissed = true;
      // An interactive UIKit dismissal closes the sheet alone. Do not pop
      // an unrelated route that a sheet action has pushed in its place.
      if (route.isCurrent) {
        navigator.pop<T>();
      } else {
        navigator.removeRoute(route);
      }
    }
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    await _systemSheetChannel.invokeMethod<void>('revealNativeSheetSource');
    _nativeSheetViewportChannel.setMethodCallHandler(null);
    viewport.dispose();
    overhang.dispose();
  }
  return (presented: presented == true, result: await closed);
}

class _NativeSheetRoute<T> extends PageRouteBuilder<T> {
  _NativeSheetRoute({required WidgetBuilder builder})
    : super(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => builder(context),
        allowSnapshotting: false,
      );

  bool nativeDismissed = false;
  bool _dismissRequested = false;
  T? _result;

  @override
  bool didPop(T? result) {
    if (nativeDismissed) {
      return super.didPop(_dismissRequested ? _result : result);
    }
    if (!_dismissRequested) {
      _dismissRequested = true;
      _result = result;
      // Keep the live sheet page until UIKit has actually slid it away; popping
      // here used to reveal the underlying Flutter home inside a moving sheet.
      unawaited(_systemSheetChannel.invokeMethod<void>('dismissNativeSheet'));
    }
    return false;
  }
}

/// Opens a form: a bottom sheet in the mobile layout, and elsewhere a card
/// centered over the navigator, as iPad and macOS present a form sheet.
Future<T?> showFormSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  SheetProps props = const SheetProps(),
}) {
  if (context.isMobileView) {
    return _showBottomSheet<T>(context, builder: builder, props: props);
  }
  final navigator = sheetNavigatorOf(context);
  return navigator.push(
    FormSheetRoute<T>(
      builder: builder,
      backgroundColor: props.backgroundColor,
      barrierColor: context.colorScheme.modalScrim,
      barrierLabel: UiLocalizations.of(context).close,
    ),
  );
}

Future<T?> _showBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required SheetProps props,
}) {
  final navigator = sheetNavigatorOf(context);
  return navigator.push(
    SnapSheetRoute<T>(
      builder: (_, _) => Builder(builder: builder),
      detents: props.detents,
      fitsContent: true,
      sheetBarrierColor: context.colorScheme.modalScrim,
      barrierLabel: UiLocalizations.of(context).close,
    ),
  );
}

Future<T?> _showSideSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? backgroundColor,
  double? maxWidth,
}) {
  return showModalSideSheet<T>(
    context: context,
    backgroundColor: backgroundColor,
    maxWidth: maxWidth,
    barrierColor: context.colorScheme.modalScrim,
    builder: (_) => SheetProvider(
      type: SheetType.sideSheet,
      child: Builder(builder: builder),
    ),
  );
}

Future<T?> showExtend<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  ExtendProps props = const ExtendProps(),
}) => _showExtend<T>(context, builder: builder, props: props, paged: false);

Future<T?> _showExtend<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required ExtendProps props,
  required bool paged,
}) {
  if (context.isMobileView || props.forceFull) {
    return BaseNavigator.push(
      context,
      SheetProvider(
        type: SheetType.page,
        child: Builder(builder: builder),
      ),
    );
  }
  return _showSideSheet<T>(
    context,
    builder: paged ? (_) => NestedPagedSheet(builder: builder) : builder,
  );
}

Future<T?>? _pushSheetPage<T>(BuildContext context, WidgetBuilder builder) =>
    isSheetPage(context)
    ? Navigator.of(context).push(PagedSheetRoute<T>(builder: builder))
    : null;

/// Opened from a sheet, moves in as that sheet's next page, which the sheet
/// sizes itself to; elsewhere, pushes [page] as a page of its own.
Future<T?> pushNestedPage<T>(BuildContext context, Widget page) =>
    _pushSheetPage<T>(context, (_) => page) ??
    BaseNavigator.push<T>(context, page);

/// Opened from a sheet, moves in as that sheet's next page on every layout;
/// elsewhere, opens a sheet that holds the pages opened from it.
Future<T?> showNestedSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  List<double> detents = snapSheetDetents,
}) =>
    _pushSheetPage<T>(context, builder) ??
    showSheet<T>(
      context: context,
      props: SheetProps(
        backgroundColor: nestedPagedSheetProps.backgroundColor,
        detents: detents,
      ),
      builder: (_) => NestedPagedSheet(builder: builder),
    );

Future<T?> showNestedExtend<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  ExtendProps props = const ExtendProps(),
}) =>
    _pushSheetPage<T>(context, builder) ??
    _showExtend<T>(context, builder: builder, props: props, paged: true);

/// Opens a sheet the reader can drag between [snapSheetDetents], starting at
/// the shortest. Where a sheet cannot have detents the content keeps its own
/// scroll controller.
///
/// The sheet follows the view across the mobile breakpoint: it reopens in the
/// other form, and the result is whichever form the reader closes.
Future<T?> showSnapSheet<T>(
  BuildContext context, {
  required SnapSheetBuilder builder,
  bool nativePresentation = false,
}) async {
  if (nativePresentation && context.isMobileView) {
    final native = await _showNativeSheet<T>(
      context,
      (context) => builder(context, null),
      snapSheetDetents,
    );
    if (native.presented || !context.mounted) return native.result;
  }
  final completer = Completer<T?>();

  void open({required bool isMobile}) {
    var crossed = false;
    var popped = false;

    // The mobile layout drops a desktop page's navigator, sheet and all.
    void reopenIfDropped() {
      if (crossed || popped) {
        return;
      }
      crossed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          open(isMobile: context.isMobileView);
        } else {
          completer.complete();
        }
      });
    }

    Widget home(BuildContext sheetContext, ScrollController? controller) {
      return _SnapSheetHome(
        isMobile: isMobile,
        onCross: () {
          if (crossed || !sheetContext.mounted || !context.mounted) {
            return;
          }
          if (ModalRoute.of(sheetContext)?.isCurrent != true) {
            return;
          }
          crossed = true;
          Navigator.of(sheetContext).pop();
          open(isMobile: !isMobile);
        },
        onDispose: reopenIfDropped,
        child: Builder(builder: (context) => builder(context, controller)),
      );
    }

    final barrierColor = context.colorScheme.modalScrim;
    final Future<T?> closed;
    if (isMobile) {
      final navigator = sheetNavigatorOf(context);
      closed = navigator.push(
        SnapSheetRoute<T>(
          builder: home,
          sheetBarrierColor: barrierColor,
          barrierLabel: UiLocalizations.of(context).close,
        ),
      );
    } else {
      closed = _showSideSheet<T>(
        context,
        builder: (sheetContext) => home(sheetContext, null),
      );
    }
    unawaited(
      closed.then((value) {
        popped = true;
        if (!crossed) {
          completer.complete(value);
        }
      }),
    );
  }

  open(isMobile: context.isMobileView);
  return completer.future;
}

class _SnapSheetHome extends StatefulWidget {
  const _SnapSheetHome({
    required this.isMobile,
    required this.onCross,
    required this.onDispose,
    required this.child,
  });

  final bool isMobile;
  final VoidCallback onCross;
  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_SnapSheetHome> createState() => _SnapSheetHomeState();
}

class _SnapSheetHomeState extends State<_SnapSheetHome> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ViewScope.isMobileOf(context) != widget.isMobile) {
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onCross());
    }
    return widget.child;
  }
}
