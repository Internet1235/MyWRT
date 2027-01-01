import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'mihomo_client.dart';
import 'models.dart';
import 'openclash_models.dart';
import 'router_file_service.dart';
import 'security_utils.dart';

/// Complete, stateful, zero-network in-memory OpenWrt + MaoFan + OpenClash +
/// Mihomo + SSH simulator powering the Test Mode ("测试路由器") experience.
///
/// Every switch, toggle, editor, UCI save, package action, OpenClash proxy
/// selection/delay test, live chart stream, and SSH command operates on live
/// mutable state so users can explore 100% of MyWRT without a real router.
class DemoRouterBackend {
  DemoRouterBackend({this.profileName = '测试路由器'}) {
    _initState();
  }

  final String profileName;
  final math.Random _rng = math.Random(42);
  final DateTime _createdAt = DateTime.now();

  // ---- Dynamic telemetry state ----
  int _uptimeBaseSec = 3 * 86400 + 11 * 3600 + 24 * 60 + 18;
  int _totalRxBytes = 842 * 1024 * 1024 * 1024; // ~842 GB
  int _totalTxBytes = 128 * 1024 * 1024 * 1024; // ~128 GB
  int _cpuTotalTicks = 900000;
  int _cpuIdleTicks = 760000;
  int _tick = 0;

  // ---- NAT & MaoFan state ----
  bool _natRunning = false;
  int _natUpdatedEpoch = 0;
  final String _natType = 'Full Cone (NAT1)';
  String _maofanVersion = '1.2.0';
  final Map<String, dynamic> _maofanSettings = {
    'wan': 'auto',
    'nav_layout': 'side',
    'temp_layout': 'grid',
    'brand_title': 'MyWRT Demo',
    'wallpaper_mode': 'bing',
    'update_check': true,
  };
  DateTime? _upgradeStartedAt;
  String _upgradeTarget = '1.3.0';
  final Map<String, String> _homeProxyResourceVers = {
    'china_ip4': '20261215',
    'china_ip6': '20261215',
    'china_list': '20261214',
    'gfw_list': '20261215',
  };

  // ---- UCI database: config -> section -> options ----
  late Map<String, Map<String, Map<String, dynamic>>> _uci;
  int _anonSecCounter = 100;

  // ---- Virtual filesystem ----
  late Map<String, String> _files;
  final Map<String, Uint8List> _binaryFiles = {};
  late final fileManager = DemoRouterFileService(_files, _binaryFiles);

  // ---- Services (rc.list / rc.init) ----
  late Map<String, Map<String, dynamic>> _services;

  // ---- Interface live status ----
  late Map<String, bool> _ifaceUp;

  // ---- Clients & Static IP bindings ----
  late List<Map<String, dynamic>> _clients;
  late Map<String, Map<String, dynamic>> _staticBindings;

  // ---- UPnP rules ----
  late List<Map<String, dynamic>> _upnpRules;

  // ---- Packages (APK) ----
  late Map<String, Map<String, dynamic>> _installedPkgs;
  late Map<String, Map<String, dynamic>> _availablePkgs;

  // ---- Syslog ----
  late List<Map<String, dynamic>> _syslog;

  // ---- Mihomo / OpenClash live state ----
  String _mihomoCoreVersion = 'v1.19.12';
  String _mihomoMode = 'rule';
  bool _mihomoAllowLan = true;
  String _mihomoLogLevel = 'info';
  bool _mihomoIpv6 = true;
  bool _mihomoTunEnable = true;
  String _mihomoTunStack = 'mixed';
  bool _mihomoSniffing = true;
  int _mihomoDownTotal = 28 * 1024 * 1024 * 1024;
  int _mihomoUpTotal = 4 * 1024 * 1024 * 1024;
  late Map<String, Map<String, dynamic>> _mihomoProxies;
  late Map<String, int> _mihomoDelays;
  late List<Map<String, dynamic>> _mihomoConnections;
  late List<Map<String, dynamic>> _mihomoRules;
  late List<Map<String, dynamic>> _mihomoRuleProviders;
  late List<Map<String, dynamic>> _mihomoProxyProviders;

  String get hostname =>
      asStr(_uci['system']?['cfg01e48a']?['hostname']) ?? 'MyWRT-Demo';

  Map<String, dynamic> get uuStatus {
    final running = asBool(_services['uuplugin']?['running']);
    final console = _clients
        .where((c) => c['hostname'] == 'PS5-Pro')
        .firstOrNull;
    return {
      'running': running,
      'ready': running,
      'phase': running ? 'ready' : 'stopped',
      if (running && console != null && asBool(console['online']))
        'boosted': "${console['name']} · ${console['ip']}",
    };
  }

  bool get openClashRunning => asBool(_services['openclash']?['running']);

  /// Restores all simulated UCI configs, clients, packages, OpenClash state,
  /// and counters back to clean initial defaults.
  void reset() {
    _pluginDemos.clear();
    _uptimeBaseSec = 3 * 86400 + 11 * 3600 + 24 * 60 + 18;
    _totalRxBytes = 842 * 1024 * 1024 * 1024;
    _totalTxBytes = 128 * 1024 * 1024 * 1024;
    _cpuTotalTicks = 900000;
    _cpuIdleTicks = 760000;
    _tick = 0;
    _natRunning = false;
    _maofanVersion = '1.2.0';
    _maofanSettings
      ..['wan'] = 'auto'
      ..['nav_layout'] = 'side'
      ..['temp_layout'] = 'grid'
      ..['brand_title'] = 'MyWRT Demo'
      ..['wallpaper_mode'] = 'bing'
      ..['update_check'] = true;
    _upgradeStartedAt = null;
    _upgradeTarget = '1.3.0';
    _homeProxyResourceVers
      ..['china_ip4'] = '20261215'
      ..['china_ip6'] = '20261215'
      ..['china_list'] = '20261214'
      ..['gfw_list'] = '20261215';
    _anonSecCounter = 100;
    _binaryFiles.clear();
    _mihomoCoreVersion = 'v1.19.12';
    _mihomoMode = 'rule';
    _mihomoAllowLan = true;
    _mihomoLogLevel = 'info';
    _mihomoIpv6 = true;
    _mihomoTunEnable = true;
    _mihomoTunStack = 'mixed';
    _mihomoSniffing = true;
    _mihomoDownTotal = 28 * 1024 * 1024 * 1024;
    _mihomoUpTotal = 4 * 1024 * 1024 * 1024;
    _initState();
  }

