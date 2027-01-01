import 'app_logger.dart';
import 'homeproxy_models.dart';
import 'models.dart';
import 'ubus_client.dart';
import 'ubus_openwrt_ext.dart';

export 'homeproxy_models.dart';

/// Direct OpenWrt / ImmortalWrt `/ubus` UCI, `rc`, `service.list`, `file`, and
/// `luci.homeproxy` RPC extensions for `immortalwrt/homeproxy`.
extension UbusHomeProxyExtensions on UbusClient {
  static const _uciConfig = 'homeproxy';
  static const _runDir = '/var/run/homeproxy';

  Future<HomeProxyProcessStatus> _fetchHomeProxyInstanceState() =>
      fetchHomeProxyProcessStatus();

  Future<HomeProxyFeatures> fetchHomeProxyFeatures() => AppLogger.instance.trace('homeproxy.fetchHomeProxyFeatures', () async {
    try {
      final res = await call('luci.homeproxy', 'singbox_get_features');
      return HomeProxyFeatures.fromJson(res);
    } catch (_) {
      return const HomeProxyFeatures();
    }
  });

  Future<List<HomeProxyResourceInfo>> fetchHomeProxyResources() => AppLogger.instance.trace('homeproxy.fetchHomeProxyResources', () async {
    final futures = <Future<HomeProxyResourceInfo>>[
      for (final (type, label) in HomeProxyResourceInfo.allTypes)
        call('luci.homeproxy', 'resources_get_version', {'type': type})
            .then((res) {
              final ver = asStr(res['version'])?.trim();
              final err = asStr(res['error'])?.trim();
              return HomeProxyResourceInfo(
                type: type,
                label: label,
                version: (ver == null || ver.isEmpty) ? null : ver,
                error: (err == null || err.isEmpty) ? null : err,
              );
            })
            .catchError(
              (_) => HomeProxyResourceInfo(
                type: type,
                label: label,
                error: '未读取',
              ),
            ),
    ];
    return Future.wait(futures);
  });

  Future<HomeProxySummary> fetchHomeProxySummary(
    List<RouterService> services, {
    HomeProxySummary? previous,
  }) => AppLogger.instance.trace('homeproxy.fetchHomeProxySummary', () async {
    RouterService? svc;
    for (final s in services) {
      if (s.name == _uciConfig) {
        svc = s;
        break;
      }
    }
    final values = await tryUciGet(_uciConfig);
    if (svc == null && values.isEmpty) {
      return const HomeProxySummary(installed: false);
    }

    final instFuture = svc?.homeProxyStatus != null
        ? Future.value(svc!.homeProxyStatus!)
        : _fetchHomeProxyInstanceState();
    final needCore = (previous?.coreVersion ?? '').isEmpty;
    final featuresFuture = needCore
        ? fetchHomeProxyFeatures()
        : Future.value(HomeProxyFeatures(version: previous!.coreVersion));
    final needVer = (previous?.version ?? '').isEmpty;
    final verFuture = needVer
        ? detectPackageVersion(const ['luci-app-homeproxy'])
        : Future.value(previous!.version);

    final inst = await instFuture;
    final features = await featuresFuture;
    final version = await verFuture;

    return _parseConfigFromUci(
      values: values,
      svc: svc,
      inst: inst,
      features: features,
      version: version,
      resources: const [],
    ).toSummary();
  });

