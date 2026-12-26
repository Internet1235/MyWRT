import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import 'package:maofan_router/ui/language.dart';

/// FlClash-authentic dual-series live traffic chart powered directly by
/// Prism UI's smooth Gaussian-blurred [ui.LineChart].
class DualTrafficChart extends StatelessWidget {
  const DualTrafficChart({
    super.key,
    required this.rxValues,
    required this.txValues,
    required this.revision,
    this.capacity = 60,
    this.height = 132,
    this.downloadColor,
    this.uploadColor,
  });

  final List<double> rxValues;
  final List<double> txValues;
  final int revision;
  final int capacity;
  final double height;
  final Color? downloadColor;
  final Color? uploadColor;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final downColor = downloadColor ?? cs.primary;
    final upColor = uploadColor ?? cs.success;
    var peak = 1024.0 * 64; // 64 KB/s minimum floor so idle jitter stays low
    for (final v in rxValues) {
      if (v > peak) peak = v;
    }
    for (final v in txValues) {
      if (v > peak) peak = v;
    }
    final scale = peak * 1.15;

    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _GridGuidePainter(
                lineColor: cs.outlineVariant.withValues(alpha: 0.45),
                peakLabel: FormatUtils.formatRate(scale),
                midLabel: FormatUtils.formatRate(scale / 2),
                labelStyle: ui.AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(color: cs.onSurfaceVariant.opacity60),
              ),
            ),
            ui.LineChart(
              values: rxValues,
              revision: revision,
              capacity: capacity,
              minScale: scale,
              color: downColor,
              baselineRatio: 0.92,
            ),
            ui.LineChart(
              values: txValues,
              revision: revision,
              capacity: capacity,
              minScale: scale,
              color: upColor.withValues(alpha: 0.85),
              baselineRatio: 0.92,
            ),
          ],
        ),
      ),
    );
  }
}

class _GridGuidePainter extends CustomPainter {
  const _GridGuidePainter({
    required this.lineColor,
    required this.peakLabel,
    required this.midLabel,
    required this.labelStyle,
  });

  final Color lineColor;
  final String peakLabel;
  final String midLabel;
  final TextStyle labelStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8;
    for (final frac in const [0.18, 0.55, 0.92]) {
      final y = size.height * frac;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    _drawLabel(canvas, peakLabel, Offset(2, size.height * 0.18 - 14));
    _drawLabel(canvas, midLabel, Offset(2, size.height * 0.55 - 14));
  }

  void _drawLabel(Canvas canvas, String text, Offset offset) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(canvas, Offset(offset.dx, math.max(0, offset.dy)));
  }

  @override
  bool shouldRepaint(_GridGuidePainter old) =>
      old.lineColor != lineColor ||
      old.peakLabel != peakLabel ||
      old.midLabel != midLabel ||
      old.labelStyle != labelStyle;
}

/// Superellipse-capped paired bar chart for MaoFan's 24h & 7-day traffic views.
class DualBarChart extends StatelessWidget {
  const DualBarChart({
    super.key,
    required this.buckets,
    required this.labels,
    this.highlightIndex,
    this.height = 132,
  });

  final List<ByteTotals> buckets;
  final List<String> labels;
  final int? highlightIndex;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    if (buckets.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            tr("暂无统计数据"),
            style: ui.AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }
    var maxTotal = 1;
    for (final b in buckets) {
      if (b.total > maxTotal) maxTotal = b.total;
    }
    final step = buckets.length > 12 ? 4 : 1;

