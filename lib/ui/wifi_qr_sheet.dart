import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/models.dart';
import '../data/router_store.dart';
import 'app_icons.dart';
import 'dashboard_chrome.dart';
import 'qr_code.dart';

import 'package:maofan_router/ui/language.dart';

/// Opens a FlClash-styled bottom sheet showing a scannable Wi-Fi quick-connect
/// QR code with an SSID selector across all radios/interfaces on this router.
Future<void> showWifiQrSheet(BuildContext context, RouterStore store) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    nativePresentation: true,
    builder: (_, _) => _WifiQrSheet(store: store),
  );
}

class _WifiQrEntry {
  const _WifiQrEntry({
    required this.id,
    required this.ssid,
    required this.password,
    required this.encryption,
    required this.band,
    required this.hidden,
    required this.disabled,
    required this.hasCredentials,
  });

  final String id;
  final String ssid;
  final String password;
  final String encryption;
  final String band;
  final bool hidden;
  final bool disabled;
  final bool hasCredentials;
}

class _WifiQrSheet extends StatefulWidget {
  const _WifiQrSheet({required this.store});

  final RouterStore store;

  @override
  State<_WifiQrSheet> createState() => _WifiQrSheetState();
}

class _WifiQrSheetState extends State<_WifiQrSheet> {
  String? _selectedId;
  bool _showPassword = false;
  bool _initialFetching = false;