  void _initState() {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    _natUpdatedEpoch = nowSec - 180;

    _services = {
      'nikki': {'enabled': true, 'running': true, 'start': 99},
      'momo': {'enabled': true, 'running': true, 'start': 99},
      'openclash': {'enabled': true, 'running': true, 'start': 99},
      'passwall': {'enabled': true, 'running': true, 'start': 99},
      'homeproxy': {'enabled': true, 'running': true, 'start': 99},
      'maofan-collector': {'enabled': true, 'running': true, 'start': 95},
      'miniupnpd': {'enabled': true, 'running': true, 'start': 94},
      'uuplugin': {'enabled': true, 'running': true, 'start': 99},
      'samba4': {'enabled': true, 'running': true, 'start': 60},
      'dnsmasq': {'enabled': true, 'running': true, 'start': 19},
      'firewall': {'enabled': true, 'running': true, 'start': 19},
      'network': {'enabled': true, 'running': true, 'start': 20},
      'dropbear': {'enabled': true, 'running': true, 'start': 50},
      'uhttpd': {'enabled': true, 'running': true, 'start': 50},
      'cron': {'enabled': true, 'running': true, 'start': 50},
      'autoreboot': {'enabled': true, 'running': true, 'start': 90},
      'sysntpd': {'enabled': true, 'running': true, 'start': 98},
      'adguardhome': {'enabled': false, 'running': false, 'start': 85},
      'mosdns': {'enabled': true, 'running': true, 'start': 86},
      'tailscale': {'enabled': true, 'running': true, 'start': 92},
      'zerotier': {'enabled': false, 'running': false, 'start': 93},
    };

    _ifaceUp = {'lan': true, 'wan': true, 'wan6': true, 'guest': false};

    _uci = {
      'maofan': {
        'main': {
          '.type': 'maofan',
          'wifi_query': 'auto',
          'wan': 'auto',
          'nav_layout': 'side',
          'temp_layout': 'grid',
          'brand_title': 'MyWRT Demo',
          'wallpaper_mode': 'bing',
          'update_check': '1',
        },
      },
      'wireless': {
        'radio0': {
          '.type': 'wifi-device',
          'type': 'mac80211',
          'band': '5g',
          'channel': '36',
          'htmode': 'HE160',
          'country': 'CN',
          'txpower': '23',
          'disabled': '0',
        },
        'radio1': {
          '.type': 'wifi-device',
          'type': 'mac80211',
          'band': '2g',
          'channel': '6',
          'htmode': 'HE40',
          'country': 'CN',
          'txpower': '20',
          'disabled': '0',
        },
        'default_radio0': {
          '.type': 'wifi-iface',
          'device': 'radio0',
          'network': 'lan',
          'mode': 'ap',
          'ssid': 'MyWRT_5G',
          'encryption': 'sae-mixed',
          'key': 'mywrt8888',
          'hidden': '0',
          'disabled': '0',
        },
        'default_radio1': {
          '.type': 'wifi-iface',
          'device': 'radio1',
          'network': 'lan',
          'mode': 'ap',
          'ssid': 'MyWRT_2.4G',
          'encryption': 'psk2',
          'key': 'mywrt8888',
          'hidden': '0',
          'disabled': '0',
        },
        'guest_radio0': {
          '.type': 'wifi-iface',
          'device': 'radio0',
          'network': 'guest',
          'mode': 'ap',
          'ssid': 'MyWRT_Guest',
          'encryption': 'psk2',
          'key': 'guest1234',
          'hidden': '0',
          'disabled': '1',
        },
      },
      'network': {
        'loopback': {
          '.type': 'interface',
          'device': 'lo',
          'proto': 'static',
          'ipaddr': '127.0.0.1',
          'netmask': '255.0.0.0',
        },
        'lan': {
          '.type': 'interface',
          'device': 'br-lan',
          'proto': 'static',
          'ipaddr': '10.0.0.1',
          'netmask': '255.255.255.0',
          'auto': '1',
          'peerdns': '0',
          'defaultroute': '0',
        },
        'wan': {
          '.type': 'interface',
          'device': 'eth1',
          'proto': 'pppoe',
          'username': 'demo_isp@163.gd',
          'password': 'demo_pppoe_password',
          'ipv6': 'auto',
          'mtu': '1492',
          'metric': '10',
          'auto': '1',
          'peerdns': '1',
          'defaultroute': '1',
          'dns': ['223.5.5.5', '119.29.29.29'],
        },
        'wan6': {
          '.type': 'interface',
          'device': 'eth1',
          'proto': 'dhcpv6',
          'reqaddress': 'try',
          'reqprefix': 'auto',
          'auto': '1',
          'peerdns': '1',
          'defaultroute': '1',
        },
        'guest': {
          '.type': 'interface',
          'device': 'br-guest',
          'proto': 'static',
          'ipaddr': '192.168.60.1',
          'netmask': '255.255.255.0',
          'auto': '0',
          'peerdns': '0',
          'defaultroute': '0',
        },
      },
      'firewall': {
        'cfg01e63d': {
          '.type': 'defaults',
          'syn_flood': '1',
          'drop_invalid': '1',
          'input': 'ACCEPT',
          'output': 'ACCEPT',
          'forward': 'REJECT',
          'flow_offloading': '1',
          'flow_offloading_hw': '1',
        },
        'zone_lan': {
          '.type': 'zone',
          'name': 'lan',
          'input': 'ACCEPT',
          'output': 'ACCEPT',
          'forward': 'ACCEPT',
          'masq': '0',
          'mtu_fix': '0',
          'network': ['lan'],
        },
        'zone_wan': {
          '.type': 'zone',
          'name': 'wan',
          'input': 'REJECT',
          'output': 'ACCEPT',
          'forward': 'REJECT',
          'masq': '1',
          'mtu_fix': '1',
          'network': ['wan', 'wan6'],
        },
        'fwd_lan_wan': {
          '.type': 'forwarding',
          'src': 'lan',
          'dest': 'wan',
          'enabled': '1',
        },
        'redir_nas': {
          '.type': 'redirect',
          'name': 'NAS HTTPS 映射',
          'target': 'DNAT',
          'src': 'wan',
          'dest': 'lan',
          'proto': 'tcp',
          'src_dport': '8443',
          'dest_ip': '10.0.0.10',
          'dest_port': '5001',
          'enabled': '1',
          'reflection': '1',
        },
        'redir_plex': {
          '.type': 'redirect',
          'name': '影音服务端口',
          'target': 'DNAT',
          'src': 'wan',
          'dest': 'lan',
          'proto': 'tcp udp',
          'src_dport': '32400',
          'dest_ip': '10.0.0.10',
          'dest_port': '32400',
          'enabled': '1',
          'reflection': '1',
        },
        'rule_dhcp': {
          '.type': 'rule',
          'name': 'Allow-DHCP-Renew',
          'src': 'wan',
          'proto': 'udp',
          'dest_port': '68',
          'target': 'ACCEPT',
          'family': 'ipv4',
          'enabled': '1',
        },
        'rule_ping': {
          '.type': 'rule',
          'name': 'Allow-Ping',
          'src': 'wan',
          'proto': 'icmp',
          'target': 'ACCEPT',
          'family': 'ipv4',
          'enabled': '1',
        },
        'rule_wg': {
          '.type': 'rule',
          'name': 'Allow-WireGuard',
          'src': 'wan',
          'proto': 'udp',
          'dest_port': '51820',
          'target': 'ACCEPT',
          'family': 'ipv4',
          'enabled': '0',
        },
        'nat_hairpin': {
          '.type': 'nat',
          'name': 'LAN 回流 SNAT',
          'src': 'lan',
          'proto': 'all',
          'src_ip': '10.0.0.0/24',
          'dest_ip': '10.0.0.10',
          'target': 'MASQUERADE',
          'enabled': '1',
        },
      },
      'upnpd': {
        'config': {
          '.type': 'upnpd',
          'enabled': '1',
          'enable_upnp': '1',
          'enable_natpmp': '1',
          'secure_mode': '1',
          'igdv1': '0',
          'log_output': '0',
          'download': '102400',
          'upload': '51200',
          'external_iface': 'wan',
          'internal_iface': 'lan',
          'port': '5000',
          'clean_ruleset_threshold': '20',
          'clean_ruleset_interval': '600',
          'upnp_lease_file': '/var/run/miniupnpd.leases',
        },
        'perm_allow': {
          '.type': 'perm_rule',
          'action': 'allow',
          'ext_ports': '1024-65535',
          'int_addr': '10.0.0.0/24',
          'int_ports': '1024-65535',
          'comment': '允许内网常规映射',
        },
        'perm_deny': {
          '.type': 'perm_rule',
          'action': 'deny',
          'ext_ports': '0-1023',
          'int_addr': '0.0.0.0/0',
          'int_ports': '0-1023',
          'comment': '禁止特权端口映射',
        },
      },
      'passwall': {
        'global': {
          '.type': 'global',
          'enabled': '1',
          'tcp_node': 'pw_hk_01',
          'udp_node': 'same',
          'tcp_proxy_mode': 'chnroute',
          'udp_proxy_mode': 'chnroute',
          'localhost_proxy': '1',
          'client_proxy': '1',
          'dns_shunt': 'chinadns-ng',
          'remote_dns': '1.1.1.1',
        },
        'pw_hk_01': {
          '.type': 'nodes',
          'remarks': '🇭🇰 香港 IEPL 01',
          'type': 'Xray',
          'protocol': 'vless',
          'address': 'hk01.demo.mywrt.local',
          'port': '443',
          'group': '高速专线主订阅',
        },
        'pw_hk_02': {
          '.type': 'nodes',
          'remarks': '🇭🇰 香港 BGP 02',
          'type': 'Xray',
          'protocol': 'trojan',
          'address': 'hk02.demo.mywrt.local',
          'port': '443',
          'group': '高速专线主订阅',
        },
        'pw_jp_01': {
          '.type': 'nodes',
          'remarks': '🇯🇵 日本东京 01',
          'type': 'Xray',
          'protocol': 'vless',
          'address': 'jp01.demo.mywrt.local',
          'port': '443',
          'group': '高速专线主订阅',
        },
        'pw_sg_01': {
          '.type': 'nodes',
          'remarks': '🇸🇬 新加坡专线 01',
          'type': 'Sing-Box',
          'protocol': 'hysteria2',
          'address': 'sg01.demo.mywrt.local',
          'port': '8443',
          'group': '高速专线主订阅',
        },
        'pw_us_01': {
          '.type': 'nodes',
          'remarks': '🇺🇸 美国洛杉矶 01',
          'type': 'Xray',
          'protocol': 'vmess',
          'address': 'us01.demo.mywrt.local',
          'port': '443',
          'group': '流媒体备用订阅',
        },
        'pw_manual_01': {
          '.type': 'nodes',
          'remarks': '自建家宽节点',
          'type': 'Sing-Box',
          'protocol': 'vless',
          'address': 'home.demo.mywrt.local',
          'port': '443',
          'group': '手动添加',
        },
        'pw_sub_01': {
          '.type': 'subscribe_list',
          'remark': '高速专线主订阅',
          'url': 'https://demo.sub.mywrt.local/passwall/main',
          'enabled': '1',
        },
        'pw_sub_02': {
          '.type': 'subscribe_list',
          'remark': '流媒体备用订阅',
          'url': 'https://demo.sub.mywrt.local/passwall/media',
          'enabled': '1',
        },
      },
      'homeproxy': {
        'infra': {
          '.type': 'homeproxy',
          'mixed_port': '5330',
          'redirect_port': '5331',
          'tproxy_port': '5332',
          'dns_port': '5333',
          'tun_name': 'singtun0',
        },
        'config': {
          '.type': 'homeproxy',
          'main_node': 'hp_hk_01',
          'main_udp_node': 'same',
          'dns_server': '8.8.8.8',
          'china_dns_server': '223.5.5.5',
          'routing_mode': 'bypass_mainland_china',
          'routing_port': 'common',
          'proxy_mode': 'redirect_tproxy',
          'ipv6_support': '1',
          'log_level': 'warn',
        },
        'routing': {
          '.type': 'homeproxy',
          'default_outbound': 'direct-out',
          'default_outbound_dns': 'default-dns',
        },
        'subscription': {
          '.type': 'homeproxy',
          'auto_update': '1',
          'auto_update_time': '3',
          'update_via_proxy': '0',
          'allow_insecure': '0',
          'filter_nodes': 'blacklist',
          'filter_keywords': ['重置|到期|过期|剩余|套餐', 'Expiration|Remaining'],
          'packet_encoding': 'xudp',
          'subscription_url': [
            'https://demo.sub.mywrt.local/homeproxy/main#高速专线订阅',
            'https://demo.sub.mywrt.local/homeproxy/stream#流媒体订阅',
          ],
        },
        'server': {'.type': 'homeproxy', 'enabled': '0', 'log_level': 'warn'},
        'hp_hk_01': {
          '.type': 'node',
          'label': '🇭🇰 香港 IEPL 01',
          'type': 'vless',
          'address': 'hp-hk01.demo.mywrt.local',
          'port': '443',
          'grouphash': md5Hex(
            utf8.encode('https://demo.sub.mywrt.local/homeproxy/main'),
          ),
        },
        'hp_hk_02': {
          '.type': 'node',
          'label': '🇭🇰 香港 BGP 02',
          'type': 'anytls',
          'address': 'hp-hk02.demo.mywrt.local',
          'port': '443',
          'grouphash': md5Hex(
            utf8.encode('https://demo.sub.mywrt.local/homeproxy/main'),
          ),
        },
        'hp_jp_01': {
          '.type': 'node',
          'label': '🇯🇵 东京原生 01',
          'type': 'hysteria2',
          'address': 'hp-jp01.demo.mywrt.local',
          'port': '8443',
          'grouphash': md5Hex(
            utf8.encode('https://demo.sub.mywrt.local/homeproxy/main'),
          ),
        },
        'hp_sg_01': {
          '.type': 'node',
          'label': '🇸🇬 新加坡直连 01',
          'type': 'trojan',
          'address': 'hp-sg01.demo.mywrt.local',
          'port': '443',
          'grouphash': md5Hex(
            utf8.encode('https://demo.sub.mywrt.local/homeproxy/stream'),
          ),
        },
        'hp_us_01': {
          '.type': 'node',
          'label': '🇺🇸 圣何塞 CN2 01',
          'type': 'shadowsocks',
          'address': 'hp-us01.demo.mywrt.local',
          'port': '8388',
          'grouphash': md5Hex(
            utf8.encode('https://demo.sub.mywrt.local/homeproxy/stream'),
          ),
        },
        'hp_manual_01': {
          '.type': 'node',
          'label': '自建 WireGuard 出口',
          'type': 'wireguard',
          'address': 'wg.demo.mywrt.local',
          'port': '51820',
        },
      },
      'openclash': {
        'config': {
          '.type': 'openclash',
          'enable': '1',
          'en_mode': 'fake-ip-tun',
          'operation_mode': 'rule',
          'cn_port': '9090',
          'dashboard_password': 'demo-secret',
          'config_path': '/etc/openclash/config/MyWRT-Main.yaml',
          'enable_meta_core': '1',
          'enable_udp_proxy': '1',
          'ipv6_enable': '1',
          'ipv6_dns': '1',
          'enable_custom_dns': '1',
          'disable_udp_quic': '0',
          'enable_tcp_concurrent': '1',
          'small_flash_memory': '0',
          'intranet_allowed': '1',
          'find_process_mode': 'strict',
          'log_level': 'info',
          'stack_type': 'mixed',
          'http_port': '7890',
          'socks_port': '7891',
          'mixed_port': '7893',
          'redir_port': '7892',
          'tproxy_port': '7895',
          'dns_port': '7874',
          'auto_update': '1',
          'geoip_auto_update': '1',
          'geosite_auto_update': '1',
          'chnr_auto_update': '1',
        },
        'sub_main': {
          '.type': 'config_subscribe',
          'name': '高速专线主订阅',
          'address': 'https://demo.sub.mywrt.local/api/v1/client/subscribe?token=demo_main',
          'enabled': '1',
          'sub_ua': 'clash.meta',
          'sub_convert': '0',
          'emoji': '1',
          'udp': '1',
          'skip_cert_verify': '0',
          'sort': '0',
        },
        'sub_backup': {
          '.type': 'config_subscribe',
          'name': '备用流媒体订阅',
          'address': 'https://demo.sub.mywrt.local/api/v1/client/subscribe?token=demo_backup',
          'enabled': '0',
          'sub_ua': 'clash.meta',
          'sub_convert': '1',
          'convert_address': 'https://sub.demo.local/sub',
          'template': 'ACL4SSR_Online_Full',
          'emoji': '1',
          'udp': '1',
          'skip_cert_verify': '0',
          'sort': '1',
        },
      },
      'uuplugin': {
        'cfg01bea0': {
          '.type': 'uuplugin',
          '.anonymous': true,
          'enabled': '1',
          'model': 'MyWRT Demo',
          'addfw': '1',
          'arch': 'auto',
          'oem_model': 'h3c-nx30pro',
          'arch_force': '',
          'openclash_mode': 'cooperative',
          'ssrplus_mode': 'cooperative',
          'nikki_mode': 'cooperative',
          'ua3f_mode': 'cooperative',
          'passwall_mode': 'off',
          'homeproxy_mode': 'cooperative',
          'oc_interval': '5',
          'oc_min_prefix': '8',
          'device_mode': 'all',
          'device_ip': ['10.0.0.120'],
          'device_mac': ['2c:cc:44:34:56:07'],
        },
      },
      'samba4': {
        'cfg01a111': {
          '.type': 'samba',
          'workgroup': 'WORKGROUP',
          'description': 'MyWRT Demo NAS Share',
          'interface': 'lan',
          'allow_legacy_protocols': '0',
        },
        'share_media': {
          '.type': 'sambashare',
          'name': 'Media',
          'path': '/mnt/sda1/Media',
          'users': 'root',
          'read_only': 'no',
          'guest_ok': 'yes',
          'browseable': 'yes',
          'create_mask': '0666',
          'dir_mask': '0777',
          'inherit_owner': 'no',
          'force_root': '1',
        },
        'share_backup': {
          '.type': 'sambashare',
          'name': 'TimeMachine',
          'path': '/mnt/sda1/Backup',
          'users': 'root',
          'read_only': 'no',
          'guest_ok': 'no',
          'browseable': 'yes',
          'create_mask': '0644',
          'dir_mask': '0755',
          'inherit_owner': 'yes',
          'force_root': '0',
        },
      },
      'system': {
        'cfg01e48a': {
          '.type': 'system',
          'hostname': 'MyWRT-Demo',
          'description': 'MyWRT 演示测试路由器（本地模拟）',
          'notes': '支持开关与设置持久化模拟，不会改动真实网络设备。',
          'timezone': 'CST-8',
          'zonename': 'Asia/Shanghai',
          'conloglevel': '7',
          'cronloglevel': '5',
          'log_size': '128',
          'log_remote': '0',
          'log_ip': '',
          'log_port': '514',
          'zram_size_mb': '256',
          'zram_comp_algo': 'zstd',
        },
        'ntp': {
          '.type': 'timeserver',
          'enabled': '1',
          'enable_server': '1',
          'server': [
            'ntp.aliyun.com',
            'ntp.tencent.com',
            'time.cloudflare.com',
          ],
        },
      },
      'dropbear': {
        'cfg014dd4': {
          '.type': 'dropbear',
          'enable': '1',
          'Interface': 'lan',
          'Port': '22',
          'PasswordAuth': 'on',
          'RootPasswordAuth': 'on',
          'GatewayPorts': 'off',
        },
      },
      'autoreboot': {
        'cfg016bf2': {
          '.type': 'schedule',
          'enabled': '1',
          'week': '*',
          'hour': '4',
          'minute': '30',
          'month': '*',
          'day': '*',
        },
      },
    };

    _files = {
      '/usr/share/luci/menu.d/luci-app-diskman.json': jsonEncode({
        'admin/system/diskman': {'title': 'DiskMan'},
      }),
      '/etc/openclash/openclash_version': 'v0.46.086-beta\n',
      '/usr/share/openclash/res/openclash_version': 'v0.46.086-beta\n',
      '/etc/openclash/config/MyWRT-Main.yaml': '''mixed-port: 7893
allow-lan: true
mode: rule
log-level: info
ipv6: true
external-controller: 0.0.0.0:9090
secret: "demo-secret"
tun:
  enable: true
  stack: mixed
  auto-route: true
dns:
  enable: true
  enhanced-mode: fake-ip
  nameserver:
    - https://dns.alidns.com/dns-query
    - https://doh.pub/dns-query
proxy-groups:
  - name: "🚀 节点选择"
    type: select
    proxies:
      - "⚡ 自动选择"
      - "🇭🇰 香港 IPLC 01"
      - "🇯🇵 东京 BGP 01"
      - "🇸🇬 新加坡 GIA 01"
      - "🇺🇸 洛杉矶 CN2 01"
''',
      '/etc/openclash/config/Gaming-LowLatency.yaml': '''mixed-port: 7893
allow-lan: true
mode: rule
log-level: warning
tun:
  enable: true
  stack: system
  udp: true
# Low-latency gaming profile (Demo)
''',
      '/etc/openclash/config/Work-Minimal.yaml': '''mixed-port: 7893
allow-lan: true
mode: rule
log-level: info
# Minimal work split-tunnel profile (Demo)
''',
      '/tmp/openclash.log': '''2026-12-07 17:42:10 [INFO] OpenClash 启动检查通过，当前内核：Mihomo Meta v1.19.12
2026-12-07 17:42:11 [INFO] 加载配置文件：/etc/openclash/config/MyWRT-Main.yaml
2026-12-07 17:42:12 [INFO] Fake-IP + TUN (mixed) 透明代理规则写入完成
2026-12-07 17:42:13 [INFO] 外部控制面板已就绪：0.0.0.0:9090
2026-12-07 17:58:02 [INFO] 订阅节点健康检查完成，14/14 节点在线
''',
      '/tmp/log/passwall.log': '''2026-12-10 19:20:01 [INFO] PassWall 启动：加载主节点 🇭🇰 香港 IEPL 01 (VLESS)
2026-12-10 19:20:02 [INFO] DNS 分流引擎 chinadns-ng 已就绪，远程 DNS：1.1.1.1
2026-12-10 19:20:03 [INFO] TCP/UDP 透明代理规则写入完成（绕过大陆模式）
''',
      '/var/run/homeproxy/homeproxy.log':
          '''2026-12-16 18:10:01 [DAEMON] Reloading service...
2026-12-16 18:10:02 [DAEMON] sing-box 1.11.4 started.
''',
      '/var/run/homeproxy/sing-box-c.log': '''+0800 2026-12-16 18:10:02 INFO [0 0ms] router: loaded 4 rule-sets (bypass_mainland_china)
+0800 2026-12-16 18:10:02 INFO [0 0ms] inbound/redirect[redirect-in]: tcp server started at [::]:5331
+0800 2026-12-16 18:10:02 INFO [0 0ms] inbound/tproxy[tproxy-in]: udp server started at [::]:5332
+0800 2026-12-16 18:10:02 INFO [0 0ms] sing-box started (0.04s)
''',
      '/var/run/homeproxy/sing-box-s.log': '',
      '/etc/apk/repositories.d/distfeeds.list': '''https://downloads.immortalwrt.org/releases/24.10.2/targets/mediatek/filogic/packages/packages.adb
https://downloads.immortalwrt.org/releases/24.10.2/packages/aarch64_cortex-a53/base/packages.adb
https://downloads.immortalwrt.org/releases/24.10.2/packages/aarch64_cortex-a53/luci/packages.adb
https://downloads.immortalwrt.org/releases/24.10.2/packages/aarch64_cortex-a53/packages/packages.adb
''',
      '/etc/apk/repositories.d/customfeeds.list': '''# 自定义软件源（示例）
# https://mirrors.tuna.tsinghua.edu.cn/openwrt/releases/24.10.2/packages/aarch64_cortex-a53/packages/packages.adb
''',
      '/etc/crontabs/root':
          '''0 3 * * * /usr/share/openclash/openclash_geoip.sh >/dev/null 2>&1
*/15 * * * * /usr/libexec/maofan/collector --flush >/dev/null 2>&1
30 4 * * * sleep 5 && touch /etc/banner && reboot #autoreboot_cfg016bf2
''',
      '/etc/init.d/autoreboot': '''#!/bin/sh /etc/rc.common
START=50
USE_PROCD=1
CONF="autoreboot"
setup_cron() { :; }
start_service() { config_foreach setup_cron schedule; }
''',
      '/etc/dropbear/authorized_keys': 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDemoKeyForMyWRTTestingOnly88888888888888 admin@macbook-pro\n',
      '/etc/sysupgrade.conf': '''## 刷机/备份时保留的自定义路径
/etc/openclash/config/
/etc/crontabs/root
/etc/dropbear/authorized_keys
''',
      '/proc/sys/net/netfilter/nf_conntrack_max': '65536\n',
      '/sys/block/zram0/disksize': '268435456\n',
      '/www/luci-static/resources/maofan/dashboard.js':
          "const MAOFAN_VERSION = '1.2.0';\n",
    };

    _clients = [
      {
        'mac': 'a4:83:e7:11:22:01',
        'name': 'iPhone 16 Pro',
        'hostname': 'iPhone-16-Pro',
        'custom_name': 'iPhone 16 Pro',
        'custom_access': null,
        'icon': 'phone',
        'ip': '10.0.0.101',
        'ipv6': '240e:3b4:1a20::101',
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 5G',
        'signal': -46,
        'wireless': {
          'band': '5 GHz',
          'signal': -46,
          'noise': -94,
          'connected_time': 28410,
          'wifi_gen': 'Wi-Fi 7',
          'mhz': 160,
          'nss': 2,
          'rx_rate': 2401.9,
          'tx_rate': 2401.9,
        },
        'dhcp_expires': 41200,
        'dhcp_static': true,
        'conns': 34,
        'base_rx': 4200000.0,
        'base_tx': 620000.0,
        'total_rx': 48 * 1024 * 1024 * 1024,
        'total_tx': 6 * 1024 * 1024 * 1024,
        'today_rx': 3200 * 1024 * 1024,
        'today_tx': 410 * 1024 * 1024,
      },
      {
        'mac': '3c:22:fb:44:55:02',
        'name': 'MacBook Pro M4',
        'hostname': 'MacBook-Pro',
        'custom_name': 'MacBook Pro M4',
        'custom_access': null,
        'icon': 'laptop',
        'ip': '10.0.0.102',
        'ipv6': '240e:3b4:1a20::102',
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 5G',
        'signal': -51,
        'wireless': {
          'band': '5 GHz',
          'signal': -51,
          'noise': -94,
          'connected_time': 19200,
          'wifi_gen': 'Wi-Fi 6E',
          'mhz': 160,
          'nss': 2,
          'rx_rate': 1921.5,
          'tx_rate': 1729.4,
        },
        'dhcp_expires': 39800,
        'dhcp_static': true,
        'conns': 68,
        'base_rx': 12500000.0,
        'base_tx': 2100000.0,
        'total_rx': 164 * 1024 * 1024 * 1024,
        'total_tx': 29 * 1024 * 1024 * 1024,
        'today_rx': 8400 * 1024 * 1024,
        'today_tx': 1320 * 1024 * 1024,
      },
      {
        'mac': 'd8:bb:c1:66:77:03',
        'name': 'Studio Workstation',
        'hostname': 'Studio-PC',
        'custom_name': '工作站主机',
        'custom_access': null,
        'icon': 'desktop',
        'ip': '10.0.0.20',
        'ipv6': '240e:3b4:1a20::20',
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': '有线',
        'signal': null,
        'wireless': null,
        'dhcp_expires': 0,
        'dhcp_static': true,
        'conns': 92,
        'base_rx': 18400000.0,
        'base_tx': 4300000.0,
        'total_rx': 295 * 1024 * 1024 * 1024,
        'total_tx': 52 * 1024 * 1024 * 1024,
        'today_rx': 14200 * 1024 * 1024,
        'today_tx': 2900 * 1024 * 1024,
      },
      {
        'mac': '00:11:32:88:99:04',
        'name': 'Synology DS923+',
        'hostname': 'Synology-NAS',
        'custom_name': '群晖 NAS',
        'custom_access': null,
        'icon': 'nas',
        'ip': '10.0.0.10',
        'ipv6': '240e:3b4:1a20::10',
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': '有线',
        'signal': null,
        'wireless': null,
        'dhcp_expires': 0,
        'dhcp_static': true,
        'conns': 51,
        'base_rx': 6800000.0,
        'base_tx': 9200000.0,
        'total_rx': 210 * 1024 * 1024 * 1024,
        'total_tx': 340 * 1024 * 1024 * 1024,
        'today_rx': 5100 * 1024 * 1024,
        'today_tx': 7800 * 1024 * 1024,
      },
      {
        'mac': 'f0:99:bf:12:34:05',
        'name': 'iPad Pro 13',
        'hostname': 'iPad-Pro',
        'custom_name': 'iPad Pro',
        'custom_access': null,
        'icon': 'tablet',
        'ip': '10.0.0.108',
        'ipv6': '240e:3b4:1a20::108',
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 5G',
        'signal': -54,
        'wireless': {
          'band': '5 GHz',
          'signal': -54,
          'noise': -94,
          'connected_time': 8640,
          'wifi_gen': 'Wi-Fi 6E',
          'mhz': 160,
          'nss': 2,
          'rx_rate': 1441.2,
          'tx_rate': 1201.0,
        },
        'dhcp_expires': 31200,
        'dhcp_static': false,
        'conns': 19,
        'base_rx': 2900000.0,
        'base_tx': 260000.0,
        'total_rx': 28 * 1024 * 1024 * 1024,
        'total_tx': 2 * 1024 * 1024 * 1024,
        'today_rx': 1950 * 1024 * 1024,
        'today_tx': 140 * 1024 * 1024,
      },
      {
        'mac': 'c8:69:cd:23:45:06',
        'name': 'Apple TV 4K',
        'hostname': 'Apple-TV-4K',
        'custom_name': '客厅 Apple TV',
        'custom_access': null,
        'icon': 'tv',
        'ip': '10.0.0.115',
        'ipv6': '240e:3b4:1a20::115',
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': '有线',
        'signal': null,
        'wireless': null,
        'dhcp_expires': 28400,
        'dhcp_static': false,
        'conns': 14,
        'base_rx': 8600000.0,
        'base_tx': 180000.0,
        'total_rx': 92 * 1024 * 1024 * 1024,
        'total_tx': 3 * 1024 * 1024 * 1024,
        'today_rx': 6400 * 1024 * 1024,
        'today_tx': 120 * 1024 * 1024,
      },
      {
        'mac': '2c:cc:44:34:56:07',
        'name': 'PlayStation 5',
        'hostname': 'PS5-Pro',
        'custom_name': 'PlayStation 5',
        'custom_access': null,
        'icon': 'game',
        'ip': '10.0.0.120',
        'ipv6': null,
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 5G',
        'signal': -57,
        'wireless': {
          'band': '5 GHz',
          'signal': -57,
          'noise': -94,
          'connected_time': 4120,
          'wifi_gen': 'Wi-Fi 6',
          'mhz': 80,
          'nss': 2,
          'rx_rate': 1201.0,
          'tx_rate': 960.8,
        },
        'dhcp_expires': 36000,
        'dhcp_static': false,
        'conns': 26,
        'base_rx': 3100000.0,
        'base_tx': 420000.0,
        'total_rx': 118 * 1024 * 1024 * 1024,
        'total_tx': 8 * 1024 * 1024 * 1024,
        'today_rx': 4200 * 1024 * 1024,
        'today_tx': 310 * 1024 * 1024,
      },
      {
        'mac': '70:3a:cb:45:67:08',
        'name': 'HomePod mini',
        'hostname': 'HomePod-mini',
        'custom_name': '书房 HomePod',
        'custom_access': null,
        'icon': 'speaker',
        'ip': '10.0.0.132',
        'ipv6': null,
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 2.4G',
        'signal': -60,
        'wireless': {
          'band': '2.4 GHz',
          'signal': -60,
          'noise': -92,
          'connected_time': 86400,
          'wifi_gen': 'Wi-Fi 4',
          'mhz': 20,
          'nss': 1,
          'rx_rate': 72.2,
          'tx_rate': 72.2,
        },
        'dhcp_expires': 21000,
        'dhcp_static': false,
        'conns': 6,
        'base_rx': 96000.0,
        'base_tx': 18000.0,
        'total_rx': 4 * 1024 * 1024 * 1024,
        'total_tx': 512 * 1024 * 1024,
        'today_rx': 240 * 1024 * 1024,
        'today_tx': 36 * 1024 * 1024,
      },
      {
        'mac': '54:48:e6:56:78:09',
        'name': 'lumi-acpartner',
        'hostname': 'lumi-acpartner',
        'custom_name': '客厅空调伴侣',
        'custom_access': null,
        'icon': 'ac',
        'ip': '10.0.0.145',
        'ipv6': null,
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 2.4G',
        'signal': -66,
        'wireless': {
          'band': '2.4 GHz',
          'signal': -66,
          'noise': -92,
          'connected_time': 259200,
          'wifi_gen': 'Wi-Fi 4',
          'mhz': 20,
          'nss': 1,
          'rx_rate': 65.0,
          'tx_rate': 58.5,
        },
        'dhcp_expires': 19400,
        'dhcp_static': false,
        'conns': 3,
        'base_rx': 4200.0,
        'base_tx': 2100.0,
        'total_rx': 320 * 1024 * 1024,
        'total_tx': 180 * 1024 * 1024,
        'today_rx': 18 * 1024 * 1024,
        'today_tx': 9 * 1024 * 1024,
      },
      {
        'mac': '64:90:c1:67:89:0a',
        'name': 'mi-hub-v3',
        'hostname': 'mi-hub-v3',
        'custom_name': '米家多模网关',
        'custom_access': null,
        'icon': 'iot',
        'ip': '10.0.0.150',
        'ipv6': null,
        'device': 'br-lan',
        'state': 'REACHABLE',
        'online': true,
        'last_seen': nowSec,
        'access': 'Wi-Fi 2.4G',
        'signal': -62,
        'wireless': {
          'band': '2.4 GHz',
          'signal': -62,
          'noise': -92,
          'connected_time': 259200,
          'wifi_gen': 'Wi-Fi 4',
          'mhz': 20,
          'nss': 1,
          'rx_rate': 72.2,
          'tx_rate': 65.0,
        },
        'dhcp_expires': 18000,
        'dhcp_static': false,
        'conns': 5,
        'base_rx': 8600.0,
        'base_tx': 4300.0,
        'total_rx': 610 * 1024 * 1024,
        'total_tx': 290 * 1024 * 1024,
        'today_rx': 35 * 1024 * 1024,
        'today_tx': 14 * 1024 * 1024,
      },
      // Offline clients
      {
        'mac': '78:11:dc:78:9a:0b',
        'name': 'chuangmi-camera',
        'hostname': 'chuangmi-camera',
        'custom_name': '玄关摄像头',
        'custom_access': null,
        'icon': 'camera',
        'ip': '10.0.0.160',
        'ipv6': null,
        'device': 'br-lan',
        'state': 'STALE',
        'online': false,
        'last_seen': nowSec - 5400,
        'access': 'Wi-Fi 2.4G',
        'signal': null,
        'wireless': null,
        'dhcp_expires': 0,
        'dhcp_static': false,
        'conns': 0,
        'base_rx': 0.0,
        'base_tx': 0.0,
        'total_rx': 1200 * 1024 * 1024,
        'total_tx': 9600 * 1024 * 1024,
        'today_rx': 0,
        'today_tx': 0,
      },
      {
        'mac': '30:e1:71:89:ab:0c',
        'name': 'HP-LaserJet-M232',
        'hostname': 'HP-LaserJet',
        'custom_name': '书房激光打印机',
        'custom_access': null,
        'icon': 'printer',
        'ip': '10.0.0.170',
        'ipv6': null,
        'device': 'br-lan',
        'state': 'FAILED',
        'online': false,
        'last_seen': nowSec - 18600,
        'access': '有线',
        'signal': null,
        'wireless': null,
        'dhcp_expires': 0,
        'dhcp_static': true,
        'conns': 0,
        'base_rx': 0.0,
        'base_tx': 0.0,
        'total_rx': 145 * 1024 * 1024,
        'total_tx': 24 * 1024 * 1024,
        'today_rx': 0,
        'today_tx': 0,
      },
    ];

    _staticBindings = {
      'a4:83:e7:11:22:01': {
        'bound': true,
        'source': 'dhcp',
        'multi_mac': false,
        'ip': '10.0.0.101',
        'name': 'iPhone-16-Pro',
        'gateway_mode': 'inherit',
        'dns_mode': 'inherit',
        'dns': '',
      },
      '3c:22:fb:44:55:02': {
        'bound': true,
        'source': 'dhcp',
        'multi_mac': false,
        'ip': '10.0.0.102',
        'name': 'MacBook-Pro',
        'gateway_mode': 'inherit',
        'dns_mode': 'inherit',
        'dns': '',
      },
      'd8:bb:c1:66:77:03': {
        'bound': true,
        'source': 'dhcp',
        'multi_mac': false,
        'ip': '10.0.0.20',
        'name': 'Studio-PC',
        'gateway_mode': 'inherit',
        'dns_mode': 'custom',
        'dns': '223.5.5.5',
      },
      '00:11:32:88:99:04': {
        'bound': true,
        'source': 'dhcp',
        'multi_mac': false,
        'ip': '10.0.0.10',
        'name': 'Synology-NAS',
        'gateway_mode': 'inherit',
        'dns_mode': 'inherit',
        'dns': '',
      },
      '30:e1:71:89:ab:0c': {
        'bound': true,
        'source': 'dhcp',
        'multi_mac': false,
        'ip': '10.0.0.170',
        'name': 'HP-LaserJet',
        'gateway_mode': 'inherit',
        'dns_mode': 'inherit',
        'dns': '',
      },
    };

    _upnpRules = [
      {
        'num': 1,
        'proto': 'UDP',
        'extport': 9308,
        'intaddr': '10.0.0.120',
        'intport': 9308,
        'descr': 'PlayStation 5 Remote Play',
        'bytes': 482910200,
      },
      {
        'num': 2,
        'proto': 'TCP',
        'extport': 51413,
        'intaddr': '10.0.0.10',
        'intport': 51413,
        'descr': 'Synology Transmission',
        'bytes': 6429104200,
      },
      {
        'num': 3,
        'proto': 'UDP',
        'extport': 51413,
        'intaddr': '10.0.0.10',
        'intport': 51413,
        'descr': 'Synology Transmission DHT',
        'bytes': 1298401200,
      },
      {
        'num': 4,
        'proto': 'UDP',
        'extport': 8000,
        'intaddr': '10.0.0.20',
        'intport': 8000,
        'descr': 'Parsec Remote Desktop',
        'bytes': 239410400,
      },
    ];

    _installedPkgs = {
      'base-files': {
        'version': '1654-r28597',
        'size': 86016,
        'description': 'Base filesystem for ImmortalWrt',
      },
      'luci-app-maofan': {
        'version': '1.2.0-r1',
        'size': 212992,
        'description': 'MaoFan modern dashboard & ubus collector',
      },
      'luci-app-openclash': {
        'version': '0.46.086-beta',
        'size': 1572864,
        'description': 'Clash / Mihomo client for OpenWrt LuCI',
      },
      'luci-app-homeproxy': {
        'version': '2026.11.18-r1',
        'size': 143360,
        'description':
            'The modern ImmortalWrt proxy platform (powered by sing-box)',
      },
      'sing-box': {
        'version': '1.11.4-r1',
        'size': 8912896,
        'description': 'The universal proxy platform',
      },
      'luci-app-uugamebooster': {
        'version': '2.6',
        'size': 65536,
        'description': 'UU Game Booster',
      },
      'luci-app-samba4': {
        'version': '24.364.71483',
        'size': 49152,
        'description': 'Network Shares - Samba 4 SMB/CIFS fileserver',
      },
      'luci-app-upnp': {
        'version': '24.364.71483',
        'size': 32768,
        'description': 'Universal Plug & Play configuration module',
      },
      'luci-app-wol': {
        'version': '24.364.71483',
        'size': 24576,
        'description': 'Wake on LAN LuCI integration',
      },
      'dnsmasq-full': {
        'version': '2.90-r3',
        'size': 319488,
        'description': 'Full-featured DNS, DHCP and TFTP server',
      },
      'dropbear': {
        'version': '2024.85-r1',
        'size': 184320,
        'description': 'Small SSH2 server and client',
      },
      'firewall4': {
        'version': '2024.12.18-r1',
        'size': 94208,
        'description': 'OpenWrt nftables firewall implementation',
      },
      'curl': {
        'version': '8.11.0-r1',
        'size': 131072,
        'description': 'Client-side URL transfer utility',
      },
      'mosdns': {
        'version': '5.3.3-r1',
        'size': 8126464,
        'description': 'Flexible DNS forwarder and splitter',
      },
      'tailscale': {
        'version': '1.78.1-r1',
        'size': 11534336,
        'description': 'Zero-config mesh VPN built on WireGuard',
      },
      'kmod-nft-offload': {
        'version': '6.6.73-r1',
        'size': 40960,
        'description': 'Netfilter nf_tables hardware/software flow offload',
      },
      'nlbwmon': {
        'version': '2024.02.21-r1',
        'size': 53248,
        'description': 'Netlink bandwidth monitor for per-host accounting',
      },
      'nano': {
        'version': '8.2-r1',
        'size': 172032,
        'description': 'Small, friendly terminal text editor',
      },
    };

    _availablePkgs = {
      // Upgradable versions for 3 installed packages
      'curl': {
        'version': '8.12.1-r1',
        'size': 135168,
        'description': 'Client-side URL transfer utility',
      },
      'tailscale': {
        'version': '1.80.2-r1',
        'size': 11796480,
        'description': 'Zero-config mesh VPN built on WireGuard',
      },
      'nano': {
        'version': '8.3-r1',
        'size': 176128,
        'description': 'Small, friendly terminal text editor',
      },
      // Fresh installable packages
      'htop': {
        'version': '3.3.0-r1',
        'size': 147456,
        'description': 'Interactive process viewer for Linux',
      },
      'iperf3': {
        'version': '3.17.1-r1',
        'size': 114688,
        'description': 'Internet Protocol bandwidth measuring tool',
      },
      'tcpdump': {
        'version': '4.99.5-r1',
        'size': 524288,
        'description': 'Network monitoring and packet capture tool',
      },
      'wireguard-tools': {
        'version': '1.0.20210914-r4',
        'size': 65536,
        'description': 'WireGuard userspace configuration utility',
      },
      'luci-app-ddns': {
        'version': '24.364.71483',
        'size': 45056,
        'description': 'Dynamic DNS LuCI management interface',
      },
      'luci-app-adguardhome': {
        'version': '1.9-r2',
        'size': 73728,
        'description': 'AdGuard Home DNS ad-blocker LuCI panel',
      },
      'luci-app-zerotier': {
        'version': '1.14.2-r1',
        'size': 36864,
        'description': 'ZeroTier virtual LAN LuCI interface',
      },
      'smartmontools': {
        'version': '7.4-r1',
        'size': 393216,
        'description': 'Control and monitor S.M.A.R.T. storage devices',
      },
      'ethtool': {
        'version': '6.11-r1',
        'size': 212992,
        'description': 'Display or change Ethernet device settings',
      },
      'mtr-json': {
        'version': '0.95-r3',
        'size': 90112,
        'description': 'Combines traceroute and ping in one diagnostic tool',
      },
    };

    _syslog = [
      _logEntry(
        nowSec - 420,
        'kern',
        'notice',
        'Linux version 6.6.73 (ImmortalWrt 24.10.2 Demo)',
      ),
      _logEntry(
        nowSec - 360,
        'daemon',
        'info',
        'netifd: Interface \'wan\' is now up (pppoe-wan 113.88.142.65)',
      ),
      _logEntry(
        nowSec - 310,
        'daemon',
        'info',
        'dnsmasq-dhcp[2140]: DHCPACK(br-lan) 10.0.0.101 a4:83:e7:11:22:01 iPhone-16-Pro',
      ),
      _logEntry(
        nowSec - 280,
        'daemon',
        'info',
        'hostapd: phy0-ap0: STA 3c:22:fb:44:55:02 IEEE 802.11: associated (HT/VHT/HE 160MHz)',
      ),
      _logEntry(
        nowSec - 220,
        'daemon',
        'notice',
        'maofan-collector[3012]: hardware flow offload active, collector interval=3s',
      ),
      _logEntry(
        nowSec - 190,
        'daemon',
        'info',
        'miniupnpd[2890]: HTTP listening on port 5000 (UPnP + NAT-PMP)',
      ),
      _logEntry(
        nowSec - 140,
        'daemon',
        'info',
        'openclash: Mihomo Meta v1.19.12 started in fake-ip-tun mode',
      ),
      _logEntry(
        nowSec - 95,
        'daemon',
        'info',
        'samba4: smbd ready on br-lan (WORKGROUP, 2 shares)',
      ),
      _logEntry(
        nowSec - 42,
        'authpriv',
        'info',
        'dropbear[4201]: Pubkey auth succeeded for \'root\' from 10.0.0.102:51244',
      ),
      _logEntry(
        nowSec - 12,
        'daemon',
        'info',
        'maofan: STUN NAT probe completed -> Full Cone (NAT1)',
      ),
    ];

    _initMihomoState();
  }

