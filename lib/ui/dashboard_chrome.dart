import 'dart:math' as math;
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/ios_menu.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/app_logger.dart';
import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import 'app_icons.dart';
import 'error_code_dialog.dart';
import 'package:maofan_router/ui/language.dart';

export 'error_code_dialog.dart';

part 'ios_toolbar.dart';

/// Exact FlClash dashboard corner scale.
abstract final class DashboardCorner {
  static const card = 30.0;
  static const block = 20.0;
  static const tab = 16.0;
  static const badge = 14.0;
}

/// Calibrated soft shadows in light mode (zero Material elevation).
abstract final class DashboardShadows {
  static const e1 = [
    BoxShadow(
      color: Color(0x0A000000),
      offset: Offset(0, 2),
      blurRadius: 10,
      spreadRadius: -1,
    ),
    BoxShadow(
      color: Color(0x08000000),
      offset: Offset(0, 10),
      blurRadius: 24,
      spreadRadius: -4,
    ),
  ];
}

enum StatusTone { success, warning, error, info, muted }

StatusTone toneFromKey(String key) => switch (key) {
  'success' => StatusTone.success,
  'warning' => StatusTone.warning,
  'error' => StatusTone.error,
  'info' => StatusTone.info,
  _ => StatusTone.muted,
};

({Color bg, Color fg, Color dot}) statusPalette(
  BuildContext context,
  StatusTone tone,
) {
  final cs = context.colorScheme;
  return switch (tone) {
    StatusTone.success => (
      bg: cs.successContainer,
      fg: cs.onSuccessContainer,
      dot: cs.success,
    ),
    StatusTone.warning => (
      bg: cs.warningContainer,
      fg: cs.onWarningContainer,
      dot: cs.warning,
    ),
    StatusTone.error => (
      bg: cs.errorContainer,
      fg: cs.onErrorContainer,
      dot: cs.error,
    ),
    StatusTone.info => (
      bg: cs.primaryContainer,
      fg: cs.onPrimaryContainer,
      dot: cs.primary,
    ),
    StatusTone.muted => (
      bg: ui.SurfaceLevel.inset.colorOf(cs),
      fg: cs.onSurfaceVariant,
      dot: cs.onSurfaceVariant,
    ),
  };
}

/// FlClash-styled superellipse card.
class DashboardCard extends StatelessWidget {
  const DashboardCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = DashboardCorner.card,
    this.onPressed,
    this.fill,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onPressed;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final cardColor = fill ?? ui.SurfaceLevel.card.colorOf(cs);
    final shape = ui.AppShape.all(radius);

    Widget content = ui.SurfaceScope(
      level: ui.SurfaceLevel.card,
      child: Padding(padding: padding, child: child),
    );

    if (onPressed != null) {
      content = ui.PressSurface(
        fill: cardColor,
        shape: shape,
        onPressed: onPressed,
        child: content,
      );
      if (!dark) {
        return DecoratedBox(
          decoration: ShapeDecoration(shape: shape, shadows: DashboardShadows.e1),
          child: content,
        );
      }
      return content;
    }

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: cardColor,
        shape: shape,
        shadows: dark ? null : DashboardShadows.e1,
      ),
      child: content,
    );
  }
}

/// Inner superellipse block placed inside a DashboardCard.
class DashboardBlock extends StatelessWidget {
  const DashboardBlock({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(13),
    this.radius = DashboardCorner.block,
    this.onPressed,
    this.fill,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onPressed;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final color = fill ?? ui.SurfaceLevel.block.colorOf(cs);
    final shape = ui.AppShape.all(radius);
    final body = ui.SurfaceScope(
      level: ui.SurfaceLevel.block,
      child: Padding(padding: padding, child: child),
    );
    if (onPressed != null) {
      return ui.PressSurface(
        fill: color,
        shape: shape,
        onPressed: onPressed,
        child: body,
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(color: color, shape: shape),
      child: body,
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.tone = StatusTone.info,
    this.color,
    this.showDot = false,
    this.compact = false,
    this.onPressed,
  });

  final String label;
  final StatusTone tone;
  final Color? color;
  final bool showDot;
  final bool compact;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = statusPalette(context, tone);
    final fg = color ?? p.fg;
    final bg = color != null ? color!.withValues(alpha: 0.14) : p.bg;
    final dot = color ?? p.dot;
    final inner = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 2.5 : 3.5,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          if (showDot)
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (compact
                      ? ui.AppTextStyle.caption2
                      : ui.AppTextStyle.caption1)
                  .of(context, emphasized: true)
                  .copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
    if (onPressed != null) {
      return ui.PressSurface(
        fill: bg,
        shape: ui.AppShape.full,
        inkColor: fg,
        onPressed: onPressed,
        child: inner,
      );
    }
    return DecoratedBox(
      decoration: ShapeDecoration(color: bg, shape: ui.AppShape.full),
      child: inner,
    );
  }
}

class CardSectionTitle extends StatelessWidget {
  const CardSectionTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.glyph,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final ui.Glyph? glyph;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (glyph != null) ...[
          Container(
            width: 30,
            height: 30,
            decoration: ShapeDecoration(
              color: ui.SurfaceLevel.block.colorOf(cs),
              shape: ui.AppShape.all(10),
            ),
            alignment: Alignment.center,
            child: ui.GlyphIcon(glyph!, size: 17, color: cs.primary),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.headline.of(context),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
    this.onTap,
    this.mono = false,
    this.wrapValue = false,
  });

