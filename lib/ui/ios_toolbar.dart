part of 'dashboard_chrome.dart';

class _ToolbarAction {
  const _ToolbarAction({
    required this.glyph,
    required this.label,
    required this.press,
    this.fill = 0,
    this.size = 20,
    this.ink,
    this.selected = false,
    this.busy,
    this.loading = false,
  });

  final ui.Glyph glyph;
  final String? label;
  final VoidCallback? press;
  final double fill;
  final double size;
  final Color? ink;
  final bool selected;
  final ValueListenable<bool>? busy;
  final bool loading;

  static _ToolbarAction? fromWidget(Widget widget) {
    if (widget is ui.ElasticPress) return fromWidget(widget.child);
    if (widget is BarRefreshIconButton) {
      return _ToolbarAction(
        glyph: AppIcons.refresh,
        label: widget.tooltip,
        press: widget.onPressed,
        busy: widget.busy,
      );
    }
    final (icon, label, press, selected, size) = switch (widget) {
      final ui.IconButton button => (
        button.isSelected == true
            ? button.selectedIcon ?? button.icon
            : button.icon,
        button.tooltip,
        button.onPressed,
        button.isSelected == true,
        button.iconSize,
      ),
      final GlassCircleButton button => (
        button.icon,
        button.tooltip,
        button.onPressed,
        button.isSelected == true,
        null,
      ),
      _ => (null, null, null, false, null),
    };
    if (icon is ui.ActivityIndicator) {
      return _ToolbarAction(
        glyph: AppIcons.refresh,
        label: label ?? icon.semanticLabel,
        press: press,
        size: icon.size ?? 20,
        ink: icon.color,
        selected: selected,
        loading: true,
      );
    }
    if (icon is! ui.GlyphIcon) return null;
    return _ToolbarAction(
      glyph: icon.glyph,
      label: label,
      press: press,
      fill: icon.fill ?? 0,
      size: icon.size ?? size ?? 20,
      ink: icon.color,
      selected: selected,
    );
  }
}

/// One platform view per toolbar, with the same button groups as the Prism bar.
class _IOSToolbar extends StatefulWidget {
  const _IOSToolbar({
    required this.groups,
    required this.side,
    this.rightPadding = 0,
    this.menuAction,
    this.menuBuilder,
  });

  final List<List<_ToolbarAction>> groups;
  final double side;
  final double rightPadding;
  final _ToolbarAction? menuAction;
  final List<ui.PopupMenuItem> Function()? menuBuilder;

  static Widget? fromBar(GlassBarActions bar) {
    final groups = <List<_ToolbarAction>>[];
    for (final widget in [...bar.standaloneActions, ...bar.extraActions]) {
      final action = _ToolbarAction.fromWidget(widget);
      if (action == null) return null;
      groups.add([action]);
    }
    final pill = <_ToolbarAction>[];
    for (final widget in bar.pillActions) {
      final action = _ToolbarAction.fromWidget(widget);
      if (action == null) return null;
      pill.add(action);
    }
    if (pill.isNotEmpty) groups.add(pill);
    _ToolbarAction? menu;
    if (bar.menuItemsBuilder != null) {
      menu = _ToolbarAction(
        glyph: bar.menuGlyph,
        label: bar.menuTooltip,
        size: bar.size.icon,
        press: null,
      );
      if (bar.fuseMenuInPill && pill.isNotEmpty) {
        pill.add(menu);
      } else {
        groups.add([menu]);
      }
    }
    if (bar.accentAction case final widget?) {
      final action = _ToolbarAction.fromWidget(widget);
      if (action == null) return null;
      groups.add([action]);
    }
    if (groups.isEmpty) return const SizedBox.shrink();
    return _IOSToolbar(
      groups: groups,
      side: bar.size.button,
      rightPadding: bar.rightPadding,
      menuAction: menu,
      menuBuilder: bar.menuItemsBuilder,
    );
  }

