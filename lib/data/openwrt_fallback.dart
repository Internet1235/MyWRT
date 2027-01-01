part of 'ubus_client.dart';

extension _NativeSnapshot on UbusClient {
  // Optional telemetry must not trigger repeated SSH connections or re-login
  // when a restricted rpcd account lacks a specific method.
  Future<Map<String, dynamic>> _optional(
    String object,
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    final sid = sessionId;
    if (sid == null) return const {};
    if (!_hasUbusMethodAcl(object, method) &&
        !(object.startsWith('hostapd.') &&
            _hasUbusMethodAcl('hostapd.*', method))) {
      return const {};
    }
    try {
      return await _rawCall(
        sid: sid,
        object: object,
        method: method,
        params: params,
      );
    } on UbusException {
      return const {};
    }
  }

  Future<({SnapshotResponse snapshot, Map<String, dynamic> raw})> _readOpenWrtSnapshot() => AppLogger.instance.trace('fallback.readOpenWrtSnapshot', () async {
    // This call validates the session before issuing best-effort reads.
    final info = await _systemInfo();
    final (
      board,
      ifaceDump,
      wifiStatus,
      devices,
      systemData,
      firewall,
    ) = await (
      _optional('system', 'board'),
      _optional('network.interface', 'dump'),
      _wirelessStatus(),
      fetchDeviceStatuses(optional: true),
      _systemData(),
      _optional('uci', 'get', {'config': 'firewall', 'type': 'defaults'}),
    ).wait;
    final releaseMap = asMap(board['release']);
    final model =
        asStr(board['model']) ??
        asStr(board['board_name']) ??
        asStr(board['hostname']) ??
        'OpenWrt Router';
    final releaseDesc =
        asStr(releaseMap['description']) ??
        asStr(releaseMap['version']) ??
        'OpenWrt';
    final uptime = asInt(info['uptime']) ?? 0;
    final memMap = asMap(info['memory']);

    final wans = <Map<String, dynamic>>[];
    for (final rawIface in asList(ifaceDump['interface'])) {
      final m = asMap(rawIface);
      final name = asStr(m['interface']) ?? '';
      if (name.isEmpty || name == 'loopback' || name == 'lan') continue;
      final ipv4List = asList(m['ipv4-address']);
      final firstIp = ipv4List.isNotEmpty
          ? asStr(asMap(ipv4List.first)['address'])
          : null;
      final routes = asList(m['route']);
      String? gw;
      for (final r in routes) {
        final rm = asMap(r);
        if (asStr(rm['target']) == '0.0.0.0') {
          gw = asStr(rm['nexthop']);
          break;
        }
      }
      if (gw == null &&
          !name.toLowerCase().contains('wan') &&
          m['proto'] != 'pppoe' &&
          m['proto'] != 'dhcp') {
        continue;
      }
      final device = asStr(m['l3_device']) ?? asStr(m['device']) ?? name;
      final physical = asStr(m['device']) ?? device;
      final stats = devices[device]?.stats ?? devices[physical]?.stats;
      final ipv6 = asList(m['ipv6-address']);
      wans.add({
        'phys_device': physical,
        'metric': asInt(m['metric']) ?? 0,
        if (ipv6.isNotEmpty) 'ipv6_addr': asMap(ipv6.first)['address'],
        if (stats != null)
          'counters': {'rx': stats.rxBytes, 'tx': stats.txBytes},
        'name': name,
        'label': name.toUpperCase(),
        'role': 'wan',
        'up': asBool(m['up']),
        'device': device,
        'proto': asStr(m['proto']) ?? '',
        'uptime': asInt(m['uptime']) ?? 0,
        'ip': ?firstIp,
        'gateway': ?gw,
        'dns': asList(m['dns-server']).map((e) => e.toString()).toList(),
      });
    }

    // Prefer the active default route over DHCP management interfaces.
    int priority(Map<String, dynamic> w) {
      if (w['up'] != true) return 2;
      return w['gateway'] == null ? 1 : 0;
    }

    wans.sort((a, b) {
      final order = priority(a).compareTo(priority(b));
      return order != 0
          ? order
          : (a['metric'] as int).compareTo(b['metric'] as int);
    });
    final primaryWan =
        wans.firstOrNull ??
        <String, dynamic>{'name': 'wan', 'role': 'wan', 'up': false};

    final radios = <Map<String, dynamic>>[];
    if (wifiStatus.keys.any(UbusClient.isMldWirelessDevice)) {
      detectedMldWifi = true;
    }
    wifiStatus.forEach((radioName, radioVal) {
      final rm = asMap(radioVal);
      if (asBool(rm['disabled'])) return;
      final cfg = asMap(rm['config']);
      final bandRaw = (asStr(cfg['band']) ?? '').toLowerCase();
      final band = bandRaw.contains('6')
          ? '6 GHz'
          : (bandRaw.contains('5') ? '5 GHz' : '2.4 GHz');
      final channel = asInt(cfg['channel']);
      final htmode = asStr(cfg['htmode']);
      for (final rawIf in asList(rm['interfaces'])) {
        final im = asMap(rawIf);
        if (UbusClient.isMldWirelessDevice(asStr(im['ifname']))) {
          detectedMldWifi = true;
        }
        final icfg = asMap(im['config']);
        if (asBool(icfg['disabled']) || (icfg['mode'] ?? 'ap') != 'ap') {
          continue;
        }
        final ssid = asStr(icfg['ssid']) ?? '';
        if (ssid.isEmpty) continue;
        radios.add({
          'device': asStr(im['ifname']) ?? radioName,
          'ssid': ssid,
          'band': band,
          'channel': ?channel,
          'htmode': ?htmode,
          'encryption': asStr(icfg['encryption']) ?? 'none',
          'clients': -1,
        });
      }
    });

    await Future.wait(
      radios.map((radio) async {
        final device = radio['device'] as String;
        final status = await _optional('hostapd.$device', 'get_clients');
        if (status['clients'] is Map) {
          radio['clients'] = asMap(status['clients']).length;
        } else if (!detectedMldWifi) {
          final assoc = await _optional('iwinfo', 'assoclist', {
            'device': device,
          });
          if (assoc['results'] is List) {
            radio['clients'] = asList(assoc['results']).length;
          }
        }
      }),
    );
    final congestion = systemData.remove('congestion') as String?;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final raw = <String, dynamic>{
      'time': nowSec,
      'uptime': uptime,
      'board': {
        'model': model,
        'hostname': asStr(board['hostname']) ?? model,
        'release': releaseDesc,
      },
      'wan': primaryWan,
      'wans': wans,
      'memory': memMap.isNotEmpty
          ? memMap
          : const {'total': 0, 'free': 0, 'available': 0},
      'radios': radios,
      'clients': const <dynamic>[],
      'offline_clients': const <dynamic>[],
      'ports': _nativePorts(devices, primaryWan['phys_device'] as String?),
      'counters': primaryWan['counters'],
      ...systemData,
      'features': _nativeFeatures(firewall, congestion),
      'connections': const {'count': 0, 'max': 0},
      'update': const {'enabled': false, 'version': ''},
    };
    return (snapshot: SnapshotResponse.fromJson(raw), raw: raw);
  });

