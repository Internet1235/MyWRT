import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/perf_utils.dart';
import 'package:maofan_router/ui/language.dart';

/// Full-size secondary screen displaying OpenWrt's 4 native `luci.getRealtimeStats`
/// telemetry channels: Load, Interface Traffic, Wireless Signal/Rate, and Conntrack.
class RealtimeStatsPage extends StatefulWidget {
  const RealtimeStatsPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<RealtimeStatsPage> createState() => _RealtimeStatsPageState();
}

class _RealtimeStatsPageState extends State<RealtimeStatsPage>
    with WidgetsBindingObserver {
  Timer? _timer;
  String? _selectedIface;
  String? _selectedWifi;
  late MergedListenable _viewListenable;

  MergedListenable _createListenable() =>
      MergedListenable([widget.store.realtimeRevision]);

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!widget.store.loadingRealtimeStats) unawaited(_refresh());
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewListenable = _createListenable();
    unawaited(_refresh());
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant RealtimeStatsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      _viewListenable.dispose();
      _viewListenable = _createListenable();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _timer?.cancel();
      _timer = null;
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
      _startTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _viewListenable.dispose();
    Future.microtask(widget.store.trimRealtimeStatsMemory);
    super.dispose();
  }

  Future<void> _refresh() {
    return widget.store.refreshRealtimeStats(
      ifaceDevice: _selectedIface,
      wirelessDevice: _selectedWifi,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        final stats = store.realtimeStats;
        final bottom = MediaQuery.paddingOf(context).bottom;
        final loadLatest = stats.loadPoints.isNotEmpty
            ? stats.loadPoints.last
            : null;
        final ifaceLatest = stats.interfacePoints.isNotEmpty
            ? stats.interfacePoints.last
            : null;
        final wifiLatest = stats.wirelessPoints.isNotEmpty
            ? stats.wirelessPoints.last
            : null;
        final connLatest = stats.conntrackPoints.isNotEmpty
            ? stats.conntrackPoints.last
            : null;

        return ui.PrismScaffold(
          backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
          topBackdrop: const TopThemeGradient(),
          bar: RouterScaffoldBar(
            title: Text(tr("实时信息")),
            showBack: true,
            loading: store.busyNotifier,
            pillActions: [
              BarRefreshIconButton(
                busy: store.busyNotifier,
                onPressed: () => unawaited(
                  store.refreshRealtimeStats(
                    ifaceDevice: _selectedIface,
                    wirelessDevice: _selectedWifi,
                    showIndicator: true,
                  ),
                ),
              ),
            ],
          ),
          body: Builder(
            builder: (bodyCtx) => ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                MediaQuery.paddingOf(bodyCtx).top + 10,
                16,
                bottom + 28,
              ),
              children: [
              if (store.realtimeStatsError != null &&
                  stats.loadPoints.isEmpty) ...[
                DashboardCard(
                  radius: 20,
                  child: Text(
                    tr("实时信息读取失败：{0}", [store.realtimeStatsError]),
                    style: ui.AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: cs.destructive),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // 1. Load
              _RealtimeCard(
                title: tr("1. 系统负载 (Load)"),
                statsRow: [
                  _MetricBadge(
                    label: tr("1 分钟"),
                    value: loadLatest != null
                        ? loadLatest.valueAt(0).toStringAsFixed(2)
                        : '--',
                    color: cs.primary,
                  ),
                  _MetricBadge(
                    label: tr("5 分钟"),
                    value: loadLatest != null
                        ? loadLatest.valueAt(1).toStringAsFixed(2)
                        : '--',
                    color: const Color(0xFF10B981),
                  ),
                  _MetricBadge(
                    label: tr("15 分钟"),
                    value: loadLatest != null
                        ? loadLatest.valueAt(2).toStringAsFixed(2)
                        : '--',
                    color: const Color(0xFFF59E0B),
                  ),
                ],
                chart: _MultiSeriesChart(
                  points: stats.loadPoints,
                  seriesIndices: const [0, 1, 2],
                  colors: [
                    cs.primary,
                    const Color(0xFF10B981),
                    const Color(0xFFF59E0B),
                  ],
                  minCeiling: 1.0,
                ),
              ),
              const SizedBox(height: 12),

              // 2. Interface traffic
              _RealtimeCard(
                title: tr("2. 接口流量 (Traffic)"),
                selector: stats.availableInterfaces.isEmpty
                    ? null
                    : _ChipSelector(
                        options: stats.availableInterfaces,
                        selected: stats.selectedInterface,
                        onSelect: (iface) {
                          setState(() => _selectedIface = iface);
                          unawaited(
                            store.refreshRealtimeStats(
                              ifaceDevice: iface,
                              wirelessDevice: _selectedWifi,
                            ),
                          );
                        },
                      ),
                statsRow: [
                  _MetricBadge(
                    label: tr("入站 RX"),
                    value: ifaceLatest != null
                        ? FormatUtils.formatRate(ifaceLatest.valueAt(0))
                        : '--',
                    color: cs.primary,
                  ),
                  _MetricBadge(
                    label: tr("出站 TX"),
                    value: ifaceLatest != null
                        ? FormatUtils.formatRate(ifaceLatest.valueAt(1))
                        : '--',
                    color: const Color(0xFF10B981),
                  ),
                  _MetricBadge(
                    label: tr("封包 RX/TX"),
                    value: ifaceLatest != null
                        ? '${ifaceLatest.valueAt(2).round()}/${ifaceLatest.valueAt(3).round()} pps'
                        : '--',
                    color: cs.onSurfaceVariant,
                  ),
                ],
                chart: _MultiSeriesChart(
                  points: stats.interfacePoints,
                  seriesIndices: const [0, 1],
                  colors: [cs.primary, const Color(0xFF10B981)],
                  minCeiling: 1024,
                ),
              ),
              const SizedBox(height: 12),

              // 3. Wireless
              _RealtimeCard(
                title: tr("3. 无线 (Wireless)"),
                selector: stats.availableWirelessDevices.isEmpty
                    ? null
                    : _ChipSelector(
                        options: stats.availableWirelessDevices,
                        selected: stats.selectedWirelessDevice,
                        onSelect: (dev) {
                          setState(() => _selectedWifi = dev);
                          unawaited(
                            store.refreshRealtimeStats(
                              ifaceDevice: _selectedIface,
                              wirelessDevice: dev,
                            ),
                          );
                        },
                      ),
                statsRow: [
                  _MetricBadge(
                    label: tr("速率"),
                    value: wifiLatest != null
                        ? '${wifiLatest.valueAt(0).toStringAsFixed(1)} Mbps'
                        : tr("暂无无线采样"),
                    color: const Color(0xFF8B5CF6),
                  ),
                  _MetricBadge(
                    label: tr("信号"),
                    value: wifiLatest != null
                        ? '${wifiLatest.valueAt(1).round()} dBm'
                        : '--',
                    color: const Color(0xFF0EA5E9),
                  ),
                  _MetricBadge(
                    label: tr("噪声"),
                    value: wifiLatest != null
                        ? '${wifiLatest.valueAt(2).round()} dBm'
                        : '--',
                    color: cs.onSurfaceVariant,
                  ),
                ],
                chart: _MultiSeriesChart(
                  points: stats.wirelessPoints,
                  seriesIndices: const [0],
                  colors: const [Color(0xFF8B5CF6)],
                  minCeiling: 100,
                ),
              ),
              const SizedBox(height: 12),

              // 4. Connections (Conntrack)
              _RealtimeCard(
                title: tr("4. 连接 (Connections)"),
                statsRow: [
                  _MetricBadge(
                    label: 'UDP',
                    value: connLatest != null
                        ? '${connLatest.valueAt(0).round()}'
                        : '--',
                    color: const Color(0xFF10B981),
                  ),
                  _MetricBadge(
                    label: 'TCP',
                    value: connLatest != null
                        ? '${connLatest.valueAt(1).round()}'
                        : '--',
                    color: cs.primary,
                  ),
                  _MetricBadge(
                    label: tr("其他"),
                    value: connLatest != null
                        ? '${connLatest.valueAt(2).round()}'
                        : '--',
                    color: const Color(0xFFF59E0B),
                  ),
                  _MetricBadge(
                    label: tr("总计"),
                    value: connLatest != null
                        ? '${connLatest.valueAt(3).round()}'
                        : '--',
                    color: cs.onSurface,
                  ),
                ],
                chart: _MultiSeriesChart(
                  points: stats.conntrackPoints,
                  seriesIndices: const [1, 0, 2],
                  colors: [
                    cs.primary,
                    const Color(0xFF10B981),
                    const Color(0xFFF59E0B),
                  ],
                  minCeiling: 32,
                ),
              ),
            ],
          ),
          ),
        );
      },
    );
  }
}

