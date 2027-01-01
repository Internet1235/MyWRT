import 'dart:convert';

import 'models.dart';
import 'security_utils.dart';

/// Compact summary of `immortalwrt/homeproxy` on the router (shown in AppsView & cached).
class HomeProxySummary {
  const HomeProxySummary({
    this.installed = false,
    this.running = false,
    this.statusKnown = true,
    this.serverRunning = false,
    this.enabled = false,
    this.version,
    this.coreVersion,
    this.routingMode = 'bypass_mainland_china',
    this.proxyMode = 'redirect_tproxy',
    this.mainNodeId = 'nil',
    this.mainNodeLabel = '',
    this.mainUdpNodeId = 'same',
    this.mainUdpNodeLabel = '',
    this.nodeCount = 0,
    this.subscriptionCount = 0,
    this.ipv6Support = true,
  });

  final bool installed;
  final bool statusKnown;
  final bool running; // `sing-box-c` client instance
  final bool serverRunning; // `sing-box-s` server instance
  final bool enabled; // rc autostart
  final String? version; // luci-app-homeproxy version
  final String? coreVersion; // sing-box version
  final String routingMode;
  final String proxyMode;
  final String mainNodeId;
  final String mainNodeLabel;
  final String mainUdpNodeId;
  final String mainUdpNodeLabel;
  final int nodeCount;
  final int subscriptionCount;
  final bool ipv6Support;

  String get routingModeLabel => homeProxyRoutingModeLabel(routingMode);
  String get proxyModeLabel => homeProxyProxyModeLabel(proxyMode);

  HomeProxySummary copyWith({
    bool? installed,
    bool? running,
    bool? statusKnown,
    bool? serverRunning,
    bool? enabled,
    String? version,
    String? coreVersion,
    String? routingMode,
    String? proxyMode,
    String? mainNodeId,
    String? mainNodeLabel,
    String? mainUdpNodeId,
    String? mainUdpNodeLabel,
    int? nodeCount,
    int? subscriptionCount,
    bool? ipv6Support,
  }) => HomeProxySummary(
    installed: installed ?? this.installed,
    running: running ?? this.running,
    statusKnown: statusKnown ?? this.statusKnown,
    serverRunning: serverRunning ?? this.serverRunning,
    enabled: enabled ?? this.enabled,
    version: version ?? this.version,
    coreVersion: coreVersion ?? this.coreVersion,
    routingMode: routingMode ?? this.routingMode,
    proxyMode: proxyMode ?? this.proxyMode,
    mainNodeId: mainNodeId ?? this.mainNodeId,
    mainNodeLabel: mainNodeLabel ?? this.mainNodeLabel,
    mainUdpNodeId: mainUdpNodeId ?? this.mainUdpNodeId,
    mainUdpNodeLabel: mainUdpNodeLabel ?? this.mainUdpNodeLabel,
    nodeCount: nodeCount ?? this.nodeCount,
    subscriptionCount: subscriptionCount ?? this.subscriptionCount,
    ipv6Support: ipv6Support ?? this.ipv6Support,
  );

  Map<String, dynamic> toJson() => {
    'installed': installed,
    'running': running,
    'statusKnown': statusKnown,
    'serverRunning': serverRunning,
    'enabled': enabled,
    'version': version,
    'coreVersion': coreVersion,
    'routingMode': routingMode,
    'proxyMode': proxyMode,
    'mainNodeId': mainNodeId,
    'mainNodeLabel': mainNodeLabel,
    'mainUdpNodeId': mainUdpNodeId,
    'mainUdpNodeLabel': mainUdpNodeLabel,
    'nodeCount': nodeCount,
    'subscriptionCount': subscriptionCount,
    'ipv6Support': ipv6Support,
  };

  factory HomeProxySummary.fromJson(Map<String, dynamic> json) =>
      HomeProxySummary(
        installed: asBool(json['installed']),
        running: asBool(json['statusKnown']) && asBool(json['running']),
        statusKnown: asBool(json['statusKnown']),
        serverRunning:
            asBool(json['statusKnown']) && asBool(json['serverRunning']),
        enabled: asBool(json['enabled']),
        version: asStr(json['version']),
        coreVersion: asStr(json['coreVersion']),
        routingMode: asStr(json['routingMode']) ?? 'bypass_mainland_china',
        proxyMode: asStr(json['proxyMode']) ?? 'redirect_tproxy',
        mainNodeId: asStr(json['mainNodeId']) ?? 'nil',
        mainNodeLabel: asStr(json['mainNodeLabel']) ?? '',
        mainUdpNodeId: asStr(json['mainUdpNodeId']) ?? 'same',
        mainUdpNodeLabel: asStr(json['mainUdpNodeLabel']) ?? '',
        nodeCount: asInt(json['nodeCount']) ?? 0,
        subscriptionCount: asInt(json['subscriptionCount']) ?? 0,
        ipv6Support: asBool(json['ipv6Support'], fallback: true),
      );
}