  Future<Map<String, dynamic>> _systemInfo() => AppLogger.instance.trace('fallback.systemInfo', () async {
    try {
      return await call('system', 'info');
    } on UbusException catch (e) {
      if (e.accessDenied || UbusClient.isMissingObjectCode(e.code)) {
        return const {};
      }
      rethrow;
    }
  });

  Future<Map<String, dynamic>> _wirelessStatus() => AppLogger.instance.trace('fallback.wirelessStatus', () async {
    final status = await _optional('network.wireless', 'status');
    return status.isNotEmpty
        ? status
        : _optional('luci-rpc', 'getWirelessDevices');
  });

  // A single read-only request avoids a round trip per sysfs file. No values
  // from the router or the profile are interpolated into the command.
  Future<Map<String, dynamic>> _systemData() => AppLogger.instance.trace('fallback.systemData', () async {
    const probe = r'''
      grep '^cpu' /proc/stat
      for path in /sys/class/thermal/thermal_zone*; do
        case "$(cat "$path/type" 2>/dev/null)" in
          *cpu*|*CPU*|*soc*|*SoC*) echo temp "$(cat "$path/temp")"; break;;
        esac
      done
      echo freq "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null)"
      echo congestion "$(cat /proc/sys/net/ipv4/tcp_congestion_control)"
      df -k / | tail -n 1 | awk '{print "disk", $(NF-4), $(NF-2)}'
      for path in /sys/bus/usb/devices/[0-9]*-*; do
        [ -r "$path/speed" ] || continue
        echo usb "$(basename "$path")" "$(cat "$path/speed")" "$(head -n 1 "$path/product" 2>/dev/null)"
      done
    ''';
    final result = await _optional('file', 'exec', {
      'command': '/bin/sh',
      'params': ['-c', probe],
    });
    var text = asStr(result['stdout']) ?? '';
    if (text.isEmpty) {
      final stat = await _optional('file', 'read', {'path': '/proc/stat'});
      text = asStr(stat['data']) ?? '';
    }
    return _parseSystemData(text);
  });
}