  void _initMihomoState() {
    _mihomoDelays = {
      '🇭🇰 香港 IPLC 01': 32,
      '🇭🇰 香港 IPLC 02': 38,
      '🇭🇰 香港 BGP 03': 45,
      '🇯🇵 东京 BGP 01': 64,
      '🇯🇵 大阪 IIJ 02': 71,
      '🇸🇬 新加坡 GIA 01': 58,
      '🇸🇬 新加坡 AWS 02': 69,
      '🇹🇼 台北 HiNet 01': 49,
      '🇺🇸 洛杉矶 CN2 01': 142,
      '🇺🇸 硅谷 专线 02': 156,
      '🇬🇧 伦敦 节点 01': 218,
      '🇩🇪 法兰克福 01': 205,
      '🇰🇷 首尔 KT 01': 76,
      '🇦🇺 悉尼 备用 01': 268,
    };

    final hkNodes = ['🇭🇰 香港 IPLC 01', '🇭🇰 香港 IPLC 02', '🇭🇰 香港 BGP 03'];
    final jpNodes = ['🇯🇵 东京 BGP 01', '🇯🇵 大阪 IIJ 02'];
    final sgNodes = ['🇸🇬 新加坡 GIA 01', '🇸🇬 新加坡 AWS 02'];
    final otherNodes = [
      '🇹🇼 台北 HiNet 01',
      '🇺🇸 洛杉矶 CN2 01',
      '🇺🇸 硅谷 专线 02',
      '🇬🇧 伦敦 节点 01',
      '🇩🇪 法兰克福 01',
      '🇰🇷 首尔 KT 01',
      '🇦🇺 悉尼 备用 01',
    ];
    final allNodes = [...hkNodes, ...jpNodes, ...sgNodes, ...otherNodes];

    Map<String, dynamic> nodeEntry(
      String name,
      String type, {
      bool udp = true,
      bool tfo = true,
      String? provider,
    }) {
      final d = _mihomoDelays[name] ?? 80;
      return {
        'name': name,
        'type': type,
        'udp': udp,
        'xudp': type == 'Vless',
        'tfo': tfo,
        'smux': false,
        'alive': true,
        'hidden': false,
        'history': [
          {'time': DateTime.now().toIso8601String(), 'delay': d},
        ],
        'providerName': ?provider,
      };
    }

    _mihomoProxies = {
      '🚀 节点选择': {
        'name': '🚀 节点选择',
        'type': 'Selector',
        'now': '🇭🇰 香港 IPLC 01',
        'all': ['⚡ 自动选择', '♻️ 故障转移', ...allNodes, 'DIRECT'],
        'udp': true,
        'alive': true,
        'hidden': false,
      },
      '⚡ 自动选择': {
        'name': '⚡ 自动选择',
        'type': 'URLTest',
        'now': '🇭🇰 香港 IPLC 01',
        'fixed': '',
        'all': allNodes,
        'udp': true,
        'alive': true,
        'hidden': false,
        'testUrl': 'https://www.gstatic.com/generate_204',
      },
      '📺 流媒体': {
        'name': '📺 流媒体',
        'type': 'Selector',
        'now': '🇹🇼 台北 HiNet 01',
        'all': [
          '🇭🇰 香港 IPLC 01',
          '🇹🇼 台北 HiNet 01',
          '🇯🇵 东京 BGP 01',
          '🇸🇬 新加坡 GIA 01',
          '🇺🇸 洛杉矶 CN2 01',
        ],
        'udp': true,
        'alive': true,
        'hidden': false,
      },
      '🤖 AI 服务': {
        'name': '🤖 AI 服务',
        'type': 'Selector',
        'now': '🇺🇸 洛杉矶 CN2 01',
        'all': [
          '🇺🇸 洛杉矶 CN2 01',
          '🇺🇸 硅谷 专线 02',
          '🇯🇵 东京 BGP 01',
          '🇸🇬 新加坡 GIA 01',
          '🇬🇧 伦敦 节点 01',
        ],
        'udp': true,
        'alive': true,
        'hidden': false,
      },
      '♻️ 故障转移': {
        'name': '♻️ 故障转移',
        'type': 'Fallback',
        'now': '🇸🇬 新加坡 GIA 01',
        'fixed': '',
        'all': ['🇸🇬 新加坡 GIA 01', '🇭🇰 香港 IPLC 02', '🇯🇵 东京 BGP 01'],
        'udp': true,
        'alive': true,
        'hidden': false,
      },
      '🎯 全球直连': {
        'name': '🎯 全球直连',
        'type': 'Selector',
        'now': 'DIRECT',
        'all': ['DIRECT', '🚀 节点选择', 'REJECT'],
        'udp': true,
        'alive': true,
        'hidden': false,
      },
      'GLOBAL': {
        'name': 'GLOBAL',
        'type': 'Selector',
        'now': '🚀 节点选择',
        'all': ['🚀 节点选择', '⚡ 自动选择', '📺 流媒体', '🤖 AI 服务', 'DIRECT'],
        'udp': true,
        'alive': true,
        'hidden': false,
      },
      'DIRECT': {
        'name': 'DIRECT',
        'type': 'Direct',
        'udp': true,
        'alive': true,
      },
      'REJECT': {
        'name': 'REJECT',
        'type': 'Reject',
        'udp': true,
        'alive': true,
      },
      '🇭🇰 香港 IPLC 01': nodeEntry(
        '🇭🇰 香港 IPLC 01',
        'Vless',
        provider: '高速专线',
      ),
      '🇭🇰 香港 IPLC 02': nodeEntry(
        '🇭🇰 香港 IPLC 02',
        'Trojan',
        provider: '高速专线',
      ),
      '🇭🇰 香港 BGP 03': nodeEntry(
        '🇭🇰 香港 BGP 03',
        'Hysteria2',
        provider: '高速专线',
      ),
      '🇯🇵 东京 BGP 01': nodeEntry('🇯🇵 东京 BGP 01', 'Vless', provider: '高速专线'),
      '🇯🇵 大阪 IIJ 02': nodeEntry(
        '🇯🇵 大阪 IIJ 02',
        'Shadowsocks',
        provider: '高速专线',
      ),
      '🇸🇬 新加坡 GIA 01': nodeEntry(
        '🇸🇬 新加坡 GIA 01',
        'AnyTLS',
        provider: '高速专线',
      ),
      '🇸🇬 新加坡 AWS 02': nodeEntry(
        '🇸🇬 新加坡 AWS 02',
        'Trojan',
        provider: '高速专线',
      ),
      '🇹🇼 台北 HiNet 01': nodeEntry(
        '🇹🇼 台北 HiNet 01',
        'Vless',
        provider: '流媒体精选',
      ),
      '🇺🇸 洛杉矶 CN2 01': nodeEntry(
        '🇺🇸 洛杉矶 CN2 01',
        'Vless',
        provider: '高速专线',
      ),
      '🇺🇸 硅谷 专线 02': nodeEntry(
        '🇺🇸 硅谷 专线 02',
        'Hysteria2',
        provider: '流媒体精选',
      ),
      '🇬🇧 伦敦 节点 01': nodeEntry('🇬🇧 伦敦 节点 01', 'Trojan', provider: '流媒体精选'),
      '🇩🇪 法兰克福 01': nodeEntry(
        '🇩🇪 法兰克福 01',
        'Shadowsocks',
        provider: '流媒体精选',
      ),
      '🇰🇷 首尔 KT 01': nodeEntry('🇰🇷 首尔 KT 01', 'Vless', provider: '流媒体精选'),
      '🇦🇺 悉尼 备用 01': nodeEntry('🇦🇺 悉尼 备用 01', 'Trojan', provider: '流媒体精选'),
    };

    final now = DateTime.now();
    _mihomoProxyProviders = [
      {
        'name': '高速专线',
        'vehicleType': 'HTTP',
        'updatedAt': now.subtract(const Duration(hours: 2)).toIso8601String(),
        'subscriptionInfo': {
          'Upload': 18 * 1024 * 1024 * 1024,
          'Download': 142 * 1024 * 1024 * 1024,
          'Total': 500 * 1024 * 1024 * 1024,
          'Expire':
              (now.add(const Duration(days: 128)).millisecondsSinceEpoch ~/
              1000),
        },
        'proxyNames': [
          '🇭🇰 香港 IPLC 01',
          '🇭🇰 香港 IPLC 02',
          '🇭🇰 香港 BGP 03',
          '🇯🇵 东京 BGP 01',
          '🇯🇵 大阪 IIJ 02',
          '🇸🇬 新加坡 GIA 01',
          '🇸🇬 新加坡 AWS 02',
          '🇺🇸 洛杉矶 CN2 01',
        ],
      },
      {
        'name': '流媒体精选',
        'vehicleType': 'HTTP',
        'updatedAt': now.subtract(const Duration(hours: 5)).toIso8601String(),
        'subscriptionInfo': {
          'Upload': 4 * 1024 * 1024 * 1024,
          'Download': 38 * 1024 * 1024 * 1024,
          'Total': 200 * 1024 * 1024 * 1024,
          'Expire':
              (now.add(const Duration(days: 64)).millisecondsSinceEpoch ~/
              1000),
        },
        'proxyNames': [
          '🇹🇼 台北 HiNet 01',
          '🇺🇸 硅谷 专线 02',
          '🇬🇧 伦敦 节点 01',
          '🇩🇪 法兰克福 01',
          '🇰🇷 首尔 KT 01',
          '🇦🇺 悉尼 备用 01',
        ],
      },
    ];

    _mihomoRuleProviders = [
      {
        'name': 'OpenAI',
        'behavior': 'classical',
        'format': 'mrs',
        'vehicleType': 'HTTP',
        'ruleCount': 148,
        'updatedAt': now.subtract(const Duration(hours: 6)).toIso8601String(),
      },
      {
        'name': 'StreamingMedia',
        'behavior': 'domain',
        'format': 'mrs',
        'vehicleType': 'HTTP',
        'ruleCount': 2410,
        'updatedAt': now.subtract(const Duration(hours: 6)).toIso8601String(),
      },
      {
        'name': 'ChinaDirect',
        'behavior': 'domain',
        'format': 'mrs',
        'vehicleType': 'HTTP',
        'ruleCount': 86420,
        'updatedAt': now.subtract(const Duration(hours: 12)).toIso8601String(),
      },
      {
        'name': 'RejectAds',
        'behavior': 'domain',
        'format': 'mrs',
        'vehicleType': 'HTTP',
        'ruleCount': 51890,
        'updatedAt': now.subtract(const Duration(days: 1)).toIso8601String(),
      },
    ];

    _mihomoRules = [
      {
        'type': 'RuleSet',
        'payload': 'RejectAds',
        'proxy': 'REJECT',
        'size': 51890,
        'hitCount': 1842,
      },
      {
        'type': 'RuleSet',
        'payload': 'OpenAI',
        'proxy': '🤖 AI 服务',
        'size': 148,
        'hitCount': 312,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'googleapis.com',
        'proxy': '🤖 AI 服务',
        'size': 1,
        'hitCount': 194,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'github.com',
        'proxy': '🚀 节点选择',
        'size': 1,
        'hitCount': 528,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'githubusercontent.com',
        'proxy': '🚀 节点选择',
        'size': 1,
        'hitCount': 246,
      },
      {
        'type': 'RuleSet',
        'payload': 'StreamingMedia',
        'proxy': '📺 流媒体',
        'size': 2410,
        'hitCount': 745,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'youtube.com',
        'proxy': '📺 流媒体',
        'size': 1,
        'hitCount': 610,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'netflix.com',
        'proxy': '📺 流媒体',
        'size': 1,
        'hitCount': 128,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'apple.com',
        'proxy': '🎯 全球直连',
        'size': 1,
        'hitCount': 910,
      },
      {
        'type': 'DomainSuffix',
        'payload': 'icloud.com',
        'proxy': '🎯 全球直连',
        'size': 1,
        'hitCount': 435,
      },
      {
        'type': 'RuleSet',
        'payload': 'ChinaDirect',
        'proxy': '🎯 全球直连',
        'size': 86420,
        'hitCount': 14280,
      },
      {
        'type': 'GeoIP',
        'payload': 'CN',
        'proxy': '🎯 全球直连',
        'size': 1,
        'hitCount': 9420,
      },
      {
        'type': 'IPCIDR',
        'payload': '10.0.0.0/8',
        'proxy': 'DIRECT',
        'size': 1,
        'hitCount': 3120,
      },
      {
        'type': 'IPCIDR',
        'payload': '192.168.0.0/16',
        'proxy': 'DIRECT',
        'size': 1,
        'hitCount': 860,
      },
      {
        'type': 'Match',
        'payload': '',
        'proxy': '🚀 节点选择',
        'size': 1,
        'hitCount': 2640,
      },
    ];

    _mihomoConnections = [
      {
        'id': 'conn-demo-1',
        'metadata': {
          'network': 'tcp',
          'type': 'TUN',
          'sourceIP': '10.0.0.102',
          'sourcePort': '53812',
          'destinationIP': '140.82.114.4',
          'destinationPort': '443',
          'host': 'api.github.com',
          'sniffHost': 'api.github.com',
          'dnsMode': 'fake-ip',
          'processPath': 'MacBook-Pro',
        },
        'upload': 2480000,
        'download': 38400000,
        'start': now.subtract(const Duration(minutes: 14)).toIso8601String(),
        'chains': ['🇭🇰 香港 IPLC 01', '🚀 节点选择'],
        'rule': 'DomainSuffix',
        'rulePayload': 'github.com',
      },
      {
        'id': 'conn-demo-2',
        'metadata': {
          'network': 'udp',
          'type': 'TUN',
          'sourceIP': '10.0.0.115',
          'sourcePort': '61204',
          'destinationIP': '142.250.198.78',
          'destinationPort': '443',
          'host': 'rr3---sn-oguesn7z.googlevideo.com',
          'sniffHost': 'googlevideo.com',
          'dnsMode': 'fake-ip',
          'processPath': 'Apple-TV-4K',
        },
        'upload': 4120000,
        'download': 486000000,
        'start': now.subtract(const Duration(minutes: 28)).toIso8601String(),
        'chains': ['🇹🇼 台北 HiNet 01', '📺 流媒体'],
        'rule': 'RuleSet',
        'rulePayload': 'StreamingMedia',
      },
      {
        'id': 'conn-demo-3',
        'metadata': {
          'network': 'tcp',
          'type': 'TUN',
          'sourceIP': '10.0.0.20',
          'sourcePort': '49152',
          'destinationIP': '104.18.32.47',
          'destinationPort': '443',
          'host': 'api.openai.com',
          'sniffHost': 'api.openai.com',
          'dnsMode': 'fake-ip',
          'processPath': 'Studio-PC',
        },
        'upload': 6200000,
        'download': 19400000,
        'start': now.subtract(const Duration(minutes: 6)).toIso8601String(),
        'chains': ['🇺🇸 洛杉矶 CN2 01', '🤖 AI 服务'],
        'rule': 'RuleSet',
        'rulePayload': 'OpenAI',
      },
      {
        'id': 'conn-demo-4',
        'metadata': {
          'network': 'tcp',
          'type': 'TUN',
          'sourceIP': '10.0.0.101',
          'sourcePort': '51890',
          'destinationIP': '17.248.185.12',
          'destinationPort': '443',
          'host': 'p42-caldav.icloud.com',
          'sniffHost': 'p42-caldav.icloud.com',
          'dnsMode': 'normal',
          'processPath': 'iPhone-16-Pro',
        },
        'upload': 890000,
        'download': 4120000,
        'start': now.subtract(const Duration(minutes: 3)).toIso8601String(),
        'chains': ['DIRECT', '🎯 全球直连'],
        'rule': 'DomainSuffix',
        'rulePayload': 'icloud.com',
      },
      {
        'id': 'conn-demo-5',
        'metadata': {
          'network': 'tcp',
          'type': 'TUN',
          'sourceIP': '10.0.0.108',
          'sourcePort': '58441',
          'destinationIP': '172.64.155.209',
          'destinationPort': '443',
          'host': 'generativelanguage.googleapis.com',
          'sniffHost': 'generativelanguage.googleapis.com',
          'dnsMode': 'fake-ip',
          'processPath': 'iPad-Pro',
        },
        'upload': 1150000,
        'download': 12800000,
        'start': now.subtract(const Duration(minutes: 9)).toIso8601String(),
        'chains': ['🇺🇸 洛杉矶 CN2 01', '🤖 AI 服务'],
        'rule': 'DomainSuffix',
        'rulePayload': 'googleapis.com',
      },
      {
        'id': 'conn-demo-6',
        'metadata': {
          'network': 'udp',
          'type': 'TUN',
          'sourceIP': '10.0.0.120',
          'sourcePort': '9308',
          'destinationIP': '52.192.44.81',
          'destinationPort': '3478',
          'host': 'psn-match.playstation.net',
          'sniffHost': '',
          'dnsMode': 'fake-ip',
          'processPath': 'PS5-Pro',
        },
        'upload': 9400000,
        'download': 42800000,
        'start': now.subtract(const Duration(minutes: 18)).toIso8601String(),
        'chains': ['🇭🇰 香港 IPLC 01', '🚀 节点选择'],
        'rule': 'Match',
        'rulePayload': '',
      },
    ];
  }

