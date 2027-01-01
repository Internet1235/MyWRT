import 'models.dart';

/// View style for the OpenClash Proxies tab (FlClash tabs vs Zashboard expanded cards).
enum ProxyViewStyle {
  tabs('分组标签'),
  expanded('展开列表');

  const ProxyViewStyle(this.label);
  final String label;
}

/// Sort mode for proxy nodes inside a group (FlClash / Zashboard).
enum ProxySortMode {
  defaultOrder('默认顺序'),
  delayAsc('延迟升序'),
  delayDesc('延迟降序'),
  nameAsc('名称 A-Z'),
  nameDesc('名称 Z-A');

  const ProxySortMode(this.label);
  final String label;
}

/// Sort mode for Mihomo connections (Zashboard ConnectionsPage).
enum ConnectionSortMode {
  time('连接时间'),
  downloadSpeed('下载速度'),
  uploadSpeed('上传速度'),
  download('总下载量'),
  upload('总上传量'),
  host('主机名');

  const ConnectionSortMode(this.label);
  final String label;
}

/// Mihomo log level filter.
enum MihomoLogLevel {
  debug('debug', 'Debug'),
  info('info', 'Info'),
  warning('warning', 'Warn'),
  error('error', 'Error'),
  silent('silent', 'Silent');

  const MihomoLogLevel(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static MihomoLogLevel fromString(String? raw) {
    final s = (raw ?? '').trim().toLowerCase();
    return switch (s) {
      'debug' => MihomoLogLevel.debug,
      'warning' || 'warn' => MihomoLogLevel.warning,
      'error' || 'err' => MihomoLogLevel.error,
      'silent' => MihomoLogLevel.silent,
      _ => MihomoLogLevel.info,
    };
  }
}

/// Optional per-router override for the Mihomo external-controller endpoint.
class OpenClashEndpointOverride {
  final String customHost;
  final int? customPort;
  final String customSecret;
  final bool useHttps;
  final bool preferSshTunnel;

  const OpenClashEndpointOverride({
    this.customHost = '',
    this.customPort,
    this.customSecret = '',
    this.useHttps = false,
    this.preferSshTunnel = false,
  });

  bool get hasOverride =>
      customHost.trim().isNotEmpty ||
      (customPort != null && customPort! > 0) ||
      customSecret.isNotEmpty ||
      useHttps ||
      preferSshTunnel;

  Map<String, dynamic> toJson() => {
    'customHost': customHost,
    'customPort': customPort,
    'customSecret': customSecret,
    'useHttps': useHttps,
    'preferSshTunnel': preferSshTunnel,
  };

  factory OpenClashEndpointOverride.fromJson(Map<String, dynamic> json) {
    return OpenClashEndpointOverride(
      customHost: asStr(json['customHost']) ?? '',
      customPort: asInt(json['customPort']),
      customSecret: asRawStr(json['customSecret']) ?? '',
      useHttps: asBool(json['useHttps']),
      preferSshTunnel: asBool(json['preferSshTunnel']),
    );
  }

  OpenClashEndpointOverride copyWith({
    String? customHost,
    int? customPort,
    bool clearCustomPort = false,
    String? customSecret,
    bool? useHttps,
    bool? preferSshTunnel,
  }) {
    return OpenClashEndpointOverride(
      customHost: customHost ?? this.customHost,
      customPort: clearCustomPort ? null : (customPort ?? this.customPort),
      customSecret: customSecret ?? this.customSecret,
      useHttps: useHttps ?? this.useHttps,
      preferSshTunnel: preferSshTunnel ?? this.preferSshTunnel,
    );
  }
}

/// YAML config file under `/etc/openclash/config/`.
class OpenClashConfigProfile {
  final String name;
  final String path;
  final int size;
  final int? mtime;
  final bool active;

