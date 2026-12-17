import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'network_view.dart';
import 'openwrt_config_pages.dart';

/// Compact port tile shared by the Home "网口与加速" card and hardware overview sheet.
class PortStatusTile extends StatelessWidget {
  const PortStatusTile({
    super.key,
    required this.port,
    this.radius = 15,
    this.onPressed,
  });

  final PortInfo port;
  final double radius;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final up = port.up;
    final fg = up
        ? (port.isWan ? cs.onPrimaryContainer : cs.onSuccessContainer)
        : cs.onSurface;
    final subFg = up
        ? (port.isWan ? cs.onPrimaryContainer : cs.onSuccessContainer)
            .withValues(alpha: 0.84)
        : cs.onSurfaceVariant;
    final fill = up
        ? (port.isWan ? cs.primaryContainer : cs.successContainer)
        : ui.SurfaceLevel.block.colorOf(cs);
    final dotColor = up
        ? (port.isWan ? cs.primary : cs.success)
        : cs.outlineVariant;

    return DashboardBlock(
      radius: radius,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      fill: fill,
      onPressed: onPressed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ui.GlyphIcon(
                port.isUsb ? AppIcons.usb : AppIcons.ethernet,
                size: 15,
                color: up ? fg : cs.onSurfaceVariant,
              ),
              Container(
                width: 6.5,
                height: 6.5,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          Text(
            port.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: fg),
          ),
          Text(
            up ? FormatUtils.formatPortSpeed(port) : (port.isUsb ? '空闲' : '未插线'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.AppTextStyle.caption2
                .of(context)
                .toTabular
                .copyWith(color: subFg),
          ),
        ],
      ),
    );
  }
}

