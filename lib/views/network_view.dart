import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

// ============================================================================
// 1. Wireless Management (Secondary Page + Bottom Sheet for Home Card)
// ============================================================================

/// Opens Wireless management inside a draggable FlClash SnapSheet that expands
/// smoothly to full height when swiped up (tapped from Home "无线网络" card).
Future<void> showWirelessSheet(BuildContext context, RouterStore store) {
  dismissKeyboardFocus();
  return ui.showSnapSheet<void>(
    context,
    nativePresentation: true,
    builder: (_, _) => ui.NestedPagedSheet(
      builder: (_) => _WirelessSheetRoot(store: store),
    ),
  );
}

class _WirelessSheetRoot extends StatefulWidget {
  const _WirelessSheetRoot({required this.store});

  final RouterStore store;

  @override
  State<_WirelessSheetRoot> createState() => _WirelessSheetRootState();
}

class _WirelessSheetRootState extends State<_WirelessSheetRoot> {
  final Set<String> _busyKeys = {};

  @override
  void initState() {
    super.initState();
    void loadIfNeeded() {
      if (mounted && widget.store.wifiConfigs.isEmpty) {
        unawaited(widget.store.refreshNetwork(showIndicator: true));
      }
    }

    if (IOSControl.enabled) {
      // The initial notifications also rebuild the dashboard underneath
      // the native sheet. Let both trees finish mounting first.
      WidgetsBinding.instance.addPostFrameCallback((_) => loadIfNeeded());
    } else {
      loadIfNeeded();
    }
  }

  Future<void> _toggleWifi(WifiConfigItem item, bool enabled) async {
    if (_busyKeys.contains(item.ifaceSection)) return;
    setState(() => _busyKeys.add(item.ifaceSection));
    try {
      final res = await widget.store.toggleWifi(item, enabled);
      if (mounted) {
        showActionToast(context, res);
      }
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(item.ifaceSection));
      } else {
        _busyKeys.remove(item.ifaceSection);
      }
    }
  }

  void _openEditor(WifiConfigItem item) {
    Navigator.of(context).push(
      ui.PagedSheetRoute<void>(
        builder: (_) => _WifiEditorSheet(
          store: widget.store,
          item: item,
          showBack: true,
        ),
      ),
    );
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
        final items = store.resolvedWifiConfigs;
        return FlClashSheetScaffold(
          title: tr("无线网络"),
          loading: store.busyNotifier,
          pillActions: [
            BarRefreshIconButton(
              busy: store.busyNotifier,
              onPressed: () {
                unawaited(store.refreshSnapshot());
                unawaited(store.refreshNetwork(showIndicator: true));
              },
            ),
          ],
          children: [
            if (store.loadingNetwork && items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: ui.ActivityIndicator.page()),
              )
            else if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    store.networkError ?? tr("未检测到无线配置"),
                    style: ui.AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else
              for (final item in items) ...[
                _WifiItemCard(
                  item: item,
                  busy: _busyKeys.contains(item.ifaceSection),
                  onToggle: (v) => _toggleWifi(item, v),
                  onOpenEditor: () => _openEditor(item),
                ),
                const SizedBox(height: 12),
              ],
          ],
        );
      },
    );
  }
}

class WirelessPage extends StatefulWidget {
  const WirelessPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<WirelessPage> createState() => _WirelessPageState();
}

class _WirelessPageState extends State<WirelessPage> {
  final Set<String> _busyKeys = {};

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (mounted && widget.store.wifiConfigs.isEmpty) {
        unawaited(widget.store.refreshNetwork(showIndicator: true));
      }
    });
  }

  Future<void> _toggleWifi(WifiConfigItem item, bool enabled) async {
    if (_busyKeys.contains(item.ifaceSection)) return;
    setState(() => _busyKeys.add(item.ifaceSection));
    try {
      final res = await widget.store.toggleWifi(item, enabled);
      if (mounted) {
        showActionToast(context, res);
      }
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(item.ifaceSection));
      } else {
        _busyKeys.remove(item.ifaceSection);
      }
    }
  }

  void _openEditor(WifiConfigItem item) {
    dismissKeyboardFocus();
    ui.showSnapSheet<void>(
      context,
      // Keep the editor and its save action above the list's live switches.
      nativePresentation: IOSControl.enabled,
      builder: (_, _) => ui.NestedPagedSheet(
        builder: (_) => _WifiEditorSheet(store: widget.store, item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    final listenable = Listenable.merge([
      store.networkRevision,
      store.snapshotRevision,
    ]);

    return ui.PrismScaffold(
      backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("无线网络")),
        loading: store.busyNotifier,
        pillActions: [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () {
              unawaited(store.refreshSnapshot());
              unawaited(store.refreshNetwork(showIndicator: true));
            },
          ),
        ],
        menuItemsBuilder: () => [
          ui.PopupMenuItem(
            label: tr("刷新射频与在线数"),
            glyph: AppIcons.refresh,
            onPressed: () {
              unawaited(store.refreshSnapshot(showIndicator: true));
              unawaited(store.refreshNetwork(showIndicator: true));
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: listenable,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          final items = store.resolvedWifiConfigs;
          if (store.loadingNetwork && items.isEmpty) {
            return Padding(
              padding: EdgeInsets.only(top: topPad),
              child: const DashboardSkeletonList(),
            );
          }
          if (items.isEmpty) {
            return Center(
              child: Text(
                store.networkError ?? tr("未检测到无线配置"),
                style: ui.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            );
          }
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 40),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return _WifiItemCard(
                item: item,
                busy: _busyKeys.contains(item.ifaceSection),
                onToggle: (v) => _toggleWifi(item, v),
                onOpenEditor: () => _openEditor(item),
              );
            },
          );
        },
      ),
    );
  }
}

class _WifiItemCard extends StatelessWidget {
  const _WifiItemCard({
    required this.item,
    required this.busy,
    required this.onToggle,
    required this.onOpenEditor,
  });

  final WifiConfigItem item;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpenEditor;