  const OpenClashConfigProfile({
    required this.name,
    required this.path,
    this.size = 0,
    this.mtime,
    this.active = false,
  });
}

/// Subscription entry from OpenClash UCI `config config_subscribe`.
class OpenClashSubscription {
  final String section;
  final String name;
  final String address;
  final bool enabled;
  final String subUa;
  final bool subConvert;
  final String convertAddress;
  final String template;
  final String keyword;
  final String exKeyword;
  final bool emoji;
  final bool udp;
  final bool skipCertVerify;
  final bool sort;

  const OpenClashSubscription({
    required this.section,
    required this.name,
    required this.address,
    this.enabled = true,
    this.subUa = '',
    this.subConvert = false,
    this.convertAddress = '',
    this.template = '',
    this.keyword = '',
    this.exKeyword = '',
    this.emoji = false,
    this.udp = false,
    this.skipCertVerify = false,
    this.sort = false,
  });

  OpenClashSubscription copyWith({
    String? section,
    String? name,
    String? address,
    bool? enabled,
    String? subUa,
    bool? subConvert,
    String? convertAddress,
    String? template,
    String? keyword,
    String? exKeyword,
    bool? emoji,
    bool? udp,
    bool? skipCertVerify,
    bool? sort,
  }) {
    return OpenClashSubscription(
      section: section ?? this.section,
      name: name ?? this.name,
      address: address ?? this.address,
      enabled: enabled ?? this.enabled,
      subUa: subUa ?? this.subUa,
      subConvert: subConvert ?? this.subConvert,
      convertAddress: convertAddress ?? this.convertAddress,
      template: template ?? this.template,
      keyword: keyword ?? this.keyword,
      exKeyword: exKeyword ?? this.exKeyword,
      emoji: emoji ?? this.emoji,
      udp: udp ?? this.udp,
      skipCertVerify: skipCertVerify ?? this.skipCertVerify,
      sort: sort ?? this.sort,
    );
  }
}

/// Complete OpenClash UCI configuration + router config files & subscriptions.
class OpenClashUciConfig {
  final ControllerOwner? owner;
  final bool statusKnown;
  final bool installed;
  final bool running;
  final bool enabled;
  final bool uciEnable;
  final String enMode;
  final String operationMode;
  final int cnPort;
  final String dashboardPassword;
  final String configPath;
  final bool enableMetaCore;
  final bool enableUdpProxy;
  final bool ipv6Enable;
  final bool ipv6Dns;
  final bool enableCustomDns;
  final bool disableUdpQuic;
  final bool enableTcpConcurrent;
  final bool smallFlashMemory;
  final bool intranetAllowed;
  final String findProcessMode;
  final String logLevel;
  final String stackType;
  final int httpPort;
  final int socksPort;
  final int mixedPort;
  final int redirPort;
  final int tproxyPort;
  final int dnsPort;
  final bool autoUpdate;
  final bool autoUpdateGeoip;
  final bool autoUpdateGeosite;
  final bool autoUpdateChnroute;
  final String releaseBranch;
  final bool smartEnable;
  final String? pluginVersion;
  final List<OpenClashConfigProfile> configFiles;
  final List<OpenClashSubscription> subscriptions;

  const OpenClashUciConfig({
    this.owner,
    this.statusKnown = true,
    this.installed = false,
    this.running = false,
    this.enabled = false,
    this.uciEnable = false,
    this.enMode = 'fake-ip',
    this.operationMode = 'rule',
    this.cnPort = 9090,
    this.dashboardPassword = '',
    this.configPath = '',
    this.enableMetaCore = true,
    this.enableUdpProxy = true,
    this.ipv6Enable = false,
    this.ipv6Dns = false,
    this.enableCustomDns = false,
    this.disableUdpQuic = false,
    this.enableTcpConcurrent = false,
    this.smallFlashMemory = false,
    this.intranetAllowed = false,
    this.findProcessMode = 'off',
    this.logLevel = 'info',
    this.stackType = 'system',
    this.httpPort = 7890,
    this.socksPort = 7891,
    this.mixedPort = 7893,
    this.redirPort = 7892,
    this.tproxyPort = 7895,
    this.dnsPort = 7874,
    this.autoUpdate = false,
    this.autoUpdateGeoip = false,
    this.autoUpdateGeosite = false,
    this.autoUpdateChnroute = false,
    this.releaseBranch = 'master',
    this.smartEnable = false,
    this.pluginVersion,
    this.configFiles = const [],
    this.subscriptions = const [],
  });