/// Capabilities reported by `luci.homeproxy.singbox_get_features`.
class HomeProxyFeatures {
  const HomeProxyFeatures({
    this.version,
    this.hasIpFull = false,
    this.hasTcpBrutal = false,
    this.hasTproxy = true,
    this.hasTun = true,
    this.withQuic = false,
    this.withGvisor = false,
    this.loaded = false,
  });

  final String? version;
  final bool hasIpFull;
  final bool hasTcpBrutal;
  final bool hasTproxy;
  final bool hasTun;
  final bool withQuic;
  final bool withGvisor;
  final bool loaded;

  factory HomeProxyFeatures.fromJson(Map<String, dynamic> json) {
    if (json.isEmpty) return const HomeProxyFeatures();
    return HomeProxyFeatures(
      version: asStr(json['version']),
      hasIpFull: asBool(json['hp_has_ip_full']),
      hasTcpBrutal: asBool(json['hp_has_tcp_brutal']),
      hasTproxy: asBool(json['hp_has_tproxy'], fallback: true),
      hasTun: asBool(json['hp_has_tun'], fallback: false),
      withQuic: asBool(json['with_quic']),
      withGvisor: asBool(json['with_gvisor']),
      loaded: true,
    );
  }
}

/// Individual proxy outbound node under UCI `config node '<id>'` in `/etc/config/homeproxy`.
class HomeProxyNode {
  const HomeProxyNode({
    required this.section,
    required this.label,
    this.type = '',
    this.address = '',
    this.port = 0,
    this.groupHash = '',
    this.groupLabel = '手动节点',
  });

  final String section;
  final String label;
  final String type;
  final String address;
  final int port;
  final String groupHash;
  final String groupLabel;

  String get displayLabel {
    final l = label.trim();
    if (l.isNotEmpty) return l;
    if (address.isNotEmpty && port > 0) return '$address:$port';
    if (address.isNotEmpty) return address;
    return section;
  }

  String get protocolBadge {
    final t = type.trim();
    if (t.isEmpty) return 'NODE';
    return t.toUpperCase();
  }

  String get subtitle {
    final parts = <String>[
      protocolBadge,
      if (address.isNotEmpty) (port > 0 ? '$address:$port' : address),
    ];
    return parts.join(' · ');
  }
}

/// Subscription URL entry stored in `homeproxy.subscription.subscription_url`
/// (optional `#Title` fragment sets the group title; `md5(cleanUrl)` matches
/// `node.grouphash` per upstream `immortalwrt/homeproxy`).
class HomeProxySubscription {
  const HomeProxySubscription({
    required this.rawUrl,
    required this.cleanUrl,
    required this.title,
    required this.hash,
  });

  final String rawUrl;
  final String cleanUrl;
  final String title;
  final String hash;

  factory HomeProxySubscription.parse(String raw) {
    final trimmed = raw.trim();
    final hashIdx = trimmed.indexOf('#');
    final clean = hashIdx >= 0 ? trimmed.substring(0, hashIdx) : trimmed;
    String title = '';
    if (hashIdx >= 0 && hashIdx + 1 < trimmed.length) {
      final frag = trimmed.substring(hashIdx + 1).trim();
      try {
        title = Uri.decodeComponent(frag);
      } catch (_) {
        title = frag;
      }
    }
    if (title.isEmpty) {
      final parsed = Uri.tryParse(clean);
      title = (parsed?.host.isNotEmpty ?? false) ? parsed!.host : clean;
    }
    return HomeProxySubscription(
      rawUrl: trimmed,
      cleanUrl: clean,
      title: title,
      hash: md5Hex(utf8.encode(clean)),
    );
  }
}