  Map<String, dynamic> _logEntry(
    int ts,
    String facility,
    String priority,
    String text,
  ) => {'time': ts, 'facility': facility, 'priority': priority, 'text': text};

  void _appendSyslog(
    String text, {
    String facility = 'daemon',
    String priority = 'info',
  }) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    _syslog.add(_logEntry(nowSec, facility, priority, text));
    if (_syslog.length > 200) {
      _syslog.removeAt(0);
    }
  }

  // ==================== uBus JSON-RPC 2.0 Transport ====================

  Future<String> handleUbusPost(Uri uri, String body) async {
    final decoded = jsonDecode(body);
    final req = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
    final id = req['id'] ?? 1;
    final paramsList = asList(req['params']);
    if (paramsList.length < 3) {
      return jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'result': [2, {}],
      });
    }
    final object = paramsList[1]?.toString() ?? '';
    final method = paramsList[2]?.toString() ?? '';
    final callParams = paramsList.length >= 4
        ? asMap(paramsList[3])
        : const <String, dynamic>{};

    final response = _dispatchUbus(object, method, callParams);
    return jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'result': [response.code, response.data],
    });
  }

  ({int code, Map<String, dynamic> data}) _dispatchUbus(
    String object,
    String method,
    Map<String, dynamic> params,
  ) {
    if (object == 'session' && method == 'login') {
      return (
        code: 0,
        data: {
          'ubus_rpc_session': 'demo_sid_mywrt_0001',
          'timeout': 3600,
          'expires': 3600,
          'acls': {
            'ubus': {
              'maofan': ['*'],
              'uci': ['*'],
              'file': ['*'],
              'rc': ['*'],
              'service': ['*'],
              'luci': ['*'],
              'luci-rpc': ['*'],
              'network': ['*'],
              'network.device': ['*'],
              'network.interface': ['*'],
              'network.wireless': ['*'],
              'iwinfo': ['*'],
              'system': ['*'],
              'log': ['*'],
              'luci.upnp': ['*'],
              'luci.wolultra': ['*'],
              'luci.homeproxy': ['*'],
            },
          },
        },
      );
    }
    if (object == 'session' && method == 'destroy') {
      return (code: 0, data: const {});
    }

    if (object == 'system') {
      return _handleSystem(method, params);
    }
    if (object == 'maofan') {
      return _handleMaofan(method, params);
    }
    if (object == 'uci') {
      return _handleUci(method, params);
    }
    if (object == 'file') {
      return _handleFile(method, params);
    }
    if (object == 'rc') {
      return _handleRc(method, params);
    }
    if (object == 'service' && method == 'list') {
      final name = asStr(params['name']) ?? '';
      if (name.isEmpty || name == 'homeproxy') {
        final hpSvc = _services['homeproxy'];
        final hpRunning = asBool(hpSvc?['running']);
        final serverEnabled =
            asStr(_uci['homeproxy']?['server']?['enabled']) == '1';
        return (
          code: 0,
          data: {
            if (hpSvc != null)
              'homeproxy': {
                'instances': {
                  if (hpRunning) 'sing-box-c': {'running': true, 'pid': 4412},
                  if (hpRunning && serverEnabled)
                    'sing-box-s': {'running': true, 'pid': 4418},
                },
              },
          },
        );
      }
      return (code: 0, data: const {});
    }
    if (object == 'network.device' && method == 'status') {
      return (code: 0, data: _buildDeviceStatuses());
    }
    if (object == 'luci.homeproxy') {
      return _handleHomeProxyRpc(method, params);
    }
    if (object == 'log' && method == 'read') {
      final maxLines = asInt(params['lines']) ?? 120;
      final slice = _syslog.length > maxLines
          ? _syslog.sublist(_syslog.length - maxLines)
          : _syslog;
      return (code: 0, data: {'log': slice});
    }
    if (object == 'luci') {
      return _handleLuci(method, params);
    }
    if (object == 'luci-rpc' && method == 'getWirelessDevices') {
      return (code: 0, data: _buildWirelessDevicesStatus());
    }
    if (object == 'network.wireless') {
      if (method == 'status') {
        return (code: 0, data: _buildWirelessDevicesStatus());
      }
      return (code: 0, data: const {});
    }
    if (object == 'network' && method == 'reload') {
      _appendSyslog('netifd: network reloaded (demo)');
      return (code: 0, data: const {});
    }
    if (object == 'network.interface' && method == 'dump') {
      return (code: 0, data: {'interface': _buildInterfaceDump()});
    }
    if (object.startsWith('network.interface.')) {
      final ifaceName = object.substring('network.interface.'.length);
      if (method == 'down') {
        _ifaceUp[ifaceName] = false;
        _appendSyslog('netifd: Interface \'$ifaceName\' is now down');
      } else if (method == 'up' || method == 'renew' || method == 'reconnect') {
        _ifaceUp[ifaceName] = true;
        _appendSyslog('netifd: Interface \'$ifaceName\' is now up');
      }
      return (code: 0, data: const {});
    }
    if (object == 'iwinfo') {
      return _handleIwinfo(method, params);
    }
    if (object.startsWith('hostapd.') && method == 'get_clients') {
      final dev = object.substring('hostapd.'.length);
      return (code: 0, data: {'clients': {
        for (final c in _clients)
          if (c['online'] == true && asMap(c['wireless'])['device'] == dev)
            c['mac'].toString(): <String,dynamic>{}
      }});
    }
    if (object.startsWith('hostapd.') && method == 'del_client') {
      final mac = (asStr(params['addr']) ?? '').toLowerCase();
      for (final c in _clients) {
        if ((c['mac'] as String).toLowerCase() == mac) {
          c['online'] = false;
          c['state'] = 'STALE';
          c['conns'] = 0;
          _appendSyslog('hostapd: deauthenticated $mac (requested by user)');
          break;
        }
      }
      return (code: 0, data: const {});
    }
    if (object == 'luci.wolultra' && method == 'wake') {
      final mac = (asStr(params['mac']) ?? '').toLowerCase();
      for (final c in _clients) {
        if ((c['mac'] as String).toLowerCase() == mac) {
          c['online'] = true;
          c['state'] = 'REACHABLE';
          c['last_seen'] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          _appendSyslog('wol: magic packet sent to $mac (${c['name']})');
          break;
        }
      }
      return (code: 0, data: {'ok': true});
    }
    if (object == 'luci.upnp') {
      if (method == 'get_status') {
        final enabled = asBool(
          _uci['upnpd']?['config']?['enabled'],
          fallback: true,
        );
        return (code: 0, data: {'rules': enabled ? _upnpRules : const []});
      }
      if (method == 'delete_rule') {
        final token = asInt(params['token']) ?? -1;
        _upnpRules.removeWhere((r) => asInt(r['num']) == token);
        _appendSyslog('miniupnpd: removed UPnP mapping #$token');
        return (code: 0, data: const {});
      }
    }

    return (code: 0, data: const {});
  }

  // ==================== System RPCs ====================

  ({int code, Map<String, dynamic> data}) _handleSystem(
    String method,
    Map<String, dynamic> params,
  ) {
    switch (method) {
      case 'board':
        return (
          code: 0,
          data: {
            'model': 'MyWRT AX6000 Pro (Demo)',
            'hostname': hostname,
            'kernel': '6.6.73',
            'system': 'ARMv8 Processor rev 4 (Cortex-A53 x4)',
            'release': {
              'distribution': 'ImmortalWrt',
              'version': '24.10.2',
              'target': 'mediatek/filogic',
              'description': 'ImmortalWrt 24.10.2 (Demo)',
            },
          },
        );
      case 'reboot':
        _uptimeBaseSec = 5;
        _appendSyslog('system: simulated router reboot completed');
        return (code: 0, data: const {});
      case 'validate_firmware_image':
        return (
          code: 0,
          data: {
            'valid': true,
            'forceable': true,
            'allow_backup': true,
            'tests': {'fwtool_signature': true, 'fwtool_device_match': true},
          },
        );
      case 'sysupgrade':
        _appendSyslog('sysupgrade: simulated firmware flash completed');
        return (code: 0, data: const {});
      default:
        return (code: 0, data: const {});
    }
  }

  // ==================== MaoFan RPCs ====================

  ({int code, Map<String, dynamic> data}) _handleMaofan(
    String method,
    Map<String, dynamic> params,
  ) {
    switch (method) {
      case 'snapshot':
        return (
          code: 0,
          data: _buildSnapshot(includeHistory: asBool(params['history'])),
        );
      case 'connections':
        return (code: 0, data: _buildConnectionsResponse(params));
      case 'device_save':
        final mac = (asStr(params['mac']) ?? '').toLowerCase();
        final name = (params['name'] ?? '').toString().trim();
        final icon = (params['icon'] ?? '').toString().trim();
        final access = (params['access'] ?? 'auto').toString().trim();
        for (final c in _clients) {
          if ((c['mac'] as String).toLowerCase() == mac) {
            c['custom_name'] = name.isEmpty ? null : name;
            if (name.isNotEmpty) c['name'] = name;
            c['icon'] = icon.isEmpty || icon == 'auto' ? c['icon'] : icon;
            if (access == 'wired') {
              c['custom_access'] = 'wired';
              c['access'] = '有线';
            } else if (access == 'wifi') {
              c['custom_access'] = 'wifi';
              c['access'] = 'Wi-Fi';
            } else {
              c['custom_access'] = null;
              c['access'] = c['wireless'] != null
                  ? ((c['wireless'] as Map)['band'] == '5 GHz'
                        ? 'Wi-Fi 5G'
                        : 'Wi-Fi 2.4G')
                  : '有线';
            }
            _appendSyslog(
              'maofan: updated device $mac -> name=${c['name']} icon=${c['icon']}',
            );
            return (code: 0, data: {'ok': true});
          }
        }
        return (code: 0, data: {'ok': false, 'error': '未找到设备 $mac'});
      case 'static_ip_get':
        final mac = (asStr(params['mac']) ?? '').toLowerCase();
        final binding =
            _staticBindings[mac] ??
            const {
              'bound': false,
              'source': 'none',
              'multi_mac': false,
              'ip': '',
              'name': '',
              'gateway_mode': 'inherit',
              'dns_mode': 'inherit',
              'dns': '',
            };
        return (
          code: 0,
          data: {
            'ok': true,
            'mode': 'dhcp',
            'dg_enabled': true,
            'lan_ip': asStr(_uci['network']?['lan']?['ipaddr']) ?? '10.0.0.1',
            'presets': [
              {'id': 'main', 'label': '主路由默认', 'address': '10.0.0.1'},
              {'id': 'bypass', 'label': '旁路由 OpenClash', 'address': '10.0.0.2'},
            ],
            'binding': binding,
          },
        );
      case 'static_ip_save':
        final mac = (asStr(params['mac']) ?? '').toLowerCase();
        final action = asStr(params['action']) ?? 'set';
        if (action == 'delete' || action == 'remove' || action == 'unbind') {
          _staticBindings.remove(mac);
          for (final c in _clients) {
            if ((c['mac'] as String).toLowerCase() == mac) {
              c['dhcp_static'] = false;
            }
          }
          _appendSyslog('dnsmasq: removed static DHCP lease for $mac');
        } else {
          final ip = asStr(params['ip']) ?? '10.0.0.188';
          final name = asStr(params['name']) ?? '';
          _staticBindings[mac] = {
            'bound': true,
            'source': 'dhcp',
            'multi_mac': false,
            'ip': ip,
            'name': name,
            'gateway_mode': asStr(params['gateway_mode']) ?? 'inherit',
            'dns_mode': asStr(params['dns_mode']) ?? 'inherit',
            'dns': asStr(params['dns']) ?? '',
          };
          for (final c in _clients) {
            if ((c['mac'] as String).toLowerCase() == mac) {
              c['dhcp_static'] = true;
              c['ip'] = ip;
              if (name.isNotEmpty) c['hostname'] = name;
            }
          }
          _appendSyslog('dnsmasq: bound static lease $mac -> $ip');
        }
        return (code: 0, data: {'ok': true});
      case 'settings_save':
        _maofanSettings['wan'] = asStr(params['wan']) ?? 'auto';
        _maofanSettings['nav_layout'] = asStr(params['nav_layout']) ?? 'side';
        _maofanSettings['temp_layout'] = asStr(params['temp_layout']) ?? 'grid';
        _maofanSettings['brand_title'] = (params['brand_title'] ?? '')
            .toString();
        _maofanSettings['wallpaper_mode'] =
            asStr(params['wallpaper_mode']) ?? 'bing';
        _maofanSettings['update_check'] = asBool(
          params['update_check'],
          fallback: true,
        );
        _uci['maofan']?['main']?.addAll({
          'wan': _maofanSettings['wan'],
          'nav_layout': _maofanSettings['nav_layout'],
          'temp_layout': _maofanSettings['temp_layout'],
          'brand_title': _maofanSettings['brand_title'],
          'wallpaper_mode': _maofanSettings['wallpaper_mode'],
          'update_check': _maofanSettings['update_check'] == true ? '1' : '0',
        });
        _appendSyslog('maofan: settings saved');
        return (code: 0, data: {'ok': true, 'restarted': false});
      case 'config_export':
        final devices = <Map<String, dynamic>>[];
        for (final c in _clients) {
          final cname = (c['custom_name'] as String?)?.trim() ?? '';
          final cacc = (c['custom_access'] as String?)?.trim() ?? '';
          final icon = (c['icon'] as String?)?.trim() ?? '';
          if (cname.isNotEmpty || cacc.isNotEmpty || icon.isNotEmpty) {
            devices.add({
              'mac': (c['mac'] as String).toLowerCase(),
              if (cname.isNotEmpty) 'name': cname,
              if (icon.isNotEmpty) 'icon': icon,
              if (cacc.isNotEmpty) 'access': cacc,
            });
          }
        }
        return (
          code: 0,
          data: {
            'ok': true,
            'schema': 'maofan-backup-v1',
            'exported_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
            'settings': Map<String, dynamic>.from(_maofanSettings),
            'devices': devices,
          },
        );
      case 'config_import':
        Map<String, dynamic>? parsed;
        final rawPayload = params['payload'];
        if (rawPayload is String && rawPayload.trim().isNotEmpty) {
          try {
            final dec = jsonDecode(rawPayload);
            if (dec is Map) parsed = Map<String, dynamic>.from(dec);
          } catch (_) {}
        } else if (rawPayload is Map) {
          parsed = Map<String, dynamic>.from(rawPayload);
        }
        if (parsed == null ||
            (parsed['settings'] is! Map && parsed['devices'] is! List)) {
          return (
            code: 0,
            data: {
              'ok': false,
              'error': '备份 JSON 格式不正确，缺少 devices 或 settings 字段',
            },
          );
        }
        var updatedSettings = false;
        if (parsed['settings'] is Map) {
          final st = asMap(parsed['settings']);
          if (st['wan'] is String) _maofanSettings['wan'] = st['wan'];
          if (st['nav_layout'] == 'top' || st['nav_layout'] == 'side') {
            _maofanSettings['nav_layout'] = st['nav_layout'];
          }
          if (st['temp_layout'] == 'stack' || st['temp_layout'] == 'grid') {
            _maofanSettings['temp_layout'] = st['temp_layout'];
          }
          if (st['brand_title'] is String) {
            _maofanSettings['brand_title'] = st['brand_title'];
          }
          if (st['wallpaper_mode'] is String) {
            _maofanSettings['wallpaper_mode'] = st['wallpaper_mode'];
          }
          if (st['update_check'] is bool) {
            _maofanSettings['update_check'] = st['update_check'];
          }
          updatedSettings = true;
        }
        var importedDevices = 0;
        if (parsed['devices'] is List) {
          for (final item in parsed['devices'] as List) {
            if (item is! Map) continue;
            final mac = (item['mac'] ?? '').toString().trim().toLowerCase();
            if (mac.isEmpty) continue;
            for (final c in _clients) {
              if ((c['mac'] as String).toLowerCase() == mac) {
                final n = (item['name'] ?? '').toString().trim();
                final ic = (item['icon'] ?? '').toString().trim();
                final ac = (item['access'] ?? '').toString().trim();
                if (n.isNotEmpty) {
                  c['custom_name'] = n;
                  c['name'] = n;
                }
                if (ic.isNotEmpty) c['icon'] = ic;
                if (ac.isNotEmpty) c['custom_access'] = ac;
                break;
              }
            }
            importedDevices++;
          }
        }
        _appendSyslog(
          'maofan: imported config backup ($importedDevices devices)',
        );
        return (
          code: 0,
          data: {
            'ok': true,
            'imported_devices': importedDevices,
            'updated_settings': updatedSettings,
            'settings': updatedSettings ? _maofanSettings : null,
          },
        );
      case 'nat_start':
        _natRunning = true;
        Timer(const Duration(milliseconds: 1100), () {
          _natRunning = false;
          _natUpdatedEpoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          _appendSyslog('maofan: STUN NAT check finished -> $_natType');
        });
        return (code: 0, data: {'started': true});
      case 'upgrade_start':
        final target = (asStr(params['target']) ?? '1.3.0').replaceFirst(
          RegExp(r'^[vV]'),
          '',
        );
        _upgradeTarget = target.isEmpty ? '1.3.0' : target;
        _upgradeStartedAt = DateTime.now();
        _appendSyslog(
          'maofan: started simulated online upgrade to v$_upgradeTarget',
        );
        return (
          code: 0,
          data: {
            'ok': true,
            'started': true,
            'running': true,
            'message': '已启动模拟在线升级至 v$_upgradeTarget',
          },
        );
      case 'upgrade_status':
        return (code: 0, data: _buildUpgradeStatus());
      default:
        return (code: 0, data: const {});
    }
  }

  Map<String, dynamic> _buildUpgradeStatus() {
    final started = _upgradeStartedAt;
    if (started == null) {
      return {
        'ok': true,
        'state': 'idle',
        'step': 0,
        'total': 5,
        'percent': 0,
        'version': _maofanVersion,
        'message': '空闲',
        'log': '',
      };
    }
    final elapsedMs = DateTime.now().difference(started).inMilliseconds;
    if (elapsedMs < 700) {
      return {
        'ok': true,
        'state': 'running',
        'step': 1,
        'total': 5,
        'percent': 20,
        'version': _upgradeTarget,
        'message': '正在检查镜像源与版本元数据...',
        'log': '[1/5] Fetching release manifest for v$_upgradeTarget...',
      };
    }
    if (elapsedMs < 1500) {
      return {
        'ok': true,
        'state': 'running',
        'step': 2,
        'total': 5,
        'percent': 45,
        'version': _upgradeTarget,
        'message': '正在下载 luci-theme-maofan v$_upgradeTarget...',
        'log':
            '[1/5] Manifest OK\n[2/5] Downloading maofan-v$_upgradeTarget.tar.gz (100%)',
      };
    }
    if (elapsedMs < 2300) {
      return {
        'ok': true,
        'state': 'running',
        'step': 3,
        'total': 5,
        'percent': 70,
        'version': _upgradeTarget,
        'message': '正在校验 SHA-256 与解压安装包...',
        'log': '[1/5] Manifest OK\n[2/5] Download complete\n[3/5] SHA-256 verified',
      };
    }
    if (elapsedMs < 3100) {
      return {
        'ok': true,
        'state': 'running',
        'step': 4,
        'total': 5,
        'percent': 90,
        'version': _upgradeTarget,
        'message': '正在重载 rpcd 与 maofan-collector...',
        'log': '[1/5] Manifest OK\n[2/5] Download complete\n[3/5] Verified\n[4/5] Reloading services...',
      };
    }
    _maofanVersion = _upgradeTarget;
    _files['/www/luci-static/resources/maofan/dashboard.js'] =
        "const MAOFAN_VERSION = '$_maofanVersion';\n";
    return {
      'ok': true,
      'state': 'done',
      'step': 5,
      'total': 5,
      'percent': 100,
      'version': _maofanVersion,
      'message': '已模拟升级完成至 v$_maofanVersion',
      'log':
          '[1/5] Manifest OK\n[2/5] Download complete\n[3/5] Verified\n[4/5] Services reloaded\n[5/5] Done! Active version: v$_maofanVersion',
    };
  }

  Map<String, dynamic> _buildSnapshot({required bool includeHistory}) {
    _tick++;
    final now = DateTime.now();
    final nowSec = now.millisecondsSinceEpoch ~/ 1000;
    final elapsedSec = now.difference(_createdAt).inSeconds;
    final uptime = _uptimeBaseSec + elapsedSec;
    final wanUp = _ifaceUp['wan'] ?? true;

    // Smooth wave + slight noise for realistic live WAN/LAN speed charts
    final wave = math.sin(_tick * 0.45) * 0.35 + math.cos(_tick * 0.21) * 0.25;
    final rxRate = wanUp
        ? (18500000.0 * (1.0 + wave) + _rng.nextDouble() * 4200000.0).clamp(
            1200000.0,
            68000000.0,
          )
        : 0.0;
    final txRate = wanUp
        ? (4600000.0 * (1.0 + wave * 0.6) + _rng.nextDouble() * 1400000.0)
              .clamp(350000.0, 18000000.0)
        : 0.0;

    _totalRxBytes += (rxRate * 3).round();
    _totalTxBytes += (txRate * 3).round();

    final cpuPct =
        (14.5 + (rxRate / 68000000.0) * 18.0 + _rng.nextDouble() * 4.5).clamp(
          6.0,
          58.0,
        );
    final deltaTicks = 400;
    final deltaIdle = (deltaTicks * (1.0 - cpuPct / 100.0)).round();
    _cpuTotalTicks += deltaTicks;
    _cpuIdleTicks += deltaIdle;

    final fwDef = _uci['firewall']?['cfg01e63d'] ?? const <String, dynamic>{};
    final swOffload = asBool(fwDef['flow_offloading']);
    final hwOffload = asBool(fwDef['flow_offloading_hw']);
    final offloadMode = hwOffload ? 'hw' : (swOffload ? 'sw' : 'off');
    final offloadLabel = hwOffload
        ? '硬件加速 (HWNAT)'
        : (swOffload ? '软件加速 (SW Offload)' : '未开启加速');

    // Build live radios from UCI wireless
    final radios = _buildSnapshotRadios();

    // Build online / offline clients & accounting rates
    final onlineClients = <Map<String, dynamic>>[];
    final offlineClients = <Map<String, dynamic>>[];
    final accTotals = <String, dynamic>{};
    final accToday = <String, dynamic>{};
    final accRates = <String, dynamic>{};
    final accDailyByMac = <String, List<List<int>>>{};
    int totalConns = 18;

    final dayLabels = <String>[
      for (var i = 6; i >= 0; i--)
        () {
          final d = now.subtract(Duration(days: i));
          return '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        }(),
    ];

    for (final c in _clients) {
      final mac = (c['mac'] as String).toLowerCase();
      final isOnline = asBool(c['online']);
      final clientJson = Map<String, dynamic>.from(c)
        ..remove('base_rx')
        ..remove('base_tx')
        ..remove('total_rx')
        ..remove('total_tx')
        ..remove('today_rx')
        ..remove('today_tx');
      if (isOnline) {
        clientJson['last_seen'] = nowSec;
        onlineClients.add(clientJson);
        totalConns += asInt(c['conns']) ?? 0;
      } else {
        offlineClients.add(clientJson);
      }

      final baseRx = (c['base_rx'] as num?)?.toDouble() ?? 0.0;
      final baseTx = (c['base_tx'] as num?)?.toDouble() ?? 0.0;
      final curRx = (isOnline && wanUp)
          ? (baseRx * (0.7 + _rng.nextDouble() * 0.7)).roundToDouble()
          : 0.0;
      final curTx = (isOnline && wanUp)
          ? (baseTx * (0.7 + _rng.nextDouble() * 0.7)).roundToDouble()
          : 0.0;
      c['total_rx'] = ((c['total_rx'] as int?) ?? 0) + (curRx * 3).round();
      c['total_tx'] = ((c['total_tx'] as int?) ?? 0) + (curTx * 3).round();
      c['today_rx'] = ((c['today_rx'] as int?) ?? 0) + (curRx * 3).round();
      c['today_tx'] = ((c['today_tx'] as int?) ?? 0) + (curTx * 3).round();

      accTotals[mac] = {'rx': c['total_rx'], 'tx': c['total_tx']};
      accToday[mac] = {'rx': c['today_rx'], 'tx': c['today_tx']};
      accRates[mac] = {
        'rx': curRx,
        'tx': curTx,
        'h': [
          for (var j = 0; j < 12; j++)
            [
              nowSec - (12 - j) * 3,
              (curRx * (0.75 + 0.25 * math.sin((_tick + j) * 0.7))).round(),
              (curTx * (0.75 + 0.25 * math.cos((_tick + j) * 0.7))).round(),
            ],
        ],
      };
      final dailySeed = (c['today_rx'] as int? ?? 1000000).clamp(
        1024 * 1024,
        20 * 1024 * 1024 * 1024,
      );
      accDailyByMac[mac] = [
        for (var d = 0; d < 7; d++)
          [
            (dailySeed * (0.65 + (d % 3) * 0.22)).round(),
            (dailySeed * 0.18 * (0.7 + (d % 2) * 0.3)).round(),
          ],
      ];
    }

    final wanUci = _uci['network']?['wan'] ?? const <String, dynamic>{};
    final wanProto = asStr(wanUci['proto']) ?? 'pppoe';
    final wanDns = wanUci['dns'] is List
        ? (wanUci['dns'] as List).map((e) => e.toString()).toList()
        : const ['223.5.5.5', '119.29.29.29'];

    final wanItem = {
      'name': 'wan',
      'label': '主宽带 (PPPoE)',
      'role': 'wan',
      'bypass': false,
      'up': wanUp,
      'device': 'pppoe-wan',
      'phys_device': 'eth1',
      'proto': wanProto,
      'metric': asInt(wanUci['metric']) ?? 10,
      'uptime': wanUp ? uptime : 0,
      'ip': wanUp ? '113.88.142.65' : null,
      'gateway': wanUp ? '113.88.128.1' : null,
      'gateway_latency_ms': wanUp ? (3.8 + _rng.nextDouble() * 1.4) : null,
      'dns': wanDns,
      'ipv6': wanUp && (_ifaceUp['wan6'] ?? true)
          ? '240e:3b4:1a20::1/64'
          : null,
      'ipv6_addr': wanUp && (_ifaceUp['wan6'] ?? true)
          ? '240e:3b4:1a20::1'
          : null,
      'ipv6_prefix': wanUp && (_ifaceUp['wan6'] ?? true)
          ? '240e:3b4:1a20::/56'
          : null,
      'counters': {'rx': _totalRxBytes, 'tx': _totalTxBytes},
      'rate': {'rx': rxRate, 'tx': txRate},
      'nat': {
        'type': _natType,
        'mapped_ip': '113.88.142.65',
        'mapped_port': 48210,
        'wan_ip': '113.88.142.65',
        'server': 'stun.miwifi.com:3478',
        'updated': _natUpdatedEpoch,
      },
    };

    final wanHistory = includeHistory
        ? [
            for (var i = 35; i >= 0; i--)
              [
                nowSec - i * 3,
                wanUp
                    ? (16500000 +
                              math.sin((_tick - i) * 0.45) * 6800000 +
                              math.cos((_tick - i) * 0.21) * 3200000)
                          .clamp(1200000.0, 58000000.0)
                    : 0.0,
                wanUp
                    ? (4200000 + math.sin((_tick - i) * 0.35) * 1800000).clamp(
                        400000.0,
                        14000000.0,
                      )
                    : 0.0,
              ],
          ]
        : const [];

    return {
      'time': nowSec,
      'uptime': uptime,
      'board': {
        'model': 'MyWRT AX6000 Pro (Demo)',
        'release': 'ImmortalWrt 24.10.2 (Demo)',
        'hostname': hostname,
        'target': 'mediatek/filogic',
        'kernel': '6.6.73',
      },
      'wan': {
        'name': 'wan',
        'role': 'wan',
        'bypass': false,
        'up': wanUp,
        'device': 'pppoe-wan',
        'proto': wanProto,
        'ip': wanUp ? '113.88.142.65' : null,
        'gateway': wanUp ? '113.88.128.1' : null,
        'gateway_latency_ms': wanUp ? (3.8 + _rng.nextDouble() * 1.4) : null,
        'dns': wanDns,
        'ipv6': wanUp && (_ifaceUp['wan6'] ?? true)
            ? '240e:3b4:1a20::1/64'
            : null,
        'ipv6_addr': wanUp && (_ifaceUp['wan6'] ?? true)
            ? '240e:3b4:1a20::1'
            : null,
        'ipv6_prefix': wanUp && (_ifaceUp['wan6'] ?? true)
            ? '240e:3b4:1a20::/56'
            : null,
        'online_count': wanUp ? 1 : 0,
        'total_count': 1,
        'multi': false,
      },
      'wans': [wanItem],
      'counters': {'rx': _totalRxBytes, 'tx': _totalTxBytes},
      'latest_rate': {'rx': rxRate, 'tx': txRate},
      'cpu': {'total': _cpuTotalTicks, 'idle': _cpuIdleTicks},
      'cpu_cores': 4,
      'cpu_freq_mhz': 2000,
      'cpu_percent': cpuPct,
      'memory': {
        'total': 1024 * 1024 * 1024,
        'free': 348 * 1024 * 1024,
        'shared': 18 * 1024 * 1024,
        'buffered': 44 * 1024 * 1024,
        'available': 612 * 1024 * 1024,
        'cached': 220 * 1024 * 1024,
      },
      'storage': {
        'frsize': 4096,
        'btotal': 65536, // 256 MB
        'bavail': 44120, // ~172 MB free
      },
      'temperatures': {
        'cpu': 47.2 + math.sin(_tick * 0.3) * 1.6,
        'wifi': 51.8 + math.cos(_tick * 0.25) * 1.4,
        'wifi_details': [
          {'band': '5 GHz', 'temp': 51.8 + math.cos(_tick * 0.25) * 1.4},
          {'band': '2.4 GHz', 'temp': 45.4 + math.sin(_tick * 0.2) * 1.0},
        ],
      },
      'features': {
        'offload': {
          'enabled': swOffload || hwOffload,
          'label': offloadLabel,
          'mode': offloadMode,
          'hw_flows': hwOffload,
        },
        'congestion': {'enabled': true, 'label': 'BBR', 'algo': 'bbr'},
        'fullcone': {'enabled': true, 'label': 'FullCone NAT'},
      },
      'connections': {'count': totalConns + _rng.nextInt(15), 'max': 65536},
      'radios': radios,
      'clients': onlineClients,
      'offline_clients': offlineClients,
      'traffic_stats': {
        'dates': dayLabels,
        'daily': [
          [42 * 1024 * 1024 * 1024, 9 * 1024 * 1024 * 1024],
          [56 * 1024 * 1024 * 1024, 14 * 1024 * 1024 * 1024],
          [38 * 1024 * 1024 * 1024, 8 * 1024 * 1024 * 1024],
          [69 * 1024 * 1024 * 1024, 17 * 1024 * 1024 * 1024],
          [51 * 1024 * 1024 * 1024, 12 * 1024 * 1024 * 1024],
          [74 * 1024 * 1024 * 1024, 19 * 1024 * 1024 * 1024],
          [46 * 1024 * 1024 * 1024, 11 * 1024 * 1024 * 1024],
        ],
        'hourly': [
          for (var h = 0; h < 24; h++)
            [
              ((1.2 + (h >= 19 || h <= 1 ? 2.4 : (h >= 9 ? 1.1 : 0.3))) *
                      1024 *
                      1024 *
                      1024)
                  .round(),
              ((0.35 + (h >= 19 ? 0.65 : 0.25)) * 1024 * 1024 * 1024).round(),
            ],
        ],
        'current_hour': now.hour,
      },
      'accounting': {
        'available': true,
        'source': 'nlbwmon',
        'period': '近 7 天',
        'interval': 3,
        'updated': nowSec,
        'totals': accTotals,
        'today': accToday,
        'daily': {'dates': dayLabels, 'by_mac': accDailyByMac},
        'rates': accRates,
      },
      'collector': {
        'running': asBool(
          _services['maofan-collector']?['running'],
          fallback: true,
        ),
        'interval': 3,
        'updated': nowSec,
        'samples': 1420 + _tick,
      },
      'ports': [
        {
          'name': 'eth1',
          'label': 'WAN',
          'role': 'wan',
          'media': 'rj45',
          'up': wanUp,
          'speed': wanUp ? 2500 : 0,
          'duplex': 'full',
        },
        {
          'name': 'lan1',
          'label': 'LAN1',
          'role': 'lan',
          'media': 'rj45',
          'up': true,
          'speed': 2500,
          'duplex': 'full',
        },
        {
          'name': 'lan2',
          'label': 'LAN2',
          'role': 'lan',
          'media': 'rj45',
          'up': true,
          'speed': 1000,
          'duplex': 'full',
        },
        {
          'name': 'lan3',
          'label': 'LAN3',
          'role': 'lan',
          'media': 'rj45',
          'up': true,
          'speed': 1000,
          'duplex': 'full',
        },
        {
          'name': 'lan4',
          'label': 'LAN4',
          'role': 'lan',
          'media': 'rj45',
          'up': false,
          'speed': 0,
          'duplex': null,
        },
      ],
      'usb_ports': [
        {
          'name': 'usb1',
          'label': 'USB 3.0',
          'role': 'usb',
          'media': 'usb',
          'up': true,
          'speed': 5000,
          'usb_gen': '3.0',
          'product': 'SanDisk Extreme Pro 1TB',
        },
      ],
      'nat': {
        'type': _natType,
        'mapped_ip': '113.88.142.65',
        'mapped_port': 48210,
        'wan_ip': '113.88.142.65',
        'server': 'stun.miwifi.com:3478',
        'updated': _natUpdatedEpoch,
      },
      'nat_running': _natRunning,
      'settings': {
        ..._maofanSettings,
        'interfaces': [
          {
            'name': 'wan',
            'up': wanUp,
            'proto': wanProto,
            'device': 'pppoe-wan',
          },
          {
            'name': 'wan6',
            'up': _ifaceUp['wan6'] ?? true,
            'proto': 'dhcpv6',
            'device': 'eth1',
          },
          {'name': 'lan', 'up': true, 'proto': 'static', 'device': 'br-lan'},
        ],
      },
      'update': {
        'enabled': _maofanSettings['update_check'] == true,
        'url': MaofanUpdateInfo.defaultMetadataUrl,
        'version': _maofanVersion,
      },
      if (includeHistory) 'history': {'wan': wanHistory},
    };
  }

  List<Map<String, dynamic>> _buildSnapshotRadios() {
    final w = _uci['wireless'] ?? const {};
    final radios = <Map<String, dynamic>>[];
    int apIndex = 0;
    w.forEach((secName, sec) {
      if (sec['.type'] != 'wifi-iface') return;
      final devName = asStr(sec['device']) ?? 'radio0';
      final dev = w[devName] ?? const <String, dynamic>{};
      if (asBool(sec['disabled']) || asBool(dev['disabled'])) return;
      final is5g = (asStr(dev['band']) ?? '5g') == '5g';
      final ifname = devName == 'radio0'
          ? (secName == 'default_radio0' ? 'phy0-ap0' : 'phy0-ap1')
          : 'phy1-ap0';
      final chStr = asStr(dev['channel']) ?? (is5g ? '36' : '6');
      final ch = int.tryParse(chStr) ?? (is5g ? 36 : 6);
      final clientCount = _clients.where((c) {
        if (!asBool(c['online'])) return false;
        final cw = asMap(c['wireless']);
        if (cw.isEmpty) return false;
        if (secName == 'guest_radio0') return false;
        return is5g ? cw['band'] == '5 GHz' : cw['band'] == '2.4 GHz';
      }).length;
      radios.add({
        'device': ifname,
        'ssid': asStr(sec['ssid']) ?? secName,
        'band': is5g ? '5 GHz' : '2.4 GHz',
        'channel': ch,
        'frequency': is5g ? (5000 + ch * 5) : (2407 + ch * 5),
        'htmode': asStr(dev['htmode']) ?? (is5g ? 'HE160' : 'HE40'),
        'encryption': asStr(sec['encryption']) ?? 'sae-mixed',
        'clients': clientCount,
      });
      apIndex++;
    });
    if (apIndex < 0) return const [];
    return radios;
  }

  Map<String, dynamic> _buildWirelessDevicesStatus() {
    final w = _uci['wireless'] ?? const {};
    final out = <String, dynamic>{};
    w.forEach((secName, sec) {
      if (sec['.type'] != 'wifi-device') return;
      final is5g = (asStr(sec['band']) ?? '5g') == '5g';
      final ch = int.tryParse(asStr(sec['channel']) ?? '') ?? (is5g ? 36 : 6);
      final htmode = asStr(sec['htmode']) ?? (is5g ? 'HE160' : 'HE40');
      final ifaces = <Map<String, dynamic>>[];
      var idx = 0;
      w.forEach((iName, iSec) {
        if (iSec['.type'] == 'wifi-iface' && iSec['device'] == secName) {
          final ifname = '${secName == 'radio0' ? 'phy0' : 'phy1'}-ap$idx';
          ifaces.add({
            'section': iName,
            'ifname': ifname,
            'config': iSec,
            'iwinfo': {
              'ifname': ifname,
              'ssid': asStr(iSec['ssid']) ?? iName,
              'channel': ch,
              'htmode': htmode,
              'txpower': asInt(sec['txpower']) ?? (is5g ? 23 : 20),
              'country': asStr(sec['country']) ?? 'CN',
            },
          });
          idx++;
        }
      });
      out[secName] = {
        'up': !asBool(sec['disabled']),
        'config': sec,
        'interfaces': ifaces,
      };
    });
    return out;
  }

  Map<String, dynamic> _buildConnectionsResponse(Map<String, dynamic> params) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final filterIp = (asStr(params['ip']) ?? '').toLowerCase();
    final filterProto = (asStr(params['proto']) ?? '').toLowerCase();
    final filterState = (asStr(params['state']) ?? '').toLowerCase();
    final filterQ = (asStr(params['q']) ?? '').toLowerCase();
    final limit = asInt(params['limit']) ?? 200;

    final allEntries = <Map<String, dynamic>>[
      {
        'proto': 'tcp',
        'state': 'ESTABLISHED',
        'state_group': 'established',
        'src_ip': '10.0.0.102',
        'src_port': 53812,
        'dst_ip': '140.82.114.4',
        'dst_port': 443,
        'service': 'HTTPS (GitHub)',
        'device_name': 'MacBook Pro M4',
        'device_mac': '3c:22:fb:44:55:02',
        'device_icon': 'laptop',
        'is_router': false,
        'timeout': 7320,
        'bytes': 40880000 + _tick * 42000,
        'packets': 31200 + _tick * 28,
      },
      {
        'proto': 'udp',
        'state': 'ASSURED',
        'state_group': 'assured',
        'src_ip': '10.0.0.115',
        'src_port': 61204,
        'dst_ip': '142.250.198.78',
        'dst_port': 443,
        'service': 'QUIC (YouTube 4K)',
        'device_name': '客厅 Apple TV',
        'device_mac': 'c8:69:cd:23:45:06',
        'device_icon': 'tv',
        'is_router': false,
        'timeout': 168,
        'bytes': 492100000 + _tick * 210000,
        'packets': 382000 + _tick * 150,
      },
      {
        'proto': 'tcp',
        'state': 'ESTABLISHED',
        'state_group': 'established',
        'src_ip': '10.0.0.20',
        'src_port': 49152,
        'dst_ip': '104.18.32.47',
        'dst_port': 443,
        'service': 'HTTPS (OpenAI API)',
        'device_name': '工作站主机',
        'device_mac': 'd8:bb:c1:66:77:03',
        'device_icon': 'desktop',
        'is_router': false,
        'timeout': 7410,
        'bytes': 25600000 + _tick * 18000,
        'packets': 19400 + _tick * 16,
      },
      {
        'proto': 'tcp',
        'state': 'ESTABLISHED',
        'state_group': 'established',
        'src_ip': '10.0.0.10',
        'src_port': 51413,
        'dst_ip': '185.125.190.59',
        'dst_port': 6881,
        'service': 'BitTorrent',
        'device_name': '群晖 NAS',
        'device_mac': '00:11:32:88:99:04',
        'device_icon': 'nas',
        'is_router': false,
        'timeout': 6940,
        'bytes': 1240000000 + _tick * 340000,
        'packets': 920000 + _tick * 220,
      },
      {
        'proto': 'tcp',
        'state': 'ESTABLISHED',
        'state_group': 'established',
        'src_ip': '10.0.0.101',
        'src_port': 51890,
        'dst_ip': '17.248.185.12',
        'dst_port': 443,
        'service': 'HTTPS (iCloud)',
        'device_name': 'iPhone 16 Pro',
        'device_mac': 'a4:83:e7:11:22:01',
        'device_icon': 'phone',
        'is_router': false,
        'timeout': 7180,
        'bytes': 5010000 + _tick * 8400,
        'packets': 4100 + _tick * 8,
      },
      {
        'proto': 'udp',
        'state': 'ASSURED',
        'state_group': 'assured',
        'src_ip': '10.0.0.120',
        'src_port': 9308,
        'dst_ip': '52.192.44.81',
        'dst_port': 3478,
        'service': 'PSN Matchmaking',
        'device_name': 'PlayStation 5',
        'device_mac': '2c:cc:44:34:56:07',
        'device_icon': 'game',
        'is_router': false,
        'timeout': 142,
        'bytes': 52200000 + _tick * 31000,
        'packets': 48500 + _tick * 32,
      },
      {
        'proto': 'udp',
        'state': 'ASSURED',
        'state_group': 'assured',
        'src_ip': '10.0.0.1',
        'src_port': 42190,
        'dst_ip': '223.5.5.5',
        'dst_port': 53,
        'service': 'DNS',
        'device_name': hostname,
        'device_mac': null,
        'device_icon': 'router',
        'is_router': true,
        'timeout': 29,
        'bytes': 482000,
        'packets': 3810,
      },
      {
        'proto': 'tcp',
        'state': 'TIME_WAIT',
        'state_group': 'closing',
        'src_ip': '10.0.0.108',
        'src_port': 58441,
        'dst_ip': '172.64.155.209',
        'dst_port': 443,
        'service': 'HTTPS',
        'device_name': 'iPad Pro',
        'device_mac': 'f0:99:bf:12:34:05',
        'device_icon': 'tablet',
        'is_router': false,
        'timeout': 54,
        'bytes': 13950000,
        'packets': 10240,
      },
      {
        'proto': 'tcp',
        'state': 'ESTABLISHED',
        'state_group': 'established',
        'src_ip': '10.0.0.150',
        'src_port': 39812,
        'dst_ip': '110.43.39.18',
        'dst_port': 8053,
        'service': 'MiOT Cloud',
        'device_name': '米家多模网关',
        'device_mac': '64:90:c1:67:89:0a',
        'device_icon': 'iot',
        'is_router': false,
        'timeout': 7390,
        'bytes': 312000,
        'packets': 1420,
      },
      {
        'proto': 'tcp',
        'state': 'ESTABLISHED',
        'state_group': 'established',
        'src_ip': '10.0.0.102',
        'src_port': 54920,
        'dst_ip': '10.0.0.10',
        'dst_port': 445,
        'service': 'SMB3',
        'device_name': 'MacBook Pro M4',
        'device_mac': '3c:22:fb:44:55:02',
        'device_icon': 'laptop',
        'is_router': false,
        'timeout': 7430,
        'bytes': 286000000,
        'packets': 210400,
      },
    ];

    final filtered = allEntries.where((e) {
      if (filterIp.isNotEmpty) {
        if (filterIp == '__router__') {
          if (e['is_router'] != true) return false;
        } else if ((e['src_ip'] as String).toLowerCase() != filterIp) {
          return false;
        }
      }
      if (filterProto.isNotEmpty &&
          (e['proto'] as String).toLowerCase() != filterProto) {
        return false;
      }
      if (filterState.isNotEmpty &&
          (e['state_group'] as String).toLowerCase() != filterState &&
          (e['state'] as String).toLowerCase() != filterState) {
        return false;
      }
      if (filterQ.isNotEmpty) {
        final hay =
            '${e['src_ip']} ${e['dst_ip']} ${e['dst_port']} ${e['service']} ${e['device_name']}'
                .toLowerCase();
        if (!hay.contains(filterQ)) return false;
      }
      return true;
    }).toList();

    final devAggMap = <String, Map<String, dynamic>>{};
    var tcpCount = 0;
    var tcpEst = 0;
    var tcpClose = 0;
    var udpCount = 0;
    var udpAss = 0;
    for (final e in allEntries) {
      final proto = e['proto'] as String;
      if (proto == 'tcp') {
        tcpCount++;
        if (e['state_group'] == 'established') tcpEst++;
        if (e['state_group'] == 'closing') tcpClose++;
      } else if (proto == 'udp') {
        udpCount++;
        if (e['state_group'] == 'assured') udpAss++;
      }
      final ip = e['src_ip'] as String;
      final agg = devAggMap.putIfAbsent(
        ip,
        () => {
          'key': ip,
          'ip': ip,
          'mac': e['device_mac'],
          'name': e['device_name'],
          'icon': e['device_icon'],
          'is_router': e['is_router'],
          'count': 0,
          'tcp': 0,
          'udp': 0,
        },
      );
      agg['count'] = (agg['count'] as int) + 1;
      if (proto == 'tcp') agg['tcp'] = (agg['tcp'] as int) + 1;
      if (proto == 'udp') agg['udp'] = (agg['udp'] as int) + 1;
    }

    final viewMode = (asStr(params['view']) ?? 'both').toLowerCase();
    final groupBy = asStr(params['group_by']) ?? 'ip';
    final scope = asStr(params['scope']) ?? 'external';
    final weight = asStr(params['weight']) ?? 'rate';
    Map<String, dynamic>? graphPayload;
    if (viewMode != 'list') {
      final leftMap = <String, Map<String, dynamic>>{};
      final rightMap = <String, Map<String, dynamic>>{};
      final edges = <Map<String, dynamic>>[];
      var idx = 0;
      for (final e in filtered) {
        final dstIp = e['dst_ip'] as String;
        final isLanDst = dstIp.startsWith('10.0.0.');
        if (scope == 'external' && isLanDst) continue;
        final isRouter = e['is_router'] == true;
        final srcIp = e['src_ip'] as String;
        final lid = isRouter ? '__router__' : srcIp;
        final bytes = asInt(e['bytes']) ?? 0;
        final rxBps = (bytes ~/ 120) + (idx * 6400);
        final txBps = (bytes ~/ 480) + (idx * 1800);
        final bps = rxBps + txBps;
        final proto = e['proto'] as String;
        final ln = leftMap.putIfAbsent(
          lid,
          () => {
            'id': lid,
            'name': e['device_name'],
            'ip': srcIp,
            'mac': e['device_mac'],
            'icon': e['device_icon'],
            'is_router': isRouter,
            'count': 0,
            'tcp': 0,
            'udp': 0,
            'bytes': 0,
            'rx_bps': 0,
            'tx_bps': 0,
            'bps': 0,
            'targets': 0,
          },
        );
        ln['count'] = (ln['count'] as int) + 1;
        ln[proto] = ((ln[proto] as int?) ?? 0) + 1;
        ln['bytes'] = (ln['bytes'] as int) + bytes;
        ln['rx_bps'] = (ln['rx_bps'] as int) + rxBps;
        ln['tx_bps'] = (ln['tx_bps'] as int) + txBps;
        ln['bps'] = (ln['bps'] as int) + bps;
        ln['targets'] = (ln['targets'] as int) + 1;

        final dstPort = e['dst_port'];
        final rKey = switch (groupBy) {
          'ip_port' => '$dstIp:$dstPort',
          'subnet' => '${dstIp.split('.').take(3).join('.')}.0/24',
          _ => dstIp,
        };
        final svc = (e['service'] ?? '').toString();
        final rn = rightMap.putIfAbsent(
          rKey,
          () => {
            'id': rKey,
            'label': groupBy == 'subnet' ? rKey : (svc.isNotEmpty ? svc : rKey),
            'sublabel': isLanDst ? '内网主机' : rKey,
            'ip': dstIp,
            'scope': isLanDst ? 'lan' : 'wan',
            'filter_q': groupBy == 'subnet'
                ? '${dstIp.split('.').take(3).join('.')}.'
                : rKey,
            'count': 0,
            'tcp': 0,
            'udp': 0,
            'bytes': 0,
            'rx_bps': 0,
            'tx_bps': 0,
            'bps': 0,
            'devices': 1,
            'services': svc.isNotEmpty ? [svc] : const <String>[],
            'offload': false,
            'inbound': false,
          },
        );
        rn['count'] = (rn['count'] as int) + 1;
        rn[proto] = ((rn[proto] as int?) ?? 0) + 1;
        rn['bytes'] = (rn['bytes'] as int) + bytes;
        rn['rx_bps'] = (rn['rx_bps'] as int) + rxBps;
        rn['tx_bps'] = (rn['tx_bps'] as int) + txBps;
        rn['bps'] = (rn['bps'] as int) + bps;

        edges.add({
          'id': '$lid->$rKey#$idx',
          'source': lid,
          'target': rKey,
          'target_filter_q': rn['filter_q'],
          'status': e['state_group'] == 'closing'
              ? 'closing'
              : (rxBps >= txBps ? 'downloading' : 'uploading'),
          'count': 1,
          'tcp': proto == 'tcp' ? 1 : 0,
          'udp': proto == 'udp' ? 1 : 0,
          'other': 0,
          'bytes': bytes,
          'rx_bytes': (bytes * 0.78).round(),
          'tx_bytes': (bytes * 0.22).round(),
          'rx_bps': rxBps,
          'tx_bps': txBps,
          'bps': bps,
          'services': svc.isNotEmpty ? [svc] : const <String>[],
        });
        idx++;
      }
      graphPayload = {
        'nodes': {
          'left': leftMap.values.toList(),
          'right': rightMap.values.toList(),
        },
        'edges': edges,
        'meta': {
          'group_by': groupBy,
          'effective_scope': scope,
          'weight': weight,
          'has_bytes': true,
          'rate_ready': true,
          'has_rate': true,
          'has_offload': false,
          'total_devices': leftMap.length,
          'total_targets': rightMap.length,
          'total_edges': edges.length,
          'hidden_devices': 0,
          'hidden_targets': 0,
        },
      };
    }

    return {
      'time': nowSec,
      'summary': {
        'total': allEntries.length,
        'max': 65536,
        'tcp': tcpCount,
        'tcp_established': tcpEst,
        'tcp_closing': tcpClose,
        'udp': udpCount,
        'udp_assured': udpAss,
        'other': 0,
        'client_count': devAggMap.values
            .where((d) => d['is_router'] != true)
            .length,
        'remote_count': 0,
      },
      'devices': devAggMap.values.toList(),
      'devices_total': devAggMap.length,
      'matched': filtered.length,
      'limit': limit,
      'entries': viewMode == 'graph'
          ? const <Map<String, dynamic>>[]
          : filtered.take(limit).toList(),
      'graph': ?graphPayload,
    };
  }

  Map<String, dynamic> _buildDeviceStatuses() {
    final wanUp = _ifaceUp['wan'] ?? true;
    final bump = _tick;
    Map<String, dynamic> dev({
      required bool up,
      required String mac,
      required int mtu,
      String? speed,
      String type = 'Network device',
      List<String>? members,
      required int rxBytes,
      required int txBytes,
      required int rxPkts,
      required int txPkts,
      int rxErr = 0,
      int txErr = 0,
      int rxDrop = 0,
      int txDrop = 0,
    }) => {
      'up': up,
      'carrier': up,
      'mtu': mtu,
      'macaddr': mac,
      'speed': ?speed,
      'type': type,
      'bridge-members': ?members,
      'statistics': {
        'rx_bytes': rxBytes,
        'tx_bytes': txBytes,
        'rx_packets': rxPkts,
        'tx_packets': txPkts,
        'rx_errors': rxErr,
        'tx_errors': txErr,
        'rx_dropped': rxDrop,
        'tx_dropped': txDrop,
      },
    };
    final wanRx = _totalRxBytes + bump * 1200000;
    final wanTx = _totalTxBytes + bump * 340000;
    return {
      'pppoe-wan': dev(
        up: wanUp,
        mac: '00:00:00:00:00:00',
        mtu: 1492,
        type: 'tunnel',
        rxBytes: wanRx,
        txBytes: wanTx,
        rxPkts: wanRx ~/ 1120,
        txPkts: wanTx ~/ 840,
      ),
      'eth1': dev(
        up: wanUp,
        mac: '94:83:C4:10:22:01',
        mtu: 1500,
        speed: wanUp ? '2500F' : null,
        rxBytes: wanRx + 18 * 1024 * 1024,
        txBytes: wanTx + 6 * 1024 * 1024,
        rxPkts: (wanRx ~/ 1100) + 14200,
        txPkts: (wanTx ~/ 820) + 6400,
      ),
      'br-lan': dev(
        up: true,
        mac: '94:83:C4:10:22:02',
        mtu: 1500,
        type: 'bridge',
        members: const ['lan1', 'lan2', 'lan3', 'lan4', 'phy0-ap0', 'phy1-ap0'],
        rxBytes: (wanTx * 1.35).round() + 420 * 1024 * 1024,
        txBytes: (wanRx * 1.18).round() + 980 * 1024 * 1024,
        rxPkts: (wanTx ~/ 760) + 512000,
        txPkts: (wanRx ~/ 1080) + 924000,
      ),
      'lan1': dev(
        up: true,
        mac: '94:83:C4:10:22:03',
        mtu: 1500,
        speed: '2500F',
        rxBytes: 184 * 1024 * 1024 * 1024 + bump * 820000,
        txBytes: 92 * 1024 * 1024 * 1024 + bump * 410000,
        rxPkts: 142800000 + bump * 620,
        txPkts: 78400000 + bump * 340,
      ),
      'lan2': dev(
        up: true,
        mac: '94:83:C4:10:22:04',
        mtu: 1500,
        speed: '1000F',
        rxBytes: 42 * 1024 * 1024 * 1024 + bump * 260000,
        txBytes: 118 * 1024 * 1024 * 1024 + bump * 520000,
        rxPkts: 36200000 + bump * 210,
        txPkts: 96400000 + bump * 410,
      ),
      'lan3': dev(
        up: true,
        mac: '94:83:C4:10:22:05',
        mtu: 1500,
        speed: '1000F',
        rxBytes: 12 * 1024 * 1024 * 1024 + bump * 48000,
        txBytes: 64 * 1024 * 1024 * 1024 + bump * 190000,
        rxPkts: 11400000 + bump * 42,
        txPkts: 51200000 + bump * 155,
      ),
      'lan4': dev(
        up: false,
        mac: '94:83:C4:10:22:06',
        mtu: 1500,
        rxBytes: 0,
        txBytes: 0,
        rxPkts: 0,
        txPkts: 0,
      ),
    };
  }

  ({int code, Map<String, dynamic> data}) _handleHomeProxyRpc(
    String method,
    Map<String, dynamic> params,
  ) {
    switch (method) {
      case 'singbox_get_features':
        return (
          code: 0,
          data: {
            'version': '1.11.4',
            'with_quic': true,
            'with_gvisor': true,
            'hp_has_ip_full': true,
            'hp_has_tcp_brutal': false,
            'hp_has_tproxy': true,
            'hp_has_tun': true,
          },
        );
      case 'connection_check':
        final site = asStr(params['site']) ?? '';
        if (site == 'baidu') return (code: 0, data: {'result': true});
        if (site == 'google') {
          return (
            code: 0,
            data: {'result': asBool(_services['homeproxy']?['running'])},
          );
        }
        return (code: 0, data: {'result': false, 'error': 'illegal site'});
      case 'resources_get_version':
        final type = asStr(params['type']) ?? '';
        final ver = _homeProxyResourceVers[type];
        if (ver == null) {
          return (code: 0, data: {'version': '', 'error': 'Not found'});
        }
        return (code: 0, data: {'version': ver, 'error': null});
      case 'resources_update':
        final type = asStr(params['type']) ?? '';
        if (!_homeProxyResourceVers.containsKey(type)) {
          return (code: 0, data: {'status': 255, 'error': 'illegal type'});
        }
        final prev = _homeProxyResourceVers[type];
        const latest = '20261216';
        if (prev == latest) {
          return (code: 0, data: {'status': 3});
        }
        _homeProxyResourceVers[type] = latest;
        _appendSyslog('homeproxy: updated resource $type -> $latest');
        return (code: 0, data: {'status': 0});
      case 'log_clean':
        final type = asStr(params['type']) ?? '';
        if (type == 'homeproxy' ||
            type == 'sing-box-c' ||
            type == 'sing-box-s') {
          _files['/var/run/homeproxy/$type.log'] = '';
          return (code: 0, data: {'result': true});
        }
        return (code: 0, data: {'result': false, 'error': 'illegal type'});
      default:
        return (code: 0, data: const {});
    }
  }

  // ==================== UCI Engine ====================

  String? _resolveUciSection(String config, String section) {
    final cfg = _uci[config];
    if (cfg == null) return null;
    if (cfg.containsKey(section)) return section;
    // Handle positional `@type[0]` selectors used by OpenWrt LuCI
    final m = RegExp(r'^@([a-zA-Z0-9_-]+)\[(\d+)\]$').firstMatch(section);
    if (m != null) {
      final type = m.group(1)!;
      final targetIdx = int.tryParse(m.group(2)!) ?? 0;
      var idx = 0;
      for (final entry in cfg.entries) {
        if (entry.value['.type'] == type) {
          if (idx == targetIdx) return entry.key;
          idx++;
        }
      }
    }
    return null;
  }

  ({int code, Map<String, dynamic> data}) _handleUci(
    String method,
    Map<String, dynamic> params,
  ) {
    final config = asStr(params['config']) ?? '';
    if (config.isEmpty) return (code: 2, data: const {});

    switch (method) {
      case 'get':
        final cfg = _uci[config];
        if (cfg == null) return (code: 4, data: const {});
        final secParam = asStr(params['section']);
        final optParam = asStr(params['option']);
        if (secParam == null) {
          final copy = <String, dynamic>{};
          cfg.forEach((k, v) => copy[k] = Map<String, dynamic>.from(v));
          return (code: 0, data: {'values': copy});
        }
        final resolved = _resolveUciSection(config, secParam);
        if (resolved == null) return (code: 4, data: const {});
        final secMap = cfg[resolved]!;
        if (optParam != null) {
          if (!secMap.containsKey(optParam)) return (code: 4, data: const {});
          return (code: 0, data: {'value': secMap[optParam]});
        }
        return (code: 0, data: {'values': Map<String, dynamic>.from(secMap)});

      case 'set':
        final cfg = _uci.putIfAbsent(config, () => {});
        final secParam = asStr(params['section']) ?? '';
        final resolved = _resolveUciSection(config, secParam) ?? secParam;
        if (resolved.isEmpty) return (code: 2, data: const {});
        final sec = cfg.putIfAbsent(resolved, () => <String, dynamic>{});
        final values = asMap(params['values']);
        values.forEach((k, v) {
          sec[k] = v;
        });
        // Sync Mihomo live settings when openclash UCI changes
        if (config == 'openclash' && resolved == 'config') {
          final mode = asStr(sec['operation_mode']);
          if (mode != null && mode.isNotEmpty) _mihomoMode = mode;
          final ll = asStr(sec['log_level']);
          if (ll != null && ll.isNotEmpty) _mihomoLogLevel = ll;
          if (sec.containsKey('ipv6_enable')) {
            _mihomoIpv6 = asBool(sec['ipv6_enable']);
          }
          if (sec.containsKey('stack_type')) {
            _mihomoTunStack = asStr(sec['stack_type']) ?? _mihomoTunStack;
          }
        }
        return (code: 0, data: const {});

      case 'add':
        final cfg = _uci.putIfAbsent(config, () => {});
        final type = asStr(params['type']) ?? 'section';
        final secName = 'cfg_${type}_${++_anonSecCounter}';
        final values = asMap(params['values']);
        cfg[secName] = <String, dynamic>{'.type': type, ...values};
        return (code: 0, data: {'section': secName});

      case 'delete':
        final cfg = _uci[config];
        if (cfg == null) return (code: 0, data: const {});
        final secParam = asStr(params['section']) ?? '';
        final resolved = _resolveUciSection(config, secParam);
        if (resolved == null) return (code: 0, data: const {});
        if (params.containsKey('options')) {
          for (final o in asList(params['options'])) {
            cfg[resolved]?.remove(o.toString());
          }
        } else if (params.containsKey('option')) {
          final opt = asStr(params['option']);
          if (opt != null) cfg[resolved]?.remove(opt);
        } else {
          cfg.remove(resolved);
        }
        return (code: 0, data: const {});

      case 'commit':
        _appendSyslog('uci: committed config \'$config\'');
        if (config == 'autoreboot') {
          _syncAutorebootCrontab();
        }
        return (code: 0, data: const {});

      case 'apply':
        _appendSyslog('uci: applied staged changes');
        _syncAutorebootCrontab();
        return (code: 0, data: const {});

      default:
        return (code: 0, data: const {});
    }
  }

  // ==================== Network Interfaces ====================

  List<Map<String, dynamic>> _buildInterfaceDump() {
    final elapsed = DateTime.now().difference(_createdAt).inSeconds;
    final up = _uptimeBaseSec + elapsed;
    final netUci = _uci['network'] ?? const {};
    final list = <Map<String, dynamic>>[];

    netUci.forEach((name, sec) {
      if (sec['.type'] != 'interface' || name == 'loopback') return;
      final isUp = _ifaceUp[name] ?? asBool(sec['auto'], fallback: true);
      final proto = asStr(sec['proto']) ?? 'static';
      final dev = asStr(sec['device']) ?? name;
      final dnsList = sec['dns'] is List
          ? (sec['dns'] as List).map((e) => e.toString()).toList()
          : (name == 'wan'
                ? const ['223.5.5.5', '119.29.29.29']
                : const <String>[]);

      List<Map<String, dynamic>> ipv4 = const [];
      List<Map<String, dynamic>> ipv6 = const [];
      List<Map<String, dynamic>> ipv6Prefix = const [];
      List<Map<String, dynamic>> routes = const [];

      if (isUp) {
        if (name == 'wan') {
          ipv4 = [
            {'address': asStr(sec['ipaddr']) ?? '113.88.142.65', 'mask': 32},
          ];
          routes = [
            {
              'target': '0.0.0.0',
              'mask': 0,
              'nexthop': asStr(sec['gateway']) ?? '113.88.128.1',
            },
          ];
        } else if (name == 'wan6') {
          ipv6 = [
            {'address': '240e:3b4:1a20::1', 'mask': 64},
          ];
          ipv6Prefix = [
            {'address': '240e:3b4:1a20::', 'mask': 56},
          ];
        } else {
          final ip =
              asStr(sec['ipaddr']) ??
              (name == 'lan' ? '10.0.0.1' : '192.168.60.1');
          ipv4 = [
            {'address': ip, 'mask': 24},
          ];
          if (name == 'lan') {
            ipv6 = [
              {'address': 'fd12:3456:789a::1', 'mask': 60},
            ];
          }
        }
      }

      list.add({
        'interface': name,
        'proto': proto,
        'up': isUp,
        'pending': false,
        'device': dev,
        'l3_device': name == 'wan' && proto == 'pppoe' ? 'pppoe-wan' : dev,
        'uptime': isUp ? up : 0,
        'metric': asInt(sec['metric']) ?? (name == 'wan' ? 10 : 0),
        'ipv4-address': ipv4,
        'ipv6-address': ipv6,
        'ipv6-prefix': ipv6Prefix,
        'route': routes,
        'dns-server': dnsList,
      });
    });

    return list;
  }

  // ==================== iwinfo Capabilities ====================

  ({int code, Map<String, dynamic> data}) _handleIwinfo(
    String method,
    Map<String, dynamic> params,
  ) {
    final dev = (asStr(params['device']) ?? 'radio0').toLowerCase();
    final is2g = dev.contains('radio1') || dev.contains('phy1');

    switch (method) {
      case 'devices':
        return (
          code: 0,
          data: {
            'devices': ['phy0-ap0', 'phy1-ap0'],
          },
        );
      case 'assoclist':
        final band = is2g ? '2.4 GHz' : '5 GHz';
        final list = [
          for (final c in _clients)
            if (asBool(c['online']) && asMap(c['wireless'])['band'] == band)
              {'mac': c['mac'], 'signal': c['signal'] ?? -55},
        ];
        return (code: 0, data: {'results': list});
      case 'info':
        return (
          code: 0,
          data: {
            'htmodes': is2g
                ? ['HT20', 'HT40', 'HE20', 'HE40']
                : [
                    'VHT20',
                    'VHT40',
                    'VHT80',
                    'VHT160',
                    'HE20',
                    'HE40',
                    'HE80',
                    'HE160',
                  ],
            'hwmodes': is2g ? ['g', 'n', 'ax'] : ['a', 'n', 'ac', 'ax'],
            'txpower': is2g ? 20 : 23,
            'country': 'CN',
          },
        );
      case 'freqlist':
        return (
          code: 0,
          data: {
            'results': is2g
                ? [
                    for (var ch = 1; ch <= 13; ch++)
                      {
                        'channel': ch,
                        'mhz': 2407 + ch * 5,
                        'band': '2.4 GHz',
                        'dfs': false,
                        'restricted': false,
                      },
                  ]
                : [
                    for (final ch in const [
                      36,
                      40,
                      44,
                      48,
                      52,
                      56,
                      60,
                      64,
                      149,
                      153,
                      157,
                      161,
                      165,
                    ])
                      {
                        'channel': ch,
                        'mhz': 5000 + ch * 5,
                        'band': '5 GHz',
                        'dfs': ch >= 52 && ch <= 64,
                        'restricted': false,
                      },
                  ],
          },
        );
      case 'txpowerlist':
        return (
          code: 0,
          data: {
            'results': [
              for (final dbm
                  in is2g ? const [10, 14, 17, 20] : const [14, 17, 20, 23, 27])
                {
                  'dbm': dbm,
                  'mw': math.pow(10, dbm / 10.0).round(),
                  'active': dbm == (is2g ? 20 : 23),
                },
            ],
          },
        );
      case 'countrylist':
        return (
          code: 0,
          data: {
            'results': [
              {'iso3166': 'CN', 'country': 'China (CN)'},
              {'iso3166': 'US', 'country': 'United States (US)'},
              {'iso3166': 'JP', 'country': 'Japan (JP)'},
              {'iso3166': 'SG', 'country': 'Singapore (SG)'},
              {'iso3166': 'AU', 'country': 'Australia (AU)'},
              {'iso3166': 'DE', 'country': 'Germany (DE)'},
            ],
          },
        );
      default:
        return (code: 0, data: const {});
    }
  }

  // ==================== rc (Services) ====================

  ({int code, Map<String, dynamic> data}) _handleRc(
    String method,
    Map<String, dynamic> params,
  ) {
    if (method == 'list') {
      final name = asStr(params['name']);
      if (name != null) {
        final entry = _services[name];
        return (
          code: 0,
          data: entry == null
              ? const {}
              : {name: Map<String, dynamic>.from(entry)},
        );
      }
      final out = <String, dynamic>{};
      _services.forEach((k, v) => out[k] = Map<String, dynamic>.from(v));
      return (code: 0, data: out);
    }
    if (method == 'init') {
      final name = asStr(params['name']) ?? '';
      final action = asStr(params['action']) ?? '';
      final entry = _services.putIfAbsent(
        name,
        () => {'enabled': false, 'running': false, 'start': 99},
      );
      switch (action) {
        case 'start':
        case 'restart':
        case 'reload':
          entry['running'] = true;
          if (name == 'openclash') {
            _uci['openclash']?['config']?['enable'] = '1';
          } else if (name == 'passwall') {
            _uci['passwall']?['global']?['enabled'] = '1';
          } else if (name == 'autoreboot') {
            _syncAutorebootCrontab();
          }
          break;
        case 'stop':
          entry['running'] = false;
          if (name == 'openclash') {
            _uci['openclash']?['config']?['enable'] = '0';
          } else if (name == 'passwall') {
            _uci['passwall']?['global']?['enabled'] = '0';
          } else if (name == 'autoreboot') {
            _syncAutorebootCrontab(clearOnly: true);
          }
          break;
        case 'enable':
          entry['enabled'] = true;
          break;
        case 'disable':
          entry['enabled'] = false;
          break;
      }
      if (name == 'uuplugin' && action != 'enable' && action != 'disable') {
        _uci['uuplugin']?['cfg01bea0']?['enabled'] = asBool(entry['running'])
            ? '1'
            : '0';
      }
      _appendSyslog(
        'rc: /etc/init.d/$name $action -> running=${entry['running']}',
      );
      return (code: 0, data: const {});
    }
    return (code: 0, data: const {});
  }

  void _syncAutorebootCrontab({bool clearOnly = false}) {
    final existing = (_files['/etc/crontabs/root'] ?? '')
        .split('\n')
        .where(
          (line) => line.trim().isNotEmpty && !line.contains('#autoreboot_'),
        )
        .toList();
    if (!clearOnly) {
      final auto = _uci['autoreboot'] ?? const {};
      auto.forEach((sec, raw) {
        final enabled = asStr(raw['enabled']) ?? asStr(raw['enable']) ?? '0';
        if (enabled != '1') return;
        final minute = asStr(raw['minute']) ?? '0';
        final hour = asStr(raw['hour']) ?? '4';
        final day = asStr(raw['day']) ?? '*';
        final month = asStr(raw['month']) ?? '*';
        final rawWeek = asStr(raw['week']) ?? '*';
        final week = raw['.type'] == 'login' && rawWeek == '7' ? '*' : rawWeek;
        existing.add(
          '$minute $hour $day $month $week sleep 5 && touch /etc/banner && reboot #autoreboot_$sec',
        );
      });
    }
    _files['/etc/crontabs/root'] = existing.isEmpty
        ? ''
        : '${existing.join('\n')}\n';
  }

  // ==================== LuCI RPCs ====================

  ({int code, Map<String, dynamic> data}) _handleLuci(
    String method,
    Map<String, dynamic> params,
  ) {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    switch (method) {
      case 'getFeatures':
        return (code: 0, data: {'apk': true, 'firewall4': true, 'ipv6': true});
      case 'getMountPoints':
        return (
          code: 0,
          data: {
            'result': [
              {
                'mount': '/overlay',
                'device': '/dev/ubi0_1',
                'size': 256 * 1024 * 1024,
                'free': 172 * 1024 * 1024,
              },
              {
                'mount': '/',
                'device': 'overlayfs:/overlay',
                'size': 256 * 1024 * 1024,
                'free': 172 * 1024 * 1024,
              },
              {
                'mount': '/tmp',
                'device': 'tmpfs',
                'size': 512 * 1024 * 1024,
                'free': 498 * 1024 * 1024,
              },
              {
                'mount': '/mnt/sda1',
                'device': '/dev/sda1',
                'size': 1000 * 1024 * 1024 * 1024,
                'free': 612 * 1024 * 1024 * 1024,
              },
            ],
          },
        );
      case 'getTimezones':
        return (
          code: 0,
          data: {
            'result': {
              'Asia/Shanghai': {'tzstring': 'CST-8'},
              'Asia/Hong_Kong': {'tzstring': 'HKT-8'},
              'Asia/Tokyo': {'tzstring': 'JST-9'},
              'Asia/Singapore': {'tzstring': '<+08>-8'},
              'UTC': {'tzstring': 'UTC'},
              'America/Los_Angeles': {'tzstring': 'PST8PDT,M3.2.0,M11.1.0'},
              'Europe/London': {'tzstring': 'GMT0BST,M3.5.0/1,M10.5.0'},
            },
          },
        );
      case 'getUnixtime':
        return (code: 0, data: {'result': nowSec});
      case 'setLocaltime':
        _appendSyslog('system: router clock synced with phone');
        return (code: 0, data: {'result': 0});
      case 'setPassword':
        final user = asStr(params['username']) ?? 'root';
        _appendSyslog('passwd: simulated password updated for $user');
        return (code: 0, data: {'result': 0});
      case 'getLEDs':
        return (
          code: 0,
          data: {
            'sys:blue': {
              'brightness': 1,
              'max_brightness': 1,
              'active_trigger': 'default-on',
            },
            'wan:green': {
              'brightness': 1,
              'max_brightness': 1,
              'active_trigger': 'netdev',
            },
            'wlan5g:white': {
              'brightness': 1,
              'max_brightness': 1,
              'active_trigger': 'phy0tpt',
            },
          },
        );
      case 'getRealtimeStats':
        final mode = asStr(params['mode']) ?? 'load';
        final rows = <List<num>>[];
        if (mode == 'load') {
          for (var i = 29; i >= 0; i--) {
            final t = nowSec - i * 3;
            final l1 = (24 + math.sin((_tick - i) * 0.35) * 14).round().clamp(
              5,
              180,
            );
            final l5 = (28 + math.cos((_tick - i) * 0.2) * 8).round().clamp(
              5,
              150,
            );
            final l15 = 25;
            rows.add([t, l1, l5, l15]);
          }
        } else if (mode == 'conntrack') {
          for (var i = 29; i >= 0; i--) {
            final t = nowSec - i * 3;
            final udp = (115 + math.sin((_tick - i) * 0.3) * 24).round();
            final tcp = (240 + math.cos((_tick - i) * 0.25) * 35).round();
            rows.add([t, udp, tcp, 12]);
          }
        } else if (mode == 'interface') {
          var rxAcc = 12000000000.0;
          var txAcc = 3200000000.0;
          var rxPkt = 9000000.0;
          var txPkt = 3100000.0;
          for (var i = 30; i >= 0; i--) {
            final t = nowSec - i * 3;
            final rxStep =
                (16500000 + math.sin((_tick - i) * 0.4) * 7500000) * 3;
            final txStep =
                (4200000 + math.cos((_tick - i) * 0.35) * 1800000) * 3;
            rxAcc += rxStep;
            txAcc += txStep;
            rxPkt += rxStep / 1200;
            txPkt += txStep / 1100;
            rows.add([
              t,
              rxAcc.round(),
              rxPkt.round(),
              txAcc.round(),
              txPkt.round(),
            ]);
          }
        } else if (mode == 'wireless') {
          final dev = asStr(params['device']) ?? 'phy0-ap0';
          final is5g = dev.contains('phy0');
          for (var i = 29; i >= 0; i--) {
            final t = nowSec - i * 3;
            final rate = is5g
                ? (1720 + math.sin((_tick - i) * 0.25) * 320).round()
                : (144 + math.sin((_tick - i) * 0.25) * 24).round();
            final rssi =
                (is5g ? -49 : -61) + (math.sin((_tick - i) * 0.4) * 3).round();
            final noise = is5g ? -94 : -92;
            rows.add([t, rate, rssi, noise]);
          }
        }
        return (code: 0, data: {'result': rows});
      default:
        return (code: 0, data: const {});
    }
  }

  // ==================== Virtual File System & Command Exec ====================

  ({int code, Map<String, dynamic> data}) _handleFile(
    String method,
    Map<String, dynamic> params,
  ) {
    switch (method) {
      case 'read':
        final path = asStr(params['path']) ?? '';
        final b64 = asBool(params['base64']);
        if (_binaryFiles.containsKey(path)) {
          final bytes = _binaryFiles[path]!;
          return (
            code: 0,
            data: {
              'data': b64
                  ? base64Encode(bytes)
                  : utf8.decode(bytes, allowMalformed: true),
            },
          );
        }
        final text = _files[path];
        if (text == null) return (code: 4, data: const {});
        return (
          code: 0,
          data: {'data': b64 ? base64Encode(utf8.encode(text)) : text},
        );

      case 'write':
        final path = asStr(params['path']) ?? '';
        final raw = params['data']?.toString() ?? '';
        final b64 = asBool(params['base64']);
        if (b64) {
          _binaryFiles[path] = Uint8List.fromList(base64Decode(raw));
        } else {
          _files[path] = raw;
        }
        _appendSyslog('file: wrote $path');
        return (code: 0, data: const {});

      case 'remove':
        final path = asStr(params['path']) ?? '';
        _files.remove(path);
        _binaryFiles.remove(path);
        return (code: 0, data: const {});

      case 'stat':
        final path = asStr(params['path']) ?? '';
        if (path == '/usr/bin/apk' || path == '/lib/apk/db/installed') {
          return (
            code: 0,
            data: {'path': path, 'type': 'file', 'size': 409600},
          );
        }
        if (_binaryFiles.containsKey(path)) {
          return (
            code: 0,
            data: {
              'path': path,
              'type': 'file',
              'size': _binaryFiles[path]!.length,
            },
          );
        }
        if (_files.containsKey(path)) {
          return (
            code: 0,
            data: {
              'path': path,
              'type': 'file',
              'size': utf8.encode(_files[path]!).length,
            },
          );
        }
        return (code: 4, data: const {});

      case 'list':
        final dir = (asStr(params['path']) ?? '').replaceAll(
          RegExp(r'/+$'),
          '',
        );
        final prefix = '$dir/';
        final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final entries = <Map<String, dynamic>>[];
        _files.forEach((path, content) {
          if (path.startsWith(prefix)) {
            final rest = path.substring(prefix.length);
            if (!rest.contains('/')) {
              entries.add({
                'name': rest,
                'type': 'file',
                'size': utf8.encode(content).length,
                'mtime': nowSec - 1200,
              });
            }
          }
        });
        return (code: 0, data: {'entries': entries});

      case 'exec':
        final cmd = asStr(params['command']) ?? '';
        final args = asList(params['params']).map((e) => e.toString()).toList();
        return (code: 0, data: _execSimulatedCommand(cmd, args));

      default:
        return (code: 0, data: const {});
    }
  }

  Map<String, dynamic> _execSimulatedCommand(String cmd, List<String> args) {
    if (cmd == '/etc/init.d/autoreboot') {
      final action = args.isNotEmpty ? args.first : 'restart';
      _syncAutorebootCrontab(clearOnly: action == 'stop');
      return {'code': 0, 'stdout': '', 'stderr': ''};
    }
    if (cmd == '/etc/init.d/cron') {
      final action = args.isNotEmpty ? args.first : 'restart';
      final entry = _services.putIfAbsent(
        'cron',
        () => {'enabled': true, 'running': true, 'start': 50},
      );
      entry['running'] = action != 'stop';
      return {'code': 0, 'stdout': '', 'stderr': ''};
    }
    if (cmd == '/usr/libexec/package-manager-call') {
      final sub = args.isNotEmpty ? args.first : '';
      final target = args.length > 1 ? args[1] : '';
      if (sub == 'list-installed') {
        return {
          'code': 0,
          'stdout': _encodeApkJson(_installedPkgs),
          'stderr': '',
        };
      }
      if (sub == 'list-available') {
        return {
          'code': 0,
          'stdout': _encodeApkJson(_availablePkgs),
          'stderr': '',
        };
      }
      if (sub == 'update') {
        _appendSyslog('apk: package index refreshed (demo)');
        return {
          'code': 0,
          'stdout': jsonEncode({
            'code': 0,
            'stdout':
                'fetch https://downloads.immortalwrt.org/releases/24.10.2/packages.adb\nOK: ${_availablePkgs.length + _installedPkgs.length} distinct packages available',
            'stderr': '',
          }),
          'stderr': '',
        };
      }
      if (sub == 'install' && target.isNotEmpty) {
        final pkgName = target.contains('/')
            ? target.split('/').last.replaceAll(RegExp(r'\.(apk|ipk)$'), '')
            : target;
        final info =
            _availablePkgs[pkgName] ??
            {
              'version': '1.0.0-r1',
              'size': 98304,
              'description': 'Locally uploaded demo package ($pkgName)',
            };
        _installedPkgs[pkgName] = Map<String, dynamic>.from(info);
        _appendSyslog('apk: installed $pkgName (${info['version']})');
        return {
          'code': 0,
          'stdout': jsonEncode({
            'code': 0,
            'stdout':
                '(1/1) Installing $pkgName (${info['version']})\nOK: package installed successfully (demo)',
            'stderr': '',
          }),
          'stderr': '',
        };
      }
      if (sub == 'upgrade' && target.isNotEmpty) {
        final avail = _availablePkgs[target];
        if (avail != null) {
          _installedPkgs[target] = Map<String, dynamic>.from(avail);
          _appendSyslog('apk: upgraded $target -> ${avail['version']}');
        }
        return {
          'code': 0,
          'stdout': jsonEncode({
            'code': 0,
            'stdout':
                '(1/1) Upgrading $target -> ${avail?['version'] ?? 'latest'}\nOK: upgraded successfully (demo)',
            'stderr': '',
          }),
          'stderr': '',
        };
      }
      if (sub == 'remove' && target.isNotEmpty) {
        _installedPkgs.remove(target);
        _appendSyslog('apk: removed $target');
        return {
          'code': 0,
          'stdout': jsonEncode({
            'code': 0,
            'stdout': '(1/1) Purging $target\nOK: removed successfully (demo)',
            'stderr': '',
          }),
          'stderr': '',
        };
      }
    }

    if (cmd == '/etc/homeproxy/scripts/update_subscriptions.uc' ||
        (cmd.endsWith('ucode') &&
            args.any((a) => a.contains('update_subscriptions.uc')))) {
      final now = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceFirst('T', ' ');
      const msg = 'HomeProxy 订阅更新完成（共 6 个可用节点）';
      _files['/var/run/homeproxy/homeproxy.log'] =
          '${_files['/var/run/homeproxy/homeproxy.log'] ?? ''}$now [SUBSCRIBE] $msg\n';
      _appendSyslog('homeproxy: $msg');
      return {'code': 0, 'stdout': '$msg\n', 'stderr': ''};
    }

    if (cmd == '/usr/bin/lua' &&
        args.isNotEmpty &&
        args.first.contains('passwall') &&
        args.first.contains('subscribe.lua')) {
      final now = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceFirst('T', ' ');
      const msg = 'PassWall 订阅更新完成（共 6 个可用节点）';
      _files['/tmp/log/passwall.log'] =
          '${_files['/tmp/log/passwall.log'] ?? ''}$now [INFO] $msg\n';
      _appendSyslog('passwall: $msg');
      return {'code': 0, 'stdout': '$msg\n', 'stderr': ''};
    }

    if (cmd.startsWith('/usr/share/openclash/')) {
      final script = cmd.split('/').last;
      final now = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceFirst('T', ' ');
      var msg = '脚本 $script 模拟执行成功';
      if (script == 'openclash_update.sh') {
        _files['/etc/openclash/openclash_version'] = 'v0.46.090-beta\n';
        _files['/usr/share/openclash/res/openclash_version'] =
            'v0.46.090-beta\n';
        msg = 'OpenClash 插件已模拟更新至 v0.46.090-beta';
      } else if (script == 'openclash_core.sh') {
        _mihomoCoreVersion = 'v1.19.14';
        msg = 'Mihomo Meta 内核已模拟更新至 $_mihomoCoreVersion';
      }
      _files['/tmp/openclash.log'] =
          '${_files['/tmp/openclash.log'] ?? ''}$now [INFO] $msg\n';
      _appendSyslog('openclash: $msg');
      return {'code': 0, 'stdout': '$msg\n', 'stderr': ''};
    }

    if (cmd == '/bin/rm' && args.isNotEmpty) {
      final target = args.last;
      _files.remove(target);
      _binaryFiles.remove(target);
      return {'code': 0, 'stdout': '', 'stderr': ''};
    }

    if (cmd == '/bin/cat' && args.isNotEmpty) {
      return {'code': 0, 'stdout': _files[args.first] ?? '', 'stderr': ''};
    }

    if (cmd == '/sbin/sysupgrade') {
      if (args.contains('--list-backup')) {
        return {
          'code': 0,
          'stdout': '/etc/config/network\n/etc/config/wireless\n/etc/config/firewall\n/etc/config/dhcp\n/etc/config/openclash\n/etc/config/maofan\n/etc/config/system\n/etc/crontabs/root\n/etc/dropbear/authorized_keys\n',
          'stderr': '',
        };
      }
      if (args.contains('-b') && args.length >= 2) {
        _binaryFiles[args.last] = downloadBackupBytes();
        return {'code': 0, 'stdout': 'Backup created (demo)\n', 'stderr': ''};
      }
      if (args.contains('--restore-backup')) {
        _appendSyslog('sysupgrade: simulated configuration restore completed');
        return {'code': 0, 'stdout': 'Backup restored (demo)\n', 'stderr': ''};
      }
      return {
        'code': 0,
        'stdout': 'Sysupgrade completed (demo)\n',
        'stderr': '',
      };
    }

    if (cmd == '/bin/tar' && args.contains('-tzf')) {
      return {
        'code': 0,
        'stdout': 'etc/config/network\netc/config/wireless\netc/config/firewall\netc/config/openclash\netc/config/maofan\n',
        'stderr': '',
      };
    }

    if (cmd == '/usr/bin/sha256sum') {
      return {
        'code': 0,
        'stdout':
            'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  ${args.isNotEmpty ? args.first : 'image.bin'}\n',
        'stderr': '',
      };
    }

    if (cmd == '/sbin/firstboot' || cmd == '/sbin/jffs2reset') {
      _initState();
      _appendSyslog('firstboot: simulated factory reset completed');
      return {'code': 0, 'stdout': 'Reset to demo defaults\n', 'stderr': ''};
    }

    if (cmd == '/bin/sh' && args.length >= 2) {
      final scriptLine = args[1];
      if (scriptLine.contains('clash_meta -v')) {
        return {
          'code': 0,
          'stdout': 'Mihomo Meta $_mihomoCoreVersion linux arm64\n',
          'stderr': '',
        };
      }
      if (scriptLine.contains('luci-app-openclash')) {
        return {
          'code': 0,
          'stdout':
              'luci-app-openclash-${(_files['/etc/openclash/openclash_version'] ?? 'v0.46.086-beta').trim()}\n',
          'stderr': '',
        };
      }
    }

    return {'code': 0, 'stdout': '', 'stderr': ''};
  }

  String _encodeApkJson(Map<String, Map<String, dynamic>> pkgs) {
    final list = [
      for (final entry in pkgs.entries)
        {
          'name': entry.key,
          'version': entry.value['version'],
          'installed-size': entry.value['size'],
          'description': entry.value['description'],
        },
    ];
    return jsonEncode(list);
  }

  // ==================== Direct CGI & Release Helpers ====================

  Future<String?> execDirectCgi(String command, List<String> params) async {
    final res = _execSimulatedCommand(command, params);
    return res['stdout']?.toString() ?? '';
  }

  Future<Map<String, dynamic>> uploadCgiFile({
    required String remotePath,
    required Stream<List<int>> Function() openStream,
  }) async {
    final bytes = <int>[];
    await for (final chunk in openStream()) {
      bytes.addAll(chunk);
    }
    final data = Uint8List.fromList(bytes);
    if (remotePath.endsWith('.yaml') || remotePath.endsWith('.yml')) {
      _files[remotePath] = utf8.decode(data, allowMalformed: true);
    } else {
      _binaryFiles[remotePath] = data;
    }
    _appendSyslog(
      'cgi-upload: stored $remotePath (${data.length} bytes, demo)',
    );
    return {'size': data.length, 'checksum': 'demo-ok'};
  }

  Uint8List downloadBackupBytes() {
    // Valid gzip-compressed demo config payload so callers verifying 0x1f 0x8b pass.
    final content = utf8.encode(
      '# MyWRT Demo Router Backup\nhostname=$hostname\nmaofan=$_maofanVersion\n',
    );
    return Uint8List.fromList(gzip.encode(content));
  }

  Future<({String? pluginLatest, String? coreLatest, String? pluginNotes})>
  fetchOpenClashLatestReleases() async {
    return (
      pluginLatest: 'v0.46.090-beta',
      coreLatest: 'v1.19.14',
      pluginNotes: 'OpenClash Demo Release v0.46.090-beta',
    );
  }

  MaofanReleaseInfo getDemoMaofanRelease() {
    return const MaofanReleaseInfo(
      version: '1.3.0',
      date: '2026-12-12',
      notes: [
        '新增实时连接流向关系图，支持按 IP/端口/网段与速率权重切换',
        '新增配置一键导出与从 JSON 备份恢复（含自定义设备信息）',
        '支持 3 秒级单设备实时速率采样与 Wi-Fi 频段筛选',
        '增强 AMD k10temp 温度与联发科 HNAT / TurboACC 加速识别',
      ],
      releaseUrl: 'https://github.com/huladabang/luci-theme-maofan/releases',
      installCmd: MaofanReleaseInfo.defaultInstallCmd,
    );
  }

  ProxyOutboundIpInfo getDemoProxyOutboundIp() {
    final selected =
        asStr(_mihomoProxies['🚀 节点选择']?['now']) ?? '🇭🇰 香港 IPLC 01';
    if (selected.contains('东京') || selected.contains('大阪')) {
      return const ProxyOutboundIpInfo(
        ip: '103.152.220.48',
        country: '日本',
        countryCode: 'JP',
        city: '东京',
        org: 'Demo BGP Tokyo Network',
      );
    }
    if (selected.contains('新加坡')) {
      return const ProxyOutboundIpInfo(
        ip: '45.141.152.89',
        country: '新加坡',
        countryCode: 'SG',
        city: '新加坡',
        org: 'Demo GIA Singapore',
      );
    }
    if (selected.contains('台北')) {
      return const ProxyOutboundIpInfo(
        ip: '61.219.164.72',
        country: '中国台湾',
        countryCode: 'TW',
        city: '台北',
        org: 'HiNet Demo Telecom',
      );
    }
    if (selected.contains('洛杉矶') || selected.contains('硅谷')) {
      return const ProxyOutboundIpInfo(
        ip: '198.51.100.42',
        country: '美国',
        countryCode: 'US',
        city: '洛杉矶',
        org: 'Demo CN2 GIA US',
      );
    }
    if (selected.contains('伦敦')) {
      return const ProxyOutboundIpInfo(
        ip: '185.199.108.153',
        country: '英国',
        countryCode: 'GB',
        city: '伦敦',
        org: 'Demo UK Transit',
      );
    }
    return const ProxyOutboundIpInfo(
      ip: '203.0.113.88',
      country: '中国香港',
      countryCode: 'HK',
      city: '香港',
      org: 'Demo Hong Kong IPLC',
    );
  }

  // ==================== Interactive Demo SSH Shell ====================

  String runShellCommand(String rawLine) {
    final line = rawLine.trim();
    if (line.isEmpty) return '';
    final parts = line.split(RegExp(r'\s+'));
    final cmd = parts.first;
    final args = parts.length > 1 ? parts.sublist(1) : const <String>[];

    switch (cmd) {
      case 'help':
        return '可用演示命令：\r\n'
            '  uname -a          查看内核与架构\r\n'
            '  uptime            查看运行时间与负载\r\n'
            '  free              查看内存占用\r\n'
            '  df -h             查看磁盘挂载空间\r\n'
            '  ip a / ifconfig   查看网络接口状态\r\n'
            '  uci show [cfg]    查看当前模拟 UCI 配置\r\n'
            '  ps                查看运行中的进程\r\n'
            '  logread           查看最近系统日志\r\n'
            '  ls                查看目录内容\r\n'
            '  cat /etc/openwrt_release\r\n'
            '  ping <host>       模拟网络延迟测试\r\n'
            '  clear / exit      清屏 / 退出终端';
      case 'uname':
        return 'Linux $hostname 6.6.73 #0 SMP PREEMPT aarch64 GNU/Linux';
      case 'uptime':
        final up =
            _uptimeBaseSec + DateTime.now().difference(_createdAt).inSeconds;
        final days = up ~/ 86400;
        final hrs = (up % 86400) ~/ 3600;
        final mins = (up % 3600) ~/ 60;
        return ' ${DateTime.now().toIso8601String().substring(11, 19)} up $days days, $hrs:${mins.toString().padLeft(2, '0')},  load average: 0.28, 0.31, 0.26';
      case 'free':
        return '              total        used        free      shared  buff/cache   available\r\n'
            'Mem:        1048576      421888      356352       18432      270336      626688\r\n'
            'Swap:        262144       12288      249856';
      case 'df':
        return 'Filesystem           Size      Used Available Use% Mounted on\r\n'
            '/dev/ubi0_1        256.0M     84.0M    172.0M  33% /overlay\r\n'
            'tmpfs              512.0M     14.0M    498.0M   3% /tmp\r\n'
            '/dev/sda1         1000.0G    388.0G    612.0G  39% /mnt/sda1';
      case 'ip':
      case 'ifconfig':
        final wanUp = _ifaceUp['wan'] ?? true;
        final lanIp = asStr(_uci['network']?['lan']?['ipaddr']) ?? '10.0.0.1';
        return '1: lo: <LOOPBACK,UP> mtu 65536\r\n'
            '    inet 127.0.0.1/8 scope host lo\r\n'
            '2: br-lan: <BROADCAST,MULTICAST,UP> mtu 1500\r\n'
            '    inet $lanIp/24 brd 10.0.0.255 scope global br-lan\r\n'
            '3: pppoe-wan: <POINTOPOINT,${wanUp ? 'UP' : 'DOWN'}> mtu 1492\r\n'
            '    inet ${wanUp ? '113.88.142.65/32' : '(down)'} scope global pppoe-wan';
      case 'uci':
        if (args.isNotEmpty && args.first == 'show') {
          final targetCfg = args.length > 1 ? args[1] : 'system';
          final cfg = _uci[targetCfg];
          if (cfg == null) return 'uci: Entry not found ($targetCfg)';
          final buf = StringBuffer();
          cfg.forEach((sec, map) {
            buf.writeln('$targetCfg.$sec=${map['.type'] ?? 'section'}');
            map.forEach((k, v) {
              if (k != '.type') buf.writeln("$targetCfg.$sec.$k='$v'");
            });
          });
          return buf.toString().trimRight().replaceAll('\n', '\r\n');
        }
        return 'Usage: uci show [system|network|wireless|firewall|openclash|maofan]';
      case 'ps':
        return '  PID USER       VSZ STAT COMMAND\r\n'
            '    1 root      1420 S    /sbin/procd\r\n'
            ' 1204 root      2890 S    /sbin/rpcd -s /var/run/ubus/ubus.sock\r\n'
            ' 2140 dnsmasq   4120 S    /usr/sbin/dnsmasq -C /var/etc/dnsmasq.conf\r\n'
            ' 3012 root      5840 S    /usr/libexec/maofan/collector\r\n'
            '${openClashRunning ? ' 3488 root     54200 S    /etc/openclash/core/clash_meta -d /etc/openclash\r\n' : ''}'
            ' 4201 root      1860 S    /usr/sbin/dropbear -F -P /var/run/dropbear.1.pid';
      case 'logread':
        final slice = _syslog.length > 12
            ? _syslog.sublist(_syslog.length - 12)
            : _syslog;
        return slice
            .map((e) => '[${e['facility']}.${e['priority']}] ${e['text']}')
            .join('\r\n');
      case 'ls':
        return 'bin   dev   etc   lib   mnt   overlay  proc  rom   root  sbin  sys   tmp   usr   var   www';
      case 'cat':
        final path = args.isNotEmpty ? args.first : '';
        if (path == '/etc/openwrt_release') {
          return "DISTRIB_ID='ImmortalWrt'\r\nDISTRIB_RELEASE='24.10.2'\r\nDISTRIB_TARGET='mediatek/filogic'\r\nDISTRIB_DESCRIPTION='ImmortalWrt 24.10.2 (MyWRT Demo)'";
        }
        if (_files.containsKey(path)) {
          return _files[path]!.replaceAll('\n', '\r\n').trimRight();
        }
        return 'cat: can\'t open \'$path\': No such file or directory';
      case 'ping':
        final target = args.isNotEmpty ? args.first : '223.5.5.5';
        return 'PING $target ($target): 56 data bytes\r\n'
            '64 bytes from $target: seq=0 ttl=56 time=4.12 ms\r\n'
            '64 bytes from $target: seq=1 ttl=56 time=3.89 ms\r\n'
            '64 bytes from $target: seq=2 ttl=56 time=4.05 ms\r\n'
            '--- $target ping statistics ---\r\n'
            '3 packets transmitted, 3 packets received, 0% packet loss';
      case 'whoami':
        return 'root';
      case 'pwd':
        return '/root';
      case 'date':
        return DateTime.now().toString();
      default:
        return 'ash: $cmd: not found (输入 help 查看演示终端支持的命令)';
    }
  }

  /// Creates a zero-network [MihomoClient] bound to this demo router's state.
  MihomoClient createMihomoClient() => DemoMihomoClient(this);

  // Keep simulated choices, modes and connection closures independent of OpenClash.
  final Map<String, DemoRouterBackend> _pluginDemos = {};
  MihomoClient createPluginClient(String id) => DemoMihomoClient(
    _pluginDemos.putIfAbsent(
      id,
      () => DemoRouterBackend(profileName: id == 'momo' ? 'MoMo' : 'Nikki'),
    ),
  );
}

