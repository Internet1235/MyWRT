import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;
import 'package:prism_ui/shapes/shapes.dart';

import '../../ui/app_icons.dart';
import '../../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

const _morphDuration = Duration(milliseconds: 450);
const _decorationGrowth = 0.12;
const _decorationTurn = 2 * math.pi / 12;

final _startMorph = Morph(MaterialShapes.circle, MaterialShapes.cookie9Sided);

Path _morphPath(double progress) => _startMorph.toPath(progress: progress);
double _morphTurn(double progress) => progress * 2 * math.pi / 9;

/// Authentic FlClash `CurrentOutboundCard` rotating & scaling `cookie12Sided`
/// background decoration clipped cleanly to its superellipse card shape.
class FlClashHeroDecorationCard extends StatelessWidget {
  const FlClashHeroDecorationCard({
    super.key,
    required this.running,
    required this.child,
    this.radius = DashboardCorner.card,
    this.padding = const EdgeInsets.all(18),
  });

  final bool running;
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final cardColor = ui.SurfaceLevel.card.colorOf(cs);
    final toneColor = ui.SurfaceLevel.block.colorOf(cs);
    final activeTint = Color.alphaBlend(
      cs.primary.withValues(alpha: 0.12),
      cardColor,
    );

    return DashboardCard(
      radius: radius,
      padding: EdgeInsets.zero,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: ShapeBorderClipper(
                shape: ui.AppShape.all(radius),
                textDirection: Directionality.of(context),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  PositionedDirectional(
                    end: -54,
                    top: -62,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: running ? 1.0 : 0.0),
                      duration: _morphDuration,
                      curve: Curves.easeOutBack,
                      builder: (_, progress, _) {
                        final p = progress.clamp(0.0, 1.0);
                        return Transform.rotate(
                          angle: _decorationTurn * progress,
                          child: Transform.scale(
                            scale: 1 + _decorationGrowth * progress,
                            child: CustomPaint(
                              size: const Size.square(232),
                              painter: _PolygonBadgePainter(
                                polygon: MaterialShapes.cookie12Sided,
                                color: Color.lerp(toneColor, activeTint, p)!,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

class _PolygonBadgePainter extends CustomPainter {
  const _PolygonBadgePainter({required this.polygon, required this.color});

  final RoundedPolygon polygon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = polygon.toPath();
    canvas
      ..save()
      ..scale(size.width, size.height)
      ..drawPath(path, Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_PolygonBadgePainter old) =>
      old.polygon != polygon || old.color != color;
}

/// Authentic FlClash `_StartToggle` morphing Liquid Glass button:
/// circle (stopped, Play icon) ↔ rotating 9-sided wavy cookie (running, Stop/Pause),
/// using `prism_ui`'s real `LiquidGlassStyle.tinted` shader & `ElasticPress`.
class FlClashStartToggleButton extends StatefulWidget {
  const FlClashStartToggleButton({
    super.key,
    required this.running,
    required this.onPressed,
    this.busy = false,
    this.size = 82,
    this.tooltip,
  });

  final bool running;
  final VoidCallback? onPressed;
  final bool busy;
  final double size;
  final String? tooltip;

  @override
  State<FlClashStartToggleButton> createState() =>
      _FlClashStartToggleButtonState();
}

class _FlClashStartToggleButtonState extends State<FlClashStartToggleButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _morphDuration,
    value: widget.running ? 1.0 : 0.0,
  );
  late final CurvedAnimation _progress = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInCubic,
  );
  bool _pressed = false;

  @override
  void didUpdateWidget(FlClashStartToggleButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) {
      widget.running ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = ui.LiquidGlassScope.of(context);
    final enabled = widget.onPressed != null && !widget.busy;
    final fill = widget.running
        ? cs.primary
        : Color.alphaBlend(
            cs.primary.withValues(alpha: 0.88),
            ui.SurfaceLevel.card.colorOf(cs),
          );
    final ink = cs.onPrimary;

    final iconChild = SizedBox.square(
      dimension: widget.size,
      child: Center(
        child: widget.busy
            ? ui.ActivityIndicator(size: widget.size * 0.30, color: ink)
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: anim,
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: ui.GlyphIcon(
                  widget.running ? AppIcons.pause : AppIcons.play,
                  key: ValueKey(widget.running),
                  size: widget.size * 0.34,
                  color: ink,
                ),
              ),
      ),
    );

    return ui.Tooltip(
      message: widget.tooltip ?? (widget.running ? tr("停止服务") : tr("启动服务")),
      child: ui.PressRegion(
        onTap: enabled ? widget.onPressed : null,
        onPressChange: (v) => setState(() => _pressed = v),
        child: ui.ElasticPress(
          enabled: enabled,
          child: AnimatedBuilder(
            animation: _progress,
            builder: (_, child) {
              final progress = _progress.value.clamp(0.0, 1.0);
              return CustomPaint(
                painter: _MorphShadowPainter(
                  progress: progress,
                  color: glass ? null : fill,
                  shadow: cs.primary.withValues(alpha: 0.32),
                ),
                child: glass
                    ? ClipPath(
                        clipper: _MorphClipper(progress),
                        child: ui.LiquidGlass(
                          style: ui.LiquidGlassStyle.tinted(cs, fill),
                          pressed: _pressed,
                          child: child,
                        ),
                      )
                    : child,
              );
            },
            child: iconChild,
          ),
        ),
      ),
    );
  }
}

class _MorphShadowPainter extends CustomPainter {
  const _MorphShadowPainter({
    required this.progress,
    required this.color,
    required this.shadow,
  });

  final double progress;
  final Color? color;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _morphPath(progress);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(_morphTurn(progress))
      ..scale(size.width, size.height)
      ..translate(-0.5, -0.5);
    if (shadow.a > 0) {
      canvas.save();
      if (color == null) {
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(const Rect.fromLTRB(-1, -1, 2, 2))
            ..addPath(path, Offset.zero),
        );
      }
      canvas
        ..translate(0, 6 / size.height)
        ..drawPath(
          path,
          Paint()
            ..color = shadow
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              7 / size.width,
            ),
        )
        ..restore();
    }
    if (color != null) {
      canvas.drawPath(path, Paint()..color = color!);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MorphShadowPainter old) =>
      old.progress != progress || old.color != color || old.shadow != shadow;
}

class _MorphClipper extends CustomClipper<Path> {
  const _MorphClipper(this.progress);
  final double progress;

  @override
  Path getClip(Size size) {
    final transform =
        Matrix4.translationValues(size.width / 2, size.height / 2, 0)
          ..rotateZ(_morphTurn(progress))
          ..scaleByDouble(size.width, size.height, 1, 1)
          ..translateByDouble(-0.5, -0.5, 0, 1);
    return _morphPath(progress).transform(transform.storage);
  }

  @override
  bool shouldReclip(_MorphClipper old) => old.progress != progress;
}

// ==================== FlClash Bouncy Spring Search AppBar ====================

final _flSearchOpenSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 390,
  ratio: 0.75,
);
final _flSearchCloseSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 600,
  ratio: 0.75,
);

