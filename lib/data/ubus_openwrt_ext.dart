import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_logger.dart';
import 'models.dart';
import 'package_version.dart';
import 'ubus_client.dart';

typedef CommandExecResult = ({
  bool ok,
  int code,
  String stdout,
  String stderr,
});

/// Direct OpenWrt / ImmortalWrt `/ubus` extensions for native system, firewall,
/// package manager (`apk` / `opkg`), realtime stats, admin, and sysupgrade modules.
extension UbusOpenWrtExtensions on UbusClient {
  Future<CommandExecResult> execCommand(
    String command, [
    List<String> params = const [],
  ]) => AppLogger.instance.trace('openwrt.execCommand', () async {
    final res = await call('file', 'exec', {
      'command': command,
      'params': params,
    });
    final code = asInt(res['code']) ?? -1;
    final stdout = asStr(res['stdout']) ?? '';
    final stderr = asStr(res['stderr']) ?? '';
    return (ok: code == 0, code: code, stdout: stdout, stderr: stderr);
  });

  Future<String?> tryReadTextFile(String path) => AppLogger.instance.trace('openwrt.tryReadTextFile', () async {
    try {
      final res = await call('file', 'read', {'path': path, 'base64': false});
      return res['data']?.toString() ?? '';
    } catch (_) {
      return null;
    }
  });

  Future<void> writeTextFile(
    String path,
    String data, {
    int? mode,
  }) => AppLogger.instance.trace('openwrt.writeTextFile', () async {
    await call('file', 'write', {
      'path': path,
      'data': data,
      'base64': false,
      'mode': ?mode,
    });
  });

  Future<Map<String, dynamic>> tryUciGet(String config) => AppLogger.instance.trace('openwrt.tryUciGet', () async {
    try {
      final res = await call('uci', 'get', {'config': config});
      return asMap(res['values']);
    } catch (_) {
      return const {};
    }
  });

  Future<Map<String, dynamic>> uciGetConfig(String config) => AppLogger.instance.trace('openwrt.uciGetConfig', () async {
    final res = await call('uci', 'get', {'config': config});
    return asMap(res['values']);
  });

  Future<String> uciAddSection(
    String config,
    String type,
    Map<String, dynamic> values,
  ) => AppLogger.instance.trace('openwrt.uciAddSection', () async {
    final res = await call('uci', 'add', {
      'config': config,
      'type': type,
      'values': values,
    });
    return asStr(res['section']) ?? '';
  });

  Future<void> uciSetValues(
    String config,
    String section,
    Map<String, dynamic> values,
  ) => AppLogger.instance.trace('openwrt.uciSetValues', () async {
    await call('uci', 'set', {
      'config': config,
      'section': section,
      'values': values,
    });
  });

  Future<void> uciDeleteOptionOrSection(
    String config,
    String section, {
    String? option,
  }) => AppLogger.instance.trace('openwrt.uciDeleteOptionOrSection', () async {
    await call('uci', 'delete', {
      'config': config,
      'section': section,
      'option': ?option,
    });
  });

  Future<void> uciCommit(String config) => AppLogger.instance.trace('openwrt.uciCommit', () async {
    await call('uci', 'commit', {'config': config});
  });

  Future<void> uciSetAndCommit(
    String config,
    String section,
    Map<String, dynamic> values,
  ) => AppLogger.instance.trace('openwrt.uciSetAndCommit', () async {
    await uciSetValues(config, section, values);
    await uciCommit(config);
  });

  /// Lightweight TCP connect latency probe (returns ms, or 0 on timeout/fail).
  Future<int> probeTcpLatency(
    String host,
    int port, {
    String? mockKey,
    Duration timeout = const Duration(milliseconds: 2800),
  }) => AppLogger.instance.trace('openwrt.probeTcpLatency', () async {
    if (isMocked) {
      final hash = (mockKey ?? '$host:$port').hashCode.abs();
      return 28 + (hash % 145);
    }
    final cleanHost = host.trim();
    if (cleanHost.isEmpty || port <= 0) return 0;
    final sw = Stopwatch()..start();
    Socket? sock;
    try {
      sock = await Socket.connect(cleanHost, port, timeout: timeout);
      sw.stop();
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } catch (_) {
      return 0;
    } finally {
      sock?.destroy();
    }
  });

  // ==================== 1. Realtime Stats (luci.getRealtimeStats) ====================

  Future<RealtimeStatsSnapshot> fetchRealtimeStatsSnapshot({
    String ifaceDevice = 'br-lan',
    String wirelessDevice = '',
  }) => AppLogger.instance.trace('openwrt.fetchRealtimeStatsSnapshot', () async {
    List<dynamic> extractResult(Map<String, dynamic> raw) =>
        asList(raw['result']);

    final loadFuture = call('luci', 'getRealtimeStats', {'mode': 'load'})
        .then(extractResult)
        .catchError((_) => <dynamic>[]);
    final conntrackFuture = call('luci', 'getRealtimeStats', {
      'mode': 'conntrack',
    }).then(extractResult).catchError((_) => <dynamic>[]);

    final ifDumpFuture = call('network.interface', 'dump')
        .then((res) => asList(res['interface']))
        .catchError((_) => <dynamic>[]);
    final wifiDevicesFuture = call('luci-rpc', 'getWirelessDevices')
        .catchError((_) => <String, dynamic>{});
    final wifiStatusFuture = call('network.wireless', 'status')
        .catchError((_) => <String, dynamic>{});
    final conntrackMaxFuture = tryReadTextFile(
      '/proc/sys/net/netfilter/nf_conntrack_max',
    );

    final results = await Future.wait<dynamic>([
      loadFuture,
      conntrackFuture,
      ifDumpFuture,
      wifiDevicesFuture,
      wifiStatusFuture,
      conntrackMaxFuture,
    ]);

    final rawLoad = results[0] as List<dynamic>;
    final rawConntrack = results[1] as List<dynamic>;
    final rawIfaces = results[2] as List<dynamic>;
    final rawWifiRpc = asMap(results[3]);
    final rawWifiStatus = asMap(results[4]);
    final maxText = results[5] as String?;

    final availableIfaces = <String>{'br-lan'};
    for (final raw in rawIfaces) {
      final m = asMap(raw);
      final l3 = asStr(m['l3_device']);
      final dev = asStr(m['device']);
      if (l3 != null && l3 != 'lo') availableIfaces.add(l3);
      if (dev != null && dev != 'lo') availableIfaces.add(dev);
    }

    final targetIface = availableIfaces.contains(ifaceDevice)
        ? ifaceDevice
        : availableIfaces.first;

    final availableWifi = <String>[];
    void addWifiIfname(String? name) {
      final clean = (name ?? '').trim();
      if (clean.isEmpty) return;
      if (UbusClient.isMldWirelessDevice(clean)) {
        detectedMldWifi = true;
      }
      if (!availableWifi.contains(clean)) {
        availableWifi.add(clean);
      }
    }

    // Priority 1: `luci-rpc.getWirelessDevices` & `network.wireless.status`
    // (safe on Wi-Fi 7 MLO devices where `ubus iwinfo` may crash rpcd).
    for (final src in [rawWifiRpc, rawWifiStatus]) {
      src.forEach((radio, data) {
        if (UbusClient.isMldWirelessDevice(radio)) {
          detectedMldWifi = true;
        }
        final m = asMap(data);
        for (final iface in asList(m['interfaces'])) {
          final im = asMap(iface);
          addWifiIfname(asStr(im['ifname']));
          final iwinfo = asMap(im['iwinfo']);
          addWifiIfname(asStr(iwinfo['ifname']));
        }
      });
    }

    // Priority 2: Enrich via `iwinfo.devices` only when no Wi-Fi 7 MLO
    // interface was observed (avoids Issue #11 rpcd SIGSEGV).
    if (!detectedMldWifi) {
      try {
        final res = await call('iwinfo', 'devices');
        for (final d in asList(res['devices'])) {
          addWifiIfname(d?.toString());
        }
      } catch (_) {}
    }
    // Fallback: include radio names only if no netdev was discovered.
    if (availableWifi.isEmpty) {
      for (final src in [rawWifiRpc, rawWifiStatus]) {
        for (final radio in src.keys) {
          addWifiIfname(radio);
        }
      }
    }

    final targetWifi = wirelessDevice.isNotEmpty &&
            availableWifi.contains(wirelessDevice)
        ? wirelessDevice
        : (availableWifi.isNotEmpty ? availableWifi.first : '');

    final ifaceStatsFuture = call('luci', 'getRealtimeStats', {
      'mode': 'interface',
      'device': targetIface,
    }).then(extractResult).catchError((_) => <dynamic>[]);
    final wifiStatsFuture = targetWifi.isNotEmpty
        ? call('luci', 'getRealtimeStats', {
            'mode': 'wireless',
            'device': targetWifi,
          }).then(extractResult).catchError((_) => <dynamic>[])
        : Future.value(<dynamic>[]);

    final devStats = await Future.wait<List<dynamic>>([
      ifaceStatsFuture,
      wifiStatsFuture,
    ]);

    final loadPoints = _parseLoadPoints(rawLoad);
    final ifacePoints = _parseInterfaceRatePoints(devStats[0]);
    final wifiPoints = _parseWirelessPoints(devStats[1]);
    final conntrackPoints = _parseConntrackPoints(rawConntrack);
    final limit = int.tryParse((maxText ?? '').trim()) ?? 65536;

    return RealtimeStatsSnapshot(
      loadPoints: loadPoints,
      selectedInterface: targetIface,
      availableInterfaces: availableIfaces.toList(),
      interfacePoints: ifacePoints,
      selectedWirelessDevice: targetWifi,
      availableWirelessDevices: availableWifi,
      wirelessPoints: wifiPoints,
      conntrackPoints: conntrackPoints,
      conntrackLimit: limit,
    );
  });