/// Zero-network [MihomoClient] subclass backed by [DemoRouterBackend] with
/// live periodic simulated WebSocket streams (`/traffic`, `/memory`,
/// `/connections`, `/logs`) and full mutable proxy/config/rule operations.
class DemoMihomoClient extends MihomoClient {
  DemoMihomoClient(this.backend)
    : super(baseUrl: 'http://demo.mywrt.local:9090', secret: 'demo-secret');

  final DemoRouterBackend backend;
  bool _demoClosed = false;

  @override
  bool get isClosed => _demoClosed;

  @override
  Future<MihomoVersion> getVersion() async {
    return MihomoVersion(
      version: '${backend._mihomoCoreVersion} (Demo)',
      meta: true,
      premium: false,
    );
  }

  @override
  Future<MihomoMemorySample?> getMemoryOnce() async {
    if (_demoClosed) return null;
    final inuse = (49 + backend._rng.nextInt(7)) * 1024 * 1024;
    return MihomoMemorySample(inuse: inuse, oslimit: 256 * 1024 * 1024);
  }

  @override
  Future<MihomoConfigs> getConfigs() async {
    return MihomoConfigs(
      mode: backend._mihomoMode,
      modeList: const ['rule', 'global', 'direct'],
      port: 7890,
      socksPort: 7891,
      redirPort: 7892,
      tproxyPort: 7895,
      mixedPort: 7893,
      allowLan: backend._mihomoAllowLan,
      bindAddress: '*',
      logLevel: backend._mihomoLogLevel,
      ipv6: backend._mihomoIpv6,
      tunEnable: backend._mihomoTunEnable,
      tunStack: backend._mihomoTunStack,
      sniffing: backend._mihomoSniffing,
    );
  }

