import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/format_utils.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/perf_utils.dart';
import '../ui/proxy_components.dart';
import 'network_view.dart';
import 'openwrt_config_pages.dart';
import 'packages_view.dart';
import 'realtime_stats_page.dart';
import 'settings_view.dart';

/// 4th bottom NavigationDock tab (`配置`): grouped OpenWrt & MaoFan router
/// configuration rows. Every row pushes a full-size secondary page via
/// [ui.CardPageRoute].
class ConfigTabView extends StatefulWidget {
  const ConfigTabView({
    super.key,
    required this.store,
    this.controller,
    this.pageController,
    this.activeTabListenable,
    this.tabIndex,
  });

  final RouterStore store;
  final ScrollController? controller;
  final PageController? pageController;
  final ValueListenable<int>? activeTabListenable;
  final int? tabIndex;

  @override
  State<ConfigTabView> createState() => _ConfigTabViewState();
}

class _ConfigTabViewState extends State<ConfigTabView> {
  late TabVisibilityListenable _viewListenable;

  RouterStore get store => widget.store;
  ScrollController? get controller => widget.controller;

  TabVisibilityListenable _createListenable() => TabVisibilityListenable(
    sources: [
      widget.store.snapshotRevision,
      widget.store.networkRevision,
      widget.store.systemRevision,
      widget.store.profilesRevision,
    ],
    pageController: widget.pageController,
    activeTabListenable: widget.activeTabListenable,
    tabIndex: widget.tabIndex,
  );

  @override
  void initState() {
    super.initState();
    _viewListenable = _createListenable();
  }