  @override
  void initState() {
    super.initState();
    if (widget.store.wifiConfigs.isNotEmpty) return;
    _initialFetching = true;

    Future<void> load() async {
      if (!mounted) return;
      try {
        if (widget.store.wifiConfigs.isEmpty) {
          await widget.store.refreshNetwork(showIndicator: true);
        }
      } finally {
        if (mounted) setState(() => _initialFetching = false);
      }
    }

    if (IOSControl.enabled) {
      // The native route mounts while dashboard listeners are still active.
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(load()));
    } else {
      unawaited(load());
    }
  }

  List<_WifiQrEntry> _collectEntries(RouterStore store) {
    final configs = store.resolvedWifiConfigs
        .where((w) => w.ssid.trim().isNotEmpty)
        .toList();
    if (configs.isNotEmpty) {
      // Put enabled SSIDs first so the default selected QR is an active network.
      configs.sort((a, b) {
        if (a.disabled != b.disabled) return a.disabled ? 1 : -1;
        return 0;
      });
      final entries = <_WifiQrEntry>[];
      final seen = <String>{};
      for (final w in configs) {
        final key = '${w.ssid}\x00${w.key}\x00${w.encryption}\x00${w.disabled}';
        // Keep same-SSID dual-band networks collapsed unless credentials differ;
        // retain distinct band label if merged.
        if (seen.add(key)) {
          entries.add(
            _WifiQrEntry(
              id: w.ifaceSection,
              ssid: w.ssid.trim(),
              password: w.key,
              encryption: w.encryption,
              band: _shortBand(w.band),
              hidden: w.hidden,
              disabled: w.disabled,
              hasCredentials: true,
            ),
          );
        }
      }
      return entries;
    }

    // Fallback to live snapshot radios if UCI wireless hasn't loaded yet.
    final radios = store.snapshot?.radios ?? const <RadioSummary>[];
    final fallback = <_WifiQrEntry>[];
    final seenSsid = <String>{};
    for (final r in radios) {
      final ssid = r.ssid.trim();
      if (ssid.isEmpty || !seenSsid.add(ssid)) continue;
      fallback.add(
        _WifiQrEntry(
          id: 'radio_${r.device}_$ssid',
          ssid: ssid,
          password: '',
          encryption: r.encryption ?? 'none',
          band: _shortBand(r.band),
          hidden: false,
          disabled: false,
          hasCredentials: false,
        ),
      );
    }
    return fallback;
  }

  static String _shortBand(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.contains('6')) return '6G';
    if (s.contains('5')) return '5G';
    if (s.contains('2.4') || s.contains('2g')) return '2.4G';
    return raw.trim();
  }

  static String _encryptionLabel(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty || lower == 'none' || lower == 'open') {
      return tr("开放（无密码）");
    }
    if (lower.contains('sae-mixed')) return tr("WPA2/WPA3 混合");
    if (lower.contains('sae')) return 'WPA3-SAE';
    if (lower.contains('psk-mixed')) return tr("WPA/WPA2 混合");
    if (lower.contains('psk2')) return 'WPA2-PSK';
    if (lower.contains('psk')) return 'WPA-PSK';
    if (lower.contains('wep')) return 'WEP';
    return raw.toUpperCase();
  }

  bool _sharing = false;

  Widget _code(_WifiQrEntry entry) {
    final code = QrCodeView(
      data: WifiQrFormatter.buildPayload(
        ssid: entry.ssid,
        password: entry.password,
        encryption: entry.encryption,
        hidden: entry.hidden,
      ),
      size: 214,
    );
    if (defaultTargetPlatform != TargetPlatform.iOS || !entry.hasCredentials) {
      return code;
    }
    return Builder(
      builder: (anchor) => Semantics(
        label: tr("分享 Wi-Fi 二维码"),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _share(anchor, entry, code),
          child: code,
        ),
      ),
    );
  }

  Future<void> _share(
    BuildContext anchor,
    _WifiQrEntry entry,
    QrCodeView code,
  ) async {
    if (_sharing) return;
    _sharing = true;
    try {
      final confirmed = await showConfirmDialog(
        context,
        title: tr("分享 Wi-Fi 二维码"),
        message: tr("二维码包含 {0} 的连接信息，收到的人可扫码加入网络。请仅分享给信任的人。", [entry.ssid]),
        confirmLabel: tr("打开分享面板"),
      );
      if (!confirmed || !anchor.mounted) return;
      final png = await code.toPng();
      if (!anchor.mounted || ModalRoute.of(anchor)?.isCurrent != true) return;
      final box = anchor.findRenderObject() as RenderBox;
      final origin = box.localToGlobal(Offset.zero);
      await const MethodChannel('maofan_router/prefs')
          .invokeMethod<bool>('shareWifiCode', {
            'png': png,
            'title': tr('Wi-Fi 二维码'),
            'anchor': [origin.dx, origin.dy, box.size.width, box.size.height],
            'dark': anchor.colorScheme.brightness == Brightness.dark,
          });
    } on Exception {
      if (mounted) {
        showToast(context, tr("无法分享二维码"), level: ui.BannerLevel.error);
      }
    } finally {
      _sharing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    final listenable = Listenable.merge([
      store.networkRevision,
      store.snapshotRevision,
      store.busyNotifier,
    ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final entries = _collectEntries(store);
        final active = entries.isEmpty
            ? null
            : entries.firstWhere(
                (e) => e.id == _selectedId,
                orElse: () => entries.first,
              );
        final ssidCounts = <String, int>{};
        for (final e in entries) {
          ssidCounts[e.ssid] = (ssidCounts[e.ssid] ?? 0) + 1;
        }

        return FlClashSheetScaffold(
          title: tr("Wi-Fi 快速连接"),
          pillActions: [
            BarRefreshIconButton(
              busy: store.busyNotifier,
              onPressed: () =>
                  unawaited(store.refreshNetwork(showIndicator: true)),
            ),
          ],
          children: [
            if (_initialFetching && entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 56),
                child: Center(child: ui.ActivityIndicator.page()),
              )
            else if (active == null)
              DashboardCard(
                radius: 22,
                padding: const EdgeInsets.symmetric(
                  vertical: 34,
                  horizontal: 20,
                ),
                child: Column(
                  spacing: 10,
                  children: [
                    ui.GlyphIcon(
                      AppIcons.wifi,
                      size: 30,
                      color: cs.onSurfaceVariant,
                    ),
                    Text(
                      tr("未检测到可用的 Wi-Fi SSID"),
                      style: ui.AppTextStyle.subheadline.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                    Text(
                      tr("请确认路由器无线接口已启用，或点击右上角刷新重试"),
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              )
            else ...[
              // Top SSID selector across all wireless networks on this router
              if (entries.length > 1) ...[
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final item = entries[idx];
                      final selected = item.id == active.id;
                      final showBandSuffix =
                          item.band.isNotEmpty &&
                          (ssidCounts[item.ssid] ?? 0) > 1;
                      final pillLabel = showBandSuffix
                          ? '${item.ssid} (${item.band})'
                          : item.ssid;
                      return ui.PressSurface(
                        fill: selected
                            ? cs.primary
                            : ui.SurfaceLevel.card.colorOf(cs),
                        shape: ui.AppShape.full,
                        onPressed: () {
                          setState(() {
                            _selectedId = item.id;
                            _showPassword = false;
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              ui.GlyphIcon(
                                AppIcons.wifi,
                                size: 14,
                                color: selected
                                    ? cs.onPrimary
                                    : cs.onSurfaceVariant,
                              ),
                              Text(
                                pillLabel,
                                style: ui.AppTextStyle.footnote
                                    .of(context, emphasized: selected)
                                    .copyWith(
                                      color: selected
                                          ? cs.onPrimary
                                          : cs.onSurface,
                                    ),
                              ),
                              if (item.disabled)
                                Text(
                                  tr("已关"),
                                  style: ui.AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(
                                        color: selected
                                            ? cs.onPrimary.withValues(
                                                alpha: 0.8,
                                              )
                                            : cs.onSurfaceVariant,
                                      ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Main QR Code Card
              DashboardCard(
                radius: 26,
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        Flexible(
                          child: Text(
                            active.ssid,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ui.AppTextStyle.title3.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        ),
                        if (active.band.isNotEmpty)
                          StatusPill(
                            label: active.band,
                            tone: StatusTone.info,
                            compact: true,
                          ),
                        if (active.disabled)
                          StatusPill(
                            label: tr("已停用"),
                            tone: StatusTone.muted,
                            compact: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: const Color(0xFFFFFFFF),
                        shape: ui.AppShape.all(22),
                        shadows: const [
                          BoxShadow(
                            color: Color(0x14000000),
                            offset: Offset(0, 6),
                            blurRadius: 20,
                            spreadRadius: -4,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: ClipRSuperellipse(
                          borderRadius: ui.AppRadius.all(14),
                          child: _code(active),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      active.hasCredentials
                          ? tr("使用手机相机或系统 Wi-Fi 扫一扫快速连接")
                          : tr("正在读取无线密码，若无密码信息请点击右上角刷新"),
                      textAlign: TextAlign.center,
                      style: ui.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Credentials & quick copy actions
              SheetSectionCard(
                children: [
                  KeyValueRow(
                    label: tr("Wi-Fi 名称"),
                    value: active.ssid,
                    trailing: ui.GlyphIcon(
                      ui.Glyphs.copy,
                      size: 15,
                      color: cs.onSurfaceVariant,
                    ),
                    onTap: () =>
                        copyWithToast(context, tr("Wi-Fi 名称"), active.ssid),
                  ),
                  const ui.Divider(height: 1),
                  KeyValueRow(
                    label: tr("加密方式"),
                    value: _encryptionLabel(active.encryption),
                  ),
                  const ui.Divider(height: 1),
                  if (active.password.isEmpty)
                    KeyValueRow(
                      label: tr("Wi-Fi 密码"),
                      value: active.hasCredentials
                          ? tr("无密码（开放网络）")
                          : tr("未读取到密码"),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Flexible(
                            flex: 2,
                            child: Text(
                              tr("Wi-Fi 密码"),
                              style: ui.AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 3,
                            child: ui.PressRegion(
                              onTap: () => copyWithToast(
                                context,
                                tr("Wi-Fi 密码"),
                                active.password,
                              ),
                              child: Text(
                                _showPassword
                                    ? active.password
                                    : '•' * active.password.length.clamp(8, 14),
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ui.AppTextStyle.subheadline
                                    .of(context, emphasized: true)
                                    .copyWith(fontFamily: 'monospace'),
                              ),
                            ),
                          ),
                          ui.IconButton(
                            tooltip: _showPassword ? tr("隐藏密码") : tr("显示密码"),
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                            icon: ui.GlyphIcon(
                              _showPassword ? ui.Glyphs.eyeOff : ui.Glyphs.eye,
                              size: 17,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          ui.IconButton(
                            tooltip: tr("复制密码"),
                            onPressed: () => copyWithToast(
                              context,
                              tr("Wi-Fi 密码"),
                              active.password,
                            ),
                            icon: ui.GlyphIcon(
                              ui.Glyphs.copy,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