  static List<RealtimeSeriesPoint> _parseLoadPoints(List<dynamic> raw) {
    final points = <RealtimeSeriesPoint>[];
    for (final entry in raw) {
      final row = asList(entry);
      if (row.length < 4) continue;
      final ts = (row[0] as num?)?.toDouble() ?? 0;
      final l1 = ((row[1] as num?)?.toDouble() ?? 0) / 100.0;
      final l5 = ((row[2] as num?)?.toDouble() ?? 0) / 100.0;
      final l15 = ((row[3] as num?)?.toDouble() ?? 0) / 100.0;
      points.add(RealtimeSeriesPoint(timestamp: ts, values: [l1, l5, l15]));
    }
    return points;
  }

  static List<RealtimeSeriesPoint> _parseInterfaceRatePoints(List<dynamic> raw) {
    final points = <RealtimeSeriesPoint>[];
    double? prevTs;
    double? prevRx;
    double? prevTx;
    double? prevRxPkt;
    double? prevTxPkt;

    for (final entry in raw) {
      final row = asList(entry);
      if (row.length < 5) continue;
      final ts = (row[0] as num?)?.toDouble() ?? 0;
      final rx = (row[1] as num?)?.toDouble() ?? 0;
      final rxPkt = (row[2] as num?)?.toDouble() ?? 0;
      final tx = (row[3] as num?)?.toDouble() ?? 0;
      final txPkt = (row[4] as num?)?.toDouble() ?? 0;
      if (prevTs != null && prevRx != null && prevTx != null) {
        final dt = ts - prevTs;
        if (dt > 0) {
          final rxRate = rx >= prevRx ? (rx - prevRx) / dt : 0.0;
          final txRate = tx >= prevTx ? (tx - prevTx) / dt : 0.0;
          final rxPps = rxPkt >= prevRxPkt! ? (rxPkt - prevRxPkt) / dt : 0.0;
          final txPps = txPkt >= prevTxPkt! ? (txPkt - prevTxPkt) / dt : 0.0;
          points.add(
            RealtimeSeriesPoint(
              timestamp: ts,
              values: [rxRate, txRate, rxPps, txPps],
            ),
          );
        }
      }
      prevTs = ts;
      prevRx = rx;
      prevTx = tx;
      prevRxPkt = rxPkt;
      prevTxPkt = txPkt;
    }
    return points;
  }

  static List<RealtimeSeriesPoint> _parseWirelessPoints(List<dynamic> raw) {
    final points = <RealtimeSeriesPoint>[];
    for (final entry in raw) {
      final row = asList(entry);
      if (row.length < 4) continue;
      final ts = (row[0] as num?)?.toDouble() ?? 0;
      final rawRate = (row[1] as num?)?.toDouble() ?? 0;
      final rateMbps = rawRate > 15000 ? rawRate / 1000.0 : rawRate;
      final rawRssi = (row[2] as num?)?.toDouble() ?? 0;
      final rawNoise = (row[3] as num?)?.toDouble() ?? 0;
      final rssi = rawRssi > 0 ? rawRssi - 110.0 : rawRssi;
      final noise = rawNoise > 0 ? rawNoise - 110.0 : rawNoise;
      points.add(
        RealtimeSeriesPoint(timestamp: ts, values: [rateMbps, rssi, noise]),
      );
    }
    return points;
  }

  static List<RealtimeSeriesPoint> _parseConntrackPoints(List<dynamic> raw) {
    final points = <RealtimeSeriesPoint>[];
    for (final entry in raw) {
      final row = asList(entry);
      if (row.length < 4) continue;
      final ts = (row[0] as num?)?.toDouble() ?? 0;
      final udp = (row[1] as num?)?.toDouble() ?? 0;
      final tcp = (row[2] as num?)?.toDouble() ?? 0;
      final other = (row[3] as num?)?.toDouble() ?? 0;
      points.add(
        RealtimeSeriesPoint(
          timestamp: ts,
          values: [udp, tcp, other, udp + tcp + other],
        ),
      );
    }
    return points;
  }

  // ==================== 2. Package Manager (apk / opkg) ====================

  Future<List<PackageMountPoint>> fetchMountPoints() => AppLogger.instance.trace('openwrt.fetchMountPoints', () async {
    try {
      final res = await call('luci', 'getMountPoints');
      final list = <PackageMountPoint>[];
      for (final raw in asList(res['result'])) {
        final m = asMap(raw);
        final mount = asStr(m['mount']) ?? '/';
        final device = asStr(m['device']) ?? '';
        final size = asInt(m['size']) ?? 0;
        final free = asInt(m['free']) ?? 0;
        if (size > 0) {
          list.add(
            PackageMountPoint(
              mount: mount,
              device: device,
              sizeBytes: size,
              freeBytes: free,
            ),
          );
        }
      }
      // Prioritize writable root `/overlay` and `/` first (matching LuCI package-manager.js).
      int mountRank(String m) {
        if (m == '/overlay') return 0;
        if (m == '/') return 1;
        if (m == '/tmp') return 2;
        if (m == '/rom') return 4;
        return 3;
      }
      list.sort((a, b) => mountRank(a.mount).compareTo(mountRank(b.mount)));
      return list;
    } catch (_) {
      return const [];
    }
  });

  Future<PackageBackend> detectPackageBackend() => AppLogger.instance.trace('openwrt.detectPackageBackend', () async {
    // 1. Official LuCI feature flag (`L.hasSystemFeature('apk')`).
    try {
      final features = await call('luci', 'getFeatures');
      if (asBool(features['apk'] ?? asMap(features['result'])['apk'])) return PackageBackend.apk;
    } catch (_) {}
    // 2. Official `/usr/libexec/package-manager-call` check: `[ -f /usr/bin/apk ]`.
    try {
      final stat = await call('file', 'stat', {'path': '/usr/bin/apk'});
      if (stat.isNotEmpty) return PackageBackend.apk;
    } catch (_) {}
    try {
      final stat = await call('file', 'stat', {'path': '/lib/apk/db/installed'});
      if (stat.isNotEmpty) return PackageBackend.apk;
    } catch (_) {}
    // 3. Config file checks for APK repositories.
    for (final path in const [
      '/etc/apk/repositories.d/distfeeds.list',
      '/etc/apk/repositories',
    ]) {
      final txt = await tryReadTextFile(path);
      if (txt != null) return PackageBackend.apk;
    }
    try {
      final stat = await call('file', 'stat', {'path': '/bin/opkg'});
      if (stat.isNotEmpty) return PackageBackend.opkg;
    } catch (_) {}
    final opkgConf = await tryReadTextFile('/etc/opkg.conf');
    if (opkgConf != null) return PackageBackend.opkg;
    try {
      final check = await execCommand('/usr/bin/which', ['apk']);
      if (check.ok && check.stdout.trim().isNotEmpty) {
        return PackageBackend.apk;
      }
    } catch (_) {}
    try {
      final check = await execCommand('/usr/bin/which', ['opkg']);
      if (check.ok && check.stdout.trim().isNotEmpty) {
        return PackageBackend.opkg;
      }
    } catch (_) {}
    return PackageBackend.unknown;
  });

