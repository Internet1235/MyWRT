import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'dart:async';
import 'dart:ui' as ui;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'context.dart';
import 'deferred_push.dart';
import 'icons/glyph.dart';
import 'icons/glyph_painter.dart';
import 'page_transition.dart';
import 'press_region.dart';
import 'sheet_navigator.dart';

/// Hosts opt in only when the matching factory is registered with their engine.
class IOSControl extends StatefulWidget {
  const IOSControl(
    this.kind,
    this.properties, {
    super.key,
    this.onEvent,
    this.loadMenu,
    this.horizontal = false,
    this.interactive = true,
    this.placeholder,
  });

  static bool registered = false;
  static bool get enabled =>
      registered && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  final String kind;
  final Map<String, Object?> properties;
  final void Function(String, dynamic)? onEvent;
  final Future<List<Map<String, Object?>>> Function()? loadMenu;
  final bool horizontal;
  final bool interactive;
  final Widget? placeholder;

  @override
  State<IOSControl> createState() => _IOSControlState();
}

class _IOSControlState extends State<IOSControl> {
  MethodChannel? _channel;
  Map<String, Object?>? _last;
  var _presented = false;
  bool _retiring = false;
  bool get _chrome =>
      const {'toolbar', 'dock', 'segmented'}.contains(widget.kind);
  static const _same = DeepCollectionEquality();
  static final _gestures = <Factory<OneSequenceGestureRecognizer>>{
    const Factory<TapGestureRecognizer>(TapGestureRecognizer.new),
  };
  static final _eager = <Factory<OneSequenceGestureRecognizer>>{
    const Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };
  static final _horizontal = <Factory<OneSequenceGestureRecognizer>>{
    ..._gestures,
    const Factory<HorizontalDragGestureRecognizer>(
      HorizontalDragGestureRecognizer.new,
    ),
  };

  void _created(int id) {
    if (!mounted) return;
    _channel?.setMethodCallHandler(null);
    final channel = _channel = MethodChannel('mywrt/control/$id');
    channel.setMethodCallHandler((call) async {
      if (!mounted) return null;
      PressNotification(context, control: widget.kind, action: call.method).dispatch(context);
      if (call.method == 'loadMenu') return widget.loadMenu?.call();
      widget.onEvent?.call(call.method, call.arguments);
      if (widget.kind == 'segmented' && call.method == 'change') {
        // Native controls predict the new value. Reconcile with the model even
        // when a handler rejected the flip and the properties did not change.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _send();
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      }
      return null;
    });
    // The parent can change properties between creation and the first frame.
    _send();
    if (_chrome) setState(() {});
    if (widget.placeholder != null) unawaited(_afterFirstFrame(channel));
  }

  Future<void> _afterFirstFrame(MethodChannel channel) async {
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && identical(channel, _channel)) {
      setState(() => _presented = true);
    }
  }

  // The outgoing surface still paints, but its controls must not compete
  // with their successors for taps or accessibility focus.
  void _setRetiring(bool retiring) {
    final channel = _channel;
    if (channel == null || !mounted || _retiring == retiring) return;
    _retiring = retiring;
    unawaited(
      channel
          .invokeMethod<void>('retiring', retiring)
          .onError<MissingPluginException>((_, _) {}),
    );
  }

  void _send() {
    final channel = _channel;
    if (channel == null) return;
    if (_chrome) {
      context.findAncestorStateOfType<_IOSRouteControlBridgeState>()?._bind(
        this,
      );
    }
    unawaited(
      channel
          .invokeMethod<void>('update', _last)
          .onError<MissingPluginException>((_, _) {}),
    );
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final properties = <String, Object?>{
      'kind': widget.kind,
      'dark': context.colorScheme.brightness == Brightness.dark,
      'rtl': Directionality.of(context) == TextDirection.rtl,
      'reduce': MediaQuery.disableAnimationsOf(context),
      ...widget.properties,
    };
    if (!_same.equals(_last, properties)) {
      _last = properties;
      _send();
    }
    final platform = IgnorePointer(
      ignoring: !widget.interactive,
      child: UiKitView(
        key: ValueKey(widget.kind),
        viewType: 'mywrt/control',
        creationParams: properties,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _created,
        hitTestBehavior: widget.interactive
            ? PlatformViewHitTestBehavior.opaque
            : PlatformViewHitTestBehavior.transparent,
        gestureRecognizers: !widget.interactive
            ? const {}
            : const {
                'dock',
                'pathField',
                'searchField',
                'toolbar',
              }.contains(widget.kind)
            ? _eager
            : widget.horizontal
            ? _horizontal
            : _gestures,
      ),
    );
    final placeholder = widget.placeholder;
    if (_chrome && placeholder == null) {
      // Use the route's existing bounded first-frame hold. This also works
      // for a cold glyph cache without delaying subsequent animations.
      final props = widget.properties;
      final icons = props['icons'] as List?;
      final buttons = props['buttons'] as List?;
      final ready =
          _channel != null &&
          (icons == null || !icons.contains(null)) &&
          (buttons == null ||
              buttons.every((button) => button['icon'] != null));
      return ArrivalHold(ready: ready, child: platform);
    }
    if (placeholder == null) return platform;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        if (!_presented) IgnorePointer(child: placeholder),
        KeyedSubtree(key: const ValueKey('platform'), child: platform),
      ],
    );
  }
}

