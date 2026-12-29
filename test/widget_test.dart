import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/app_logger.dart';
import 'package:maofan_router/data/format_utils.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/local_traffic.dart';
import 'package:maofan_router/data/openclash_controller.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/data/security_utils.dart';
import 'package:maofan_router/data/ubus_client.dart';
import 'package:maofan_router/data/ubus_mtwifi_ext.dart';
import 'package:maofan_router/data/ubus_openwrt_ext.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/ui/app_icons.dart';
import 'package:maofan_router/ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/localizations.dart';
import 'package:maofan_router/ui/language.dart';
import 'package:maofan_router/ui/perf_utils.dart';
import 'package:maofan_router/ui/qr_code.dart';
import 'package:maofan_router/views/connections_view.dart';
import 'package:maofan_router/views/dashboard_view.dart';
import 'package:maofan_router/views/login_view.dart';
import 'package:maofan_router/views/settings_view.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

Map<String, dynamic> _sampleSnapshotJson() => {
  'time': 1765018800,
  'uptime': 259500,
  'board': {
    'model': 'OpenWrt Reference Router',
    'release': 'ImmortalWrt 24.10.2',
  },
  'wan': {
    'name': 'ppope',
    'role': 'wan',
    'bypass': false,
    'up': true,
    'device': 'pppoe-ppope',
    'proto': 'pppoe',
    'ip': '203.0.113.55',
    'gateway': '203.0.113.1',
    'gateway_latency_ms': 1.4,
    'dns': ['223.5.5.5', '119.29.29.29'],
    'ipv6_addr': '2001:db8:1234::1',
    'ipv6_prefix': '2001:db8:1234::/60',
    'online_count': 2,
    'total_count': 2,
    'multi': true,
  },
  'wans': [
    {
      'name': 'ppope',
      'label': 'PPOPE',
      'role': 'wan',
      'bypass': false,
      'up': true,
      'device': 'pppoe-ppope',
      'proto': 'pppoe',
      'metric': 0,
      'uptime': 86420,
      'ip': '203.0.113.55',
      'gateway': '203.0.113.1',
      'gateway_latency_ms': 1.4,
      'dns': ['223.5.5.5', '119.29.29.29'],
      'nat': {
        'type': 'open',
        'mapped_ip': '203.0.113.55',
        'mapped_port': 54321,
      },
    },
    {
      'name': 'modem',
      'label': 'MODEM',
      'role': 'wan',
      'bypass': false,
      'up': true,
      'device': 'wan',
      'proto': 'static',
      'metric': 100,
      'ip': '192.168.1.2',
    },
  ],
  'counters': {'rx': 9876543210, 'tx': 1234567890},
  'latest_rate': {'rx': 4521984.0, 'tx': 842100.0},
  'cpu': {'total': 2000, 'idle': 1600},
  'cpu_cores': 4,
  'cpu_freq_mhz': 1512,
  'cpu_percent': 18.5,
  'memory': {
    'total': 986710016,
    'free': 312000000,
    'shared': 12000000,
    'buffered': 42000000,
    'available': 520000000,
    'cached': 166000000,
  },
  'storage': {'btotal': 2097152, 'bavail': 1572864, 'frsize': 1024},
  'temperature': 56.2,
  'temperatures': {
    'cpu': 56.2,
    'wifi': 52.0,
    'wifi_details': [
      {'band': 'ath11k', 'temp': 52.0},
    ],
  },
  'features': {
    'offload': {'enabled': true, 'mode': 'hw', 'label': '硬件加速'},
    'congestion': {'enabled': true, 'algo': 'bbr', 'label': 'BBR 拥塞控制'},
    'fullcone': {'enabled': true, 'label': 'FullCone NAT'},
  },
  'connections': {'count': 412, 'max': 16384},
  'radios': [
    {
      'device': 'phy0-ap0',
      'ssid': '814-5G',
      'band': '5 GHz',
      'channel': 149,
      'frequency': 5745,
      'htmode': 'HE80',
      'encryption': 'WPA2/WPA3',
      'clients': 6,
    },
    {
      'device': 'phy2-ap0',
      'ssid': '814-Gaming',
      'band': '5 GHz',
      'channel': 48,
      'frequency': 5240,
      'htmode': 'HE160',
      'encryption': 'WPA2/WPA3',
      'clients': 10,
    },
    {
      'device': 'phy1-ap0',
      'ssid': '814',
      'band': '2.4 GHz',
      'channel': 6,
      'frequency': 2437,
      'htmode': 'HE20',
      'encryption': 'WPA2',
      'clients': 2,
    },
  ],
  'clients': [
    {
      'mac': 'aa:bb:cc:dd:ee:01',
      'name': 'iPhone 16 Pro',
      'hostname': 'iPhone',
      'ip': '10.0.0.101',
      'state': 'REACHABLE',
      'online': true,
      'access': 'Wi-Fi · 5 GHz',
      'signal': -52,
      'wireless': {
        'band': '5 GHz',
        'signal': -52,
        'noise': -95,
        'connected_time': 7240,
        'wifi_gen': 'Wi-Fi 6',
        'mhz': 80,
        'nss': 2,
        'rx_rate': 1201.0,
        'tx_rate': 1201.0,
      },
      'dhcp_static': true,
      'conns': 34,
    },
    {
      'mac': 'aa:bb:cc:dd:ee:02',
      'name': 'Alpha-MacBook',
      'hostname': 'Alpha-MacBook',
      'ip': '10.0.0.12',
      'state': 'REACHABLE',
      'online': true,
      'access': '有线',
      'dhcp_static': false,
      'conns': 88,
    },
  ],
  'offline_clients': [
    {
      'mac': 'aa:bb:cc:dd:ee:03',
      'name': 'PS5',
      'hostname': 'PS5',
      'ip': '10.0.0.120',
      'state': 'OFFLINE',
      'online': false,
      'last_seen': 1765010000,
      'access': '历史记录',
    },
  ],
  'traffic_stats': {
    'dates': [
      '2026-12-01',
      '2026-12-02',
      '2026-12-03',
      '2026-12-04',
      '2026-12-05',
      '2026-12-06',
      '2026-12-07',
    ],
    'daily': [
      [1000000000, 200000000],
      [1500000000, 300000000],
      [800000000, 150000000],
      [2200000000, 500000000],
      [1900000000, 410000000],
      [2500000000, 620000000],
      [1400000000, 310000000],
    ],
    'hourly': List.generate(
      24,
      (i) => [(i + 1) * 40000000, (i + 1) * 9000000],
    ),
    'current_hour': 19,
  },
  'accounting': {
    'available': true,
    'source': 'conntrack',
    'period': '近 7 天',
    'interval': 30,
    'totals': {
      'aa:bb:cc:dd:ee:01': {'rx': 4500000000, 'tx': 800000000},
      'aa:bb:cc:dd:ee:02': {'rx': 8000000000, 'tx': 900000000},
    },
    'today': {
      'aa:bb:cc:dd:ee:01': {'rx': 650000000, 'tx': 120000000},
      'aa:bb:cc:dd:ee:02': {'rx': 200000000, 'tx': 40000000},
    },
    'daily': {
      'dates': [
        '2026-12-01',
        '2026-12-02',
        '2026-12-03',
        '2026-12-04',
        '2026-12-05',
        '2026-12-06',
        '2026-12-07',
      ],
      'by_mac': {
        'aa:bb:cc:dd:ee:01': [
          [500000000, 100000000],
          [600000000, 110000000],
          [700000000, 120000000],
          [800000000, 130000000],
          [600000000, 110000000],
          [650000000, 110000000],
          [650000000, 120000000],
        ],
      },
    },
    'rates': {
      'aa:bb:cc:dd:ee:01': {
        'rx': 1520000.0,
        'tx': 220000.0,
        'h': [
          [400000.0, 50000.0],
          [900000.0, 120000.0],
          [1520000.0, 220000.0],
        ],
      },
      'aa:bb:cc:dd:ee:02': {
        'rx': 120000.0,
        'tx': 30000.0,
        'h': [],
      },
    },
  },
  'collector': {'running': true, 'interval': 3, 'samples': 240},
  'ports': [
    {
      'name': 'wan',
      'label': 'PPOPE',
      'role': 'wan',
      'media': 'rj45',
      'up': true,
      'speed': 1000,
    },
    {
      'name': 'lan1',
      'label': 'LAN1',
      'role': 'lan',
      'media': 'rj45',
      'up': true,
      'speed': 2500,
    },
    {
      'name': 'lan2',
      'label': 'LAN2',
      'role': 'lan',
      'media': 'rj45',
      'up': false,
    },
  ],
  'usb_ports': [
    {
      'name': 'usb1',
      'label': 'USB 3.0',
      'role': 'usb',
      'media': 'usb',
      'up': false,
    },
  ],
  'nat': {'type': 'open', 'mapped_ip': '203.0.113.55', 'mapped_port': 54321},
  'nat_running': false,
  'settings': {
    'wan': 'auto',
    'nav_layout': 'side',
    'temp_layout': 'grid',
    'brand_title': '',
    'wallpaper_mode': 'bing',
    'update_check': true,
    'interfaces': [
      {
        'name': 'ppope',
        'up': true,
        'proto': 'pppoe',
        'device': 'pppoe-ppope',
      },
    ],
  },
  'history': {
    'interval': 3,
    'wan': [
      [1765018791, 1200000.0, 200000.0],
      [1765018794, 2400000.0, 350000.0],
      [1765018797, 3800000.0, 620000.0],
      [1765018800, 4521984.0, 842100.0],
    ],
  },
};

UbusClient _buildMockClient({
  bool expireOnce = false,
  bool denyWirelessStatus = true,
}) {
  var loginCount = 0;
  var snapshotCalls = 0;
  return UbusClient(
    postOverride: (uri, body) async {
      final req = jsonDecode(body) as Map<String, dynamic>;
      final params = req['params'] as List<dynamic>;
      final obj = params[1] as String;
      final method = params[2] as String;
      final args = params.length >= 4 && params[3] is Map
          ? Map<String, dynamic>.from(params[3] as Map)
          : const <String, dynamic>{};
      final id = req['id'];

      Map<String, dynamic> ok(Object payload) => {
        'jsonrpc': '2.0',
        'id': id,
        'result': [0, payload],
      };

      if (uri.host == '192.0.2.1') {
        throw const UbusException('连接路由器超时，请检查局域网连接与地址');
      }
      if (obj == 'session' && method == 'login') {
        loginCount++;
        return jsonEncode(
          ok({
            'ubus_rpc_session': 'sid-$loginCount',
            'acls': {
              'ubus': {'maofan': ['snapshot']},
            },
          }),
        );
      }
      if (obj == 'maofan' && method == 'snapshot') {
        snapshotCalls++;
        if (expireOnce && snapshotCalls == 1) {
          return jsonEncode({
            'jsonrpc': '2.0',
            'id': id,
            'result': [6],
          });
        }
        return jsonEncode(ok(_sampleSnapshotJson()));
      }
      if (obj == 'maofan' && method == 'connections') {
        return jsonEncode(
          ok({
            'time': 1765018800,
            'summary': {
              'total': 412,
              'max': 16384,
              'tcp': 300,
              'tcp_established': 260,
              'tcp_closing': 12,
              'udp': 108,
              'udp_assured': 80,
              'other': 4,
            },
            'devices': [
              {
                'key': 'aa:bb:cc:dd:ee:01',
                'ip': '10.0.0.101',
                'mac': 'aa:bb:cc:dd:ee:01',
                'name': 'iPhone 16 Pro',
                'count': 34,
                'tcp': 24,
                'udp': 10,
              },
            ],
            'matched': 1,
            'limit': 120,
            'entries': [
              {
                'proto': 'tcp',
                'state': 'ESTABLISHED',
                'state_group': 'established',
                'src_ip': '10.0.0.101',
                'src_port': 51234,
                'dst_ip': '142.250.72.46',
                'dst_port': 443,
                'service': 'HTTPS',
                'device_name': 'iPhone 16 Pro',
                'timeout': 3600,
                'bytes': 1250000,
                'packets': 940,
              },
            ],
          }),
        );
      }
      if (obj == 'uci' && method == 'get') {
        final cfg = args['config'];
        if (cfg == 'wireless') {
          return jsonEncode(
            ok({
              'values': {
                'radio0': {
                  '.type': 'wifi-device',
                  'band': '5g',
                  'channel': '149',
                  'htmode': 'HE80',
                  'country': 'US',
                  'txpower': '24',
                },
                'radio1': {
                  '.type': 'wifi-device',
                  'band': '2g',
                  'channel': '6',
                  'htmode': 'HE20',
                },
                'radio2': {
                  '.type': 'wifi-device',
                  'band': '5g',
                  'channel': '48',
                  'htmode': 'HE160',
                },
                'wifinet0': {
                  '.type': 'wifi-iface',
                  'device': 'radio0',
                  'ssid': '814-5G',
                  'encryption': 'sae-mixed',
                  'key': 'testpass1234',
                },
                'wifinet1': {
                  '.type': 'wifi-iface',
                  'device': 'radio1',
                  'ssid': '814',
                  'encryption': 'psk2',
                  'key': 'testpass1234',
                },
                'wifinet2': {
                  '.type': 'wifi-iface',
                  'device': 'radio2',
                  'ssid': '814-Gaming',
                  'encryption': 'sae-mixed',
                  'key': 'testpass1234',
                },
              },
            }),
          );
        }
        if (cfg == 'network') {
          return jsonEncode(
            ok({
              'values': {
                'ppope': {
                  '.type': 'interface',
                  'proto': 'pppoe',
                  'device': 'wan',
                  'username': 'broadband01',
                  'peerdns': '0',
                  'dns': ['223.5.5.5', '119.29.29.29'],
                  'mtu': '1492',
                },
                'lan': {
                  '.type': 'interface',
                  'proto': 'static',
                  'device': 'br-lan',
                  'ipaddr': '10.0.0.1',
                  'netmask': '255.255.255.0',
                },
              },
            }),
          );
        }
        if (cfg == 'upnpd') {
          return jsonEncode(
            ok({
              'values': {
                'config': {
                  '.type': 'upnpd',
                  'enabled': '1',
                  'enable_upnp': '1',
                  'enable_natpmp': '1',
                  'secure_mode': '1',
                  'igdv1': '0',
                  'download': '2048',
                  'upload': '1024',
                  'external_iface': 'ppope',
                  'internal_iface': 'lan',
                  'port': '5000',
                  'clean_ruleset_threshold': '20',
                  'clean_ruleset_interval': '600',
                },
                'cfg02a1b2': {
                  '.type': 'perm_rule',
                  'action': 'allow',
                  'ext_ports': '1024-65535',
                  'int_addr': '10.0.0.0/24',
                  'int_ports': '1024-65535',
                  'comment': 'Allow LAN',
                },
              },
            }),
          );
        }
        if (cfg == 'openclash') {
          return jsonEncode(
            ok({
              'values': {
                'en_mode': 'fake-ip-tun',
                'cn_port': '9090',
                'enable_meta_core': '1',
                'config_path': '/etc/openclash/config/main.yaml',
              },
            }),
          );
        }
        if (cfg == 'samba4') {
          return jsonEncode(
            ok({
              'values': {
                'cfg01': {
                  '.type': 'samba',
                  'workgroup': 'WORKGROUP',
                  'description': 'MyWRT NAS',
                  'interface': 'lan',
                  'allow_legacy_protocols': '0',
                },
                'share01': {
                  '.type': 'sambashare',
                  'name': 'NAS',
                  'path': '/mnt/sda1',
                  'read_only': 'no',
                  'guest_ok': 'yes',
                  'browseable': 'yes',
                },
              },
            }),
          );
        }
      }
      if ((obj == 'network.wireless' && method == 'status') ||
          (obj == 'luci-rpc' && method == 'getWirelessDevices')) {
        if (denyWirelessStatus) {
          return jsonEncode({
            'jsonrpc': '2.0',
            'id': id,
            'result': [6],
          });
        }
      }
      if (obj == 'network.interface' && method == 'dump') {
        return jsonEncode(
          ok({
            'interface': [
              {
                'interface': 'ppope',
                'proto': 'pppoe',
                'up': true,
                'l3_device': 'pppoe-ppope',
                'uptime': 86420,
                'ipv4-address': [
                  {'address': '203.0.113.55', 'mask': 32},
                ],
              },
              {
                'interface': 'lan',
                'proto': 'static',
                'up': true,
                'l3_device': 'br-lan',
                'ipv4-address': [
                  {'address': '10.0.0.1', 'mask': 24},
                ],
              },
            ],
          }),
        );
      }
      if (obj == 'luci.upnp' && method == 'get_status') {
        return jsonEncode(
          ok({
            'rules': [
              {
                'num': 1,
                'proto': 'UDP',
                'extport': 3074,
                'intaddr': '10.0.0.120',
                'intport': 3074,
                'descr': 'PS5 Online',
                'bytes': 512000,
              },
            ],
          }),
        );
      }
      if (obj == 'rc' && method == 'list') {
        return jsonEncode(
          ok({
            'openclash': {'enabled': true, 'running': true, 'start': 99},
            'samba4': {'enabled': true, 'running': true, 'start': 60},
            'maofan-collector': {'enabled': true, 'running': true, 'start': 95},
            'homeproxy': {'enabled': true, 'running': false, 'start': 99},
          }),
        );
      }
      if (obj == 'log' && method == 'read') {
        return jsonEncode(
          ok({
            'log': [
              {
                'time': 1765018799,
                'facility': 'daemon',
                'priority': 'info',
                'text': 'dnsmasq-dhcp[1234]: DHCPACK(br-lan) 10.0.0.101',
              },
            ],
          }),
        );
      }
      if (obj == 'luci' && method == 'getRealtimeStats') {
        final mode = args['mode'];
        if (mode == 'load') {
          return jsonEncode(
            ok({
              'result': [
                [1765018790, 24, 31, 19],
                [1765018795, 28, 32, 20],
              ],
            }),
          );
        }
        if (mode == 'interface') {
          return jsonEncode(
            ok({
              'result': [
                [1765018790, 1000000, 1000, 500000, 800],
                [1765018795, 2200000, 2100, 900000, 1200],
              ],
            }),
          );
        }
        if (mode == 'wireless') {
          return jsonEncode(
            ok({
              'result': [
                [1765018790, 866000, -48, -92],
                [1765018795, 1201000, -46, -92],
              ],
            }),
          );
        }
        if (mode == 'conntrack') {
          return jsonEncode(
            ok({
              'result': [
                [1765018790, 40, 110, 8],
                [1765018795, 42, 118, 9],
              ],
            }),
          );
        }
      }
      if (obj == 'luci' && method == 'getMountPoints') {
        return jsonEncode(
          ok({
            'result': [
              {
                'mount': '/overlay',
                'device': 'overlayfs:/overlay',
                'size': 268435456,
                'free': 201326592,
              },
            ],
          }),
        );
      }
      if (obj == 'luci' && method == 'getUnixtime') {
        return jsonEncode(ok({'result': 1765018800}));
      }
      if (obj == 'luci' && method == 'getTimezones') {
        return jsonEncode(
          ok({
            'result': {'Asia/Shanghai': 'CST-8', 'UTC': 'UTC'},
          }),
        );
      }
      if (obj == 'luci' && method == 'getFeatures') {
        return jsonEncode(ok({'apk': true}));
      }
      if (obj == 'luci' && method == 'getLEDs') {
        return jsonEncode(ok({}));
      }
      if (obj == 'file' && method == 'exec') {
        final cmd = args['command']?.toString() ?? '';
        final execArgs = asList(args['params']);
        if (cmd.contains('package-manager-call')) {
          final sub = execArgs.isNotEmpty ? execArgs.first.toString() : '';
          if (sub == 'list-installed') {
            return jsonEncode(
              ok({
                'code': 0,
                'stdout': 'luci-app-firewall - 25.001 - OpenWrt Firewall UI\n',
                'stderr': '',
              }),
            );
          }
          if (sub == 'list-available') {
            return jsonEncode(
              ok({
                'code': 0,
                'stdout':
                    'luci-app-firewall - 25.002 - OpenWrt Firewall UI\nhtop - 3.3.0 - Interactive process viewer\n',
                'stderr': '',
              }),
            );
          }
        }
        if (cmd.contains('sysupgrade')) {
          return jsonEncode(
            ok({'code': 0, 'stdout': '/etc/config/network\n/etc/config/firewall\n', 'stderr': ''}),
          );
        }
        return jsonEncode(ok({'code': 0, 'stdout': '', 'stderr': ''}));
      }
      if (obj == 'file' && method == 'read') {
        final p = args['path']?.toString() ?? '';
        if (p == '/etc/openclash/openclash_version') {
          return jsonEncode(ok({'data': 'v0.46.086-beta\n'}));
        }
        if (p == '/etc/apk/repositories') {
          return jsonEncode(ok({'data': 'https://downloads.immortalwrt.org/snapshots\n'}));
        }
        if (p == '/etc/dropbear/authorized_keys') {
          return jsonEncode(ok({'data': 'ssh-ed25519 AAAAtest mywrt@phone\n'}));
        }
        if (p == '/etc/crontabs/root') {
          return jsonEncode(ok({'data': '0 4 * * * sleep 5 && reboot\n'}));
        }
        return jsonEncode(ok({'data': ''}));
      }
      if (obj == 'uci' && method == 'get' && args['config'] == 'firewall') {
        return jsonEncode(
          ok({
            'values': {
              'cfg01': {
                '.type': 'defaults',
                'syn_flood': '1',
                'input': 'ACCEPT',
                'output': 'ACCEPT',
                'forward': 'REJECT',
              },
              'cfg02': {
                '.type': 'zone',
                'name': 'lan',
                'input': 'ACCEPT',
                'output': 'ACCEPT',
                'forward': 'ACCEPT',
                'network': ['lan'],
              },
              'cfg03': {
                '.type': 'zone',
                'name': 'wan',
                'input': 'REJECT',
                'output': 'ACCEPT',
                'forward': 'REJECT',
                'masq': '1',
                'mtu_fix': '1',
                'network': ['wan'],
              },
            },
          }),
        );
      }
      if (obj == 'uci' && method == 'get' && args['config'] == 'system') {
        return jsonEncode(
          ok({
            'values': {
              'cfg01': {
                '.type': 'system',
                'hostname': 'MyWRT-Test',
                'zonename': 'Asia/Shanghai',
                'timezone': 'CST-8',
                'log_size': '64',
              },
              'ntp': {
                '.type': 'timeserver',
                'enabled': '1',
                'server': ['ntp.aliyun.com'],
              },
            },
          }),
        );
      }
      if (obj == 'uci' && method == 'get' && args['config'] == 'dropbear') {
        return jsonEncode(
          ok({
            'values': {
              'cfg01': {
                '.type': 'dropbear',
                'Port': '22',
                'PasswordAuth': 'on',
                'RootPasswordAuth': 'on',
              },
            },
          }),
        );
      }
      if (obj == 'uci' && method == 'get' && args['config'] == 'autoreboot') {
        return jsonEncode(
          ok({
            'values': {
              'cfg01': {
                '.type': 'login',
                'enable': '1',
                'week': '0',
                'hour': '4',
                'minute': '30',
              },
            },
          }),
        );
      }
      return jsonEncode(ok({}));
    },
  );
}