  Future<({PackageBackend backend, List<RouterPackage> packages})> fetchRouterPackages({bool includeAvailable = true}) => AppLogger.instance.trace('openwrt.fetchRouterPackages', () async {
    var backend = await detectPackageBackend();
    var installedRaw = '';
    var availableRaw = '';

    // Primary transport: `/cgi-bin/cgi-exec` (identical to LuCI `fs.exec_direct`),
    // avoiding ubus's 64KB RPC payload limit that truncates package lists.
    final cgiInst = await execDirectCgi(
      '/usr/libexec/package-manager-call',
      const ['list-installed'],
    );
    if (cgiInst != null && cgiInst.trim().isNotEmpty) {
      installedRaw = cgiInst;
      if (cgiInst.trimLeft().startsWith('[')) {
        backend = PackageBackend.apk;
      }
    } else {
      final instCall = await execCommand(
        '/usr/libexec/package-manager-call',
        ['list-installed'],
      ).catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
      if (instCall.stdout.trim().isNotEmpty) {
        installedRaw = instCall.stdout;
        if (installedRaw.trimLeft().startsWith('[')) {
          backend = PackageBackend.apk;
        }
      } else if (backend == PackageBackend.apk) {
        final directApk = await execDirectCgi(
          '/usr/bin/apk',
          const ['query', '--fields', 'all', '--format', 'json', '--installed', '--from', 'system', '*'],
        );
        if (directApk != null && directApk.trim().isNotEmpty) {
          installedRaw = directApk;
        } else {
          final alt = await execCommand('/usr/bin/apk', ['info', '-v'])
              .catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
          installedRaw = alt.stdout;
          if (installedRaw.trim().isEmpty) {
            installedRaw = await tryReadTextFile('/lib/apk/db/installed') ?? '';
          }
        }
      } else {
        final alt = await execCommand('/bin/opkg', ['list-installed'])
            .catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
        installedRaw = alt.stdout;
        if (installedRaw.trim().isEmpty) {
          installedRaw = await tryReadTextFile('/usr/lib/opkg/status') ?? '';
        }
      }
    }

    if (includeAvailable) {
      final cgiAvail = await execDirectCgi(
        '/usr/libexec/package-manager-call',
        const ['list-available'],
      );
      if (cgiAvail != null && cgiAvail.trim().isNotEmpty) {
        availableRaw = cgiAvail;
      } else {
        final availCall = await execCommand(
          '/usr/libexec/package-manager-call',
          ['list-available'],
        ).catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
        if (availCall.stdout.trim().isNotEmpty) {
          availableRaw = availCall.stdout;
        } else if (backend == PackageBackend.opkg) {
          final alt = await execCommand('/bin/opkg', ['list'])
              .catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
          availableRaw = alt.stdout;
        }
      }
    }

    final installedMap = _parsePackageMap(installedRaw, installed: true, backend: backend);
    final availableMap = _parsePackageMap(availableRaw, installed: false, backend: backend);

    final merged = <String, RouterPackage>{};
    for (final entry in installedMap.entries) {
      final avail = availableMap[entry.key];
      final upgradable = avail != null &&
          avail.version.isNotEmpty &&
          (comparePackageVersions(backend, avail.version, entry.value.version) ?? 0) > 0;
      merged[entry.key] = entry.value.copyWith(
        availableVersion: avail?.version,
        upgradable: upgradable,
        description: entry.value.description.isNotEmpty
            ? entry.value.description
            : (avail?.description ?? ''),
        sizeBytes: entry.value.sizeBytes > 0
            ? entry.value.sizeBytes
            : (avail?.sizeBytes ?? 0),
      );
    }
    for (final entry in availableMap.entries) {
      merged.putIfAbsent(entry.key, () => entry.value);
    }

    final list = merged.values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return (backend: backend, packages: list);
  });