  String get activeConfigFileName {
    if (configPath.trim().isEmpty) return '未选择配置';
    final segs = configPath.split('/');
    return segs.isEmpty ? configPath : segs.last;
  }

  String get enModeLabel => switch (enMode) {
    'fake-ip' => 'Fake-IP (增强)',
    'fake-ip-tun' => 'Fake-IP (TUN)',
    'fake-ip-mix' => 'Fake-IP (混合)',
    'redir-host' => 'Redir-Host (兼容)',
    'redir-host-tun' => 'Redir-Host (TUN)',
    'redir-host-mix' => 'Redir-Host (混合)',
    _ => enMode.isEmpty ? 'Fake-IP' : enMode,
  };
}

// ==================== Mihomo / Zashboard API Models ====================

class MihomoVersion {
  final String version;
  final bool meta;
  final bool premium;

  const MihomoVersion({
    required this.version,
    this.meta = false,
    this.premium = false,
  });

  factory MihomoVersion.fromJson(Map<String, dynamic> json) {
    return MihomoVersion(
      version: asStr(json['version']) ?? 'Unknown',
      meta: asBool(json['meta']),
      premium: asBool(json['premium']),
    );
  }
}

class MihomoConfigs {
  final String mode;
  final List<String> modeList;
  final int port;
  final int socksPort;
  final int redirPort;
  final int tproxyPort;
  final int mixedPort;
  final bool allowLan;
  final String bindAddress;
  final String logLevel;
  final bool ipv6;
  final bool tunEnable;
  final String tunStack;
  final bool sniffing;

  const MihomoConfigs({
    this.mode = 'rule',
    this.modeList = const [],
    this.port = 0,
    this.socksPort = 0,
    this.redirPort = 0,
    this.tproxyPort = 0,
    this.mixedPort = 0,
    this.allowLan = true,
    this.bindAddress = '*',
    this.logLevel = 'info',
    this.ipv6 = false,
    this.tunEnable = false,
    this.tunStack = 'system',
    this.sniffing = false,
  });

  String get normalizedMode {
    final m = mode.trim().toLowerCase();
    if (m == 'global' || m == 'direct' || m == 'rule') return m;
    return 'rule';
  }

  factory MihomoConfigs.fromJson(Map<String, dynamic> json) {
    final tun = asMap(json['tun']);
    return MihomoConfigs(
      mode: asStr(json['mode']) ?? 'rule',
      modeList: asList(json['mode-list'])
          .whereType<String>()
          .where((mode) => mode.trim().isNotEmpty)
          .toSet()
          .toList(growable: false),
      port: asInt(json['port']) ?? 0,
      socksPort: asInt(json['socks-port']) ?? 0,
      redirPort: asInt(json['redir-port']) ?? 0,
      tproxyPort: asInt(json['tproxy-port']) ?? 0,
      mixedPort: asInt(json['mixed-port']) ?? 0,
      allowLan: asBool(json['allow-lan'], fallback: true),
      bindAddress: asStr(json['bind-address']) ?? '*',
      logLevel: asStr(json['log-level']) ?? 'info',
      ipv6: asBool(json['ipv6']),
      tunEnable: asBool(tun['enable']),
      tunStack: asStr(tun['stack']) ?? 'system',
      sniffing: asBool(json['sniffing']),
    );
  }