/// Outbound group section under UCI `config routing_node '<id>'` used in
/// HomeProxy's `custom` routing mode (maps a named outbound to a single node
/// or a `urltest` node group, with optional chained upstream `outbound`).
class HomeProxyRoutingNode {
  const HomeProxyRoutingNode({
    required this.section,
    required this.label,
    this.enabled = true,
    this.node = '',
    this.outbound = '',
    this.urltestNodes = const [],
    this.urltestInterval = '',
    this.urltestTolerance = '',
    this.domainStrategy = '',
    this.bindInterface = '',
  });

  final String section;
  final String label;
  final bool enabled;
  final String node; // 'urltest' or <node section>
  final String outbound; // '' (direct) or <routing_node section>
  final List<String> urltestNodes;
  final String urltestInterval;
  final String urltestTolerance;
  final String domainStrategy;
  final String bindInterface;

  bool get isUrltest => node == 'urltest';

  String get displayLabel {
    final l = label.trim();
    return l.isNotEmpty ? l : section;
  }

  HomeProxyRoutingNode copyWith({
    String? section,
    String? label,
    bool? enabled,
    String? node,
    String? outbound,
    List<String>? urltestNodes,
    String? urltestInterval,
    String? urltestTolerance,
    String? domainStrategy,
    String? bindInterface,
  }) => HomeProxyRoutingNode(
    section: section ?? this.section,
    label: label ?? this.label,
    enabled: enabled ?? this.enabled,
    node: node ?? this.node,
    outbound: outbound ?? this.outbound,
    urltestNodes: urltestNodes ?? this.urltestNodes,
    urltestInterval: urltestInterval ?? this.urltestInterval,
    urltestTolerance: urltestTolerance ?? this.urltestTolerance,
    domainStrategy: domainStrategy ?? this.domainStrategy,
    bindInterface: bindInterface ?? this.bindInterface,
  );
}

/// Geodata / domain rule resource metadata from `luci.homeproxy.resources_get_version`.
class HomeProxyResourceInfo {
  const HomeProxyResourceInfo({
    required this.type,
    required this.label,
    this.version,
    this.error,
  });

  final String type;
  final String label;
  final String? version;
  final String? error;

  static const allTypes = <(String type, String label)>[
    ('china_ip4', '中国 IPv4 地址段'),
    ('china_ip6', '中国 IPv6 地址段'),
    ('china_list', '中国直连域名列表'),
    ('gfw_list', 'GFW 代理域名列表'),
  ];
}

/// Full UCI + runtime snapshot for `HomeProxyPage`.
class HomeProxyConfig {
  const HomeProxyConfig({
    this.installed = false,
    this.running = false,
    this.statusKnown = true,
    this.serverRunning = false,
    this.enabled = false,
    this.version,
    this.features = const HomeProxyFeatures(),
    this.mainNode = 'nil',
    this.mainUdpNode = 'same',
    this.mainUrltestNodes = const [],
    this.mainUrltestInterval = '',
    this.mainUrltestTolerance = '',
    this.mainUdpUrltestNodes = const [],
    this.mainUdpUrltestInterval = '',
    this.mainUdpUrltestTolerance = '',
    this.defaultOutbound = 'direct-out',
    this.routingMode = 'bypass_mainland_china',
    this.routingPort = 'common',
    this.proxyMode = 'redirect_tproxy',
    this.dnsServer = '8.8.8.8',
    this.chinaDnsServer = '223.5.5.5',
    this.ipv6Support = true,
    this.logLevel = 'warn',
    this.serverEnabled = false,
    this.autoUpdate = false,
    this.autoUpdateTime = '2',
    this.updateViaProxy = false,
    this.allowInsecure = false,
    this.filterNodes = 'blacklist',
    this.filterKeywords = const [],
    this.userAgent = '',
    this.packetEncoding = 'xudp',
    this.subscriptions = const [],
    this.nodes = const [],
    this.routingNodes = const [],
    this.resources = const [],
  });

  final bool installed;
  final bool statusKnown;
  final bool running;
  final bool serverRunning;
  final bool enabled;
  final String? version;
  final HomeProxyFeatures features;
  final String mainNode;
  final String mainUdpNode;
  final List<String> mainUrltestNodes;
  final String mainUrltestInterval;
  final String mainUrltestTolerance;
  final List<String> mainUdpUrltestNodes;
  final String mainUdpUrltestInterval;
  final String mainUdpUrltestTolerance;
  final String defaultOutbound;
  final String routingMode;
  final String routingPort;
  final String proxyMode;
  final String dnsServer;
  final String chinaDnsServer;
  final bool ipv6Support;
  final String logLevel;
  final bool serverEnabled;
  final bool autoUpdate;
  final String autoUpdateTime;
  final bool updateViaProxy;
  final bool allowInsecure;
  final String filterNodes;
  final List<String> filterKeywords;
  final String userAgent;
  final String packetEncoding;
  final List<HomeProxySubscription> subscriptions;
  final List<HomeProxyNode> nodes;
  final List<HomeProxyRoutingNode> routingNodes;
  final List<HomeProxyResourceInfo> resources;

