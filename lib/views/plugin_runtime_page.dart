import 'package:flutter/widgets.dart';

import '../data/plugin_runtime.dart';
import '../data/router_store.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/language.dart';
import '../ui/plugin_brand.dart';

export '../ui/plugin_brand.dart';
import '../ui/proxy_components.dart';
import 'openclash/openclash_workspace.dart';

class PluginEntry extends StatelessWidget {
  const PluginEntry({
    super.key,
    required this.store,
    required this.plugin,
    required this.busy,
    required this.control,
  });
  final RouterStore store;
  final PluginRuntime plugin;
  final bool busy;
  final ValueChanged<String> control;

  @override
  Widget build(BuildContext context) {
    final p = plugin;
    return ServiceAppEntryCard(
      title: p.title,
      running: p.running,
      busy: busy,
      statusKnown: p.manageable,
      iconBackground: Color(p.id == 'momo' ? 0xFF437966 : 0xFF6055B8),
      icon: PluginMonogram(id: p.id),
      pills: [
        if (!p.conflict)
          StatusPill(label: p.core, tone: StatusTone.info, compact: true),
        if (!p.conflict && p.profile.isNotEmpty)
          StatusPill(
            label: p.profile.split('/').last,
            tone: StatusTone.muted,
            compact: true,
          ),
        if (p.conflict)
          StatusPill(label: tr('版本冲突'), tone: StatusTone.warning, compact: true)
        else if (p.running && p.controller == null)
          StatusPill(
            label: tr('控制器不可用'),
            tone: StatusTone.muted,
            compact: true,
          ),
      ],
      onToggle: (on) => control(on ? 'start' : 'stop'),
      onRestart: () => control('restart'),
      restartLabel: tr('重启服务'),
      openLabel: tr('控制面板'),
      showOpenWhenStopped: true,
      openBuilder: (_, _) => OpenClashPage(store: store, plugin: p),
    );
  }
}