  MihomoConfigs copyWith({
    String? mode,
    bool? allowLan,
    String? logLevel,
    bool? ipv6,
    bool? tunEnable,
    bool? sniffing,
  }) {
    return MihomoConfigs(
      mode: mode ?? this.mode,
      modeList: modeList,
      port: port,
      socksPort: socksPort,
      redirPort: redirPort,
      tproxyPort: tproxyPort,
      mixedPort: mixedPort,
      allowLan: allowLan ?? this.allowLan,
      bindAddress: bindAddress,
      logLevel: logLevel ?? this.logLevel,
      ipv6: ipv6 ?? this.ipv6,
      tunEnable: tunEnable ?? this.tunEnable,
      tunStack: tunStack,
      sniffing: sniffing ?? this.sniffing,
    );
  }
}

class MihomoTrafficSample {
  final int up;
  final int down;
  final int upTotal;
  final int downTotal;
  final DateTime timestamp;

  const MihomoTrafficSample({
    required this.up,
    required this.down,
    this.upTotal = 0,
    this.downTotal = 0,
    required this.timestamp,
  });

  factory MihomoTrafficSample.fromJson(Map<String, dynamic> json) {
    return MihomoTrafficSample(
      up: asInt(json['up']) ?? 0,
      down: asInt(json['down']) ?? 0,
      upTotal: asInt(json['upTotal']) ?? 0,
      downTotal: asInt(json['downTotal']) ?? 0,
      timestamp: DateTime.now(),
    );
  }
}

class MihomoMemorySample {
  final int inuse;
  final int oslimit;

  const MihomoMemorySample({this.inuse = 0, this.oslimit = 0});

  factory MihomoMemorySample.fromJson(Map<String, dynamic> json) {
    return MihomoMemorySample(
      inuse: asInt(json['inuse']) ?? 0,
      oslimit: asInt(json['oslimit']) ?? 0,
    );
  }
}

class MihomoDelayPoint {
  final String time;
  final int delay;

  const MihomoDelayPoint({required this.time, required this.delay});

  factory MihomoDelayPoint.fromJson(Map<String, dynamic> json) {
    return MihomoDelayPoint(
      time: asStr(json['time']) ?? '',
      delay: asInt(json['delay']) ?? 0,
    );
  }
}

class MihomoProxyNode {
  static const groupTypes = <String>{
    'selector',
    'select',
    'urltest',
    'fallback',
    'loadbalance',
    'smart',
    'relay',
  };

  final String name;
  final String type;
  final bool udp;
  final bool xudp;
  final bool tfo;
  final bool smux;
  final bool alive;
  final bool hidden;
  final String icon;
  final String now;
  final String fixed;
  final List<String> all;
  final List<MihomoDelayPoint> history;
  final int? latestDelay;
  final String? providerName;
  final String? testUrl;

  const MihomoProxyNode({
    required this.name,
    required this.type,
    this.udp = false,
    this.xudp = false,
    this.tfo = false,
    this.smux = false,
    this.alive = true,
    this.hidden = false,
    this.icon = '',
    this.now = '',
    this.fixed = '',
    this.all = const [],
    this.history = const [],
    this.latestDelay,
    this.providerName,
    this.testUrl,
  });

  bool get isGroup => groupTypes.contains(type.toLowerCase()) || all.isNotEmpty;

  bool get isSelectableGroup {
    final t = type.toLowerCase();
    return t == 'selector' ||
        t == 'select' ||
        t == 'urltest' ||
        t == 'fallback' ||
        t == 'smart';
  }

  bool get isAutoGroup {
    final t = type.toLowerCase();
    return t == 'urltest' ||
        t == 'fallback' ||
        t == 'loadbalance' ||
        t == 'smart';
  }

  static bool isBuiltinName(String name) =>
      name == 'DIRECT' ||
      name == 'REJECT' ||
      name == 'REJECT-DROP' ||
      name == 'PASS' ||
      name == 'COMPATIBLE';

  bool get isBuiltin => isBuiltinName(name);

