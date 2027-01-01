import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/ios_control.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/app_logger.dart';
import '../data/router_store.dart';
import '../ui/dashboard_chrome.dart';

import 'package:maofan_router/ui/language.dart';

class UuBoosterPage extends StatefulWidget {
  const UuBoosterPage({super.key, required this.store});
  final RouterStore store;

  @override
  State<UuBoosterPage> createState() => _UuBoosterPageState();
}

class _UuBoosterPageState extends State<UuBoosterPage> {
  late final original = widget.store.uuBooster;
  late final int session;

  @override
  void initState() {
    super.initState();
    AppLogger.instance.event('uu.page.open');
    session = widget.store.sessionGen;
  }

  late final options = {
    ...original.options,
    'enabled': original.enabled ? '1' : '0',
  };
  final fields = <String, TextEditingController>{};
  bool saving = false;

  @override
  void dispose() {
    AppLogger.instance.event('uu.page.close');
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget field(String key, String title) {
    final value = options[key];
    final controller = fields.putIfAbsent(
      key,
      () => TextEditingController(
        text: value is List ? value.join(' ') : value?.toString() ?? '',
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetFieldLabel(title),
        ui.TextField(controller: controller),
      ],
    );
  }

  Widget choice(
    String key,
    String title,
    Map<String, String> labels, {
    String? fallback,
  }) {
    final selected = options[key] ?? fallback ?? labels.keys.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SheetFieldLabel(title),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in labels.entries)
              ui.Chip(
                label: e.value,
                selected: selected == e.key,
                onPressed: () => setState(() => options[key] = e.key),
              ),
          ],
        ),
      ],
    );
  }

  Widget toggle(String key, String title) => Row(
    children: [
      Expanded(child: Text(title)),
      ui.Switch(
        value: options[key] == '1',
        onChanged: (v) => setState(() => options[key] = v ? '1' : '0'),
      ),
    ],
  );

  Future<void> save() async {
    if (saving) return;
    final current = widget.store.uuBooster;
    if (session != widget.store.sessionGen ||
        original.configName != current.configName ||
        original.section != current.section) {
      showToast(context, tr('配置已变化，请重新打开'));
      return;
    }
    final changes = <String, dynamic>{
      for (final e in options.entries)
        if (e.key != 'enabled' && e.value != original.options[e.key])
          e.key: e.value,
      if (options['enabled'] != (original.enabled ? '1' : '0'))
        'enabled': options['enabled'],
    };
    for (final e in fields.entries) {
      final key = e.key;
      final value = e.value.text.trim();
      final old = original.options[key];
      if (value == (old is List ? old.join(' ') : old ?? '')) continue;
      if (key == 'device_ip' || key == 'device_mac') {
        final items = value
            .split(RegExp(r'[,，\s]+'))
            .where((v) => v.isNotEmpty)
            .toSet()
            .toList();
        if (items.any(
          (v) => key == 'device_ip'
              ? InternetAddress.tryParse(v) == null
              : !RegExp(r'^(?:[a-fA-F0-9]{2}:){5}[a-fA-F0-9]{2}$').hasMatch(v),
        )) {
          showToast(context, tr("请检查 IP 或 MAC 地址"));
          return;
        }
        changes[key] = items;
      } else {
        if (key.startsWith('oc_')) {
          final number = int.tryParse(value) ?? 0;
          if (number < 1 || number > (key == 'oc_interval' ? 60 : 32)) {
            showToast(context, tr("请检查数值范围"));
            return;
          }
        }
        changes[key] = value;
      }
    }
    setState(() => saving = true);
    final result = await widget.store.saveUuBooster(changes);
    if (!mounted) return;
    setState(() => saving = false);
    showActionToast(context, result);
    if (result.ok) Navigator.of(context).pop();
  }

  Widget group(List<Widget> children) => DashboardCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: children,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return ui.PrismScaffold(
      bar: RouterScaffoldBar(
        showBack: true,
        title: Text(tr("UU 游戏加速器")),
        backgroundColor: IOSControl.enabled
            ? ui.Theme.of(context).scaffoldBackgroundColor
            : null,
      ),
      body: Builder(
        builder: (context) => AbsorbPointer(
          absorbing: saving,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.paddingOf(context).top + 12,
              16,
              48,
            ),
            children: [
              ListenableBuilder(
                listenable: store.appsRevision,
                builder: (context, _) {
                  final uu = store.uuBooster;
                  return group([
                    CardSectionTitle(
                      title: uu.phase,
                      trailing: ui.TonalButton(
                        label: tr("刷新"),
                        onPressed: store.loadingApps
                            ? null
                            : () => store.refreshApps(),
                      ),
                    ),
                    if (uu.status['boosted'] != null)
                      Text(tr("加速中：{0}", [uu.status['boosted']])),
                    Text(tr("就绪后，在 UU 手机客户端绑定路由器并选择设备。")),
                  ]);
                },
              ),
              const SizedBox(height: 12),
              group([
                toggle('enabled', tr("启用加速器")),
                if (original.isUuPlugin && !original.serviceOnly) ...[
                  field('model', tr("路由器名称")),
                  toggle('addfw', tr("自动配置防火墙")),
                  choice('arch', tr("加速范围"), {
                    'auto': tr("游戏主机"),
                    'oem': tr("主机、电脑和手机"),
                  }),
                  if (options['arch'] == 'oem')
                    choice('oem_model', tr("厂商机型"), {
                      'h3c-nx30pro': 'H3C NX30 Pro',
                      'h3c-bx54': 'H3C BX54',
                    })
                  else
                    choice('arch_force', tr("CPU 架构"), {
                      '': tr("自动"),
                      for (final arch in [
                        'x86_64',
                        'aarch64',
                        'arm',
                        'mipsel',
                        'mipseb',
                      ])
                        arch: arch,
                    }),
                ],
              ]),
              if (original.isUuPlugin && !original.serviceOnly) ...[
                const SizedBox(height: 12),
                group([
                  CardSectionTitle(title: tr("代理共存")),
                  for (final proxy in {
                    'openclash': 'OpenClash',
                    'passwall': 'PassWall',
                    'homeproxy': 'HomeProxy',
                    'nikki': 'Nikki',
                    'ssrplus': 'SSR Plus',
                    'ua3f': 'UA3F',
                  }.entries)
                    choice(
                      '${proxy.key}_mode',
                      proxy.value,
                      {
                        'off': tr('关闭功能'),
                        'cooperative': proxy.key == 'passwall'
                            ? tr("保留 DNS")
                            : tr("协同分流"),
                        if (!['passwall', 'ua3f'].contains(proxy.key))
                          'bypass': tr("整机绕过"),
                      },
                      fallback: proxy.key == 'passwall' ? 'off' : 'cooperative',
                    ),
                  field('oc_interval', tr("检查间隔（1–60 秒）")),
                  field('oc_min_prefix', tr("最小前缀长度（1–32）")),
                ]),
                const SizedBox(height: 12),
                group([
                  choice('device_mode', tr("设备可见范围"), {
                    'all': tr("全部"),
                    'blacklist': tr("黑名单"),
                    'whitelist': tr("白名单"),
                  }),
                  if ([
                    'whitelist',
                    'blacklist',
                  ].contains(options['device_mode'])) ...[
                    field('device_ip', tr("IP 地址（空格分隔）")),
                    field('device_mac', tr("MAC 地址（空格分隔）")),
                  ],
                ]),
              ],
              const SizedBox(height: 16),
              ui.TonalButton(
                label: tr("保存并应用"),
                onPressed: saving ? null : save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