  HomeProxyConfig copyWith({
    bool? installed,
    bool? running,
    bool? statusKnown,
    bool? serverRunning,
    bool? enabled,
    String? version,
    HomeProxyFeatures? features,
    String? mainNode,
    String? mainUdpNode,
    List<String>? mainUrltestNodes,
    String? mainUrltestInterval,
    String? mainUrltestTolerance,
    List<String>? mainUdpUrltestNodes,
    String? mainUdpUrltestInterval,
    String? mainUdpUrltestTolerance,
    String? defaultOutbound,
    String? routingMode,
    String? routingPort,
    String? proxyMode,
    String? dnsServer,
    String? chinaDnsServer,
    bool? ipv6Support,
    String? logLevel,
    bool? serverEnabled,
    bool? autoUpdate,
    String? autoUpdateTime,
    bool? updateViaProxy,
    bool? allowInsecure,
    String? filterNodes,
    List<String>? filterKeywords,
    String? userAgent,
    String? packetEncoding,
    List<HomeProxySubscription>? subscriptions,
    List<HomeProxyNode>? nodes,
    List<HomeProxyRoutingNode>? routingNodes,
    List<HomeProxyResourceInfo>? resources,
  }) => HomeProxyConfig(
    installed: installed ?? this.installed,
    running: running ?? this.running,
    statusKnown: statusKnown ?? this.statusKnown,
    serverRunning: serverRunning ?? this.serverRunning,
    enabled: enabled ?? this.enabled,
    version: version ?? this.version,
    features: features ?? this.features,
    mainNode: mainNode ?? this.mainNode,
    mainUdpNode: mainUdpNode ?? this.mainUdpNode,
    mainUrltestNodes: mainUrltestNodes ?? this.mainUrltestNodes,
    mainUrltestInterval: mainUrltestInterval ?? this.mainUrltestInterval,
    mainUrltestTolerance: mainUrltestTolerance ?? this.mainUrltestTolerance,
    mainUdpUrltestNodes: mainUdpUrltestNodes ?? this.mainUdpUrltestNodes,
    mainUdpUrltestInterval:
        mainUdpUrltestInterval ?? this.mainUdpUrltestInterval,
    mainUdpUrltestTolerance:
        mainUdpUrltestTolerance ?? this.mainUdpUrltestTolerance,
    defaultOutbound: defaultOutbound ?? this.defaultOutbound,
    routingMode: routingMode ?? this.routingMode,
    routingPort: routingPort ?? this.routingPort,
    proxyMode: proxyMode ?? this.proxyMode,
    dnsServer: dnsServer ?? this.dnsServer,
    chinaDnsServer: chinaDnsServer ?? this.chinaDnsServer,
    ipv6Support: ipv6Support ?? this.ipv6Support,
    logLevel: logLevel ?? this.logLevel,
    serverEnabled: serverEnabled ?? this.serverEnabled,
    autoUpdate: autoUpdate ?? this.autoUpdate,
    autoUpdateTime: autoUpdateTime ?? this.autoUpdateTime,
    updateViaProxy: updateViaProxy ?? this.updateViaProxy,
    allowInsecure: allowInsecure ?? this.allowInsecure,
    filterNodes: filterNodes ?? this.filterNodes,
    filterKeywords: filterKeywords ?? this.filterKeywords,
    userAgent: userAgent ?? this.userAgent,
    packetEncoding: packetEncoding ?? this.packetEncoding,
    subscriptions: subscriptions ?? this.subscriptions,
    nodes: nodes ?? this.nodes,
    routingNodes: routingNodes ?? this.routingNodes,
    resources: resources ?? this.resources,
  );

  String? get coreVersion => features.version;

  bool get canStartClient {
    if (routingMode == 'custom') {
      return defaultOutbound.isNotEmpty && defaultOutbound != 'nil';
    }
    return mainNode.isNotEmpty && mainNode != 'nil';
  }