/// FlClash-inspired top bar with bouncy spring-physics SearchField expansion
/// (`stiffness: 390, ratio: 0.75` open overshoot, `stiffness: 600` close).
class FlClashSearchScaffoldBar extends StatelessWidget
    implements PreferredSizeWidget {
  const FlClashSearchScaffoldBar({
    super.key,
    this.title,
    this.titleBuilder,
    required this.searchOpen,
    required this.searchController,
    required this.searchHint,
    required this.onCloseSearch,
    required this.pillActionsBuilder,
    required this.menuBuilder,
    this.actions = const [],
    this.standaloneActions = const [],
    this.accentActionBuilder,
    this.showBack = true,
    this.listenable,
    this.loading,
    this.searchTrailing,
  }) : assert(title != null || titleBuilder != null);

  final Widget? title;
  final WidgetBuilder? titleBuilder;
  final ValueListenable<bool> searchOpen;
  final TextEditingController searchController;
  final String searchHint;
  final VoidCallback onCloseSearch;
  final List<Widget> Function(BuildContext context) pillActionsBuilder;
  final List<ui.PopupMenuItem> Function()? Function(BuildContext context)
  menuBuilder;
  final List<Widget> actions;
  final List<Widget> standaloneActions;
  final Widget? Function(BuildContext context)? accentActionBuilder;
  final bool showBack;
  final Listenable? listenable;
  final ValueListenable<bool>? loading;
  final Widget? searchTrailing;

  static final _idleLoading = ValueNotifier<bool>(false);

  @override
  Size get preferredSize => const Size.fromHeight(ui.pageToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.ScaffoldBar(
      isCompact: false,
      listenable: listenable != null
          ? Listenable.merge([listenable!, searchOpen])
          : searchOpen,
      loading: _idleLoading,
      backgroundColor: TopThemeGradient.headerScrimColor(cs),
      builder: (barCtx) => _BouncySearchAppBarRow(
        title: titleBuilder?.call(barCtx) ?? title!,
        showBack: showBack,
        searchOpen: searchOpen.value,
        searchController: searchController,
        searchHint: searchHint,
        onCloseSearch: onCloseSearch,
        pillActions: pillActionsBuilder(barCtx),
        menuItemsBuilder: menuBuilder(barCtx),
        extraActions: actions,
        standaloneActions: standaloneActions,
        accentAction: accentActionBuilder?.call(barCtx),
        searchTrailing: searchTrailing,
      ),
    );
  }
}

class _BouncySearchAppBarRow extends StatefulWidget {
  const _BouncySearchAppBarRow({
    required this.title,
    required this.showBack,
    required this.searchOpen,
    required this.searchController,
    required this.searchHint,
    required this.onCloseSearch,
    required this.pillActions,
    required this.menuItemsBuilder,
    this.extraActions = const [],
    this.standaloneActions = const [],
    this.accentAction,
    this.searchTrailing,
  });

