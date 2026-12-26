import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

/// Builds a lightweight bipartite flow graph from a flat list of conntrack
/// entries when connected to MaoFan `< 1.3.0` (which does not return `graph`).
ConnectionsGraph buildLocalConnectionsGraphFallback(
  List<ConnectionEntry> entries, {
  required String groupBy,
  required String scope,
  required String weight,
}) {
  final leftCount = <String, int>{};
  final leftBytes = <String, int>{};
  final leftName = <String, String>{};
  final leftIp = <String, String>{};
  final leftRouter = <String, bool>{};
  final rightCount = <String, int>{};
  final rightBytes = <String, int>{};
  final rightLabel = <String, String>{};
  final rightSub = <String, String>{};
  final rightFilter = <String, String>{};
  final edgeMap = <String, ({String src, String dst, String fq, int cnt, int bytes, String status})>{};

  bool isPrivate(String ip) {
    return ip.startsWith('10.') ||
        ip.startsWith('192.168.') ||
        ip.startsWith('127.') ||
        ip.startsWith('fc') ||
        ip.startsWith('fd') ||
        ip.startsWith('fe80:') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip);
  }

  for (final e in entries) {
    final priv = isPrivate(e.dstIp);
    if (scope == 'external' && priv) continue;
    final lid = e.isRouter ? '__router__' : e.srcIp;
    leftCount[lid] = (leftCount[lid] ?? 0) + 1;
    leftBytes[lid] = (leftBytes[lid] ?? 0) + e.bytes;
    leftName[lid] = e.deviceName.isNotEmpty ? e.deviceName : e.srcIp;
    leftIp[lid] = e.srcIp;
    leftRouter[lid] = e.isRouter;

    final String rKey;
    final String fq;
    if (groupBy == 'ip_port' && e.dstPort != null) {
      rKey = '${e.dstIp}:${e.dstPort}';
      fq = rKey;
    } else if (groupBy == 'subnet' && e.dstIp.contains('.')) {
      final parts = e.dstIp.split('.');
      rKey = parts.length == 4 ? '${parts.take(3).join('.')}.0/24' : e.dstIp;
      fq = parts.length == 4 ? '${parts.take(3).join('.')}.' : e.dstIp;
    } else {
      rKey = e.dstIp;
      fq = e.dstIp;
    }
    rightCount[rKey] = (rightCount[rKey] ?? 0) + 1;
    rightBytes[rKey] = (rightBytes[rKey] ?? 0) + e.bytes;
    rightLabel[rKey] = (groupBy != 'subnet' && (e.service ?? '').isNotEmpty)
        ? e.service!
        : rKey;
    rightSub[rKey] = priv ? tr("内网") : rKey;
    rightFilter[rKey] = fq;

    final ek = '$lid|$rKey';
    final prev = edgeMap[ek];
    final st = e.stateGroup == 'closing' ? 'closing' : 'established';
    edgeMap[ek] = (
      src: lid,
      dst: rKey,
      fq: fq,
      cnt: (prev?.cnt ?? 0) + 1,
      bytes: (prev?.bytes ?? 0) + e.bytes,
      status: prev?.status == 'established' ? 'established' : st,
    );
  }

  int cmpLeft(String a, String b) => weight == 'bytes'
      ? (leftBytes[b] ?? 0).compareTo(leftBytes[a] ?? 0)
      : (leftCount[b] ?? 0).compareTo(leftCount[a] ?? 0);
  int cmpRight(String a, String b) => weight == 'bytes'
      ? (rightBytes[b] ?? 0).compareTo(rightBytes[a] ?? 0)
      : (rightCount[b] ?? 0).compareTo(rightCount[a] ?? 0);

  final keptLeft = (leftCount.keys.toList()..sort(cmpLeft)).take(8).toSet();
  final keptRight = (rightCount.keys.toList()..sort(cmpRight)).take(10).toSet();

  final edges = [
    for (final entry in edgeMap.entries)
      if (keptLeft.contains(entry.value.src) &&
          keptRight.contains(entry.value.dst))
        ConnectionGraphEdge(
          id: entry.key,
          source: entry.value.src,
          target: entry.value.dst,
          targetFilterQ: entry.value.fq,
          status: entry.value.status,
          count: entry.value.cnt,
          bytes: entry.value.bytes,
        ),
  ];

  return ConnectionsGraph(
    left: [
      for (final id in keptLeft)
        ConnectionGraphLeftNode(
          id: id,
          name: leftName[id]!,
          ip: leftIp[id]!,
          isRouter: leftRouter[id] ?? false,
          count: leftCount[id]!,
          bytes: leftBytes[id]!,
        ),
    ],
    right: [
      for (final id in keptRight)
        ConnectionGraphRightNode(
          id: id,
          label: rightLabel[id]!,
          sublabel: rightSub[id]!,
          ip: id,
          filterQ: rightFilter[id]!,
          count: rightCount[id]!,
          bytes: rightBytes[id]!,
        ),
    ],
    edges: edges,
    meta: ConnectionGraphMeta(
      groupBy: groupBy,
      effectiveScope: scope,
      weight: weight,
      hasBytes: leftBytes.values.any((b) => b > 0),
      totalDevices: leftCount.length,
      totalTargets: rightCount.length,
      totalEdges: edgeMap.length,
      hiddenDevices: math.max(0, leftCount.length - keptLeft.length),
      hiddenTargets: math.max(0, rightCount.length - keptRight.length),
      fromLocalFallback: true,
    ),
  );
}

