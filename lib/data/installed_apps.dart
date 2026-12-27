part of 'ubus_client.dart';

/// Generic discovered LuCI / iStoreOS application card entry for `AppsView`.
class InstalledRouterApp {
  const InstalledRouterApp({
    required this.id,
    required this.title,
    this.serviceName,
    this.luciPath,
    this.running = false,
    this.enabled = false,
    this.category = 'service',
  });

  final String id;
  final String title;
  final String? serviceName;
  final String? luciPath;
  final bool running;
  final bool enabled;
  final String category;

  bool get hasService => serviceName != null && serviceName!.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (serviceName != null) 'serviceName': serviceName,
    if (luciPath != null) 'luciPath': luciPath,
    'running': running,
    'enabled': enabled,
    'category': category,
  };

  factory InstalledRouterApp.fromJson(Map<String, dynamic> json) =>
      InstalledRouterApp(
        id: asStr(json['id']) ?? '',
        title: asStr(json['title']) ?? '',
        serviceName: asStr(json['serviceName']),
        luciPath: asStr(json['luciPath']),
        running: asBool(json['running']),
        enabled: asBool(json['enabled']),
        category: asStr(json['category']) ?? 'service',
      );
}

class _KnownAppMeta {
  const _KnownAppMeta({
    required this.title,
    required this.luciPath,
    this.serviceAliases = const [],
    this.category = 'service',
  });

  final String title;
  final String luciPath;
  final List<String> serviceAliases;
  final String category;
}

extension InstalledAppsApi on UbusClient {
  /// Apps already handled by dedicated first-class cards in `AppsView`.
  static const _dedicatedAppIds = <String>{
    'openclash',
    'passwall',
    'passwall2',
    'homeproxy',
    'samba',
    'samba4',
    'ksmbd',
    'uuplugin',
    'uugamebooster',
  };

  /// Core OpenWrt / LuCI / iStoreOS base modules that belong in Config/System
  /// rather than the third-party Apps hub.
  static const _ignoredSystemIds = <String>{
    'admin',
    'api',
    'arpbind',
    'autoreboot',
    'base',
    'boot',
    'bootcount',
    'commands',
    'compat',
    'cron',
    'diag',
    'dnsmasq',
    'done',
    'dropbear',
    'firewall',
    'fixconfig',
    'fstab',
    'gpio_switch',
    'index',
    'istore-init',
    'led',
    'linkmount',
    'log',
    'luci',
    'maofan',
    'maofan-collector',
    'miniupnpd',
    'network',
    'network_guide',
    'nginx',
    'nlbwmon',
    'odhcpd',
    'opkg',
    'package-manager',
    'packet_steering',
    'php8-fpm',
    'quickstart',
    'rpc',
    'rpcd',
    'servicectl',
    'status',
    'sysctl',
    'sysfixtime',
    'sysntpd',
    'system',
    'taskd',
    'ucitrack',
    'uhttpd',
    'umount',
    'upnp',
    'urandom_seed',
    'urngd',
    'wol',
    'wolultra',
    'wpad',
  };