  String get displayType => switch (type.toLowerCase()) {
    'selector' || 'select' => '手动选择',
    'urltest' => '自动测速',
    'fallback' => '故障转移',
    'loadbalance' => '负载均衡',
    'smart' => '智能优选',
    'relay' => '链式代理',
    'direct' => 'Direct',
    'reject' => 'Reject',
    'rejectdrop' => 'RejectDrop',
    'compatible' => 'Compatible',
    'pass' => 'Pass',
    _ => type,
  };

  MihomoProxyNode copyWith({
    String? now,
    String? fixed,
    int? latestDelay,
    bool clearDelay = false,
    String? providerName,
  }) {
    return MihomoProxyNode(
      name: name,
      type: type,
      udp: udp,
      xudp: xudp,
      tfo: tfo,
      smux: smux,
      alive: alive,
      hidden: hidden,
      icon: icon,
      now: now ?? this.now,
      fixed: fixed ?? this.fixed,
      all: all,
      history: history,
      latestDelay: clearDelay ? null : (latestDelay ?? this.latestDelay),
      providerName: providerName ?? this.providerName,
      testUrl: testUrl,
    );
  }

  factory MihomoProxyNode.fromJson(
    String fallbackName,
    Map<String, dynamic> json, {
    String? providerName,
  }) {
    final historyRaw = asList(json['history']);
    final history = <MihomoDelayPoint>[
      for (final item in historyRaw)
        if (item is Map) MihomoDelayPoint.fromJson(asMap(item)),
    ];
    int? delay;
    if (history.isNotEmpty) {
      final rawDelay = history.last.delay;
      delay = (rawDelay > 0 && rawDelay < 65535) ? rawDelay : 0;
    }
    // Check Mihomo `extra` map for latest URL-specific delay if `history` is empty.
    if (delay == null && json['extra'] is Map) {
      final extra = asMap(json['extra']);
      for (final entry in extra.values) {
        final m = asMap(entry);
        final extraHistory = asList(m['history']);
        if (extraHistory.isNotEmpty && extraHistory.last is Map) {
          final rawDelay = asInt(asMap(extraHistory.last)['delay']);
          if (rawDelay != null) {
            delay = (rawDelay > 0 && rawDelay < 65535) ? rawDelay : 0;
            break;
          }
        }
      }
    }
    return MihomoProxyNode(
      name: asRawStr(json['name']) ?? fallbackName,
      type: asStr(json['type']) ?? 'Unknown',
      udp: asBool(json['udp']),
      xudp: asBool(json['xudp']),
      tfo: asBool(json['tfo']),
      smux: asBool(json['smux']),
      alive: asBool(json['alive'], fallback: true),
      hidden: asBool(json['hidden']),
      icon: asStr(json['icon']) ?? '',
      now: asRawStr(json['now']) ?? '',
      fixed: asRawStr(json['fixed']) ?? '',
      all: [for (final a in asList(json['all'])) a.toString()],
      history: history,
      latestDelay: delay,
      providerName: providerName,
      testUrl: asStr(json['testUrl']),
    );
  }
}

class MihomoSubscriptionInfo {
  final int upload;
  final int download;
  final int total;
  final int expire;

  const MihomoSubscriptionInfo({
    this.upload = 0,
    this.download = 0,
    this.total = 0,
    this.expire = 0,
  });

  int get used => upload + download;
  int get remaining => total > used ? total - used : 0;
  double get ratio => total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
  bool get hasQuota => total > 0;

  factory MihomoSubscriptionInfo.fromJson(Map<String, dynamic> json) {
    return MihomoSubscriptionInfo(
      upload: asInt(json['Upload'] ?? json['upload']) ?? 0,
      download: asInt(json['Download'] ?? json['download']) ?? 0,
      total: asInt(json['Total'] ?? json['total']) ?? 0,
      expire: asInt(json['Expire'] ?? json['expire']) ?? 0,
    );
  }
}

class MihomoProxyProvider {
  final String name;
  final String vehicleType;
  final DateTime? updatedAt;
  final List<MihomoProxyNode> proxies;
  final MihomoSubscriptionInfo? subscriptionInfo;
  final String? testUrl;