/// Keeps native controls out of a Flutter-only opacity or size animation.
class IOSControlMotion extends InheritedWidget {
  const IOSControlMotion({
    super.key,
    required this.active,
    required super.child,
  });

  final bool active;

  static bool isActiveOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IOSControlMotion>()?.active ??
      false;

  @override
  bool updateShouldNotify(IOSControlMotion oldWidget) =>
      active != oldWidget.active;
}

/// Whether the platform view is part of the visible composited page. Native
/// text inputs must not take first responder while a retained view is hidden.
class IOSControlVisibility extends InheritedWidget {
  const IOSControlVisibility({
    super.key,
    required this.visible,
    required super.child,
  });

  final bool visible;

  static bool isVisibleOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<IOSControlVisibility>()
          ?.visible ??
      true;

  @override
  bool updateShouldNotify(IOSControlVisibility oldWidget) =>
      visible != oldWidget.visible;
}

/// Platform views and the Flutter raster get composed separately. Draw moving
/// controls with the page so the native surface cannot outlive a route clip.
class IOSRouteControl extends StatelessWidget {
  const IOSRouteControl({
    super.key,
    required this.native,
    required this.inPage,
    this.nativeReady = true,
    this.hideWhileCovered = false,
    this.zoomOnly = false,
    this.pageChrome = false,
  });

  final WidgetBuilder native;
  final WidgetBuilder inPage;
  final bool nativeReady;

  /// Some platform views (notably the tab bar) must remain out of the
  /// compositor even at a settled Flutter sheet's detent.
  final bool hideWhileCovered;

  /// Used exclusively by native-snapshot source tiles.
  final bool zoomOnly;

  /// The front card can carry its own controls, including during an
  /// interactive pop. A card underneath another Flutter scene cannot:
  /// platform-view slices there would punch holes in the upper scene.
  final bool pageChrome;

  @override
  Widget build(BuildContext context) {
    if (!IOSControl.enabled) return inPage(context);
    final routes = routesCarrying(context).toList();
    final localMotion = IOSControlMotion.isActiveOf(context);
    if (routes.isEmpty && !localMotion && nativeReady) return native(context);
    final cover = sheetCoverOf(context);
    return _IOSRouteControlBridge(
      routes: routes,
      cover: cover,
      localMotion: localMotion,
      control: this,
    );
  }
}

/// The moving/not-moving predicate rarely changes during a transition. Keep
/// the live view and the raster fallback in the same positions, but do not
/// rebuild either on every spring tick (often 60+ notifications per second).
class _IOSRouteControlBridge extends StatefulWidget {
  const _IOSRouteControlBridge({
    required this.routes,
    required this.cover,
    required this.localMotion,
    required this.control,
  });

  final List<ModalRoute<Object?>> routes;
  final SheetCover cover;
  final bool localMotion;
  final IOSRouteControl control;

  @override
  State<_IOSRouteControlBridge> createState() => _IOSRouteControlBridgeState();
}

class _IOSRouteControlBridgeState extends State<_IOSRouteControlBridge> {
  Set<Listenable> _sources = {};
  late bool _steady;
  late Widget _live;
  late Widget _still;