  final String label;
  final String value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool mono;
  final bool wrapValue;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
      child: Row(
        children: [
          Text(
            label,
            style: ui.AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: wrapValue ? null : 1,
              overflow: wrapValue ? TextOverflow.visible : TextOverflow.ellipsis,
              style: ui.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(fontFamily: mono ? 'monospace' : null),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
    if (onTap == null) return row;
    return ui.PressRegion(onTap: onTap, child: row);
  }
}

/// Native Prism UI standalone circular Liquid Glass button (for leading back/close
/// buttons and primary-tinted accent buttons outside GooSurface).
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = ui.TonalButtonSize.bar,
    this.isSelected,
    this.nativeToolbar = false,
  });

  final bool nativeToolbar;
  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final ui.TonalButtonSize size;
  final bool? isSelected;

  @override
  Widget build(BuildContext context) {
    if (!nativeToolbar || !IOSControl.enabled) return _inPage(context);
    final action = _ToolbarAction.fromWidget(this);
    if (action == null) return _inPage(context);
    return _IOSToolbar(
      groups: [
        [action],
      ],
      side: size.button,
    );
  }

  Widget _inPage(BuildContext context) {
    final glass = ui.LiquidGlassScope.of(context);
    final cs = context.colorScheme;
    return ui.TonalButtonTheme(
      glass: glass,
      size: size,
      child: ui.ElasticPress(
        enabled: onPressed != null,
        child: ui.IconButton(
          tooltip: tooltip,
          isSelected: isSelected,
          style: isSelected == true
              ? ui.ButtonStyle.from(
                  backgroundColor: glass ? null : cs.primary,
                  foregroundColor: cs.onPrimary,
                )
              : null,
          onPressed: onPressed,
          icon: icon,
        ),
      ),
    );
  }
}

/// Raw refresh IconButton with smooth spin while [busy] is true.
/// Designed to sit inside [GlassBarCluster] / [ui.TonalButtonGroup] (FlClash pill)
/// or standalone via [GlassBarCluster].
class BarRefreshIconButton extends StatefulWidget {
  const BarRefreshIconButton({
    super.key,
    required this.busy,
    required this.onPressed,
    String tooltip = '刷新',
  }) : _tooltip = tooltip;

  final ValueListenable<bool> busy;
  final VoidCallback onPressed;
  final String _tooltip;
  String get tooltip => _tooltip == '刷新' ? tr('刷新') : _tooltip;

  @override
  State<BarRefreshIconButton> createState() => _BarRefreshIconButtonState();
}

class _BarRefreshIconButtonState extends State<BarRefreshIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  bool _repeating = false;

  @override
  void initState() {
    super.initState();
    widget.busy.addListener(_syncSpin);
    _syncSpin();
  }

  @override
  void didUpdateWidget(BarRefreshIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.busy != widget.busy) {
      oldWidget.busy.removeListener(_syncSpin);
      widget.busy.addListener(_syncSpin);
      _syncSpin();
    }
  }

  void _syncSpin() {
    if (!mounted) return;
    if (widget.busy.value) {
      if (!_repeating) {
        _repeating = true;
        _spin.repeat();
      }
    } else if (_repeating) {
      _repeating = false;
      final remaining = (1.0 - _spin.value).clamp(0.05, 1.0);
      final finishMs = (remaining * 420).round().clamp(120, 420);
      _spin
          .animateTo(
            1.0,
            duration: Duration(milliseconds: finishMs),
            curve: Curves.easeOutCubic,
          )
          .then((_) {
            if (mounted && !widget.busy.value && !_repeating) {
              _spin.value = 0;
            }
          });
    }
  }

  @override
  void dispose() {
    widget.busy.removeListener(_syncSpin);
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ui.IconButton(
      tooltip: widget.tooltip,
      onPressed: () {
        widget.onPressed();
        if (mounted && !widget.busy.value && !_repeating && !_spin.isAnimating) {
          _spin.forward(from: 0);
        }
      },
      icon: RotationTransition(
        turns: _spin,
        child: const ui.GlyphIcon(AppIcons.refresh, size: 20),
      ),
    );
  }
}