  Future<HomeProxyConfig> fetchHomeProxyConfig({
    HomeProxyConfig? previous,
    bool includeStatic = true,
  }) => AppLogger.instance.trace('homeproxy.fetchHomeProxyConfig', () async {
    final reuseStatic = !includeStatic && previous != null && previous.installed;
    final servicesFuture = reuseStatic
        ? Future.value(<RouterService>[
            RouterService(
              name: _uciConfig,
              enabled: previous.enabled,
              running: previous.running,
            ),
          ])
        : fetchServices().catchError((_) => const <RouterService>[]);
    final valuesFuture = tryUciGet(_uciConfig);
    final instFuture = reuseStatic
        ? _fetchHomeProxyInstanceState()
        : servicesFuture.then((services) {
            final state = services.where((s) => s.name == _uciConfig)
                .firstOrNull?.homeProxyStatus;
            return state == null ? _fetchHomeProxyInstanceState() : Future.value(state);
          });
    final featuresFuture = (reuseStatic && previous.features.loaded)
        ? Future.value(previous.features)
        : fetchHomeProxyFeatures();
    final verFuture = (reuseStatic && (previous.version ?? '').isNotEmpty)
        ? Future.value(previous.version)
        : detectPackageVersion(const ['luci-app-homeproxy']);
    final resFuture = (reuseStatic && previous.resources.isNotEmpty)
        ? Future.value(previous.resources)
        : fetchHomeProxyResources();

    final services = await servicesFuture;
    RouterService? svc;
    for (final s in services) {
      if (s.name == _uciConfig) {
        svc = s;
        break;
      }
    }
    return _parseConfigFromUci(
      values: await valuesFuture,
      svc: svc,
      inst: await instFuture,
      features: await featuresFuture,
      version: await verFuture,
      resources: await resFuture,
    );
  });