  const MihomoProxyProvider({
    required this.name,
    required this.vehicleType,
    this.updatedAt,
    this.proxies = const [],
    this.subscriptionInfo,
    this.testUrl,
  });

  factory MihomoProxyProvider.fromJson(
    String fallbackName,
    Map<String, dynamic> json,
  ) {
    final name = asRawStr(json['name']) ?? fallbackName;
    final subMap = asMap(json['subscriptionInfo']);
    final sub = subMap.isNotEmpty
        ? MihomoSubscriptionInfo.fromJson(subMap)
        : null;
    final proxies = <MihomoProxyNode>[
      for (final p in asList(json['proxies']))
        if (p is Map)
          MihomoProxyNode.fromJson('', asMap(p), providerName: name),
    ];
    return MihomoProxyProvider(
      name: name,
      vehicleType: asStr(json['vehicleType']) ?? 'File',
      updatedAt: _parseDateTime(json['updatedAt']),
      proxies: proxies,
      subscriptionInfo: sub,
      testUrl: asStr(json['testUrl']),
    );
  }
}

class MihomoRule {
  final int index;
  final String type;
  final String payload;
  final String proxy;
  final int size;
  final int? hitCount;
  final int? missCount;

  const MihomoRule({
    required this.index,
    required this.type,
    required this.payload,
    required this.proxy,
    this.size = -1,
    this.hitCount,
    this.missCount,
  });

  factory MihomoRule.fromJson(int index, Map<String, dynamic> json) {
    final extra = asMap(json['extra']);
    return MihomoRule(
      index: index,
      type: asStr(json['type']) ?? 'Rule',
      payload: asStr(json['payload']) ?? '',
      proxy: asStr(json['proxy']) ?? '',
      size: asInt(json['size']) ?? -1,
      hitCount: asInt(json['hitCount'] ?? extra['hitCount']),
      missCount: asInt(json['missCount'] ?? extra['missCount']),
    );
  }
}

class MihomoRuleProvider {
  final String name;
  final String behavior;
  final String format;
  final String vehicleType;
  final int ruleCount;
  final DateTime? updatedAt;

  const MihomoRuleProvider({
    required this.name,
    required this.behavior,
    required this.format,
    required this.vehicleType,
    this.ruleCount = 0,
    this.updatedAt,
  });

  factory MihomoRuleProvider.fromJson(
    String fallbackName,
    Map<String, dynamic> json,
  ) {
    return MihomoRuleProvider(
      name: asRawStr(json['name']) ?? fallbackName,
      behavior: asStr(json['behavior']) ?? 'classical',
      format: asStr(json['format']) ?? 'yaml',
      vehicleType: asStr(json['vehicleType']) ?? 'HTTP',
      ruleCount: asInt(json['ruleCount'] ?? json['size']) ?? 0,
      updatedAt: _parseDateTime(json['updatedAt']),
    );
  }
}

class MihomoConnection {
  final String id;
  final String network;
  final String type;
  final String sourceIP;
  final String sourcePort;
  final String destinationIP;
  final String destinationPort;
  final String host;
  final String sniffHost;
  final String dnsMode;
  final String processPath;
  final String remoteDestination;
  final int upload;
  final int download;
  final double uploadSpeed;
  final double downloadSpeed;
  final DateTime? start;
  final List<String> chains;
  final String rule;
  final String rulePayload;
  final bool closed;
  final DateTime? closedAt;

  const MihomoConnection({
    required this.id,
    this.network = 'tcp',
    this.type = '',
    this.sourceIP = '',
    this.sourcePort = '',
    this.destinationIP = '',
    this.destinationPort = '',
    this.host = '',
    this.sniffHost = '',
    this.dnsMode = '',
    this.processPath = '',
    this.remoteDestination = '',
    this.upload = 0,
    this.download = 0,
    this.uploadSpeed = 0,
    this.downloadSpeed = 0,
    this.start,
    this.chains = const [],
    this.rule = '',
    this.rulePayload = '',
    this.closed = false,
    this.closedAt,
  });