  final Widget title;
  final bool showBack;
  final bool searchOpen;
  final TextEditingController searchController;
  final String searchHint;
  final VoidCallback onCloseSearch;
  final List<Widget> pillActions;
  final List<ui.PopupMenuItem> Function()? menuItemsBuilder;
  final List<Widget> extraActions;
  final List<Widget> standaloneActions;
  final Widget? accentAction;
  final Widget? searchTrailing;

  @override
  State<_BouncySearchAppBarRow> createState() => _BouncySearchAppBarRowState();
}

class _BouncySearchAppBarRowState extends State<_BouncySearchAppBarRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController.unbounded(
    vsync: this,
    value: widget.searchOpen ? 1.0 : 0.0,
  );
  final FocusNode _focusNode = FocusNode();

  @override
  void didUpdateWidget(_BouncySearchAppBarRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchOpen != widget.searchOpen) {
      final spring = widget.searchOpen
          ? _flSearchOpenSpring
          : _flSearchCloseSpring;
      final sim = SpringSimulation(
        spring,
        _anim.value,
        widget.searchOpen ? 1.0 : 0.0,
        _anim.velocity,
      );
      _anim.animateWith(sim);
      if (widget.searchOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.searchOpen) _focusNode.requestFocus();
        });
      } else {
        _focusNode.unfocus();
      }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = ui.LiquidGlassScope.of(context);
    final barLevel = ui.SurfaceLevel.floatingOf(cs);

    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: ui.pageToolbarHeight,
        child: AnimatedBuilder(
          animation: _anim,
          builder: (context, _) {
            final t = _anim.value;
            final clamped = t.clamp(0.0, 1.0);
            final normalOpacity = (1.0 - clamped * 1.45).clamp(0.0, 1.0);
            final searchOpacity = ((clamped - 0.12) / 0.88).clamp(0.0, 1.0);
            final fieldScaleX = (0.30 + 0.70 * t).clamp(0.25, 1.045);
            final fieldScaleY = (0.90 + 0.10 * t).clamp(0.85, 1.035);

            final searchPillContent = ui.SearchField(
              controller: widget.searchController,
              focusNode: _focusNode,
              hintText: widget.searchHint,
              height: ui.TonalButtonSize.bar.button,
              fill: glass ? const Color(0x00000000) : barLevel.colorOf(cs),
              trailing: widget.searchTrailing,
            );

            final searchPill = glass
                ? ui.LiquidGlass(
                    style: ui.LiquidGlassStyle.pill(cs),
                    child: searchPillContent,
                  )
                : DecoratedBox(
                    decoration: ShapeDecoration(
                      color: barLevel.colorOf(cs),
                      shape: ui.AppShape.full,
                      shadows: cs.brightness == Brightness.dark
                          ? null
                          : DashboardShadows.e1,
                    ),
                    child: searchPillContent,
                  );

            return Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Normal AppBar Layer (fades out smoothly as search expands)
                IgnorePointer(
                  ignoring: clamped > 0.35,
                  child: Opacity(
                    opacity: normalOpacity,
                    child: Transform.scale(
                      scale: 1.0 - 0.04 * clamped,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          spacing: 10,
                          children: [
                            if (widget.showBack)
                              GlassCircleButton(
                                tooltip: tr("返回"),
                                onPressed: () {
                                  dismissKeyboardFocus();
                                  Navigator.of(context).maybePop();
                                },
                                icon: ui.GlyphIcon(
                                  ui.Glyphs.backFor(defaultTargetPlatform),
                                  size: 20,
                                ),
                              ),
                            Expanded(
                              child: DefaultTextStyle(
                                style: ui.AppTextStyle.title3.of(
                                  context,
                                  emphasized: true,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                child: widget.title,
                              ),
                            ),
                            GlassBarActions(
                              pillActions: widget.pillActions,
                              menuItemsBuilder: widget.menuItemsBuilder,
                              extraActions: widget.extraActions,
                              standaloneActions: widget.standaloneActions,
                              accentAction: widget.accentAction,
                              rightPadding: 0,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Bouncy Spring Search Pill Layer (morphs in from right with overshoot!)
                if (clamped > 0.01)
                  IgnorePointer(
                    ignoring: !widget.searchOpen,
                    child: Opacity(
                      opacity: searchOpacity,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          spacing: 10,
                          children: [
                            Expanded(
                              child: Transform(
                                alignment: Alignment.centerRight,
                                transform: Matrix4.diagonal3Values(
                                  fieldScaleX,
                                  fieldScaleY,
                                  1,
                                ),
                                child: searchPill,
                              ),
                            ),
                            Transform.scale(
                              scale: (0.72 + 0.28 * t).clamp(0.6, 1.06),
                              child: GlassCircleButton(
                                tooltip: tr("关闭搜索"),
                                onPressed: widget.onCloseSearch,
                                icon: const ui.GlyphIcon(
                                  ui.Glyphs.close,
                                  size: 19,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