  static List<String> _readStringList(Object? raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return [raw.trim()];
    }
    return const [];
  }

  HomeProxyConfig _parseConfigFromUci({
    required Map<String, dynamic> values,
    required RouterService? svc,
    required HomeProxyProcessStatus inst,
    required HomeProxyFeatures features,
    required String? version,
    required List<HomeProxyResourceInfo> resources,
  }) {
    final cfg = asMap(values['config']);
    final routing = asMap(values['routing']);
    final sub = asMap(values['subscription']);
    final server = asMap(values['server']);

    final subUrls = _readStringList(sub['subscription_url']);
    final subscriptions = [
      for (final u in subUrls) HomeProxySubscription.parse(u),
    ];
    final groupTitleByHash = <String, String>{
      for (final s in subscriptions) s.hash: s.title,
    };

    final nodes = <HomeProxyNode>[];
    final routingNodes = <HomeProxyRoutingNode>[];
    values.forEach((secName, rawSec) {
      if (rawSec is! Map) return;
      final m = asMap(rawSec);
      final secType = (asStr(m['.type']) ?? '').toLowerCase();
      if (secType == 'node') {
        final type = (asStr(m['type']) ?? '').trim();
        final isDirect = type.toLowerCase() == 'direct';
        final address = isDirect
            ? (asStr(m['override_address']) ?? asStr(m['address']) ?? '')
            : (asStr(m['address']) ?? '');
        final port = isDirect
            ? (asInt(m['override_port']) ?? asInt(m['port']) ?? 0)
            : (asInt(m['port']) ?? 0);
        final gHash = (asStr(m['grouphash']) ?? '').trim().toLowerCase();
        final gLabel = gHash.isEmpty
            ? '手动节点'
            : (groupTitleByHash[gHash] ?? '订阅分组');
        nodes.add(
          HomeProxyNode(
            section: secName,
            label: asStr(m['label']) ?? '',
            type: type,
            address: address,
            port: port,
            groupHash: gHash,
            groupLabel: gLabel,
          ),
        );
      } else if (secType == 'routing_node') {
        routingNodes.add(
          HomeProxyRoutingNode(
            section: secName,
            label: asStr(m['label']) ?? '',
            enabled: asStr(m['enabled']) != '0',
            node: (asStr(m['node']) ?? '').trim(),
            outbound: (asStr(m['outbound']) ?? '').trim(),
            urltestNodes: _readStringList(m['urltest_nodes']),
            urltestInterval: (asStr(m['urltest_interval']) ?? '').trim(),
            urltestTolerance: (asStr(m['urltest_tolerance']) ?? '').trim(),
            domainStrategy: (asStr(m['domain_strategy']) ?? '').trim(),
            bindInterface: (asStr(m['bind_interface']) ?? '').trim(),
          ),
        );
      }
    });

    final installed = svc != null || values.isNotEmpty;
    final running = inst.known && inst.clientRunning;

    return HomeProxyConfig(
      installed: installed,
      running: running,
      statusKnown: inst.known,
      serverRunning: inst.known && inst.serverRunning,
      enabled: svc?.enabled ?? false,
      version: version,
      features: features,
      mainNode: asStr(cfg['main_node']) ?? 'nil',
      mainUdpNode: asStr(cfg['main_udp_node']) ?? 'same',
      mainUrltestNodes: _readStringList(cfg['main_urltest_nodes']),
      mainUrltestInterval: (asStr(cfg['main_urltest_interval']) ?? '').trim(),
      mainUrltestTolerance: (asStr(cfg['main_urltest_tolerance']) ?? '').trim(),
      mainUdpUrltestNodes: _readStringList(cfg['main_udp_urltest_nodes']),
      mainUdpUrltestInterval:
          (asStr(cfg['main_udp_urltest_interval']) ?? '').trim(),
      mainUdpUrltestTolerance:
          (asStr(cfg['main_udp_urltest_tolerance']) ?? '').trim(),
      defaultOutbound: asStr(routing['default_outbound']) ?? 'direct-out',
      routingMode: asStr(cfg['routing_mode']) ?? 'bypass_mainland_china',
      routingPort: asStr(cfg['routing_port']) ?? 'common',
      proxyMode: asStr(cfg['proxy_mode']) ?? 'redirect_tproxy',
      dnsServer: asStr(cfg['dns_server']) ?? '8.8.8.8',
      chinaDnsServer: asStr(cfg['china_dns_server']) ?? '223.5.5.5',
      ipv6Support: asStr(cfg['ipv6_support']) != '0',
      logLevel: asStr(cfg['log_level']) ?? 'warn',
      serverEnabled: asStr(server['enabled']) == '1',
      autoUpdate: asStr(sub['auto_update']) == '1',
      autoUpdateTime: asStr(sub['auto_update_time']) ?? '2',
      updateViaProxy: asStr(sub['update_via_proxy']) == '1',
      allowInsecure: asStr(sub['allow_insecure']) == '1',
      filterNodes: asStr(sub['filter_nodes']) ?? 'disabled',
      filterKeywords: _readStringList(sub['filter_keywords']),
      userAgent: asStr(sub['user_agent']) ?? '',
      packetEncoding: asStr(sub['packet_encoding']) ?? 'xudp',
      subscriptions: subscriptions,
      nodes: nodes,
      routingNodes: routingNodes,
      resources: resources,
    );
  }

  Future<void> controlHomeProxyService(String action) =>
      controlService(_uciConfig, action);

  // uciCommit can use the authorized uci.apply fallback, which already
  // restarts the service. Keep all post-commit writers on one restart policy.
  Future<void> _restartAfterCommit(bool restart) async {
    if (restart && !lastUciCommitTriggeredReload) {
      await controlHomeProxyService('restart');
    }
  }

  Future<void> selectHomeProxyNode({
    String? mainNode,
    String? mainUdpNode,
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.selectHomeProxyNode', () async {
    final updates = <String, dynamic>{
      'main_node': ?mainNode,
      'main_udp_node': ?mainUdpNode,
    };
    if (updates.isEmpty) return;
    await uciSetAndCommit(_uciConfig, 'config', updates);
    await _restartAfterCommit(restart);
  });

  Future<void> setHomeProxyRoutingMode(
    String routingMode, {
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.setHomeProxyRoutingMode', () async {
    await uciSetAndCommit(_uciConfig, 'config', {'routing_mode': routingMode});
    await _restartAfterCommit(restart);
  });

  Future<void> _tryDeleteOption(String section, String option) => AppLogger.instance.trace('homeproxy.tryDeleteOption', () async {
    try {
      await uciDeleteOptionOrSection(_uciConfig, section, option: option);
    } on UbusException catch (e) {
      if (e.code != 4 && e.code != 5) rethrow;
    }
  });

  /// Saves TCP (`main_urltest_*`) or UDP (`main_udp_urltest_*`) URLTest group
  /// configuration in `homeproxy.config`.
  Future<void> saveHomeProxyUrltestConfig({
    required bool isUdp,
    required List<String> nodeIds,
    String interval = '',
    String tolerance = '',
    bool activateUrltest = false,
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.saveHomeProxyUrltestConfig', () async {
    final prefix = isUdp ? 'main_udp_urltest' : 'main_urltest';
    final cleanNodes = nodeIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    final cleanInterval = interval.trim();
    final cleanTolerance = tolerance.trim();

    final updates = <String, dynamic>{
      if (activateUrltest) (isUdp ? 'main_udp_node' : 'main_node'): 'urltest',
      if (cleanNodes.isNotEmpty) '${prefix}_nodes': cleanNodes,
      if (cleanInterval.isNotEmpty) '${prefix}_interval': cleanInterval,
      if (cleanTolerance.isNotEmpty) '${prefix}_tolerance': cleanTolerance,
    };
    if (updates.isNotEmpty) {
      await uciSetValues(_uciConfig, 'config', updates);
    }
    if (cleanNodes.isEmpty) {
      await _tryDeleteOption('config', '${prefix}_nodes');
    }
    if (cleanInterval.isEmpty) {
      await _tryDeleteOption('config', '${prefix}_interval');
    }
    if (cleanTolerance.isEmpty) {
      await _tryDeleteOption('config', '${prefix}_tolerance');
    }
    await uciCommit(_uciConfig);
    await _restartAfterCommit(restart);
  });

  /// Sets `homeproxy.routing.default_outbound` used in `custom` routing mode.
  Future<void> setHomeProxyDefaultOutbound(
    String outbound, {
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.setHomeProxyDefaultOutbound', () async {
    await uciSetAndCommit(_uciConfig, 'routing', {
      'default_outbound': outbound.trim(),
    });
    await _restartAfterCommit(restart);
  });

  /// Creates or updates a `config routing_node` outbound group section used in
  /// HomeProxy's `custom` routing mode.
  Future<String> saveHomeProxyRoutingNode({
    String? section,
    required String label,
    required bool enabled,
    required String node,
    String outbound = '',
    List<String> urltestNodes = const [],
    String urltestInterval = '',
    String urltestTolerance = '',
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.saveHomeProxyRoutingNode', () async {
    final cleanLabel = label.trim();
    final cleanNode = node.trim();
    final cleanOutbound = cleanNode == 'urltest' ? '' : outbound.trim();
    final cleanUrltestNodes = urltestNodes
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    final cleanInterval = urltestInterval.trim();
    final cleanTolerance = urltestTolerance.trim();

    final targetSection = (section != null && section.trim().isNotEmpty)
        ? section.trim()
        : await uciAddSection(_uciConfig, 'routing_node', {
            'label': cleanLabel,
            'enabled': enabled ? '1' : '0',
            'node': cleanNode,
          });

    final updates = <String, dynamic>{
      'label': cleanLabel,
      'enabled': enabled ? '1' : '0',
      'node': cleanNode,
      if (cleanOutbound.isNotEmpty) 'outbound': cleanOutbound,
      if (cleanNode == 'urltest' && cleanUrltestNodes.isNotEmpty)
        'urltest_nodes': cleanUrltestNodes,
      if (cleanNode == 'urltest' && cleanInterval.isNotEmpty)
        'urltest_interval': cleanInterval,
      if (cleanNode == 'urltest' && cleanTolerance.isNotEmpty)
        'urltest_tolerance': cleanTolerance,
    };
    await uciSetValues(_uciConfig, targetSection, updates);
    if (cleanOutbound.isEmpty) {
      await _tryDeleteOption(targetSection, 'outbound');
    }
    if (cleanNode != 'urltest' || cleanUrltestNodes.isEmpty) {
      await _tryDeleteOption(targetSection, 'urltest_nodes');
    }
    if (cleanNode != 'urltest' || cleanInterval.isEmpty) {
      await _tryDeleteOption(targetSection, 'urltest_interval');
    }
    if (cleanNode != 'urltest' || cleanTolerance.isEmpty) {
      await _tryDeleteOption(targetSection, 'urltest_tolerance');
    }
    await uciCommit(_uciConfig);
    await _restartAfterCommit(restart);
    return targetSection;
  });

  /// Toggles `enabled` on an existing `config routing_node` section.
  Future<void> toggleHomeProxyRoutingNode(
    String section,
    bool enabled, {
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.toggleHomeProxyRoutingNode', () async {
    await uciSetAndCommit(_uciConfig, section, {
      'enabled': enabled ? '1' : '0',
    });
    await _restartAfterCommit(restart);
  });

  /// Deletes a `config routing_node` section (and falls back `default_outbound`
  /// to `direct-out` if it pointed at the removed section).
  Future<void> deleteHomeProxyRoutingNode(
    String section, {
    required HomeProxyConfig config,
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.deleteHomeProxyRoutingNode', () async {
    await uciDeleteOptionOrSection(_uciConfig, section);
    if (config.defaultOutbound == section) {
      await uciSetValues(_uciConfig, 'routing', {
        'default_outbound': 'direct-out',
      });
    }
    await uciCommit(_uciConfig);
    await _restartAfterCommit(restart);
  });

  Future<void> saveHomeProxySettings({
    required String proxyMode,
    required String routingPort,
    required String dnsServer,
    required String chinaDnsServer,
    required bool ipv6Support,
    required String logLevel,
    bool restart = true,
  }) => AppLogger.instance.trace('homeproxy.saveHomeProxySettings', () async {
    await uciSetValues(_uciConfig, 'config', {
      'proxy_mode': proxyMode,
      'routing_port': routingPort.trim(),
      'dns_server': dnsServer.trim().isEmpty ? '8.8.8.8' : dnsServer.trim(),
      'china_dns_server': chinaDnsServer.trim().isEmpty
          ? '223.5.5.5'
          : chinaDnsServer.trim(),
      'ipv6_support': ipv6Support ? '1' : '0',
      'log_level': logLevel,
    });
    await uciCommit(_uciConfig);
    await _restartAfterCommit(restart);
  });

  Future<void> saveHomeProxySubscriptions({
    required List<String> urls,
    required bool autoUpdate,
    required String autoUpdateTime,
    required bool updateViaProxy,
    required bool allowInsecure,
    required String filterNodes,
  }) => AppLogger.instance.trace('homeproxy.saveHomeProxySubscriptions', () async {
    final cleanUrls = urls
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final values = <String, dynamic>{
      'auto_update': autoUpdate ? '1' : '0',
      'auto_update_time': autoUpdateTime.trim().isEmpty
          ? '2'
          : autoUpdateTime.trim(),
      'update_via_proxy': updateViaProxy ? '1' : '0',
      'allow_insecure': allowInsecure ? '1' : '0',
      'filter_nodes': filterNodes,
      if (cleanUrls.isNotEmpty) 'subscription_url': cleanUrls,
    };
    await uciSetValues(_uciConfig, 'subscription', values);
    if (cleanUrls.isEmpty) {
      await _tryDeleteOption('subscription', 'subscription_url');
    }
    await uciCommit(_uciConfig);
  });

  Future<String> updateHomeProxySubscriptions() => AppLogger.instance.trace('homeproxy.updateHomeProxySubscriptions', () async {
    final res = await execCommand(
      '/etc/homeproxy/scripts/update_subscriptions.uc',
    );
    final combined = [
      res.stdout.trim(),
      res.stderr.trim(),
    ].where((s) => s.isNotEmpty).join('\n');
    if (!res.ok) {
      throw UbusException(
        combined.isNotEmpty ? combined : '订阅更新失败（退出码 ${res.code}）',
        code: res.code,
      );
    }
    return combined.isEmpty ? '订阅更新任务已执行' : combined;
  });

  Future<int> removeHomeProxySubscriptionNodes(HomeProxyConfig config) => AppLogger.instance.trace('homeproxy.removeHomeProxySubscriptionNodes', () async {
    final subSections = config.nodes
        .where((n) => n.groupHash.isNotEmpty)
        .map((n) => n.section)
        .toSet();
    if (subSections.isEmpty) return 0;
    for (final sec in subSections) {
      await uciDeleteOptionOrSection(_uciConfig, sec);
    }
    final reset = <String, dynamic>{
      if (subSections.contains(config.mainNode)) 'main_node': 'nil',
      if (subSections.contains(config.mainUdpNode)) 'main_udp_node': 'nil',
    };
    if (reset.isNotEmpty) {
      await uciSetValues(_uciConfig, 'config', reset);
    }
    await uciCommit(_uciConfig);
    return subSections.length;
  });

  /// Checks connectivity for `'baidu'` or `'google'` via `luci.homeproxy.connection_check`.
  Future<bool> checkHomeProxyConnection(String site) => AppLogger.instance.trace('homeproxy.checkHomeProxyConnection', () async {
    final res = await call('luci.homeproxy', 'connection_check', {
      'site': site,
    });
    return asBool(res['result']);
  });

  /// Triggers rule resource update via `luci.homeproxy.resources_update`.
  Future<({bool ok, int status, String message})> updateHomeProxyResource(
    String type,
  ) => AppLogger.instance.trace('homeproxy.updateHomeProxyResource', () async {
    final res = await call('luci.homeproxy', 'resources_update', {
      'type': type,
    });
    final status = asInt(res['status']) ?? -1;
    return switch (status) {
      0 => (ok: true, status: 0, message: '更新成功'),
      3 => (ok: true, status: 3, message: '已是最新版本'),
      2 => (ok: false, status: 2, message: '已有更新任务正在运行'),
      1 => (ok: false, status: 1, message: '更新失败，请检查网络'),
      _ => (ok: false, status: status, message: asStr(res['error']) ?? '未知错误'),
    };
  });

  Future<List<String>> fetchHomeProxyRunLog({
    String type = 'homeproxy', // homeproxy | sing-box-c | sing-box-s
    int maxLines = 200,
  }) => AppLogger.instance.trace('homeproxy.fetchHomeProxyRunLog', () async {
    final raw = await tryReadTextFile('$_runDir/$type.log');
    if (raw == null) return const [];
    final lines = raw
        .split('\n')
        .map((e) => e.trimRight())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.length > maxLines) {
      return lines.sublist(lines.length - maxLines);
    }
    return lines;
  });

  Future<void> clearHomeProxyRunLog({String type = 'homeproxy'}) => AppLogger.instance.trace('homeproxy.clearHomeProxyRunLog', () async {
    try {
      final res = await call('luci.homeproxy', 'log_clean', {'type': type});
      if (asBool(res['result'])) return;
    } catch (_) {}
    if (type == 'homeproxy' || type == 'sing-box-c' || type == 'sing-box-s') {
      await execCommand('/bin/sh', [
        '-c',
        ': > $_runDir/$type.log 2>/dev/null || true',
      ]);
    }
  });

  Future<int> probeHomeProxyNodeLatency(HomeProxyNode node) =>
      probeTcpLatency(node.address, node.port, mockKey: node.section);
}
