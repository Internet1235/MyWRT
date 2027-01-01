import 'app_logger.dart';
import 'models.dart';
import 'passwall_models.dart';
import 'ubus_client.dart';
import 'ubus_openwrt_ext.dart';

/// Direct OpenWrt `/ubus` UCI, `rc`, `file.read`, and script extensions for
/// `luci-app-passwall` and `luci-app-passwall2`.
extension UbusPassWallExtensions on UbusClient {
  static String? _resolveBackendFromServices(List<RouterService> services) {
    final hasPw = services.any((s) => s.name == 'passwall');
    if (hasPw) return 'passwall';
    final hasPw2 = services.any((s) => s.name == 'passwall2');
    if (hasPw2) return 'passwall2';
    return null;
  }

  Future<PassWallSummary> fetchPassWallSummary(
    List<RouterService> services, {
    PassWallSummary? previous,
  }) => AppLogger.instance.trace('passwall.fetchPassWallSummary', () async {
    final detectedBackend = _resolveBackendFromServices(services);
    if (detectedBackend == null) {
      // Fallback probe in case rc.list omitted passwall but UCI exists.
      for (final candidate in const ['passwall', 'passwall2']) {
        final raw = await tryUciGet(candidate);
        if (raw.isNotEmpty) {
          return _parseConfigFromUci(
            backend: candidate,
            values: raw,
            svc: null,
            version: previous?.version,
          ).toSummary();
        }
      }
      return const PassWallSummary(installed: false);
    }

    final svc = services.firstWhere((s) => s.name == detectedBackend);
    final values = await tryUciGet(detectedBackend);

    String? version = previous?.version;
    if (version == null || version.isEmpty) {
      version = await _detectPassWallVersion(detectedBackend);
    }

    return _parseConfigFromUci(
      backend: detectedBackend,
      values: values,
      svc: svc,
      version: version,
    ).toSummary();
  });

  Future<PassWallConfig> fetchPassWallConfig({String? backend}) => AppLogger.instance.trace('passwall.fetchPassWallConfig', () async {
    List<RouterService> services = const [];
    try {
      services = await fetchServices();
    } catch (_) {}

    final targetBackend =
        backend ?? _resolveBackendFromServices(services) ?? 'passwall';
    RouterService? svc;
    for (final s in services) {
      if (s.name == targetBackend) {
        svc = s;
        break;
      }
    }

    final values = await tryUciGet(targetBackend);
    final version = await _detectPassWallVersion(targetBackend);
    return _parseConfigFromUci(
      backend: targetBackend,
      values: values,
      svc: svc,
      version: version,
    );
  });

  Future<String?> _detectPassWallVersion(String backend) {
    final pkgName = backend == 'passwall2'
        ? 'luci-app-passwall2'
        : 'luci-app-passwall';
    return detectPackageVersion([pkgName]);
  }

  PassWallConfig _parseConfigFromUci({
    required String backend,
    required Map<String, dynamic> values,
    required RouterService? svc,
    required String? version,
  }) {
    String globalSecName = '@global[0]';
    Map<String, dynamic> globalMap = const {};
    final nodes = <PassWallNode>[];
    final subs = <PassWallSubscription>[];

    values.forEach((secName, rawSec) {
      if (rawSec is! Map) return;
      final m = asMap(rawSec);
      final type = (asStr(m['.type']) ?? '').toLowerCase();
      if (type == 'global' && globalMap.isEmpty) {
        globalSecName = secName;
        globalMap = m;
      } else if (type == 'nodes') {
        final remarks = asStr(m['remarks']) ?? '';
        final address = asStr(m['address']) ?? asStr(m['server']) ?? '';
        final port = asInt(m['port']) ?? 0;
        final nodeType = asStr(m['type']) ?? '';
        final proto = asStr(m['protocol']) ?? '';
        final group = asStr(m['group']) ?? asStr(m['add_from']) ?? '';
        nodes.add(
          PassWallNode(
            section: secName,
            remarks: remarks,
            type: nodeType,
            protocol: proto,
            address: address,
            port: port,
            group: group,
          ),
        );
      } else if (type == 'subscribe_list') {
        final url = asStr(m['url']) ?? '';
        final remark = asStr(m['remark']) ?? asStr(m['name']) ?? secName;
        subs.add(
          PassWallSubscription(
            section: secName,
            remark: remark,
            url: url,
            enabled: asStr(m['enabled']) != '0',
          ),
        );
      }
    });

    final uciEnabled = asStr(globalMap['enabled']) == '1';
    final installed = svc != null || values.isNotEmpty;
    final running = svc != null ? svc.running : uciEnabled;
    final tcpNode = asStr(globalMap['tcp_node']) ?? 'nil';
    final udpNode = asStr(globalMap['udp_node']) ?? 'same';
    final tcpMode =
        asStr(globalMap['tcp_proxy_mode']) ??
        asStr(globalMap['proxy_mode']) ??
        'chnroute';
    final udpMode = asStr(globalMap['udp_proxy_mode']) ?? tcpMode;
    final localhostProxy = asStr(globalMap['localhost_proxy']) != '0';
    final clientProxy = asStr(globalMap['client_proxy']) != '0';
    final dnsShunt =
        asStr(globalMap['dns_shunt']) ??
        asStr(globalMap['dns_mode']) ??
        'chinadns-ng';
    final remoteDns = asStr(globalMap['remote_dns']) ?? '1.1.1.1';

    return PassWallConfig(
      backend: backend,
      globalSection: globalSecName,
      installed: installed,
      running: running,
      enabled: svc?.enabled ?? uciEnabled,
      uciEnabled: uciEnabled,
      version: version,
      tcpNode: tcpNode,
      udpNode: udpNode,
      tcpProxyMode: tcpMode,
      udpProxyMode: udpMode,
      localhostProxy: localhostProxy,
      clientProxy: clientProxy,
      dnsShunt: dnsShunt,
      remoteDns: remoteDns,
      nodes: nodes,
      subscriptions: subs,
    );
  }