Map<String, dynamic> _parseSystemData(String text) {
  final data = <String, dynamic>{};
  final usb = <Map<String, dynamic>>[];
  var cores = 0;
  for (final line in const LineSplitter().convert(text)) {
    final fields = line.trim().split(RegExp(r'\s+'));
    if (fields.length < 2) continue;
    final value = int.tryParse(fields[1]);
    switch (fields.first) {
      case 'cpu' when fields.length >= 5:
        // Linux guest time is already included in user/nice.
        final ticks = fields
            .skip(1)
            .take(8)
            .map(int.tryParse)
            .whereType<int>()
            .toList();
        if (ticks.length >= 4) {
          data['cpu'] = {
            'total': ticks.reduce((a, b) => a + b),
            'idle': ticks[3] + (ticks.length > 4 ? ticks[4] : 0),
          };
        }
      case 'temp' when value != null:
        data['temperature'] = value / 1000;
      case 'freq' when value != null:
        data['cpu_freq_mhz'] = value ~/ 1000;
      case 'congestion':
        data['congestion'] = fields[1];
      case 'disk'
          when value != null &&
              fields.length == 3 &&
              int.tryParse(fields[2]) != null:
        data['storage'] = {
          'btotal': value,
          'bavail': int.parse(fields[2]),
          'frsize': 1024,
        };
      case 'usb' when fields.length >= 3:
        usb.add({
          'role': 'usb',
          'media': 'usb',
          'name': fields[1],
          'label': 'USB ${fields[1]}',
          'up': true,
          'speed': double.tryParse(fields[2])?.round(),
          'product': fields.skip(3).join(' '),
        });
      default:
        if (RegExp(r'^cpu\d+$').hasMatch(fields.first)) cores++;
    }
  }
  if (cores > 0) data['cpu_cores'] = cores;
  data['usb_ports'] = usb;
  return data;
}

List<Map<String, dynamic>> _nativePorts(
  Map<String, NetworkDeviceStatus> devices,
  String? wanDevice,
) {
  final names =
      devices.keys
          .where((name) => RegExp(r'^(wan|lan|eth|sfp)\d*$').hasMatch(name))
          .toList()
        ..sort();
  return [
    for (final name in names)
      {
        'name': name,
        'label': name.toUpperCase(),
        'role': name.startsWith('wan') || name == wanDevice ? 'wan' : 'lan',
        'media': name.startsWith('sfp') ? 'sfp' : 'rj45',
        'up': devices[name]!.carrier,
        'speed': devices[name]!.speedMbps,
        'duplex': devices[name]!.duplex,
      },
  ];
}

Map<String, dynamic> _nativeFeatures(
  Map<String, dynamic> firewall,
  String? congestion,
) {
  final defaults = asMap(firewall['values']).values
      .map(asMap)
      .where((v) => v['.type'] == 'defaults')
      .firstOrNull;
  final sw = asBool(defaults?['flow_offloading']);
  final hw = sw && asBool(defaults?['flow_offloading_hw']);
  final fullcone = asBool(defaults?['fullcone']);
  return {
    'offload': {
      'available': defaults != null,
      'enabled': sw,
      'mode': hw
          ? 'hw'
          : sw
          ? 'sw'
          : 'off',
      'label': defaults == null
          ? '不可用'
          : hw
          ? '硬件加速'
          : sw
          ? '软件加速'
          : '未开启',
    },
    'fullcone': {'available': defaults != null, 'enabled': fullcone},
    'congestion': {
      'available': congestion != null,
      'label': congestion ?? '不可用',
    },
  };
}