/// Interactive bipartite connection flow graph matching MaoFan v1.3.0
/// (`maofan.connections` with `view=graph|both`).
class ConnectionsFlowGraphView extends StatefulWidget {
  const ConnectionsFlowGraphView({
    super.key,
    required this.graph,
    required this.groupBy,
    required this.scope,
    required this.weight,
    required this.onGroupByChanged,
    required this.onScopeChanged,
    required this.onWeightChanged,
    required this.onInspectDevice,
    required this.onInspectTarget,
  });

  final ConnectionsGraph graph;
  final String groupBy;
  final String scope;
  final String weight;
  final ValueChanged<String> onGroupByChanged;
  final ValueChanged<String> onScopeChanged;
  final ValueChanged<String> onWeightChanged;
  final ValueChanged<String> onInspectDevice;
  final ValueChanged<String> onInspectTarget;

  @override
  State<ConnectionsFlowGraphView> createState() =>
      _ConnectionsFlowGraphViewState();
}

class _ConnectionsFlowGraphViewState extends State<ConnectionsFlowGraphView> {
  String? _focusLeftId;
  String? _focusRightId;

  String _formatMetric(int bps, int bytes, int count) {
    final g = widget.graph;
    if (widget.weight == 'rate' && g.meta.hasRate && bps > 0) {
      return FormatUtils.formatRate(bps.toDouble());
    }
    if ((widget.weight == 'bytes' || widget.weight == 'rate') && bytes > 0) {
      return FormatUtils.formatBytes(bytes);
    }
    return tr("{0} 条", [count]);
  }

  double _edgeWeight(ConnectionGraphEdge e) {
    final g = widget.graph;
    if (widget.weight == 'rate' && g.meta.hasRate) {
      return math.max(1.0, e.bps.toDouble());
    }
    if (widget.weight == 'bytes' && g.meta.hasBytes) {
      return math.max(1.0, e.bytes.toDouble());
    }
    return math.max(1.0, e.count.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final g = widget.graph;
    final left = g.left.take(10).toList();
    final compactLabels = IOSControl.enabled && appLanguage.languageCode != 'zh';
    Widget heading(Widget label) =>
        IOSControl.enabled ? Flexible(child: label) : label;
    final right = g.right.take(10).toList();
    final leftIds = {for (final n in left) n.id};
    final rightIds = {for (final n in right) n.id};
    final edges = g.edges
        .where((e) => leftIds.contains(e.source) && rightIds.contains(e.target))
        .toList();

    final focusLeft = _focusLeftId != null && leftIds.contains(_focusLeftId)
        ? _focusLeftId
        : null;
    final focusRight = _focusRightId != null && rightIds.contains(_focusRightId)
        ? _focusRightId
        : null;

    final connectedLeft = <String>{};
    final connectedRight = <String>{};
    if (focusLeft != null) {
      connectedLeft.add(focusLeft);
      for (final e in edges) {
        if (e.source == focusLeft) connectedRight.add(e.target);
      }
    } else if (focusRight != null) {
      connectedRight.add(focusRight);
      for (final e in edges) {
        if (e.target == focusRight) connectedLeft.add(e.source);
      }
    }
    final hasFocus = focusLeft != null || focusRight != null;

    const nodeH = 44.0;
    const nodeGap = 7.0;
    final maxRows = math.max(1, math.max(left.length, right.length));
    final canvasH = maxRows * nodeH + (maxRows - 1) * nodeGap;

    ConnectionGraphLeftNode? focusedLeftNode;
    if (focusLeft != null) {
      focusedLeftNode = left.firstWhere((n) => n.id == focusLeft);
    }
    ConnectionGraphRightNode? focusedRightNode;
    if (focusRight != null) {
      focusedRightNode = right.firstWhere((n) => n.id == focusRight);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        // 4 compact graph counters matching MaoFan v1.3.0
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _GraphStatPill(
                label: tr("设备"),
                value: '${g.meta.totalDevices}',
                accent: cs.primary,
              ),
            ),
            Expanded(
              child: _GraphStatPill(
                label: tr("目标"),
                value: '${g.meta.totalTargets}',
                accent: cs.success,
              ),
            ),
            Expanded(
              child: _GraphStatPill(
                label: tr("流向"),
                value: '${g.meta.totalEdges}',
                accent: cs.onSurface,
              ),
            ),
            Expanded(
              child: _GraphStatPill(
                label: tr("范围"),
                value: widget.scope == 'all' ? tr("全部") : tr("外网"),
                accent: cs.warning,
              ),
            ),
          ],
        ),