/// Standalone circular Liquid Glass refresh button (legacy/single-button wrapper).
class GlassRefreshButton extends StatelessWidget {
  const GlassRefreshButton({
    super.key,
    required this.busy,
    required this.onPressed,
  });

  final ValueListenable<bool> busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ui.ElasticPress(
      child: BarRefreshIconButton(busy: busy, onPressed: onPressed),
    );
  }
}

/// Exact FlClash top-right Liquid Glass action cluster:
/// - 2+ [pillActions] fuse into a single [ui.TonalButtonGroup] glass capsule pill
///   (matching FlClash's `[🔍 ⚡]` and sheet `[🔄 👁]` capsule).
/// - 1 [pillActions] item renders as a crisp standalone circular glass button.
/// - Optional [menuItemsBuilder] renders a standalone circular `[⋮]` button
///   powered by [ui.PopupAnchor] + [ui.PopupMenu] that morphs out as Liquid Glass.
/// - Optional [accentAction] renders a tinted circular Liquid Glass button (e.g. `[✓]`).
void dismissKeyboardFocus() {
  final primary = FocusManager.instance.primaryFocus;
  if (primary != null && primary.hasFocus) {
    primary.unfocus();
  }
}

class GlassBarActions extends StatelessWidget {
  const GlassBarActions({
    super.key,
    this.pillActions = const [],
    this.menuItemsBuilder,
    this.menuGlyph = ui.Glyphs.more,
    String menuTooltip = '更多',
    this.fuseMenuInPill = false,
    this.accentAction,
    this.extraActions = const [],
    this.standaloneActions = const [],
    this.size = ui.TonalButtonSize.bar,
    this.rightPadding = 14,
    this.nativeToolbar = false,
  }) : _menuTooltip = menuTooltip;

  final List<Widget> pillActions;
  final List<ui.PopupMenuItem> Function()? menuItemsBuilder;
  final ui.Glyph menuGlyph;
  final String _menuTooltip;
  String get menuTooltip => _menuTooltip == '更多' ? tr('更多') : _menuTooltip;
  final bool fuseMenuInPill;
  final Widget? accentAction;
  final List<Widget> extraActions;
  final List<Widget> standaloneActions;
  final ui.TonalButtonSize size;
  final double rightPadding;
  final bool nativeToolbar;

  @override
  Widget build(BuildContext context) {
    if (!nativeToolbar || !IOSControl.enabled) return _inPage(context);
    return _IOSToolbar.fromBar(this) ?? _inPage(context);
  }

  Widget _inPage(BuildContext context) {
    final cs = context.colorScheme;
    final glass = ui.LiquidGlassScope.of(context);

    final menuBtn = menuItemsBuilder != null
        ? ui.AppBarActionButton(
            data: ui.IconButtonData(
              glyph: menuGlyph,
              tooltip: menuTooltip,
              onPressed: null,
              menuItems: menuItemsBuilder,
            ),
          )
        : null;

    final List<Widget> gooChildren;
    if (fuseMenuInPill && pillActions.isNotEmpty && menuBtn != null) {
      gooChildren = [
        ...extraActions,
        ui.TonalButtonGroup(size: size, children: [...pillActions, menuBtn]),
      ];
    } else {
      gooChildren = <Widget>[
        ...extraActions,
        if (pillActions.length >= 2)
          ui.TonalButtonGroup(size: size, children: pillActions)
        else if (pillActions.length == 1)
          ui.ElasticPress(child: pillActions.first),
        if (menuBtn != null) ui.ElasticPress(child: menuBtn),
      ];
    }

    if (gooChildren.isEmpty &&
        standaloneActions.isEmpty &&
        accentAction == null) {
      return const SizedBox.shrink();
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => dismissKeyboardFocus(),
      child: Padding(
        padding: EdgeInsets.only(right: rightPadding),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            ...standaloneActions,
            if (gooChildren.isNotEmpty)
              ui.GooSurface(
                glass: glass ? ui.LiquidGlassStyle.regular(cs) : null,
                color: ui.SurfaceLevel.floatingOf(cs).colorOf(cs),
                shadows: glass ? const [] : ui.dockShadows(cs),
                child: ui.TonalButtonTheme(
                  glass: glass,
                  size: size,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: gooChildren,
                  ),
                ),
              ),
            ?accentAction,
          ],
        ),
      ),
    );
  }
}