  String get displayHost {
    final h = host.isNotEmpty
        ? host
        : (sniffHost.isNotEmpty
              ? sniffHost
              : (destinationIP.isNotEmpty ? destinationIP : remoteDestination));
    if (destinationPort.isNotEmpty && !h.contains(':$destinationPort')) {
      return '$h:$destinationPort';
    }
    return h.isEmpty ? id : h;
  }

  /// Display proxy chain in Zashboard order (outermost group -> final outbound node).
  List<String> get orderedChains => chains.reversed.toList(growable: false);

  String get chainSummary => orderedChains.join(' → ');

  String get ruleSummary =>
      rulePayload.isNotEmpty ? '$rule($rulePayload)' : rule;

  String get processName {
    if (processPath.isEmpty) return '';
    final normalized = processPath.replaceAll('\\', '/');
    return normalized.split('/').last;
  }

  MihomoConnection withSpeed({
    required double uploadSpeed,
    required double downloadSpeed,
  }) {
    return MihomoConnection(
      id: id,
      network: network,
      type: type,
      sourceIP: sourceIP,
      sourcePort: sourcePort,
      destinationIP: destinationIP,
      destinationPort: destinationPort,
      host: host,
      sniffHost: sniffHost,
      dnsMode: dnsMode,
      processPath: processPath,
      remoteDestination: remoteDestination,
      upload: upload,
      download: download,
      uploadSpeed: uploadSpeed,
      downloadSpeed: downloadSpeed,
      start: start,
      chains: chains,
      rule: rule,
      rulePayload: rulePayload,
      closed: closed,
      closedAt: closedAt,
    );
  }

  MihomoConnection markClosed(DateTime when) {
    return MihomoConnection(
      id: id,
      network: network,
      type: type,
      sourceIP: sourceIP,
      sourcePort: sourcePort,
      destinationIP: destinationIP,
      destinationPort: destinationPort,
      host: host,
      sniffHost: sniffHost,
      dnsMode: dnsMode,
      processPath: processPath,
      remoteDestination: remoteDestination,
      upload: upload,
      download: download,
      uploadSpeed: 0,
      downloadSpeed: 0,
      start: start,
      chains: chains,
      rule: rule,
      rulePayload: rulePayload,
      closed: true,
      closedAt: when,
    );
  }

  factory MihomoConnection.fromJson(Map<String, dynamic> json) {
    final meta = asMap(json['metadata']);
    return MihomoConnection(
      id: asStr(json['id']) ?? '',
      network: (asStr(meta['network']) ?? 'tcp').toLowerCase(),
      type: asStr(meta['type']) ?? '',
      sourceIP: asStr(meta['sourceIP']) ?? '',
      sourcePort: meta['sourcePort']?.toString() ?? '',
      destinationIP: asStr(meta['destinationIP']) ?? '',
      destinationPort: meta['destinationPort']?.toString() ?? '',
      host: asStr(meta['host']) ?? '',
      sniffHost: asStr(meta['sniffHost']) ?? '',
      dnsMode: asStr(meta['dnsMode']) ?? '',
      processPath: asStr(meta['processPath'] ?? meta['process']) ?? '',
      remoteDestination: asStr(meta['remoteDestination']) ?? '',
      upload: asInt(json['upload']) ?? 0,
      download: asInt(json['download']) ?? 0,
      start: _parseDateTime(json['start']),
      chains: [for (final c in asList(json['chains'])) c.toString()],
      rule: asStr(json['rule']) ?? '',
      rulePayload: asStr(json['rulePayload']) ?? '',
    );
  }
}

class MihomoConnectionsSnapshot {
  final int downloadTotal;
  final int uploadTotal;
  final int memory;
  final List<MihomoConnection> connections;

  const MihomoConnectionsSnapshot({
    this.downloadTotal = 0,
    this.uploadTotal = 0,
    this.memory = 0,
    this.connections = const [],
  });

