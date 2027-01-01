import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/format_utils.dart';
import 'package:maofan_router/ui/language.dart';

import 'dart:ui' show Locale;

import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/data/ubus_client.dart';

Map<String, dynamic> sample({
  int time = 100,
  int rx = 1000,
  String? device,
  Object? rate,
  bool bridge = false,
}) => {
  'time': time,
  'uptime': 1000 + time,
  'board': {'model': 'fixture'},
  'wan': {
    'name': 'cpe_4',
    'role': 'wan',
    'up': true,
    'device': 'pppoe-wan',
    'rate_device': device,
    'cellular': true,
  },
  'wans': [
    {
      'name': 'cpe_4',
      'label': 'CPE',
      'up': true,
      'cellular': true,
      'role': 'wan',
      'device': 'pppoe-wan',
    },
  ],
  'memory': {'total': 10000, 'free': 1000},
  'counters': {'rx': rx, 'tx': 100},
  'latest_rate': rate,
  'history': {
    'wan': [
      [time - 3, 10, 20],
    ],
  },
  'features': {
    'fullcone': {'enabled': true, 'label': 'Einat', 'provider': 'einat'},
  },
  'ports': [
    {
      'name': 'eth2',
      'label': 'LAN (eth2)',
      'role': 'lan',
      'media': 'rj45',
      'up': true,
      'speed': 1000,
    },
  ],
  'radios': bridge
      ? []
      : [
          {'device': 'phy0-ap0', 'band': '5 GHz', 'ssid': 'local-ap'},
        ],
  'clients': [
    {
      'mac': '02:00:00:00:00:01',
      'name': 'fixture',
      'online': true,
      'access': 'Wi-Fi 5 GHz',
      'wireless': {
        'device': bridge ? 'phy0-sta0' : 'phy0-ap0',
        'ssid': 'fixture',
        'band': '5 GHz',
        'signal': -45,
        'noise': null,
        'wifi_gen': 'Wi-Fi 7',
        'nss': 2,
        'mhz': 160,
        'rx_rate': 864,
        'tx_rate': 432,
      },
    },
  ],
  'pon': {
    'mode_label': 'GPON',
    'temperature': 39.5,
    'registered': true,
    'rx_power': -20.5,
    'tx_power': 2.5,
  },
  'settings': {
    'screen': {'supported': true, 'installed': true, 'enabled': true},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('v1.3.6 additive schema preserves physical ports, bridge-client info, CPE and Einat labels', () {
    final s = SnapshotResponse.fromJson(sample(bridge: true));
    expect(s.wans.single.label, 'CPE');
    expect(s.wans.single.cellular, true);
    expect(s.wan.cellular, true);
    expect(s.wan.displayLabel, 'CPE');
    expect(s.wan.hasRateDevice, true);
    expect(s.wan.rateDevice, isNull);
    expect(s.features.fullcone.provider, 'einat');
    expect(s.features.fullcone.fullconeLabel, 'Einat');
    expect(s.features.fullcone.enabled, true);
    expect(s.features.fullcone.label, 'Einat');
    expect(s.ports.single.name, 'eth2');
    expect(s.ports.single.isWan, false);
    expect(s.clients.single.online, true);
    expect(s.clients.single.wireless!.wifiGen, 'Wi-Fi 7');
    expect(s.clients.single.wireless!.noise, isNull);
    expect(s.clients.single.wireless!.rxRate, 864.0);
  });
  test(
    'changed WAN counter source resets rate baseline and old history',
    () async {
      var idx = 0;
      final replies = [
        sample(rate: {'rx': 10, 'tx': 20}),
        sample(time: 103, rx: 1000000000, device: 'eth0', rate: null)
          ..['history'] = {
            'wan': [
              [100, 1, 2],
            ],
          },
      ];
      final client = UbusClient(
        postOverride: (uri, body) async {
          final j = jsonDecode(body);
          final p = j['params'] as List;
          final r = p[1] == 'session' && p[2] == 'login'
              ? {'ubus_rpc_session': 'fixture-only'}
              : p[1] == 'maofan' && p[2] == 'snapshot'
              ? replies[idx++]
              : <String, dynamic>{};
          return jsonEncode({
            'id': j['id'],
            'result': [0, r],
          });
        },
      );
      await client.login(
        baseUrl: 'http://10.0.0.1',
        username: 'root',
        password: 'fixture',
      );
      final store = RouterStore(client: client, prefs: PrefsStore.inMemory());
      addTearDown(store.dispose);
      store.loggedIn = true;
      await store.refreshSnapshot(includeHistory: true);
      expect(store.currentRate.rx, 10);
      await store.refreshSnapshot(includeHistory: false);
      expect(store.currentRate.rx, 0);
      expect(store.rxSeries, [1.0]);
    },
  );
  test('bridged STA is not kickable and makes no hostapd call', () async {
    var sends = 0;
    final s = SnapshotResponse.fromJson(sample(bridge: true));
    expect(s.clients.single.wireless!.device, 'phy0-sta0');
    final client = UbusClient(
      postOverride: (uri, body) async {
        sends++;
        final j = jsonDecode(body);
        final p = j['params'] as List;
        return jsonEncode({
          'id': j['id'],
          'result': [
            0,
            p[1] == 'session' && p[2] == 'login'
                ? {'ubus_rpc_session': 'fixture-only'}
                : <String, dynamic>{},
          ],
        });
      },
    );
    // loggedIn intentionally false: a pure empty AP target has no transport.
    final store = RouterStore(client: client, prefs: PrefsStore.inMemory())
      ..snapshot = s;
    addTearDown(store.dispose);
    expect(store.canKickWirelessClient(s.clients.single), false);
    final ap = SnapshotResponse.fromJson(sample());
    store.snapshot = ap;
    expect(store.canKickWirelessClient(ap.clients.single), true);
    store.snapshot = s;
    final res = await store.kickClient(s.clients.single);
    expect(res.ok, false);
    expect(sends, 0);
  });
  test(
    'legacy WAN and fullcone labels remain valid, providers are recognized',
    () {
      final old = WanSummary.fromJson({'name': 'wan', 'device': 'eth0'});
      expect(old.hasRateDevice, isFalse);
      expect(old.displayLabel, 'WAN');
      final newWan = WanSummary.fromJson({
        'name': 'wwan',
        'rate_device': 'wwan0',
        'cellular': true,
      });
      expect(newWan.rateDevice, 'wwan0');
      expect(newWan.displayLabel, 'CPE');
      final wan = WanItem.fromJson({'name': 'cpe_4', 'cellular': true});
      expect(wan.displayLabel, 'CPE');
      expect(
        FeatureItem.fromJson({}, 'FullCone NAT').fullconeLabel,
        'FullCone NAT',
      );
      expect(
        FeatureItem.fromJson({
          'provider': 'flowcone',
        }, 'FullCone NAT').fullconeLabel,
        'FlowCone',
      );
    },
  );
  test('NAT type hyphen aliases and legacy spelling give the same result', () {
    for (final alias in ['full-cone', 'full_cone', 'NAT-1', 'NAT1']) {
      expect(FormatUtils.describeNat(NatInfo(type: alias)).tone, 'success');
    }
    for (final alias in [
      'port-restricted',
      'port_restricted',
      'NAT-3',
      'NAT3',
    ]) {
      expect(FormatUtils.describeNat(NatInfo(type: alias)).tone, 'warning');
    }
  });
  test('static IP hostname validation matches MaoFan and preserves blank/invalid legacy bindings until repair', () {
    final client = ClientInfo.fromJson({
      'mac': '02:00:00:00:00:01',
      'name': 'friendly-device',
      'hostname': 'real-host',
    });
    expect(FormatUtils.staticIpHostname(client, null), 'real-host');
    expect(
      FormatUtils.staticIpHostname(client, const StaticIpBinding(bound: true)),
      '',
    );
    expect(
      FormatUtils.staticIpHostname(
        client,
        const StaticIpBinding(bound: true, name: '旧设备名称'),
      ),
      '旧设备名称',
    );
    final onlyAlias = ClientInfo.fromJson({'name': 'friendly-device'});
    expect(FormatUtils.staticIpHostname(onlyAlias, null), '');
    for (final name in ['', 'a', 'X-1', List.filled(63, 'a').join()]) {
      expect(FormatUtils.isValidDhcpHostname(name), isTrue, reason: name);
    }
    for (final name in [
      '-abc',
      'abc-',
      'a.b',
      '中文',
      'a b',
      'a_',
      'a\n',
      List.filled(64, 'a').join(),
    ]) {
      expect(FormatUtils.isValidDhcpHostname(name), isFalse, reason: name);
    }
  });
  test(
    'new router status and local clock survive model construction and copying',
    () {
      const data = SystemSettingsData(routerLocalTime: '2027-01-01 08:00:00');
      expect(
        data.copyWith(hostname: 'test').routerLocalTime,
        data.routerLocalTime,
      );
      const svc = RouterService(
        name: 'fixture',
        enabled: true,
        running: false,
        statusKnown: false,
      );
      expect(svc.statusKnown, isFalse);
    },
  );
  test(
    'English translations use correct navigation verbs and network terms',
    () {
      final prior = appLanguage;
      appLanguage = const Locale('en');
      try {
        expect(tr('前往概览'), 'Go to overview');
        expect(tr('更多'), 'More');
        expect(tr('刷新'), 'Refresh');
        expect(tr('NTP 已启用'), 'NTP enabled');
      } finally {
        appLanguage = prior;
      }
    },
  );
}