/// Native FlClash floating top bar powered by [ui.ScaffoldBar] + [ui.FloatingHeader] +
/// [ui.LoadingBar], with FlClash-exact pill + circular Liquid Glass buttons.
class RouterScaffoldBar extends StatelessWidget implements PreferredSizeWidget {
  const RouterScaffoldBar({
    super.key,
    this.title,
    this.titleBuilder,
    this.leading,
    this.pillActions = const [],
    this.pillActionsBuilder,
    this.menuItemsBuilder,
    this.menuBuilder,
    this.accentAction,
    this.accentActionBuilder,
    this.actions = const [],
    this.loading,
    this.listenable,
    this.showBack = false,
    this.backgroundColor,
  }) : assert(title != null || titleBuilder != null);

  final Widget? title;
  final WidgetBuilder? titleBuilder;
  final Widget? leading;
  final List<Widget> pillActions;
  final List<Widget> Function(BuildContext context)? pillActionsBuilder;
  final List<ui.PopupMenuItem> Function()? menuItemsBuilder;
  final List<ui.PopupMenuItem> Function()? Function(BuildContext context)?
  menuBuilder;
  final Widget? accentAction;
  final Widget? Function(BuildContext context)? accentActionBuilder;
  final List<Widget> actions;
  final ValueListenable<bool>? loading;
  final Listenable? listenable;
  final bool showBack;
  final Color? backgroundColor;

  static final _idleLoading = ValueNotifier<bool>(false);
  static final _idleListenable = Listenable.merge(const []);

  @override
  Size get preferredSize => Size.fromHeight(ui.pageToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final compact = ui.ScaffoldSurface.of(context).isCompact;
    final cs = context.colorScheme;
    return ui.ScaffoldBar(
      isCompact: compact,
      listenable: listenable ?? _idleListenable,
      // Horizontal top loading strip disabled: loading progress is indicated by
      // spinning the top-right BarRefreshIconButton icon instead.
      loading: _idleLoading,
      backgroundColor: compact
          ? null
          : (backgroundColor ?? TopThemeGradient.headerScrimColor(cs)),
      builder: (context) {
        final effectiveLeading =
            leading ??
            (showBack
                ? Center(
                    child: GlassCircleButton(
                      tooltip: tr("返回"),
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: ui.GlyphIcon(
                        ui.Glyphs.backFor(defaultTargetPlatform),
                        size: 20,
                      ),
                    ),
                  )
                : null);
        final resolvedPills = pillActionsBuilder?.call(context) ?? pillActions;
        final resolvedMenu = menuBuilder != null
            ? menuBuilder!(context)
            : menuItemsBuilder;
        final resolvedAccent = accentActionBuilder?.call(context) ?? accentAction;
        final hasActions =
            resolvedPills.isNotEmpty ||
            resolvedMenu != null ||
            resolvedAccent != null ||
            actions.isNotEmpty;
        return ui.AppBar(
          leading: effectiveLeading,
          title: titleBuilder?.call(context) ?? title,
          titleSpacing: effectiveLeading == null ? 20 : 8,
          actions: !hasActions
              ? const []
              : [
                  GlassBarActions(
                    pillActions: resolvedPills,
                    menuItemsBuilder: resolvedMenu,
                    accentAction: resolvedAccent,
                    extraActions: actions,
                  ),
                ],
          toolbarHeight: compact ? ui.sheetToolbarHeight : ui.pageToolbarHeight,
          clipBehavior: Clip.none,
        );
      },
    );
  }
}

double sheetBodyTopInset(BuildContext context) =>
    (ui.FloatingBarScope.of(context) ?? ui.sheetAppBarHeight) + 8;