  factory MihomoConnectionsSnapshot.fromJson(Map<String, dynamic> json) {
    return MihomoConnectionsSnapshot(
      downloadTotal: asInt(json['downloadTotal']) ?? 0,
      uploadTotal: asInt(json['uploadTotal']) ?? 0,
      memory: asInt(json['memory']) ?? 0,
      connections: [
        for (final item in asList(json['connections']))
          if (item is Map) MihomoConnection.fromJson(asMap(item)),
      ],
    );
  }
}

class MihomoLogEntry {
  final int id;
  final DateTime time;
  final MihomoLogLevel level;
  final String payload;

  const MihomoLogEntry({
    required this.id,
    required this.time,
    required this.level,
    required this.payload,
  });

  factory MihomoLogEntry.fromJson(int id, Map<String, dynamic> json) {
    final levelStr = asStr(json['type'] ?? json['level']) ?? 'info';
    final msg = asStr(json['payload'] ?? json['message']) ?? '';
    return MihomoLogEntry(
      id: id,
      time: DateTime.now(),
      level: MihomoLogLevel.fromString(levelStr),
      payload: msg,
    );
  }
}

class MihomoDnsAnswer {
  final String name;
  final int type;
  final int ttl;
  final String data;

  const MihomoDnsAnswer({
    required this.name,
    required this.type,
    required this.ttl,
    required this.data,
  });

  factory MihomoDnsAnswer.fromJson(Map<String, dynamic> json) {
    return MihomoDnsAnswer(
      name: asStr(json['Name'] ?? json['name']) ?? '',
      type: asInt(json['Type'] ?? json['type']) ?? 1,
      ttl: asInt(json['TTL'] ?? json['ttl']) ?? 0,
      data: asStr(json['data'] ?? json['Data']) ?? '',
    );
  }
}

class MihomoDnsResult {
  final int status;
  final String question;
  final List<MihomoDnsAnswer> answers;

  const MihomoDnsResult({
    this.status = 0,
    this.question = '',
    this.answers = const [],
  });

  factory MihomoDnsResult.fromJson(Map<String, dynamic> json) {
    final qList = asList(json['Question'] ?? json['question']);
    String qName = '';
    if (qList.isNotEmpty && qList.first is Map) {
      qName =
          asStr(asMap(qList.first)['Name'] ?? asMap(qList.first)['name']) ?? '';
    }
    return MihomoDnsResult(
      status: asInt(json['Status'] ?? json['status']) ?? 0,
      question: qName,
      answers: [
        for (final a in asList(json['Answer'] ?? json['answer']))
          if (a is Map) MihomoDnsAnswer.fromJson(asMap(a)),
      ],
    );
  }
}

const int _kMaxSafeEpochMs = 8640000000000000;

DateTime? _safeEpochMs(int ms) {
  if (ms <= 0 || ms > _kMaxSafeEpochMs) return null;
  try {
    return DateTime.fromMillisecondsSinceEpoch(ms);
  } catch (_) {
    return null;
  }
}

DateTime? _parseDateTime(dynamic raw) {
  if (raw == null) return null;
  if (raw is int) {
    if (raw <= 0) return null;
    // Detect milliseconds vs seconds epoch with overflow guard.
    if (raw > 100000000000) return _safeEpochMs(raw);
    if (raw > _kMaxSafeEpochMs ~/ 1000) return null;
    return _safeEpochMs(raw * 1000);
  }
  final s = raw.toString().trim();
  if (s.isEmpty || s.startsWith('0001-01-01')) return null;
  final parsed = DateTime.tryParse(s);
  if (parsed != null) return parsed.toLocal();
  final numVal = int.tryParse(s);
  if (numVal != null && numVal > 0) {
    if (numVal > 100000000000) return _safeEpochMs(numVal);
    if (numVal > _kMaxSafeEpochMs ~/ 1000) return null;
    return _safeEpochMs(numVal * 1000);
  }
  return null;
}