    return RepaintBoundary(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: buckets.length > 12 ? 3 : 8,
                children: [
                  for (var i = 0; i < buckets.length; i++)
                    Expanded(
                      child: _BarColumn(
                        rx: buckets[i].rx,
                        tx: buckets[i].tx,
                        maxTotal: maxTotal,
                        rxColor: cs.primary,
                        txColor: cs.success,
                        trackColor: ui.SurfaceLevel.inset.colorOf(cs),
                        highlighted: highlightIndex == i,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (var i = 0; i < buckets.length; i++)
                  Expanded(
                    child: Text(
                      (i % step == 0 || i == buckets.length - 1) &&
                              i < labels.length
                          ? labels[i]
                          : '',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .toTabular
                          .copyWith(
                            color: highlightIndex == i
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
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

class _BarColumn extends StatelessWidget {
  const _BarColumn({
    required this.rx,
    required this.tx,
    required this.maxTotal,
    required this.rxColor,
    required this.txColor,
    required this.trackColor,
    required this.highlighted,
  });

  final int rx;
  final int tx;
  final int maxTotal;
  final Color rxColor;
  final Color txColor;
  final Color trackColor;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final total = rx + tx;
    final frac = total <= 0 ? 0.0 : (total / maxTotal).clamp(0.06, 1.0);
    final txShare = total <= 0 ? 0.0 : (tx / total).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (_, constraints) {
        final h = constraints.maxHeight;
        final barH = h * frac;
        final txH = barH * txShare;
        final rxH = math.max(0.0, barH - txH);
        return Align(
          alignment: Alignment.bottomCenter,
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: double.infinity,
              height: h,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Container(
                    width: double.infinity,
                    height: 3,
                    color: trackColor,
                  ),
                  if (barH > 0)
                    Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (txH > 0.5)
                          Container(
                            height: txH,
                            color: highlighted
                                ? txColor
                                : txColor.withValues(alpha: 0.78),
                          ),
                        if (rxH > 0.5)
                          Container(
                            height: rxH,
                            color: highlighted
                                ? rxColor
                                : rxColor.withValues(alpha: 0.85),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact inline sparkline for each active device row.
class MiniSparkline extends StatelessWidget {
  const MiniSparkline({
    super.key,
    required this.points,
    this.width = 56,
    this.height = 22,
  });

  final List<RatePair> points;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _SparklinePainter(
          points: points,
          color: cs.primary,
          baseline: cs.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({
    required this.points,
    required this.color,
    required this.baseline,
  });

  final List<RatePair> points;
  final Color color;
  final Color baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final basePaint = Paint()
      ..color = baseline
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      basePaint,
    );
    if (points.length < 2) return;

    var maxVal = 1024.0;
    for (final p in points) {
      final sum = p.rx + p.tx;
      if (sum > maxVal) maxVal = sum;
    }

    final path = Path();
    final step = size.width / (points.length - 1);
    for (var i = 0; i < points.length; i++) {
      final x = i * step;
      final norm = ((points[i].rx + points[i].tx) / maxVal).clamp(0.0, 1.0);
      final y = size.height - 2 - norm * (size.height - 4);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) {
    if (old.color != color || old.baseline != baseline) return true;
    if (identical(old.points, points)) return false;
    if (old.points.length != points.length) return true;
    for (var i = 0; i < points.length; i++) {
      if (old.points[i].rx != points[i].rx ||
          old.points[i].tx != points[i].tx) {
        return true;
      }
    }
    return false;
  }
}

/// 6-segment MaoFan / FlClash style CPU usage pill meter.
class SegmentMeter extends StatelessWidget {
  const SegmentMeter({
    super.key,
    required this.percent,
    this.segments = 6,
    this.activeColor,
  });

  final double percent;
  final int segments;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final filled = ((percent.clamp(0, 100) / 100) * segments).round();
    final color =
        activeColor ??
        (percent >= 85
            ? cs.error
            : percent >= 65
            ? cs.warning
            : cs.primary);
    final track = ui.SurfaceLevel.inset.colorOf(cs);
    return Row(
      spacing: 4,
      children: [
        for (var i = 0; i < segments; i++)
          Expanded(
            child: Container(
              height: 6,
              decoration: ShapeDecoration(
                color: i < filled ? color : track,
                shape: ui.AppShape.full,
              ),
            ),
          ),
      ],
    );
  }
}