/// Exact FlClash native floating bottom sheet scaffold (matching Screenshot 1):
/// Uses [ui.PrismScaffold] inside [ui.showSheet] / [ui.NestedPagedSheet] so
/// [ui.SnapSheetRoute] floats it with rounded superellipse corners, centered
/// drag handle, circular glass `[×]` or `[<]` on the left, centered title,
/// and optional FlClash glass pill / `[⋮]` menu on the right.
class FlClashSheetScaffold extends StatelessWidget {
  const FlClashSheetScaffold({
    super.key,
    required this.title,
    this.showBack = false,
    this.pillActions = const [],
    this.menuItemsBuilder,
    this.menuGlyph = ui.Glyphs.more,
    this.menuTooltip = '更多',
    this.fuseMenuInPill = false,
    this.accentAction,
    this.loading,
    this.listenable,
    this.body,
    this.children,
    this.padding,
  }) : assert(body != null || children != null);

  final String title;
  final bool showBack;
  final List<Widget> pillActions;
  final List<ui.PopupMenuItem> Function()? menuItemsBuilder;
  final ui.Glyph menuGlyph;
  final String menuTooltip;
  final bool fuseMenuInPill;
  final Widget? accentAction;
  final ValueListenable<bool>? loading;
  final Listenable? listenable;
  final Widget? body;
  final List<Widget>? children;
  final EdgeInsetsGeometry? padding;

  static final _idleLoading = ValueNotifier<bool>(false);
  static final _idleListenable = Listenable.merge(const []);

  @override
  Widget build(BuildContext context) {
    final sheet = ui.SheetProvider.of(context);
    // A Flutter sheet clips the entire nested navigator. UIKit buttons in
    // that clip can hide the Flutter title and grabber on iOS.
    final nativeToolbar = sheet?.nativePresentation == true;
    final leadingBtn = showBack
        ? GlassCircleButton(
            nativeToolbar: nativeToolbar,
            tooltip: tr("返回"),
            onPressed: () {
              dismissKeyboardFocus();
              Navigator.of(context).maybePop();
            },
            icon: ui.GlyphIcon(
              ui.Glyphs.backFor(defaultTargetPlatform),
              size: 20,
            ),
          )
        : GlassCircleButton(
            nativeToolbar: nativeToolbar,
            tooltip: tr("关闭"),
            onPressed: () {
              dismissKeyboardFocus();
              if (sheet?.nestedNavigatorPop != null) {
                sheet!.nestedNavigatorPop!();
              } else {
                Navigator.of(context).pop();
              }
            },
            icon: const ui.GlyphIcon(ui.Glyphs.close, size: 19),
          );

    final hasRight =
        pillActions.isNotEmpty ||
        menuItemsBuilder != null ||
        accentAction != null;

    final sheetBar = ui.ScaffoldBar(
      isCompact: true,
      listenable: listenable ?? _idleListenable,
      loading: _idleLoading,
      builder: (context) => ui.AppBar(
        centerTitle: true,
        toolbarHeight: ui.sheetToolbarHeight,
        clipBehavior: Clip.none,
        leading: Center(child: leadingBtn),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ui.AppTextStyle.headline.of(context),
        ),
        actions: !hasRight
            ? const []
            : [
                GlassBarActions(
                  nativeToolbar: nativeToolbar,
                  pillActions: pillActions,
                  menuItemsBuilder: menuItemsBuilder,
                  menuGlyph: menuGlyph,
                  menuTooltip: menuTooltip,
                  fuseMenuInPill: fuseMenuInPill,
                  accentAction: accentAction,
                  rightPadding: 14,
                ),
              ],
      ),
    );

    final resolvedBody =
        body ??
        Builder(
          builder: (context) {
            final bottomPad = MediaQuery.paddingOf(context).bottom;
            return SingleChildScrollView(
              primary: true,
              padding:
                  padding ??
                  EdgeInsets.fromLTRB(
                    16,
                    sheetBodyTopInset(context),
                    16,
                    bottomPad + 20,
                  ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children!,
              ),
            );
          },
        );

    return ui.PrismScaffold(bar: sheetBar, body: resolvedBody);
  }
}

/// FlClash Screenshot-1 style bento stat tile inside a floating bottom sheet
/// (large tabular value above muted label on a crisp superellipse card).
class SheetStatTile extends StatelessWidget {
  const SheetStatTile({
    super.key,
    required this.value,
    required this.label,
    this.valueColor,
    this.onPressed,
  });