void main() {
  group('mtwifi wireless compatibility', () {
    Map<String, dynamic> fixture() => {
      'installed': true,
      'devices': [
        {
          'devname': 'MT7615.1.1',
          'config': {
            'WirelessMode': '9',
            'Channel': '0',
            'HT_BW': '1',
            'VHT_BW': '0',
            'CountryCode': 'CN',
            'TxPower': '100',
            'SSID1': 'Shared',
            'WPAPSK1': 'secret24',
            'AuthMode': 'WPA2PSK',
            'EncrypType': 'AES',
            'HideSSID': '0',
          },
          'vifs': [
            {'vifname': 'ra0', 'vifidx': 1, 'state': 'up'},
          ],
        },
        {
          'devname': 'MT7615.1.2',
          'config': {
            'WirelessMode': '14',
            'Channel': '149',
            'HT_BW': '1',
            'VHT_BW': '1',
            'CountryCode': 'CN',
            'TxPower': '75',
            'SSID1': 'Shared',
            'SSID2': 'Guest',
            'SSID3': 'Legacy',
            'WPAPSK1': 'secret5g',
            'WPAPSK2': 'guestsecret',
            'AuthMode': 'WPA2PSK;WPAPSKWPA2PSK;SHARED',
            'EncrypType': 'AES;TKIPAES;WEP',
            'HideSSID': '0;;1',
          },
          'vifs': [
            {'vifname': 'rai0', 'vifidx': 1, 'state': 'up'},
            {'vifname': 'rai1', 'vifidx': 2, 'state': 'up'},
            {'vifname': 'rai2', 'vifidx': 3, 'state': 'down'},
          ],
        },
      ],
    };

    UbusClient mockClient(
      List<Map<String, dynamic>> requests, {
      bool uciAvailable = false,
      bool installed = true,
      int execCode = 0,
      Map<String, dynamic>? wirelessValues,
      Map<String, dynamic>? mtwifiResponse,
      Map<String, dynamic>? snapshotPayload,
      Map<String, int>? assocCounts,
      int assocStatus = 0,
    }) => UbusClient(
      postOverride: (_, body) async {
        final request = asMap(jsonDecode(body));
        final params = asList(request['params']);
        final object = params[1];
        final method = params[2];
        final args = asMap(params[3]);
        requests.add({'object': object, 'method': method, 'args': args});
        Object payload = <String, dynamic>{};
        var status = 0;
        if (object == 'session' && method == 'login') {
          payload = {'ubus_rpc_session': 'test-mtwifi'};
        } else if (object == 'maofan' && method == 'snapshot') {
          payload = snapshotPayload ?? <String, dynamic>{};
        } else if (object == 'uci' && method == 'get') {
          if (uciAvailable) {
            payload = {
              'values': wirelessValues ?? {
                'radio0': {'.type': 'wifi-device', 'band': '5g'},
                'default_radio0': {
                  '.type': 'wifi-iface',
                  'device': 'radio0',
                  'ssid': 'Native',
                },
              },
            };
          } else {
            status = 4;
          }
        } else if (object == 'file' && method == 'exec') {
          final script = asList(args['params']).last.toString();
          payload = {
            'code': execCode,
            'stdout': jsonEncode(script.contains('devices=result')
              ? installed ? mtwifiResponse ?? fixture() : {'installed': false}
                : {'installed': installed, 'ok': true}),
          };
        } else if (object == 'iwinfo' && method == 'assoclist') {
          status = assocStatus;
          final count = assocCounts?[asStr(args['device'])] ?? 0;
          payload = {
            'results': List.generate(count, (index) => {'mac': '00:00:00:00:00:$index'}),
          };
        }
        return jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'result': [status, if (status == 0) payload],
        });
      },
    );

    Future<void> login(UbusClient client) => client.login(
      baseUrl: '192.0.2.1',
      username: 'root',
      password: 'test',
    );

    Map<String, dynamic> inputFor(Map<String, dynamic> request) {
      final script = asList(asMap(request['args'])['params']).last.toString();
      final encoded = RegExp(r'local input = json.parse\("([^\"]*)"\)')
          .firstMatch(script)!.group(1)!;
      final bytes = RegExp(r'\\(\d{3})').allMatches(encoded)
          .map((match) => int.parse(match.group(1)!)).toList();
      return asMap(jsonDecode(utf8.decode(bytes)));
    }

    test('parses DBDC profiles, BSS tokens, states and live client counts', () {
      final radios = [
        RadioSummary.fromJson({
          'device': 'ra0', 'ssid': 'Shared', 'band': '2.4 GHz', 'clients': 2,
        }),
        RadioSummary.fromJson({
          'device': 'rai0', 'ssid': 'Shared', 'band': '5 GHz', 'clients': 7,
        }),
      ];
      final items = UbusMtwifiExtensions.parseMtwifiConfigs(fixture(), radios);
      final byIfname = {for (final item in items) item.liveIfname: item};
      expect(items.length, 4);
      expect(byIfname['ra0']!.band, '2.4 GHz');
      expect(byIfname['ra0']!.channel, 'auto');
      expect(byIfname['ra0']!.liveClients, 2);
      expect(byIfname['rai0']!.liveClients, 7);
      expect(byIfname['rai0']!.htmode, 'VHT80');
      expect(byIfname['rai1']!.key, 'guestsecret');
      expect(byIfname['rai1']!.hidden, isFalse);
      expect(byIfname['rai1']!.encryption, 'psk-mixed+tkip+ccmp');
      expect(byIfname['rai2']!.hidden, isTrue);
      expect(byIfname['rai2']!.disabled, isTrue);
      expect(byIfname['rai2']!.encryption, 'mtwifi:SHARED/WEP');
      expect(items.every((item) => item.isMtwifi), isTrue);
      expect(items.first.copyWithLive(liveClients: 3).txpowerUnit, '%');
    });

    test('loads mtwifi when UCI wireless does not exist', () async {
      final requests = <Map<String, dynamic>>[];
      final client = mockClient(requests);
      addTearDown(client.dispose);
      await login(client);
      final items = await client.fetchWifiConfigs(const []);
      expect(items.length, 4);
      expect(items.every((item) => item.isMtwifi), isTrue);
      expect(requests.where((request) => request['object'] == 'file').length, 1);
    });

    test('enriches an empty snapshot with mtwifi radios and client counts', () async {
      final requests = <Map<String, dynamic>>[];
      final client = mockClient(
        requests,
        uciAvailable: true,
        wirelessValues: {
          'mtk_radio': {'.type': 'wifi-device', 'type': 'mtwifi'},
        },
        snapshotPayload: {
          'time': 1765018800,
          'uptime': 86400,
          'board': {'model': 'MTK Router'},
          'radios': <dynamic>[],
        },
        assocCounts: {'ra0': 2, 'rai0': 3, 'rai1': 1},
      );
      addTearDown(client.dispose);
      await login(client);

      final result = await client.fetchSnapshotWithRaw();

      expect(result.snapshot.radios.length, 3);
      expect({for (final radio in result.snapshot.radios) radio.device: radio.band}, {
        'ra0': '2.4 GHz', 'rai0': '5 GHz', 'rai1': '5 GHz',
      });
      expect(
        result.snapshot.radios.fold<int>(0, (sum, radio) => sum + radio.clients),
        6,
      );
      expect(result.raw['radios'], hasLength(3));
      expect(requests.where((request) => request['object'] == 'iwinfo'), hasLength(3));
    });

    test('uses mtwifi station counts without UCI wireless or ubus iwinfo', () async {
      final requests = <Map<String, dynamic>>[];
      final response = fixture();
      for (final device in asList(response['devices'])) {
        for (final vif in asList(asMap(device)['vifs'])) {
          vif['clients'] = const {'ra0': 2, 'rai0': 3, 'rai1': 0}[vif['vifname']];
        }
      }
      final client = mockClient(
        requests,
        snapshotPayload: {'board': {'model': 'MTK Router'}, 'radios': []},
        mtwifiResponse: response,
        assocStatus: 4,
      );
      addTearDown(client.dispose);
      await login(client);

      final result = await client.fetchSnapshotWithRaw();
      expect({for (final radio in result.snapshot.radios) radio.device: radio.clients}, {
        'ra0': 2, 'rai0': 3, 'rai1': 0,
      });
      expect(jsonEncode(result.raw), isNot(contains('secret24')));
      final items = await client.fetchWifiConfigs(result.snapshot.radios);
      expect(items.singleWhere((item) => item.liveIfname == 'rai0').liveClients, 3);
      expect(requests.where((request) => request['object'] == 'iwinfo'), isEmpty);
    });

    test('preserves leading and trailing spaces in SSIDs and keys', () {
      final response = fixture();
      final devices = asList(response['devices']);
      final device = asMap(devices.first);
      final config = asMap(device['config']);
      config['SSID1'] = ' Shared ';
      config['WPAPSK1'] = ' secret24 ';
      device['config'] = config;
      devices[0] = device;
      final items = UbusMtwifiExtensions.parseMtwifiConfigs(response, const []);
      final item = items.firstWhere((item) => item.liveIfname == 'ra0');
      expect(item.ssid, ' Shared ');
      expect(item.key, ' secret24 ');
    });

    test('merges native UCI with current and legacy mtwifi markers', () async {
      for (final marker in [
        {'type': 'mtwifi'},
        {'type': 'mt_wifi'},
        {'type': 'MT7615.1.2'},
        {'vendor': 'ralink'},
      ]) {
        final requests = <Map<String, dynamic>>[];
        final client = mockClient(requests, uciAvailable: true,
          wirelessValues: {
            'radio0': {'.type': 'wifi-device', 'type': 'mac80211', 'band': '5g'},
            'default_radio0': {
              '.type': 'wifi-iface', 'device': 'radio0', 'ssid': 'Native',
            },
            'mtk_radio': {'.type': 'wifi-device', ...marker},
            'mtk_iface': {
              '.type': 'wifi-iface', 'device': 'mtk_radio', 'ssid': 'Stale UCI',
            },
          },
        );
        addTearDown(client.dispose);
        await login(client);
        final items = await client.fetchWifiConfigs(const []);
        expect(items.length, 5);
        expect(items.where((item) => item.isMtwifi).length, 4);
        expect(items.where((item) => !item.isMtwifi).single.ssid, 'Native');
        expect(items.any((item) => item.ssid == 'Stale UCI'), isFalse);
        expect(requests.where((request) => request['object'] == 'file').length, 1);
      }
    });

    test('detects every vendor interface prefix without matching native radios', () async {
      for (final prefix in ['ra', 'rai', 'rax', 'rae', 'ray', 'raz']) {
        final requests = <Map<String, dynamic>>[];
        final client = mockClient(requests, uciAvailable: true);
        addTearDown(client.dispose);
        await login(client);
        final items = await client.fetchWifiConfigs([
          RadioSummary.fromJson({'device': '${prefix}0', 'ssid': 'Shared'}),
        ]);
        expect(items.where((item) => item.isMtwifi).length, 4);
        expect(requests.any((request) => request['object'] == 'file'), isTrue);
      }
      for (final ifname in ['phy0-ap0', 'wlan0', 'radio0', 'br-lan', 'ra0;reboot']) {
        expect(UbusClient.isMtwifiWirelessDevice(ifname), isFalse);
      }
    });

    test('keeps native entries when mtwifi has no devices', () async {
      final client = mockClient([], uciAvailable: true,
        wirelessValues: {
          'radio0': {'.type': 'wifi-device', 'type': 'mtwifi'},
          'default_radio0': {
            '.type': 'wifi-iface', 'device': 'radio0', 'ssid': 'Native',
          },
        },
        mtwifiResponse: {'installed': true, 'devices': <dynamic>[]},
      );
      addTearDown(client.dispose);
      await login(client);
      expect((await client.fetchWifiConfigs(const [])).single.ssid, 'Native');
    });

    test('20 MHz overrides stale VHT width and unknown ciphers are preserved', () {
      final response = fixture();
      final device = asMap(asList(response['devices'])[1]);
      final config = asMap(device['config']);
      config['HT_BW'] = '0';
      config['VHT_BW'] = '2';
      config['EncrypType'] = 'AES;VENDOR;WEP';
      device['config'] = config;
      asList(response['devices'])[1] = device;
      final items = UbusMtwifiExtensions.parseMtwifiConfigs(response, const []);
      expect(items.firstWhere((item) => item.liveIfname == 'rai0').htmode, 'VHT20');
      expect(items.firstWhere((item) => item.liveIfname == 'rai1').encryption,
          'mtwifi:WPAPSKWPA2PSK/VENDOR');
    });

    test('preserves native UCI path and reports failed mtwifi probes', () async {
      final requests = <Map<String, dynamic>>[];
      final native = mockClient(requests, uciAvailable: true);
      addTearDown(native.dispose);
      await login(native);
      final items = await native.fetchWifiConfigs(const []);
      expect(items.single.backend, WifiConfigBackend.uci);
      expect(items.single.txpowerUnit, 'dBm');
      expect(requests.any((request) => request['object'] == 'file'), isFalse);

      for (final client in [
        mockClient([], installed: false),
        mockClient([], execCode: 1),
      ]) {
        addTearDown(client.dispose);
        await login(client);
        await expectLater(client.fetchWifiConfigs(const []),
            throwsA(isA<UbusException>()));
      }
    });

    test('toggle and save only execute mtwifi, with data-safe UTF-8 input', () async {
      final requests = <Map<String, dynamic>>[];
      final client = mockClient(requests);
      addTearDown(client.dispose);
      await login(client);
      requests.clear();
      await client.toggleWifiInterface('mtwifi:MT7615.1.2:rai1', true);
      expect(inputFor(requests.single)['disabled'], isTrue);
      requests.clear();
      const ssid = '\u65e0\u7ebf\u7f51\u7edc \'\$(echo test)';
      await client.saveWifiConfig(
        ifaceSection: 'mtwifi:MT7615.1.2:rai1',
        deviceSection: 'MT7615.1.2',
        ssid: ssid,
        key: 'testsecret',
        encryption: 'psk2',
        disabled: false,
        hidden: true,
        channel: 'auto',
        htmode: 'VHT80',
        country: 'CN',
        txpower: '75',
      );
      expect(requests.single['object'], 'file');
      final input = inputFor(requests.single);
      expect(input['ssid'], ssid);
      expect(input['ifname'], 'rai1');
      expect(input['auth'], 'WPA2PSK');
      expect(input['channel'], '0');
      expect(input['width'], '80');
      expect(input['txpower'], '75');
    });

    test('rejects profile injection and invalid targets before execution', () async {
      final requests = <Map<String, dynamic>>[];
      final client = mockClient(requests);
      addTearDown(client.dispose);
      await login(client);
      requests.clear();
      await expectLater(
        client.toggleWifiInterface('mtwifi:MT7615.1.2:rai0;reboot', false),
        throwsA(isA<UbusException>()),
      );
      await expectLater(client.saveWifiConfig(
        ifaceSection: 'mtwifi:MT7615.1.2:rai1',
        deviceSection: 'MT7615.1.2',
        ssid: 'guest\nAuthMode=OPEN',
        key: 'testsecret', encryption: 'psk2', disabled: false, hidden: false,
        channel: '149', htmode: 'VHT80', country: 'CN', txpower: '75',
      ), throwsA(isA<UbusException>()));
      expect(requests, isEmpty);
    });
  });

  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
    dispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(dispatcher.clearLocalesTestValue);
  });
  test('Language follows script and region and preserves user strings', () {
    expect(resolveLanguage('system', const [Locale('zh', 'HK')]), const Locale('zh', 'TW'));
    expect(resolveLanguage('system', const [Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')]), const Locale('zh', 'TW'));
    expect(resolveLanguage('ja', const [Locale('en')]), const Locale('ja'));
    final previous = appLanguage;
    addTearDown(() => appLanguage = previous);
    appLanguage = const Locale('en');
    expect(tr('已连 {0} 台', [12]), '12 connected');
    expect(tr('内核 {0}', ['测试{1}']), 'Core 测试{1}');
  });

  test('WoL uses Ultra first and only falls back on a missing RPC', () async {
    const mac = '00:11:22:33:44:55';
    final calls = <String>[];
    var ultraCode = 0;
    var useEtherwake = true;
    final client = UbusClient(postOverride: (_, body) async {
      final req = jsonDecode(body);
      final p = req['params'];
      final rpc = '${p[1]}.${p[2]}';
      calls.add(rpc);
      final response = switch (rpc) {
        'session.login' => [0, {'ubus_rpc_session': 'sid'}],
        'luci.wolultra.wake' => [ultraCode, {}],
        'luci.wol.stat' => [0, {'etherwake': useEtherwake, 'wakeonlan': true}],
        'luci.wol.exec' => [0, {'code': 0}],
        _ => [4],
      };
      if (rpc == 'luci.wol.exec') {
        expect(p[3]['args'], useEtherwake ? ['-i', 'br-lan', mac] : [mac]);
        expect(p[3]['name'], useEtherwake ? '/usr/bin/etherwake' : '/usr/bin/wakeonlan');
      }
      return jsonEncode({'id':req['id'], 'result':response});
    });
    addTearDown(client.dispose);
    await client.login(baseUrl:'http://router',username:'root',password:'test');
    await client.wakeOnLan(mac);
    expect(calls.last,'luci.wolultra.wake');
    ultraCode = 4;
    await client.wakeOnLan(mac);
    expect(calls.last,'luci.wol.exec');
    useEtherwake = false;
    await client.wakeOnLan(mac);
    ultraCode = 2;
    await expectLater(client.wakeOnLan(mac),throwsA(isA<UbusException>()));
    expect(calls.last,'luci.wolultra.wake');
  });

  test('WoL retries only the first luci.wol.exec status 9', () async {
    const mac = '00:11:22:33:44:55';
    final executions = <Object?>[];
    final replies = <List<Object?>>[];
    final client = UbusClient(postOverride: (_, body) async {
      final request = jsonDecode(body);
      final params = request['params'];
      final method = '${params[1]}.${params[2]}';
      if (method == 'luci.wol.exec') executions.add(params[3]);
      final result = switch (method) {
        'session.login' => [0, {'ubus_rpc_session': 'sid'}],
        'luci.wolultra.wake' => [4],
        'luci.wol.stat' => [0, {'etherwake': true}],
        'luci.wol.exec' => replies.removeAt(0),
        _ => [4],
      };
      return jsonEncode({'id': request['id'], 'result': result});
    });
    addTearDown(client.dispose);
    await client.login(baseUrl: 'http://router', username: 'root', password: 'test');
    replies.addAll([
      [9],
      [0, {'code': 0}],
    ]);
    await client.wakeOnLan(mac, iface: 'br-guest');
    expect(executions, hasLength(2));
    expect(executions.last, executions.first);
    expect((executions.last as Map)['args'], ['-i', 'br-guest', mac]);

    for (final failures in [
      [[9], [9]],
      [[7]],
      [[2]],
      [[0, {'code': 9}]],
    ]) {
      executions.clear();
      replies.addAll(failures);
      await expectLater(client.wakeOnLan(mac), throwsA(isA<UbusException>()));
      expect(executions, hasLength(failures.length));
    }
  });

  test('UU reads the anonymous section and commits before restarting', () async {
    final calls = <String>[];
    final client = UbusClient(postOverride: (_, body) async {
      final req = jsonDecode(body);
      final p = req['params'];
      final rpc = '${p[1]}.${p[2]}';
      calls.add(rpc);
      final result = switch (rpc) {
        'session.login' => {'ubus_rpc_session': 'sid'},
        'uci.get' => {'values': {'cfg123': {'.type':'uuplugin','enabled':'0'}}},
        _ => <String,dynamic>{},
      };
      if (rpc == 'uci.set') {
        expect(p[3]['section'],'cfg123');
        expect(p[3]['values'],{'enabled':'1'});
      }
      if (rpc == 'rc.init') expect(p[3],{'name':'uuplugin','action':'restart'});
      return jsonEncode({'id':req['id'],'result':[0,result]});
    });
    addTearDown(client.dispose);
    await client.login(baseUrl:'http://router',username:'root',password:'test');
    final uu = await client.fetchUuBooster(const [
      RouterService(name:'uuplugin',enabled:false,running:false),
    ]);
    expect(uu.installed,isTrue);
    expect(uu.enabled,isFalse);
    await client.applyUuBooster(uu, {'enabled':'1'});
    expect(calls,containsAllInOrder(['uci.get','uci.set','uci.commit','rc.init']));
  });

  test('Demo UU survives stop, settings changes and restart', () async {
    final store = RouterStore(prefs: PrefsStore.inMemory());
    addTearDown(store.dispose);
    await store.init();
    await store.enterDemoMode();
    await store.refreshApps();
    expect(store.uuBooster.installed, isTrue);
    expect(store.uuBooster.status['boosted'], contains('PlayStation 5'));
    expect((await store.saveUuBooster({'enabled': '0'})).ok, isTrue);
    expect(store.uuBooster.installed, isTrue);
    expect(store.uuBooster.running, isFalse);
    expect(store.uuBooster.status['boosted'], isNull);
    expect((await store.saveUuBooster({'enabled': '1', 'arch': 'oem'})).ok, isTrue);
    expect(store.uuBooster.status['ready'], isTrue);
    expect(store.uuBooster.options['arch'], 'oem');
  });

  group('FormatUtils & Icons', () {
    test('formats rates, bytes, uptime, IPv4 and IP sorting', () {
      expect(FormatUtils.formatRate(512), '512 B/s');
      expect(FormatUtils.formatRate(1536), '1.5 KB/s');
      expect(FormatUtils.formatRate(5 * 1024 * 1024), '5.00 MB/s');
      expect(FormatUtils.formatBytes(1024 * 1024 * 256), '256 MB');
      expect(FormatUtils.formatUptime(90061), '1 天 1 时 1 分');
      expect(FormatUtils.compareIp('10.0.0.2', '10.0.0.10'), lessThan(0));
      expect(FormatUtils.isPublicIpv4('203.0.113.55'), isTrue);
      expect(FormatUtils.isPublicIpv4('10.0.0.1'), isFalse);
      expect(
        FormatUtils.describeNat(const NatInfo(type: 'open')).label,
        '公网直连',
      );
      expect(
        FormatUtils.computeCpuPercent(
          const CpuTicks(total: 1000, idle: 900),
          const CpuTicks(total: 1200, idle: 1050),
        ),
        closeTo(25.0, 0.01),
      );
    });

    test('all custom AppIcons paths parse cleanly', () {
      const glyphs = [
        AppIcons.dashboard,
        AppIcons.devices,
        AppIcons.apps,
        AppIcons.refresh,
        AppIcons.settings,
        AppIcons.openclash,
        AppIcons.plus,
        AppIcons.palette,
        AppIcons.wifi,
        AppIcons.shield,
        AppIcons.globe,
      ];
      for (final g in glyphs) {
        for (final shape in g.shapes) {
          expect(shape.path, isNotNull);
        }
      }
    });
  });

  group('UbusClient JSON-RPC 2.0 & Bug Fixes', () {
    test(
      'matches live wireless clients even when network.wireless ACL is denied, and parses interfaces, UPnP UCI & OpenClash',
      () async {
        final client = _buildMockClient(
          expireOnce: true,
          denyWirelessStatus: true,
        );
        await client.login(
          baseUrl: '10.0.0.1',
          username: 'root',
          password: 'secret',
        );
        final snap = await client.fetchSnapshot(includeHistory: true);
        expect(snap.radios.length, 3);

        // Even with network.wireless returning status 6, every radio gets real client count!
        final wifi = await client.fetchWifiConfigs(snap.radios);
        expect(wifi.length, 3);
        final bySsid = {for (final w in wifi) w.ssid: w};
        expect(bySsid['814-5G']!.liveClients, 6);
        expect(bySsid['814-Gaming']!.liveClients, 10);
        expect(bySsid['814']!.liveClients, 2);

        // Interfaces include UCI persistent config
        final ifaces = await client.fetchNetworkInterfaces();
        expect(ifaces.length, 2);
        final ppope = ifaces.firstWhere((e) => e.name == 'ppope');
        expect(ppope.uci?.username, 'broadband01');
        expect(ppope.uci?.mtu, '1492');

        // UPnP UCI backend config + ACL rules
        final upnpCfg = await client.fetchUpnpConfig();
        expect(upnpCfg.enabled, isTrue);
        expect(upnpCfg.externalIface, 'ppope');
        expect(upnpCfg.download, 2048);
        expect(upnpCfg.permRules.single.comment, 'Allow LAN');

        // OpenClash summary
        final oc = await client.fetchOpenClashSummary(null);
        expect(oc.installed, isTrue);
        expect(oc.running, isTrue);
        expect(oc.metaCore, isTrue);
        expect(oc.dashboardPort, '9090');
      },
    );

    test('RouterStore sorts clients by rate, traffic, active, name, IP', () async {
      final store = RouterStore(
        client: _buildMockClient(),
        prefs: PrefsStore.inMemory(),
      );
      await store.init();
      await store.login(
        baseUrl: 'http://10.0.0.1',
        user: 'root',
        password: 'secret',
        remember: false,
      );
      store.stopPolling();

      // By rate desc: iPhone (1.74 MB/s) > Alpha-MacBook (150 KB/s)
      final byRate = store.buildClientItems(
        online: true,
        sortBy: ClientSortMode.rate,
        descending: true,
      );
      expect(byRate.first.client.name, 'iPhone 16 Pro');

      // By 7d traffic desc: Alpha-MacBook (8.9 GB) > iPhone (5.3 GB)
      final byTraffic7d = store.buildClientItems(
        online: true,
        sortBy: ClientSortMode.traffic,
        descending: true,
        todayPeriod: false,
      );
      expect(byTraffic7d.first.client.name, 'Alpha-MacBook');

      // By active (conns) desc: Alpha-MacBook (88) > iPhone (34)
      final byActive = store.buildClientItems(
        online: true,
        sortBy: ClientSortMode.active,
        descending: true,
      );
      expect(byActive.first.client.name, 'Alpha-MacBook');

      // By name: Alpha-MacBook < iPhone 16 Pro
      final byName = store.buildClientItems(
        online: true,
        sortBy: ClientSortMode.name,
        descending: true,
      );
      expect(byName.first.client.name, 'Alpha-MacBook');

      // By IP: 10.0.0.12 < 10.0.0.101
      final byIp = store.buildClientItems(
        online: true,
        sortBy: ClientSortMode.ip,
        descending: true,
      );
      expect(byIp.first.client.ip, '10.0.0.12');

      // Dashboard card add / remove / reorder persistence
      expect(store.dashboardCards, DashboardCardId.defaultOrder);
      expect(store.dashboardCards, contains(DashboardCardId.ports));
      expect(
        store.availableDashboardCards,
        contains(DashboardCardId.openclash),
      );
      await store.addDashboardCard(DashboardCardId.openclash);
      expect(store.dashboardCards, contains(DashboardCardId.openclash));
      await store.moveDashboardCard(
        DashboardCardId.openclash,
        DashboardCardId.hero,
      );
      expect(store.dashboardCards.first, DashboardCardId.openclash);
      await store.removeDashboardCard(DashboardCardId.openclash);
      expect(store.dashboardCards, isNot(contains(DashboardCardId.openclash)));
      await store.resetDashboardCards();
      expect(store.dashboardCards, DashboardCardId.defaultOrder);

      store.dispose();
    });

    test('connects in OpenWrt fallback mode with maofanMissing=true while probeLogin still enforces MaoFan', () async {
      var installed = false;
      var probes = 0;
      final noMaoFanClient = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final obj = params[1] as String;
          final method = params[2] as String;
          final id = req['id'];
          if (obj == 'session' && method == 'login') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, {'ubus_rpc_session': 'sid-plain-openwrt'}],
            });
          }
          String ok(Map<String, dynamic> data) => jsonEncode({
            'jsonrpc': '2.0',
            'id': id,
            'result': [0, data],
          });
          if (obj == 'maofan') {
            probes++;
            if (installed) return ok(_sampleSnapshotJson());
            return jsonEncode({
              'id': id,
              'error': {'code': -32000, 'message': 'Object not found'},
            });
          }
          if (obj == 'network.interface') {
            return ok({
              'interface': [
                {
                  'interface': 'modem',
                  'proto': 'dhcp',
                  'up': true,
                  'device': 'eth1',
                },
                {
                  'interface': 'pppoe',
                  'proto': 'pppoe',
                  'up': true,
                  'device': 'wan',
                  'l3_device': 'pppoe-wan',
                  'route': [
                    {'target': '0.0.0.0', 'nexthop': '192.0.2.1'},
                  ],
                },
              ],
            });
          }
          if (obj == 'network.device') {
            return ok({
              'wan': {'carrier': true, 'up': true, 'speed': '1000F'},
              'pppoe-wan': {
                'statistics': {'rx_bytes': 1000, 'tx_bytes': 500},
              },
            });
          }
          if (obj == 'network.wireless') {
            return ok({
              'radio0': {
                'config': {'band': '5g'},
                'interfaces': [
                  {
                    'ifname': 'mld-phy0',
                    'config': {'ssid': 'Test'},
                  },
                ],
              },
            });
          }
          if (obj == 'hostapd.mld-phy0') {
            return ok({
              'clients': {'aa': {}, 'bb': {}},
            });
          }
          if (obj == 'file' && method == 'exec') {
            return ok({
              'stdout': 'cpu  100 20 30 50 10 0 0 0 5 0\ncpu0 100 20\ntemp 51000\nfreq 1600000\ncongestion bbr\ndisk 999 333\nusb 1-1 480 Disk',
            });
          }
          if (obj == 'uci' && (params[3] as Map)['config'] == 'firewall') {
            return ok({
              'values': {
                'cfg': {
                  '.type': 'defaults',
                  'flow_offloading': '1',
                  'flow_offloading_hw': '1',
                  'fullcone': '1',
                },
              },
            });
          }
          if (obj == 'system' && method == 'board') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [
                0,
                {
                  'model': 'Plain OpenWrt Device',
                  'hostname': 'OpenWrt',
                  'release': {'description': 'OpenWrt 24.10.0'},
                },
              ],
            });
          }
          return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
        },
      );
      final probeRes = await noMaoFanClient.probeLogin(
        baseUrl: 'http://10.0.0.1',
        username: 'root',
        password: 'secret',
        requireMaoFan: true,
      );
      expect(probeRes.ok, isFalse);
      expect(probeRes.message, contains('MaoFan'));

      final store = RouterStore(
        client: noMaoFanClient,
        prefs: PrefsStore.inMemory(),
      );
      await store.init();
      final res = await store.login(
        baseUrl: 'http://10.0.0.1',
        user: 'root',
        password: 'secret',
        remember: false,
      );
      expect(res.ok, isTrue);
      expect(res.message, contains('MaoFan'));
      expect(store.loggedIn, isTrue);
      expect(store.maofanMissing, isTrue);
      expect(store.snapshot?.board.model, 'Plain OpenWrt Device');
      final snap = store.snapshot!;
      expect(snap.cpu?.total, 210);
      expect(snap.cpu?.idle, 60);
      expect(snap.cpuCores, 1);
      expect(snap.cpuFreqMhz, 1600);
      expect(snap.temperatures.cpu, 51);
      expect(snap.storage?.availBytes, 333 * 1024);
      expect(snap.features.offload.mode, 'hw');
      expect(snap.features.fullcone.enabled, isTrue);
      expect(snap.ports.single.speed, 1000);
      expect(snap.usbPorts.single.product, 'Disk');
      expect(snap.radios.single.clients, 2);
      expect(snap.counters.rx, 1000);
      expect(store.showMaofanNotice, isTrue);
      await store.dismissMaofanNotice();
      final savedId = store.activeProfileId;
      store.activeProfileId = 'other';
      expect(store.showMaofanNotice, isTrue);
      store.activeProfileId = savedId;
      expect(store.showMaofanNotice, isFalse);
      final before = probes;
      await store.refreshConnections();
      await store.refreshSnapshot();
      expect((await store.triggerNatTest()).ok, isFalse);
      expect(probes, before);
      installed = true;
      await store.refreshSnapshot(showIndicator: true);
      expect(store.maofanMissing, isFalse);
      expect(store.snapshot?.board.model, 'OpenWrt Reference Router');
      store.dispose();
    });

    test('limited uBus account keeps native access without probing unsafe Wi-Fi methods', () async {
      var iwinfoRequests = 0;
      final client = UbusClient(
        postOverride: (_, body) async {
          final req = asMap(jsonDecode(body));
          final args = asList(req['params']);
          final object = args[1];
          if (object == 'iwinfo') iwinfoRequests++;
          final result = switch (object) {
            'session' => [
              0,
              {'ubus_rpc_session': 'restricted'},
            ],
            'system' => [
              0,
              {'model': 'OpenWrt', 'uptime': 12},
            ],
            'network.wireless' => [
              0,
              {
                'radio0': {
                  'interfaces': [
                    {
                      'ifname': 'mld-phy0',
                      'config': {'ssid': 'MLO'},
                    },
                  ],
                },
              },
            ],
            'maofan' || 'file' || 'uci' => [6],
            _ => [4],
          };
          return jsonEncode({
            'jsonrpc': '2.0',
            'id': req['id'],
            'result': result,
          });
        },
      );
      final probe = await client.probeLogin(
        baseUrl: 'http://192.0.2.1',
        username: 'viewer',
        password: 'test',
      );
      expect(probe.ok, isTrue);
      probe.client?.dispose();
      final store = RouterStore(client: client, prefs: PrefsStore.inMemory());
      addTearDown(store.dispose);
      await store.init();
      final login = await store.login(
        baseUrl: 'http://192.0.2.1',
        user: 'viewer',
        password: 'test',
        remember: false,
      );
      expect(login.ok, isTrue);
      expect(store.maofanMissing, isTrue);
      expect(store.snapshot?.features.offload.available, isFalse);
      expect(store.snapshot?.radios.single.clients, -1);
      expect(iwinfoRequests, 0);
      expect(store.hasLiveRate, isFalse);
    });

    test(
      'native WAN history skips polling gaps, changed devices and resets',
      () {
        final prefs = PrefsStore.inMemory();
        final traffic = LocalTraffic(prefs, 'a');
        SnapshotResponse sample(
          int offset,
          int bytes, [
          String device = 'wan',
        ]) {
          final counters = {'rx': bytes, 'tx': bytes * 2};
          final wan = {
            'name': 'wan',
            'device': device,
            'up': true,
            'counters': counters,
          };
          return SnapshotResponse.fromJson({
            'time':
                DateTime(2026, 12, 24, 10).millisecondsSinceEpoch ~/ 1000 +
                offset,
            'wan': wan,
            'wans': [wan],
            'counters': counters,
          });
        }

        traffic.sample(sample(0, 100), 3);
        traffic.sample(sample(3, 160), 3);
        expect(traffic.rate?.rx, 20);
        traffic.sample(sample(6, 10), 3);
        traffic.sample(sample(100, 12000), 3);
        traffic.sample(sample(103, 90000, 'eth1'), 3);
        expect(traffic.rate, isNull);
        expect(traffic.stats.daily.last.rx, 60);
        final restored = LocalTraffic(prefs, 'a')
          ..sample(sample(120, 90000), 3);
        expect(restored.stats.hourly[10].tx, 120);
        final other = LocalTraffic(prefs, 'b')..sample(sample(120, 90000), 3);
        expect(other.stats.daily.last.rx, 0);
      },
    );

    test('detects APK backend, parses APK JSON packages, wireless iwinfo caps & Samba4 shares', () async {
      final client = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final obj = params[1] as String;
          final method = params[2] as String;
          final args = params.length >= 4 && params[3] is Map
              ? Map<String, dynamic>.from(params[3] as Map)
              : const <String, dynamic>{};
          final id = req['id'];
          Map<String, dynamic> ok(Object payload) => {
            'jsonrpc': '2.0',
            'id': id,
            'result': [0, payload],
          };
          if (obj == 'session' && method == 'login') {
            return jsonEncode(ok({'ubus_rpc_session': 'sid-apk'}));
          }
          if (obj == 'luci' && method == 'getFeatures') {
            return jsonEncode(ok({'apk': true}));
          }
          if (obj == 'file' && method == 'exec') {
            final execArgs = asList(args['params']);
            final sub = execArgs.isNotEmpty ? execArgs.first.toString() : '';
            if (sub == 'list-installed') {
              return jsonEncode(
                ok({
                  'code': 0,
                  'stdout': jsonEncode([
                    {
                      'name': 'luci-app-openclash',
                      'version': '0.46.086-r1',
                      'description': 'Clash Client For OpenWrt',
                      'installed-size': 4200000,
                    },
                  ]),
                  'stderr': '',
                }),
              );
            }
            if (sub == 'list-available') {
              return jsonEncode(
                ok({
                  'code': 0,
                  'stdout': jsonEncode([
                    {
                      'name': 'luci-app-openclash',
                      'version': '0.46.090-r1',
                      'description': 'Clash Client For OpenWrt',
                      'file-size': 4300000,
                    },
                    {
                      'name': 'htop',
                      'version': '3.3.0-r1',
                      'description': 'Interactive process viewer',
                      'file-size': 160000,
                    },
                  ]),
                  'stderr': '',
                }),
              );
            }
          }
          if (obj == 'iwinfo' && method == 'info') {
            return jsonEncode(
              ok({
                'country': 'CN',
                'htmodes': ['HE20', 'HE40', 'HE80'],
              }),
            );
          }
          if (obj == 'iwinfo' && method == 'freqlist') {
            return jsonEncode(
              ok({
                'results': [
                  {'channel': 36, 'mhz': 5180, 'restricted': false},
                  {'channel': 149, 'mhz': 5745, 'restricted': false},
                ],
              }),
            );
          }
          if (obj == 'iwinfo' && method == 'txpowerlist') {
            return jsonEncode(
              ok({
                'results': [
                  {'dbm': 20, 'mw': 100},
                  {'dbm': 23, 'mw': 199},
                ],
              }),
            );
          }
          if (obj == 'iwinfo' && method == 'countrylist') {
            return jsonEncode(
              ok({
                'results': [
                  {'code': 'CN', 'country': 'China'},
                  {'code': 'US', 'country': 'United States'},
                ],
              }),
            );
          }
          return jsonEncode(ok({}));
        },
      );
      await client.login(baseUrl: '10.0.0.1', username: 'root', password: 'pw');
      final pkgs = await client.fetchRouterPackages();
      expect(pkgs.backend, PackageBackend.apk);
      expect(pkgs.packages.length, 2);
      final ocPkg = pkgs.packages.firstWhere((p) => p.name == 'luci-app-openclash');
      expect(ocPkg.installed, isTrue);
      expect(ocPkg.upgradable, isTrue);
      expect(ocPkg.availableVersion, '0.46.090-r1');

      final caps = await client.fetchWirelessCapabilities('phy0-ap0');
      expect(caps.htmodes, ['HE20', 'HE40', 'HE80']);
      expect(caps.channels.map((f) => f.channel), [36, 149]);
      expect(caps.txpowers.map((t) => t.dbm), [20, 23]);
      client.dispose();
    });

    test('distinguishes persistent -32002 rpcd ACL denial from expired login session', () async {
      var loginCalls = 0;
      final client = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final obj = params[1] as String;
          final method = params[2] as String;
          final id = req['id'];
          if (obj == 'session' && method == 'login') {
            loginCalls++;
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, {'ubus_rpc_session': 'sid-$loginCalls'}],
            });
          }
          if (obj == 'uci' && method == 'set') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'error': {'code': -32002, 'message': 'Access denied'},
            });
          }
          return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
        },
      );
      await client.login(baseUrl: '10.0.0.1', username: 'root', password: 'pw');
      expect(loginCalls, 1);
      await expectLater(
        client.call('uci', 'set', {'config': 'openclash', 'section': 'config', 'values': {'enable': '1'}}),
        throwsA(
          isA<UbusException>()
              .having((e) => e.accessDenied, 'accessDenied', isTrue)
              .having((e) => e.authError, 'authError', isFalse)
              .having((e) => e.message, 'message', isNot(contains('登录会话已失效'))),
        ),
      );
      expect(loginCalls, 2); // Transparently tried re-login once before declaring ACL denial
      client.dispose();
    });
  });

  group('Prism UI Widget & Interaction Smoke Tests', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 11; i++) {
        await tester.pump(const Duration(milliseconds: 65));
      }
    }

    testWidgets(
      'renders 4-tab MyWRT shell, Router Switcher, App Settings, Config pages, Sheets & Stats without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = RouterStore(
          client: _buildMockClient(),
          prefs: PrefsStore.inMemory(),
        );
        await store.init();

        await tester.pumpWidget(MaofanRouterApp(store: store));
        await settle(tester);
        expect(find.text('MyWRT'), findsOneWidget);
        expect(find.text('连接'), findsOneWidget);
        expect(tester.takeException(), isNull);

        final res = await store.login(
          baseUrl: 'http://10.0.0.1',
          user: 'root',
          password: 'secret',
          remember: false,
        );
        expect(res.ok, isTrue);
        store.stopPolling();

        for (final scale in const [1.0, 1.5]) {
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: MaofanRouterApp(store: store),
            ),
          );
          await settle(tester);

          expect(find.text('OpenWrt Reference Router'), findsOneWidget);
          expect(find.text('网络流量'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Dashboard error at scale=$scale',
          );

          await tester.tap(find.byTooltip('收起流量走势'));
          await settle(tester);
          expect(find.byKey(const ValueKey('live')), findsNothing);
          await tester.tap(find.byTooltip('展开流量走势'));
          await settle(tester);
          expect(find.byKey(const ValueKey('live')), findsOneWidget);

          // Switch across all 4 tabs (主页, 终端, 应用, 配置)
          for (final tabIndex in const [1, 2, 3, 0]) {
            tester
                .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
                .onSelected(tabIndex);
            store.stopPolling();
            await settle(tester);
            expect(
              tester.takeException(),
              isNull,
              reason: 'Tab error at scale=$scale tab=$tabIndex',
            );
          }
        }

        // Open top-right App Settings page & verify Appearance entry, Update Check, and About
        await tester.tap(find.byTooltip('应用设置'));
        await settle(tester);
        expect(find.text('应用设置'), findsOneWidget);
        expect(find.text('外观'), findsOneWidget);
        expect(find.text('检查更新'), findsNothing);
        expect(find.text('刷新周期'), findsNothing);
        expect(find.text('关于'), findsOneWidget);
        expect(tester.takeException(), isNull);

        for (final (label, choice, expected) in const [
          ('语言', 'English', 'App settings'),
          ('Language', '日本語', 'アプリ設定'),
          ('言語', '繁體中文', '應用設定'),
          ('語言', '跟隨系統', '应用设置'),
        ]) {
          await tester.tap(find.text(label));
          await settle(tester);
          await tester.tap(find.text(choice).last);
          await settle(tester);
          expect(find.text(expected), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        expect(store.prefs.getString('language'), 'system');

        // Open Appearance sub-page
        await tester.tap(find.text('外观'));
        await settle(tester);
        expect(find.text('液态玻璃'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('返回'));
        await settle(tester);

        // Open About sub-page
        await tester.tap(find.text('关于'));
        await settle(tester);
        expect(find.text('检查更新'), findsOneWidget);
        expect(find.text('每次打开自动检查更新'), findsOneWidget);
        expect(find.text('MyWRT'), findsOneWidget);
        expect(find.text('项目主页'), findsOneWidget);
        expect(find.text('反馈（Issues）'), findsOneWidget);
        expect(find.text('开发者主页'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('返回'));
        await settle(tester);

        await tester.tap(find.byTooltip('返回'));
        await settle(tester);
        expect(tester.takeException(), isNull);

        // Reset to 1.0x textScale and verify interactive secondary pages & bottom sheets
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.noScaling),
            child: MaofanRouterApp(store: store),
          ),
        );
        await settle(tester);

        // Open Home top-left Router Switcher bottom sheet & verify profile add editor
        await tester.tap(find.text(store.activeRouterDisplayName).first);
        await settle(tester);
        expect(find.text('路由器列表'), findsOneWidget);
        await tester.tap(find.byTooltip('添加路由器'));
        await settle(tester);
        expect(find.text('测试连接'), findsOneWidget);
        Navigator.of(
          tester.element(find.text('测试连接')),
          rootNavigator: true,
        ).pop();
        await settle(tester);
        expect(tester.takeException(), isNull);

        // Verify FlClash Dashboard Edit Mode + Add Card floating sheet (with OpenClash available)
        await tester.tap(find.byTooltip('更多'));
        await settle(tester);
        expect(find.text('编辑卡片'), findsOneWidget);
        await tester.tap(find.text('编辑卡片'));
        await settle(tester);
        expect(find.text('编辑主页'), findsOneWidget);
        expect(find.byTooltip('添加卡片'), findsOneWidget);
        expect(find.byTooltip('完成编辑'), findsOneWidget);
        await tester.tap(find.byTooltip('添加卡片'));
        await settle(tester);
        expect(find.text('OpenClash'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('关闭'));
        await settle(tester);
        await tester.tap(find.byTooltip('完成编辑'));
        await settle(tester);
        expect(tester.takeException(), isNull);

        // Open Hardware & Ports sheet and verify red Reboot button + dialog
        await tester.tap(find.text('OpenWrt Reference Router'));
        await settle(tester);
        expect(find.text('系统与加速'), findsOneWidget);
        expect(find.text('物理端口'), findsNothing);
        expect(find.text('温度传感器'), findsNothing);
        expect(tester.widget<Text>(find.text('ImmortalWrt 24.10.2').last).maxLines, isNull);
        expect(find.text('重启'), findsOneWidget);
        await tester.tap(find.text('重启'));
        await settle(tester);
        expect(find.text('确认重启路由器'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await settle(tester);
        await tester.tap(find.byTooltip('关闭'));
        await settle(tester);
        expect(tester.takeException(), isNull);

        // Open Home Online Clients card -> verify back returns to Home
        await tester.tap(find.text('在线终端'));
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);
        expect(find.byTooltip('返回'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'ClientsPage failed');
        await tester.tap(find.byTooltip('返回'));
        await settle(tester);
        expect(find.text('网络流量'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Back from ClientsPage failed');

        // Open Wireless card -> verify it opens as a Bottom Sheet
        await tester.tap(find.text('无线网络'));
        await settle(tester);
        expect(find.text('814-5G'), findsOneWidget);
        expect(find.byTooltip('关闭'), findsOneWidget);
        await tester.tap(find.byTooltip('关闭'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'WirelessSheet failed');

        // Open NAT / UPnP NestedPagedSheet & navigate into UPnP backend settings
        await tester.scrollUntilVisible(
          find.text('NAT / UPnP'),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('NAT / UPnP'));
        await settle(tester);
        expect(find.text('UPnP 后台设置'), findsOneWidget);
        expect(find.text('访问控制规则 (ACL)'), findsOneWidget);
        Navigator.of(
          tester.element(find.text('UPnP 后台设置')),
          rootNavigator: true,
        ).pop();
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'NatUpnpSheet failed');

        // Open System Load card -> verify 4 native OpenWrt Realtime Stats panels
        await tester.scrollUntilVisible(
          find.text('系统负载'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('系统负载'));
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);
        expect(find.text('实时信息'), findsOneWidget);
        expect(find.textContaining('1. 系统负载'), findsOneWidget);
        expect(find.textContaining('2. 接口流量'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('3. 无线'),
          180,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.textContaining('3. 无线'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('4. 连接'),
          180,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.textContaining('4. 连接'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'RealtimeStatsPage failed');
        await tester.tap(find.byTooltip('返回'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Back from RealtimeStatsPage failed');

        // Jump to Apps tab (2): verify SSH + OpenClash 2-pill versions + Network Share + Packages `+`
        tester
            .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
            .onSelected(2);
        store.stopPolling();
        await settle(tester);
        expect(find.text('SSH 命令行'), findsOneWidget);
        expect(find.text('密码认证'), findsNothing);
        await tester.longPress(find.text('SSH 命令行'));
        await settle(tester);
        expect(find.text('SSH 连接设置'), findsOneWidget);
        expect(find.text('SSH 端口'), findsOneWidget);
        final originalHost = store.sshProfile.sshHost;
        Finder terminalField(String hint) => find.byWidgetPredicate(
          (w) => w is ui.TextField && w.decoration?.hintText == hint,
        );
        await tester.enterText(terminalField('IP 或域名'), 'ssh.example.com');
        await tester.enterText(terminalField('22'), '2222');
        await tester.tap(find.byTooltip('保存'));
        await settle(tester);
        expect(store.terminalProfile.sshHost, 'ssh.example.com');
        expect(store.terminalProfile.sshPort, 2222);
        expect(store.sshProfile.sshHost, originalHost);
        expect(find.text('长按编辑连接'), findsOneWidget);
        await store.saveTerminalProfile(null);
        await settle(tester);
        expect(store.terminalProfile.sshHost, originalHost);
        expect(find.text('网络共享'), findsOneWidget);
        expect(find.text('Samba4'), findsOneWidget);
        expect(find.text('Meta'), findsNothing);
        expect(find.text('HomeProxy'), findsOneWidget);
        expect(find.textContaining('内核 '), findsOneWidget);
        expect(find.text('插件 0.46.086-beta'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Apps tab initial failed');
        // Open Network Share page & return
        await tester.tap(find.text('管理共享'));
        await settle(tester);
        expect(find.text('SMB 文件共享'), findsOneWidget);
        expect(find.text('NAS'), findsOneWidget);
        final workgroup = find.byWidgetPredicate(
          (widget) => widget is ui.TextField && widget.decoration?.hintText == 'WORKGROUP',
        );
        await tester.ensureVisible(workgroup);
        await settle(tester);
        final decoration = ui.InputDecorationTheme.of(tester.element(workgroup));
        expect(decoration.filled, isTrue);
        expect(decoration.enabledBorder?.borderSide.width, greaterThan(0));
        expect(tester.widget<ui.TextField>(workgroup).controller!.text, store.networkShare.workgroup);
        expect(tester.takeException(), isNull, reason: 'NetworkSharePage failed');
        await tester.tap(find.byTooltip('返回'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Back from NetworkSharePage failed');
        await tester.tap(find.byTooltip('更多'));
        await settle(tester);
        expect(find.text('启动 OpenClash'), findsNothing);
        expect(find.text('重启 OpenClash'), findsNothing);
        await tester.tapAt(const Offset(10, 400));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Apps menu close failed');
        await tester.tap(find.byTooltip('软件包管理'));
        await settle(tester);
        expect(find.text('软件包管理'), findsOneWidget);
        expect(find.text('更新列表'), findsOneWidget);
        expect(find.text('上传安装'), findsNothing);
        await tester.tap(find.text('安装软件包'));
        await settle(tester);
        expect(find.text('上传安装'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'PackagesSheet failed');
        await tester.tap(find.byTooltip('关闭'));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'PackagesSheet close failed');

        // Jump to Config tab (3) & verify full-size secondary pages (Packages, Firewall, Reboot, System, Admin, Backup)
        tester
            .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
            .onSelected(3);
        store.stopPolling();
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'Pre-Config tab had error');
        for (final rowLabel in const [
          '网络接口',
          '无线网络',
          '防火墙',
          'UPnP 与 NAT',
          '软件包',
          '定时重启',
          '系统',
          '管理权',
          '备份与更新',
          '系统服务',
          '系统日志',
          '实时系统信息',
        ]) {
          await tester.scrollUntilVisible(
            find.text(rowLabel),
            160,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.tap(find.text(rowLabel));
          await settle(tester);
          expect(find.byTooltip('返回'), findsOneWidget);
          if (rowLabel == '防火墙') {
            expect(find.text('默认策略'), findsOneWidget);
            await tester.tap(find.text('硬件'));
            await settle(tester);
            expect(
              tester
                  .widget<ui.SegmentedControl<int>>(
                    find.widgetWithText(ui.SegmentedControl<int>, '硬件'),
                  )
                  .value,
              2,
            );
            await tester.tap(find.text('通信规则'));
            await settle(tester);
            expect(find.text('暂无通信规则'), findsOneWidget);
          }
          final pageErr = tester.takeException();
          expect(
            pageErr,
            isNull,
            reason: 'Config page $rowLabel failed: $pageErr',
          );
          await tester.tap(find.byTooltip('返回'));
          await settle(tester);
        }

        // Verify Clients Category Filter & Grouping + Detail Sheet capsule
        tester
            .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
            .onSelected(1);
        store.stopPolling();
        await settle(tester);
        expect(find.text('分组'), findsOneWidget);
        expect(find.text('手机 1'), findsOneWidget);
        expect(find.text('笔记本 1'), findsOneWidget);
        // Filter by phone category -> hides laptop, keeps iPhone
        await tester.tap(find.text('手机 1'));
        await settle(tester);
        expect(find.text('iPhone 16 Pro'), findsOneWidget);
        expect(find.text('Alpha-MacBook'), findsNothing);
        // Clear category filter & toggle grouped-by-category display
        await tester.tap(find.text('全部 2'));
        await settle(tester);
        await tester.tap(find.text('分组'));
        await settle(tester);
        expect(find.text('手机'), findsOneWidget);
        expect(find.text('笔记本'), findsOneWidget);
        expect(find.text('iPhone 16 Pro'), findsOneWidget);
        expect(find.text('Alpha-MacBook'), findsOneWidget);
        await tester.tap(find.text('分组'));
        await settle(tester);

        await tester.tap(find.text('iPhone 16 Pro').first);
        await settle(tester);
        expect(find.byTooltip('编辑名称、接入方式与图标'), findsOneWidget);
        expect(find.byTooltip('更多'), findsWidgets);
        final sheetCapsule = find.ancestor(
          of: find.byTooltip('编辑名称、接入方式与图标'),
          matching: find.byType(ui.TonalButtonGroup),
        );
        expect(sheetCapsule, findsOneWidget);
        expect(
          find.descendant(of: sheetCapsule, matching: find.byTooltip('更多')),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('关闭'));
        await settle(tester);
        expect(tester.takeException(), isNull);

        // Verify switchRouterProfile keeps current session if unreachable
        final failSwitch = await store.switchRouterProfile(
          const RouterProfile(
            id: 'bad_router',
            name: 'Unreachable',
            host: '192.0.2.1',
          ),
        );
        expect(failSwitch.ok, isFalse);
        expect(store.loggedIn, isTrue);

        // Verify seamless switch to a second reachable router without logout
        final okSwitch = await store.switchRouterProfile(
          const RouterProfile(
            id: 'router_two',
            name: '客厅路由',
            host: '10.0.0.2',
            port: 443,
            useHttps: true,
            sshPort: 2222,
            logoKey: 'wifi',
            colorArgb: 0xFF10B981,
            password: 'secret',
          ),
        );
        store.stopPolling();
        expect(okSwitch.ok, isTrue);
        expect(store.loggedIn, isTrue);
        expect(store.activeRouterDisplayName, '客厅路由');

        // Verify Apps tab hides OpenClash when not installed on router
        final storeNoOc = RouterStore(
          client: UbusClient(
            postOverride: (uri, body) async {
              final req = jsonDecode(body) as Map<String, dynamic>;
              final params = req['params'] as List<dynamic>;
              final obj = params[1] as String;
              final method = params[2] as String;
              final id = req['id'];
              Map<String, dynamic> ok(Object payload) => {
                'jsonrpc': '2.0',
                'id': id,
                'result': [0, payload],
              };
              if (obj == 'session' && method == 'login') {
                return jsonEncode(ok({'ubus_rpc_session': 'sid-nooc'}));
              }
              if (obj == 'rc' && method == 'list') {
                return jsonEncode(
                  ok({'dnsmasq': {'enabled': true, 'running': true, 'start': 19}}),
                );
              }
              if (obj == 'maofan' && method == 'snapshot') {
                return jsonEncode(
                  ok({'time': 1765018800, 'uptime': 100, 'board': {'model': 'Minimal'}}),
                );
              }
              return jsonEncode(ok({}));
            },
          ),
          prefs: PrefsStore.inMemory(),
        );
        await storeNoOc.login(
          baseUrl: 'http://10.0.0.1',
          user: 'root',
          password: 'secret',
          remember: false,
        );
        storeNoOc.stopPolling();
        await storeNoOc.refreshApps();
        expect(storeNoOc.openClash.installed, isFalse);
        await tester.pumpWidget(MaofanRouterApp(store: storeNoOc));
        await settle(tester);
        tester
            .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
            .onSelected(2);
        storeNoOc.stopPolling();
        await settle(tester);
        expect(find.text('SSH 命令行'), findsOneWidget);
        expect(find.text('OpenClash'), findsNothing);
        storeNoOc.dispose();

        store.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'auto-login restores cached Home & Apps instantly without flashing LoginView, and Home OpenClash card renders Proxy IP & Restart Core',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // 1. First session: login with remember=true and populate Home + Apps + Proxy IP cache.
        final sharedPrefs = PrefsStore.inMemory();
        final store1 = RouterStore(
          client: _buildMockClient(),
          prefs: sharedPrefs,
          proxyIpFetcher: () async => const ProxyOutboundIpInfo(
            ip: '103.21.244.10',
            countryCode: 'SG',
            country: 'Singapore',
            org: 'Cloudflare',
          ),
        );
        await store1.init();
        await store1.addDashboardCard(DashboardCardId.openclash);
        final res = await store1.login(
          baseUrl: 'http://10.0.0.1',
          user: 'root',
          password: 'secret',
          remember: true,
        );
        expect(res.ok, isTrue);
        store1.stopPolling();
        await store1.refreshApps();
        await store1.refreshProxyOutboundIp(force: true);
        expect(store1.openClash.installed, isTrue);
        expect(store1.networkShare.installed, isTrue);
        expect(store1.proxyOutboundIp?.ip, '103.21.244.10');
        store1.dispose();

        // 2. Second launch with a delayed network: must enter RouterShell
        // IMMEDIATELY (zero LoginView flash!) with remembered Home + Apps + Proxy IP!
        final slowLogin = Completer<void>();
        final delayedClient = UbusClient(
          postOverride: (uri, body) async {
            await slowLogin.future;
            final req = jsonDecode(body) as Map<String, dynamic>;
            final id = req['id'];
            final params = req['params'] as List<dynamic>;
            if (params[1] == 'session' && params[2] == 'login') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [0, {'ubus_rpc_session': 'sid-warm'}],
              });
            }
            if (params[1] == 'maofan' && params[2] == 'snapshot') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': id,
                'result': [0, _sampleSnapshotJson()],
              });
            }
            return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
          },
        );

        final store2 = RouterStore(
          client: delayedClient,
          prefs: sharedPrefs,
        );
        await store2.init();
        expect(store2.loggedIn, isTrue);
        expect(store2.snapshot, isNotNull);
        expect(store2.openClash.installed, isTrue);
        expect(store2.networkShare.installed, isTrue);
        expect(store2.proxyOutboundIp?.ip, '103.21.244.10');

        await tester.pumpWidget(MaofanRouterApp(store: store2));
        await settle(tester);

        // Must NOT show LoginView ("连接中..." / "连接")!
        expect(find.text('连接中...'), findsNothing);
        expect(find.text('OpenWrt Reference Router'), findsOneWidget);

        // Scroll to Home OpenClash card and verify Proxy IP + Restart Core + Control Panel!
        await tester.scrollUntilVisible(
          find.text('重启内核'),
          240,
          scrollable: find.descendant(
            of: find.byType(DashboardView),
            matching: find.byType(Scrollable),
          ).first,
        );
        expect(find.text('OpenClash'), findsOneWidget);
        expect(find.text('SG'), findsOneWidget);
        expect(find.text('103.21.244.10'), findsOneWidget);
        expect(find.text('重启内核'), findsOneWidget);
        expect(find.text('控制面板'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Apps tab BEFORE network completes: cached OpenClash & 网络共享 appear immediately!
        tester
            .widget<ui.NavigationDock>(find.byType(ui.NavigationDock))
            .onSelected(2);
        await settle(tester);
        expect(find.text('OpenClash'), findsAtLeastNWidgets(1));
        expect(find.text('网络共享'), findsOneWidget);
        expect(tester.takeException(), isNull);

        slowLogin.complete();
        await settle(tester);
        store2.stopPolling();
        store2.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    test('Security utils SHA-256 & TOFU TLS policy verify pins accurately', () {
      // RFC 6234 test vector for "abc"
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        sha256Hex(const []),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );

      String? pinned;
      final fp1 = sha256Hex([1, 2, 3]);
      final fp2 = sha256Hex([9, 9, 9]);
      final policy = TofuTlsPolicy(onPinFingerprint: (fp) => pinned = fp);
      expect(policy.verifyFingerprint(fp1), isTrue);
      expect(pinned, fp1);
      expect(policy.pinnedSha256, fp1);
      // Same cert passes
      expect(policy.verifyFingerprint(fp1), isTrue);
      // Changed cert fails & records mismatch
      expect(policy.verifyFingerprint(fp2), isFalse);
      expect(policy.lastMismatchSha256, fp2);
      // Reset pin allows re-pinning
      policy.updatePin('');
      expect(policy.verifyFingerprint(fp2), isTrue);
    });

    test('IPv6 RouterProfile formats normalizedBaseUrl, displayAddress & sshHost cleanly', () {
      const p1 = RouterProfile(
        id: 'ipv6-1',
        name: 'Home IPv6',
        host: 'fd00::1',
        port: 8080,
      );
      expect(p1.sshHost, 'fd00::1');
      expect(p1.normalizedBaseUrl, 'http://[fd00::1]:8080');
      expect(p1.displayAddress, '[fd00::1]:8080');

      const p2 = RouterProfile(
        id: 'ipv6-2',
        name: 'HTTPS IPv6',
        host: '[2001:db8::1]:8443',
        port: 443,
        useHttps: true,
      );
      expect(p2.sshHost, '2001:db8::1');
      expect(p2.effectivePort, 8443);
      expect(p2.normalizedBaseUrl, 'https://[2001:db8::1]:8443');

      final parsed = RouterProfile.parseAddressUrl('https://[2001:db8::9]:9443');
      expect(parsed.host, '2001:db8::9');
      expect(parsed.port, 9443);
      expect(parsed.useHttps, isTrue);
    });

    test('Keystore secret stripping, corrupt profile isolation & forgetPassword wipe', () async {
      final prefs = PrefsStore.inMemory();
      // Seed one corrupt entry + one valid entry with legacy plaintext password
      await prefs.setString(
        'routerProfilesJson',
        jsonEncode([
          'not-a-map',
          {'id': 123, 'host': null}, // empty cleanHost skipped safely
          {
            'id': 'p_good',
            'name': 'Main',
            'host': '10.0.0.1',
            'port': '80', // string port tolerated by asInt
            'username': 'root',
            'password': '  lead-space-pwd  ',
            'sshPrivateKey': 'PRIVATE-KEY-DATA',
          },
        ]),
      );
      await prefs.setString('activeProfileId', 'p_good');

      final store = RouterStore(client: _buildMockClient(), prefs: prefs);
      await store.init();
      // Wait briefly for migration write
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(store.routerProfiles.length, 1);
      expect(store.routerProfiles.first.id, 'p_good');
      // Leading/trailing spaces in password preserved!
      expect(store.routerProfiles.first.password, '  lead-space-pwd  ');
      expect(store.routerProfiles.first.sshPrivateKey, 'PRIVATE-KEY-DATA');
      // Plaintext JSON scrubbed of secrets; Keystore holds them!
      final persistedJson = prefs.getString('routerProfilesJson');
      expect(persistedJson.contains('lead-space-pwd'), isFalse);
      expect(persistedJson.contains('PRIVATE-KEY-DATA'), isFalse);
      expect(prefs.getSecret('profile_sec_p_good').contains('lead-space-pwd'), isTrue);

      // logout(forgetPassword: true) wipes active profile password & disables remember
      await store.logout(forgetPassword: true);
      expect(store.rememberPassword, isFalse);
      expect(store.savedPassword, isEmpty);
      expect(store.activeProfile?.password, isEmpty);
      expect(prefs.getString('password'), isEmpty);
      expect(prefs.getSecret('fallback_password'), isEmpty);
      expect(prefs.getSecret('profile_sec_p_good').contains('lead-space-pwd'), isFalse);
      store.dispose();
    });

    test('Empty {} & ubus code 3 mark maofanMissing=true while PackageBackend unknown refuses feed writes', () async {
      expect(SnapshotResponse.isValidPayload(const {}), isFalse);
      expect(SnapshotResponse.isValidPayload({'board': {'model': 'R1'}}), isTrue);

      final emptyClient = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final id = req['id'];
          if (params[1] == 'session' && params[2] == 'login') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, {'ubus_rpc_session': 'sid-empty'}],
            });
          }
          if (params[1] == 'maofan' && params[2] == 'snapshot') {
            return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
          }
          return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
        },
      );
      final storeEmpty = RouterStore(
        client: emptyClient,
        prefs: PrefsStore.inMemory(),
      );
      final resEmpty = await storeEmpty.login(
        baseUrl: 'http://10.0.0.1',
        user: 'root',
        password: 'pw',
        remember: false,
      );
      expect(resEmpty.ok, isTrue);
      expect(storeEmpty.maofanMissing, isTrue);
      expect(resEmpty.message, contains('MaoFan'));
      storeEmpty.dispose();

      final code3Client = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final id = req['id'];
          if (params[1] == 'session' && params[2] == 'login') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, {'ubus_rpc_session': 'sid-c3'}],
            });
          }
          if (params[1] == 'maofan' && params[2] == 'snapshot') {
            return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [3]});
          }
          return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
        },
      );
      final storeC3 = RouterStore(
        client: code3Client,
        prefs: PrefsStore.inMemory(),
      );
      final resC3 = await storeC3.login(
        baseUrl: 'http://10.0.0.1',
        user: 'root',
        password: 'pw',
        remember: false,
      );
      expect(resC3.ok, isTrue);
      expect(storeC3.maofanMissing, isTrue);
      expect(resC3.message, contains('MaoFan'));
      storeC3.dispose();

      // Unknown package backend refuses to overwrite /etc/apk/repositories
      final unknownPkgClient = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final id = req['id'];
          if (params[1] == 'session' && params[2] == 'login') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, {'ubus_rpc_session': 'sid-pkg'}],
            });
          }
          return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [4]});
        },
      );
      await unknownPkgClient.login(
        baseUrl: 'http://10.0.0.1',
        username: 'root',
        password: 'pw',
      );
      expect(
        await unknownPkgClient.detectPackageBackend(),
        PackageBackend.unknown,
      );
      await expectLater(
        unknownPkgClient.savePackageFeeds(
          PackageBackend.unknown,
          distFeeds: '',
          customFeeds: '',
        ),
        throwsA(isA<UbusException>()),
      );
      unknownPkgClient.dispose();
    });

    testWidgets(
      'MaoFan 1.2.0 online updater works in MaofanSettingsPage (progress polling + pre-1.2.0 fallback)',
      (tester) async {
        expect(RouterStore.compareSemver('1.2.0', '1.1.0'), greaterThan(0));
        expect(RouterStore.compareSemver('1.2.0', '1.2.0'), 0);
        expect(RouterStore.compareSemver('1.1.9', '1.2.0'), lessThan(0));

        var statusCalls = 0;
        var upgradeStartedMirror = false;
        var simulatePre120 = false;
        var routerInstalledVersion = '1.1.0';

        final mfClient = UbusClient(
          postOverride: (uri, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List<dynamic>;
            final obj = params[1] as String;
            final method = params[2] as String;
            final args = (params[3] as Map).cast<String, dynamic>();
            final id = req['id'];
            Map<String, dynamic> ok(Object payload) => {
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, payload],
            };
            if (obj == 'session' && method == 'login') {
              return jsonEncode(ok({'ubus_rpc_session': 'sid-mf120'}));
            }
            if (obj == 'maofan' && method == 'snapshot') {
              return jsonEncode(
                ok({
                  ..._sampleSnapshotJson(),
                  'update': {
                    'enabled': true,
                    'version': routerInstalledVersion,
                    'url': 'https://mao.fan/openwrt/theme/latest.json',
                  },
                }),
              );
            }
            if (obj == 'maofan' && method == 'upgrade_start') {
              if (simulatePre120) {
                return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [3]});
              }
              upgradeStartedMirror = args['use_mirror'] == true;
              routerInstalledVersion = '1.2.0';
              return jsonEncode(
                ok({
                  'ok': true,
                  'started': true,
                  'running': true,
                  'message': '开始下载 MaoFan 1.2.0',
                }),
              );
            }
            if (obj == 'maofan' && method == 'upgrade_status') {
              if (simulatePre120) {
                return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [3]});
              }
              statusCalls++;
              if (statusCalls <= 1) {
                return jsonEncode(ok({'ok': true, 'state': 'idle'}));
              }
              return jsonEncode(
                ok({
                  'ok': true,
                  'state': 'done',
                  'step': 5,
                  'total': 5,
                  'percent': 100,
                  'version': '1.2.0',
                  'message': '升级完成',
                  'log': '[1/5] Downloading...\n[5/5] Reloading rpcd... Done',
                }),
              );
            }
            return jsonEncode(ok({}));
          },
        );

        final store = RouterStore(
          client: mfClient,
          prefs: PrefsStore.inMemory(),
        );
        await store.init();
        final loginRes = await store.login(
          baseUrl: 'http://10.0.0.1',
          user: 'root',
          password: 'secret',
          remember: false,
        );
        expect(loginRes.ok, isTrue);
        store.stopPolling();
        store.maofanInstalledVersion = '1.1.0';
        store.maofanLatestRelease = const MaofanReleaseInfo(
          version: '1.2.0',
          date: '2026-12-07',
          notes: ['新增 LuCI/uBus 在线一键升级'],
          installCmd: MaofanReleaseInfo.defaultInstallCmd,
        );

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final scheme = ui.ColorScheme.fromSeed(
          seedColor: const Color(0xFF2F6BFF),
          brightness: Brightness.light,
        );
        await tester.pumpWidget(
          ui.PrismApp(
            theme: ui.ThemeData(colorScheme: scheme),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              MaofanLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
            ],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              return ui.ViewScope(
                size: size,
                isMobile: size.width < 700,
                child: ui.KeyboardInsetHold(child: child!),
              );
            },
            home: MaofanSettingsPage(store: store),
          ),
        );
        await settle(tester);

        expect(find.text('Web 登录壁纸'), findsOneWidget);
        expect(find.text('无线状态查询方式 (Wi-Fi 7 兼容)'), findsOneWidget);
        expect(find.text('MTWiFi'), findsOneWidget);

        await tester.ensureVisible(find.text('MaoFan 在线更新'));
        await settle(tester);
        expect(find.text('MaoFan 在线更新'), findsOneWidget);
        expect(find.text('当前 v1.1.0'), findsOneWidget);
        expect(find.text('可更新 v1.2.0'), findsOneWidget);
        expect(find.text('使用国内加速镜像'), findsOneWidget);

        // Start online upgrade -> confirm dialog -> verify RPC & poll completion
        await tester.ensureVisible(find.text('立即在线升级至 v1.2.0'));
        await settle(tester);
        await tester.tap(find.text('立即在线升级至 v1.2.0'));
        await settle(tester);
        await tester.tap(find.text('开始升级'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(upgradeStartedMirror, isTrue);
        // Advance past 900ms poll timer
        await tester.pump(const Duration(milliseconds: 1100));
        await settle(tester);
        expect(find.text('升级完成'), findsAtLeastNWidgets(1));
        expect(find.text('步骤 5/5 · 100%'), findsOneWidget);
        expect(store.maofanInstalledVersion, '1.2.0');
        expect(tester.takeException(), isNull);

        // Also verify pre-1.2.0 ubus code 3 returns unsupported: true
        simulatePre120 = true;
        final preStatus = await store.fetchMaofanUpgradeStatus();
        expect(preStatus.unsupported, isTrue);
        final preStart = await store.startMaofanUpgrade();
        expect(preStart.unsupported, isTrue);

        store.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    test(
      'MaoFan 1.2.0 models, 15 device icons, custom_access, MLD guard, and hw_flows',
      () async {
        // 1. Hardware offload / SFE bypass acceleration detection
        final hwFlowsOnly = FeatureItem.fromJson({
          'enabled': false,
          'label': '硬件加速',
          'mode': 'sw',
          'hw_flows': true,
        }, '未开启加速');
        expect(hwFlowsOnly.hwFlows, isTrue);
        expect(hwFlowsOnly.hasBypassAccel, isTrue);

        final sfeMode = FeatureItem.fromJson({
          'enabled': true,
          'label': 'SFE',
          'mode': 'sfe',
        }, '未开启加速');
        expect(sfeMode.hasBypassAccel, isTrue);

        final swOnly = FeatureItem.fromJson({
          'enabled': true,
          'label': '软件加速',
          'mode': 'sw',
          'hw_flows': false,
        }, '未开启加速');
        expect(swOnly.hasBypassAccel, isFalse);

        // 2. ClientInfo custom_access & canKick safety for external AP/Mesh devices
        final meshWifiClient = ClientInfo.fromJson({
          'mac': 'aa:11:22:33:44:55',
          'name': 'Tapo-Cam',
          'hostname': 'Tapo-Cam',
          'custom_access': '5g',
          'access': 'Wi-Fi · 5 GHz',
          'online': true,
          'state': 'REACHABLE',
        });
        expect(meshWifiClient.customAccess, '5g');
        expect(meshWifiClient.isWifi, isTrue);
        expect(meshWifiClient.canKick, isFalse);
        expect(FormatUtils.resolveDeviceIconKey(meshWifiClient), 'camera');

        // 3. All 5 newly added MaoFan 1.2.0 device categories & icons
        final samples = <String, String>{
          'Win-Desktop-PC': 'desktop',
          'Hikvision-IPC': 'camera',
          'HP-Laser-1020': 'printer',
          'Gree-Aircon': 'ac',
          'Proxmox-Docker': 'docker',
        };
        final choiceKeys = FormatUtils.deviceIconChoices.map((e) => e.$1).toSet();
        for (final entry in samples.entries) {
          final c = ClientInfo.fromJson({
            'mac': '00:11:22:33:44:55',
            'name': entry.key,
            'hostname': entry.key,
            'online': true,
            'state': 'REACHABLE',
            'access': '有线',
          });
          expect(FormatUtils.resolveDeviceIconKey(c), entry.value);
          expect(choiceKeys.contains(entry.value), isTrue);
          expect(AppIcons.forDeviceCategory(entry.value), isNot(AppIcons.devices));
        }

        // 4. Official install commands never point to 404 mao.fan/install.sh
        expect(MaofanReleaseInfo.defaultInstallCmd, contains('ghfast.top'));
        expect(MaofanReleaseInfo.defaultInstallCmd, contains('install.sh'));
        expect(
          MaofanReleaseInfo.defaultInstallCmd,
          isNot(contains('mao.fan/openwrt/theme/install.sh')),
        );
        expect(
          MaofanReleaseInfo.directInstallCmd,
          contains('raw.githubusercontent.com/huladabang/luci-theme-maofan'),
        );

        // 5. device_save forwards `access` & MLD Wi-Fi 7 skips direct iwinfo ubus
        Map<String, dynamic>? savedDeviceParams;
        var iwinfoCalled = false;
        final mockClient = UbusClient(
          postOverride: (_, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final id = req['id'];
            final p = req['params'] as List<dynamic>;
            final obj = p[1] as String;
            final method = p[2] as String;
            final args = Map<String, dynamic>.from(p[3] as Map);
            Map<String, dynamic> ok(Object payload) => {
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, payload],
            };
            if (obj == 'session' && method == 'login') {
              return jsonEncode(ok({'ubus_rpc_session': 'sid-mld-test'}));
            }
            if (obj == 'iwinfo') {
              iwinfoCalled = true;
              throw StateError('iwinfo must not be called for Wi-Fi 7 MLD');
            }
            if (obj == 'maofan' && method == 'device_save') {
              savedDeviceParams = args;
              return jsonEncode(ok({'ok': true}));
            }
            return jsonEncode(ok({}));
          },
        );
        await mockClient.login(
          baseUrl: 'http://10.0.0.1',
          username: 'root',
          password: 'secret',
        );
        final saveRes = await mockClient.saveDevice(
          mac: 'aa:11:22:33:44:55',
          name: '客厅摄像头',
          icon: 'camera',
          access: '2.4g',
        );
        expect(saveRes.ok, isTrue);
        expect(savedDeviceParams?['access'], '2.4g');
        expect(savedDeviceParams?['icon'], 'camera');

        expect(UbusClient.isMldWirelessDevice('mld-wifi0'), isTrue);
        expect(UbusClient.isMldWirelessDevice('phy0-ap0'), isFalse);
        final caps = await mockClient.fetchWirelessCapabilities('mld-wifi0');
        expect(caps.loaded, isFalse);
        expect(iwinfoCalled, isFalse);
        expect(mockClient.detectedMldWifi, isTrue);
        mockClient.dispose();
      },
    );

    test(
      'Performance & memory helpers: TabVisibilityListenable, decodeJsonSmart, buildClientItems cache & handleMemoryPressure',
      () async {
        // 1. TabVisibilityListenable suppresses offscreen notifications and flushes once when visible
        final source = ValueNotifier<int>(0);
        final activeTab = ValueNotifier<int>(0);
        final gate = TabVisibilityListenable(
          sources: [source],
          activeTabListenable: activeTab,
          tabIndex: 1,
        );
        var notifyCount = 0;
        gate.addListener(() => notifyCount++);

        // Offscreen (activeTab=0, tabIndex=1): multiple ticks cause zero notifications
        expect(gate.isVisible, isFalse);
        source.value = 1;
        source.value = 2;
        source.value = 3;
        expect(notifyCount, 0);

        // Switching to tab 1 flushes pending dirty state exactly once
        activeTab.value = 1;
        expect(gate.isVisible, isTrue);
        expect(notifyCount, 1);

        // While visible, updates pass through immediately
        source.value = 4;
        expect(notifyCount, 2);

        // Switching away and back with no new updates does not trigger redundant notify
        activeTab.value = 2;
        expect(gate.isVisible, isFalse);
        activeTab.value = 1;
        expect(notifyCount, 2);

        gate.dispose();
        source.dispose();
        activeTab.dispose();

        // 2. decodeJsonSmart works for both small inline JSON and large isolate JSON (> 24 KB)
        final small = await decodeJsonSmart('{"ok":true,"n":42}');
        expect((small as Map)['n'], 42);

        final bigItems = List.generate(
          450,
          (i) => {'id': i, 'name': 'package-entry-$i', 'desc': 'x' * 50},
        );
        final bigRaw = jsonEncode({'items': bigItems});
        expect(bigRaw.length, greaterThanOrEqualTo(kIsolateJsonThreshold));
        final decodedBig = await decodeJsonSmart(bigRaw);
        expect(((decodedBig as Map)['items'] as List).length, 450);

        // 3. RouterStore.buildClientItems memoizes per snapshot and handleMemoryPressure trims buffers
        final store = RouterStore(
          client: UbusClient(
            postOverride: (_, _) async =>
                jsonEncode({'jsonrpc': '2.0', 'id': 1, 'result': [0, {}]}),
          ),
          prefs: PrefsStore.inMemory(),
        );
        await store.init();
        store.snapshot = SnapshotResponse.fromJson(_sampleSnapshotJson());
        final first = store.buildClientItems(online: true);
        final second = store.buildClientItems(online: true);
        expect(identical(first, second), isTrue);

        // Different sort mode computes a distinct cached entry
        final byName = store.buildClientItems(
          online: true,
          sortBy: ClientSortMode.name,
        );
        expect(identical(first, byName), isFalse);

        // Replacing snapshot invalidates the memoized list
        store.snapshot = SnapshotResponse.fromJson(_sampleSnapshotJson());
        final afterRefresh = store.buildClientItems(online: true);
        expect(identical(first, afterRefresh), isFalse);

        // handleMemoryPressure trims reconstructible secondary buffers
        store.connections = const ConnectionsResponse(
          time: 1,
          summary: ConnectionsSummary(total: 1),
        );
        store.syslog = const [SyslogEntry(text: 'kern.info test')];
        store.routerPackages = const [
          RouterPackage(
            name: 'luci-theme-maofan',
            version: '1.2.0',
            installed: true,
          ),
        ];
        store.realtimeStats = const RealtimeStatsSnapshot(
          loadPoints: [
            RealtimeSeriesPoint(timestamp: 1, values: [0.1, 0.1, 0.1]),
          ],
        );
        store.handleMemoryPressure();
        expect(store.connections, isNull);
        expect(store.syslog, isEmpty);
        expect(store.routerPackages, isEmpty);
        expect(store.realtimeStats.loadPoints, isEmpty);

        store.dispose();
      },
    );

    test(
      'DemoRouterBackend, profile management (reorder/delete/reset), and DemoMihomoClient',
      () async {
        final store = RouterStore(
          client: UbusClient(
            postOverride: (_, _) async => jsonEncode({
              'jsonrpc': '2.0',
              'id': 1,
              'result': [0, {}],
            }),
          ),
          prefs: PrefsStore.inMemory(),
        );
        await store.init();
        expect(store.routerProfiles.length, 1);

        // 1. Add two demo routers, reorder, and delete the second one
        final demo1 = await store.addDemoRouterProfile();
        final demo2 = await store.addDemoRouterProfile();
        expect(demo1.isDemo, isTrue);
        expect(demo1.logoKey, 'flask');
        expect(demo1.name, '测试路由器');
        expect(demo2.name, '测试路由器 2');
        expect(store.routerProfiles.length, 3);

        // Move demo2 (index 2) to index 0
        await store.reorderRouterProfiles(2, 0);
        expect(store.routerProfiles.first.id, demo2.id);

        final delDemo2 = await store.deleteRouterProfile(demo2.id);
        expect(delDemo2.ok, isTrue);
        expect(store.routerProfiles.length, 2);

        // 2. Switch into Demo Router and verify full stateful simulation
        final sw = await store.switchRouterProfile(demo1);
        expect(sw.ok, isTrue);
        expect(store.isDemoActive, isTrue);
        expect(store.client.isDemo, isTrue);
        expect(store.snapshot, isNotNull);
        expect(store.snapshot!.clients.length, greaterThanOrEqualTo(8));
        expect(store.snapshot!.radios.length, greaterThanOrEqualTo(2));

        // Active demo profile cannot be deleted while active
        final delActive = await store.deleteRouterProfile(demo1.id);
        expect(delActive.ok, isFalse);

        // Interactive mutation: toggle Wi-Fi off & verify persistence
        await store.refreshNetwork();
        expect(store.wifiConfigs.length, greaterThanOrEqualTo(2));
        final firstWifi = store.wifiConfigs.firstWhere((w) => !w.disabled);
        final tog = await store.toggleWifi(firstWifi, false);
        expect(tog.ok, isTrue);
        expect(
          store.wifiConfigs
              .firstWhere((w) => w.ifaceSection == firstWifi.ifaceSection)
              .disabled,
          isTrue,
        );

        // Interactive mutation: rename a client & change its icon category
        final mac = store.snapshot!.clients.first.mac;
        final devSave = await store.saveDeviceMeta(
          mac: mac,
          name: '客厅测试手机',
          icon: 'phone',
          access: 'wifi',
        );
        expect(devSave.ok, isTrue);
        expect(
          store.snapshot!.clients.firstWhere((c) => c.mac == mac).name,
          '客厅测试手机',
        );

        // Interactive mutation: packages & MaoFan update check
        await store.refreshPackages();
        expect(store.routerPackages.length, greaterThanOrEqualTo(15));
        final upd = await store.checkMaofanUpdate();
        expect(upd.ok, isTrue);
        expect(upd.hasUpdate, isTrue);

        // Interactive OpenClash + DemoMihomoClient
        await store.refreshApps();
        expect(store.openClash.installed, isTrue);
        expect(store.openClash.running, isTrue);
        final oc = OpenClashController(store: store);
        await oc.refreshAll();
        expect(oc.mihomoConnected, isTrue);
        expect(oc.proxies.containsKey('🚀 节点选择'), isTrue);
        final selRes = await oc.selectProxy('🚀 节点选择', '🇯🇵 东京 BGP 01');
        expect(selRes.ok, isTrue);
        expect(oc.proxies['🚀 节点选择']?.now, '🇯🇵 东京 BGP 01');
        final dnsRes = await oc.queryDns('example.com', 'A');
        expect(dnsRes.answers, isNotEmpty);
        oc.dispose();

        // Interactive demo SSH shell
        final demoBackend = store.activeDemoBackend!;
        expect(demoBackend.runShellCommand('uname -a'), contains('MyWRT-Demo'));
        expect(demoBackend.runShellCommand('help'), contains('uci show'));

        // Reset demo state restores mutated Wi-Fi back to enabled
        final resetRes = await store.resetDemoRouterState(demo1.id);
        expect(resetRes.ok, isTrue);
        await store.refreshNetwork();
        expect(
          store.wifiConfigs
              .firstWhere((w) => w.ifaceSection == firstWifi.ifaceSection)
              .disabled,
          isFalse,
        );

        // Connection test on demo profile succeeds locally
        final connTest = await store.testRouterProfile(demo1);
        expect(connTest.allOk, isTrue);

        store.dispose();
      },
    );

    testWidgets(
      'Router list fused management menu adds demo router and toggles manage mode',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = RouterStore(
          client: UbusClient(
            postOverride: (_, body) async {
              final req = jsonDecode(body) as Map<String, dynamic>;
              final params = req['params'] as List;
              final obj = params[1].toString();
              final method = params[2].toString();
              if (obj == 'session' && method == 'login') {
                return jsonEncode({
                  'jsonrpc': '2.0',
                  'id': req['id'],
                  'result': [0, {'ubus_rpc_session': 'sid_manage_test'}],
                });
              }
              if (obj == 'maofan' && method == 'snapshot') {
                return jsonEncode({
                  'jsonrpc': '2.0',
                  'id': req['id'],
                  'result': [0, _sampleSnapshotJson()],
                });
              }
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {}],
              });
            },
          ),
          prefs: PrefsStore.inMemory(),
        );
        await store.init();
        await store.login(
          baseUrl: 'http://10.0.0.1',
          user: 'root',
          password: 'pw',
          remember: true,
        );
        store.stopPolling();

        await tester.pumpWidget(MaofanRouterApp(store: store));
        await settle(tester);

        // Open Router List sheet via top-left router pill
        await tester.tap(find.text(store.activeRouterDisplayName).first);
        await settle(tester);
        expect(find.text('路由器列表'), findsOneWidget);

        // Open fused management menu next to Add (+) and trigger Test Mode
        await tester.tap(find.byTooltip('管理'));
        await settle(tester);
        expect(find.text('管理'), findsOneWidget);
        expect(find.text('测试模式'), findsOneWidget);

        await tester.tap(find.text('测试模式'));
        await settle(tester);
        expect(find.text('测试路由器'), findsOneWidget);
        expect(find.text('测试'), findsOneWidget);

        // Re-open menu and enter Management Mode (reorder + delete)
        await tester.tap(find.byTooltip('管理'));
        await settle(tester);
        await tester.tap(find.text('管理'));
        await settle(tester);
        expect(find.text('管理路由器'), findsOneWidget);
        expect(find.byTooltip('完成'), findsOneWidget);
        expect(find.byTooltip('删除路由器'), findsOneWidget);

        // Exit Management Mode back to normal Router List
        await tester.tap(find.byTooltip('完成'));
        await settle(tester);
        expect(find.text('路由器列表'), findsOneWidget);

        store.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
        await settle(tester);
      },
    );

    test(
      'uci.commit automatically uses uci.apply on the same session when ACL omits commit',
      () async {
        final calls = <({String sid, String obj, String method, Map<String, dynamic> args})>[];
        var loginCount = 0;
        final client = UbusClient(
          postOverride: (_, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List;
            final sid = params[0].toString();
            final obj = params[1].toString();
            final method = params[2].toString();
            final args = Map<String, dynamic>.from(params[3] as Map);
            calls.add((sid: sid, obj: obj, method: method, args: args));

            if (obj == 'session' && method == 'login') {
              loginCount++;
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [
                  0,
                  {
                    'ubus_rpc_session': 'sid_modern_$loginCount',
                    'acls': {
                      'ubus': {
                        'uci': [
                          'add',
                          'apply',
                          'changes',
                          'confirm',
                          'delete',
                          'get',
                          'order',
                          'rename',
                          'set',
                        ],
                      },
                    },
                  },
                ],
              });
            }
            if (obj == 'uci' && method == 'commit') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'error': {'code': -32002, 'message': 'Access denied'},
              });
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': req['id'],
              'result': [0, {}],
            });
          },
        );

        await client.login(
          baseUrl: 'http://10.0.0.1',
          username: 'root',
          password: 'pw',
        );
        await client.uciSetValues('autoreboot', 'cfg016bf2', {'enabled': '0'});
        await client.uciCommit('autoreboot');

        expect(loginCount, 1);
        expect(
          calls.any((c) => c.obj == 'uci' && c.method == 'commit'),
          isFalse,
        );
        final applyCall = calls.lastWhere(
          (c) => c.obj == 'uci' && c.method == 'apply',
        );
        expect(applyCall.sid, 'sid_modern_1');
        expect(applyCall.args['rollback'], isFalse);

        // Also verify dynamic fallback when ACL map is absent and commit returns -32002
        final fallbackCalls = <({String sid, String method})>[];
        var fbLogins = 0;
        final fbClient = UbusClient(
          postOverride: (_, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List;
            final sid = params[0].toString();
            final obj = params[1].toString();
            final method = params[2].toString();
            if (obj == 'session' && method == 'login') {
              fbLogins++;
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'ubus_rpc_session': 'sid_fb_$fbLogins'}],
              });
            }
            if (obj == 'uci') {
              fallbackCalls.add((sid: sid, method: method));
              if (method == 'commit') {
                return jsonEncode({
                  'jsonrpc': '2.0',
                  'id': req['id'],
                  'error': {'code': -32002, 'message': 'Access denied'},
                });
              }
              if (method == 'apply') {
                // Status 5 (NO_DATA) when saving unchanged values must be a clean no-op
                return jsonEncode({
                  'jsonrpc': '2.0',
                  'id': req['id'],
                  'result': [5],
                });
              }
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': req['id'],
              'result': [0, {}],
            });
          },
        );
        await fbClient.login(
          baseUrl: 'http://10.0.0.1',
          username: 'root',
          password: 'pw',
        );
        await fbClient.uciCommit('autoreboot');
        expect(fbLogins, 1);
        expect(fallbackCalls.map((e) => '${e.sid}:${e.method}').toList(), [
          'sid_fb_1:commit',
          'sid_fb_1:apply',
        ]);
      },
    );

    test(
      'ScheduledReboot supports both ImmortalWrt schedule and LEDE login schemas',
      () async {
        // 1. ImmortalWrt schedule schema (`enabled`, `week: '*'`, `0=Sunday`, `month/day`)
        Map<String, dynamic>? savedSetArgs;
        Map<String, dynamic>? savedAddArgs;
        String? deletedOpt;
        var execRestarted = false;
        final immClient = UbusClient(
          postOverride: (_, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List;
            final obj = params[1].toString();
            final method = params[2].toString();
            final args = Map<String, dynamic>.from(params[3] as Map);
            if (obj == 'session' && method == 'login') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'ubus_rpc_session': 'sid_imm'}],
              });
            }
            if (obj == 'uci' && method == 'get' && args['config'] == 'autoreboot') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [
                  0,
                  {
                    'values': {
                      'cfg026bf2': {
                        '.type': 'schedule',
                        '.index': 1,
                        'enabled': '0',
                        'week': '0',
                        'hour': '3',
                        'minute': '15',
                        'month': '*',
                        'day': '*',
                      },
                      'cfg016bf2': {
                        '.type': 'schedule',
                        '.index': 0,
                        'enabled': '1',
                        'enable': '0', // stale legacy key must not override `enabled`
                        'week': '*',
                        'hour': '2',
                        'minute': '0',
                        'month': '*',
                        'day': '*',
                      },
                    },
                  },
                ],
              });
            }
            if (obj == 'uci' && method == 'set') {
              savedSetArgs = args;
            }
            if (obj == 'uci' && method == 'add') {
              savedAddArgs = args;
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'section': 'cfg036bf2'}],
              });
            }
            if (obj == 'uci' && method == 'delete' && args['option'] != null) {
              deletedOpt = args['option'].toString();
            }
            if (obj == 'file' &&
                method == 'exec' &&
                args['command'] == '/etc/init.d/autoreboot') {
              execRestarted = true;
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'code': 0, 'stdout': '', 'stderr': ''}],
              });
            }
            if (obj == 'rc' && method == 'list') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'cron': {'running': true}}],
              });
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': req['id'],
              'result': [0, {}],
            });
          },
        );
        await immClient.login(
          baseUrl: 'http://10.0.0.1',
          username: 'root',
          password: 'pw',
        );

        final state = await immClient.fetchScheduledReboot();
        expect(state.schema, AutorebootSchema.schedule);
        expect(state.rules.length, 2);
        // Sorted by `.index`
        expect(state.rules[0].section, 'cfg016bf2');
        expect(state.rules[0].enabled, isTrue);
        expect(state.rules[0].week, '*');
        expect(state.rules[0].weekLabel, '每天');
        expect(state.rules[1].section, 'cfg026bf2');
        expect(state.rules[1].enabled, isFalse);
        expect(state.rules[1].week, '0');
        expect(state.rules[1].weekLabel, '周日');

        // Edit existing schedule rule
        await immClient.saveAutorebootRule(
          state.rules[0].copyWith(enabled: false, week: '4', hour: 5, minute: 30),
          schema: state.schema,
        );
        expect(savedSetArgs?['section'], 'cfg016bf2');
        expect(savedSetArgs?['values'], {
          'enabled': '0',
          'week': '4',
          'hour': '5',
          'minute': '30',
          'month': '*',
          'day': '*',
        });
        expect(deletedOpt, 'enable');
        expect(execRestarted, isTrue);

        // Add new schedule rule
        await immClient.saveAutorebootRule(
          const AutorebootRule(section: '', enabled: true, week: '*', hour: 4, minute: 0),
          schema: state.schema,
        );
        expect(savedAddArgs?['type'], 'schedule');
        expect(savedAddArgs?['values'], {
          'enabled': '1',
          'week': '*',
          'hour': '4',
          'minute': '0',
          'month': '*',
          'day': '*',
        });

        // 2. Legacy LEDE login schema (`enable`, `week: '7'` == 每天)
        Map<String, dynamic>? ledeAddArgs;
        final ledeClient = UbusClient(
          postOverride: (_, body) async {
            final req = jsonDecode(body) as Map<String, dynamic>;
            final params = req['params'] as List;
            final obj = params[1].toString();
            final method = params[2].toString();
            final args = Map<String, dynamic>.from(params[3] as Map);
            if (obj == 'session' && method == 'login') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'ubus_rpc_session': 'sid_lede'}],
              });
            }
            if (obj == 'uci' && method == 'get' && args['config'] == 'autoreboot') {
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [
                  0,
                  {
                    'values': {
                      'cfg01': {
                        '.type': 'login',
                        'enable': '1',
                        'week': '7',
                        'hour': '4',
                        'minute': '30',
                      },
                    },
                  },
                ],
              });
            }
            if (obj == 'uci' && method == 'add') {
              ledeAddArgs = args;
              return jsonEncode({
                'jsonrpc': '2.0',
                'id': req['id'],
                'result': [0, {'section': 'cfg02'}],
              });
            }
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': req['id'],
              'result': [0, {}],
            });
          },
        );
        await ledeClient.login(
          baseUrl: 'http://10.0.0.1',
          username: 'root',
          password: 'pw',
        );
        final ledeState = await ledeClient.fetchScheduledReboot();
        expect(ledeState.schema, AutorebootSchema.login);
        expect(ledeState.rules.single.week, '*');
        expect(ledeState.rules.single.weekLabel, '每天');

        await ledeClient.saveAutorebootRule(
          const AutorebootRule(section: '', enabled: true, week: '*', hour: 5, minute: 0),
          schema: ledeState.schema,
        );
        expect(ledeAddArgs?['type'], 'login');
        expect(ledeAddArgs?['values'], {
          'enable': '1',
          'week': '7',
          'hour': '5',
          'minute': '0',
        });
      },
    );
  });

  group('Error Code Diagnostics & Hint Dialog', () {
    setUp(resetErrorCodeDialogState);

    test('UbusClient handles JSON-RPC -32000 for MaoFan and generic objects', () async {
      final client = UbusClient(
        postOverride: (uri, body) async {
          final req = jsonDecode(body) as Map<String, dynamic>;
          final params = req['params'] as List<dynamic>;
          final obj = params[1] as String;
          final method = params[2] as String;
          final id = req['id'];
          if (obj == 'session' && method == 'login') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': [0, {'ubus_rpc_session': 'sid-32000'}],
            });
          }
          if (obj == 'maofan' || obj == 'openclash') {
            return jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'error': {'code': -32000, 'message': 'Object not found'},
            });
          }
          return jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': [0, {}]});
        },
      );
      await client.login(baseUrl: 'http://10.0.0.1', username: 'root', password: 'pw');

      await expectLater(
        client.fetchSnapshotWithRaw(),
        throwsA(
          isA<UbusException>()
              .having((e) => e.code, 'code', -32000)
              .having((e) => e.message, 'message', contains('MaoFan'))
              .having((e) => e.message, 'message', contains('-32000')),
        ),
      );

      await expectLater(
        client.call('openclash', 'status'),
        throwsA(
          isA<UbusException>()
              .having((e) => e.code, 'code', -32000)
              .having((e) => e.message, 'message', contains('未找到接口对象 openclash'))
              .having((e) => e.message, 'message', contains('-32000')),
        ),
      );
      client.dispose();
    });

    test('ErrorCodeHint resolves JSON-RPC, uBus, HTTP codes and ignores plain notices', () {
      final maofan32000 = ErrorCodeHint.resolve(
        '${UbusClient.maofanRequiredMessage} (-32000)',
      );
      expect(maofan32000, isNotNull);
      expect(maofan32000!.code, -32000);
      expect(maofan32000.codeLabel, '-32000');
      expect(maofan32000.title, contains('MaoFan'));

      final generic32000 = ErrorCodeHint.resolve('Object not found (-32000)');
      expect(generic32000, isNotNull);
      expect(generic32000!.code, -32000);
      expect(generic32000.title, contains('uBus'));

      final unsigned32000 = ErrorCodeHint.resolve('报错32000');
      expect(unsigned32000, isNotNull);
      expect(unsigned32000!.code, -32000);

      final acl32002 = ErrorCodeHint.resolve(
        '路由器 rpcd 未授权执行 uci.set (-32002)',
      );
      expect(acl32002, isNotNull);
      expect(acl32002!.code, -32002);
      expect(acl32002.title, contains('rpcd'));

      final ubus6 = ErrorCodeHint.resolve('访问权限不足或会话已过期 (uci.set, ubus 6)');
      expect(ubus6, isNotNull);
      expect(ubus6!.code, 6);
      expect(ubus6.codeLabel, 'ubus 6');

      final http404 = ErrorCodeHint.resolve('路由器 HTTP 响应异常 (404)');
      expect(http404, isNotNull);
      expect(http404!.code, 404);
      expect(http404.codeLabel, 'HTTP 404');

      expect(ErrorCodeHint.resolve('请先填写路由器 IP 或域名'), isNull);
      expect(ErrorCodeHint.resolve('连接路由器超时，请检查局域网连接与地址'), isNull);
      expect(ErrorCodeHint.resolve('已保存 192.168.1.1 (12ms)'), isNull);
    });

    testWidgets(
      'showToast with error code opens Prism UI diagnostic dialog and plain error does not',
      (WidgetTester tester) async {
        late BuildContext hostContext;
        final scheme = ui.ColorScheme.fromSeed(
          seedColor: const Color(0xFF007AFF),
          brightness: Brightness.light,
        );
        await tester.pumpWidget(
          ui.PrismApp(
            title: 'MyWRT Test',
            theme: ui.ThemeData(colorScheme: scheme),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              MaofanLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
            ],
            home: Builder(
              builder: (context) {
                hostContext = context;
                return const ui.Surface(child: SizedBox.expand());
              },
            ),
          ),
        );
        await tester.pump();

        // Plain error message without an error code should NOT pop a dialog.
        showToast(
          hostContext,
          '请先填写路由器 IP 或域名',
          level: ui.BannerLevel.error,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('我知道了'), findsNothing);

        // Error message containing -32000 should automatically pop the hint dialog.
        showToast(
          hostContext,
          '未找到接口对象 openclash (-32000)',
          level: ui.BannerLevel.error,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('未找到 uBus 接口对象'), findsOneWidget);
        expect(find.text('-32000'), findsOneWidget);
        expect(find.text('常见原因'), findsOneWidget);
        expect(find.text('排查建议'), findsOneWidget);
        expect(find.text('复制报错'), findsOneWidget);
        expect(find.text('我知道了'), findsOneWidget);

        await tester.tap(find.text('我知道了'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('未找到 uBus 接口对象'), findsNothing);
        // Drain BannerHost auto-dismiss timer cleanly.
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      'AppSettingsPage supports auto/manual app update check, Appearance page, and About page',
      (WidgetTester tester) async {
        var fetchCalls = 0;
        final prefs = PrefsStore.inMemory();
        final store = RouterStore(
          prefs: prefs,
          appReleaseFetcher: () async {
            fetchCalls++;
            return const AppReleaseInfo(
              version: '9.9.9',
              tagName: 'v9.9.9',
              name: 'MyWRT v9.9.9',
              notes: ['新增节点组图标库', '新增错误代码诊断弹窗'],
              htmlUrl: 'https://github.com/liuayueeryuan0313/MyWRT/releases/tag/v9.9.9',
              apkDownloadUrl: 'https://github.com/liuayueeryuan0313/MyWRT/releases/download/v9.9.9/MyWRT-v9.9.9-arm64.apk',
              publishedDate: '2026-12-10',
            );
          },
        );
        addTearDown(store.dispose);

        // Auto-check fires once on init when enabled by default.
        await store.init();
        await tester.pump();
        expect(store.autoCheckAppUpdate, isTrue);
        expect(fetchCalls, 1);
        expect(store.hasAppUpdate, isTrue);

        await store.setThemeModeKey('dark');
        await store.setSeedArgb(0xFFE35D97);
        expect(prefs.getInt('seedArgb'), 0xFFE35D97.toSigned(32));
        expect(RouterStore.compareSemver('1.7.0.261220(2)', '1.7.0.261220(1)'), greaterThan(0));

        // Disabling auto-check persists and skips check on next launch.
        await store.setAutoCheckAppUpdate(false);
        expect(prefs.getBool('autoCheckAppUpdate', fallback: true), isFalse);
        final store2 = RouterStore(
          prefs: prefs,
          appReleaseFetcher: () async {
            fetchCalls++;
            return null;
          },
        );
        addTearDown(store2.dispose);
        await store2.init();
        expect(store2.seedArgb, 0xFFE35D97);
        expect(store2.themeModeKey, 'dark');
        expect(fetchCalls, 1);

        final scheme = ui.ColorScheme.fromSeed(
          seedColor: const Color(0xFF2F6BFF),
          brightness: Brightness.light,
        );
        await tester.pumpWidget(
          ui.PrismApp(
            title: 'Settings Test',
            theme: ui.ThemeData(colorScheme: scheme),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              MaofanLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
            ],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              return ui.ViewScope(
                size: size,
                isMobile: size.width < 700,
                child: child!,
              );
            },
            home: AppSettingsPage(store: store),
          ),
        );
        await tester.pump();

        expect(find.text('外观'), findsOneWidget);
        expect(find.text('关于'), findsOneWidget);
        expect(find.text('检查更新'), findsNothing);
        expect(find.text('刷新周期'), findsNothing);

        // Navigate into About page and verify all required sections.
        await tester.ensureVisible(find.text('关于'));
        await tester.pump();
        await tester.tap(find.text('关于'));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }

        expect(find.text('MyWRT'), findsOneWidget);
        expect(find.text('检查更新'), findsOneWidget);
        expect(find.text('每次打开自动检查更新'), findsOneWidget);
        expect(find.text('新版本 v9.9.9'), findsOneWidget);
        expect(find.text('前往下载'), findsOneWidget);
        await tester.ensureVisible(find.text('立即检查'));
        await tester.pump();

        // Trigger manual check button.
        await tester.tap(find.text('立即检查'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(fetchCalls, 2);
        await store.setAutoCheckAppUpdate(true);
        await tester.pump();
        expect(fetchCalls, 3);

        expect(find.text('项目主页'), findsOneWidget);
        expect(find.text('反馈（Issues）'), findsOneWidget);
        expect(find.text('开发者主页'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('版权声明'),
          300,
          scrollable: find.descendant(
            of: find.byType(AboutPage),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('第三方库声明'), findsOneWidget);
        expect(find.text('版权声明'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    test(
      'AppLogger retains strictly the latest 3 app launches, redacts secrets, and builds export text',
      () async {
        final prefs = PrefsStore.inMemory();
        final logger = AppLogger.instance;
        logger.resetForTest();
        addTearDown(logger.resetForTest);

        // Simulate 4 consecutive app launches.
        for (var i = 1; i <= 4; i++) {
          await logger.init(prefs, appVersion: 'v1.5.9 ($i)', platformLabel: 'android');
          logger.info('Test', 'Launch #$i event password=supersecret token=abc123');
          await logger.flush();
        }

        expect(logger.sessionCount, 3);
        expect(logger.sessions.map((s) => s.appVersion).toList(), [
          'v1.5.9 (2)',
          'v1.5.9 (3)',
          'v1.5.9 (4)',
        ]);

        final exported = logger.buildExportText();
        expect(exported, isNot(contains('Launch #1 event')));
        expect(exported, contains('Launch #2 event'));
        expect(exported, contains('Launch #4 event'));
        expect(exported, isNot(contains('supersecret')));
        expect(exported, isNot(contains('abc123')));
        expect(exported, contains('password=***'));
        expect(exported, contains('token=***'));
      },
    );

    testWidgets(
      'TopThemeGradient renders in light & dark themes and AppSettingsPage shows log export controls',
      (WidgetTester tester) async {
        final prefs = PrefsStore.inMemory();
        final store = RouterStore(prefs: prefs);
        addTearDown(store.dispose);
        await store.init();

        for (final brightness in const [Brightness.light, Brightness.dark]) {
          final scheme = ui.ColorScheme.fromSeed(
            seedColor: const Color(0xFF7C5CFF),
            brightness: brightness,
          );
          await tester.pumpWidget(
            ui.PrismApp(
              title: 'Theme Gradient Test',
              theme: ui.ThemeData(colorScheme: scheme),
              locale: const Locale('zh', 'CN'),
              supportedLocales: const [Locale('zh', 'CN')],
              localizationsDelegates: const [
                MaofanLocalizationsDelegate(),
                GlobalWidgetsLocalizations.delegate,
              ],
              builder: (context, child) {
                final size = MediaQuery.sizeOf(context);
                return ui.ViewScope(
                  size: size,
                  isMobile: size.width < 700,
                  child: child!,
                );
              },
              home: AppSettingsPage(store: store),
            ),
          );
          await tester.pump();
          expect(find.byType(TopThemeGradient), findsOneWidget);
          expect(find.text('运行日志'), findsOneWidget);
          expect(find.text('查看日志'), findsOneWidget);
          expect(find.text('导出日志'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    test(
      'QrMatrix encodes ISO/IEC 18004 QR codes (V1-V10) with zero RS syndrome and exact UTF-8 round-trip decode',
      () {
        // Verify Wi-Fi payload escaping per Wi-Fi Alliance / ZXing spec
        expect(
          WifiQrFormatter.buildPayload(
            ssid: r'My;WiFi:5G\Home',
            password: r'p@ss;word:"123"',
            encryption: 'sae-mixed',
            hidden: true,
          ),
          r'WIFI:T:WPA;S:My\;WiFi\:5G\\Home;P:p@ss\;word\:\"123\";H:true;;',
        );
        expect(
          WifiQrFormatter.buildPayload(
            ssid: 'GuestOpen',
            password: '',
            encryption: 'none',
          ),
          'WIFI:T:nopass;S:GuestOpen;;',
        );

        // Independent round-trip decoder verifying format BCH, finder patterns,
        // unmasking, block de-interleaving, GF(256) RS syndromes, and UTF-8 text.
        int gfMul(int x, int y) {
          var z = 0;
          for (var i = 7; i >= 0; i--) {
            z = (z << 1) ^ ((z >> 7) * 0x11D);
            if (((y >> i) & 1) == 1) z ^= x;
          }
          return z;
        }

        const specs = [
          (v: 1, total: 16, ecc: 10, g1b: 1, g1d: 16, g2b: 0, g2d: 0),
          (v: 2, total: 28, ecc: 16, g1b: 1, g1d: 28, g2b: 0, g2d: 0),
          (v: 3, total: 44, ecc: 26, g1b: 1, g1d: 44, g2b: 0, g2d: 0),
          (v: 4, total: 64, ecc: 18, g1b: 2, g1d: 32, g2b: 0, g2d: 0),
          (v: 5, total: 86, ecc: 24, g1b: 2, g1d: 43, g2b: 0, g2d: 0),
          (v: 6, total: 108, ecc: 16, g1b: 4, g1d: 27, g2b: 0, g2d: 0),
          (v: 7, total: 124, ecc: 18, g1b: 4, g1d: 31, g2b: 0, g2d: 0),
          (v: 8, total: 154, ecc: 22, g1b: 2, g1d: 38, g2b: 2, g2d: 39),
          (v: 9, total: 182, ecc: 22, g1b: 3, g1d: 36, g2b: 2, g2d: 37),
          (v: 10, total: 216, ecc: 26, g1b: 4, g1d: 43, g2b: 1, g2d: 44),
        ];
        const alignMap = {
          1: <int>[],
          2: [6, 18],
          3: [6, 22],
          4: [6, 26],
          5: [6, 30],
          6: [6, 34],
          7: [6, 22, 38],
          8: [6, 24, 42],
          9: [6, 26, 46],
          10: [6, 28, 50],
        };

        String decodeMatrix(QrMatrix q) {
          final size = q.size;
          final v = q.version;
          // 1. Read format bits from top-left and verify BCH(15,5)
          var fmt = 0;
          for (var i = 0; i <= 5; i++) {
            fmt = (fmt << 1) | (q.isDark(8, i) ? 1 : 0);
          }
          fmt = (fmt << 1) | (q.isDark(8, 7) ? 1 : 0);
          fmt = (fmt << 1) | (q.isDark(8, 8) ? 1 : 0);
          fmt = (fmt << 1) | (q.isDark(7, 8) ? 1 : 0);
          for (var i = 5; i >= 0; i--) {
            fmt = (fmt << 1) | (q.isDark(i, 8) ? 1 : 0);
          }
          final unmaskedFmt = fmt ^ 0x5412;
          final eccLevel = (unmaskedFmt >> 13) & 3;
          final mask = (unmaskedFmt >> 10) & 7;
          expect(eccLevel, 0, reason: 'ECC level M = 00');
          expect(q.isDark(4 * v + 9, 8), isTrue, reason: 'Mandatory dark module');

          // 2. Mark function modules to extract data bits
          final isFunc = List<bool>.filled(size * size, false);
          void markFinder(int top, int left) {
            for (var dr = -1; dr <= 7; dr++) {
              for (var dc = -1; dc <= 7; dc++) {
                final r = top + dr, c = left + dc;
                if (r >= 0 && r < size && c >= 0 && c < size) {
                  isFunc[r * size + c] = true;
                }
              }
            }
          }
          markFinder(0, 0);
          markFinder(0, size - 7);
          markFinder(size - 7, 0);
          for (var i = 0; i < size; i++) {
            isFunc[6 * size + i] = true;
            isFunc[i * size + 6] = true;
          }
          for (final cr in alignMap[v]!) {
            for (final cc in alignMap[v]!) {
              if ((cr <= 8 && cc <= 8) ||
                  (cr <= 8 && cc >= size - 9) ||
                  (cr >= size - 9 && cc <= 8)) {
                continue;
              }
              for (var dr = -2; dr <= 2; dr++) {
                for (var dc = -2; dc <= 2; dc++) {
                  isFunc[(cr + dr) * size + (cc + dc)] = true;
                }
              }
            }
          }
          for (var i = 0; i <= 8; i++) {
            isFunc[8 * size + i] = true;
            isFunc[i * size + 8] = true;
          }
          for (var i = 0; i < 8; i++) {
            isFunc[8 * size + (size - 1 - i)] = true;
          }
          for (var i = 0; i < 7; i++) {
            isFunc[(size - 1 - i) * size + 8] = true;
          }
          isFunc[(4 * v + 9) * size + 8] = true;
          if (v >= 7) {
            for (var i = 0; i < 18; i++) {
              final a = size - 11 + (i % 3);
              final b = i ~/ 3;
              isFunc[b * size + a] = true;
              isFunc[a * size + b] = true;
            }
          }

          bool maskBit(int r, int c) => switch (mask) {
            0 => (r + c) % 2 == 0,
            1 => r % 2 == 0,
            2 => c % 3 == 0,
            3 => (r + c) % 3 == 0,
            4 => ((r ~/ 2) + (c ~/ 3)) % 2 == 0,
            5 => ((r * c) % 2) + ((r * c) % 3) == 0,
            6 => (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
            _ => (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
          };

          final bits = <int>[];
          var upward = true;
          for (var col = size - 1; col >= 1; col -= 2) {
            if (col == 6) col = 5;
            for (var i = 0; i < size; i++) {
              final r = upward ? size - 1 - i : i;
              for (var dc = 0; dc < 2; dc++) {
                final c = col - dc;
                if (isFunc[r * size + c]) continue;
                var dark = q.isDark(r, c);
                if (maskBit(r, c)) dark = !dark;
                bits.add(dark ? 1 : 0);
              }
            }
            upward = !upward;
          }

          final spec = specs[v - 1];
          final totalBlocks = spec.g1b + spec.g2b;
          final cwCount = spec.total + totalBlocks * spec.ecc;
          final codewords = List<int>.generate(cwCount, (idx) {
            var b = 0;
            for (var j = 0; j < 8; j++) {
              b = (b << 1) | bits[idx * 8 + j];
            }
            return b;
          });

          // De-interleave data + ECC blocks
          final dataBlocks = [
            for (var i = 0; i < spec.g1b; i++) <int>[],
            for (var i = 0; i < spec.g2b; i++) <int>[],
          ];
          final eccBlocks = [
            for (var i = 0; i < totalBlocks; i++) <int>[],
          ];
          var pos = 0;
          final maxData = spec.g2b > 0 ? spec.g2d : spec.g1d;
          for (var i = 0; i < maxData; i++) {
            for (var b = 0; b < totalBlocks; b++) {
              final cap = b < spec.g1b ? spec.g1d : spec.g2d;
              if (i < cap) dataBlocks[b].add(codewords[pos++]);
            }
          }
          for (var i = 0; i < spec.ecc; i++) {
            for (var b = 0; b < totalBlocks; b++) {
              eccBlocks[b].add(codewords[pos++]);
            }
          }

          // Verify Reed-Solomon syndrome == 0 at roots alpha^0 .. alpha^(ecc-1)
          for (var b = 0; b < totalBlocks; b++) {
            final full = [...dataBlocks[b], ...eccBlocks[b]];
            var root = 1;
            for (var s = 0; s < spec.ecc; s++) {
              var eval = 0;
              for (final coeff in full) {
                eval = gfMul(eval, root) ^ coeff;
              }
              expect(eval, 0, reason: 'RS syndrome non-zero at V$v block $b root $s');
              root = gfMul(root, 0x02);
            }
          }

          final allData = [for (final blk in dataBlocks) ...blk];
          final dataBits = <int>[];
          for (final byte in allData) {
            for (var j = 7; j >= 0; j--) {
              dataBits.add((byte >> j) & 1);
            }
          }
          int readBits(int start, int len) {
            var val = 0;
            for (var i = 0; i < len; i++) {
              val = (val << 1) | dataBits[start + i];
            }
            return val;
          }

          expect(readBits(0, 4), 0x4, reason: 'Byte mode indicator');
          final countBits = v <= 9 ? 8 : 16;
          final byteLen = readBits(4, countBits);
          final outBytes = <int>[];
          var bitPos = 4 + countBits;
          for (var i = 0; i < byteLen; i++) {
            outBytes.add(readBits(bitPos, 8));
            bitPos += 8;
          }
          return utf8.decode(outBytes);
        }

        final cases = [
          'WIFI:T:nopass;S:Home;;', // V2
          'WIFI:T:WPA;S:MyWRT_5G;P:SuperSecret2026;;', // V3
          'WIFI:T:WPA;S:客厅无线_5G;P:MyWRT\\;Pass\\:2026;;', // V3-V4 UTF-8
          'WIFI:T:WPA;S:${'A' * 30};P:${'B' * 60};;', // V6 multi-block
          'WIFI:T:WPA;S:${'X' * 30};P:${'Y' * 120};;', // V8 2-group interleave + version info
          'WIFI:T:WPA;S:${'Z' * 30};P:${'W' * 165};;', // V10 16-bit byte count + version info
        ];
        for (final text in cases) {
          final q = QrMatrix.encode(text);
          expect(decodeMatrix(q), text);
        }
      },
    );

    testWidgets(
      'Home UI refinements: CPU temp without label, Wi-Fi QR sheet, bottom Edit button, long-press edit, PassWall card, MaoFan banner, Clients/Connections top-right search, and Login HTTPS/SSH key',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1. Verify LoginView restores HTTP/HTTPS, Web/SSH ports, SSH private key & MyWrtBrandIcon
        final loginStore = RouterStore(prefs: PrefsStore.inMemory());
        addTearDown(loginStore.dispose);
        await loginStore.init();
        await tester.pumpWidget(
          ui.PrismApp(
            title: 'Login Test',
            theme: ui.ThemeData(
              colorScheme: ui.ColorScheme.fromSeed(
                seedColor: const Color(0xFF2F6BFF),
                brightness: Brightness.light,
              ),
            ),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              MaofanLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
            ],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              return ui.ViewScope(
                size: size,
                isMobile: size.width < 700,
                child: child!,
              );
            },
            home: LoginView(store: loginStore),
          ),
        );
        await tester.pump();
        expect(find.byType(MyWrtBrandIcon), findsOneWidget);
        expect(find.text('HTTPS'), findsOneWidget);
        expect(find.text('私钥登录'), findsOneWidget);
        await tester.tap(find.text('私钥登录'));
        await tester.pump();
        expect(find.text('从文件导入'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. Verify Main Shell with Demo router (has Wi-Fi SSIDs + PassWall)
        final store = RouterStore(
          prefs: PrefsStore.inMemory(),
          appReleaseFetcher: () async => const AppReleaseInfo(
            version: '9.9.9',
            tagName: 'v9.9.9',
          ),
        );
        addTearDown(store.dispose);
        await store.init();
        await store.enterDemoMode();
        await store.refreshNetwork();
        await store.refreshApps();
        await store.addDashboardCard(DashboardCardId.passwall);

        await tester.pumpWidget(MaofanRouterApp(store: store));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }

        final dock = find.byType(ui.NavigationDock);
        expect(ui.NavigationDock.heightOf(tester.element(dock)), 62.0);
        expect(tester.widget<ui.NavigationDock>(dock).compact, isFalse);

        expect(find.text('MyWRT v9.9.9 可更新'), findsOneWidget);
        await store.setAutoCheckAppUpdate(false);
        await tester.pump();
        expect(find.text('MyWRT v9.9.9 可更新'), findsNothing);

        // Hero card displays bare CPU temperature without "口连通" text
        expect(find.textContaining('口连通'), findsNothing);
        expect(find.textContaining('°C'), findsWidgets);

        final qrBtn = find.byTooltip('Wi-Fi 二维码');
        await tester.ensureVisible(qrBtn);
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.ancestor(of: qrBtn, matching: find.byType(DashboardCard)), findsOneWidget);
        expect(tester.getCenter(qrBtn).dy, greaterThan(tester.getBottomLeft(find.text('无线网络')).dy));
        await tester.tap(qrBtn);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }
        expect(find.text('Wi-Fi 快速连接'), findsOneWidget);
        expect(find.byType(QrCodeView), findsOneWidget);
        expect(find.text('MyWRT_5G'), findsWidgets);
        expect(find.text('MyWRT_2.4G'), findsOneWidget);
        // Switch SSID at top of sheet
        await tester.tap(find.text('MyWRT_2.4G'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.byTooltip('关闭'));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }

        final expandAccel = find.byTooltip('展开加速信息');
        expect(expandAccel, findsOneWidget);
        expect(find.text('拥塞控制'), findsNothing);
        await Scrollable.ensureVisible(tester.element(expandAccel), alignment: 0.5);
        await tester.pump(const Duration(milliseconds: 350));
        final portCard = find.ancestor(
          of: find.text('网口与加速'),
          matching: find.byType(DashboardCard),
        );
        final collapsedHeight = tester.getSize(portCard).height;
        await tester.tap(expandAccel);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        final halfway = tester.getSize(portCard).height;
        await tester.pump(const Duration(milliseconds: 230));
        expect(halfway, greaterThan(collapsedHeight));
        expect(halfway, lessThan(tester.getSize(portCard).height));
        expect(find.text('拥塞控制'), findsOneWidget);
        await tester.tap(find.byTooltip('收起加速信息'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.getSize(portCard).height, collapsedHeight);
        expect(find.text('拥塞控制'), findsNothing);

        // Scroll to bottom of Home: PassWall card + "编辑主页" button visible
        final homeScrollable = find
            .descendant(
              of: find.byType(DashboardView),
              matching: find.byType(Scrollable),
            )
            .first;
        final expandedHeight = tester.getSize(dock).height;
        await tester.timedDrag(
          homeScrollable, const Offset(0, -180),
          const Duration(milliseconds: 420),
        );
        await tester.pump(const Duration(milliseconds: 320));
        expect(tester.widget<ui.NavigationDock>(dock).compact, isTrue);
        expect(tester.getSize(dock).height, lessThan(expandedHeight));
        final appsLabel = find.descendant(of: dock, matching: find.text('应用'));
        expect(appsLabel, findsNothing);
        await tester.timedDrag(
          homeScrollable, const Offset(0, 170),
          const Duration(milliseconds: 420),
        );
        await tester.pump(const Duration(milliseconds: 320));
        expect(tester.widget<ui.NavigationDock>(dock).compact, isFalse);
        expect(tester.getSize(dock).height, expandedHeight);
        expect(appsLabel, findsWidgets);
        await tester.scrollUntilVisible(
          find.text('编辑主页'),
          350,
          scrollable: homeScrollable,
        );
        expect(find.text('PassWall'), findsWidgets);
        expect(find.text('编辑主页'), findsOneWidget);

        // Tap bottom "编辑主页" button to enter edit mode, then exit
        await tester.tap(find.text('编辑主页'));
        await tester.pump(const Duration(milliseconds: 220));
        expect(store.dashboardEditing, isTrue);
        await tester.tap(find.byTooltip('完成编辑'));
        await tester.pump(const Duration(milliseconds: 220));
        expect(store.dashboardEditing, isFalse);

        // Scroll back up so "网络流量" card is visible, then long-press to enter edit mode
        await tester.scrollUntilVisible(
          find.text('网络流量'),
          -300,
          scrollable: homeScrollable,
        );
        await tester.pump(const Duration(milliseconds: 120));
        await tester.longPress(find.text('网络流量'));
        await tester.pump(const Duration(milliseconds: 220));
        expect(store.dashboardEditing, isTrue);
        await tester.tap(find.byTooltip('完成编辑'));
        await tester.pump(const Duration(milliseconds: 220));

        store.stopPolling();
        tester.state<ScrollableState>(homeScrollable).position.jumpTo(0);
        await tester.pump(const Duration(milliseconds: 350));
        store.maofanMissing = true;
        store.appRevision.value++;
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(MaofanMissingBanner), findsOneWidget);
        expect(find.text('需要 MaoFan'), findsNWidgets(2));
        expect(find.text('NAT 不可用'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byTooltip('不再提醒'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(store.showMaofanNotice, isFalse);
        expect(find.byType(MaofanMissingBanner), findsNothing);
        await tester.tap(
          find.descendant(of: dock, matching: find.bySemanticsLabel('终端')),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }
        expect(find.text('终端管理不可用'), findsOneWidget);
        expect(find.byTooltip('搜索终端'), findsNothing);
        store.maofanMissing = false;
        store.appRevision.value++;
        await tester.pump(const Duration(milliseconds: 120));

        // Switch to Clients tab: no inline SearchField; top-right search button opens bouncy search bar
        await tester.tap(
          find.descendant(of: dock, matching: find.bySemanticsLabel('终端')),
        );
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }
        final clientsSearch = find.byTooltip('搜索终端');
        expect(clientsSearch, findsOneWidget);
        expect(
          find.ancestor(of: clientsSearch, matching: find.byType(ui.GooSurface)),
          findsNothing,
        );
        expect(find.byType(ui.SearchField), findsNothing);
        await tester.tap(clientsSearch);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }
        expect(find.byType(ui.SearchField), findsOneWidget);

        // ConnectionsPage also moves search to top-right
        await tester.pumpWidget(
          ui.PrismApp(
            title: 'Connections Test',
            theme: ui.ThemeData(
              colorScheme: ui.ColorScheme.fromSeed(
                seedColor: const Color(0xFF2F6BFF),
                brightness: Brightness.light,
              ),
            ),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [
              MaofanLocalizationsDelegate(),
              GlobalWidgetsLocalizations.delegate,
            ],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              return ui.ViewScope(
                size: size,
                isMobile: size.width < 700,
                child: child!,
              );
            },
            home: ConnectionsPage(store: store),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }
        final connectionsSearch = find.byTooltip('搜索连接');
        expect(connectionsSearch, findsOneWidget);
        expect(
          find.ancestor(of: connectionsSearch, matching: find.byType(ui.GooSurface)),
          findsNothing,
        );
        expect(find.byType(ui.SearchField), findsNothing);
        await tester.tap(connectionsSearch);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 65));
        }
        expect(find.byType(ui.SearchField), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });
}