  @override
  State<_IOSToolbar> createState() => _IOSToolbarState();
}

class _IOSToolbarState extends State<_IOSToolbar> {
  final _menu = IOSMenu();

  @override
  Widget build(BuildContext context) {
    final actions = widget.groups.expand((group) => group).toList();
    return IOSGlyphs(
      icons: [for (final action in actions) (action.glyph, action.fill)],
      builder: (masks) => IOSRouteControl(
        pageChrome: true,
        nativeReady: masks.every((mask) => mask != null),
        native: (context) => _native(context, actions, masks),
        inPage: (context) =>
            _preview(context, material: masks.every((mask) => mask != null)),
      ),
    );
  }

  // A still drawing travels with the page in Flutter's raster. Keep the
  // UIKit dimensions and icons so the live controls can take over in place.
  static const _gap = 8.0;

  Widget _preview(
    BuildContext context, {
    bool padded = true,
    bool material = true,
  }) {
    final colors = context.colorScheme;
    final glass = ui.LiquidGlassScope.of(context);
    final dark = colors.brightness == Brightness.dark;
    final fill = glass
        ? const Color(0xfff5f8ff).withValues(alpha: dark ? 0.16 : 0.44)
        : ui.SurfaceLevel.floatingOf(colors).colorOf(colors);
    return Padding(
      padding: EdgeInsets.only(right: padded ? widget.rightPadding : 0),
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            for (final group in widget.groups)
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: !material
                      ? const Color(0x00000000)
                      : group.length == 1 && group.first.selected
                      ? colors.primary
                      : fill,
                  shape: StadiumBorder(
                    side: glass && material
                        ? BorderSide(
                            color: colors.onSurface.withValues(alpha: 0.15),
                            width: 0.5,
                          )
                        : BorderSide.none,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final action in group)
                      SizedBox.square(
                        dimension: widget.side,
                        child: Center(
                          child: ui.GlyphIcon(
                            action.glyph,
                            size: action.size,
                            fill: action.fill,
                            color: _ink(colors, action),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Color _ink(ui.ColorScheme colors, _ToolbarAction action) =>
      action.ink ?? (action.selected ? colors.onPrimary : colors.onSurface);

  Widget _native(
    BuildContext context,
    List<_ToolbarAction> actions,
    List<Uint8List?> masks,
  ) {
    final colors = context.colorScheme;
    final inNativeSheet =
        ui.SheetProvider.of(context)?.nativePresentation == true;
    final margin = actions.length == 1 ? 0.0 : 8.0;
    final width =
        actions.length * widget.side + (widget.groups.length - 1) * _gap;
    // Give the glass room to expand without taking any space from the title.
    return Padding(
      padding: EdgeInsets.only(right: widget.rightPadding),
      child: Listener(
        // Hiding the keyboard on touch-down can move a UIKit sheet before
        // its button receives touch-up. Wait for the actual native action.
        onPointerDown: inNativeSheet ? null : (_) => dismissKeyboardFocus(),
        child: SizedBox(
          width: width,
          height: widget.side,
          child: OverflowBox(
            minWidth: width + 2 * margin,
            maxWidth: width + 2 * margin,
            minHeight: widget.side + 2 * margin,
            maxHeight: widget.side + 2 * margin,
            child: ListenableBuilder(
              listenable: Listenable.merge(
                actions.map((action) => action.busy),
              ),
              builder: (_, _) => IOSControl(
                'toolbar',
                {
                  'gap': _gap,
                  'margin': margin,
                  'side': widget.side,
                  'glass': ui.LiquidGlassScope.of(context),
                  'fill': ui.SurfaceLevel.floatingOf(colors)
                      .colorOf(colors)
                      .toARGB32(),
                  'tint': colors.primary.toARGB32(),
                  'groups': [for (final group in widget.groups) group.length],
                  'buttons': [
                    for (final (index, action) in actions.indexed)
                      {
                        'label': action.label,
                        'icon': masks[index],
                        'iconSize': action.size,
                        'selected': action.selected,
                        'ink': _ink(colors, action).toARGB32(),
                        'enabled':
                            action.press != null || action == widget.menuAction,
                        'menu': action == widget.menuAction,
                        'refresh': action.busy != null,
                        'loading': action.loading,
                        'spin': action.busy?.value ?? false,
                      },
                  ],
                },
                loadMenu: () =>
                    _menu.encodeItems(widget.menuBuilder?.call() ?? const []),
                onEvent: (event, id) {
                  if (id is! int || id < 0) return;
                  if (event == 'press' && id < actions.length) {
                    if (inNativeSheet) dismissKeyboardFocus();
                    actions[id].press?.call();
                  } else if (event == 'menu') {
                    if (inNativeSheet) dismissKeyboardFocus();
                    _menu.invoke(id);
                  }
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A plain icon button in a scrolling row. Its tap recognizer yields drags
/// to the enclosing Flutter list, unlike the fixed toolbar's eager controls.
class RowIconButton extends StatefulWidget {
  const RowIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.menuItems,
    this.onPressed,
    this.enabled = true,
  }) : assert((menuItems == null) != (onPressed == null));

  final String tooltip;
  final ui.GlyphIcon icon;
  final List<ui.PopupMenuItem> Function()? menuItems;
  final VoidCallback? onPressed;
  final bool enabled;

  @override
  State<RowIconButton> createState() => _RowIconButtonState();
}

class _RowIconButtonState extends State<RowIconButton> {
  final _menu = IOSMenu();

  @override
  Widget build(BuildContext context) {
    final items = widget.menuItems;
    final icon = widget.icon;
    if (!IOSControl.enabled) {
      Widget button(VoidCallback? press) => ui.IconButton(
        tooltip: widget.tooltip,
        icon: icon,
        onPressed: widget.enabled ? press : null,
      );
      if (items == null) return button(widget.onPressed);
      return ui.PopupAnchor(
        targetBuilder: button,
        popupBuilder: (_) => ui.PopupMenu(items: items()),
      );
    }
    final colors = context.colorScheme;
    final side = math.max(
      ui.IconButton.minimumSize,
      ui.Card.tapTargetOf(context).width,
    );
    Widget artwork(BuildContext context) => SizedBox.square(
      dimension: side,
      child: Center(
        child: ui.GlyphIcon(
          icon.glyph,
          size: icon.size ?? 24,
          fill: icon.fill,
          color: icon.color ?? colors.onSurfaceVariant,
        ),
      ),
    );
    // A covered list needs only the artwork. During zoom/slide motions, hide
    // UIKit's separate compositor layer too; otherwise it leaves rectangular
    // cutouts under row controls while Flutter transforms the card around it.
    if (ModalRoute.isCurrentOf(context) == false) return artwork(context);
    return SizedBox.square(
      dimension: side,
      child: IOSGlyphs(
        icons: [(icon.glyph, icon.fill ?? 0)],
        builder: (masks) => IOSRouteControl(
          nativeReady: masks.single != null,
          hideWhileCovered: true,
          inPage: artwork,
          native: (_) => IOSControl(
            'rowButton',
            {
              'label': widget.tooltip,
              'icon': masks.single,
              'iconSize': icon.size ?? 24,
              'ink': (icon.color ?? colors.onSurfaceVariant).toARGB32(),
              'enabled': widget.enabled,
              'menu': items != null,
            },
            loadMenu: items == null ? null : () => _menu.encodeItems(items()),
            onEvent: (event, id) {
              if (!widget.enabled) return;
              if (event == 'press') widget.onPressed?.call();
              if (event == 'menu' && id is int) _menu.invoke(id);
            },
          ),
        ),
      ),
    );
  }
}
