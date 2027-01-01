import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import 'app_icons.dart';
import 'dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

/// Shared inset hairline divider inside rounded proxy/settings section cards.
class ProxyInsetDivider extends StatelessWidget {
  const ProxyInsetDivider({super.key, this.indent = 16});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: indent),
      child: const ui.Divider(height: 1),
    );
  }
}

/// Shared FlClash-styled action row inside proxy overview cards.
class ProxyControlRow extends StatelessWidget {
  const ProxyControlRow({
    super.key,
    required this.glyph,
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.onTap,
  });

  final ui.Glyph glyph;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressSurface(
      fill: const Color(0x00000000),
      shape: ui.AppShape.all(20),
      onPressed: onTap,
      child: ui.ListRow(
        leading: Container(
          width: 34,
          height: 34,
          decoration: ShapeDecoration(
            color: ui.SurfaceLevel.block.colorOf(cs),
            shape: ui.AppShape.all(11),
          ),
          alignment: Alignment.center,
          child: ui.GlyphIcon(glyph, size: 18, color: cs.primary),
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing:
            trailing ??
            ui.GlyphIcon(
              ui.Glyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
      ),
    );
  }
}

/// Shared selected checkmark badge used on proxy node tiles & quick-option cards.
class ProxyNodeCheckBadge extends StatelessWidget {
  const ProxyNodeCheckBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      width: 20,
      height: 20,
      decoration: ShapeDecoration(color: cs.primary, shape: ui.AppShape.full),
      alignment: Alignment.center,
      child: ui.GlyphIcon(ui.Glyphs.check, size: 12, color: cs.onPrimary),
    );
  }
}

/// Compact selectable option card (e.g., "与 TCP 相同", "URLTest", "不代理 UDP").
class ProxyQuickNodeCard extends StatelessWidget {
  const ProxyQuickNodeCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final fill = selected
        ? (dark
              ? cs.primary.withValues(alpha: 0.16)
              : cs.primaryContainer.withValues(alpha: 0.50))
        : ui.SurfaceLevel.card.colorOf(cs);
    return ui.PressSurface(
      fill: fill,
      shape: ui.AppShape.all(18),
      onPressed: onTap,
      child: Container(
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: selected
                  ? cs.primary.withValues(alpha: 0.58)
                  : const Color(0x00000000),
              width: selected ? 1.2 : 0.6,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.footnote.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (selected) const ProxyNodeCheckBadge(),
          ],
        ),
      ),
    );
  }
}

/// Shared 2-column Bento proxy node tile with active highlight & latency probe.
class ProxyNodeTile extends StatelessWidget {
  const ProxyNodeTile({
    super.key,
    required this.title,
    required this.badge,
    required this.selected,
    required this.testing,
    required this.latencyMs,
    required this.onSelect,
    required this.onProbe,
  });

  final String title;
  final String badge;
  final bool selected;
  final bool testing;
  final int? latencyMs;
  final VoidCallback onSelect;
  final VoidCallback onProbe;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final fill = selected
        ? (dark
              ? cs.primary.withValues(alpha: 0.16)
              : cs.primaryContainer.withValues(alpha: 0.50))
        : ui.SurfaceLevel.card.colorOf(cs);

    final Widget delayBadge;
    if (testing) {
      delayBadge = const ui.ActivityIndicator(size: 13);
    } else if (latencyMs == null) {
      delayBadge = ui.GlyphIcon(AppIcons.bolt, size: 15, color: cs.primary);
    } else if (latencyMs! <= 0) {
      delayBadge = Text(
        tr("超时"),
        style: ui.AppTextStyle.caption2
            .of(context, emphasized: true)
            .copyWith(color: cs.destructive),
      );
    } else {
      final c = latencyMs! < 200
          ? cs.success
          : (latencyMs! < 600 ? cs.warning : cs.destructive);
      delayBadge = Text(
        '$latencyMs ms',
        style: ui.AppTextStyle.caption2
            .of(context, emphasized: true)
            .toTabular
            .copyWith(color: c),
      );
    }

    return ui.PressSurface(
      fill: fill,
      shape: ui.AppShape.all(18),
      onPressed: onSelect,
      child: Container(
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: selected
                  ? cs.primary.withValues(alpha: 0.58)
                  : const Color(0x00000000),
              width: selected ? 1.2 : 0.6,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(11, 10, 9, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              spacing: 6,
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.footnote.of(
                      context,
                      emphasized: true,
                    ),
                  ),
                ),
                if (selected) const ProxyNodeCheckBadge(),
              ],
            ),
            Row(
              spacing: 4,
              children: [
                Expanded(
                  child: Text(
                    badge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                ui.PressRegion(
                  onTap: testing ? null : onProbe,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: delayBadge,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared installed-service entry card for the Apps tab (OpenClash, PassWall,
/// HomeProxy, Network Share).
class ServiceAppEntryCard extends StatelessWidget {
  const ServiceAppEntryCard({
    super.key,
    required this.icon,
    this.iconBackground,
    required this.title,
    required this.running,
    required this.busy,
    required this.pills,
    required this.onToggle,
    required this.onRestart,
    required this.restartLabel,
    required this.openLabel,
    required this.openBuilder,
    this.showOpenWhenStopped = false,
    this.statusKnown = true,
    this.onOpen,
  });

  final Widget icon;
  final Color? iconBackground;
  final String title;
  final bool running;
  final bool busy;
  final List<Widget> pills;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRestart;
  final String restartLabel;
  final String openLabel;
  final Widget Function(BuildContext, VoidCallback) openBuilder;
  final bool showOpenWhenStopped;
  final bool statusKnown;
  final ValueChanged<VoidCallback>? onOpen;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bg =
        iconBackground ??
        (running
            ? cs.primaryContainer.withValues(alpha: 0.45)
            : ui.SurfaceLevel.block.colorOf(cs));
    return ui.OpenContainer<void>(
      transition: ui.OpenContainerTransition.zoom,
      closedShape: ui.AppShape.all(DashboardCorner.card),
      closedBuilder: (context, open) => DashboardCard(
        padding: const EdgeInsets.all(18),
        onPressed: onOpen == null ? open : () => onOpen!(open),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: ShapeDecoration(
                    color: bg,
                    shape: ui.AppShape.all(16),
                  ),
                  alignment: Alignment.center,
                  child: icon,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: ui.AppTextStyle.headline.of(context),
                          ),
                          StatusPill(
                            label: !statusKnown ? tr("状态未知") : running ? tr("运行中") : tr("已停止"),
                            tone: !statusKnown ? StatusTone.warning : running
                                ? StatusTone.success
                                : StatusTone.muted,
                            showDot: true,
                          ),
                        ],
                      ),
                      if (pills.isNotEmpty)
                        Wrap(spacing: 6, runSpacing: 4, children: pills),
                    ],
                  ),
                ),
                ui.Switch(
                  value: running,
                  onChanged: busy || !statusKnown ? null : onToggle,
                  zoomSource: true,
                ),
              ],
            ),
            if (running || showOpenWhenStopped)
              Row(
                spacing: 8,
                children: [
                  if (running)
                    Expanded(
                      child: ui.TonalButton(
                        label: busy ? tr("处理中") : restartLabel,
                        glyph: AppIcons.refresh,
                        size: ui.TonalButtonSize.section,
                        onPressed: busy || !statusKnown ? null : onRestart,
                      ),
                    ),
                  Expanded(
                    child: ui.FilledButton(
                      onPressed: onOpen == null ? open : () => onOpen!(open),
                      child: Text(openLabel),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      openBuilder: openBuilder,
    );
  }
}