  final String value;
  final String label;
  final Color? valueColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      onPressed: onPressed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: ui.AppTextStyle.title3
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: valueColor ?? cs.onSurface),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// FlClash Screenshot-1 style grouped section (title above rounded card with dividers).
class SheetSectionCard extends StatelessWidget {
  const SheetSectionCard({
    super.key,
    this.title,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
  });

  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null && title!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(
              title!,
              style: ui.AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        DashboardCard(
          radius: 22,
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

void showToast(
  BuildContext context,
  String message, {
  ui.BannerLevel level = ui.BannerLevel.info,
  bool showErrorHint = true,
}) {
  if (AppLogger.instance.active && context.mounted) AppLogger.instance.event('ui.toast', {'level': level.name, 'source': context.widget.runtimeType.toString()});
  ui.BannerHost.maybeOf(context)?.show(message, level: level);
  if (showErrorHint && level == ui.BannerLevel.error) {
    maybeShowErrorCodeDialog(context, message: message);
  }
}

void showActionToast(BuildContext context, ActionResult res) {
  showToast(
    context,
    res.message,
    level: res.ok ? ui.BannerLevel.success : ui.BannerLevel.error,
  );
}

/// Executes one router action per busy key, scoped to the calling view.
/// Always clears the key, including on errors or after the view is disposed.
Future<void> runKeyedRouterAction({
  required BuildContext context,
  required Set<String> busyKeys,
  required String key,
  required Future<ActionResult> Function() task,
  required VoidCallback onBusyChanged,
}) async {
  if (!context.mounted || !busyKeys.add(key)) return;
  try {
    onBusyChanged();
    final result = await task();
    if (context.mounted) showActionToast(context, result);
  } finally {
    busyKeys.remove(key);
    if (context.mounted) onBusyChanged();
  }
}

Future<void> copyWithToast(
  BuildContext context,
  String label,
  String value,
) async {
  if (value.isEmpty) return;
  AppLogger.instance.event('ui.copy');
  await Clipboard.setData(ClipboardData(text: value));
  if (context.mounted) {
    showToast(context, tr("已复制 {0}", [label]), level: ui.BannerLevel.success);
  }
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) => AppLogger.instance.trace('ui.confirm', () async {
  if (AppLogger.instance.active && context.mounted) AppLogger.instance.event('ui.confirmation', {'destructive': destructive, 'source': context.widget.runtimeType.toString()});
  if (IOSControl.enabled) {
    try {
      return await const MethodChannel('maofan_router/prefs')
              .invokeMethod<bool>('alert', {
                'title': title,
                'message': message,
                'confirm': confirmLabel,
                'cancel': cancelLabel ?? tr("取消"),
                'destructive': destructive,
                'dark': context.colorScheme.brightness == Brightness.dark,
              }) ==
          true;
    } on MissingPluginException {
      if (!context.mounted) return false;
    }
  }
  final res = await ui.showFloatingDialog<bool>(
    context: context,
    child: ui.AlertDialog(
      title: title,
      destructive: destructive,
      actions: [
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel ?? tr("取消")),
        ),
        ui.TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
      child: Text(message),
    ),
  );
  return res == true;
});

/// Fast single-pass 2-column Bento row (avoids expensive IntrinsicHeight double layout).
class BentoTwoColumn extends StatelessWidget {
  const BentoTwoColumn({
    super.key,
    required this.left,
    required this.right,
    this.gap = 12,
  });

  final Widget left;
  final Widget right;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    if (scale > 1.35) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: gap,
        children: [left, right],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: gap,
      children: [
        Expanded(child: left),
        Expanded(child: right),
      ],
    );
  }
}

/// Compact pill progress bar that smoothly fills to [fraction] in [color].
class MiniMetricBar extends StatelessWidget {
  const MiniMetricBar({
    super.key,
    required this.fraction,
    this.color,
    this.height = 6,
  });