  @override
  Future<void> patchConfigs(Map<String, dynamic> patch) async {
    if (patch.containsKey('mode')) {
      backend._mihomoMode = patch['mode'].toString().toLowerCase();
      backend._uci['openclash']?['config']?['operation_mode'] =
          backend._mihomoMode;
    }
    if (patch.containsKey('allow-lan')) {
      backend._mihomoAllowLan = asBool(patch['allow-lan'], fallback: true);
    }
    if (patch.containsKey('log-level')) {
      backend._mihomoLogLevel = patch['log-level'].toString();
      backend._uci['openclash']?['config']?['log_level'] =
          backend._mihomoLogLevel;
    }
    if (patch.containsKey('ipv6')) {
      backend._mihomoIpv6 = asBool(patch['ipv6']);
      backend._uci['openclash']?['config']?['ipv6_enable'] = backend._mihomoIpv6
          ? '1'
          : '0';
    }
    if (patch.containsKey('sniffing')) {
      backend._mihomoSniffing = asBool(patch['sniffing']);
    }
    if (patch['tun'] is Map) {
      final tun = asMap(patch['tun']);
      if (tun.containsKey('enable')) {
        backend._mihomoTunEnable = asBool(tun['enable']);
      }
      if (tun.containsKey('stack')) {
        backend._mihomoTunStack = tun['stack'].toString();
      }
    }
    backend._appendSyslog('mihomo: patched config $patch');
  }