  static const _knownCatalog = <String, _KnownAppMeta>{
    'store': _KnownAppMeta(
      title: 'iStore 应用商店',
      luciPath: 'admin/store',
      category: 'store',
    ),
    'istorex': _KnownAppMeta(
      title: 'iStoreX',
      luciPath: 'admin/istorex',
      category: 'store',
    ),
    'dockerman': _KnownAppMeta(
      title: 'Docker',
      luciPath: 'admin/docker/overview',
      serviceAliases: ['dockerd', 'docker'],
      category: 'docker',
    ),
    'diskman': _KnownAppMeta(
      title: 'DiskMan 磁盘管理',
      luciPath: 'admin/system/diskman',
      category: 'nas',
    ),
    'unishare': _KnownAppMeta(
      title: '易共享 (UniShare)',
      luciPath: 'admin/nas/unishare',
      serviceAliases: ['unishare'],
      category: 'nas',
    ),
    'alist': _KnownAppMeta(
      title: 'AList',
      luciPath: 'admin/services/alist',
      serviceAliases: ['alist'],
      category: 'nas',
    ),
    'openlist': _KnownAppMeta(
      title: 'OpenList',
      luciPath: 'admin/services/openlist',
      serviceAliases: ['openlist'],
      category: 'nas',
    ),
    'adguardhome': _KnownAppMeta(
      title: 'AdGuard Home',
      luciPath: 'admin/services/AdGuardHome',
      serviceAliases: ['AdGuardHome', 'adguardhome'],
      category: 'dns',
    ),
    'mosdns': _KnownAppMeta(
      title: 'MosDNS',
      luciPath: 'admin/services/mosdns',
      serviceAliases: ['mosdns'],
      category: 'dns',
    ),
    'smartdns': _KnownAppMeta(
      title: 'SmartDNS',
      luciPath: 'admin/services/smartdns',
      serviceAliases: ['smartdns'],
      category: 'dns',
    ),
    'tailscale': _KnownAppMeta(
      title: 'Tailscale',
      luciPath: 'admin/vpn/tailscale',
      serviceAliases: ['tailscale'],
      category: 'vpn',
    ),
    'zerotier': _KnownAppMeta(
      title: 'ZeroTier',
      luciPath: 'admin/vpn/zerotier',
      serviceAliases: ['zerotier'],
      category: 'vpn',
    ),
    'easytier': _KnownAppMeta(
      title: 'EasyTier',
      luciPath: 'admin/vpn/easytier',
      serviceAliases: ['easytier'],
      category: 'vpn',
    ),
    'wireguard': _KnownAppMeta(
      title: 'WireGuard',
      luciPath: 'admin/status/wireguard',
      category: 'vpn',
    ),
    'lucky': _KnownAppMeta(
      title: 'Lucky',
      luciPath: 'admin/services/lucky',
      serviceAliases: ['lucky'],
      category: 'service',
    ),
    'ddns': _KnownAppMeta(
      title: '动态 DNS (DDNS)',
      luciPath: 'admin/services/ddns',
      serviceAliases: ['ddns'],
      category: 'dns',
    ),
    'ddns-go': _KnownAppMeta(
      title: 'DDNS-Go',
      luciPath: 'admin/services/ddns-go',
      serviceAliases: ['ddns-go', 'ddnsgo'],
      category: 'dns',
    ),
    'nikki': _KnownAppMeta(
      title: 'Nikki',
      luciPath: 'admin/services/nikki',
      serviceAliases: ['nikki'],
      category: 'proxy',
    ),
    'mihomo': _KnownAppMeta(
      title: 'Mihomo',
      luciPath: 'admin/services/mihomo',
      serviceAliases: ['mihomo'],
      category: 'proxy',
    ),
    'shadowsocksr': _KnownAppMeta(
      title: 'SSR Plus+',
      luciPath: 'admin/services/shadowsocksr',
      serviceAliases: ['shadowsocksr'],
      category: 'proxy',
    ),
    'v2raya': _KnownAppMeta(
      title: 'v2rayA',
      luciPath: 'admin/services/v2raya',
      serviceAliases: ['v2raya'],
      category: 'proxy',
    ),
    'daed': _KnownAppMeta(
      title: 'daed',
      luciPath: 'admin/services/daed',
      serviceAliases: ['daed'],
      category: 'proxy',
    ),
    'dae': _KnownAppMeta(
      title: 'dae',
      luciPath: 'admin/services/dae',
      serviceAliases: ['dae'],
      category: 'proxy',
    ),
    'qbittorrent': _KnownAppMeta(
      title: 'qBittorrent',
      luciPath: 'admin/nas/qbittorrent',
      serviceAliases: ['qbittorrent'],
      category: 'download',
    ),
    'aria2': _KnownAppMeta(
      title: 'Aria2',
      luciPath: 'admin/nas/aria2',
      serviceAliases: ['aria2'],
      category: 'download',
    ),
    'transmission': _KnownAppMeta(
      title: 'Transmission',
      luciPath: 'admin/nas/transmission',
      serviceAliases: ['transmission'],
      category: 'download',
    ),
    'ttyd': _KnownAppMeta(
      title: 'TTYD 终端',
      luciPath: 'admin/system/ttyd',
      serviceAliases: ['ttyd'],
      category: 'service',
    ),
    'frpc': _KnownAppMeta(
      title: 'FRP 客户端',
      luciPath: 'admin/services/frpc',
      serviceAliases: ['frpc'],
      category: 'vpn',
    ),
    'frps': _KnownAppMeta(
      title: 'FRP 服务端',
      luciPath: 'admin/services/frps',
      serviceAliases: ['frps'],
      category: 'vpn',
    ),
    'npc': _KnownAppMeta(
      title: 'NPC 内网穿透',
      luciPath: 'admin/services/npc',
      serviceAliases: ['npc'],
      category: 'vpn',
    ),
    'cloudflared': _KnownAppMeta(
      title: 'Cloudflare Tunnel',
      luciPath: 'admin/services/cloudflared',
      serviceAliases: ['cloudflared'],
      category: 'vpn',
    ),
    'ddnsto': _KnownAppMeta(
      title: 'DDNSTO',
      luciPath: 'admin/services/ddnsto',
      serviceAliases: ['ddnsto'],
      category: 'vpn',
    ),
    'linkease': _KnownAppMeta(
      title: '易有云 (LinkEase)',
      luciPath: 'admin/services/linkease',
      serviceAliases: ['linkease'],
      category: 'nas',
    ),
    'homebox': _KnownAppMeta(
      title: 'HomeBox 测速',
      luciPath: 'admin/services/homebox',
      serviceAliases: ['homebox'],
      category: 'service',
    ),
    'turboacc': _KnownAppMeta(
      title: 'Turbo ACC 加速',
      luciPath: 'admin/network/turboacc',
      serviceAliases: ['turboacc'],
      category: 'service',
    ),
    'socat': _KnownAppMeta(
      title: 'Socat 端口转发',
      luciPath: 'admin/network/socat',
      serviceAliases: ['socat'],
      category: 'service',
    ),
    'wechatpush': _KnownAppMeta(
      title: '微信推送',
      luciPath: 'admin/services/wechatpush',
      serviceAliases: ['wechatpush'],
      category: 'service',
    ),
    'netdata': _KnownAppMeta(
      title: 'Netdata 监控',
      luciPath: 'admin/status/netdata',
      serviceAliases: ['netdata'],
      category: 'service',
    ),
    'syncthing': _KnownAppMeta(
      title: 'Syncthing',
      luciPath: 'admin/nas/syncthing',
      serviceAliases: ['syncthing'],
      category: 'nas',
    ),
    'filebrowser': _KnownAppMeta(
      title: 'FileBrowser',
      luciPath: 'admin/services/filebrowser',
      serviceAliases: ['filebrowser'],
      category: 'nas',
    ),
    'minidlna': _KnownAppMeta(
      title: 'MiniDLNA',
      luciPath: 'admin/services/minidlna',
      serviceAliases: ['minidlna'],
      category: 'nas',
    ),
  };

