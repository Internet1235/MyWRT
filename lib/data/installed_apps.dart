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
    ...dedicatedIds,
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
      title: 'iStore',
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
      title: 'DiskMan',
      luciPath: 'admin/system/diskman',
      category: 'nas',
    ),
    'unishare': _KnownAppMeta(
      title: 'UniShare',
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
      title: 'DDNS',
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
      title: 'TTYD',
      luciPath: 'admin/system/ttyd',
      serviceAliases: ['ttyd'],
      category: 'service',
    ),
    'frpc': _KnownAppMeta(
      title: 'FRP Client',
      luciPath: 'admin/services/frpc',
      serviceAliases: ['frpc'],
      category: 'vpn',
    ),
    'frps': _KnownAppMeta(
      title: 'FRP Server',
      luciPath: 'admin/services/frps',
      serviceAliases: ['frps'],
      category: 'vpn',
    ),
    'npc': _KnownAppMeta(
      title: 'NPC',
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
      title: 'LinkEase',
      luciPath: 'admin/services/linkease',
      serviceAliases: ['linkease'],
      category: 'nas',
    ),
    'homebox': _KnownAppMeta(
      title: 'HomeBox',
      luciPath: 'admin/services/homebox',
      serviceAliases: ['homebox'],
      category: 'service',
    ),
    'turboacc': _KnownAppMeta(
      title: 'Turbo ACC',
      luciPath: 'admin/network/turboacc',
      serviceAliases: ['turboacc'],
      category: 'service',
    ),
    'socat': _KnownAppMeta(
      title: 'Socat',
      luciPath: 'admin/network/socat',
      serviceAliases: ['socat'],
      category: 'service',
    ),
    'wechatpush': _KnownAppMeta(
      title: 'WeChat Push',
      luciPath: 'admin/services/wechatpush',
      serviceAliases: ['wechatpush'],
      category: 'service',
    ),
    'netdata': _KnownAppMeta(
      title: 'Netdata',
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
        .map(
          (p) => p.length <= 2
              ? p.toUpperCase()
              : '${p[0].toUpperCase()}${p.substring(1)}',
        )
        .join(' ');
  }

  static const _menus = '/usr/share/luci/menu.d';
  static const _controllers = '/usr/lib/lua/luci/controller';
  static final _filename = RegExp(r'^[a-zA-Z0-9_+.-]+$');
  static final _menuPath = RegExp(r'^admin(?:/[\w+.-]+)+$');
  static final _luaEntry = RegExp(r'entry\s*\(\s*\{([^}]+)\}');
  static final _segment = RegExp(r'''["']([\w+.-]+)["']''');

  // Read menu declarations without executing controller code.
  Future<({String path, String? title})?> _readAppRoute(String file) async {
    final response = await call('file', 'read', {
      'path': file,
      'base64': false,
    });
    final raw = asStr(response['data']);
    if (raw == null) return null;
    if (file.endsWith('.lua')) {
      for (final match in _luaEntry.allMatches(raw)) {
        final parts = _segment.allMatches(match[1]!).map((m) => m[1]!).toList();
        if (parts.length >= 3 &&
            parts.first == 'admin' &&
            !parts.contains('..')) {
          return (path: parts.join('/'), title: null);
        }
      }
      return null;
    }
    final menu = asMap(jsonDecode(raw));
    String? path;
    String? title;
    for (final entry in menu.entries) {
      final candidate = entry.key;
      if (!_menuPath.hasMatch(candidate) || candidate.contains('..')) continue;
      final node = asMap(entry.value);
      final label = asStr(node['title']);
      if (label == null || label.isEmpty) continue;
      if (path == null || candidate.length < path.length) {
        path = candidate;
        title = label;
      }
    }
    return path == null ? null : (path: path, title: title);
  }

  Future<List<InstalledRouterApp>> fetchInstalledRouterApps(
    List<RouterService> services, {
    Set<String>? dedicatedMenus,
  }) => AppLogger.instance.trace('plugins.fetchInstalledRouterApps', () async {
    if (!hasSession) return const [];
    final svcByLower = {for (final s in services) s.name.toLowerCase(): s};
    final files = <String, String>{};
    final routes = <String, ({String path, String? title})>{};
    if (_hasUbusMethodAcl('file', 'list')) {
      final dirs = await Future.wait([
        for (final dir in [_menus, _controllers])
          call('file', 'list', {
            'path': dir,
          }).catchError((_) => const <String, dynamic>{}),
      ]);
      for (final (index, dir) in dirs.indexed) {
        final folder = index == 0 ? _menus : _controllers;
        for (final raw in asList(dir['entries'])) {
          final name = asStr(asMap(raw)['name']) ?? '';
          if (!_filename.hasMatch(name)) continue;
          if (index == 0) {
            if (!name.endsWith('.json') || !name.contains('luci-app-')) {
              continue;
            }
          } else if (!name.endsWith('.lua')) {
            continue;
          }
          final id = _canonicalAppId(name);
          if (dedicatedIds.contains(id)) {
            dedicatedMenus?.add(switch (id) {
              'nikki-concord' => 'nikkic',
              'openwrt-momo' => 'momo',
              _ => id,
            });
          }
          if (id.isEmpty ||
              _dedicatedAppIds.contains(id) ||
              _ignoredSystemIds.contains(id)) {
            continue;
          }
          files.putIfAbsent(id, () => '$folder/$name');
        }
      }
    }
    // Limit parallel RPCs on small routers. A bad descriptor must not hide other apps.
    if (_hasUbusMethodAcl('file', 'read')) {
      final entries = files.entries.toList();
      for (var i = 0; i < entries.length && !isDisposed; i += 4) {
        await Future.wait(
          entries.skip(i).take(4).map((entry) async {
            try {
              final route = await _readAppRoute(entry.value);
              if (route != null) routes[entry.key] = route;
            } on UbusException {
              // Use the known route when file access is restricted.
            } on FormatException {
              // Some vendor menu files contain non-standard JSON.
            }
          }),
        );
      }
    }
    final discoveredIds = files.keys.toSet();
    for (final entry in _knownCatalog.entries) {
      if (entry.value.serviceAliases.any(
        (alias) => svcByLower.containsKey(alias.toLowerCase()),
      )) {
        discoveredIds.add(entry.key);
      }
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

      final meta = routes[id];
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
  });
}