/// Opens the router hardware specification sheet (CPU, memory, thermals,
/// reboot, and a shortcut into the full [PortsPage]).
Future<void> showHardwareInfoSheet(BuildContext context, RouterStore store) {
  dismissKeyboardFocus();
  final rootNav = Navigator.of(context);
  return ui.showSheet<void>(
    context: context,
    builder: (sheetCtx) => ListenableBuilder(
      listenable: store.snapshotRevision,
      builder: (context, _) {
        final cs = context.colorScheme;
        final snap = store.snapshot;
        if (snap == null) return const SizedBox.shrink();
        final allPorts = [...snap.ports, ...snap.usbPorts];
        final cpuTemp = snap.temperatures.cpu;
        final cong = FormatUtils.describeCongestion(snap.features.congestion);
        return FlClashSheetScaffold(
          title: snap.board.model,
          loading: store.busyNotifier,
          accentAction: ui.ElasticPress(
            child: ui.PressSurface(
              fill: cs.destructive,
              shape: ui.AppShape.full,
              onPressed: () async {
                final confirmed = await showConfirmDialog(
                  context,
                  title: '确认重启路由器',
                  message: '路由器将断开所有设备连接并重新启动，确定现在重启吗？',
                  confirmLabel: '确认重启',
                  destructive: true,
                );
                if (!confirmed || !context.mounted) return;
                final res = await store.rebootRouter();
                if (context.mounted) showActionToast(context, res);
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.power,
                      size: 16,
                      color: Color(0xFFFFFFFF),
                    ),
                    Text(
                      '重启',
                      style: TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          children: [
            BentoTwoColumn(
              gap: 10,
              left: SheetStatTile(
                value: snap.cpuCores != null ? '${snap.cpuCores} 核' : '--',
                label: snap.cpuFreqMhz != null
                    ? '${snap.cpuFreqMhz} MHz'
                    : '处理器',
              ),
              right: SheetStatTile(
                value: cpuTemp != null ? '${cpuTemp.toStringAsFixed(1)}°C' : '--',
                label: 'CPU 温度',
                valueColor: cpuTemp != null && cpuTemp >= 75 ? cs.warning : null,
              ),
            ),
            const SizedBox(height: 10),
            BentoTwoColumn(
              gap: 10,
              left: SheetStatTile(
                value: '${snap.memory.percent.toStringAsFixed(0)}%',
                label:
                    '内存 ${FormatUtils.formatBytes(snap.memory.used)} / ${FormatUtils.formatBytes(snap.memory.total)}',
              ),
              right: SheetStatTile(
                value:
                    '${snap.ports.where((p) => p.up).length}/${snap.ports.length}',
                label: '网口连通',
                valueColor: cs.success,
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  rootNav.push(
                    ui.CardPageRoute<void>(
                      builder: (_) => PortsPage(store: store),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SheetSectionCard(
              title: '系统与加速',
              children: [
                KeyValueRow(label: '固件版本', value: snap.board.release),
                const ui.Divider(height: 1),
                KeyValueRow(
                  label: '运行时长',
                  value: FormatUtils.formatUptime(snap.uptime),
                ),
                if (snap.storage != null) ...[
                  const ui.Divider(height: 1),
                  KeyValueRow(
                    label: '闪存空间',
                    value:
                        '${FormatUtils.formatBytes(snap.storage!.usedBytes)} / ${FormatUtils.formatBytes(snap.storage!.totalBytes)}',
                  ),
                ],
                const ui.Divider(height: 1),
                KeyValueRow(label: '流量加速', value: snap.features.offload.label),
                const ui.Divider(height: 1),
                KeyValueRow(label: '拥塞控制', value: cong.label),
                const ui.Divider(height: 1),
                KeyValueRow(
                  label: 'FullCone NAT',
                  value: snap.features.fullcone.enabled ? '已开启' : '未开启',
                ),
              ],
            ),
            if (snap.temperatures.wifiDetails.isNotEmpty) ...[
              const SizedBox(height: 16),
              SheetSectionCard(
                title: '温度传感器',
                padding: const EdgeInsets.all(14),
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (cpuTemp != null)
                        StatusPill(
                          label: 'CPU ${cpuTemp.toStringAsFixed(1)}°C',
                          tone: cpuTemp >= 75
                              ? StatusTone.warning
                              : StatusTone.success,
                        ),
                      for (final t in snap.temperatures.wifiDetails)
                        StatusPill(
                          label: '${t.band} ${t.temp.toStringAsFixed(1)}°C',
                          tone: t.temp >= 75
                              ? StatusTone.warning
                              : StatusTone.muted,
                        ),
                    ],
                  ),
                ],
              ),
            ],
            if (allPorts.isNotEmpty) ...[
              const SizedBox(height: 16),
              SheetSectionCard(
                title: '物理端口',
                padding: const EdgeInsets.all(14),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in allPorts)
                        SizedBox(width: 96, child: PortStatusTile(port: p)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ui.TonalButton(
                    label: '查看网口与加速详情',
                    glyph: AppIcons.ethernet,
                    size: ui.TonalButtonSize.section,
                    onPressed: () {
                      Navigator.of(sheetCtx).pop();
                      rootNav.push(
                        ui.CardPageRoute<void>(
                          builder: (_) => PortsPage(store: store),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ],
        );
      },
    ),
  );
}

enum _PortFilter { all, up, down }

/// Redesigned full-page view for physical Ethernet/SFP+/USB ports and hardware
/// acceleration flags (opened from Home's "网口与加速" card).
class PortsPage extends StatefulWidget {
  const PortsPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<PortsPage> createState() => _PortsPageState();
}

class _PortsPageState extends State<PortsPage> with WidgetsBindingObserver {
  String? _selectedPortKey;
  final Set<String> _expandedKeys = {};
  _PortFilter _filter = _PortFilter.all;
  Timer? _pollTimer;
  DateTime? _lastSampleAt;
  final Map<String, ({int rx, int tx})> _prevBytes = {};
  final Map<String, ({double rx, double tx})> _liveRates = {};
  late final Listenable _viewListenable = Listenable.merge([
    widget.store.snapshotRevision,
    widget.store.networkRevision,
  ]);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recordSample(widget.store.deviceStatuses);
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      unawaited(_refresh());
      _startPolling();
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) unawaited(_refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _pollTimer?.cancel();
      _pollTimer = null;
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_refresh());
      _startPolling();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool showIndicator = false}) async {
    await widget.store.refreshInterfacesAndDevices(
      showIndicator: showIndicator,
    );
    if (showIndicator) {
      await widget.store.refreshSnapshot(includeHistory: false);
    }
    if (!mounted) return;
    _recordSample(widget.store.deviceStatuses);
  }

  void _recordSample(Map<String, NetworkDeviceStatus> devs) {
    if (devs.isEmpty) return;
    final now = DateTime.now();
    final prevAt = _lastSampleAt;
    final dt = prevAt == null
        ? 0.0
        : now.difference(prevAt).inMilliseconds / 1000.0;
    var changed = false;
    devs.forEach((name, dev) {
      final st = dev.stats;
      if (st == null) return;
      final prev = _prevBytes[name];
      if (prev != null && dt >= 1.0 && dt <= 30.0) {
        final drx = st.rxBytes - prev.rx;
        final dtx = st.txBytes - prev.tx;
        if (drx >= 0 && dtx >= 0) {
          _liveRates[name] = (rx: drx / dt, tx: dtx / dt);
          changed = true;
        }
      }
      _prevBytes[name] = (rx: st.rxBytes, tx: st.txBytes);
    });
    _lastSampleAt = now;
    if (changed && mounted) setState(() {});
  }

  String _portKey(PortInfo p) => '${p.role}:${p.name}:${p.label}';

  void _toggleSelectFromChassis(PortInfo p) {
    unawaited(HapticFeedback.selectionClick());
    final key = _portKey(p);
    setState(() {
      if (_selectedPortKey == key) {
        _selectedPortKey = null;
        _expandedKeys.remove(key);
      } else {
        _selectedPortKey = key;
        if (!p.isUsb) _expandedKeys.add(key);
        if (!p.isUsb && _filter != _PortFilter.all) {
          if ((_filter == _PortFilter.up && !p.up) ||
              (_filter == _PortFilter.down && p.up)) {
            _filter = _PortFilter.all;
          }
        }
      }
    });
  }

  void _toggleExpand(PortInfo p) {
    unawaited(HapticFeedback.selectionClick());
    final key = _portKey(p);
    setState(() {
      if (_expandedKeys.contains(key)) {
        _expandedKeys.remove(key);
        if (_selectedPortKey == key) _selectedPortKey = null;
      } else {
        _expandedKeys.add(key);
        _selectedPortKey = key;
      }
    });
  }

  /// Resolves physical Ethernet ports from `snapshot.ports`, or synthesizes a
  /// best-effort list from `network.device status` when MaoFan is unavailable.
  List<PortInfo> _resolveEthernetPorts(
    SnapshotResponse? snap,
    Map<String, NetworkDeviceStatus> devs,
  ) {
    if (snap != null && snap.ports.isNotEmpty) return snap.ports;
    final out = <PortInfo>[];
    final names = devs.keys.where(
      (n) => RegExp(r'^(wan|lan|eth|sfp)\d*$').hasMatch(n),
    ).toList()..sort();
    for (final name in names) {
      final d = devs[name]!;
      final isWan = name.startsWith('wan');
      out.add(
        PortInfo(
          name: name,
          label: name.toUpperCase(),
          role: isWan ? 'wan' : 'lan',
          media: name.startsWith('sfp') ? 'sfp' : 'rj45',
          up: d.up && d.carrier,
          speed: d.speedMbps,
          duplex: d.duplex,
        ),
      );
    }
    return out;
  }

  String _resolveBindingLabel(
    PortInfo port,
    List<NetworkInterfaceDetail> ifaces,
    Map<String, NetworkDeviceStatus> devs,
    SnapshotResponse? snap,
  ) {
    for (final iface in ifaces) {
      if (iface.device == port.name || iface.l3Device == port.name) {
        return '${iface.name.toUpperCase()} (${iface.proto.toUpperCase()})';
      }
    }
    for (final entry in devs.entries) {
      if (entry.value.bridgeMembers.contains(port.name)) {
        for (final iface in ifaces) {
          if (iface.device == entry.key || iface.l3Device == entry.key) {
            return '${iface.name.toUpperCase()} · ${entry.key} 成员';
          }
        }
        return '${entry.key} 网桥成员';
      }
    }
    if (port.isWan && snap != null) {
      for (final w in snap.wans) {
        if (w.device == port.name) return '${w.label} (${(w.proto ?? 'WAN').toUpperCase()})';
      }
      return 'WAN 上行口';
    }
    return port.role == 'lan' ? 'LAN 局域网口' : port.role.toUpperCase();
  }

  bool _hasBoundInterface(
    PortInfo port,
    List<NetworkInterfaceDetail> ifaces,
    Map<String, NetworkDeviceStatus> devs,
  ) {
    for (final iface in ifaces) {
      if (iface.device == port.name || iface.l3Device == port.name) return true;
      final dev = devs[iface.device ?? iface.l3Device ?? ''];
      if (dev != null && dev.bridgeMembers.contains(port.name)) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: const Text('网口与加速'),
        loading: store.busyNotifier,
        pillActions: [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () => unawaited(_refresh(showIndicator: true)),
          ),
        ],
        menuItemsBuilder: () => [
          ui.PopupMenuItem(
            label: '刷新网口与统计',
            glyph: AppIcons.refresh,
            onPressed: () => unawaited(_refresh(showIndicator: true)),
          ),
          ui.PopupMenuItem(
            label: '网络接口设置',
            glyph: AppIcons.globe,
            section: const ui.PopupMenuSection(),
            onPressed: () => Navigator.of(context).push(
              ui.CardPageRoute<void>(
                builder: (_) => InterfacesPage(store: store),
              ),
            ),
          ),
          ui.PopupMenuItem(
            label: '防火墙与加速',
            glyph: AppIcons.firewall,
            onPressed: () => Navigator.of(context).push(
              ui.CardPageRoute<void>(
                builder: (_) => FirewallPage(store: store),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _viewListenable,
        builder: (context, _) {
          final snap = store.snapshot;
          final devs = store.deviceStatuses;
          final ifaces = store.interfaces;
          final ethPorts = _resolveEthernetPorts(snap, devs);
          final usbPorts = snap?.usbPorts ?? const <PortInfo>[];
          final allPorts = [...ethPorts, ...usbPorts];
          final topPad = MediaQuery.paddingOf(context).top;
          final bottomPad = MediaQuery.paddingOf(context).bottom;

          final upCount = ethPorts.where((p) => p.up).length;
          final downCount = ethPorts.length - upCount;
          final maxSpeed = ethPorts.fold<int>(
            0,
            (best, p) => (p.up && (p.speed ?? 0) > best) ? p.speed! : best,
          );
          final usbUpCount = usbPorts.where((p) => p.up).length;
          final filteredEth = switch (_filter) {
            _PortFilter.all => ethPorts,
            _PortFilter.up => ethPorts.where((p) => p.up).toList(),
            _PortFilter.down => ethPorts.where((p) => !p.up).toList(),
          };
          final totalPortBytes = ethPorts.fold<int>(
            0,
            (sum, p) => sum + (devs[p.name]?.stats?.totalBytes ?? 0),
          );

          return ListView(
            padding: EdgeInsets.fromLTRB(16, topPad + 8, 16, bottomPad + 36),
            children: [
              // 1. Visual switch chassis strip + 3-column summary
              _PortChassisCard(
                model: snap?.board.model ?? '路由器',
                ports: allPorts,
                ethUpCount: upCount,
                ethTotalCount: ethPorts.length,
                maxSpeedMbps: maxSpeed,
                usbUpCount: usbUpCount,
                usbTotalCount: usbPorts.length,
                totalPortBytes: totalPortBytes,
                selectedKey: _selectedPortKey,
                keyFor: _portKey,
                onSelect: _toggleSelectFromChassis,
              ),
              const SizedBox(height: 18),

              // 2. Ethernet ports section
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    '以太网网口',
                    style: ui.AppTextStyle.headline.of(context),
                  ),
                  if (upCount > 0 && downCount > 0) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: ui.SegmentedControl<_PortFilter>(
                        value: _filter,
                        segments: [
                          (_PortFilter.all, '全部 ${ethPorts.length}'),
                          (_PortFilter.up, '连通 $upCount'),
                          (_PortFilter.down, '空闲 $downCount'),
                        ],
                        onChanged: (v) => setState(() => _filter = v),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              if (filteredEth.isEmpty)
                DashboardCard(
                  radius: 22,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 30,
                  ),
                  child: Column(
                    spacing: 8,
                    children: [
                      ui.GlyphIcon(
                        AppIcons.ethernet,
                        size: 28,
                        color: cs.onSurfaceVariant,
                      ),
                      Text(
                        ethPorts.isEmpty
                            ? '暂未检测到物理网口信息'
                            : '当前筛选条件下无网口',
                        style: ui.AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      if (ethPorts.isEmpty && store.maofanMissing)
                        Text(
                          '安装 MaoFan 插件后可获取完整物理端口与速率详情',
                          textAlign: TextAlign.center,
                          style: ui.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                )
              else
                for (var i = 0; i < filteredEth.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  () {
                    final port = filteredEth[i];
                    final key = _portKey(port);
                    final dev = devs[port.name];
                    final directClients = (snap?.clients ?? const <ClientInfo>[])
                        .where((c) => !c.isWifi && c.device == port.name)
                        .toList();
                    return _EthernetPortDetailCard(
                      port: port,
                      deviceStatus: dev,
                      rate: _liveRates[port.name],
                      bindingLabel: _resolveBindingLabel(
                        port,
                        ifaces,
                        devs,
                        snap,
                      ),
                      hasBoundInterface: _hasBoundInterface(port, ifaces, devs),
                      directClients: directClients,
                      selected: _selectedPortKey == key,
                      expanded: _expandedKeys.contains(key),
                      onToggle: () => _toggleExpand(port),
                      onOpenInterfaces: () => Navigator.of(context).push(
                        ui.CardPageRoute<void>(
                          builder: (_) => InterfacesPage(store: store),
                        ),
                      ),
                    );
                  }(),
                ],

              // 3. USB physical ports section
              if (usbPorts.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  'USB 接口',
                  style: ui.AppTextStyle.headline.of(context),
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < usbPorts.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _UsbPortDetailCard(
                    port: usbPorts[i],
                    selected: _selectedPortKey == _portKey(usbPorts[i]),
                    onTap: () => _toggleSelectFromChassis(usbPorts[i]),
                  ),
                ],
              ],

              // 4. Hardware acceleration & forwarding features
              if (snap != null) ...[
                const SizedBox(height: 20),
                _AccelerationSection(
                  features: snap.features,
                  onOpenFirewall: () => Navigator.of(context).push(
                    ui.CardPageRoute<void>(
                      builder: (_) => FirewallPage(store: store),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _PortChassisCard extends StatelessWidget {
  const _PortChassisCard({
    required this.model,
    required this.ports,
    required this.ethUpCount,
    required this.ethTotalCount,
    required this.maxSpeedMbps,
    required this.usbUpCount,
    required this.usbTotalCount,
    required this.totalPortBytes,
    required this.selectedKey,
    required this.keyFor,
    required this.onSelect,
  });

  final String model;
  final List<PortInfo> ports;
  final int ethUpCount;
  final int ethTotalCount;
  final int maxSpeedMbps;
  final int usbUpCount;
  final int usbTotalCount;
  final int totalPortBytes;
  final String? selectedKey;
  final String Function(PortInfo) keyFor;
  final ValueChanged<PortInfo> onSelect;

  String _formatMaxSpeed() {
    if (maxSpeedMbps <= 0) return '--';
    if (maxSpeedMbps >= 10000) return '${maxSpeedMbps ~/ 1000}G';
    if (maxSpeedMbps >= 2500) {
      return '${(maxSpeedMbps / 1000).toStringAsFixed(1)}G';
    }
    if (maxSpeedMbps >= 1000) return '1G';
    return '${maxSpeedMbps}M';
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      '面板总览',
                      style: ui.AppTextStyle.headline.of(context),
                    ),
                    Text(
                      model,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: '$ethUpCount / $ethTotalCount 连通',
                tone: ethUpCount > 0 ? StatusTone.success : StatusTone.muted,
                showDot: ethUpCount > 0,
              ),
            ],
          ),
          if (ports.isNotEmpty)
            DashboardBlock(
              radius: 18,
              fill: ui.SurfaceLevel.inset.colorOf(cs),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final fitInline = ports.length <= 6 && constraints.maxWidth >= 290;
                  if (fitInline) {
                    return Row(
                      spacing: 6,
                      children: [
                        for (final p in ports)
                          Expanded(
                            child: _ChassisPortSlot(
                              port: p,
                              selected: selectedKey == keyFor(p),
                              onTap: () => onSelect(p),
                            ),
                          ),
                      ],
                    );
                  }
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        for (final p in ports)
                          SizedBox(
                            width: 60,
                            child: _ChassisPortSlot(
                              port: p,
                              selected: selectedKey == keyFor(p),
                              onTap: () => onSelect(p),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _SummaryMiniBlock(
                  label: '在线网口',
                  value: '$ethUpCount/$ethTotalCount',
                  valueColor: ethUpCount > 0 ? cs.success : null,
                ),
              ),
              Expanded(
                child: _SummaryMiniBlock(
                  label: '最高协商',
                  value: _formatMaxSpeed(),
                  valueColor: maxSpeedMbps >= 2500 ? cs.primary : null,
                ),
              ),
              Expanded(
                child: usbTotalCount > 0
                    ? _SummaryMiniBlock(
                        label: 'USB 外设',
                        value: '$usbUpCount/$usbTotalCount',
                      )
                    : _SummaryMiniBlock(
                        label: '累计收发',
                        value: totalPortBytes > 0
                            ? FormatUtils.formatBytes(totalPortBytes)
                            : '--',
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryMiniBlock extends StatelessWidget {
  const _SummaryMiniBlock({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return DashboardBlock(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.AppTextStyle.caption2
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: ui.AppTextStyle.headline
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: valueColor ?? cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChassisPortSlot extends StatelessWidget {
  const _ChassisPortSlot({
    required this.port,
    required this.selected,
    required this.onTap,
  });

  final PortInfo port;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final accent = _portAccent(cs, port);
    final bg = selected
        ? accent.withValues(alpha: 0.16)
        : (port.up ? ui.SurfaceLevel.card.colorOf(cs) : const Color(0x00000000));
    final border = selected
        ? accent
        : (port.up
              ? accent.withValues(alpha: 0.28)
              : cs.outlineVariant.withValues(alpha: 0.35));
    final speedText = port.up
        ? FormatUtils.formatPortSpeed(port)
        : '—';

    return ui.PressRegion(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: ShapeDecoration(
          color: bg,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: border, width: selected ? 1.5 : 0.9),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            _PortJackIcon(
              media: port.media,
              active: port.up,
              accent: accent,
              size: 28,
            ),
            Text(
              port.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.AppTextStyle.caption2
                  .of(context, emphasized: true)
                  .copyWith(
                    color: port.up || selected
                        ? cs.onSurface
                        : cs.onSurfaceVariant,
                  ),
            ),
            Text(
              speedText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ui.AppTextStyle.caption2
                  .of(context)
                  .toTabular
                  .copyWith(
                    fontSize: 10,
                    color: port.up ? accent : cs.onSurfaceVariant.withValues(alpha: 0.65),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EthernetPortDetailCard extends StatelessWidget {
  const _EthernetPortDetailCard({
    required this.port,
    required this.deviceStatus,
    required this.rate,
    required this.bindingLabel,
    required this.hasBoundInterface,
    required this.directClients,
    required this.selected,
    required this.expanded,
    required this.onToggle,
    required this.onOpenInterfaces,
  });

  final PortInfo port;
  final NetworkDeviceStatus? deviceStatus;
  final ({double rx, double tx})? rate;
  final String bindingLabel;
  final bool hasBoundInterface;
  final List<ClientInfo> directClients;
  final bool selected;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onOpenInterfaces;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final accent = _portAccent(cs, port);
    final stats = deviceStatus?.stats;
    final speedFull = FormatUtils.formatPortSpeedFull(port);
    final duplex = FormatUtils.formatDuplex(port.duplex ?? deviceStatus?.duplex);
    final isSfp = port.media.toLowerCase().contains('sfp');
    final mac = deviceStatus?.macAddr;
    final mtu = deviceStatus?.mtu;
    final showStats = stats != null && (port.up || stats.totalBytes > 0);
    final hasIssues = stats != null && (stats.totalErrors + stats.totalDropped) > 0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(DashboardCorner.card + 1),
          side: BorderSide(
            color: selected
                ? accent.withValues(alpha: 0.65)
                : const Color(0x00000000),
            width: selected ? 1.4 : 0.0,
          ),
        ),
      ),
      child: DashboardCard(
        padding: const EdgeInsets.all(16),
        onPressed: onToggle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 12,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: ShapeDecoration(
                    color: port.up
                        ? accent.withValues(alpha: 0.14)
                        : ui.SurfaceLevel.block.colorOf(cs),
                    shape: ui.AppShape.all(14),
                  ),
                  alignment: Alignment.center,
                  child: _PortJackIcon(
                    media: port.media,
                    active: port.up,
                    accent: accent,
                    size: 26,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          Flexible(
                            child: Text(
                              port.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.headline.of(context),
                            ),
                          ),
                          StatusPill(
                            label: isSfp ? 'SFP+' : (port.isWan ? 'WAN' : 'LAN'),
                            tone: port.isWan
                                ? StatusTone.info
                                : StatusTone.muted,
                            compact: true,
                          ),
                        ],
                      ),
                      Text(
                        '${port.name} · $bindingLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 3,
                  children: [
                    StatusPill(
                      label: port.up ? FormatUtils.formatPortSpeed(port) : '未插线',
                      tone: port.up
                          ? (port.isWan ? StatusTone.info : StatusTone.success)
                          : StatusTone.muted,
                      showDot: port.up,
                      compact: true,
                    ),
                    if (port.up && duplex != '--')
                      Text(
                        duplex,
                        style: ui.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                  ],
                ),
                AnimatedRotation(
                  turns: expanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: ui.GlyphIcon(
                    ui.Glyphs.chevronForward,
                    size: 15,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (showStats)
              TrafficCountersRow(
                stats: stats,
                rxRateBps: rate?.rx,
                txRateBps: rate?.tx,
                compact: true,
              ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 220),
              sizeCurve: Curves.easeOutCubic,
              crossFadeState: expanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox.shrink(),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    DashboardBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          KeyValueRow(
                            label: '内核设备',
                            value: port.name,
                            mono: true,
                            onTap: () =>
                                copyWithToast(context, '设备名', port.name),
                          ),
                          const ui.Divider(height: 1),
                          KeyValueRow(
                            label: '接口介质',
                            value: isSfp ? 'SFP+ 光口' : 'RJ45 电口',
                          ),
                          const ui.Divider(height: 1),
                          KeyValueRow(
                            label: '链路协商',
                            value: port.up
                                ? (duplex != '--'
                                      ? '$speedFull · $duplex'
                                      : speedFull)
                                : '未检测到链路载波',
                            mono: port.up,
                          ),
                          if (mac != null) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: 'MAC 地址',
                              value: mac,
                              mono: true,
                              onTap: () =>
                                  copyWithToast(context, 'MAC 地址', mac),
                            ),
                          ],
                          if (mtu != null && mtu > 0) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: 'MTU',
                              value: '$mtu',
                              mono: true,
                            ),
                          ],
                          const ui.Divider(height: 1),
                          KeyValueRow(label: '逻辑归属', value: bindingLabel),
                          if (stats != null) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: '数据包',
                              value:
                                  '收 ${FormatUtils.formatCompactCount(stats.rxPackets)} · 发 ${FormatUtils.formatCompactCount(stats.txPackets)}',
                              mono: true,
                            ),
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: '错误 / 丢包',
                              value:
                                  '${stats.totalErrors} 错误 · ${stats.totalDropped} 丢包',
                              mono: true,
                              trailing: hasIssues
                                  ? const StatusPill(
                                      label: '存在异常',
                                      tone: StatusTone.warning,
                                      compact: true,
                                    )
                                  : null,
                            ),
                          ],
                          if (directClients.isNotEmpty) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: '直连终端',
                              value: directClients
                                  .take(3)
                                  .map((c) => c.name)
                                  .join('、'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (hasBoundInterface)
                      ui.TonalButton(
                        label: '查看所属网络接口',
                        glyph: AppIcons.globe,
                        size: ui.TonalButtonSize.section,
                        onPressed: onOpenInterfaces,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UsbPortDetailCard extends StatelessWidget {
  const _UsbPortDetailCard({
    required this.port,
    required this.selected,
    required this.onTap,
  });

  final PortInfo port;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final accent = _portAccent(cs, port);
    final rawGen = (port.usbGen ?? '').trim();
    final genLabel = rawGen.isEmpty
        ? 'USB'
        : (rawGen.toUpperCase().startsWith('USB') ? rawGen : 'USB $rawGen');
    final specLine = [
      genLabel,
      if (port.up && (port.speed ?? 0) > 0) FormatUtils.formatPortSpeedFull(port),
      if (port.name.isNotEmpty) port.name,
    ].join(' · ');

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(DashboardCorner.card + 1),
          side: BorderSide(
            color: selected
                ? accent.withValues(alpha: 0.65)
                : const Color(0x00000000),
            width: selected ? 1.4 : 0.0,
          ),
        ),
      ),
      child: DashboardCard(
        padding: const EdgeInsets.all(16),
        onPressed: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 12,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: ShapeDecoration(
                    color: port.up
                        ? accent.withValues(alpha: 0.14)
                        : ui.SurfaceLevel.block.colorOf(cs),
                    shape: ui.AppShape.all(14),
                  ),
                  alignment: Alignment.center,
                  child: _PortJackIcon(
                    media: 'usb',
                    active: port.up,
                    accent: accent,
                    size: 26,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        port.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.headline.of(context),
                      ),
                      Text(
                        specLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: port.up ? '已接入' : '空闲',
                  tone: port.up ? StatusTone.info : StatusTone.muted,
                  showDot: port.up,
                  compact: true,
                ),
              ],
            ),
            if (port.up && (port.product ?? '').trim().isNotEmpty)
              DashboardBlock(
                radius: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.usb,
                      size: 15,
                      color: accent,
                    ),
                    Expanded(
                      child: Text(
                        port.product!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ui.AppTextStyle.footnote.of(
                          context,
                          emphasized: true,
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
}

class _AccelerationSection extends StatelessWidget {
  const _AccelerationSection({
    required this.features,
    required this.onOpenFirewall,
  });

  final RouterFeatures features;
  final VoidCallback onOpenFirewall;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final offload = features.offload;
    final cong = FormatUtils.describeCongestion(features.congestion);
    final fullcone = features.fullcone;

    final offloadDesc = switch (offload.mode) {
      'hw' =>
        offload.hwFlows
            ? '硬件快速转发已接管活跃连接流（HWNAT / Flow Offload）'
            : '已启用硬件卸载，降低高带宽转发时的 CPU 占用',
      'sfe' => '已启用 Shortcut-FE 快速路径转发引擎',
      'sw' => '已启用软件流量卸载（Software Flow Offloading）',
      _ => '未开启快速转发，所有流量均经由标准内核协议栈',
    };
    final congDesc = cong.isBbr
        ? '基于带宽与 RTT 估计，高延迟或弱网吞吐更佳'
        : (cong.label == 'CUBIC'
              ? 'Linux 内核默认拥塞控制算法，常规网络表现稳定'
              : '当前内核 TCP 默认拥塞控制算法');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '硬件加速与转发',
              style: ui.AppTextStyle.headline.of(context),
            ),
            ui.TextButton(
              onPressed: onOpenFirewall,
              child: const Text('防火墙设置'),
            ),
          ],
        ),
        DashboardCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              _AccelFeatureRow(
                title: '流量加速',
                subtitle: offloadDesc,
                pillLabel: offload.enabled ? offload.label : '未开启',
                tone: offload.enabled
                    ? (offload.mode == 'hw'
                          ? StatusTone.success
                          : StatusTone.info)
                    : StatusTone.muted,
                showDot: offload.enabled,
              ),
              const ui.Divider(height: 1),
              _AccelFeatureRow(
                title: 'TCP 拥塞控制',
                subtitle: congDesc,
                pillLabel: cong.label,
                tone: toneFromKey(cong.tone),
                showDot: cong.isBbr,
              ),
              const ui.Divider(height: 1),
              _AccelFeatureRow(
                title: 'FullCone NAT',
                subtitle: fullcone.enabled
                    ? '已开启全锥型 NAT，有助于提升联机与 P2P 穿透率'
                    : '未开启，使用标准对称/受限 NAT 转换',
                pillLabel: fullcone.enabled ? '已开启' : '未开启',
                tone: fullcone.enabled ? StatusTone.success : StatusTone.muted,
                showDot: fullcone.enabled,
              ),
            ],
          ),
        ),
        if (offload.hasBypassAccel)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '提示：开启硬件加速或 SFE 后，部分高速连接会绕过内核 conntrack 统计，单设备流量可能低于实际值。',
              style: ui.AppTextStyle.caption2
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _AccelFeatureRow extends StatelessWidget {
  const _AccelFeatureRow({
    required this.title,
    required this.subtitle,
    required this.pillLabel,
    required this.tone,
    this.showDot = false,
  });

  final String title;
  final String subtitle;
  final String pillLabel;
  final StatusTone tone;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  title,
                  style: ui.AppTextStyle.subheadline.of(
                    context,
                    emphasized: true,
                  ),
                ),
                Text(
                  subtitle,
                  style: ui.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          StatusPill(
            label: pillLabel,
            tone: tone,
            showDot: showDot,
            compact: true,
          ),
        ],
      ),
    );
  }
}

Color _portAccent(ui.ColorScheme cs, PortInfo port) {
  if (!port.up) return cs.onSurfaceVariant;
  if (port.isWan) return cs.primary;
  if (port.isUsb) return const Color(0xFF0EA5E9);
  return cs.success;
}

/// Crisp geometric hardware port receptacle graphic (RJ45, SFP+, or USB).
class _PortJackIcon extends StatelessWidget {
  const _PortJackIcon({
    required this.media,
    required this.active,
    required this.accent,
    this.size = 26,
  });

  final String media;
  final bool active;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final stroke = active
        ? accent
        : cs.onSurfaceVariant.withValues(alpha: 0.55);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _PortJackPainter(
          media: media.toLowerCase(),
          active: active,
          stroke: stroke,
          pinColor: active
              ? accent.withValues(alpha: 0.85)
              : cs.outlineVariant.withValues(alpha: 0.7),
          ledColor: active ? accent : cs.outlineVariant.withValues(alpha: 0.5),
          fill: active
              ? accent.withValues(alpha: 0.10)
              : cs.surfaceContainerHighest.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

class _PortJackPainter extends CustomPainter {
  const _PortJackPainter({
    required this.media,
    required this.active,
    required this.stroke,
    required this.pinColor,
    required this.ledColor,
    required this.fill,
  });

  final String media;
  final bool active;
  final Color stroke;
  final Color pinColor;
  final Color ledColor;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokePaint = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.3, w * 0.058)
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final fillPaint = Paint()..color = fill;

    if (media == 'usb') {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.14, h * 0.28, w * 0.72, h * 0.44),
        Radius.circular(w * 0.10),
      );
      canvas
        ..drawRRect(rect, fillPaint)
        ..drawRRect(rect, strokePaint);
      // Internal USB tongue bar
      final tongue = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.25, h * 0.38, w * 0.50, h * 0.16),
        Radius.circular(w * 0.03),
      );
      canvas.drawRRect(tongue, Paint()..color = pinColor);
      return;
    }

    if (media.contains('sfp')) {
      final cage = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.12, h * 0.22, w * 0.76, h * 0.56),
        Radius.circular(w * 0.09),
      );
      canvas
        ..drawRRect(cage, fillPaint)
        ..drawRRect(cage, strokePaint);
      final leftRx = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.23, h * 0.34, w * 0.22, h * 0.32),
        Radius.circular(w * 0.04),
      );
      final rightTx = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.55, h * 0.34, w * 0.22, h * 0.32),
        Radius.circular(w * 0.04),
      );
      final inner = Paint()
        ..color = pinColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, w * 0.048);
      canvas
        ..drawRRect(leftRx, inner)
        ..drawRRect(rightTx, inner);
      canvas.drawCircle(Offset(w * 0.34, h * 0.50), w * 0.04, Paint()..color = ledColor);
      canvas.drawCircle(Offset(w * 0.66, h * 0.50), w * 0.04, Paint()..color = ledColor);
      return;
    }

    // Classic RJ45 notched receptacle with 6 visible contact pins + top corner LEDs
    final path = Path()
      ..moveTo(w * 0.14, h * 0.28)
      ..lineTo(w * 0.31, h * 0.28)
      ..lineTo(w * 0.31, h * 0.18)
      ..lineTo(w * 0.38, h * 0.18)
      ..lineTo(w * 0.38, h * 0.13)
      ..lineTo(w * 0.62, h * 0.13)
      ..lineTo(w * 0.62, h * 0.18)
      ..lineTo(w * 0.69, h * 0.18)
      ..lineTo(w * 0.69, h * 0.28)
      ..lineTo(w * 0.86, h * 0.28)
      ..lineTo(w * 0.86, h * 0.84)
      ..lineTo(w * 0.14, h * 0.84)
      ..close();
    canvas
      ..drawPath(path, fillPaint)
      ..drawPath(path, strokePaint);

    // Dual top corner link/activity LED indicators
    final ledW = w * 0.11;
    final ledH = h * 0.075;
    final ledPaint = Paint()..color = ledColor;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.15, h * 0.14, ledW, ledH),
          Radius.circular(w * 0.02),
        ),
        ledPaint,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.85 - ledW, h * 0.14, ledW, ledH),
          Radius.circular(w * 0.02),
        ),
        Paint()..color = active ? const Color(0xFFF59E0B) : ledColor,
      );

    // Bottom contact pins
    final pinPaint = Paint()
      ..color = pinColor
      ..strokeWidth = math.max(1.0, w * 0.042)
      ..strokeCap = StrokeCap.round;
    const pinCount = 6;
    for (var i = 0; i < pinCount; i++) {
      final x = w * (0.28 + i * (0.44 / (pinCount - 1)));
      canvas.drawLine(Offset(x, h * 0.67), Offset(x, h * 0.78), pinPaint);
    }
  }

  @override
  bool shouldRepaint(_PortJackPainter old) =>
      old.media != media ||
      old.active != active ||
      old.stroke != stroke ||
      old.pinColor != pinColor ||
      old.ledColor != ledColor ||
      old.fill != fill;
}