  final double fraction;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final fill = color ?? cs.primary;
    final clamped = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0;
    return ClipRSuperellipse(
      borderRadius: ui.AppRadius.full,
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: ui.SurfaceLevel.inset.colorOf(cs)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: clamped <= 0 ? 0 : math.max(0.03, clamped),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: ui.AppShape.full,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SheetFieldLabel extends StatelessWidget {
  const SheetFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(
        text,
        style: ui.AppTextStyle.footnote
            .of(context, emphasized: true)
            .copyWith(color: context.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// FlClash-authentic bouncing 3-shape page loader (`ui.ActivityIndicator.page`)
/// used across Home, Connections, Wireless, and Config loading states.
class DashboardSkeletonList extends StatelessWidget {
  const DashboardSkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(child: ui.ActivityIndicator.page());
  }
}

/// Top-edge ambient theme gradient fading progressively lighter downward from
/// the very top of the screen (y = 0, behind status bar & floating bar),
/// automatically adapting to the active seed color and light/dark/OLED mode.
class TopThemeGradient extends StatelessWidget {
  const TopThemeGradient({super.key, this.height = 240});

  final double height;

  /// Top-most opacity of the seed tint at y = 0.
  static double topAlphaFor(ui.ColorScheme cs) =>
      cs.brightness == Brightness.dark ? 0.22 : 0.15;

  /// Exact composited color at y = 0, used by [ui.FloatingHeader] so the
  /// translucent header scrim blends seamlessly with [TopThemeGradient].
  static Color headerScrimColor(ui.ColorScheme cs) {
    final pageBg = ui.SurfaceLevel.page.colorOf(cs);
    return Color.alphaBlend(
      cs.primary.withValues(alpha: topAlphaFor(cs)),
      pageBg,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;
    final colors = [
      for (final weight in const [1.0, 0.65, 0.3, 0.08, 0.0])
        cs.primary.withValues(alpha: topAlphaFor(cs) * weight),
    ];

    return IgnorePointer(
      child: SizedBox(
        height: topInset + height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.26, 0.56, 0.82, 1.0],
              colors: colors,
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps a full-page body with [TopThemeGradient] anchored behind it at the top.
class ThemeGradientBackground extends StatelessWidget {
  const ThemeGradientBackground({
    super.key,
    required this.child,
    this.gradientHeight = 240,
  });

  final Widget child;
  final double gradientHeight;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: TopThemeGradient(height: gradientHeight),
        ),
        child,
      ],
    );
  }
}

/// Toggles the dock after a vertical drag has travelled far enough. Scroll
/// corrections, programmatic jumps and ballistic motion do not change it.
class DockScrollCollapseController extends ValueNotifier<bool> {
  DockScrollCollapseController() : super(false);

  static const double _triggerDistance = 16.0;
  double _accumulatedDelta = 0.0;

  void expand() {
    _accumulatedDelta = 0.0;
    if (value) value = false;
  }

  bool handleScrollNotification(ScrollNotification notification) {
    if (IOSControl.enabled) return false;
    final metrics = notification.metrics;
    if (metrics.axisDirection != AxisDirection.down) return false;
    if (notification is ScrollStartNotification) _accumulatedDelta = 0;
    if (notification is! ScrollUpdateNotification ||
        notification.dragDetails == null) {
      return false;
    }
    final reportedDelta = notification.scrollDelta ?? 0;
    final delta =
        metrics.pixels.clamp(metrics.minScrollExtent, metrics.maxScrollExtent) -
        (metrics.pixels - reportedDelta).clamp(
          metrics.minScrollExtent,
          metrics.maxScrollExtent,
        );
    if (delta == 0) return false;
    if (delta < 0 && metrics.extentBefore <= 8) {
      expand();
      return false;
    }
    final shouldCollapse = delta > 0;
    if (shouldCollapse == value) {
      _accumulatedDelta = 0;
      return false;
    }
    _accumulatedDelta += delta.abs();
    if (_accumulatedDelta >= _triggerDistance) {
      _accumulatedDelta = 0;
      value = shouldCollapse;
    }
    return false;
  }
}

class MaofanMissingBanner extends StatelessWidget {
  const MaofanMissingBanner({super.key, required this.store});

  final RouterStore store;
  static const installCommand = MaofanReleaseInfo.defaultInstallCmd;
  static const directCommand = MaofanReleaseInfo.directInstallCmd;

  Future<void> _showInstallCommandDialog(BuildContext context) {
    final cs = context.colorScheme;
    return ui.showFloatingDialog<void>(
      context: context,
      child: ui.AlertDialog(
        title: tr("路由器未安装 MaoFan"),
        actions: [
          ui.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr("关闭")),
          ),
          ui.TextButton(
            onPressed: () async {
              await copyWithToast(context, tr("MaoFan 安装命令"), installCommand);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(tr("复制安装命令")),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(
              tr("当前使用 OpenWrt 原生接口。终端管理、实时连接和 NAT 探测需要 MaoFan。如需启用，可在路由器 SSH 终端中执行安装命令。"),
              style: ui.AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant, height: 1.45),
            ),
            DashboardBlock(
              radius: 14,
              padding: const EdgeInsets.all(10),
              onPressed: () =>
                  copyWithToast(context, tr("国内镜像安装命令"), installCommand),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    tr("国内镜像推荐命令（点击复制）"),
                    style: ui.AppTextStyle.caption2
                        .of(context, emphasized: true)
                        .copyWith(color: cs.primary),
                  ),
                  Text(
                    installCommand,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(fontFamily: 'monospace', height: 1.35),
                  ),
                ],
              ),
            ),
            DashboardBlock(
              radius: 14,
              padding: const EdgeInsets.all(10),
              onPressed: () =>
                  copyWithToast(context, tr("GitHub 直连命令"), directCommand),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    tr("GitHub 直连命令（点击复制）"),
                    style: ui.AppTextStyle.caption2
                        .of(context, emphasized: true)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                  Text(
                    directCommand,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(fontFamily: 'monospace', height: 1.35),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      fill: cs.primaryContainer,
      onPressed: () => _showInstallCommandDialog(context),
      child: Row(
        spacing: 10,
        children: [
          ui.GlyphIcon(AppIcons.router, size: 20, color: cs.onPrimaryContainer),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  tr("未检测到 MaoFan"),
                  style: ui.AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onPrimaryContainer),
                ),
                Text(
                  tr("部分功能不可用，点击查看安装方式"),
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onPrimaryContainer),
                ),
              ],
            ),
          ),
          ui.IconButton(
            tooltip: tr("不再提醒"),
            onPressed: store.dismissMaofanNotice,
            icon: ui.GlyphIcon(
              ui.Glyphs.close,
              size: 18,
              color: cs.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable 2-column RX / TX traffic counter strip shared by Network Interfaces
/// and Physical Ports pages.
class TrafficCountersRow extends StatelessWidget {
  const TrafficCountersRow({
    super.key,
    required this.stats,
    this.rxRateBps,
    this.txRateBps,
    this.compact = false,
  });

  final NetworkDeviceStats stats;
  final double? rxRateBps;
  final double? txRateBps;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return BentoTwoColumn(
      gap: 8,
      left: _TrafficDirectionBlock(
        label: tr("接收 RX"),
        glyph: AppIcons.arrowDown,
        accent: cs.primary,
        bytes: stats.rxBytes,
        packets: stats.rxPackets,
        issues: stats.rxIssues,
        rateBps: rxRateBps,
        compact: compact,
      ),
      right: _TrafficDirectionBlock(
        label: tr("发送 TX"),
        glyph: AppIcons.arrowUp,
        accent: cs.success,
        bytes: stats.txBytes,
        packets: stats.txPackets,
        issues: stats.txIssues,
        rateBps: txRateBps,
        compact: compact,
      ),
    );
  }
}

class _TrafficDirectionBlock extends StatelessWidget {
  const _TrafficDirectionBlock({
    required this.label,
    required this.glyph,
    required this.accent,
    required this.bytes,
    required this.packets,
    required this.issues,
    required this.rateBps,
    required this.compact,
  });

  final String label;
  final ui.Glyph glyph;
  final Color accent;
  final int bytes;
  final int packets;
  final int issues;
  final double? rateBps;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final subParts = <String>[
      if (packets > 0 || bytes > 0) tr("{0} 包", [FormatUtils.formatCompactCount(packets)]),
      if (rateBps != null && rateBps! >= 1) FormatUtils.formatRate(rateBps),
    ];
    return DashboardBlock(
      radius: compact ? 14 : 16,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 11 : 12,
        vertical: compact ? 8 : 9,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: compact ? 2 : 3,
        children: [
          Row(
            spacing: 4,
            children: [
              ui.GlyphIcon(glyph, size: 13, color: accent),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              if (issues > 0)
                Text(
                  tr("异常 {0}", [FormatUtils.formatCompactCount(issues)]),
                  style: ui.AppTextStyle.caption2
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(color: cs.warning),
                ),
            ],
          ),
          Text(
            FormatUtils.formatBytes(bytes),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (compact
                    ? ui.AppTextStyle.subheadline
                    : ui.AppTextStyle.headline)
                .of(context, emphasized: true)
                .toTabular,
          ),
          if (subParts.isNotEmpty)
            Text(
              subParts.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.AppTextStyle.caption2
                  .of(context)
                  .toTabular
                  .copyWith(color: cs.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// Standard label + optional subtitle + trailing [ui.Switch] row for settings sheets.
class SettingsToggleRow extends StatelessWidget {
  const SettingsToggleRow({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(label, style: ui.AppTextStyle.subheadline.of(context)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(
                    subtitle!,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          ui.Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