        // Compact group_by / scope / weight controls
        DashboardCard(
          radius: 22,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    flex: 3,
                    child: ui.SegmentedControl<String>(
                      value: widget.groupBy,
                      segments: [
                        ('ip', tr("按 IP")),
                        ('ip_port', tr("IP:端口")),
                        ('subnet', tr("网段")),
                      ],
                      onChanged: widget.onGroupByChanged,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: ui.SegmentedControl<String>(
                      value: widget.scope,
                      segments: [
                        ('external', tr("外网")),
                        ('all', tr("全部")),
                      ],
                      onChanged: widget.onScopeChanged,
                    ),
                  ),
                ],
              ),
              ui.SegmentedControl<String>(
                value: widget.weight,
                segments: [
                  ('rate', tr("按速率")),
                  ('bytes', tr("按流量")),
                  ('count', tr("按连接数")),
                ],
                onChanged: widget.onWeightChanged,
              ),
            ],
          ),
        ),

        // Main bipartite flow graph card
        DashboardCard(
          radius: 24,
          padding: const EdgeInsets.all(14),
          child: g.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    spacing: 8,
                    children: [
                      ui.GlyphIcon(
                        AppIcons.connections,
                        size: 26,
                        color: cs.onSurfaceVariant,
                      ),
                      Text(
                        tr("暂无可展示的连接流向"),
                        style: ui.AppTextStyle.subheadline
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        heading(
                          Text(
                            tr(compactLabels ? "LAN 设备 ({0})" : "局域网设备 ({0})", [left.length]),
                            style: ui.AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        heading(
                          Text(
                            tr(compactLabels ? "轻点聚焦" : "点击节点聚焦"),
                            style: ui.AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        heading(
                          Text(
                            tr(compactLabels ? "远端 ({0})" : "远端目标 ({0})", [right.length]),
                            style: ui.AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final colW = (constraints.maxWidth * 0.34).clamp(
                          104.0,
                          160.0,
                        );
                        final ribbonW = math.max(
                          48.0,
                          constraints.maxWidth - colW * 2,
                        );
                        final leftCenters = <String, double>{};
                        final rightCenters = <String, double>{};
                        final leftSpan =
                            left.length * nodeH + (left.length - 1) * nodeGap;
                        final rightSpan =
                            right.length * nodeH + (right.length - 1) * nodeGap;
                        final leftTop = (canvasH - leftSpan) / 2;
                        final rightTop = (canvasH - rightSpan) / 2;
                        for (var i = 0; i < left.length; i++) {
                          leftCenters[left[i].id] =
                              leftTop + i * (nodeH + nodeGap) + nodeH / 2;
                        }
                        for (var i = 0; i < right.length; i++) {
                          rightCenters[right[i].id] =
                              rightTop + i * (nodeH + nodeGap) + nodeH / 2;
                        }

                        return SizedBox(
                          height: canvasH,
                          child: Row(
                            children: [
                              SizedBox(
                                width: colW,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  spacing: nodeGap,
                                  children: [
                                    for (final n in left)
                                      _GraphNodeBox(
                                        height: nodeH,
                                        title: n.name,
                                        subtitle: _formatMetric(
                                          n.bps,
                                          n.bytes,
                                          n.count,
                                        ),
                                        accent: cs.primary,
                                        selected: focusLeft == n.id,
                                        dimmed:
                                            hasFocus &&
                                            !connectedLeft.contains(n.id),
                                        onTap: () => setState(() {
                                          _focusRightId = null;
                                          _focusLeftId = _focusLeftId == n.id
                                              ? null
                                              : n.id;
                                        }),
                                      ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: ribbonW,
                                height: canvasH,
                                child: CustomPaint(
                                  painter: _FlowRibbonPainter(
                                    edges: edges,
                                    leftY: leftCenters,
                                    rightY: rightCenters,
                                    weight: widget.weight,
                                    weightOf: _edgeWeight,
                                    focusLeft: focusLeft,
                                    focusRight: focusRight,
                                    primary: cs.primary,
                                    success: cs.success,
                                    warning: cs.warning,
                                    destructive: cs.destructive,
                                    muted: cs.outlineVariant,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: colW,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  spacing: nodeGap,
                                  children: [
                                    for (final n in right)
                                      _GraphNodeBox(
                                        height: nodeH,
                                        title: n.label,
                                        subtitle: _formatMetric(
                                          n.bps,
                                          n.bytes,
                                          n.count,
                                        ),
                                        accent: cs.success,
                                        selected: focusRight == n.id,
                                        dimmed:
                                            hasFocus &&
                                            !connectedRight.contains(n.id),
                                        alignEnd: true,
                                        onTap: () => setState(() {
                                          _focusLeftId = null;
                                          _focusRightId = _focusRightId == n.id
                                              ? null
                                              : n.id;
                                        }),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),

                    if (focusedLeftNode != null)
                      _FocusDetailBar(
                        title: focusedLeftNode.name,
                        subtitle:
                            tr("{0} · {1} 条连接 · {2}", [focusedLeftNode.ip, focusedLeftNode.count, FormatUtils.formatBytes(focusedLeftNode.bytes)]),
                        onInspect: () => widget.onInspectDevice(
                          focusedLeftNode!.isRouter
                              ? '__router__'
                              : focusedLeftNode.ip,
                        ),
                      )
                    else if (focusedRightNode != null)
                      _FocusDetailBar(
                        title: focusedRightNode.label,
                        subtitle:
                            tr("{0} · {1} 条连接 · {2}", [focusedRightNode.sublabel, focusedRightNode.count, FormatUtils.formatBytes(focusedRightNode.bytes)]),
                        onInspect: () => widget.onInspectTarget(
                          focusedRightNode!.filterQ.isNotEmpty
                              ? focusedRightNode.filterQ
                              : focusedRightNode.ip,
                        ),
                      ),

                    // Subtle legend & version hint
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _LegendDot(color: cs.primary, label: tr("下行 / 活跃")),
                        _LegendDot(color: cs.success, label: tr("上行")),
                        _LegendDot(color: cs.warning, label: tr("建连中")),
                        _LegendDot(color: cs.destructive, label: tr("关闭中")),
                        if (g.meta.hiddenDevices > 0 || g.meta.hiddenTargets > 0)
                          Text(
                            tr("已折叠 {0} 个低权重节点", [g.meta.hiddenDevices + g.meta.hiddenTargets]),
                            style: ui.AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                    if (g.meta.fromLocalFallback)
                      Text(
                        tr("提示：当前路由器为旧版 MaoFan，已基于连接列表本地聚合；升级至 MaoFan v1.3.0+ 可获实时速率流向与网段统计。"),
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _GraphStatPill extends StatelessWidget {
  const _GraphStatPill({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            label,
            style: ui.AppTextStyle.caption2
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: ui.AppTextStyle.subheadline
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _GraphNodeBox extends StatelessWidget {
  const _GraphNodeBox({
    required this.height,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.selected,
    required this.dimmed,
    this.alignEnd = false,
    required this.onTap,
  });

  final double height;
  final String title;
  final String subtitle;
  final Color accent;
  final bool selected;
  final bool dimmed;
  final bool alignEnd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressRegion(
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: dimmed ? 0.34 : 1.0,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: ShapeDecoration(
            color: selected
                ? accent.withValues(alpha: 0.16)
                : ui.SurfaceLevel.block.colorOf(cs),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(11),
              side: BorderSide(
                color: selected
                    ? accent
                    : accent.withValues(alpha: 0.22),
                width: selected ? 1.4 : 0.8,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: alignEnd
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 1,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.caption1.of(context, emphasized: true),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.caption2
                    .of(context)
                    .toTabular
                    .copyWith(fontSize: 10, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FocusDetailBar extends StatelessWidget {
  const _FocusDetailBar({
    required this.title,
    required this.subtitle,
    required this.onInspect,
  });

  final String title;
  final String subtitle;
  final VoidCallback onInspect;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardBlock(
      radius: 15,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 1,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.footnote.of(context, emphasized: true),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ui.AppTextStyle.caption2
                      .of(context)
                      .toTabular
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          ui.TonalButton(
            label: tr("看列表"),
            size: ui.TonalButtonSize.compact,
            onPressed: onInspect,
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        Text(
          label,
          style: ui.AppTextStyle.caption2
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _FlowRibbonPainter extends CustomPainter {
  const _FlowRibbonPainter({
    required this.edges,
    required this.leftY,
    required this.rightY,
    required this.weight,
    required this.weightOf,
    required this.focusLeft,
    required this.focusRight,
    required this.primary,
    required this.success,
    required this.warning,
    required this.destructive,
    required this.muted,
  });

  final List<ConnectionGraphEdge> edges;
  final Map<String, double> leftY;
  final Map<String, double> rightY;
  final String weight;
  final double Function(ConnectionGraphEdge) weightOf;
  final String? focusLeft;
  final String? focusRight;
  final Color primary;
  final Color success;
  final Color warning;
  final Color destructive;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    if (edges.isEmpty) return;
    final hasFocus = focusLeft != null || focusRight != null;
    var maxW = 1.0;
    for (final e in edges) {
      final w = weightOf(e);
      if (w > maxW) maxW = w;
    }

    final cx1 = size.width * 0.42;
    final cx2 = size.width * 0.58;

    for (final e in edges) {
      final y0 = leftY[e.source];
      final y1 = rightY[e.target];
      if (y0 == null || y1 == null) continue;
      final isFocused =
          !hasFocus || e.source == focusLeft || e.target == focusRight;
      final baseColor = switch (e.status) {
        'downloading' => primary,
        'uploading' => success,
        'connecting' => warning,
        'closing' => destructive,
        _ => primary.withValues(alpha: 0.72),
      };
      final ratio = math.sqrt((weightOf(e) / maxW).clamp(0.0, 1.0));
      final strokeW = 1.5 + ratio * 5.0;
      final alpha = isFocused ? (hasFocus ? 0.85 : 0.48) : 0.10;
      final paint = Paint()
        ..color = baseColor.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(0, y0)
        ..cubicTo(cx1, y0, cx2, y1, size.width, y1);
      canvas.drawPath(path, paint);

      if (isFocused && strokeW >= 2.2) {
        // Midpoint directional arrow chevron (left->right for outbound/upload, right->left for download)
        final mx = size.width * 0.5;
        final my = (y0 + y1) * 0.5;
        final dir = e.status == 'downloading' ? -1.0 : 1.0;
        final angle = math.atan2(y1 - y0, size.width * 0.65);
        canvas.save();
        canvas.translate(mx, my);
        canvas.rotate(angle);
        final arrow = Paint()
          ..color = baseColor.withValues(alpha: hasFocus ? 0.95 : 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        const r = 3.2;
        final ap = Path()
          ..moveTo(-dir * r, -r * 0.8)
          ..lineTo(dir * r, 0)
          ..lineTo(-dir * r, r * 0.8);
        canvas.drawPath(ap, arrow);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_FlowRibbonPainter old) =>
      old.edges != edges ||
      old.weight != weight ||
      old.focusLeft != focusLeft ||
      old.focusRight != focusRight ||
      old.primary != primary ||
      old.success != success ||
      old.warning != warning ||
      old.destructive != destructive ||
      old.muted != muted ||
      !mapEquals(old.leftY, leftY) ||
      !mapEquals(old.rightY, rightY);
}