  @override
  Future<void> reloadConfig({String? path, bool force = true}) async {
    backend._appendSyslog('mihomo: reloaded configuration');
  }

  @override
  Future<void> restartCore() async {
    backend._appendSyslog('mihomo: restarted core (demo)');
  }

  @override
  Future<void> upgradeGeo() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    backend._appendSyslog('mihomo: GeoIP/GeoSite databases updated (demo)');
  }

  @override
  Future<void> flushFakeIpCache() async {
    backend._appendSyslog('mihomo: flushed Fake-IP cache');
  }

  @override
  Future<void> flushDnsCache() async {
    backend._appendSyslog('mihomo: flushed DNS cache');
  }

  @override
  Future<MihomoDnsResult> queryDns(String name, {String type = 'A'}) async {
    final clean = name.trim().isEmpty ? 'www.google.com' : name.trim();
    final t = type.trim().toUpperCase();
    final isV6 = t == 'AAAA';
    return MihomoDnsResult(
      status: 0,
      question: clean,
      answers: [
        MihomoDnsAnswer(
          name: clean,
          type: isV6 ? 28 : 1,
          ttl: 300,
          data: isV6
              ? '2404:6800:4008:c07::6a'
              : '198.18.0.${12 + backend._rng.nextInt(180)}',
        ),
        if (!isV6)
          MihomoDnsAnswer(
            name: clean,
            type: 1,
            ttl: 240,
            data: '142.250.198.${14 + backend._rng.nextInt(90)}',
          ),
      ],
    );
  }

  @override
  Future<Map<String, MihomoProxyNode>> getProxies() async {
    final out = <String, MihomoProxyNode>{};
    backend._mihomoProxies.forEach((key, value) {
      out[key] = MihomoProxyNode.fromJson(
        key,
        value,
        providerName: asStr(value['providerName']),
      );
    });
    return out;
  }

  @override
  Future<void> selectProxy(String groupName, String proxyName) async {
    final group = backend._mihomoProxies[groupName];
    if (group != null) {
      group['now'] = proxyName;
      final t = (asStr(group['type']) ?? '').toLowerCase();
      if (t == 'urltest' || t == 'fallback' || t == 'smart') {
        group['fixed'] = proxyName;
      }
      backend._appendSyslog('mihomo: group [$groupName] -> [$proxyName]');
    }
  }

  @override
  Future<void> unfixProxyGroup(String groupName) async {
    final group = backend._mihomoProxies[groupName];
    if (group != null) {
      group['fixed'] = '';
      final all = asList(group['all']);
      if (all.isNotEmpty) {
        group['now'] = all.first.toString();
      }
    }
  }

  @override
  Future<int> testProxyDelay(
    String proxyName, {
    required String testUrl,
    int timeoutMs = 5000,
    String? expectedStatus,
  }) async {
    await Future<void>.delayed(
      Duration(milliseconds: 90 + backend._rng.nextInt(150)),
    );
    final base = backend._mihomoDelays[proxyName] ?? 85;
    final jitter = backend._rng.nextInt(19) - 9;
    final nextDelay = (base + jitter).clamp(18, 420);
    backend._mihomoDelays[proxyName] = nextDelay;
    final p = backend._mihomoProxies[proxyName];
    if (p != null) {
      p['history'] = [
        {'time': DateTime.now().toIso8601String(), 'delay': nextDelay},
      ];
    }
    return nextDelay;
  }

  @override
  Future<int> testProviderProxyDelay(
    String providerName,
    String proxyName, {
    required String testUrl,
    int timeoutMs = 5000,
    String? expectedStatus,
  }) {
    return testProxyDelay(
      proxyName,
      testUrl: testUrl,
      timeoutMs: timeoutMs,
      expectedStatus: expectedStatus,
    );
  }

  @override
  Future<Map<String, int>> testGroupDelay(
    String groupName, {
    required String testUrl,
    int timeoutMs = 5000,
    String? expectedStatus,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    final group = backend._mihomoProxies[groupName];
    final names = asList(group?['all']).map((e) => e.toString()).toList();
    final out = <String, int>{};
    for (final name in names) {
      if (backend._mihomoDelays.containsKey(name)) {
        final base = backend._mihomoDelays[name]!;
        final next = (base + backend._rng.nextInt(17) - 8).clamp(18, 420);
        backend._mihomoDelays[name] = next;
        out[name] = next;
        final p = backend._mihomoProxies[name];
        if (p != null) {
          p['history'] = [
            {'time': DateTime.now().toIso8601String(), 'delay': next},
          ];
        }
      }
    }
    return out;
  }

  @override
  Future<List<MihomoProxyProvider>> getProxyProviders() async {
    final out = <MihomoProxyProvider>[];
    for (final raw in backend._mihomoProxyProviders) {
      final pNames = asList(raw['proxyNames'])
          .map((e) => e.toString())
          .toList();
      final providerJson = <String, dynamic>{
        'name': raw['name'],
        'vehicleType': raw['vehicleType'],
        'updatedAt': raw['updatedAt'],
        'subscriptionInfo': raw['subscriptionInfo'],
        'proxies': [for (final n in pNames) ?backend._mihomoProxies[n]],
      };
      out.add(
        MihomoProxyProvider.fromJson(raw['name'].toString(), providerJson),
      );
    }
    return out;
  }

  @override
  Future<void> updateProxyProvider(String providerName) async {
    await Future<void>.delayed(const Duration(milliseconds: 280));
    for (final p in backend._mihomoProxyProviders) {
      if (p['name'] == providerName) {
        p['updatedAt'] = DateTime.now().toIso8601String();
      }
    }
    backend._appendSyslog('mihomo: updated proxy provider $providerName');
  }

  @override
  Future<void> healthcheckProxyProvider(
    String providerName, {
    String? testUrl,
    int timeoutMs = 5000,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    for (final p in backend._mihomoProxyProviders) {
      if (p['name'] == providerName) {
        for (final name in asList(p['proxyNames'])) {
          final key = name.toString();
          final base = backend._mihomoDelays[key] ?? 70;
          final next = (base + backend._rng.nextInt(15) - 7).clamp(18, 400);
          backend._mihomoDelays[key] = next;
          backend._mihomoProxies[key]?['history'] = [
            {'time': DateTime.now().toIso8601String(), 'delay': next},
          ];
        }
      }
    }
  }

  @override
  Future<List<MihomoRule>> getRules() async {
    return [
      for (var i = 0; i < backend._mihomoRules.length; i++)
        MihomoRule.fromJson(i + 1, backend._mihomoRules[i]),
    ];
  }

  @override
  Future<List<MihomoRuleProvider>> getRuleProviders() async {
    return [
      for (final r in backend._mihomoRuleProviders)
        MihomoRuleProvider.fromJson(r['name'].toString(), r),
    ];
  }

  @override
  Future<void> updateRuleProvider(String providerName) async {
    await Future<void>.delayed(const Duration(milliseconds: 260));
    for (final r in backend._mihomoRuleProviders) {
      if (r['name'] == providerName) {
        r['updatedAt'] = DateTime.now().toIso8601String();
      }
    }
    backend._appendSyslog('mihomo: updated rule provider $providerName');
  }

  @override
  Future<MihomoConnectionsSnapshot> getConnections() async {
    return _snapshotConnections();
  }

  MihomoConnectionsSnapshot _snapshotConnections() {
    final activeNode =
        asStr(backend._mihomoProxies['🚀 节点选择']?['now']) ?? '🇭🇰 香港 IPLC 01';
    for (final c in backend._mihomoConnections) {
      final chains = asList(c['chains']).map((e) => e.toString()).toList();
      if (chains.length >= 2 && chains[1] == '🚀 节点选择') {
        c['chains'] = [activeNode, '🚀 节点选择'];
      }
      final incDown = 18000 + backend._rng.nextInt(420000);
      final incUp = 3000 + backend._rng.nextInt(65000);
      c['download'] = (c['download'] as int) + incDown;
      c['upload'] = (c['upload'] as int) + incUp;
      backend._mihomoDownTotal += incDown;
      backend._mihomoUpTotal += incUp;
    }
    return MihomoConnectionsSnapshot.fromJson({
      'downloadTotal': backend._mihomoDownTotal,
      'uploadTotal': backend._mihomoUpTotal,
      'memory': (50 + backend._rng.nextInt(5)) * 1024 * 1024,
      'connections': backend._mihomoConnections,
    });
  }

  @override
  Future<void> closeAllConnections() async {
    backend._mihomoConnections.clear();
  }

  @override
  Future<void> closeConnection(String id) async {
    backend._mihomoConnections.removeWhere((c) => c['id'] == id);
  }

  @override
  Future<WebSocket> connectTrafficSocket() async {
    return _DemoWebSocket(
      period: const Duration(seconds: 1),
      emitPayload: (tick) {
        final down =
            (2800000 +
                    math.sin(tick * 0.6) * 1400000 +
                    backend._rng.nextInt(900000))
                .round()
                .clamp(120000, 18000000);
        final up =
            (540000 +
                    math.cos(tick * 0.5) * 260000 +
                    backend._rng.nextInt(180000))
                .round()
                .clamp(45000, 5000000);
        backend._mihomoDownTotal += down;
        backend._mihomoUpTotal += up;
        return jsonEncode({
          'up': up,
          'down': down,
          'upTotal': backend._mihomoUpTotal,
          'downTotal': backend._mihomoDownTotal,
        });
      },
    );
  }

  @override
  Future<WebSocket> connectMemorySocket() async {
    return _DemoWebSocket(
      period: const Duration(seconds: 2),
      emitPayload: (tick) => jsonEncode({
        'inuse': (49 + (tick % 5)) * 1024 * 1024 + backend._rng.nextInt(900000),
        'oslimit': 256 * 1024 * 1024,
      }),
    );
  }

  @override
  Future<WebSocket> connectConnectionsSocket() async {
    return _DemoWebSocket(
      period: const Duration(seconds: 1),
      emitPayload: (_) {
        final snap = _snapshotConnections();
        return jsonEncode({
          'downloadTotal': snap.downloadTotal,
          'uploadTotal': snap.uploadTotal,
          'memory': snap.memory,
          'connections': backend._mihomoConnections,
        });
      },
    );
  }

  @override
  Future<WebSocket> connectLogsSocket({String level = 'info'}) async {
    const sampleLogs = <(String, String)>[
      (
        'info',
        '[TCP] 10.0.0.102:53812 --> api.github.com:443 match DomainSuffix(github.com) using 🚀 节点选择[🇭🇰 香港 IPLC 01]',
      ),
      (
        'info',
        '[UDP] 10.0.0.115:61204 --> googlevideo.com:443 match RuleSet(StreamingMedia) using 📺 流媒体[🇹🇼 台北 HiNet 01]',
      ),
      ('debug', '[DNS] resolve api.openai.com -> Fake-IP 198.18.0.42 (TTL 1s)'),
      (
        'info',
        '[TCP] 10.0.0.20:49152 --> api.openai.com:443 match RuleSet(OpenAI) using 🤖 AI 服务[🇺🇸 洛杉矶 CN2 01]',
      ),
      (
        'info',
        '[TCP] 10.0.0.101:51890 --> p42-caldav.icloud.com:443 match DomainSuffix(icloud.com) using 🎯 全球直连[DIRECT]',
      ),
      (
        'warning',
        '[UDP] 10.0.0.120:9308 QUIC fallback retry via 🇭🇰 香港 IPLC 01 (34ms)',
      ),
    ];
    return _DemoWebSocket(
      period: const Duration(milliseconds: 1400),
      emitPayload: (tick) {
        final item = sampleLogs[tick % sampleLogs.length];
        return jsonEncode({'type': item.$1, 'payload': item.$2});
      },
    );
  }

  @override
  void close() {
    _demoClosed = true;
    super.close();
  }
}

/// Lightweight in-memory [WebSocket] implementation driving live 1Hz telemetry
/// streams in OpenClash Demo Mode without opening any OS network socket.
class _DemoWebSocket extends StreamView<dynamic> implements WebSocket {
  _DemoWebSocket._(this._controller, this._timer) : super(_controller.stream);

  factory _DemoWebSocket({
    required Duration period,
    required String Function(int tick) emitPayload,
  }) {
    final controller = StreamController<dynamic>();
    var tick = 0;
    // Emit an initial frame right away on microtask so charts & lists fill instantly.
    Future<void>.microtask(() {
      if (!controller.isClosed) {
        controller.add(emitPayload(tick++));
      }
    });
    final timer = Timer.periodic(period, (_) {
      if (!controller.isClosed) {
        controller.add(emitPayload(tick++));
      }
    });
    return _DemoWebSocket._(controller, timer);
  }

  final StreamController<dynamic> _controller;
  final Timer _timer;
  int _state = WebSocket.open;
  int? _closeCode;
  String? _closeReason;

  @override
  Duration? pingInterval;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

  @override
  String get extensions => '';

  @override
  String? get protocol => null;

  @override
  int get readyState => _state;

  @override
  void add(dynamic data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {}

  @override
  void addUtf8Text(List<int> bytes) {}

  @override
  Future<dynamic> close([int? code, String? reason]) async {
    _state = WebSocket.closed;
    _closeCode = code ?? WebSocketStatus.normalClosure;
    _closeReason = reason;
    _timer.cancel();
    if (!_controller.isClosed) {
      await _controller.close();
    }
    return null;
  }

  @override
  Future<dynamic> get done => _controller.done;
}