  static String _encLabel(String enc) => switch (enc) {
    'sae-mixed' => 'WPA2/WPA3',
    'sae' => 'WPA3',
    'psk2' || 'psk2+ccmp' => 'WPA2',
    'psk-mixed' => 'WPA/WPA2',
    'none' => tr("无加密"),
    _ => enc,
  };

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.ContextMenuRegion(
      menuBuilder: (_) => [
        ui.PopupMenuItem(
          label: tr("编辑配置"),
          glyph: AppIcons.edit,
          onPressed: onOpenEditor,
        ),
        if (item.key.isNotEmpty)
          ui.PopupMenuItem(
            label: tr("复制密码"),
            glyph: ui.Glyphs.copy,
            onPressed: () => copyWithToast(context, tr("Wi-Fi 密码"), item.key),
          ),
        ui.PopupMenuItem(
          label: busy
              ? tr("正在切换…")
              : (item.disabled ? tr("启用无线") : tr("关闭无线")),
          glyph: AppIcons.power,
          danger: !item.disabled,
          onPressed: busy ? () {} : () => onToggle(item.disabled),
        ),
      ],
      child: DashboardCard(
        padding: const EdgeInsets.all(18),
        onPressed: onOpenEditor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: ShapeDecoration(
                    color: item.disabled
                        ? ui.SurfaceLevel.block.colorOf(cs)
                        : cs.primaryContainer,
                    shape: ui.AppShape.all(14),
                  ),
                  alignment: Alignment.center,
                  child: ui.GlyphIcon(
                    AppIcons.wifi,
                    size: 21,
                    color: item.disabled
                        ? cs.onSurfaceVariant
                        : cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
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
                              item.ssid,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ui.AppTextStyle.headline.of(context),
                            ),
                          ),
                          StatusPill(
                            label: item.band,
                            tone: item.is5g
                                ? StatusTone.info
                                : StatusTone.muted,
                          ),
                        ],
                      ),
                      Text(
                        tr("{0} · 信道 {1}", [item.liveIfname ?? item.deviceSection, item.liveChannel ?? item.channel]),
                        style: ui.AppTextStyle.caption1
                            .of(context)
                            .toTabular
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ui.Switch(
                  zoomSource:
                      ui.SheetProvider.of(context)?.nativePresentation == true,
                  value: !item.disabled,
                  onChanged: busy ? null : onToggle,
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                StatusPill(
                  label: item.liveClients < 0
                      ? tr("连接数不可用")
                      : tr("{0} 台已连", [item.liveClients]),
                  tone: item.liveClients > 0
                      ? StatusTone.success
                      : StatusTone.muted,
                  showDot: item.liveClients > 0,
                ),
                if ((item.liveHtmode ?? item.htmode).isNotEmpty)
                  StatusPill(
                    label: item.liveHtmode ?? item.htmode,
                    tone: StatusTone.muted,
                  ),
                StatusPill(
                  label: _encLabel(item.encryption),
                  tone: item.encryption == 'none'
                      ? StatusTone.warning
                      : StatusTone.info,
                ),
                if (item.txpower.isNotEmpty)
                  StatusPill(
                    label: '${item.txpower} ${item.txpowerUnit}',
                    tone: StatusTone.muted,
                  ),
                if (item.hidden)
                  StatusPill(
                    label: tr("隐藏"),
                    tone: StatusTone.warning,
                  ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                if (item.key.isNotEmpty)
                  Expanded(
                    child: ui.TonalButton(
                      label: tr("复制密码"),
                      glyph: ui.Glyphs.copy,
                      size: ui.TonalButtonSize.section,
                      onPressed: () =>
                          copyWithToast(context, tr("Wi-Fi 密码"), item.key),
                    ),
                  ),
                Expanded(
                  child: ui.FilledButton(
                    onPressed: onOpenEditor,
                    child: Text(tr("配置")),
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

class _WifiEditorSheet extends StatefulWidget {
  const _WifiEditorSheet({
    required this.store,
    required this.item,
    this.showBack = false,
  });

  final RouterStore store;
  final WifiConfigItem item;
  final bool showBack;

  @override
  State<_WifiEditorSheet> createState() => _WifiEditorSheetState();
}

class _WifiEditorSheetState extends State<_WifiEditorSheet> {
  late final TextEditingController _ssidCtrl;
  late final TextEditingController _keyCtrl;
  late String _channel;
  late String _txpower;
  late String _encryption;
  late String _htmode;
  late String _country;
  late bool _disabled;
  late bool _hidden;
  bool _saving = false;
  bool _loadingCaps = true;
  WirelessRadioCapabilities _caps = const WirelessRadioCapabilities();

  static const _encryptionModes = [
    ('none', '无加密 (Open)', false),
    ('psk', 'WPA-PSK', true),
    ('psk2', 'WPA2-PSK (CCMP)', true),
    ('psk-mixed', 'WPA / WPA2-PSK 混合', true),
    ('sae', 'WPA3-SAE', true),
    ('sae-mixed', 'WPA2 / WPA3-SAE 混合', true),
    ('owe', 'OWE 增强开放', false),
    ('wpa2', 'WPA2-EAP (企业)', false),
    ('wpa3', 'WPA3-EAP (企业)', false),
    ('wpa3-mixed', 'WPA2 / WPA3-EAP 混合', false),
  ];

  static const _fallbackCountries = [
    WirelessCountryOption(code: 'CN', name: 'China (CN)'),
    WirelessCountryOption(code: 'US', name: 'United States (US)'),
    WirelessCountryOption(code: 'AU', name: 'Australia (AU)'),
    WirelessCountryOption(code: 'JP', name: 'Japan (JP)'),
    WirelessCountryOption(code: 'DE', name: 'Germany (DE)'),
    WirelessCountryOption(code: 'GB', name: 'United Kingdom (GB)'),
    WirelessCountryOption(code: 'SG', name: 'Singapore (SG)'),
    WirelessCountryOption(code: 'TW', name: 'Taiwan (TW)'),
    WirelessCountryOption(code: 'HK', name: 'Hong Kong (HK)'),
    WirelessCountryOption(code: '00', name: 'World / Default (00)'),
  ];

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    _ssidCtrl = TextEditingController(text: i.ssid);
    _keyCtrl = TextEditingController(text: i.key);
    _channel = i.channel.trim().isEmpty ? 'auto' : i.channel.trim();
    _txpower = i.txpower.trim();
    _encryption = i.encryption.trim().isEmpty ? 'none' : i.encryption.trim();
    _htmode = i.htmode.trim();
    _country = i.country.trim().isNotEmpty || i.isMtwifi
      ? i.country.trim()
      : 'CN';
    _disabled = i.disabled;
    _hidden = i.hidden;
    unawaited(_loadCapabilities());
  }

  Future<void> _loadCapabilities() async {
    final i = widget.item;
    final primaryDev = (i.liveIfname ?? '').trim().isNotEmpty
        ? i.liveIfname!.trim()
        : i.deviceSection;
    final caps = await widget.store.client.fetchWirelessCapabilities(
      primaryDev,
      fallbackRadio: i.deviceSection,
    );
    if (!mounted) return;
    setState(() {
      _caps = caps;
      _loadingCaps = false;
      if (_country.isEmpty && (caps.currentCountry ?? '').isNotEmpty) {
        _country = caps.currentCountry!;
      }
      final supportedHt = _supportedHtModes(caps);
      if (_htmode.isEmpty && supportedHt.isNotEmpty) {
        _htmode = supportedHt.last;
      }
    });
  }

  @override
  void dispose() {
    _ssidCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  bool get _requiresPskKey {
    if (widget.item.isMtwifi) {
      return const {'psk', 'psk2', 'psk-mixed', 'sae', 'sae-mixed'}
          .contains(_encryption.split('+').first);
    }
    for (final (code, _, needsKey) in _encryptionModes) {
      if (code == _encryption) return needsKey;
    }
    return _encryption != 'none' && _encryption != 'owe';
  }

  String _encryptionLabel(String code) {
    for (final (k, label, _) in _encryptionModes) {
      if (k == code) return label;
    }
    return code;
  }

  List<String> _supportedHtModes(WirelessRadioCapabilities caps) {
    if (widget.item.isMtwifi) {
      final mode = widget.item.htmode;
      final prefix = mode.startsWith('HE')
          ? 'HE'
          : mode.startsWith('VHT')
              ? 'VHT'
              : 'HT';
      return [
        '${prefix}20',
        '${prefix}40',
        if (widget.item.is5g && prefix != 'HT') '${prefix}80',
        if (_htmode.isNotEmpty &&
            !['${prefix}20', '${prefix}40', '${prefix}80'].contains(_htmode))
          _htmode,
      ];
    }
    final raw = caps.htmodes;
    final list = <String>[];
    if (raw.isNotEmpty) {
      for (final m in raw) {
        if (!list.contains(m)) list.add(m);
      }
    } else {
      // Conservative fallback only when router didn't expose iwinfo htmodes.
      list.addAll(
        widget.item.is5g
            ? const ['HT20', 'HT40', 'VHT20', 'VHT40', 'VHT80']
            : const ['HT20', 'HT40'],
      );
    }
    if (_htmode.isNotEmpty && !list.contains(_htmode)) {
      list.add(_htmode);
    }
    return list;
  }

  String _channelSummary() {
    if (_channel.isEmpty || _channel == 'auto') return tr("自动 (auto)");
    final numCh = int.tryParse(_channel);
    if (numCh != null) {
      for (final opt in _caps.channels) {
        if (opt.channel == numCh) return opt.displayLabel;
      }
    }
    return tr("信道 {0}", [_channel]);
  }

  String _txPowerSummary() {
    if (widget.item.isMtwifi) {
      return _txpower.isEmpty || _txpower == 'auto' ? '100 %' : '$_txpower %';
    }
    if (_txpower.isEmpty || _txpower == 'auto') {
      final cur = _caps.currentTxPower;
      return cur != null ? tr("驱动默认 (当前 {0} dBm)", [cur]) : tr("驱动默认 (自动)");
    }
    final numDbm = int.tryParse(_txpower);
    if (numDbm != null) {
      for (final opt in _caps.txpowers) {
        if (opt.dbm == numDbm) return opt.displayLabel;
      }
      return '$numDbm dBm';
    }
    return _txpower;
  }

  void _openOptionPicker({
    required String title,
    required List<({String value, String label, String? subtitle})> options,
    required String currentValue,
    required ValueChanged<String> onSelected,
  }) {
    dismissKeyboardFocus();
    Navigator.of(context).push(
      ui.PagedSheetRoute<void>(
        builder: (sheetCtx) => FlClashSheetScaffold(
          title: title,
          showBack: true,
          children: [
            SheetSectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              children: [
                for (var idx = 0; idx < options.length; idx++) ...[
                  if (idx > 0) const ui.Divider(height: 1),
                  ui.PressRegion(
                    onTap: () {
                      onSelected(options[idx].value);
                      Navigator.of(sheetCtx).pop();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  options[idx].label,
                                  style: ui.AppTextStyle.subheadline.of(
                                    sheetCtx,
                                    emphasized: options[idx].value == currentValue,
                                  ),
                                ),
                                if (options[idx].subtitle != null &&
                                    options[idx].subtitle!.isNotEmpty)
                                  Text(
                                    options[idx].subtitle!,
                                    style: ui.AppTextStyle.caption1
                                        .of(sheetCtx)
                                        .copyWith(
                                          color: sheetCtx
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          if (options[idx].value == currentValue)
                            ui.GlyphIcon(
                              ui.Glyphs.check,
                              size: 18,
                              color: sheetCtx.colorScheme.primary,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _pickEncryption() {
    final modes = widget.item.isMtwifi
      ? _encryptionModes.where((mode) =>
        const {'none', 'psk', 'psk2', 'psk-mixed'}.contains(mode.$1))
      : _encryptionModes;
    _openOptionPicker(
      title: tr("加密方式"),
      currentValue: _encryption,
      options: [
        for (final (code, label, _) in modes)
          (value: code, label: label, subtitle: code),
        if (!modes.any((e) => e.$1 == _encryption))
          (value: _encryption, label: _encryption, subtitle: tr("当前配置")),
      ],
      onSelected: (v) => setState(() => _encryption = v),
    );
  }

  void _pickChannel() {
    final opts = <({String value, String label, String? subtitle})>[
      (value: 'auto', label: tr("自动 (auto)"), subtitle: tr("由驱动自动选择干扰最小信道")),
      for (final ch in _caps.channels)
        (
          value: ch.channel.toString(),
          label: ch.displayLabel,
          subtitle: ch.band.isNotEmpty ? ch.band : null,
        ),
    ];
    if (_caps.channels.isEmpty) {
      final fallback = widget.item.is5g
          ? const [36, 40, 44, 48, 52, 56, 60, 64, 149, 153, 157, 161, 165]
          : const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];
      for (final c in fallback) {
        opts.add((value: c.toString(), label: tr("信道 {0}", [c]), subtitle: null));
      }
    }
    _openOptionPicker(
      title: tr("选择信道"),
      currentValue: _channel,
      options: opts,
      onSelected: (v) => setState(() => _channel = v),
    );
  }

  void _pickTxPower() {
    if (widget.item.isMtwifi) {
      _openOptionPicker(
        title: '发射功率 (%)',
        currentValue: _txpower.isEmpty || _txpower == 'auto' ? '100' : _txpower,
        options: [
          for (final value in [100, 75, 50, 25, 10, 5, 1])
            (value: '$value', label: '$value %', subtitle: null),
          if (_txpower.isNotEmpty &&
              _txpower != 'auto' &&
              !['100', '75', '50', '25', '10', '5', '1'].contains(_txpower))
            (value: _txpower, label: '$_txpower %', subtitle: '当前配置'),
        ],
        onSelected: (value) => setState(() => _txpower = value),
      );
      return;
    }
    final opts = <({String value, String label, String? subtitle})>[
      (value: '', label: tr("驱动默认 (自动)"), subtitle: tr("按当前国家法规自动控制最大功率")),
      for (final p in _caps.txpowers)
        (
          value: p.dbm.toString(),
          label: p.displayLabel,
          subtitle: p.active ? tr("当前硬件运行功率") : null,
        ),
    ];
    if (_txpower.isNotEmpty &&
        !opts.any((o) => o.value == _txpower)) {
      opts.add((value: _txpower, label: '$_txpower dBm', subtitle: tr("当前配置")));
    }
    _openOptionPicker(
      title: tr("发射功率 (硬件支持列表)"),
      currentValue: _txpower,
      options: opts,
      onSelected: (v) => setState(() => _txpower = v),
    );
  }

  void _pickCountry() {
    final src = _caps.countries.isNotEmpty ? _caps.countries : _fallbackCountries;
    _openOptionPicker(
      title: tr("国家 / 地区代码"),
      currentValue: _country,
      options: [
        for (final c in src)
          (value: c.code, label: '${c.code} · ${c.name}', subtitle: null),
      ],
      onSelected: (v) => setState(() => _country = v),
    );
  }

  Future<void> _save() async {
    dismissKeyboardFocus();
    final ssid = widget.item.isMtwifi ? _ssidCtrl.text : _ssidCtrl.text.trim();
    if (ssid.isEmpty) {
      showToast(context, tr("SSID 不能为空"), level: ui.BannerLevel.warning);
      return;
    }
    if (_requiresPskKey && _keyCtrl.text.length < 8) {
      showToast(context, tr("密码至少 8 位"), level: ui.BannerLevel.warning);
      return;
    }
    setState(() => _saving = true);
    final res = await widget.store.updateWifi(
      item: widget.item,
      ssid: ssid,
      key: _keyCtrl.text,
      encryption: _encryption,
      disabled: _disabled,
      hidden: _hidden,
      channel: _channel.trim().isEmpty ? 'auto' : _channel.trim(),
      htmode: _htmode,
      country: _country,
      txpower: _txpower.trim(),
    );
    if (mounted) {
      setState(() => _saving = false);
      showActionToast(context, res);
      if (res.ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final htChoices = _supportedHtModes(_caps);

    return FlClashSheetScaffold(
      title: widget.item.ssid,
      showBack: widget.showBack,
      accentAction: GlassCircleButton(
        tooltip: tr("保存并重载"),
        isSelected: true,
        onPressed: _saving ? null : _save,
        icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
      ),
      body: Builder(
        builder: (context) {
          final bottomPad = MediaQuery.paddingOf(context).bottom;
          return ui.FilledInputTheme(
            borderRadius: ui.AppRadius.all(14),
            child: SingleChildScrollView(
              primary: true,
              padding: EdgeInsets.fromLTRB(
                16,
                sheetBodyTopInset(context),
                16,
                bottomPad + 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Put 启用无线 & 隐藏 SSID right at the very top!
                  SheetSectionCard(
                    children: [
                      SettingsToggleRow(
                        label: tr("启用无线"),
                        value: !_disabled,
                        onChanged: (v) => setState(() => _disabled = !v),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("隐藏 SSID"),
                        value: _hidden,
                        onChanged: (v) => setState(() => _hidden = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetFieldLabel(tr("SSID 名称")),
                  ui.TextField(controller: _ssidCtrl),
                  const SizedBox(height: 14),
                  // 2. Complete Encryption + Channel + TX Power + Country selectors
                  SheetSectionCard(
                    title: _loadingCaps ? tr("射频与安全参数（正在读取硬件支持列表…）") : tr("射频与安全参数"),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    children: [
                      _PickerRow(
                        label: tr("加密方式"),
                        value: _encryptionLabel(_encryption),
                        onTap: _pickEncryption,
                      ),
                      const ui.Divider(height: 1),
                      _PickerRow(
                        label: tr("信道"),
                        value: _channelSummary(),
                        onTap: _pickChannel,
                      ),
                      const ui.Divider(height: 1),
                      _PickerRow(
                        label: tr("发射功率"),
                        value: _txPowerSummary(),
                        onTap: _pickTxPower,
                      ),
                      const ui.Divider(height: 1),
                      _PickerRow(
                        label: tr("国家代码"),
                        value: _country,
                        onTap: _pickCountry,
                      ),
                    ],
                  ),
                  if (_requiresPskKey) ...[
                    const SizedBox(height: 14),
                    SheetFieldLabel(tr("无线密码")),
                    ui.SecretTextFormField(controller: _keyCtrl),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      SheetFieldLabel(tr("频宽（仅显示硬件支持）")),
                      if (_loadingCaps)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 6),
                          child: ui.ActivityIndicator(size: 13),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final m in htChoices)
                        ui.Chip(
                          label: m,
                          selected: _htmode == m,
                          onPressed: () => setState(() => _htmode = m),
                        ),
                    ],
                  ),
                  if (_caps.loaded && _caps.txpowers.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      tr("硬件检测：{0} · 支持 {1} 个信道 · {2} 档功率", [_caps.device, _caps.channels.length, _caps.txpowers.length]),
                      style: ui.AppTextStyle.caption2
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 48,
                    child: ui.FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? tr("应用中…") : tr("保存并重载")),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressRegion(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          spacing: 10,
          children: [
            Text(
              label,
              style: ui.AppTextStyle.subheadline.of(context, emphasized: true),
            ),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .toTabular
                    .copyWith(color: cs.primary),
              ),
            ),
            ui.GlyphIcon(
              ui.Glyphs.chevronForward,
              size: 15,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 2. Network Interfaces Secondary Page (View + Control + Full UCI Editor)
// ============================================================================

class InterfacesPage extends StatefulWidget {
  const InterfacesPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<InterfacesPage> createState() => _InterfacesPageState();
}

class _InterfacesPageState extends State<InterfacesPage>
    with WidgetsBindingObserver {
  String? _busyKey;
  Timer? _pollTimer;
  DateTime? _lastSampleAt;
  final Map<String, ({int rx, int tx})> _prevBytes = {};
  final Map<String, ({double rx, double tx})> _liveRates = {};

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) unawaited(_refresh());
    });
  }

  Future<void> _refresh({bool showIndicator = false}) async {
    await widget.store.refreshInterfacesAndDevices(
      showIndicator: showIndicator,
    );
    if (!mounted) return;
    _recordRateSample(widget.store.interfaces);
  }

  void _recordRateSample(List<NetworkInterfaceDetail> items) {
    final now = DateTime.now();
    final prevAt = _lastSampleAt;
    final dt = prevAt == null
        ? 0.0
        : now.difference(prevAt).inMilliseconds / 1000.0;
    var updated = false;
    for (final iface in items) {
      final st = iface.stats;
      if (st == null) continue;
      final prev = _prevBytes[iface.name];
      if (prev != null && dt >= 1.0 && dt <= 30.0) {
        final drx = st.rxBytes - prev.rx;
        final dtx = st.txBytes - prev.tx;
        if (drx >= 0 && dtx >= 0) {
          _liveRates[iface.name] = (rx: drx / dt, tx: dtx / dt);
          updated = true;
        }
      }
      _prevBytes[iface.name] = (rx: st.rxBytes, tx: st.txBytes);
    }
    _lastSampleAt = now;
    if (updated && mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.store.interfaces.isNotEmpty) {
      _recordRateSample(widget.store.interfaces);
    }
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      unawaited(_refresh(showIndicator: widget.store.interfaces.isEmpty));
      _startPolling();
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

  Future<void> _controlIface(
    NetworkInterfaceDetail iface,
    String action,
  ) async {
    if (action == 'down' || action == 'restart') {
      final ok = await showConfirmDialog(
        context,
        title: '${action == 'down' ? tr("断开") : tr("重连")} ${iface.name}',
        message: tr("确认对接口 {0} 执行此操作？", [iface.name]),
        confirmLabel: action == 'down' ? tr("断开") : tr("重连"),
        destructive: action == 'down',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busyKey = iface.name);
    final res = await widget.store.controlInterface(iface.name, action);
    if (mounted) {
      setState(() => _busyKey = null);
      showActionToast(context, res);
    }
  }

  void _openEditor(NetworkInterfaceDetail iface) {
    if (iface.isDynamic && iface.uci == null) {
      showToast(
        context,
        tr("{0} 为系统动态生成的接口，请在所属主接口中修改配置", [iface.name.toUpperCase()]),
        level: ui.BannerLevel.info,
      );
      return;
    }
    ui.showSheet<void>(
      context: context,
      builder: (_) => _InterfaceEditorSheet(store: widget.store, iface: iface),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;

    return ui.PrismScaffold(
      topBackdrop: const TopThemeGradient(),
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("网络接口")),
        loading: store.busyNotifier,
        pillActions: [
          BarRefreshIconButton(
            busy: store.busyNotifier,
            onPressed: () => unawaited(_refresh(showIndicator: true)),
          ),
        ],
        menuItemsBuilder: () => [
          ui.PopupMenuItem(
            label: tr("刷新接口状态与流量"),
            glyph: AppIcons.refresh,
            onPressed: () => unawaited(_refresh(showIndicator: true)),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: store.networkRevision,
        builder: (context, _) {
          final topPad = MediaQuery.paddingOf(context).top;
          final items = store.interfaces;
          if (store.loadingNetwork && items.isEmpty) {
            return Padding(
              padding: EdgeInsets.only(top: topPad),
              child: const DashboardSkeletonList(),
            );
          }
          if (items.isEmpty) {
            return Center(
              child: Text(
                store.networkError ?? tr("暂无网络接口"),
                style: ui.AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            );
          }
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 40),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final iface = items[index];
              final busy = _busyKey == iface.name;
              return DashboardCard(
                padding: const EdgeInsets.all(18),
                onPressed: () => _openEditor(iface),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  iface.name.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ui.AppTextStyle.headline.of(context),
                                ),
                              ),
                              StatusPill(
                                label: iface.proto.toUpperCase(),
                                tone: StatusTone.info,
                              ),
                              if (iface.isDynamic && iface.uci == null)
                                StatusPill(
                                  label: tr("动态"),
                                  tone: StatusTone.muted,
                                  compact: true,
                                ),
                            ],
                          ),
                        ),
                        StatusPill(
                          label: iface.up
                              ? tr("已连通")
                              : (iface.pending ? tr("连接中") : tr("已断开")),
                          tone: iface.up
                              ? StatusTone.success
                              : (iface.pending
                                    ? StatusTone.warning
                                    : StatusTone.error),
                          showDot: true,
                        ),
                      ],
                    ),
                    if (iface.stats != null)
                      TrafficCountersRow(
                        stats: iface.stats!,
                        rxRateBps: _liveRates[iface.name]?.rx,
                        txRateBps: _liveRates[iface.name]?.tx,
                      ),
                    DashboardBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          if (iface.l3Device != null || iface.device != null)
                            KeyValueRow(
                              label: tr("设备"),
                              value: [
                                iface.l3Device ?? iface.device!,
                                if (iface.mtu != null && iface.mtu! > 0)
                                  'MTU ${iface.mtu}',
                              ].join(' · '),
                              mono: true,
                            ),
                          if (iface.macAddr != null) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: 'MAC',
                              value: iface.macAddr!,
                              mono: true,
                              onTap: () => copyWithToast(
                                context,
                                tr("MAC 地址"),
                                iface.macAddr!,
                              ),
                            ),
                          ],
                          if (iface.ipv4.isNotEmpty) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: 'IPv4',
                              value: iface.ipv4.first,
                              mono: true,
                              onTap: () => copyWithToast(
                                context,
                                'IPv4',
                                iface.ipv4.first,
                              ),
                            ),
                          ],
                          if (iface.gateway != null) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: tr("网关"),
                              value: iface.gateway!,
                              mono: true,
                            ),
                          ],
                          if (iface.ipv6.isNotEmpty) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: 'IPv6',
                              value: iface.ipv6.first,
                              mono: true,
                              onTap: () => copyWithToast(
                                context,
                                'IPv6',
                                iface.ipv6.first,
                              ),
                            ),
                          ],
                          if (iface.dns.isNotEmpty) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: 'DNS',
                              value: iface.dns.take(2).join(', '),
                              mono: true,
                            ),
                          ],
                          if (iface.uptime != null) ...[
                            const ui.Divider(height: 1),
                            KeyValueRow(
                              label: tr("在线时长"),
                              value: FormatUtils.formatUptimeCompact(
                                iface.uptime,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: ui.FilledButton(
                            onPressed: busy ? null : () => _openEditor(iface),
                            child: Text(tr("接口设置")),
                          ),
                        ),
                        if (iface.name != 'lan')
                          ui.PopupAnchor(
                            targetBuilder: (open) => ui.TonalButton(
                              size: ui.TonalButtonSize.section,
                              label: busy ? tr("处理中") : tr("操作"),
                              onPressed: busy ? null : open,
                            ),
                            popupBuilder: (_) => ui.PopupMenu(
                              items: [
                                ui.PopupMenuItem(
                                  label: tr("重连接口"),
                                  glyph: AppIcons.refresh,
                                  onPressed: () =>
                                      _controlIface(iface, 'restart'),
                                ),
                                ui.PopupMenuItem(
                                  label: iface.up ? tr("断开接口") : tr("启动接口"),
                                  glyph: AppIcons.power,
                                  danger: iface.up,
                                  onPressed: () => _controlIface(
                                    iface,
                                    iface.up ? 'down' : 'up',
                                  ),
                                ),
                                if (iface.proto.contains('dhcp'))
                                  ui.PopupMenuItem(
                                    label: tr("DHCP 续租"),
                                    glyph: AppIcons.globe,
                                    onPressed: () =>
                                        _controlIface(iface, 'renew'),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _InterfaceEditorSheet extends StatefulWidget {
  const _InterfaceEditorSheet({required this.store, required this.iface});

  final RouterStore store;
  final NetworkInterfaceDetail iface;

  @override
  State<_InterfaceEditorSheet> createState() => _InterfaceEditorSheetState();
}

class _InterfaceEditorSheetState extends State<_InterfaceEditorSheet> {
  late String _proto;
  late final TextEditingController _deviceCtrl;
  late final TextEditingController _ipCtrl;
  late final TextEditingController _maskCtrl;
  late final TextEditingController _gwCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _dnsCtrl;
  late final TextEditingController _mtuCtrl;
  late final TextEditingController _metricCtrl;
  late final TextEditingController _macCtrl;
  late bool _peerdns;
  late bool _defaultroute;
  late bool _auto;
  late String _ipv6Mode;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final iface = widget.iface;
    final uci = iface.uci ?? InterfaceUciConfig(proto: iface.proto);
    _proto = uci.proto.isNotEmpty ? uci.proto : iface.proto;
    _deviceCtrl = TextEditingController(
      text: uci.device.isNotEmpty ? uci.device : (iface.device ?? ''),
    );
    final runtimeIp = iface.ipv4.isNotEmpty
        ? iface.ipv4.first.split('/').first
        : '';
    _ipCtrl = TextEditingController(
      text: uci.ipaddr.isNotEmpty ? uci.ipaddr : runtimeIp,
    );
    _maskCtrl = TextEditingController(text: uci.netmask);
    _gwCtrl = TextEditingController(
      text: uci.gateway.isNotEmpty ? uci.gateway : (iface.gateway ?? ''),
    );
    _userCtrl = TextEditingController(text: uci.username);
    _passCtrl = TextEditingController(text: uci.password);
    _dnsCtrl = TextEditingController(text: uci.dns.join(' '));
    _mtuCtrl = TextEditingController(text: uci.mtu);
    _metricCtrl = TextEditingController(
      text: uci.metric.isNotEmpty ? uci.metric : (iface.metric?.toString() ?? ''),
    );
    _macCtrl = TextEditingController(text: uci.macaddr);
    _peerdns = uci.peerdns;
    _defaultroute = uci.defaultroute;
    _auto = uci.auto;
    _ipv6Mode = uci.ipv6;
  }

  @override
  void dispose() {
    _deviceCtrl.dispose();
    _ipCtrl.dispose();
    _maskCtrl.dispose();
    _gwCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _dnsCtrl.dispose();
    _mtuCtrl.dispose();
    _metricCtrl.dispose();
    _macCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_proto == 'static' && _ipCtrl.text.trim().isEmpty) {
      showToast(context, tr("静态协议需填写 IPv4 地址"), level: ui.BannerLevel.warning);
      return;
    }
    if (_proto == 'pppoe' && _userCtrl.text.trim().isEmpty) {
      showToast(context, tr("PPPoE 需填写宽带账号"), level: ui.BannerLevel.warning);
      return;
    }
    if (widget.iface.name == 'lan') {
      final ok = await showConfirmDialog(
        context,
        title: tr("修改 LAN 接口"),
        message: tr("更改 LAN 地址或协议后可能需要使用新 IP 重新连接。"),
        confirmLabel: tr("确认保存"),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    final dnsList = _dnsCtrl.text
        .trim()
        .split(RegExp(r'[\s,]+'))
        .where((e) => e.isNotEmpty)
        .toList();
    final cfg = InterfaceUciConfig(
      proto: _proto,
      device: _deviceCtrl.text.trim(),
      ipaddr: _ipCtrl.text.trim(),
      netmask: _maskCtrl.text.trim(),
      gateway: _gwCtrl.text.trim(),
      dns: dnsList,
      mtu: _mtuCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
      metric: _metricCtrl.text.trim(),
      peerdns: _peerdns,
      defaultroute: _defaultroute,
      auto: _auto,
      ipv6: _ipv6Mode,
      macaddr: _macCtrl.text.trim(),
    );
    final res = await widget.store.saveInterfaceConfig(
      name: widget.iface.name,
      config: cfg,
    );
    if (mounted) {
      setState(() => _saving = false);
      showActionToast(context, res);
      if (res.ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final protos = [
      ('dhcp', 'DHCP'),
      ('pppoe', 'PPPoE'),
      ('static', tr("静态 IP")),
      ('dhcpv6', 'DHCPv6'),
      ('none', tr("不配置")),
    ];
    return FlClashSheetScaffold(
      title: tr("接口 {0}", [widget.iface.name.toUpperCase()]),
      accentAction: GlassCircleButton(
        tooltip: tr("保存并重载接口"),
        isSelected: true,
        onPressed: _saving ? null : _save,
        icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
      ),
      body: Builder(
        builder: (context) {
          final bottomPad = MediaQuery.paddingOf(context).bottom;
          return ui.FilledInputTheme(
            borderRadius: ui.AppRadius.all(14),
            child: SingleChildScrollView(
              primary: true,
              padding: EdgeInsets.fromLTRB(
                16,
                sheetBodyTopInset(context),
                16,
                bottomPad + 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetFieldLabel(tr("协议")),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (k, label) in protos)
                        ui.Chip(
                          label: label,
                          selected: _proto == k,
                          onPressed: () => setState(() => _proto = k),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_proto == 'static') ...[
                    SheetFieldLabel(tr("IPv4 地址")),
                    ui.TextField(
                      controller: _ipCtrl,
                      decoration: const ui.InputDecoration(
                        hintText: '10.0.0.1',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      spacing: 10,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SheetFieldLabel(tr("子网掩码")),
                              ui.TextField(controller: _maskCtrl),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SheetFieldLabel(tr("默认网关")),
                              ui.TextField(
                                controller: _gwCtrl,
                                decoration: ui.InputDecoration(
                                  hintText: tr("可选"),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (_proto == 'pppoe') ...[
                    SheetFieldLabel(tr("宽带账号")),
                    ui.TextField(controller: _userCtrl),
                    const SizedBox(height: 12),
                    SheetFieldLabel(tr("宽带密码")),
                    ui.SecretTextFormField(controller: _passCtrl),
                    const SizedBox(height: 12),
                    SheetFieldLabel(tr("获取 IPv6")),
                    ui.SegmentedControl<String>(
                      value: _ipv6Mode == '0' ? '0' : 'auto',
                      segments: [('auto', tr("自动")), ('0', tr("禁用"))],
                      onChanged: (v) => setState(() => _ipv6Mode = v),
                    ),
                    const SizedBox(height: 14),
                  ],
                  SheetFieldLabel(tr("自定义 DNS（空格分隔）")),
                  ui.TextField(
                    controller: _dnsCtrl,
                    decoration: const ui.InputDecoration(
                      hintText: '223.5.5.5 119.29.29.29',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("物理设备")),
                            ui.TextField(controller: _deviceCtrl),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SheetFieldLabel('MTU'),
                            ui.TextField(
                              controller: _mtuCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const ui.InputDecoration(
                                hintText: '1500',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("跃点数 (Metric)")),
                            ui.TextField(
                              controller: _metricCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const ui.InputDecoration(
                                hintText: '0',
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("克隆 MAC")),
                            ui.TextField(
                              controller: _macCtrl,
                              decoration: ui.InputDecoration(
                                hintText: tr("默认"),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SheetSectionCard(
                    children: [
                      SettingsToggleRow(
                        label: tr("开机自动启动"),
                        value: _auto,
                        onChanged: (v) => setState(() => _auto = v),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("使用对端通告 DNS"),
                        value: _peerdns,
                        onChanged: (v) => setState(() => _peerdns = v),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("设为默认网关"),
                        value: _defaultroute,
                        onChanged: (v) => setState(() => _defaultroute = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ui.FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? tr("应用中…") : tr("保存并重载接口")),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ============================================================================
// 3. NAT & UPnP Multi-Page Floating Bottom Sheet (NestedPagedSheet)
// ============================================================================

/// Opens a native Prism UI multi-page floating bottom window (`NestedPagedSheet`)
/// combining NAT STUN diagnostics, UPnP active mappings, full backend UCI settings,
/// and ACL permission rules.
Future<void> showNatUpnpSheet(BuildContext context, RouterStore store) {
  unawaited(store.refreshUpnpOnly());
  return ui.showSheet<void>(
    context: context,
    nativePresentation: true,
    props: ui.nestedPagedSheetProps,
    builder: (_) => ui.NestedPagedSheet(
      builder: (_) => _NatUpnpRootSheet(store: store),
    ),
  );
}

/// Full-size secondary screen for UPnP & MaoFan NAT configuration (`配置` tab).
class NatUpnpPage extends StatelessWidget {
  const NatUpnpPage({super.key, required this.store});

  final RouterStore store;

  @override
  Widget build(BuildContext context) {
    return _NatUpnpRootSheet(store: store, asPage: true);
  }
}

class _NatUpnpRootSheet extends StatefulWidget {
  const _NatUpnpRootSheet({required this.store, this.asPage = false});

  final RouterStore store;
  final bool asPage;

  @override
  State<_NatUpnpRootSheet> createState() => _NatUpnpRootSheetState();
}

class _NatUpnpRootSheetState extends State<_NatUpnpRootSheet> {
  bool _testingNat = false;
  bool _togglingUpnp = false;
  int? _deletingNum;

  Future<void> _triggerNat() async {
    setState(() => _testingNat = true);
    final res = await widget.store.triggerNatTest();
    if (mounted) {
      setState(() => _testingNat = false);
      showActionToast(context, res);
    }
  }

  Future<void> _toggleUpnpEnabled(bool value) async {
    final cfg = widget.store.upnpConfig ?? const UpnpConfig();
    setState(() => _togglingUpnp = true);
    final res = await widget.store.saveUpnpConfig(cfg.copyWith(enabled: value));
    if (mounted) {
      setState(() => _togglingUpnp = false);
      showActionToast(context, res);
    }
  }

  Future<void> _deleteRule(UpnpRule rule) async {
    final ok = await showConfirmDialog(
      context,
      title: tr("删除 UPnP 映射"),
      message: '${rule.proto} :${rule.extPort} → ${rule.intAddr}:${rule.intPort}',
      confirmLabel: tr("删除"),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _deletingNum = rule.num);
    final res = await widget.store.removeUpnpRule(rule);
    if (mounted) {
      setState(() => _deletingNum = null);
      showActionToast(context, res);
    }
  }

  void _openBackendConfig() {
    if (widget.asPage) {
      Navigator.of(context).push(
        ui.CardPageRoute<void>(
          builder: (_) =>
              _UpnpBackendConfigPage(store: widget.store, asPage: true),
        ),
      );
    } else {
      ui.showNestedSheet<void>(
        context,
        builder: (_) => _UpnpBackendConfigPage(store: widget.store),
      );
    }
  }

  void _openAclRules() {
    if (widget.asPage) {
      Navigator.of(context).push(
        ui.CardPageRoute<void>(
          builder: (_) =>
              _UpnpAclRulesPage(store: widget.store, asPage: true),
        ),
      );
    } else {
      ui.showNestedSheet<void>(
        context,
        builder: (_) => _UpnpAclRulesPage(store: widget.store),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final cs = context.colorScheme;
    final listenable = Listenable.merge([
      store.snapshotRevision,
      store.networkRevision,
    ]);

    final pillActions = [
      BarRefreshIconButton(
        busy: store.busyNotifier,
        onPressed: () => unawaited(store.refreshUpnpOnly()),
      ),
    ];
    List<ui.PopupMenuItem> buildMenu() => [
      ui.PopupMenuItem(
        label: store.maofanMissing
            ? tr("NAT 探测不可用")
            : _testingNat
            ? tr("NAT 检测中…")
            : tr("MaoFan NAT 探测"),
        glyph: AppIcons.bolt,
        onPressed: store.maofanMissing || _testingNat ? null : _triggerNat,
      ),
      ui.PopupMenuItem(
        label: tr("UPnP 后台设置"),
        glyph: AppIcons.settings,
        section: const ui.PopupMenuSection(),
        onPressed: _openBackendConfig,
      ),
      ui.PopupMenuItem(
        label: tr("访问控制规则 (ACL)"),
        glyph: AppIcons.shield,
        onPressed: _openAclRules,
      ),
    ];

    final content = ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final snap = store.snapshot;
        final nat = store.activeWan?.nat ?? snap?.nat;
        final natDesc = FormatUtils.describeNat(
          nat,
          running: (snap?.natRunning ?? false) || _testingNat,
        );
        final upnpCfg = store.upnpConfig;
        final rules = store.upnpRules;
        final bottomPad = MediaQuery.paddingOf(context).bottom;
        final topInset = widget.asPage
            ? (MediaQuery.paddingOf(context).top + 8)
            : sheetBodyTopInset(context);

        return SingleChildScrollView(
          primary: true,
          padding: EdgeInsets.fromLTRB(
            16,
            topInset,
            16,
            bottomPad + 20,
          ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 2x2 Bento summary matching FlClash Screenshot 1
                BentoTwoColumn(
                  gap: 10,
                  left: SheetStatTile(
                    value: store.maofanMissing ? tr("不可用") : natDesc.label,
                    label: store.maofanMissing ? tr("NAT 探测") : nat?.mappedIp != null
                        ? '${nat!.mappedIp}${nat.mappedPort != null ? ':${nat.mappedPort}' : ''}'
                        : tr("点击探测 NAT"),
                    valueColor: store.maofanMissing ? cs.onSurfaceVariant : statusPalette(
                      context,
                      toneFromKey(natDesc.tone),
                    ).fg,
                    onPressed: store.maofanMissing || _testingNat ? null : _triggerNat,
                  ),
                  right: SheetStatTile(
                    value: '${rules.length}',
                    label: tr("活跃 UPnP 映射"),
                  ),
                ),
                const SizedBox(height: 16),

                // UPnP Service Toggle & Backend Navigation (Screenshot 1 section card)
                SheetSectionCard(
                  title: tr("服务与配置"),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr("UPnP / NAT-PMP 服务"),
                              style: ui.AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ),
                          ui.Switch(
                            value: upnpCfg?.enabled ?? rules.isNotEmpty,
                            onChanged: _togglingUpnp
                                ? null
                                : _toggleUpnpEnabled,
                          ),
                        ],
                      ),
                    ),
                    const ui.Divider(height: 8),
                    ui.PressRegion(
                      onTap: _openBackendConfig,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr("UPnP 后台设置"),
                                style: ui.AppTextStyle.subheadline.of(context),
                              ),
                            ),
                            Text(
                              upnpCfg == null
                                  ? '--'
                                  : '${upnpCfg.externalIface} · :${upnpCfg.port}',
                              style: ui.AppTextStyle.caption1
                                  .of(context)
                                  .toTabular
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                            const SizedBox(width: 6),
                            ui.GlyphIcon(
                              ui.Glyphs.chevronForward,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const ui.Divider(height: 8),
                    ui.PressRegion(
                      onTap: _openAclRules,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr("访问控制规则 (ACL)"),
                                style: ui.AppTextStyle.subheadline.of(context),
                              ),
                            ),
                            Text(
                              tr("{0} 条", [upnpCfg?.permRules.length ?? 0]),
                              style: ui.AppTextStyle.caption1
                                  .of(context)
                                  .toTabular
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                            const SizedBox(width: 6),
                            ui.GlyphIcon(
                              ui.Glyphs.chevronForward,
                              size: 16,
                              color: cs.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                SheetSectionCard(
                  title: tr("活跃映射 ({0})", [rules.length]),
                  padding: rules.isEmpty
                      ? const EdgeInsets.symmetric(vertical: 22)
                      : const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                  children: [
                    if (rules.isEmpty)
                      Center(
                        child: Text(
                          tr("暂无活跃映射"),
                          style: ui.AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      )
                    else
                      for (var i = 0; i < rules.length; i++) ...[
                        if (i > 0)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10),
                            child: ui.Divider(height: 1),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 3,
                                  children: [
                                    Row(
                                      spacing: 6,
                                      children: [
                                        ui.TonalChip(
                                          label: rules[i].proto,
                                          color: cs.primaryContainer,
                                          foregroundColor:
                                              cs.onPrimaryContainer,
                                        ),
                                        Expanded(
                                          child: Text(
                                            rules[i].descr,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ui.AppTextStyle.footnote.of(
                                              context,
                                              emphasized: true,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      ':${rules[i].extPort} → ${rules[i].intAddr}:${rules[i].intPort}',
                                      style: ui.AppTextStyle.caption2
                                          .of(context)
                                          .toTabular
                                          .copyWith(
                                            color: cs.onSurfaceVariant,
                                            fontFamily: 'monospace',
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              ui.IconButton(
                                tooltip: tr("删除"),
                                onPressed: _deletingNum == rules[i].num
                                    ? null
                                    : () => _deleteRule(rules[i]),
                                icon: ui.GlyphIcon(
                                  AppIcons.trash,
                                  size: 17,
                                  color: cs.destructive,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                  ],
                ),
              ],
            ),
          );
        },
      );

    if (widget.asPage) {
      return ui.PrismScaffold(
        backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
        topBackdrop: const TopThemeGradient(),
        bar: RouterScaffoldBar(
          showBack: true,
          title: Text(tr("UPnP 与 NAT")),
          loading: store.busyNotifier,
          pillActions: pillActions,
          menuItemsBuilder: buildMenu,
        ),
        body: content,
      );
    }

    return FlClashSheetScaffold(
      title: 'NAT / UPnP',
      loading: store.busyNotifier,
      pillActions: pillActions,
      menuItemsBuilder: buildMenu,
      body: content,
    );
  }
}

class _UpnpBackendConfigPage extends StatefulWidget {
  const _UpnpBackendConfigPage({required this.store, this.asPage = false});

  final RouterStore store;
  final bool asPage;

  @override
  State<_UpnpBackendConfigPage> createState() => _UpnpBackendConfigPageState();
}

class _UpnpBackendConfigPageState extends State<_UpnpBackendConfigPage> {
  late UpnpConfig _cfg;
  late final TextEditingController _extIfCtrl;
  late final TextEditingController _intIfCtrl;
  late final TextEditingController _downCtrl;
  late final TextEditingController _upCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _cleanThreshCtrl;
  late final TextEditingController _cleanIntCtrl;
  late final TextEditingController _leaseCtrl;
  late final TextEditingController _urlCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _cfg = widget.store.upnpConfig ?? const UpnpConfig();
    _extIfCtrl = TextEditingController(text: _cfg.externalIface);
    _intIfCtrl = TextEditingController(text: _cfg.internalIface);
    _downCtrl = TextEditingController(text: '${_cfg.download}');
    _upCtrl = TextEditingController(text: '${_cfg.upload}');
    _portCtrl = TextEditingController(text: '${_cfg.port}');
    _cleanThreshCtrl = TextEditingController(text: '${_cfg.cleanThreshold}');
    _cleanIntCtrl = TextEditingController(text: '${_cfg.cleanInterval}');
    _leaseCtrl = TextEditingController(text: _cfg.leaseFile);
    _urlCtrl = TextEditingController(text: _cfg.presentationUrl);
  }

  @override
  void dispose() {
    _extIfCtrl.dispose();
    _intIfCtrl.dispose();
    _downCtrl.dispose();
    _upCtrl.dispose();
    _portCtrl.dispose();
    _cleanThreshCtrl.dispose();
    _cleanIntCtrl.dispose();
    _leaseCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final next = _cfg.copyWith(
      externalIface: _extIfCtrl.text.trim(),
      internalIface: _intIfCtrl.text.trim(),
      download: int.tryParse(_downCtrl.text.trim()) ?? _cfg.download,
      upload: int.tryParse(_upCtrl.text.trim()) ?? _cfg.upload,
      port: int.tryParse(_portCtrl.text.trim()) ?? _cfg.port,
      cleanThreshold:
          int.tryParse(_cleanThreshCtrl.text.trim()) ?? _cfg.cleanThreshold,
      cleanInterval:
          int.tryParse(_cleanIntCtrl.text.trim()) ?? _cfg.cleanInterval,
      leaseFile: _leaseCtrl.text.trim(),
      presentationUrl: _urlCtrl.text.trim(),
    );
    final res = await widget.store.saveUpnpConfig(next);
    if (mounted) {
      setState(() => _saving = false);
      showActionToast(context, res);
      if (res.ok) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final ifaceOptions = widget.store.snapshot?.settings.interfaces ?? const [];
    final saveBtn = GlassCircleButton(
      tooltip: tr("保存并重启 UPnP"),
      isSelected: true,
      onPressed: _saving ? null : _save,
      icon: const ui.GlyphIcon(ui.Glyphs.check, size: 19),
    );
    final body = Builder(
      builder: (context) {
        final bottomPad = MediaQuery.paddingOf(context).bottom;
        final topInset = widget.asPage
            ? (MediaQuery.paddingOf(context).top + 8)
            : sheetBodyTopInset(context);
        return ui.FilledInputTheme(
          borderRadius: ui.AppRadius.all(14),
          child: SingleChildScrollView(
            primary: true,
            padding: EdgeInsets.fromLTRB(
              16,
              topInset,
              16,
              bottomPad + 24,
            ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetSectionCard(
                    children: [
                      SettingsToggleRow(
                        label: tr("启用 UPnP 服务"),
                        value: _cfg.enabled,
                        onChanged: (v) =>
                            setState(() => _cfg = _cfg.copyWith(enabled: v)),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("UPnP 协议"),
                        value: _cfg.enableUpnp,
                        onChanged: (v) =>
                            setState(() => _cfg = _cfg.copyWith(enableUpnp: v)),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: 'NAT-PMP / PCP',
                        value: _cfg.enableNatpmp,
                        onChanged: (v) => setState(
                          () => _cfg = _cfg.copyWith(enableNatpmp: v),
                        ),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("安全模式"),
                        value: _cfg.secureMode,
                        onChanged: (v) =>
                            setState(() => _cfg = _cfg.copyWith(secureMode: v)),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("IGDv1 兼容模式"),
                        value: _cfg.igdv1,
                        onChanged: (v) =>
                            setState(() => _cfg = _cfg.copyWith(igdv1: v)),
                      ),
                      const ui.Divider(height: 8),
                      SettingsToggleRow(
                        label: tr("详细日志输出"),
                        value: _cfg.logOutput,
                        onChanged: (v) =>
                            setState(() => _cfg = _cfg.copyWith(logOutput: v)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("外部接口")),
                            ui.TextField(controller: _extIfCtrl),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("内部接口")),
                            ui.TextField(controller: _intIfCtrl),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (ifaceOptions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final opt in ifaceOptions)
                          if (opt.name != 'lan')
                            ui.Chip(
                              label: opt.name,
                              selected: _extIfCtrl.text.trim() == opt.name,
                              onPressed: () =>
                                  setState(() => _extIfCtrl.text = opt.name),
                            ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("下行速率 (KB/s)")),
                            ui.TextField(
                              controller: _downCtrl,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("上行速率 (KB/s)")),
                            ui.TextField(
                              controller: _upCtrl,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("监听端口")),
                            ui.TextField(
                              controller: _portCtrl,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("清理阈值")),
                            ui.TextField(
                              controller: _cleanThreshCtrl,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SheetFieldLabel(tr("清理间隔(s)")),
                            ui.TextField(
                              controller: _cleanIntCtrl,
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SheetFieldLabel(tr("租约文件")),
                  ui.TextField(controller: _leaseCtrl),
                  const SizedBox(height: 12),
                  SheetFieldLabel(tr("展示地址")),
                  ui.TextField(
                    controller: _urlCtrl,
                    decoration: ui.InputDecoration(hintText: tr("可选")),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ui.FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? tr("应用中…") : tr("保存并重启 UPnP")),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );

    if (widget.asPage) {
      return ui.PrismScaffold(
        backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
        topBackdrop: const TopThemeGradient(),
        bar: RouterScaffoldBar(
          showBack: true,
          title: Text(tr("UPnP 后台设置")),
          accentAction: saveBtn,
        ),
        body: body,
      );
    }

    return FlClashSheetScaffold(
      title: tr("UPnP 后台设置"),
      showBack: true,
      accentAction: saveBtn,
      body: body,
    );
  }
}

class _UpnpAclRulesPage extends StatefulWidget {
  const _UpnpAclRulesPage({required this.store, this.asPage = false});

  final RouterStore store;
  final bool asPage;

  @override
  State<_UpnpAclRulesPage> createState() => _UpnpAclRulesPageState();
}

class _UpnpAclRulesPageState extends State<_UpnpAclRulesPage> {
  String? _busySec;

  Future<void> _addRuleDialog() async {
    final extCtrl = TextEditingController(text: '1024-65535');
    final addrCtrl = TextEditingController(text: '0.0.0.0/0');
    final intCtrl = TextEditingController(text: '1024-65535');
    final commentCtrl = TextEditingController();
    var action = 'allow';

    final ok = await ui.showFloatingDialog<bool>(
      context: context,
      child: StatefulBuilder(
        builder: (ctx, setLocal) => ui.AlertDialog(
          title: tr("新增访问控制规则"),
          hasFields: true,
          actions: [
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr("取消")),
            ),
            ui.TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr("添加")),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              ui.SegmentedControl<String>(
                value: action,
                segments: [('allow', tr("允许")), ('deny', tr("拒绝"))],
                onChanged: (v) => setLocal(() => action = v),
              ),
              ui.TextField(
                controller: extCtrl,
                decoration: ui.InputDecoration(hintText: tr("外部端口范围")),
              ),
              ui.TextField(
                controller: addrCtrl,
                decoration: ui.InputDecoration(hintText: tr("内部 CIDR")),
              ),
              ui.TextField(
                controller: intCtrl,
                decoration: ui.InputDecoration(hintText: tr("内部端口范围")),
              ),
              ui.TextField(
                controller: commentCtrl,
                decoration: ui.InputDecoration(hintText: tr("备注（可选）")),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      final res = await widget.store.addUpnpPermRule(
        action: action,
        extPorts: extCtrl.text,
        intAddr: addrCtrl.text,
        intPorts: intCtrl.text,
        comment: commentCtrl.text,
      );
      if (mounted) showActionToast(context, res);
    }
    extCtrl.dispose();
    addrCtrl.dispose();
    intCtrl.dispose();
    commentCtrl.dispose();
  }

  Future<void> _deleteRule(UpnpPermRule r) async {
    setState(() => _busySec = r.section);
    final res = await widget.store.deleteUpnpPermRule(r.section);
    if (mounted) {
      setState(() => _busySec = null);
      showActionToast(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final addAction = [
      ui.IconButton(
        tooltip: tr("新增规则"),
        onPressed: _addRuleDialog,
        icon: const ui.GlyphIcon(AppIcons.plus, size: 20),
      ),
    ];
    final body = ListenableBuilder(
      listenable: widget.store.networkRevision,
      builder: (context, _) {
        final rules = widget.store.upnpConfig?.permRules ?? const [];
        final bottomPad = MediaQuery.paddingOf(context).bottom;
        final topInset = widget.asPage
            ? (MediaQuery.paddingOf(context).top + 8)
            : sheetBodyTopInset(context);
        return SingleChildScrollView(
          primary: true,
          padding: EdgeInsets.fromLTRB(
            16,
            topInset,
            16,
            bottomPad + 24,
          ),
            child: rules.isEmpty
                ? DashboardCard(
                    radius: 22,
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(
                      child: Text(
                        tr("暂无 ACL 规则"),
                        style: ui.AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      for (final r in rules)
                        DashboardCard(
                          radius: 20,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              StatusPill(
                                label: r.action == 'allow' ? tr("允许") : tr("拒绝"),
                                tone: r.action == 'allow'
                                    ? StatusTone.success
                                    : StatusTone.error,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      r.comment.isNotEmpty
                                          ? r.comment
                                          : '${r.intAddr} · ${r.extPorts}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.footnote.of(
                                        context,
                                        emphasized: true,
                                      ),
                                    ),
                                    Text(
                                      tr("外:{0} → {1}:{2}", [r.extPorts, r.intAddr, r.intPorts]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: ui.AppTextStyle.caption2
                                          .of(context)
                                          .toTabular
                                          .copyWith(
                                            color: cs.onSurfaceVariant,
                                            fontFamily: 'monospace',
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              ui.IconButton(
                                tooltip: tr("删除"),
                                onPressed: _busySec == r.section
                                    ? null
                                    : () => _deleteRule(r),
                                icon: ui.GlyphIcon(
                                  AppIcons.trash,
                                  size: 16,
                                  color: cs.destructive,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          );
        },
      );

    if (widget.asPage) {
      return ui.PrismScaffold(
        backgroundColor: ui.SurfaceLevel.page.colorOf(cs),
        topBackdrop: const TopThemeGradient(),
        bar: RouterScaffoldBar(
          showBack: true,
          title: Text(tr("访问控制规则")),
          pillActions: addAction,
        ),
        body: body,
      );
    }

    return FlClashSheetScaffold(
      title: tr("访问控制规则"),
      showBack: true,
      pillActions: addAction,
      body: body,
    );
  }
}