  // Only the covered scene needs a raster. Cache a single transparent
  // UIKit frame at rest, never a window screenshot or text input. Capture
  // in the native slot's coordinates, including toolbar overflow/padding.
  _IOSControlState? _source;
  ScrollNotificationObserverState? _scroll;
  Timer? _timer;
  int _revision = 0;
  ui.Image? _image;
  Rect? _slot;
  Size? _screenSize;

  void _bind(_IOSControlState source) {
    if (!widget.control.pageChrome) return;
    _source = source;
    _syncRetiring();
    _clearFrame();
    _scheduleFrame();
  }

  void _clearFrame() {
    _revision++;
    _timer?.cancel();
    final old = _image;
    _image = null;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  bool get _canCapture =>
      _steady &&
      widget.cover.isDismissed &&
      widget.routes.every(
        (route) =>
            route.isCurrent &&
            route.animation!.isCompleted &&
            route.secondaryAnimation!.isDismissed,
      );

  void _scheduleFrame({bool scrolled = false}) {
    final source = _source;
    if (source == null || !source.mounted || !_canCapture) return;
    _timer?.cancel();
    final revision = ++_revision;
    _timer = Timer(
      scrolled
          ? const Duration(milliseconds: 40)
          : Duration(milliseconds: source.widget.kind == 'dock' ? 420 : 150),
      () => _capture(source, revision),
    );
  }

  Future<void> _capture(_IOSControlState source, int revision) async {
    bool valid() =>
        mounted && source.mounted && revision == _revision && _canCapture;
    if (!valid()) return;
    final box = source.context.findRenderObject() as RenderBox?;
    final owner = context.findRenderObject();
    if (box == null ||
        !box.attached ||
        !box.hasSize ||
        box.size.isEmpty ||
        owner == null ||
        !owner.attached) {
      return;
    }
    final slot = box.localToGlobal(Offset.zero, ancestor: owner) & box.size;
    ui.Codec? codec;
    try {
      final bytes = await source._channel?.invokeMethod<Uint8List>(
        'chromeFrame',
      );
      if (bytes == null || !valid()) return;
      codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      if (!valid()) {
        image.dispose();
        return;
      }
      _image?.dispose();
      _image = image;
      _slot = slot;
    } on Exception {
      // Detached or unsupported native views retain the layout-safe preview.
    } finally {
      codec?.dispose();
    }
  }

  void _onScroll(ScrollNotification notice) {
    if (!_steady || _source == null) return;
    // Glass contains its sampled backdrop. Never reuse the last position
    // after scrolling, even if a new route interrupts deceleration.
    if (notice is ScrollStartNotification) _clearFrame();
    if (notice is ScrollEndNotification) {
      _scheduleFrame(scrolled: notice.metrics.axis == Axis.vertical);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.control.pageChrome) return;
    final scroll = ScrollNotificationObserver.maybeOf(context);
    if (_scroll != scroll) {
      _scroll?.removeListener(_onScroll);
      _scroll = scroll?..addListener(_onScroll);
    }
    final size = MediaQuery.sizeOf(context);
    if (_screenSize != size) {
      _screenSize = size;
      _clearFrame();
      _scheduleFrame();
    }
  }

  bool _isSteady() => widget.control.zoomOnly
      ? widget.routes.every((route) {
          // A native sheet pushes its editor over a translated list. A live
          // switch in that list would cut a hole in the incoming form.
          if (route.navigator?.widget is SheetPagesNavigator &&
              route.secondaryAnimation?.isDismissed == false) {
            return false;
          }
          return route is! CardRouteMixin<Object?> || !route.isZoomMotionActive;
        })
      : widget.control.nativeReady &&
            !widget.localMotion &&
            !widget.cover.isMoving &&
            (!(widget.control.hideWhileCovered || widget.control.pageChrome) ||
                widget.cover.isDismissed) &&
            widget.routes.every((route) {
              if (widget.control.pageChrome &&
                  route is CardRouteMixin<Object?> &&
                  !route.offstage &&
                  route.secondaryAnimation!.isDismissed) {
                return true;
              }
              if (!route.isActive ||
                  route.offstage ||
                  route.navigator?.userGestureInProgress == true ||
                  route.animation?.isCompleted == false ||
                  route.secondaryAnimation?.isDismissed == false) {
                return false;
              }
              return route is! CardRouteMixin<Object?> ||
                  !route.barItems.value.moving;
            });

  void _syncSources() {
    final sources = <Listenable>{
      widget.cover,
      widget.cover.betweenDetents,
      for (final route in widget.routes) ...[
        ?route.animation,
        ?route.secondaryAnimation,
        ?route.navigator?.userGestureInProgressNotifier,
        if (route is CardRouteMixin<Object?>) route.barItems,
      ],
    };
    for (final source in _sources.difference(sources)) {
      source.removeListener(_updateMotion);
      if (source is Animation<double>) source.removeStatusListener(_onStatus);
    }
    for (final source in sources.difference(_sources)) {
      source.addListener(_updateMotion);
      if (source is Animation<double>) source.addStatusListener(_onStatus);
    }
    _sources = sources;
  }

  void _syncRetiring() {
    _source?._setRetiring(
      widget.routes.any(
        (route) =>
            route.animation?.status == AnimationStatus.reverse ||
            !route.isActive,
      ),
    );
  }

  void _onStatus(AnimationStatus status) {
    _syncRetiring();
    _updateMotion();
    if (!status.isAnimating) _scheduleFrame();
  }

  void _updateMotion() {
    final next = _isSteady();
    if (next == _steady) return;
    setState(() => _steady = next);
    if (next) _scheduleFrame();
  }

  void _updateChildren() {
    _live = Builder(builder: widget.control.native);
    _still = Builder(builder: widget.control.inPage);
  }

  @override
  void initState() {
    super.initState();
    _steady = _isSteady();
    _updateChildren();
    _syncSources();
  }

  @override
  void didUpdateWidget(covariant _IOSRouteControlBridge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _steady = _isSteady();
    _updateChildren();
    _syncSources();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_onScroll);
    _clearFrame();
    for (final source in _sources) {
      source.removeListener(_updateMotion);
      if (source is Animation<double>) source.removeStatusListener(_onStatus);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      // Retain the initialized platform view while it is unpainted.
      // It can rejoin on the first stable frame without a second layout.
      Visibility(
        visible: _steady,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: IOSControlVisibility(visible: _steady, child: _live),
      ),
      if (!_steady && _image != null)
        Positioned.fromRect(
          rect: _slot!,
          child: IgnorePointer(
            child: RawImage(image: _image, fit: BoxFit.fill),
          ),
        )
      else if (!_steady)
        Positioned.fill(
          child: IgnorePointer(child: ExcludeSemantics(child: _still)),
        ),
    ],
  );
}