  static const _aliasToCanonical = <String, String>{
    'dockerd': 'dockerman',
    'docker': 'dockerman',
    'ssr-plus': 'shadowsocksr',
    'ddnsgo': 'ddns-go',
    'serverchan': 'wechatpush',
    'istore': 'store',
  };

  static String _canonicalAppId(String raw) {
    var s = raw.trim().toLowerCase();
    if (s.endsWith('.json')) s = s.substring(0, s.length - 5);
    if (s.endsWith('.lua')) s = s.substring(0, s.length - 4);
    s = s.replaceFirst(RegExp(r'^\d+[-_]'), '');
    if (s.startsWith('zzz-')) s = s.substring(4);
    if (s.startsWith('luci-app-')) s = s.substring(9);
    if (s.startsWith('luci-mod-')) return '';
    return _aliasToCanonical[s] ?? s;
  }

  static String _formatFallbackTitle(String id) {
    final parts = id.split(RegExp(r'[-_]+')).where((p) => p.isNotEmpty);
    return parts
        .map((p) => p.length <= 2 ? p.toUpperCase() : '${p[0].toUpperCase()}${p.substring(1)}')
        .join(' ');
  }

  /// Discovers installed LuCI / iStoreOS apps beyond the 5 dedicated cards by
  /// combining `/usr/share/luci/menu.d`, `/usr/lib/lua/luci/controller`, and
  /// `rc.list` services.
  Future<List<InstalledRouterApp>> fetchInstalledRouterApps(
    List<RouterService> services,
  ) async {
    if (!hasSession) return const [];

    final svcByLower = <String, RouterService>{
      for (final s in services) s.name.toLowerCase(): s,
    };

    final dirResults = await Future.wait<Map<String, dynamic>>([
      call('file', 'list', {'path': '/usr/share/luci/menu.d'})
          .catchError((_) => const <String, dynamic>{}),
      call('file', 'list', {'path': '/usr/lib/lua/luci/controller'})
          .catchError((_) => const <String, dynamic>{}),
    ]);

    // Map canonical app ID -> menu.d JSON filename (when available) for route lookup.
    final discoveredIds = <String>{};
    final menuFileById = <String, String>{};

    for (final raw in asList(dirResults[0]['entries'])) {
      final m = asMap(raw);
      final name = asStr(m['name']) ?? '';
      if (!name.toLowerCase().endsWith('.json')) continue;
      if (!name.toLowerCase().contains('luci-app-')) continue;
      final id = _canonicalAppId(name);
      if (id.isEmpty ||
          _dedicatedAppIds.contains(id) ||
          _ignoredSystemIds.contains(id)) {
        continue;
      }
      discoveredIds.add(id);
      menuFileById.putIfAbsent(id, () => name);
    }

    for (final raw in asList(dirResults[1]['entries'])) {
      final m = asMap(raw);
      final name = asStr(m['name']) ?? '';
      if (!name.toLowerCase().endsWith('.lua')) continue;
      final id = _canonicalAppId(name);
      if (id.isEmpty ||
          _dedicatedAppIds.contains(id) ||
          _ignoredSystemIds.contains(id)) {
        continue;
      }
      discoveredIds.add(id);
    }

    // Also include known catalog services present in `rc.list` even if rpcd ACL
    // blocked `file.list` on menu/controller directories.
    for (final entry in _knownCatalog.entries) {
      if (_dedicatedAppIds.contains(entry.key)) continue;
      for (final alias in entry.value.serviceAliases) {
        if (svcByLower.containsKey(alias.toLowerCase())) {
          discoveredIds.add(entry.key);
          break;
        }
      }
    }

    // Read small menu.d JSON descriptors (bounded to 24) to obtain exact
    // firmware-specific LuCI route paths and titles.
    final menuIdsToRead = discoveredIds
        .where(menuFileById.containsKey)
        .take(24)
        .toList();
    final parsedMenuMeta = <String, ({String? title, String? path})>{};
    if (menuIdsToRead.isNotEmpty) {
      await Future.wait(
        menuIdsToRead.map((id) async {
          final file = menuFileById[id]!;
          try {
            final res = await call('file', 'read', {
              'path': '/usr/share/luci/menu.d/$file',
              'base64': false,
            });
            final raw = res['data']?.toString() ?? '';
            if (raw.trim().isEmpty) return;
            final decoded = asMap(jsonDecode(raw));
            String? bestPath;
            String? bestTitle;
            for (final e in decoded.entries) {
              if (!e.key.startsWith('admin/')) continue;
              final node = asMap(e.value);
              final t = asStr(node['title'])?.trim();
              if (t == null || t.isEmpty) continue;
              if (bestPath == null || e.key.length < bestPath.length) {
                bestPath = e.key;
                bestTitle = t;
              }
            }
            if (bestPath != null || bestTitle != null) {
              parsedMenuMeta[id] = (title: bestTitle, path: bestPath);
            }
          } catch (_) {}
        }),
      );
    }

    final apps = <InstalledRouterApp>[];
    for (final id in discoveredIds) {
      final known = _knownCatalog[id];
      RouterService? matchedSvc;
      if (known != null) {
        for (final alias in known.serviceAliases) {
          final s = svcByLower[alias.toLowerCase()];
          if (s != null) {
            matchedSvc = s;
            break;
          }
        }
      }
      matchedSvc ??= svcByLower[id];

      final meta = parsedMenuMeta[id];
      final title = known?.title ?? meta?.title ?? _formatFallbackTitle(id);
      final luciPath = meta?.path ?? known?.luciPath ?? 'admin/services/$id';
      apps.add(
        InstalledRouterApp(
          id: id,
          title: title,
          serviceName: matchedSvc?.name,
          luciPath: luciPath,
          running: matchedSvc?.running ?? false,
          enabled: matchedSvc?.enabled ?? false,
          category: known?.category ?? 'service',
        ),
      );
    }

    apps.sort((a, b) {
      if (a.running != b.running) return a.running ? -1 : 1;
      if (a.hasService != b.hasService) return a.hasService ? -1 : 1;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return apps;
  }
}