  HomeProxyNode? nodeById(String id) {
    final clean = id.trim();
    if (clean.isEmpty ||
        clean == 'nil' ||
        clean == 'same' ||
        clean == 'urltest') {
      return null;
    }
    for (final n in nodes) {
      if (n.section == clean) return n;
    }
    return null;
  }

  HomeProxyRoutingNode? routingNodeById(String id) {
    final clean = id.trim();
    if (clean.isEmpty ||
        clean == 'nil' ||
        clean == 'direct-out' ||
        clean == 'block-out') {
      return null;
    }
    for (final rn in routingNodes) {
      if (rn.section == clean) return rn;
    }
    return null;
  }

  String routingNodeTargetLabel(HomeProxyRoutingNode rn) {
    if (rn.isUrltest) {
      final count = rn.urltestNodes.length;
      return count > 0 ? 'URLTest 自动 ($count 节点)' : 'URLTest 自动测速';
    }
    final n = nodeById(rn.node);
    if (n != null) return n.displayLabel;
    return rn.node.isEmpty ? '未绑定节点' : rn.node;
  }

  String get defaultOutboundLabel {
    final o = defaultOutbound.trim();
    if (o.isEmpty || o == 'nil') return '停用服务';
    if (o == 'direct-out') return '默认直连';
    if (o == 'block-out') return '默认拦截';
    return routingNodeById(o)?.displayLabel ?? o;
  }

  String get activeMainNodeLabel {
    if (routingMode == 'custom') {
      return '自定义 · $defaultOutboundLabel';
    }
    if (mainNode == 'urltest') {
      final count = mainUrltestNodes.length;
      return count > 0 ? 'URLTest ($count 节点)' : 'URLTest 自动测速';
    }
    final n = nodeById(mainNode);
    if (n != null) return n.displayLabel;
    if (mainNode.isEmpty || mainNode == 'nil') return '未选择主节点';
    return mainNode;
  }

  String get activeUdpNodeLabel {
    if (routingMode == 'custom') return '由自定义出站决定';
    if (proxyMode == 'redirect') return '仅代理 TCP';
    final u = mainUdpNode.trim();
    if (u == 'same') return '与主节点相同';
    if (u == 'urltest') {
      final count = mainUdpUrltestNodes.length;
      return count > 0 ? 'URLTest ($count 节点)' : 'URLTest 自动测速';
    }
    if (u.isEmpty || u == 'nil') return '不代理 UDP';
    return nodeById(u)?.displayLabel ?? u;
  }

  List<String> get nodeGroups {
    final seen = <String>{};
    final out = <String>[];
    for (final n in nodes) {
      final g = n.groupLabel.trim().isEmpty ? '手动节点' : n.groupLabel.trim();
      if (seen.add(g)) out.add(g);
    }
    return out;
  }

  int get subscriptionNodeCount =>
      nodes.where((n) => n.groupHash.isNotEmpty).length;

  HomeProxySummary toSummary() => HomeProxySummary(
    installed: installed,
    running: running,
    statusKnown: statusKnown,
    serverRunning: serverRunning,
    enabled: enabled,
    version: version,
    coreVersion: coreVersion,
    routingMode: routingMode,
    proxyMode: proxyMode,
    mainNodeId: mainNode,
    mainNodeLabel: activeMainNodeLabel,
    mainUdpNodeId: mainUdpNode,
    mainUdpNodeLabel: activeUdpNodeLabel,
    nodeCount: nodes.length,
    subscriptionCount: subscriptions.length,
    ipv6Support: ipv6Support,
  );
}

String homeProxyRoutingModeLabel(String mode) =>
    switch (mode.trim().toLowerCase()) {
      'bypass_mainland_china' => '绕过大陆',
      'gfwlist' => 'GFW 列表',
      'proxy_mainland_china' => '仅代理大陆',
      'global' => '全局代理',
      'custom' => '自定义路由',
      _ => mode.isEmpty ? '绕过大陆' : mode,
    };

String homeProxyProxyModeLabel(String mode) =>
    switch (mode.trim().toLowerCase()) {
      'redirect' => 'Redirect TCP',
      'redirect_tproxy' => 'Redirect + TProxy',
      'redirect_tun' => 'Redirect + TUN',
      'tun' => 'TUN TCP/UDP',
      _ => mode.isEmpty ? 'Redirect + TProxy' : mode,
    };