  Future<void> controlPassWallService({
    required String backend,
    required String action,
    String globalSection = '@global[0]',
  }) => AppLogger.instance.trace('passwall.controlPassWallService', () async {
    if (action == 'start' || action == 'stop') {
      try {
        await uciSetAndCommit(backend, globalSection, {
          'enabled': action == 'start' ? '1' : '0',
        });
      } catch (_) {}
    }
    await controlService(backend, action);
  });

  Future<void> selectPassWallNode({
    required String backend,
    required String globalSection,
    String? tcpNode,
    String? udpNode,
    bool restart = true,
  }) => AppLogger.instance.trace('passwall.selectPassWallNode', () async {
    final updates = <String, dynamic>{
      'tcp_node': ?tcpNode,
      'udp_node': ?udpNode,
    };
    if (updates.isEmpty) return;
    await uciSetAndCommit(backend, globalSection, updates);
    if (restart) {
      await controlService(backend, 'restart');
    }
  });

  Future<void> setPassWallProxyMode({
    required String backend,
    required String globalSection,
    required String tcpProxyMode,
    String? udpProxyMode,
    bool restart = true,
  }) => AppLogger.instance.trace('passwall.setPassWallProxyMode', () async {
    final updates = <String, dynamic>{
      'tcp_proxy_mode': tcpProxyMode,
      'udp_proxy_mode': ?udpProxyMode,
    };
    await uciSetAndCommit(backend, globalSection, updates);
    if (restart) {
      await controlService(backend, 'restart');
    }
  });

  Future<void> savePassWallSettings({
    required String backend,
    required String globalSection,
    required bool localhostProxy,
    required bool clientProxy,
    required String udpProxyMode,
    required String dnsShunt,
    required String remoteDns,
    bool restart = true,
  }) => AppLogger.instance.trace('passwall.savePassWallSettings', () async {
    await uciSetAndCommit(backend, globalSection, {
      'localhost_proxy': localhostProxy ? '1' : '0',
      'client_proxy': clientProxy ? '1' : '0',
      'udp_proxy_mode': udpProxyMode,
      'dns_shunt': dnsShunt,
      'remote_dns': remoteDns.trim().isEmpty ? '1.1.1.1' : remoteDns.trim(),
    });
    if (restart) {
      await controlService(backend, 'restart');
    }
  });

  Future<void> savePassWallSubscription({
    required String backend,
    required PassWallSubscription sub,
  }) => AppLogger.instance.trace('passwall.savePassWallSubscription', () async {
    final values = <String, dynamic>{
      'remark': sub.remark.trim(),
      'url': sub.url.trim(),
      'enabled': sub.enabled ? '1' : '0',
    };
    if (sub.section.isEmpty) {
      await call('uci', 'add', {
        'config': backend,
        'type': 'subscribe_list',
        'values': values,
      });
      await call('uci', 'commit', {'config': backend});
    } else {
      await uciSetAndCommit(backend, sub.section, values);
    }
  });

  Future<void> deletePassWallSubscription({
    required String backend,
    required String section,
  }) => AppLogger.instance.trace('passwall.deletePassWallSubscription', () async {
    await call('uci', 'delete', {'config': backend, 'section': section});
    await call('uci', 'commit', {'config': backend});
  });

  Future<String> updatePassWallSubscriptions({
    required String backend,
    String? section,
  }) => AppLogger.instance.trace('passwall.updatePassWallSubscriptions', () async {
    final script = '/usr/share/$backend/subscribe.lua';
    final args = <String>[
      script,
      'start',
      if (section != null && section.isNotEmpty) section,
    ];
    final res = await call('file', 'exec', {
      'command': '/usr/bin/lua',
      'params': args,
    });
    final stdout = asStr(res['stdout']) ?? '';
    final stderr = asStr(res['stderr']) ?? '';
    final combined = [stdout, stderr].where((s) => s.isNotEmpty).join('\n');
    return combined.isEmpty ? '订阅更新任务已执行' : combined;
  });

  Future<List<String>> fetchPassWallRunLog({
    String backend = 'passwall',
    int maxLines = 200,
  }) => AppLogger.instance.trace('passwall.fetchPassWallRunLog', () async {
    for (final path in ['/tmp/log/$backend.log', '/tmp/etc/$backend.log']) {
      final raw = await tryReadTextFile(path);
      if (raw == null) continue;
      final lines = raw
          .split('\n')
          .map((e) => e.trimRight())
          .where((e) => e.isNotEmpty)
          .toList();
      if (lines.length > maxLines) {
        return lines.sublist(lines.length - maxLines);
      }
      return lines;
    }
    return const [];
  });

  Future<void> clearPassWallRunLog({String backend = 'passwall'}) => AppLogger.instance.trace('passwall.clearPassWallRunLog', () async {
    await call('file', 'exec', {
      'command': '/bin/sh',
      'params': ['-c', ': > /tmp/log/$backend.log 2>/dev/null || true'],
    });
  });

  /// Lightweight TCP connect latency probe (returns ms, or 0 on timeout/fail).
  Future<int> probePassWallNodeLatency(PassWallNode node) =>
      probeTcpLatency(node.address, node.port, mockKey: node.section);
}