  @override
  void didUpdateWidget(covariant ConfigTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.pageController != widget.pageController ||
        oldWidget.activeTabListenable != widget.activeTabListenable ||
        oldWidget.tabIndex != widget.tabIndex) {
      _viewListenable.dispose();
      _viewListenable = _createListenable();
    }
  }

  @override
  void dispose() {
    _viewListenable.dispose();
    super.dispose();
  }

  void _push(BuildContext context, Widget page) {
    dismissKeyboardFocus();
    Navigator.of(context).push(ui.CardPageRoute<void>(builder: (_) => page));
  }

  Future<void> _confirmReboot(BuildContext context) async {
    dismissKeyboardFocus();
    final ok = await showConfirmDialog(
      context,
      title: '确认重启路由器',
      message: '路由器将断开所有网络连接并重新启动，确定立即重启吗？',
      confirmLabel: '立即重启',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final res = await store.rebootRouter();
    if (context.mounted) showActionToast(context, res);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _viewListenable,
      builder: (context, _) {
        final cs = context.colorScheme;
        final snap = store.snapshot;
        final topPad = MediaQuery.paddingOf(context).top;
        final wanName = snap?.wan.name.toUpperCase() ?? '--';
        final natInfo = store.activeWan?.nat ?? snap?.nat;
        final natLabel = natInfo != null
            ? FormatUtils.describeNat(natInfo, running: snap?.natRunning ?? false)
                  .label
            : '${store.upnpRules.length} 条映射';

        return ListView(
          controller: controller,
          padding: EdgeInsets.fromLTRB(16, topPad + 10, 16, 114),
          children: [
            SheetSectionCard(
              title: '网络与转发',
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              children: [
                _ConfigRow(
                  glyph: AppIcons.globe,
                  accent: const Color(0xFF3B82F6),
                  title: '网络接口',
                  subtitle: 'WAN $wanName · 静态地址 / PPPOE / DHCP',
                  onTap: () => _push(context, InterfacesPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.wifi,
                  accent: const Color(0xFF0EA5E9),
                  title: '无线网络',
                  subtitle: '${snap?.radios.length ?? 0} 个射频 · SSID 与信道管理',
                  onTap: () => _push(context, WirelessPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.firewall,
                  accent: const Color(0xFFF97316),
                  title: '防火墙',
                  subtitle: '区域转发 / 端口转发 / 通信规则 / NAT',
                  onTap: () => _push(context, FirewallPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.shield,
                  accent: const Color(0xFF8B5CF6),
                  title: 'UPnP 与 NAT',
                  subtitle: '$natLabel · UPnP 映射与后台 ACL',
                  onTap: () => _push(context, NatUpnpPage(store: store)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SheetSectionCard(
              title: 'OpenWrt 系统管理',
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              children: [
                _ConfigRow(
                  glyph: AppIcons.packageBox,
                  accent: const Color(0xFF10B981),
                  title: '软件包',
                  subtitle: '软件列表 / 更新 / 上传安装 / 软件源配置',
                  onTap: () => _push(context, PackagesPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.scheduleClock,
                  accent: const Color(0xFFF59E0B),
                  title: '定时重启',
                  subtitle: 'Autoreboot 计划与 Crontab 任务',
                  onTap: () =>
                      _push(context, ScheduledRebootPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.settings,
                  accent: const Color(0xFF6366F1),
                  title: '系统',
                  subtitle: '主机名 / 时区 / NTP / 日志与指示灯',
                  onTap: () => _push(context, SystemSettingsPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.keyShield,
                  accent: const Color(0xFFEC4899),
                  title: '管理权',
                  subtitle: '管理员密码 / Dropbear SSH / SSH 公钥',
                  onTap: () => _push(context, AdminPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.backupCloud,
                  accent: const Color(0xFF14B8A6),
                  title: '备份与更新',
                  subtitle: '配置备份恢复 / 出厂重置 / 刷写固件',
                  onTap: () => _push(context, BackupFlashPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.bolt,
                  accent: const Color(0xFF06B6D4),
                  title: '系统服务',
                  subtitle: store.services.isNotEmpty
                      ? '${store.services.where((s) => s.running).length} 项服务运行中'
                      : '启动脚本启停与开机自启',
                  onTap: () => _push(context, ServicesPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.terminal,
                  accent: const Color(0xFF64748B),
                  title: '系统日志',
                  subtitle: store.syslog.isNotEmpty
                      ? '最近 ${store.syslog.length} 条内核与系统日志'
                      : '查看系统环形缓冲区日志',
                  onTap: () => _push(context, SyslogPage(store: store)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SheetSectionCard(
              title: '面板与状态',
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              children: [
                _ConfigRow(
                  glyph: AppIcons.system,
                  accent: cs.primary,
                  title: 'MaoFan 面板配置',
                  subtitle: store.hasMaofanUpdate
                      ? '发现新版本 v${store.maofanLatestRelease!.version} · 点击在线升级'
                      : '监控接口 WAN：${snap?.settings.wan ?? 'auto'}',
                  trailing: store.hasMaofanUpdate
                      ? StatusPill(
                          label: 'v${store.maofanLatestRelease!.version}',
                          tone: StatusTone.warning,
                          compact: true,
                          showDot: true,
                        )
                      : null,
                  onTap: () => _push(context, MaofanSettingsPage(store: store)),
                ),
                const ProxyInsetDivider(indent: 14),
                _ConfigRow(
                  glyph: AppIcons.realtimeChart,
                  accent: const Color(0xFFEF4444),
                  title: '实时系统信息',
                  subtitle: '系统负载 / 接口流量 / 无线速率 / Conntrack',
                  onTap: () => _push(context, RealtimeStatsPage(store: store)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DashboardCard(
              radius: 22,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  DashboardBlock(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    child: Column(
                      children: [
                        KeyValueRow(
                          label: '型号',
                          value: snap?.board.model ?? '--',
                        ),
                        const ui.Divider(height: 1),
                        KeyValueRow(
                          label: '目标架构',
                          value: snap?.board.target ?? '--',
                        ),
                        const ui.Divider(height: 1),
                        KeyValueRow(
                          label: '固件版本',
                          value: snap?.board.release ?? '--',
                        ),
                        const ui.Divider(height: 1),
                        KeyValueRow(
                          label: '内核版本',
                          value: snap?.board.kernel ?? '--',
                        ),
                        const ui.Divider(height: 1),
                        KeyValueRow(
                          label: '运行时长',
                          value: snap != null
                              ? FormatUtils.formatUptime(snap.uptime)
                              : '--',
                        ),
                        const ui.Divider(height: 1),
                        KeyValueRow(
                          label: '当前节点',
                          value:
                              '${store.username}@${store.activeProfile?.displayAddress ?? store.host.replaceFirst(RegExp(r'^https?://'), '')}',
                          mono: true,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 46,
                    child: ui.FilledButton(
                      style: ui.ButtonStyle.from(
                        backgroundColor: cs.destructive,
                        foregroundColor: const Color(0xFFFFFFFF),
                      ),
                      onPressed: () => _confirmReboot(context),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          ui.GlyphIcon(
                            AppIcons.power,
                            size: 17,
                            color: Color(0xFFFFFFFF),
                          ),
                          Text('重启路由器'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ConfigRow extends StatelessWidget {
  const _ConfigRow({
    required this.glyph,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final ui.Glyph glyph;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ui.PressSurface(
      fill: const Color(0x00000000),
      shape: ui.AppShape.all(18),
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          spacing: 12,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: ShapeDecoration(
                color: accent.withValues(alpha: 0.16),
                shape: ui.AppShape.all(11),
              ),
              alignment: Alignment.center,
              child: ui.GlyphIcon(glyph, size: 19, color: accent),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ui.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            ?trailing,
            ui.GlyphIcon(
              ui.Glyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