class _RealtimeCard extends StatelessWidget {
  const _RealtimeCard({
    required this.title,
    required this.statsRow,
    required this.chart,
    this.selector,
  });

  final String title;
  final List<Widget> statsRow;
  final Widget chart;
  final Widget? selector;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            children: [
              ui.GlyphIcon(AppIcons.realtimeChart, size: 17, color: cs.primary),
              Expanded(
                child: Text(
                  title,
                  style: ui.AppTextStyle.headline.of(context),
                ),
              ),
            ],
          ),
          ?selector,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: statsRow,
          ),
          SizedBox(height: 112, child: chart),
        ],
      ),
    );
  }
}

class _ChipSelector extends StatelessWidget {
  const _ChipSelector({
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 6,
        children: [
          for (final opt in options)
            GestureDetector(
              onTap: () => onSelect(opt),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: opt == selected
                      ? cs.primary.withValues(alpha: 0.18)
                      : cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                  border: opt == selected
                      ? Border.all(color: cs.primary.withValues(alpha: 0.6))
                      : null,
                ),
                child: Text(
                  opt,
                  style: ui.AppTextStyle.caption1
                      .of(context, emphasized: opt == selected)
                      .toTabular
                      .copyWith(
                        color: opt == selected
                            ? cs.primary
                            : cs.onSurfaceVariant,
                      ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MetricBadge extends StatelessWidget {
  const _MetricBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: ShapeDecoration(
        color: cs.surfaceContainerHigh,
        shape: ui.AppShape.all(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Text(
            label,
            style: ui.AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          Text(
            value,
            style: ui.AppTextStyle.footnote
                .of(context, emphasized: true)
                .toTabular
                .copyWith(color: cs.onSurface),
          ),
        ],
      ),
    );
  }
}

class _MultiSeriesChart extends StatelessWidget {
  const _MultiSeriesChart({
    required this.points,
    required this.seriesIndices,
    required this.colors,
    required this.minCeiling,
  });

  final List<RealtimeSeriesPoint> points;
  final List<int> seriesIndices;
  final List<Color> colors;
  final double minCeiling;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    if (points.length < 2) {
      return Center(
        child: Text(
          tr("等待下一周期采样..."),
          style: ui.AppTextStyle.caption1
              .of(context)
              .copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }
    return CustomPaint(
      painter: _MultiSeriesPainter(
        points: points,
        seriesIndices: seriesIndices,
        colors: colors,
        gridColor: cs.outlineVariant.withValues(alpha: 0.45),
        minCeiling: minCeiling,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _MultiSeriesPainter extends CustomPainter {
  _MultiSeriesPainter({
    required this.points,
    required this.seriesIndices,
    required this.colors,
    required this.gridColor,
    required this.minCeiling,
  });

  final List<RealtimeSeriesPoint> points;
  final List<int> seriesIndices;
  final List<Color> colors;
  final Color gridColor;
  final double minCeiling;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 3; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    var peak = minCeiling;
    for (final pt in points) {
      for (final idx in seriesIndices) {
        final v = pt.valueAt(idx);
        if (v > peak) peak = v;
      }
    }
    if (peak <= 0) peak = 1;

    final stepX = size.width / math.max(1, points.length - 1);
    for (var s = 0; s < seriesIndices.length; s++) {
      final seriesIdx = seriesIndices[s];
      final color = colors[s % colors.length];
      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final path = Path();
      final fillPath = Path();
      for (var i = 0; i < points.length; i++) {
        final x = i * stepX;
        final ratio = (points[i].valueAt(seriesIdx) / peak).clamp(0.0, 1.0);
        final y = size.height - ratio * (size.height - 6) - 3;
        if (i == 0) {
          path.moveTo(x, y);
          fillPath.moveTo(x, size.height);
          fillPath.lineTo(x, y);
        } else {
          path.lineTo(x, y);
          fillPath.lineTo(x, y);
        }
      }
      fillPath.lineTo((points.length - 1) * stepX, size.height);
      fillPath.close();

      final fillPaint = Paint()
        ..color = color.withValues(alpha: 0.11)
        ..style = PaintingStyle.fill;
      canvas.drawPath(fillPath, fillPaint);
      canvas.drawPath(path, linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MultiSeriesPainter old) {
    return old.points != points || old.minCeiling != minCeiling;
  }
}