/// Transfer the project's vector artwork as a tintable alpha mask, once per glyph.
class IOSGlyphs extends StatefulWidget {
  const IOSGlyphs({super.key, required this.icons, required this.builder});
  static Future<List<Uint8List?>> masks(List<(Glyph, double)> icons) async {
    final missing = icons.toSet().where(
      (key) => !_IOSGlyphsState._images.containsKey(key),
    );
    await Future.wait(
      missing.map(
        (key) => _IOSGlyphsState._pending.putIfAbsent(
          key,
          () => _IOSGlyphsState._render(key),
        ),
      ),
    );
    return [for (final icon in icons) _IOSGlyphsState._images[icon]];
  }

  final List<(Glyph, double)> icons;
  final Widget Function(List<Uint8List?>) builder;
  @override
  State<IOSGlyphs> createState() => _IOSGlyphsState();
}

class _IOSGlyphsState extends State<IOSGlyphs> {
  static final _images = <(Glyph, double), Uint8List>{};
  static final _pending = <(Glyph, double), Future<void>>{};
  static Future<void> _render((Glyph, double) key) async {
    final recorder = ui.PictureRecorder();
    const size = 96;
    GlyphPainter(
      glyph: key.$1,
      fill: key.$2,
      color: const Color(0xffffffff),
    ).paint(Canvas(recorder), const Size.square(96));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(size, size);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) _images[key] = Uint8List.sublistView(data);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
      unawaited(_pending.remove(key));
    }
  }

  void _load() {
    if (widget.icons.every(_images.containsKey)) return;
    IOSGlyphs.masks(widget.icons).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(IOSGlyphs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.icons, widget.icons)) _load();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder([for (final key in widget.icons) _images[key]]);
}
