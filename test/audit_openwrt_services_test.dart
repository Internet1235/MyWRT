import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/package_version.dart';
import 'package:maofan_router/data/ubus_client.dart';
import 'package:maofan_router/data/ubus_openwrt_ext.dart';
import 'package:maofan_router/data/ubus_homeproxy_ext.dart';

Future<UbusClient> _connect(
  List<Object?> Function(String, Map<String, dynamic>) handler,
) async {
  final client = UbusClient(
    postOverride: (_, body) async {
      final json = jsonDecode(body) as Map;
      final p = json['params'] as List;
      final response = p[1] == 'session' && p[2] == 'login'
          ? [
              0,
              {'ubus_rpc_session': 'fixture'},
            ]
          : handler('${p[1]}.${p[2]}', Map<String, dynamic>.from(p[3] as Map));
      return jsonEncode({'id': json['id'], 'result': response});
    },
  );
  addTearDown(client.dispose);
  await client.login(
    baseUrl: 'http://fixture.invalid',
    username: 'root',
    password: 'fixture',
  );
  return client;
}

void main() {
  test('APK and OPKG version ordering use manager-specific semantics', () {
    const apk = PackageBackend.apk;
    const opkg = PackageBackend.opkg;
    for (final pair in [
      ('2.0-r0', '1.0-r0'),
      ('1.2-r10', '1.2-r2'),
      ('1.10', '1.9'),
      ('1.2', '1.2_rc1'),
      ('1.2_p2', '1.2'),
      ('1.2_beta', '1.2_alpha'),
      ('1.2_git2', '1.2_git1'),
      ('0.46.090-r1', '0.46.086-r1'),
    ]) {
      expect(
        comparePackageVersions(apk, pair.$1, pair.$2),
        greaterThan(0),
        reason: pair.toString(),
      );
      expect(comparePackageVersions(apk, pair.$2, pair.$1), lessThan(0));
    }
    expect(comparePackageVersions(apk, '1.02', '1.2'), lessThan(0));
    expect(
      comparePackageVersions(apk, '1.2~aaaa-r1', '1.2~bbbb-r1'),
      lessThan(0),
    );
    expect(comparePackageVersions(apk, 'broken-version', '1.2-r0'), isNull);
    for (final pair in [
      ('2:0.1-1', '1:999-99'),
      ('1.2-10', '1.2-2'),
      ('1.2', '1.2~rc1'),
      ('1.2+git', '1.2'),
      ('2026.1.2', '2026.1.1'),
    ]) {
      expect(
        comparePackageVersions(opkg, pair.$1, pair.$2),
        greaterThan(0),
        reason: pair.toString(),
      );
      expect(comparePackageVersions(opkg, pair.$2, pair.$1), lessThan(0));
    }
    expect(comparePackageVersions(opkg, '1.02-001', '1.2-1'), 0);
  });

  test(
    'APK listing does not upgrade to a lower feed and dedup keeps highest',
    () async {
      final client = await _connect((method, args) {
        if (method == 'luci.getFeatures') {
          return [
            0,
            {'apk': true},
          ];
        }
        if (method == 'file.exec' &&
            args['command'] == '/usr/libexec/package-manager-call') {
          final installed = (args['params'] as List).first == 'list-installed';
          final raw = installed
              ? [
                  {'name': 'stale', 'version': '2.0-r0'},
                  {'name': 'duplicate', 'version': '1.0-r0'},
                  {'name': 'release', 'version': '1.2'},
                ]
              : [
                  {'name': 'stale', 'version': '1.0-r0'},
                  {'name': 'duplicate', 'version': '3.0-r0'},
                  {'name': 'duplicate', 'version': '1.0-r0'},
                  {'name': 'release', 'version': '1.2_rc1'},
                ];
          return [
            0,
            {'code': 0, 'stdout': jsonEncode(raw), 'stderr': ''},
          ];
        }
        return [0, {}];
      });
      final result = await client.fetchRouterPackages();
      expect(result.backend, PackageBackend.apk);
      final pkgs = {for (final p in result.packages) p.name: p};
      expect(pkgs['stale']!.version, '2.0-r0');
      expect(pkgs['stale']!.upgradable, isFalse);
      expect(pkgs['duplicate']!.availableVersion, '3.0-r0');
      expect(pkgs['duplicate']!.upgradable, isTrue);
      expect(pkgs['release']!.upgradable, isFalse);
    },
  );

  test(
    'OPKG stanza list deduplicates by epoch/revision, not arrival order',
    () async {
      final client = await _connect((method, args) {
        if (method == 'file.stat' && args['path'] == '/bin/opkg') {
          return [
            0,
            {'size': 42},
          ];
        }
        if (method == 'file.read' || method == 'file.stat') return [4];
        if (method == 'file.exec' &&
            args['command'] == '/usr/libexec/package-manager-call') {
          final installed = (args['params'] as List).first == 'list-installed';
          return [
            0,
            {
              'code': 0,
              'stdout': installed ? 'Package: fixture\nVersion: 1:2.0-1\n\n' : 'Package: fixture\nVersion: 2:1.0-1\n\nPackage: fixture\nVersion: 1:10.0-10\n\n',
              'stderr': '',
            },
          ];
        }
        return [0, {}];
      });
      final result = await client.fetchRouterPackages();
      expect(result.backend, PackageBackend.opkg);
      expect(result.packages.single.version, '1:2.0-1');
      expect(result.packages.single.availableVersion, '2:1.0-1');
      expect(result.packages.single.upgradable, isTrue);
    },
  );

  test(
    'HomeProxy ACL denial, helper only and actual instances remain distinct',
    () async {
      var denied = true;
      var instances = <String, dynamic>{
        'helper': {'running': true},
      };
      final client = await _connect((method, args) {
        if (method == 'service.list') {
          return denied
              ? [6]
              : [
                  0,
                  {
                    'homeproxy': {'instances': instances},
                  },
                ];
        }
        if (method == 'uci.get') {
          return [
            0,
            {
              'values': {
                'config': {'main_node': 'nil'},
              },
            },
          ];
        }
        if (method == 'file.exec' || method == 'file.read') return [4];
        return [0, {}];
      });
      const services = [
        RouterService(name: 'homeproxy', enabled: true, running: true),
      ];
      var result = await client.fetchHomeProxySummary(services);
      expect(result.installed, isTrue);
      expect(result.running, isFalse);
      expect(result.statusKnown, isFalse);
      expect(HomeProxySummary.fromJson(result.toJson()).statusKnown, isFalse);

      denied = false;
      result = await client.fetchHomeProxySummary(services);
      expect(result.running, isFalse);
      expect(result.serverRunning, isFalse);
      expect(result.statusKnown, isTrue);

      instances = {
        'sing-box-s': {'running': true},
      };
      result = await client.fetchHomeProxySummary(services);
      expect(result.running, isFalse);
      expect(result.serverRunning, isTrue);
      expect(result.statusKnown, isTrue);

      instances = {
        'sing-box-c': {'running': true},
      };
      result = await client.fetchHomeProxySummary(services);
      expect(result.running, isTrue);
      expect(result.statusKnown, isTrue);
    },
  );

  test('system clock reads actual router local offset; permission denied is not phone local', () async {
    var date = '2027-07-01 08:00:00 -0400';
    var denied = false;
    final client = await _connect((method, args) {
      if (method == 'uci.get') {
        return [
          0,
          {
            'values': {
              'main': {
                '.type': 'system',
                'timezone': 'EST5EDT,M3.2.0,M11.1.0',
                'zonename': 'America/New_York',
              },
            },
          },
        ];
      }
      if (method == 'luci.getUnixtime') {
        return [
          0,
          {'result': 1814443200},
        ];
      }
      if (method == 'file.exec' && args['command'] == '/bin/date') {
        expect(args['params'], ['+%Y-%m-%d %H:%M:%S %z']);
        return denied
            ? [6]
            : [
                0,
                {'code': 0, 'stdout': date},
              ];
      }
      if (method == 'file.read') return [4];
      return [0, {}];
    });
    final summer = await client.fetchSystemSettings();
    expect(summer.routerLocalTime, date);
    expect(summer.zonename, 'America/New_York');
    date = '2027-01-01 08:00:00 -0500';
    expect((await client.fetchSystemSettings()).routerLocalTime, date);
    denied = true;
    final fallback = await client.fetchSystemSettings();
    expect(fallback.routerLocalTime, isNull);
    expect(fallback.localUnixTime, 1814443200);
  });

  test('system service list distinguishes helper, client/server cores and ACL state', () async {
    var denied = false;
    var serviceReads = 0;
    var instances = <String, dynamic>{
      'cleanup': {'running': true},
      'sing-box-c': {'running': false},
    };
    final client = await _connect((method, args) {
      if (method == 'rc.list') {
        return [
          0,
          {
            'homeproxy': {'enabled': true, 'running': true},
          },
        ];
      }
      if (method == 'service.list') {
        serviceReads++;
        return denied
            ? [6]
            : [
                0,
                {
                  'homeproxy': {'instances': instances},
                },
              ];
      }
      return [0, {}];
    });
    var service = (await client.fetchServices()).single;
    expect(service.enabled, true);
    expect(service.running, true); // lifecycle action retains real rc state
    expect(service.homeProxyStatus!.known, true);
    expect(service.homeProxyStatus!.clientRunning, false);
    expect(service.homeProxyStatus!.auxiliaryRunning, true);
    expect(service.statusDescription, contains('内核已停止'));
    expect(service.statusDescription, contains('辅助服务运行中'));
    final summary = await client.fetchHomeProxySummary([service]);
    expect(summary.running, false);
    expect(serviceReads, 1); // shared evidence, no duplicate service.list
    instances = {
      'sing-box-s': {'running': true},
    };
    service = (await client.fetchServices()).single;
    expect(service.statusDescription, contains('客户端内核已停止'));
    expect(service.statusDescription, contains('服务端内核运行中'));
    denied = true;
    service = (await client.fetchServices()).single;
    expect(service.statusDescription, contains('内核状态未知'));
    expect(service.statusDescription, isNot(contains('客户端内核运行中')));
    expect(service.running, true);
  });

  test(
    'APK database stanzas reset fields correctly and retain highest feeds',
    () async {
      final client = await _connect((method, args) {
        if (method == 'luci.getFeatures') {
          return [
            0,
            {'apk': true},
          ];
        }
        if (method == 'file.exec' &&
            args['command'] == '/usr/libexec/package-manager-call') {
          final installed = (args['params'] as List).first == 'list-installed';
          return [
            0,
            {
              'code': 0,
              'stdout': installed
                  ? 'P:alpha\nV:1.0-r1\nI:4096\nT:First package\n\n'
                        'P:beta\nV:3.0-r1\n'
                  : 'P:alpha\nV:2.0-r1\nS:123\n\n'
                        'P:alpha\nV:1.0-r0\n'
                        'P:beta\nV:2.0-r1\n',
            },
          ];
        }
        return [0, {}];
      });
      final result = await client.fetchRouterPackages();
      expect(result.backend, PackageBackend.apk);
      final alpha = result.packages.singleWhere((p) => p.name == 'alpha');
      final beta = result.packages.singleWhere((p) => p.name == 'beta');
      expect(alpha.sizeBytes, 4096);
      expect(alpha.description, 'First package');
      expect(alpha.availableVersion, '2.0-r1');
      expect(alpha.upgradable, true);
      expect(beta.sizeBytes, 0);
      expect(beta.description, '');
      expect(beta.upgradable, false);
    },
  );

  test(
    'Firewall redirect, rule and NAT writes commit then reload exactly once',
    () async {
      final calls = <(String, Map<String, dynamic>)>[];
      final client = await _connect((method, args) {
        if (method.startsWith('uci.') || method == 'rc.init') {
          calls.add((method, args));
        }
        return [0, {}];
      });
      await client.saveFirewallRedirect(
        const FirewallRedirect(section: '', name: 'add redirect'),
      );
      await client.saveFirewallRedirect(
        const FirewallRedirect(section: 'redirect1', name: 'edit redirect'),
      );
      await client.saveFirewallRule(
        const FirewallRule(section: '', name: 'add rule'),
      );
      await client.saveFirewallRule(
        const FirewallRule(section: 'rule1', name: 'edit rule'),
      );
      await client.saveFirewallNatRule(
        const FirewallNatRule(section: '', name: 'add nat'),
      );
      await client.saveFirewallNatRule(
        const FirewallNatRule(section: 'nat1', name: 'edit nat'),
      );
      expect(calls.length, 18);
      for (var i = 0; i < 6; i++) {
        final type = ['redirect', 'rule', 'nat'][i ~/ 2];
        final (method, args) = calls[i * 3];
        expect(method, i.isEven ? 'uci.add' : 'uci.set');
        expect(args['config'], 'firewall');
        expect(
          i.isEven ? args['type'] : args['section'],
          i.isEven ? type : '${type}1',
        );
        expect(calls[i * 3 + 1].$1, 'uci.commit');
        expect(calls[i * 3 + 1].$2, {'config': 'firewall'});
        expect(calls[i * 3 + 2].$1, 'rc.init');
        expect(calls[i * 3 + 2].$2, {'name': 'firewall', 'action': 'reload'});
      }
    },
  );
}