  static Map<String, RouterPackage> _parsePackageMap(
    String raw, {
    required bool installed,
    required PackageBackend backend,
  }) {
    final out = <String, RouterPackage>{};
    void add(RouterPackage candidate) {
      final current = out[candidate.name];
      if (current == null || current.version.isEmpty ||
          (comparePackageVersions(backend, candidate.version, current.version) ?? 0) > 0) {
        out[candidate.name] = candidate;
      }
    }
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return out;

    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        final Map<String, dynamic> map = decoded is Map
            ? asMap(decoded['packages'] ?? decoded)
            : const {};
        if (map.isNotEmpty) {
          map.forEach((key, val) {
            if (val is Map) {
              final m = asMap(val);
              add(RouterPackage(
                name: key,
                version: asStr(m['version']) ?? '',
                sizeBytes: asInt(m['size']) ?? 0,
                description: asStr(m['description']) ?? '',
                installed: installed,
              ));
            } else if (val is List && val.isNotEmpty) {
              final ver = val.first.toString();
              final desc = val.length > 1 ? val.last.toString() : '';
              add(RouterPackage(
                name: key,
                version: ver,
                description: desc,
                installed: installed,
              ));
            } else {
              add(RouterPackage(
                name: key,
                version: val?.toString() ?? '',
                installed: installed,
              ));
            }
          });
          return out;
        }
        if (decoded is List) {
          for (final item in decoded) {
            final m = asMap(item);
            final name = asStr(m['name']);
            if (name == null) continue;
            add(RouterPackage(
              name: name,
              version: asStr(m['version']) ?? '',
              sizeBytes: asInt(
                    m['installed-size'] ?? m['file-size'] ?? m['size'],
                  ) ??
                  0,
              description: asStr(m['description']) ?? '',
              installed: installed,
            ));
          }
          return out;
        }
      } catch (_) {}
    }

    // OPKG's RFC-822 stanzas and APK's one-letter database records have the
    // same lifecycle but different field names. Keep the parsing rules
    // manager-specific; commit/clear every record through one path.
    final opkgStanzas =
        trimmed.contains('Package:') && trimmed.contains('Version:');
    final apkStanzas = trimmed.contains('\nP:') || trimmed.startsWith('P:');
    if (opkgStanzas || apkStanzas) {
      final fields = opkgStanzas
          ? const {
              'package': 'name',
              'version': 'version',
              'description': 'description',
              'installed-size': 'size',
              'size': 'size',
            }
          : const {
              'P': 'name',
              'V': 'version',
              'T': 'description',
              'I': 'size',
              'S': 'size',
            };
      String? curName;
      var curVer = '';
      var curDesc = '';
      var curSize = 0;
      void commit() {
        if (curName != null && curName!.isNotEmpty) {
          add(RouterPackage(
            name: curName!,
            version: curVer,
            sizeBytes: curSize,
            description: curDesc,
            installed: installed,
          ));
        }
        curName = null;
        curVer = '';
        curDesc = '';
        curSize = 0;
      }
      for (final line in const LineSplitter().convert(trimmed)) {
        if (line.trim().isEmpty) {
          commit();
          continue;
        }
        final colon = line.indexOf(':');
        if (opkgStanzas) {
          if (line.startsWith(' ') || line.startsWith('\t') || colon <= 0) {
            continue;
          }
        } else if (line.length < 2 || colon != 1) {
          continue;
        }
        final rawKey = line.substring(0, colon);
        final key = opkgStanzas ? rawKey.trim().toLowerCase() : rawKey;
        final value = line.substring(colon + 1).trim();
        switch (fields[key]) {
          case 'name':
            commit();
            curName = value;
          case 'version':
            curVer = value;
          case 'description':
            curDesc = value;
          case 'size':
            final parsed = int.tryParse(value);
            if (parsed != null && parsed > 0) curSize = parsed;
        }
      }
      commit();
      if (out.isNotEmpty) return out;
    }

    for (final line in const LineSplitter().convert(trimmed)) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      // Format 1: name - version [- description]
      final dashParts = t.split(' - ');
      if (dashParts.length >= 2) {
        final name = dashParts[0].trim();
        final ver = dashParts[1].trim();
        final desc = dashParts.length >= 3
            ? dashParts.sublist(2).join(' - ').trim()
            : '';
        if (name.isNotEmpty) {
          add(RouterPackage(
            name: name,
            version: ver,
            description: desc,
            installed: installed,
          ));
          continue;
        }
      }
      // Format 2: APK `name-version` e.g. `base-files-1654~abc`
      final apkMatch = RegExp(r'^([a-zA-Z0-9._+-]+?)-(\d[^ ]*)(?:\s+(.*))?$')
          .firstMatch(t);
      if (apkMatch != null) {
        final name = apkMatch.group(1) ?? t;
        final ver = apkMatch.group(2) ?? '';
        final desc = apkMatch.group(3) ?? '';
        add(RouterPackage(
          name: name,
          version: ver,
          description: desc.trim(),
          installed: installed,
        ));
      }
    }
    return out;
  }

  Future<CommandExecResult> runPackageAction(
    String action, [
    String? packageName,
    bool allowUntrusted = false,
  ]) => AppLogger.instance.trace('openwrt.runPackageAction', () async {
    final params = <String>[
      action,
      if (packageName != null && packageName.isNotEmpty) packageName,
    ];

    // Primary: ubus `file.exec` (with automatic SSH fallback on ACL denial),
    // which yields a definitive process exit code and avoids duplicate runs.
    bool missingWrapper = false;
    bool aclBlocked = false;
    try {
      final res = await execCommand('/usr/libexec/package-manager-call', params);
      if (res.code == 127) {
        missingWrapper = true;
      } else {
        final trimmed = res.stdout.trim();
        if (trimmed.startsWith('{')) {
          try {
            final m = asMap(jsonDecode(trimmed));
            final code = asInt(m['code']) ?? res.code;
            return (
              ok: code == 0,
              code: code,
              stdout: asStr(m['stdout']) ?? '',
              stderr: asStr(m['stderr']) ?? res.stderr,
            );
          } catch (_) {}
        }
        return res;
      }
    } on UbusException catch (e) {
      if (e.code == 5) {
        missingWrapper = true;
      } else if (e.accessDenied || e.code == 6 || e.code == -32002) {
        aclBlocked = true;
      } else {
        // Timeout or transport uncertainty: do NOT re-execute mutating actions.
        rethrow;
      }
    }

    // Fallback 1: If rpcd ACL blocked `file.exec` (and SSH wasn't configured),
    // try `/cgi-bin/cgi-exec` once. Only mark ok when JSON explicitly reports
    // code == 0 (never guess ok=true on arbitrary unparseable output).
    if (aclBlocked) {
      final cgiRaw = await execDirectCgi(
        '/usr/libexec/package-manager-call',
        params,
        const Duration(seconds: 90),
      );
      if (cgiRaw != null) {
        final trimmed = cgiRaw.trim();
        if (trimmed.startsWith('{')) {
          try {
            final m = asMap(jsonDecode(trimmed));
            final code = asInt(m['code']) ?? -1;
            return (
              ok: code == 0,
              code: code,
              stdout: asStr(m['stdout']) ?? '',
              stderr: asStr(m['stderr']) ?? '',
            );
          } catch (_) {}
        }
        return (
          ok: false,
          code: -1,
          stdout: trimmed,
          stderr: trimmed.isEmpty
              ? '无法确认软件包操作结果（CGI 未返回退出码）'
              : '无法解析包管理器返回结果',
        );
      }
      throw const UbusException(
        '路由器 rpcd 未授权执行软件包操作，请配置路由器 SSH 密码或私钥后重试',
        accessDenied: true,
      );
    }

    // Fallback 2: `/usr/libexec/package-manager-call` absent on older firmware.
    if (missingWrapper) {
      final backend = await detectPackageBackend();
      if (backend == PackageBackend.unknown) {
        throw const UbusException('未能识别路由器软件包管理器类型（APK / OPKG），请刷新后重试');
      }
      if (backend == PackageBackend.apk) {
        final apkAction = switch (action) {
          'update' => ['update'],
          'install' => [
            'add',
            if (allowUntrusted) '--allow-untrusted',
            ?packageName,
          ],
          'upgrade' => ['upgrade', ?packageName],
          'remove' => ['del', ?packageName],
          _ => [action, ?packageName],
        };
        return execCommand('/usr/bin/apk', apkAction);
      }
      return execCommand('/bin/opkg', [action, ?packageName]);
    }
    return (ok: false, code: -1, stdout: '', stderr: '软件包操作未执行');
  });

  static const _apkCustomMarker = '# --- MyWRT Custom Feeds ---';

  Future<PackageFeedsData> fetchPackageFeeds() => AppLogger.instance.trace('openwrt.fetchPackageFeeds', () async {
    final backend = await detectPackageBackend();
    final mounts = await fetchMountPoints();
    if (backend == PackageBackend.apk) {
      final repos = await tryReadTextFile('/etc/apk/repositories');
      final dist = await tryReadTextFile('/etc/apk/repositories.d/distfeeds.list');
      final custom = await tryReadTextFile(
        '/etc/apk/repositories.d/customfeeds.list',
      );
      if (dist != null || custom != null) {
        return PackageFeedsData(
          backend: backend,
          distFeeds: dist ?? repos ?? '',
          customFeeds: custom ?? '',
          mounts: mounts,
        );
      }
      final combined = repos ?? '';
      final markerIdx = combined.indexOf(_apkCustomMarker);
      if (markerIdx >= 0) {
        final d = combined.substring(0, markerIdx).trimRight();
        final c = combined
            .substring(markerIdx + _apkCustomMarker.length)
            .trimLeft();
        return PackageFeedsData(
          backend: backend,
          distFeeds: d,
          customFeeds: c,
          mounts: mounts,
        );
      }
      return PackageFeedsData(
        backend: backend,
        distFeeds: combined,
        customFeeds: '',
        mounts: mounts,
      );
    }
    if (backend == PackageBackend.unknown) {
      return PackageFeedsData(
        backend: PackageBackend.unknown,
        distFeeds: '',
        customFeeds: '',
        mounts: mounts,
      );
    }
    final dist = await tryReadTextFile('/etc/opkg/distfeeds.conf');
    final custom = await tryReadTextFile('/etc/opkg/customfeeds.conf');
    return PackageFeedsData(
      backend: backend,
      distFeeds: dist ?? '',
      customFeeds: custom ?? '',
      mounts: mounts,
    );
  });

  Future<void> savePackageFeeds(
    PackageBackend backend, {
    required String distFeeds,
    required String customFeeds,
  }) => AppLogger.instance.trace('openwrt.savePackageFeeds', () async {
    if (backend == PackageBackend.unknown) {
      throw const UbusException('未能识别路由器软件包管理器类型（APK / OPKG），已中止保存以防写入错误路径');
    }
    if (backend == PackageBackend.apk) {
      final hasDist = await tryReadTextFile('/etc/apk/repositories.d/distfeeds.list');
      if (hasDist != null) {
        await writeTextFile('/etc/apk/repositories.d/distfeeds.list', distFeeds);
        await writeTextFile('/etc/apk/repositories.d/customfeeds.list', customFeeds);
      } else {
        final distClean = distFeeds.trimRight();
        final customClean = customFeeds.trim();
        final merged = customClean.isEmpty
            ? '$distClean\n'
            : '$distClean\n\n$_apkCustomMarker\n$customClean\n';
        await writeTextFile('/etc/apk/repositories', merged);
      }
      return;
    }
    await writeTextFile('/etc/opkg/distfeeds.conf', distFeeds);
    await writeTextFile('/etc/opkg/customfeeds.conf', customFeeds);
  });

  Future<CommandExecResult> installUploadedPackage({
    required String remotePath,
    bool allowUntrusted = false,
  }) => AppLogger.instance.trace('openwrt.installUploadedPackage', () async {
    try {
      final res = await runPackageAction(
        'install',
        remotePath,
        allowUntrusted,
      );
      return res;
    } finally {
      try {
        await call('file', 'remove', {'path': remotePath});
      } catch (_) {}
    }
  });

  // ==================== 3. Firewall (uci firewall) ====================

  Future<FirewallState> fetchFirewallState() => AppLogger.instance.trace('openwrt.fetchFirewallState', () async {
    final values = await uciGetConfig('firewall');
    final netValues = await tryUciGet('network');
    final availableNets = <String>[];
    netValues.forEach((sec, raw) {
      final m = asMap(raw);
      if (m['.type'] == 'interface' && sec != 'loopback') {
        availableNets.add(sec);
      }
    });

    FirewallDefaults defaults = const FirewallDefaults();
    final zones = <FirewallZone>[];
    final forwardings = <FirewallForwarding>[];
    final redirects = <FirewallRedirect>[];
    final rules = <FirewallRule>[];
    final nats = <FirewallNatRule>[];

    values.forEach((section, raw) {
      final m = asMap(raw);
      final type = asStr(m['.type']);
      switch (type) {
        case 'defaults':
          defaults = FirewallDefaults(
            section: section,
            synFlood: _uciBool(m['syn_flood'], fallback: true),
            dropInvalid: _uciBool(m['drop_invalid']),
            input: asStr(m['input']) ?? 'ACCEPT',
            output: asStr(m['output']) ?? 'ACCEPT',
            forward: asStr(m['forward']) ?? 'REJECT',
            flowOffloading: _uciBool(m['flow_offloading']),
            flowOffloadingHw: _uciBool(m['flow_offloading_hw']),
          );
        case 'zone':
          zones.add(
            FirewallZone(
              section: section,
              name: asStr(m['name']) ?? section,
              input: asStr(m['input']) ?? 'ACCEPT',
              output: asStr(m['output']) ?? 'ACCEPT',
              forward: asStr(m['forward']) ?? 'REJECT',
              masq: _uciBool(m['masq']),
              mtuFix: _uciBool(m['mtu_fix']),
              networks: _uciStringList(m['network']),
            ),
          );
        case 'forwarding':
          forwardings.add(
            FirewallForwarding(
              section: section,
              src: asStr(m['src']) ?? '',
              dest: asStr(m['dest']) ?? '',
              enabled: _uciBool(m['enabled'], fallback: true),
            ),
          );
        case 'redirect':
          redirects.add(
            FirewallRedirect(
              section: section,
              name: asStr(m['name']) ?? section,
              target: asStr(m['target']) ?? 'DNAT',
              src: asStr(m['src']) ?? 'wan',
              dest: asStr(m['dest']) ?? 'lan',
              proto: _uciJoin(m['proto'], fallback: 'tcp udp'),
              srcDport: asStr(m['src_dport']) ?? '',
              destIp: asStr(m['dest_ip']) ?? '',
              destPort: asStr(m['dest_port']) ?? '',
              enabled: _uciBool(m['enabled'], fallback: true),
              reflection: _uciBool(m['reflection'], fallback: true),
            ),
          );
        case 'rule':
          rules.add(
            FirewallRule(
              section: section,
              name: asStr(m['name']) ?? section,
              src: asStr(m['src']) ?? '',
              dest: asStr(m['dest']) ?? '',
              proto: _uciJoin(m['proto'], fallback: 'tcp udp'),
              srcPort: asStr(m['src_port']) ?? '',
              destPort: asStr(m['dest_port']) ?? '',
              target: asStr(m['target']) ?? 'ACCEPT',
              family: asStr(m['family']) ?? '',
              enabled: _uciBool(m['enabled'], fallback: true),
            ),
          );
        case 'nat':
          nats.add(
            FirewallNatRule(
              section: section,
              name: asStr(m['name']) ?? section,
              src: asStr(m['src']) ?? 'wan',
              proto: _uciJoin(m['proto'], fallback: 'all'),
              srcIp: asStr(m['src_ip']) ?? '',
              destIp: asStr(m['dest_ip']) ?? '',
              target: asStr(m['target']) ?? 'MASQUERADE',
              snatIp: asStr(m['snat_ip']) ?? '',
              snatPort: asStr(m['snat_port']) ?? '',
              enabled: _uciBool(m['enabled'], fallback: true),
            ),
          );
      }
    });

    return FirewallState(
      defaults: defaults,
      zones: zones,
      forwardings: forwardings,
      redirects: redirects,
      rules: rules,
      nats: nats,
      availableNetworks: availableNets,
    );
  });

  Future<void> _commitAndReloadFirewall() => AppLogger.instance.trace('openwrt.commitAndReloadFirewall', () async {
    await uciCommit('firewall');
    await controlService('firewall', 'reload');
  });

  Future<void> saveFirewallDefaults(FirewallDefaults d) => AppLogger.instance.trace('openwrt.saveFirewallDefaults', () async {
    final sec = d.section.isNotEmpty ? d.section : '@defaults[0]';
    await uciSetValues('firewall', sec, {
      'syn_flood': d.synFlood ? '1' : '0',
      'drop_invalid': d.dropInvalid ? '1' : '0',
      'input': d.input,
      'output': d.output,
      'forward': d.forward,
      'flow_offloading': d.flowOffloading ? '1' : '0',
      'flow_offloading_hw': d.flowOffloadingHw ? '1' : '0',
    });
    await _commitAndReloadFirewall();
  });

  Future<void> saveFirewallZone(FirewallZone z) => AppLogger.instance.trace('openwrt.saveFirewallZone', () async {
    await uciSetValues('firewall', z.section, {
      'name': z.name,
      'input': z.input,
      'output': z.output,
      'forward': z.forward,
      'masq': z.masq ? '1' : '0',
      'mtu_fix': z.mtuFix ? '1' : '0',
      if (z.networks.isNotEmpty) 'network': z.networks,
    });
    await _commitAndReloadFirewall();
  });

  Future<void> _saveFirewallSection(
    String type, String section, Map<String, dynamic> values,
  ) async {
    if (section.isEmpty) {
      await uciAddSection('firewall', type, values);
    } else {
      await uciSetValues('firewall', section, values);
    }
    await _commitAndReloadFirewall();
  }

  Future<void> saveFirewallRedirect(FirewallRedirect r) => AppLogger.instance.trace('openwrt.saveFirewallRedirect', () async {
    final vals = <String, dynamic>{
      'name': r.name.trim(),
      'target': r.target,
      'src': r.src,
      'dest': r.dest,
      'proto': r.proto,
      'src_dport': r.srcDport.trim(),
      'dest_ip': r.destIp.trim(),
      'enabled': r.enabled ? '1' : '0',
      'reflection': r.reflection ? '1' : '0',
    };
    if (r.destPort.trim().isNotEmpty) {
      vals['dest_port'] = r.destPort.trim();
    }
    await _saveFirewallSection('redirect', r.section, vals);
  });

  Future<void> saveFirewallRule(FirewallRule r) => AppLogger.instance.trace('openwrt.saveFirewallRule', () async {
    final vals = <String, dynamic>{
      'name': r.name.trim(),
      'proto': r.proto,
      'target': r.target,
      'enabled': r.enabled ? '1' : '0',
      if (r.src.trim().isNotEmpty) 'src': r.src.trim(),
      if (r.dest.trim().isNotEmpty) 'dest': r.dest.trim(),
      if (r.srcPort.trim().isNotEmpty) 'src_port': r.srcPort.trim(),
      if (r.destPort.trim().isNotEmpty) 'dest_port': r.destPort.trim(),
      if (r.family.trim().isNotEmpty) 'family': r.family.trim(),
    };
    await _saveFirewallSection('rule', r.section, vals);
  });

  Future<void> saveFirewallNatRule(FirewallNatRule n) => AppLogger.instance.trace('openwrt.saveFirewallNatRule', () async {
    final vals = <String, dynamic>{
      'name': n.name.trim(),
      'src': n.src,
      'proto': n.proto,
      'target': n.target,
      'enabled': n.enabled ? '1' : '0',
      if (n.srcIp.trim().isNotEmpty) 'src_ip': n.srcIp.trim(),
      if (n.destIp.trim().isNotEmpty) 'dest_ip': n.destIp.trim(),
      if (n.snatIp.trim().isNotEmpty) 'snat_ip': n.snatIp.trim(),
      if (n.snatPort.trim().isNotEmpty) 'snat_port': n.snatPort.trim(),
    };
    await _saveFirewallSection('nat', n.section, vals);
  });

  Future<void> addFirewallForwarding(String src, String dest) => AppLogger.instance.trace('openwrt.addFirewallForwarding', () async {
    await uciAddSection('firewall', 'forwarding', {'src': src, 'dest': dest});
    await _commitAndReloadFirewall();
  });

  Future<void> deleteFirewallSection(String section) => AppLogger.instance.trace('openwrt.deleteFirewallSection', () async {
    await uciDeleteOptionOrSection('firewall', section);
    await _commitAndReloadFirewall();
  });

  // ==================== 4. Scheduled Reboot & Cron ====================

  static AutorebootSchema detectAutorebootSchema(
    Map<String, dynamic> uciAuto,
    String? initScript,
  ) {
    for (final raw in uciAuto.values) {
      final t = asStr(asMap(raw)['.type'])?.trim();
      if (t == 'schedule') return AutorebootSchema.schedule;
      if (t == 'login') return AutorebootSchema.login;
    }
    final script = initScript ?? '';
    if (script.contains('setup_cron') ||
        RegExp(r'config_foreach\s+\S+\s+schedule\b').hasMatch(script)) {
      return AutorebootSchema.schedule;
    }
    if (RegExp(r'config_foreach\s+\S+\s+login\b').hasMatch(script) ||
        script.contains('run_reboot')) {
      return AutorebootSchema.login;
    }
    return AutorebootSchema.schedule;
  }

  Future<ScheduledRebootState> fetchScheduledReboot() => AppLogger.instance.trace('openwrt.fetchScheduledReboot', () async {
    final uciFuture = tryUciGet('autoreboot');
    final initFuture = tryReadTextFile('/etc/init.d/autoreboot');
    final cronFuture = tryReadTextFile('/etc/crontabs/root');
    final rcFuture = call('rc', 'list', {'name': 'cron'})
        .then<Map<String, dynamic>>((v) => v)
        .catchError((_) => const <String, dynamic>{});

    final uciAuto = await uciFuture;
    final initScript = await initFuture;
    final cronText = await cronFuture ?? '';
    final rc = await rcFuture;

    final schema = detectAutorebootSchema(uciAuto, initScript);
    final entries = <({int index, AutorebootRule rule})>[];
    var hasAutoreboot = uciAuto.isNotEmpty || initScript != null;
    var order = 0;

    uciAuto.forEach((sec, raw) {
      final m = asMap(raw);
      final type = asStr(m['.type'])?.trim() ?? '';
      if (type == 'schedule' ||
          type == 'login' ||
          m.containsKey('hour') ||
          m.containsKey('week')) {
        hasAutoreboot = true;
        final secSchema = switch (type) {
          'login' => AutorebootSchema.login,
          'schedule' => AutorebootSchema.schedule,
          _ => schema,
        };
        final enabledRaw = secSchema == AutorebootSchema.schedule
            ? (m['enabled'] ?? m['enable'])
            : (m['enable'] ?? m['enabled']);
        entries.add((
          index: asInt(m['.index']) ?? order,
          rule: AutorebootRule(
            section: sec,
            sectionType: type.isEmpty ? secSchema.sectionType : type,
            enabled: _uciBool(enabledRaw, fallback: false),
            week: AutorebootRule.normalizeWeek(m['week'], schema: secSchema),
            hour: (asInt(m['hour']) ?? 4).clamp(0, 23),
            minute: (asInt(m['minute']) ?? 0).clamp(0, 59),
            month: (asStr(m['month']) ?? '*').trim().isEmpty
                ? '*'
                : (asStr(m['month']) ?? '*').trim(),
            day: (asStr(m['day']) ?? '*').trim().isEmpty
                ? '*'
                : (asStr(m['day']) ?? '*').trim(),
          ),
        ));
      }
      order++;
    });

    entries.sort((a, b) => a.index.compareTo(b.index));
    final rules = [for (final e in entries) e.rule];
    final cronRunning = asBool(asMap(rc['cron'])['running']);

    return ScheduledRebootState(
      hasAutoreboot: hasAutoreboot,
      schema: schema,
      rules: rules,
      crontabText: cronText,
      cronRunning: cronRunning,
    );
  });

  Future<void> _applyAutorebootService() => AppLogger.instance.trace('openwrt.applyAutorebootService', () async {
    // Prefer synchronous init script execution so `/etc/crontabs/root` is
    // updated before the caller immediately reloads the page.
    var applied = false;
    try {
      final res = await execCommand('/etc/init.d/autoreboot', const ['restart']);
      applied = res.ok;
    } catch (_) {}

    if (!applied) {
      try {
        await controlService('autoreboot', 'restart');
        applied = true;
        // `rc.init` spawns the init script asynchronously on procd.
        if (!isMocked) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      } catch (_) {}
    }

    // Ensure crond picks up any newly generated `/etc/crontabs/root` even when
    // cron wasn't previously running.
    if (!applied) {
      try {
        await controlService('cron', 'restart');
      } catch (_) {}
    }
  });

  Future<void> saveAutorebootRule(
    AutorebootRule rule, {
    AutorebootSchema schema = AutorebootSchema.schedule,
  }) => AppLogger.instance.trace('openwrt.saveAutorebootRule', () async {
    final effSchema = rule.section.isEmpty
        ? schema
        : switch (rule.sectionType) {
            'login' => AutorebootSchema.login,
            'schedule' => AutorebootSchema.schedule,
            _ => schema,
          };

    final vals = effSchema == AutorebootSchema.schedule
        ? <String, dynamic>{
            'enabled': rule.enabled ? '1' : '0',
            'week': rule.uciWeekValue(AutorebootSchema.schedule),
            'hour': rule.hour.clamp(0, 23).toString(),
            'minute': rule.minute.clamp(0, 59).toString(),
            'month': rule.month.trim().isEmpty ? '*' : rule.month.trim(),
            'day': rule.day.trim().isEmpty ? '*' : rule.day.trim(),
          }
        : <String, dynamic>{
            'enable': rule.enabled ? '1' : '0',
            'week': rule.uciWeekValue(AutorebootSchema.login),
            'hour': rule.hour.clamp(0, 23).toString(),
            'minute': rule.minute.clamp(0, 59).toString(),
          };

    if (rule.section.isEmpty) {
      await uciAddSection('autoreboot', effSchema.sectionType, vals);
    } else {
      await uciSetValues('autoreboot', rule.section, vals);
      if (effSchema == AutorebootSchema.schedule) {
        try {
          await uciDeleteOptionOrSection(
            'autoreboot',
            rule.section,
            option: 'enable',
          );
        } on UbusException catch (e) {
          if (e.code != 4 && e.code != 5) rethrow;
        }
      }
    }
    await uciCommit('autoreboot');
    await _applyAutorebootService();
  });

  Future<void> deleteAutorebootRule(String section) => AppLogger.instance.trace('openwrt.deleteAutorebootRule', () async {
    await uciDeleteOptionOrSection('autoreboot', section);
    await uciCommit('autoreboot');
    await _applyAutorebootService();
  });

  Future<void> saveCrontab(String content) => AppLogger.instance.trace('openwrt.saveCrontab', () async {
    final clean = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final normalized = clean.trim().isEmpty
        ? ''
        : (clean.endsWith('\n') ? clean : '$clean\n');
    await writeTextFile('/etc/crontabs/root', normalized, mode: 384);
    Object? lastErr;
    try {
      await controlService('cron', 'restart');
      lastErr = null;
    } catch (e) {
      lastErr = e;
      try {
        final res = await execCommand('/etc/init.d/cron', const ['restart']);
        if (res.ok) {
          lastErr = null;
        } else {
          lastErr = UbusException(
            res.stderr.trim().isNotEmpty
                ? res.stderr.trim()
                : '重启 Cron 服务失败 (code ${res.code})',
          );
        }
      } catch (e2) {
        lastErr = e2;
      }
    }
    if (lastErr != null) {
      throw lastErr;
    }
    if (!isMocked) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  });

  // ==================== 5. System Settings ====================

  Future<SystemSettingsData> fetchSystemSettings() => AppLogger.instance.trace('openwrt.fetchSystemSettings', () async {
    final sysUci = await uciGetConfig('system');
    var sysSec = '';
    var hostname = '';
    var description = '';
    var notes = '';
    var timezone = 'CST-8';
    var zonename = 'Asia/Shanghai';
    var conLog = 7;
    var cronLog = 5;
    var logSize = 64;
    var logRemote = false;
    var logIp = '';
    var logPort = 514;
    var hasZram = false;
    var zramSize = 0;
    var zramAlgo = 'lz4';
    var ntpEnabled = true;
    var ntpServe = false;
    var ntpServers = <String>[];

    sysUci.forEach((sec, raw) {
      final m = asMap(raw);
      final type = asStr(m['.type']);
      if (type == 'system') {
        sysSec = sec;
        hostname = asStr(m['hostname']) ?? '';
        description = asStr(m['description']) ?? '';
        notes = asStr(m['notes']) ?? '';
        timezone = asStr(m['timezone']) ?? 'UTC';
        zonename = asStr(m['zonename']) ?? 'UTC';
        conLog = asInt(m['conloglevel']) ?? 7;
        cronLog = asInt(m['cronloglevel']) ?? 5;
        logSize = asInt(m['log_size']) ?? 64;
        logRemote = _uciBool(m['log_remote']);
        logIp = asStr(m['log_ip']) ?? '';
        logPort = asInt(m['log_port']) ?? 514;
        if (m.containsKey('zram_size_mb') || m.containsKey('zram_comp_algo')) {
          hasZram = true;
          zramSize = asInt(m['zram_size_mb']) ?? 0;
          zramAlgo = asStr(m['zram_comp_algo']) ?? 'lz4';
        }
      } else if (type == 'timeserver') {
        ntpEnabled = _uciBool(m['enabled'], fallback: true);
        ntpServe = _uciBool(m['enable_server']);
        ntpServers = _uciStringList(m['server']);
      }
    });

    final zonesFuture = call('luci', 'getTimezones')
        .catchError((_) => <String, dynamic>{});
    final unixFuture = call('luci', 'getUnixtime')
        .catchError((_) => <String, dynamic>{});
    final routerTimeFuture = execCommand(
      '/bin/date', const ['+%Y-%m-%d %H:%M:%S %z'],
    ).then<String?>((result) {
      final value = result.stdout.trim();
      return result.ok && RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} [+-]\d{4}$').hasMatch(value)
          ? value
          : null;
    }).catchError((_) => null);
    final ledsFuture = call('luci', 'getLEDs')
        .catchError((_) => <String, dynamic>{});
    final zramSys = await tryReadTextFile('/sys/block/zram0/disksize');
    if (zramSys != null) hasZram = true;

    final results = await Future.wait<Map<String, dynamic>>([
      zonesFuture,
      unixFuture,
      ledsFuture,
    ]);

    final zonesMap = asMap(results[0]['result']);
    final zoneNames = zonesMap.keys.toList()..sort();
    final unix = asInt(results[1]['result']) ?? 0;

    final leds = <SystemLedInfo>[];
    results[2].forEach((name, raw) {
      final m = asMap(raw);
      leds.add(
        SystemLedInfo(
          name: name,
          active: asInt(m['brightness']) ?? 0,
          maxBrightness: asInt(m['max_brightness']) ?? 1,
          trigger: asStr(m['active_trigger']) ?? 'none',
        ),
      );
    });

    return SystemSettingsData(
      section: sysSec,
      hostname: hostname,
      description: description,
      notes: notes,
      timezone: timezone,
      zonename: zonename,
      localUnixTime: unix,
      routerLocalTime: await routerTimeFuture,
      availableZonenames: zoneNames.isNotEmpty
          ? zoneNames
          : const SystemSettingsData().availableZonenames,
      conLogLevel: conLog,
      cronLogLevel: cronLog,
      logSizeKiB: logSize,
      logRemote: logRemote,
      logIp: logIp,
      logPort: logPort,
      ntpEnabled: ntpEnabled,
      ntpServe: ntpServe,
      ntpServers: ntpServers,
      leds: leds,
      hasZram: hasZram,
      zramSizeMb: zramSize,
      zramCompAlgo: zramAlgo,
    );
  });

  Future<void> saveSystemSettings(SystemSettingsData s) => AppLogger.instance.trace('openwrt.saveSystemSettings', () async {
    final sec = s.section.isNotEmpty ? s.section : '@system[0]';
    String tzValue = s.timezone.trim();
    try {
      final tzRes = await call('luci', 'getTimezones');
      final tzMap = asMap(tzRes['result']);
      final entry = tzMap[s.zonename];
      if (entry is String && entry.isNotEmpty) {
        tzValue = entry;
      } else if (entry is Map && asStr(entry['tzstring']) != null) {
        tzValue = asStr(entry['tzstring'])!;
      }
    } catch (_) {}

    await uciSetValues('system', sec, {
      'hostname': s.hostname.trim(),
      'description': s.description.trim(),
      'notes': s.notes.trim(),
      'zonename': s.zonename,
      if (tzValue.isNotEmpty) 'timezone': tzValue,
      'conloglevel': s.conLogLevel.toString(),
      'cronloglevel': s.cronLogLevel.toString(),
      'log_size': s.logSizeKiB.toString(),
      'log_remote': s.logRemote ? '1' : '0',
      'log_port': s.logPort.toString(),
      if (s.logIp.trim().isNotEmpty) 'log_ip': s.logIp.trim(),
      if (s.hasZram) ...{
        'zram_size_mb': s.zramSizeMb.toString(),
        'zram_comp_algo': s.zramCompAlgo,
      },
    });

    await uciSetValues('system', 'ntp', {
      'enabled': s.ntpEnabled ? '1' : '0',
      'enable_server': s.ntpServe ? '1' : '0',
      if (s.ntpServers.isNotEmpty) 'server': s.ntpServers,
    });

    await uciCommit('system');
    for (final svc in ['system', 'log', 'sysntpd']) {
      try {
        await controlService(svc, 'restart');
      } catch (_) {}
    }
  });

  Future<void> syncRouterClock() => AppLogger.instance.trace('openwrt.syncRouterClock', () async {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await call('luci', 'setLocaltime', {'localtime': nowSec});
  });

  // ==================== 6. Administration & SSH Keys ====================

  Future<AdminSettingsData> fetchAdminSettings() => AppLogger.instance.trace('openwrt.fetchAdminSettings', () async {
    final dbUci = await tryUciGet('dropbear');
    final netUci = await tryUciGet('network');
    final keys = await tryReadTextFile('/etc/dropbear/authorized_keys') ?? '';

    final instances = <DropbearInstance>[];
    dbUci.forEach((sec, raw) {
      final m = asMap(raw);
      if (m['.type'] != 'dropbear') return;
      instances.add(
        DropbearInstance(
          section: sec,
          enabled: _uciBool(m['enable'], fallback: true),
          interfaceName: asStr(m['Interface']) ?? '',
          port: asInt(m['Port']) ?? 22,
          passwordAuth: _uciBool(m['PasswordAuth'], fallback: true),
          rootPasswordAuth: _uciBool(m['RootPasswordAuth'], fallback: true),
          gatewayPorts: _uciBool(m['GatewayPorts']),
        ),
      );
    });

    final ifaces = <String>[''];
    netUci.forEach((sec, raw) {
      final m = asMap(raw);
      if (m['.type'] == 'interface') ifaces.add(sec);
    });

    return AdminSettingsData(
      dropbearInstances: instances,
      authorizedKeysText: keys,
      availableInterfaces: ifaces,
    );
  });

  Future<void> changeRouterPassword(String user, String password) => AppLogger.instance.trace('openwrt.changeRouterPassword', () async {
    await call('luci', 'setPassword', {
      'username': user,
      'password': password,
    });
  });

  Future<void> saveDropbearInstance(DropbearInstance inst) => AppLogger.instance.trace('openwrt.saveDropbearInstance', () async {
    final vals = <String, dynamic>{
      'enable': inst.enabled ? '1' : '0',
      'Port': inst.port.toString(),
      'PasswordAuth': inst.passwordAuth ? 'on' : 'off',
      'RootPasswordAuth': inst.rootPasswordAuth ? 'on' : 'off',
      'GatewayPorts': inst.gatewayPorts ? 'on' : 'off',
    };
    if (inst.interfaceName.trim().isNotEmpty) {
      vals['Interface'] = inst.interfaceName.trim();
    }
    if (inst.section.isEmpty) {
      await uciAddSection('dropbear', 'dropbear', vals);
    } else {
      await uciSetValues('dropbear', inst.section, vals);
    }
    await uciCommit('dropbear');
    await controlService('dropbear', 'restart');
  });

  Future<void> deleteDropbearInstance(String section) => AppLogger.instance.trace('openwrt.deleteDropbearInstance', () async {
    await uciDeleteOptionOrSection('dropbear', section);
    await uciCommit('dropbear');
    await controlService('dropbear', 'restart');
  });

  Future<void> saveAuthorizedKeys(String text) => AppLogger.instance.trace('openwrt.saveAuthorizedKeys', () async {
    final clean = text.trim();
    await writeTextFile(
      '/etc/dropbear/authorized_keys',
      clean.isEmpty ? '' : '$clean\n',
      mode: 384,
    );
  });

  // ==================== 7. Backup & Flash Firmware ====================

  Future<SysupgradeFileListResult> fetchSysupgradeBackupConfig() => AppLogger.instance.trace('openwrt.fetchSysupgradeBackupConfig', () async {
    final listExec = await execCommand('/sbin/sysupgrade', ['--list-backup'])
        .catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
    final keepConf = await tryReadTextFile('/etc/sysupgrade.conf') ?? '';
    final files = const LineSplitter()
        .convert(listExec.stdout)
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return SysupgradeFileListResult(files: files, keepConfigText: keepConf);
  });

  Future<void> saveSysupgradeKeepConf(String content) => AppLogger.instance.trace('openwrt.saveSysupgradeKeepConf', () async {
    await writeTextFile(
      '/etc/sysupgrade.conf',
      content.endsWith('\n') || content.isEmpty ? content : '$content\n',
    );
  });

  Future<Uint8List> createAndDownloadConfigBackup() => AppLogger.instance.trace('openwrt.createAndDownloadConfigBackup', () async {
    try {
      final bytes = await downloadCgiBackup();
      if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
        return bytes;
      }
    } catch (_) {}

    const tmpPath = '/tmp/mywrt-backup.tar.gz';
    try {
      final res = await execCommand('/sbin/sysupgrade', ['-b', tmpPath]);
      if (!res.ok) {
        throw UbusException(
          res.stderr.isNotEmpty ? res.stderr : '生成配置备份失败 (${res.code})',
        );
      }
      final read = await call('file', 'read', {
        'path': tmpPath,
        'base64': true,
      });
      final b64 = asStr(read['data']) ?? '';
      if (b64.isEmpty) {
        throw const UbusException('读取路由器备份归档为空');
      }
      return base64Decode(b64);
    } finally {
      try {
        await call('file', 'remove', {'path': tmpPath});
      } catch (_) {}
    }
  });

  Future<List<String>> inspectUploadedBackupArchive(String remotePath) => AppLogger.instance.trace('openwrt.inspectUploadedBackupArchive', () async {
    final res = await execCommand('/bin/tar', ['-tzf', remotePath]);
    if (!res.ok) {
      throw UbusException(
        res.stderr.isNotEmpty ? res.stderr : '无效的配置备份归档',
      );
    }
    return const LineSplitter()
        .convert(res.stdout)
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  });

  Future<void> restoreBackupArchive(
    String remotePath, {
    bool rebootAfter = true,
  }) => AppLogger.instance.trace('openwrt.restoreBackupArchive', () async {
    final res = await execCommand('/sbin/sysupgrade', [
      '--restore-backup',
      remotePath,
    ]);
    if (!res.ok) {
      throw UbusException(
        res.stderr.isNotEmpty ? res.stderr : '恢复配置失败 (${res.code})',
      );
    }
    try {
      await call('file', 'remove', {'path': remotePath});
    } catch (_) {}
    if (rebootAfter) {
      await rebootRouter();
    }
  });

  Future<void> performFirstbootReset() => AppLogger.instance.trace('openwrt.performFirstbootReset', () async {
    final res = await execCommand('/sbin/firstboot', ['-r', '-y'])
        .catchError((_) => (ok: false, code: 127, stdout: '', stderr: ''));
    if (!res.ok) {
      await execCommand('/sbin/jffs2reset', ['-y', '-r']);
    }
  });

  Future<FirmwareValidationResult> validateFirmwareImage(
    String remotePath,
  ) => AppLogger.instance.trace('openwrt.validateFirmwareImage', () async {
    final val = await call('system', 'validate_firmware_image', {
      'path': remotePath,
    }).catchError((_) => <String, dynamic>{});
    final stat = await call('file', 'stat', {'path': remotePath})
        .catchError((_) => <String, dynamic>{});
    final shaExec = await execCommand('/usr/bin/sha256sum', [remotePath])
        .catchError((_) => (ok: false, code: -1, stdout: '', stderr: ''));
    final sha = shaExec.stdout.trim().split(RegExp(r'\s+')).firstOrNull ?? '';

    final tests = asMap(val['tests']);
    final valid = asBool(val['valid']);
    final forceable = asBool(val['forceable']);
    final allowBackup = val.containsKey('allow_backup')
        ? asBool(val['allow_backup'])
        : true;
    final boardMatch = tests['fwtool_signature'] == true ||
        tests['fwtool_device_match'] == true ||
        valid;
    final msg = !valid
        ? (forceable ? '镜像校验未通过但支持强制刷入（请确认机型匹配）' : '固件镜像校验失败')
        : '固件校验通过，可安全刷写';

    return FirmwareValidationResult(
      valid: valid,
      forceable: forceable,
      allowBackup: allowBackup,
      boardMatch: boardMatch,
      sha256: sha,
      sizeBytes: asInt(stat['size']) ?? 0,
      message: msg,
    );
  });

  Future<void> flashFirmware({
    required String remotePath,
    required bool keepSettings,
    required bool force,
  }) => AppLogger.instance.trace('openwrt.flashFirmware', () async {
    try {
      await call('system', 'sysupgrade', {
        'path': remotePath,
        'backup': keepSettings,
        'force': force,
      });
      return;
    } catch (_) {
      final params = <String>[
        if (!keepSettings) '-n',
        if (force) '-F',
        remotePath,
      ];
      final res = await execCommand('/sbin/sysupgrade', params);
      if (!res.ok) {
        throw UbusException(
          res.stderr.isNotEmpty ? res.stderr : '刷入固件命令执行失败 (${res.code})',
        );
      }
    }
  });

  // ==================== 8. Network Share (Samba4 / ksmbd / Samba) ====================

  Future<NetworkShareState> fetchNetworkShareState(
    List<RouterService>? cachedServices,
  ) => AppLogger.instance.trace('openwrt.fetchNetworkShareState', () async {
    final svcs = cachedServices != null && cachedServices.isNotEmpty
        ? cachedServices
        : await fetchServices().catchError((_) => const <RouterService>[]);

    RouterService? foundSvc;
    NetworkShareBackend backend = NetworkShareBackend.none;
    for (final candidate in const [
      (NetworkShareBackend.samba4, 'samba4'),
      (NetworkShareBackend.ksmbd, 'ksmbd'),
      (NetworkShareBackend.samba, 'samba'),
    ]) {
      for (final s in svcs) {
        if (s.name == candidate.$2) {
          foundSvc = s;
          backend = candidate.$1;
          break;
        }
      }
      if (foundSvc != null) break;
    }

    if (backend == NetworkShareBackend.none) {
      for (final b in const [
        NetworkShareBackend.samba4,
        NetworkShareBackend.ksmbd,
        NetworkShareBackend.samba,
      ]) {
        final cfg = await tryUciGet(b.uciConfig);
        if (cfg.isNotEmpty) {
          backend = b;
          break;
        }
      }
    }

    if (backend == NetworkShareBackend.none) {
      return const NetworkShareState(installed: false);
    }

    final uciAll = await tryUciGet(backend.uciConfig);
    String globalSec = '';
    String workgroup = 'WORKGROUP';
    String description = '';
    String iface = 'lan';
    bool legacy = false;
    final shares = <NetworkShareItem>[];

    uciAll.forEach((key, raw) {
      final m = asMap(raw);
      final type = asStr(m['.type']) ?? '';
      if (type == 'samba' || type == 'globals') {
        if (globalSec.isEmpty) {
          globalSec = key;
          workgroup = asStr(m['workgroup']) ?? 'WORKGROUP';
          description = asStr(m['description'] ?? m['name']) ?? '';
          iface = asStr(m['interface']) ?? 'lan';
          legacy = _uciBool(m['allow_legacy_protocols']);
        }
      } else if (type == 'sambashare' || type == 'share') {
        shares.add(
          NetworkShareItem(
            section: key,
            name: asStr(m['name']) ?? key,
            path: asStr(m['path']) ?? '/mnt',
            users: asStr(m['users']) ?? '',
            readOnly: _uciBool(m['read_only']),
            guestOk: _uciBool(m['guest_ok'], fallback: true),
            browseable: _uciBool(m['browseable'], fallback: true),
            createMask: asStr(m['create_mask']) ?? '0666',
            dirMask: asStr(m['dir_mask']) ?? '0777',
            inheritOwner: _uciBool(m['inherit_owner']),
            forceRoot: _uciBool(m['force_root']),
          ),
        );
      }
    });

    return NetworkShareState(
      backend: backend,
      installed: true,
      running: foundSvc?.running ?? false,
      enabled: foundSvc?.enabled ?? false,
      globalSection: globalSec,
      workgroup: workgroup,
      description: description,
      interfaceName: iface,
      allowLegacyProtocols: legacy,
      shares: shares,
    );
  });

  Future<void> saveNetworkShareGlobals({
    required NetworkShareBackend backend,
    required String section,
    required String workgroup,
    required String description,
    required String interfaceName,
    required bool allowLegacyProtocols,
  }) => AppLogger.instance.trace('openwrt.saveNetworkShareGlobals', () async {
    final values = <String, dynamic>{
      'workgroup': workgroup.trim().isEmpty ? 'WORKGROUP' : workgroup.trim(),
      'description': description.trim(),
      'interface': interfaceName.trim().isEmpty ? 'lan' : interfaceName.trim(),
      if (backend == NetworkShareBackend.samba4)
        'allow_legacy_protocols': allowLegacyProtocols ? '1' : '0',
    };
    if (section.isEmpty) {
      final type = backend == NetworkShareBackend.ksmbd ? 'globals' : 'samba';
      await uciAddSection(backend.uciConfig, type, values);
    } else {
      await uciSetValues(backend.uciConfig, section, values);
    }
    await uciCommit(backend.uciConfig);
    await controlService(backend.uciConfig, 'restart');
  });

  Future<void> saveNetworkShareItem({
    required NetworkShareBackend backend,
    required NetworkShareItem item,
  }) => AppLogger.instance.trace('openwrt.saveNetworkShareItem', () async {
    final values = <String, dynamic>{
      'name': item.name.trim(),
      'path': item.path.trim(),
      'users': item.users.trim(),
      'read_only': item.readOnly ? 'yes' : 'no',
      'guest_ok': item.guestOk ? 'yes' : 'no',
      'create_mask': item.createMask.trim().isEmpty ? '0666' : item.createMask.trim(),
      'dir_mask': item.dirMask.trim().isEmpty ? '0777' : item.dirMask.trim(),
      if (backend != NetworkShareBackend.ksmbd) ...{
        'browseable': item.browseable ? 'yes' : 'no',
        'inherit_owner': item.inheritOwner ? 'yes' : 'no',
        'force_root': item.forceRoot ? '1' : '0',
      },
    };
    if (item.section.isEmpty) {
      final secType = backend == NetworkShareBackend.ksmbd ? 'share' : 'sambashare';
      await uciAddSection(backend.uciConfig, secType, values);
    } else {
      await uciSetValues(backend.uciConfig, item.section, values);
    }
    await uciCommit(backend.uciConfig);
    await controlService(backend.uciConfig, 'restart');
  });

  Future<void> deleteNetworkShareItem({
    required NetworkShareBackend backend,
    required String section,
  }) => AppLogger.instance.trace('openwrt.deleteNetworkShareItem', () async {
    await uciDeleteOptionOrSection(backend.uciConfig, section);
    await uciCommit(backend.uciConfig);
    await controlService(backend.uciConfig, 'restart');
  });

  static bool _uciBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    final s = value.toString().trim().toLowerCase();
    if (s == '1' || s == 'true' || s == 'yes' || s == 'on') return true;
    if (s == '0' || s == 'false' || s == 'no' || s == 'off') return false;
    return fallback;
  }

  static List<String> _uciStringList(dynamic value) {
    if (value is List) {
      return value.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    if (value is String) {
      return value
          .trim()
          .split(RegExp(r'\s+'))
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static String _uciJoin(dynamic value, {String fallback = ''}) {
    final list = _uciStringList(value);
    if (list.isEmpty) return fallback;
    return list.join(' ');
  }
}
