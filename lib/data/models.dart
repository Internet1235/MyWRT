import '../ui/language.dart';
// Pure-Dart data models and defensive JSON parsers for OpenWrt / MaoFan v1.1.0 ubus RPCs.

Map<String, dynamic> asMap(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

List<dynamic> asList(Object? raw) => raw is List ? raw : const [];

String? asStr(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

/// Preserves exact characters (including leading/trailing spaces) for
/// passwords, SSIDs, secrets, and remote identifiers.
String? asRawStr(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString();
  return s.isEmpty ? null : s;
}

int? asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is double) return raw.isFinite ? raw.round() : null;
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double? asDouble(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toDouble() : null;
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}

bool asBool(Object? raw, {bool fallback = false}) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final s = raw.trim().toLowerCase();
    if (s == '1' || s == 'true' || s == 'yes' || s == 'on') return true;
    if (s == '0' || s == 'false' || s == 'no' || s == 'off') return false;
  }
  return fallback;
}

class BoardInfo {
  final String model;
  final String release;
  final String hostname;
  final String target;
  final String kernel;

  const BoardInfo({
    required this.model,
    required this.release,
    this.hostname = '',
    this.target = '',
    this.kernel = '',
  });

  factory BoardInfo.fromJson(Map<String, dynamic> json) => BoardInfo(
    model: asStr(json['model']) ?? 'OpenWrt Router',
    release: asStr(json['release']) ?? 'OpenWrt',
    hostname: asStr(json['hostname']) ?? '',
    target: asStr(json['target']) ?? '',
    kernel: asStr(json['kernel']) ?? '',
  );
}

class RatePair {
  final double rx;
  final double tx;

  const RatePair({required this.rx, required this.tx});

  static const zero = RatePair(rx: 0, tx: 0);

  factory RatePair.fromJson(Map<String, dynamic> json) => RatePair(
    rx: asDouble(json['rx']) ?? 0,
    tx: asDouble(json['tx']) ?? 0,
  );
}

class ByteTotals {
  final int rx;
  final int tx;

  const ByteTotals({required this.rx, required this.tx});

  int get total => rx + tx;

  static const zero = ByteTotals(rx: 0, tx: 0);

  factory ByteTotals.fromJson(Map<String, dynamic> json) => ByteTotals(
    rx: asInt(json['rx']) ?? 0,
    tx: asInt(json['tx']) ?? 0,
  );

  factory ByteTotals.fromPair(Object? raw) {
    final list = asList(raw);
    if (list.length >= 2) {
      return ByteTotals(rx: asInt(list[0]) ?? 0, tx: asInt(list[1]) ?? 0);
    }
    return ByteTotals.fromJson(asMap(raw));
  }
}

class NatInfo {
  final String type;
  final String? mappedIp;
  final int? mappedPort;
  final String? wanIp;
  final String? server;
  final int? updated;
  final String? detail;

  const NatInfo({
    required this.type,
    this.mappedIp,
    this.mappedPort,
    this.wanIp,
    this.server,
    this.updated,
    this.detail,
  });

  factory NatInfo.fromJson(Map<String, dynamic> json) => NatInfo(
    type: asStr(json['type']) ?? 'unknown',
    mappedIp: asStr(json['mapped_ip']) ?? asStr(json['public_ip']),
    mappedPort: asInt(json['mapped_port']),
    wanIp: asStr(json['wan_ip']),
    server: asStr(json['server']),
    updated: asInt(json['updated']) ?? asInt(json['time']),
    detail: asStr(json['detail']) ?? asStr(json['message']),
  );
}

class WanItem {
  final String name;
  final String label;
  final bool cellular;
  final String role;
  final bool bypass;
  final bool up;
  final String? device;
  final String? physDevice;
  final String? proto;
  final int? metric;
  final int? uptime;
  final String? ip;
  final String? gateway;
  final double? gatewayLatencyMs;
  final List<String> dns;
  final String? ipv6;
  final String? ipv6Addr;
  final String? ipv6Prefix;
  final ByteTotals? counters;
  final RatePair? rate;
  final NatInfo? nat;

  const WanItem({
    required this.name,
    required this.label,
    this.cellular = false,
    required this.role,
    required this.bypass,
    required this.up,
    this.device,
    this.physDevice,
    this.proto,
    this.metric,
    this.uptime,
    this.ip,
    this.gateway,
    this.gatewayLatencyMs,
    this.dns = const [],
    this.ipv6,
    this.ipv6Addr,
    this.ipv6Prefix,
    this.counters,
    this.rate,
    this.nat,
  });

  String get displayLabel => cellular && (label.isEmpty || label == name.toUpperCase()) ? 'CPE' : label;

  factory WanItem.fromJson(Map<String, dynamic> json) {
    final name = asStr(json['name']) ?? 'wan';
    final natMap = asMap(json['nat']);
    final rateMap = asMap(json['rate']);
    final cntMap = asMap(json['counters']);
    return WanItem(
      name: name,
      label: asStr(json['label']) ?? (asBool(json['cellular']) ? 'CPE' : name.toUpperCase()),
      cellular: asBool(json['cellular']),
      role: asStr(json['role']) ?? 'wan',
      bypass: asBool(json['bypass']),
      up: asBool(json['up']),
      device: asStr(json['device']),
      physDevice: asStr(json['phys_device']),
      proto: asStr(json['proto']),
      metric: asInt(json['metric']),
      uptime: asInt(json['uptime']),
      ip: asStr(json['ip']),
      gateway: asStr(json['gateway']),
      gatewayLatencyMs: asDouble(json['gateway_latency_ms']),
      dns: asList(json['dns']).map((e) => e.toString()).where((e) => e.isNotEmpty).toList(),
      ipv6: asStr(json['ipv6']),
      ipv6Addr: asStr(json['ipv6_addr']),
      ipv6Prefix: asStr(json['ipv6_prefix']),
      counters: cntMap.isEmpty ? null : ByteTotals.fromJson(cntMap),
      rate: rateMap.isEmpty ? null : RatePair.fromJson(rateMap),
      nat: natMap.isEmpty ? null : NatInfo.fromJson(natMap),
    );
  }
}

class WanSummary {
  final String name;
  final String? label;
  final bool cellular;
  /// Actual backend counter-device selection; null if not resolved.
  final String? rateDevice;
  final bool hasRateDevice;
  final String role;
  final bool bypass;
  final bool up;
  final String? device;
  final String? proto;
  final String? ip;
  final String? gateway;
  final double? gatewayLatencyMs;
  final List<String> dns;
  final String? ipv6;
  final String? ipv6Addr;
  final String? ipv6Prefix;
  final int onlineCount;
  final int totalCount;
  final bool multi;

  const WanSummary({
    required this.name,
    this.label,
    this.cellular = false,
    this.rateDevice,
    this.hasRateDevice = false,
    required this.role,
    required this.bypass,
    required this.up,
    this.device,
    this.proto,
    this.ip,
    this.gateway,
    this.gatewayLatencyMs,
    this.dns = const [],
    this.ipv6,
    this.ipv6Addr,
    this.ipv6Prefix,
    this.onlineCount = 0,
    this.totalCount = 0,
    this.multi = false,
  });

  String get displayLabel => label ?? (cellular ? 'CPE' : name.toUpperCase());

  factory WanSummary.fromJson(Map<String, dynamic> json) => WanSummary(
    name: asStr(json['name']) ?? 'wan',
    label: asStr(json['label']),
    cellular: asBool(json['cellular']),
    rateDevice: asStr(json['rate_device']),
    hasRateDevice: json.containsKey('rate_device'),
    role: asStr(json['role']) ?? 'wan',
    bypass: asBool(json['bypass']),
    up: asBool(json['up']),
    device: asStr(json['device']),
    proto: asStr(json['proto']),
    ip: asStr(json['ip']),
    gateway: asStr(json['gateway']),
    gatewayLatencyMs: asDouble(json['gateway_latency_ms']),
    dns: asList(json['dns']).map((e) => e.toString()).where((e) => e.isNotEmpty).toList(),
    ipv6: asStr(json['ipv6']),
    ipv6Addr: asStr(json['ipv6_addr']),
    ipv6Prefix: asStr(json['ipv6_prefix']),
    onlineCount: asInt(json['online_count']) ?? 0,
    totalCount: asInt(json['total_count']) ?? 0,
    multi: asBool(json['multi']),
  );
}

class CpuTicks {
  final int total;
  final int idle;

  const CpuTicks({required this.total, required this.idle});

  factory CpuTicks.fromJson(Map<String, dynamic> json) => CpuTicks(
    total: asInt(json['total']) ?? 0,
    idle: asInt(json['idle']) ?? 0,
  );
}

class MemoryInfo {
  final int total;
  final int free;
  final int shared;
  final int buffered;
  final int available;
  final int cached;

  const MemoryInfo({
    required this.total,
    required this.free,
    required this.shared,
    required this.buffered,
    required this.available,
    required this.cached,
  });

  int get usable => available > 0 ? available : (free + buffered + cached);
  int get used => total > usable ? total - usable : 0;
  double get percent => total > 0 ? (used * 100.0 / total).clamp(0, 100) : 0;

  factory MemoryInfo.fromJson(Map<String, dynamic> json) => MemoryInfo(
    total: asInt(json['total']) ?? 0,
    free: asInt(json['free']) ?? 0,
    shared: asInt(json['shared']) ?? 0,
    buffered: asInt(json['buffered']) ?? 0,
    available: asInt(json['available']) ?? 0,
    cached: asInt(json['cached']) ?? 0,
  );
}

class StorageInfo {
  final int totalBytes;
  final int availBytes;

  const StorageInfo({required this.totalBytes, required this.availBytes});

  int get usedBytes => totalBytes > availBytes ? totalBytes - availBytes : 0;
  double get percent =>
      totalBytes > 0 ? (usedBytes * 100.0 / totalBytes).clamp(0, 100) : 0;

  factory StorageInfo.fromJson(Map<String, dynamic> json) {
    final frsize = asInt(json['frsize']) ?? 1024;
    final btotal = asInt(json['btotal']) ?? 0;
    final bavail = asInt(json['bavail']) ?? 0;
    return StorageInfo(
      totalBytes: btotal * frsize,
      availBytes: bavail * frsize,
    );
  }
}

class WifiTempItem {
  final String band;
  final double temp;

  const WifiTempItem({required this.band, required this.temp});

  factory WifiTempItem.fromJson(Map<String, dynamic> json) => WifiTempItem(
    band: asStr(json['band']) ?? 'Wi-Fi',
    temp: asDouble(json['temp']) ?? 0,
  );
}

class TemperaturesInfo {
  final double? cpu;
  final double? wifi;
  final List<WifiTempItem> wifiDetails;

  const TemperaturesInfo({this.cpu, this.wifi, this.wifiDetails = const []});

  factory TemperaturesInfo.fromJson(Map<String, dynamic> json, double? fallbackCpu) =>
      TemperaturesInfo(
        cpu: asDouble(json['cpu']) ?? fallbackCpu,
        wifi: asDouble(json['wifi']),
        wifiDetails: asList(json['wifi_details'])
            .map((e) => WifiTempItem.fromJson(asMap(e)))
            .where((e) => e.temp > 0)
            .toList(),
      );
}

class FeatureItem {
  final bool enabled;
  final String label;
  final String? mode;
  final String? provider;
  final bool hwFlows;
  final bool available;

  /// The provider identifies which implementation of full-cone NAT is active.
  String get fullconeLabel => switch (provider?.toLowerCase()) {
    'einat' => 'Einat',
    'flowcone' => 'FlowCone',
    _ => label,
  };

  String get statusLabel => !available
      ? tr('不可用')
      : enabled
      ? tr('已开启')
      : tr('未开启');

  const FeatureItem({
    required this.enabled,
    required this.label,
    this.mode,
    this.provider,
    this.hwFlows = false,
    this.available = true,
  });

  /// True when hardware flow offload or SFE fast-path is active (which may
  /// bypass kernel conntrack/nlbwmon byte counters; MaoFan v1.2.0+).
  bool get hasBypassAccel => mode == 'hw' || mode == 'sfe' || hwFlows;

  factory FeatureItem.fromJson(
    Map<String, dynamic> json,
    String fallbackLabel,
  ) => FeatureItem(
    enabled: asBool(json['enabled']),
    label: asStr(json['label']) ?? fallbackLabel,
    mode: asStr(json['mode']) ?? asStr(json['algo']),
    provider: asStr(json['provider']),
    hwFlows: asBool(json['hw_flows']),
    available: asBool(json['available'], fallback: true),
  );
}

class RouterFeatures {
  final FeatureItem offload;
  final FeatureItem congestion;
  final FeatureItem fullcone;

  const RouterFeatures({
    required this.offload,
    required this.congestion,
    required this.fullcone,
  });

  factory RouterFeatures.fromJson(Map<String, dynamic> json) => RouterFeatures(
    offload: FeatureItem.fromJson(asMap(json['offload']), '未开启加速'),
    congestion: FeatureItem.fromJson(asMap(json['congestion']), 'CUBIC'),
    fullcone: FeatureItem.fromJson(asMap(json['fullcone']), 'FullCone NAT'),
  );
}

class ConnectionsCount {
  final int count;
  final int max;

  const ConnectionsCount({required this.count, required this.max});

  double get ratio => max > 0 ? (count / max).clamp(0.0, 1.0) : 0.0;

  factory ConnectionsCount.fromJson(Map<String, dynamic> json) => ConnectionsCount(
    count: asInt(json['count']) ?? 0,
    max: asInt(json['max']) ?? 0,
  );
}

class RadioSummary {
  final String device;
  final String ssid;
  final String band;
  final int? channel;
  final int? frequency;
  final String? htmode;
  final String? encryption;
  final int clients;
  final bool isBackhaul;

  const RadioSummary({
    required this.device,
    required this.ssid,
    required this.band,
    this.channel,
    this.frequency,
    this.htmode,
    this.encryption,
    this.clients = 0,
    this.isBackhaul = false,
  });

  factory RadioSummary.fromJson(Map<String, dynamic> json) => RadioSummary(
    device: asStr(json['device']) ?? '',
    ssid: asStr(json['ssid']) ?? '',
    band: asStr(json['band']) ?? '',
    channel: asInt(json['channel']),
    frequency: asInt(json['frequency']),
    htmode: asStr(json['htmode']),
    encryption: asStr(json['encryption']),
    clients: asInt(json['clients']) ?? 0,
    isBackhaul: asBool(json['is_backhaul']),
  );
}

class ClientWireless {
  final String? device;
  final String? ssid;
  final String band;
  final int? signal;
  final int? noise;
  final int? connectedTime;
  final String? wifiGen;
  final int? mhz;
  final int? nss;
  final double? rxRate;
  final double? txRate;

  const ClientWireless({
    this.device,
    this.ssid,
    required this.band,
    this.signal,
    this.noise,
    this.connectedTime,
    this.wifiGen,
    this.mhz,
    this.nss,
    this.rxRate,
    this.txRate,
  });

  factory ClientWireless.fromJson(Map<String, dynamic> json) => ClientWireless(
    device: asStr(json['device']),
    ssid: asStr(json['ssid']),
    band: asStr(json['band']) ?? 'Wi-Fi',
    signal: asInt(json['signal']),
    noise: asInt(json['noise']),
    connectedTime: asInt(json['connected_time']),
    wifiGen: asStr(json['wifi_gen']),
    mhz: asInt(json['mhz']),
    nss: asInt(json['nss']),
    rxRate: asDouble(json['rx_rate']),
    txRate: asDouble(json['tx_rate']),
  );
}

class ClientInfo {
  final String mac;
  final String name;
  final String hostname;
  final String? customName;
  final String? customAccess;
  final String? icon;
  final String? ip;
  final String? ipv6;
  final String? device;
  final String state;
  final bool online;
  final int? lastSeen;
  final String access;
  final int? signal;
  final ClientWireless? wireless;
  final int? dhcpExpires;
  final bool dhcpStatic;
  final int conns;

  const ClientInfo({
    required this.mac,
    required this.name,
    required this.hostname,
    this.customName,
    this.customAccess,
    this.icon,
    this.ip,
    this.ipv6,
    this.device,
    required this.state,
    required this.online,
    this.lastSeen,
    required this.access,
    this.signal,
    this.wireless,
    this.dhcpExpires,
    this.dhcpStatic = false,
    this.conns = 0,
  });

  bool get isWifi => wireless != null || access.contains('Wi-Fi');

  /// Candidate only: RouterStore must validate the current local AP.
  /// Bridged stations can also have wireless statistics.
  bool get canKick => online && (wireless?.device?.trim().isNotEmpty ?? false);

  factory ClientInfo.fromJson(Map<String, dynamic> json) {
    final mac = (asStr(json['mac']) ?? '').toLowerCase();
    final wMap = asMap(json['wireless']);
    return ClientInfo(
      mac: mac,
      name: asStr(json['name']) ?? mac,
      hostname: asStr(json['hostname']) ?? '',
      customName: asStr(json['custom_name']),
      customAccess: asStr(json['custom_access']),
      icon: asStr(json['icon']),
      ip: asStr(json['ip']),
      ipv6: asStr(json['ipv6']),
      device: asStr(json['device']),
      state: asStr(json['state']) ?? 'UNKNOWN',
      online: asBool(json['online']),
      lastSeen: asInt(json['last_seen']),
      access: asStr(json['access']) ?? '有线',
      signal: asInt(json['signal']),
      wireless: wMap.isEmpty ? null : ClientWireless.fromJson(wMap),
      dhcpExpires: asInt(json['dhcp_expires']),
      dhcpStatic: asBool(json['dhcp_static']),
      conns: asInt(json['conns']) ?? 0,
    );
  }
}

class DeviceRateEntry {
  final double rx;
  final double tx;
  final List<RatePair> history;

  const DeviceRateEntry({
    required this.rx,
    required this.tx,
    this.history = const [],
  });

  factory DeviceRateEntry.fromJson(Map<String, dynamic> json) {
    final histRaw = asList(json['h']).isNotEmpty
        ? asList(json['h'])
        : asList(json['history']);
    final history = <RatePair>[];
    for (final pt in histRaw) {
      final arr = asList(pt);
      if (arr.length >= 2) {
        final offset = arr.length >= 3 ? 1 : 0;
        history.add(
          RatePair(
            rx: asDouble(arr[offset]) ?? 0,
            tx: asDouble(arr[offset + 1]) ?? 0,
          ),
        );
      } else if (pt is Map) {
        history.add(RatePair.fromJson(asMap(pt)));
      }
    }
    return DeviceRateEntry(
      rx: asDouble(json['rx']) ?? 0,
      tx: asDouble(json['tx']) ?? 0,
      history: history,
    );
  }
}

class AccountingInfo {
  final bool available;
  final String source;
  final String period;
  final int interval;
  final int? updated;
  final Map<String, ByteTotals> totals;
  final Map<String, ByteTotals> today;
  final List<String> dailyDates;
  final Map<String, List<ByteTotals>> dailyByMac;
  final Map<String, DeviceRateEntry> rates;

  const AccountingInfo({
    required this.available,
    required this.source,
    required this.period,
    required this.interval,
    this.updated,
    this.totals = const {},
    this.today = const {},
    this.dailyDates = const [],
    this.dailyByMac = const {},
    this.rates = const {},
  });

  factory AccountingInfo.fromJson(Map<String, dynamic> json) {
    final totals = <String, ByteTotals>{};
    asMap(json['totals']).forEach((k, v) {
      totals[k.toLowerCase()] = ByteTotals.fromJson(asMap(v));
    });
    final today = <String, ByteTotals>{};
    asMap(json['today']).forEach((k, v) {
      today[k.toLowerCase()] = ByteTotals.fromJson(asMap(v));
    });
    final dailyMap = asMap(json['daily']);
    final dates = asList(dailyMap['dates']).map((e) => e.toString()).toList();
    final byMac = <String, List<ByteTotals>>{};
    asMap(dailyMap['by_mac']).forEach((k, v) {
      byMac[k.toLowerCase()] = asList(v).map(ByteTotals.fromPair).toList();
    });
    final rates = <String, DeviceRateEntry>{};
    asMap(json['rates']).forEach((k, v) {
      rates[k.toLowerCase()] = DeviceRateEntry.fromJson(asMap(v));
    });
    return AccountingInfo(
      available: asBool(json['available']),
      source: asStr(json['source']) ?? 'none',
      period: asStr(json['period']) ?? '近 7 天',
      interval: asInt(json['interval']) ?? 30,
      updated: asInt(json['updated']),
      totals: totals,
      today: today,
      dailyDates: dates,
      dailyByMac: byMac,
      rates: rates,
    );
  }
}

class TrafficStats {
  final List<String> dates;
  final List<ByteTotals> daily;
  final List<ByteTotals> hourly;
  final int currentHour;

  const TrafficStats({
    this.dates = const [],
    this.daily = const [],
    this.hourly = const [],
    this.currentHour = 0,
  });

  factory TrafficStats.fromJson(Map<String, dynamic> json) => TrafficStats(
    dates: asList(json['dates']).map((e) => e.toString()).toList(),
    daily: asList(json['daily']).map(ByteTotals.fromPair).toList(),
    hourly: asList(json['hourly']).map(ByteTotals.fromPair).toList(),
    currentHour: asInt(json['current_hour']) ?? 0,
  );
}

class PortInfo {
  final String name;
  final String label;
  final String role;
  final String media;
  final bool up;
  final int? speed;
  final String? duplex;
  final String? usbGen;
  final String? product;

  const PortInfo({
    required this.name,
    required this.label,
    required this.role,
    required this.media,
    required this.up,
    this.speed,
    this.duplex,
    this.usbGen,
    this.product,
  });

  bool get isUsb => role == 'usb' || media == 'usb';
  bool get isWan => role == 'wan';

  factory PortInfo.fromJson(Map<String, dynamic> json) => PortInfo(
    name: asStr(json['name']) ?? '',
    label: asStr(json['label']) ?? '',
    role: asStr(json['role']) ?? 'lan',
    media: asStr(json['media']) ?? 'rj45',
    up: asBool(json['up']),
    speed: asInt(json['speed']),
    duplex: asStr(json['duplex']),
    usbGen: asStr(json['usb_gen']),
    product: asStr(json['product']),
  );
}

class SettingsInterfaceOption {
  final String name;
  final bool up;
  final String? proto;
  final String? device;

  const SettingsInterfaceOption({
    required this.name,
    required this.up,
    this.proto,
    this.device,
  });

  factory SettingsInterfaceOption.fromJson(Map<String, dynamic> json) =>
      SettingsInterfaceOption(
        name: asStr(json['name']) ?? '',
        up: asBool(json['up']),
        proto: asStr(json['proto']),
        device: asStr(json['device']),
      );
}

class MaofanSettings {
  final String wan;
  final String navLayout;
  final String tempLayout;
  final String brandTitle;
  final String wallpaperMode;
  final bool updateCheck;
  final List<SettingsInterfaceOption> interfaces;

  const MaofanSettings({
    this.wan = 'auto',
    this.navLayout = 'side',
    this.tempLayout = 'grid',
    this.brandTitle = '',
    this.wallpaperMode = 'bing',
    this.updateCheck = true,
    this.interfaces = const [],
  });

  factory MaofanSettings.fromJson(Map<String, dynamic> json) => MaofanSettings(
    wan: asStr(json['wan']) ?? 'auto',
    navLayout: asStr(json['nav_layout']) ?? 'side',
    tempLayout: asStr(json['temp_layout']) ?? 'grid',
    brandTitle: asStr(json['brand_title']) ?? '',
    wallpaperMode: asStr(json['wallpaper_mode']) ?? 'bing',
    updateCheck: asBool(json['update_check'], fallback: true),
    interfaces: asList(json['interfaces'])
        .map((e) => SettingsInterfaceOption.fromJson(asMap(e)))
        .where((e) => e.name.isNotEmpty)
        .toList(),
  );
}

class WanHistoryPoint {
  final int timestamp;
  final double rx;
  final double tx;

  const WanHistoryPoint({
    required this.timestamp,
    required this.rx,
    required this.tx,
  });

  static WanHistoryPoint? tryParse(Object? raw) {
    if (raw is List) {
      if (raw.length >= 3) {
        return WanHistoryPoint(
          timestamp: asInt(raw[0]) ?? 0,
          rx: asDouble(raw[1]) ?? 0,
          tx: asDouble(raw[2]) ?? 0,
        );
      }
      if (raw.length == 2) {
        return WanHistoryPoint(
          timestamp: 0,
          rx: asDouble(raw[0]) ?? 0,
          tx: asDouble(raw[1]) ?? 0,
        );
      }
    } else if (raw is Map) {
      final m = asMap(raw);
      return WanHistoryPoint(
        timestamp: asInt(m['t']) ?? asInt(m['time']) ?? 0,
        rx: asDouble(m['rx']) ?? 0,
        tx: asDouble(m['tx']) ?? 0,
      );
    }
    return null;
  }
}

class CollectorInfo {
  final bool running;
  final int? interval;
  final int? updated;
  final int samples;

  const CollectorInfo({
    required this.running,
    this.interval,
    this.updated,
    this.samples = 0,
  });

  factory CollectorInfo.fromJson(Map<String, dynamic> json) => CollectorInfo(
    running: asBool(json['running']),
    interval: asInt(json['interval']),
    updated: asInt(json['updated']),
    samples: asInt(json['samples']) ?? 0,
  );
}

class SnapshotResponse {
  final int time;
  final int uptime;
  final BoardInfo board;
  final WanSummary wan;
  final List<WanItem> wans;
  final ByteTotals counters;
  final RatePair? latestRate;
  final CpuTicks? cpu;
  final int? cpuCores;
  final int? cpuFreqMhz;
  final double? cpuPercent;
  final MemoryInfo memory;
  final StorageInfo? storage;
  final TemperaturesInfo temperatures;
  final RouterFeatures features;
  final ConnectionsCount connections;
  final List<RadioSummary> radios;
  final List<ClientInfo> clients;
  final List<ClientInfo> offlineClients;
  final TrafficStats trafficStats;
  final AccountingInfo accounting;
  final CollectorInfo collector;
  final List<PortInfo> ports;
  final List<PortInfo> usbPorts;
  final NatInfo? nat;
  final bool natRunning;
  final MaofanSettings settings;
  final MaofanUpdateInfo update;
  final List<WanHistoryPoint> wanHistory;

  const SnapshotResponse({
    required this.time,
    required this.uptime,
    required this.board,
    required this.wan,
    this.wans = const [],
    this.counters = ByteTotals.zero,
    this.latestRate,
    this.cpu,
    this.cpuCores,
    this.cpuFreqMhz,
    this.cpuPercent,
    required this.memory,
    this.storage,
    required this.temperatures,
    required this.features,
    required this.connections,
    this.radios = const [],
    this.clients = const [],
    this.offlineClients = const [],
    required this.trafficStats,
    required this.accounting,
    required this.collector,
    this.ports = const [],
    this.usbPorts = const [],
    this.nat,
    this.natRunning = false,
    required this.settings,
    this.update = const MaofanUpdateInfo(),
    this.wanHistory = const [],
  });

  /// Verifies that a raw JSON map actually came from `maofan.snapshot` rather
  /// than an empty `{}` response that would silently parse into all defaults.
  static bool isValidPayload(Map<String, dynamic> json) {
    if (json.isEmpty) return false;
    final hasBoard = asMap(json['board']).isNotEmpty;
    final hasWan = asMap(json['wan']).isNotEmpty;
    final hasMemory = asMap(json['memory']).isNotEmpty;
    final hasSettings = asMap(json['settings']).isNotEmpty;
    final hasUptime = json.containsKey('uptime') && asInt(json['uptime']) != null;
    final hasTime = json.containsKey('time') && asInt(json['time']) != null;
    return hasBoard || hasWan || hasMemory || hasSettings || (hasUptime && hasTime);
  }

  factory SnapshotResponse.fromJson(Map<String, dynamic> json) {
    final natMap = asMap(json['nat']);
    final rateMap = asMap(json['latest_rate']);
    final cpuMap = asMap(json['cpu']);
    final storageMap = asMap(json['storage']);
    final histMap = asMap(json['history']);
    final wanHistory = <WanHistoryPoint>[];
    for (final pt in asList(histMap['wan'])) {
      final parsed = WanHistoryPoint.tryParse(pt);
      if (parsed != null) wanHistory.add(parsed);
    }
    return SnapshotResponse(
      time: asInt(json['time']) ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000),
      uptime: asInt(json['uptime']) ?? 0,
      board: BoardInfo.fromJson(asMap(json['board'])),
      wan: WanSummary.fromJson(asMap(json['wan'])),
      wans: asList(json['wans']).map((e) => WanItem.fromJson(asMap(e))).toList(),
      counters: ByteTotals.fromJson(asMap(json['counters'])),
      latestRate: rateMap.isEmpty ? null : RatePair.fromJson(rateMap),
      cpu: cpuMap.isEmpty ? null : CpuTicks.fromJson(cpuMap),
      cpuCores: asInt(json['cpu_cores']),
      cpuFreqMhz: asInt(json['cpu_freq_mhz']),
      cpuPercent: asDouble(json['cpu_percent']),
      memory: MemoryInfo.fromJson(asMap(json['memory'])),
      storage: storageMap.isEmpty ? null : StorageInfo.fromJson(storageMap),
      temperatures: TemperaturesInfo.fromJson(
        asMap(json['temperatures']),
        asDouble(json['temperature']),
      ),
      features: RouterFeatures.fromJson(asMap(json['features'])),
      connections: ConnectionsCount.fromJson(asMap(json['connections'])),
      radios: asList(json['radios']).map((e) => RadioSummary.fromJson(asMap(e))).toList(),
      clients: asList(json['clients']).map((e) => ClientInfo.fromJson(asMap(e))).toList(),
      offlineClients:
          asList(json['offline_clients']).map((e) => ClientInfo.fromJson(asMap(e))).toList(),
      trafficStats: TrafficStats.fromJson(asMap(json['traffic_stats'])),
      accounting: AccountingInfo.fromJson(asMap(json['accounting'])),
      collector: CollectorInfo.fromJson(asMap(json['collector'])),
      ports: asList(json['ports']).map((e) => PortInfo.fromJson(asMap(e))).toList(),
      usbPorts: asList(json['usb_ports']).map((e) => PortInfo.fromJson(asMap(e))).toList(),
      nat: natMap.isEmpty ? null : NatInfo.fromJson(natMap),
      natRunning: asBool(json['nat_running']),
      settings: MaofanSettings.fromJson(asMap(json['settings'])),
      update: MaofanUpdateInfo.fromJson(asMap(json['update'])),
      wanHistory: wanHistory,
    );
  }
}

class MaofanUpdateInfo {
  const MaofanUpdateInfo({
    this.enabled = true,
    this.url = defaultMetadataUrl,
    this.version = '',
  });

  static const defaultMetadataUrl = 'https://mao.fan/openwrt/theme/latest.json';

  final bool enabled;
  final String url;
  final String version;

  factory MaofanUpdateInfo.fromJson(Map<String, dynamic> json) {
    final rawUrl = asStr(json['url']);
    return MaofanUpdateInfo(
      enabled: asBool(json['enabled'], fallback: true),
      url: (rawUrl != null && rawUrl.startsWith('http'))
          ? rawUrl
          : defaultMetadataUrl,
      version: asStr(json['version']) ?? '',
    );
  }
}

class MaofanReleaseInfo {
  const MaofanReleaseInfo({
    required this.version,
    this.date = '',
    this.notes = const [],
    this.releaseUrl = '',
    this.installCmd = '',
  });

  final String version;
  final String date;
  final List<String> notes;
  final String releaseUrl;
  final String installCmd;

  static const defaultInstallCmd =
      'sh -c "\$(curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh || wget -qO- https://ghfast.top/https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh)"';

  static const directInstallCmd =
      'sh -c "\$(curl -fsSL https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh || wget -qO- https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh)"';

  factory MaofanReleaseInfo.fromJson(Map<String, dynamic> json) {
    final ver = (asStr(json['version']) ?? asStr(json['tag_name']) ?? '')
        .replaceFirst(RegExp(r'^[vV]'), '');
    final rawNotes = json['notes'];
    final notes = <String>[];
    if (rawNotes is List) {
      for (final item in rawNotes) {
        final s = asStr(item);
        if (s != null) notes.add(s);
      }
    } else if (json['body'] is String) {
      for (final line in (json['body'] as String).split('\n')) {
        final cleaned = line.trim().replaceFirst(RegExp(r'^[-*•]\s*'), '');
        if (cleaned.isNotEmpty) notes.add(cleaned);
      }
    }
    return MaofanReleaseInfo(
      version: ver,
      date: asStr(json['date']) ?? asStr(json['published_at']) ?? '',
      notes: notes,
      releaseUrl: asStr(json['release_url']) ?? asStr(json['html_url']) ?? '',
      installCmd: asStr(json['install_cmd']) ?? defaultInstallCmd,
    );
  }
}

class MaofanUpgradeStatus {
  const MaofanUpgradeStatus({
    this.ok = true,
    this.state = 'idle',
    this.step = 0,
    this.total = 5,
    this.percent = 0,
    this.version = '',
    this.message = '',
    this.log = '',
    this.unsupported = false,
  });

  final bool ok;
  final String state; // idle | running | done | error
  final int step;
  final int total;
  final int percent;
  final String version;
  final String message;
  final String log;
  final bool unsupported;

  bool get isRunning => state == 'running';
  bool get isDone => state == 'done';
  bool get isError => state == 'error';

  factory MaofanUpgradeStatus.fromJson(Map<String, dynamic> json) {
    final pct = (asInt(json['percent']) ?? 0).clamp(0, 100);
    return MaofanUpgradeStatus(
      ok: asBool(json['ok'], fallback: true),
      state: asStr(json['state']) ?? 'idle',
      step: asInt(json['step']) ?? 0,
      total: (asInt(json['total']) ?? 5).clamp(1, 20),
      percent: pct,
      version: asStr(json['version']) ?? '',
      message: asStr(json['message']) ?? asStr(json['error']) ?? '',
      log: asRawStr(json['log']) ?? '',
    );
  }
}

class ConnectionsSummary {
  final int total;
  final int max;
  final int tcp;
  final int tcpEstablished;
  final int tcpClosing;
  final int udp;
  final int udpAssured;
  final int other;
  final int clientCount;
  final int remoteCount;

  const ConnectionsSummary({
    this.total = 0,
    this.max = 0,
    this.tcp = 0,
    this.tcpEstablished = 0,
    this.tcpClosing = 0,
    this.udp = 0,
    this.udpAssured = 0,
    this.other = 0,
    this.clientCount = 0,
    this.remoteCount = 0,
  });

  factory ConnectionsSummary.fromJson(Map<String, dynamic> json) =>
      ConnectionsSummary(
        total: asInt(json['total']) ?? 0,
        max: asInt(json['max']) ?? 0,
        tcp: asInt(json['tcp']) ?? 0,
        tcpEstablished: asInt(json['tcp_established']) ?? 0,
        tcpClosing: asInt(json['tcp_closing']) ?? 0,
        udp: asInt(json['udp']) ?? 0,
        udpAssured: asInt(json['udp_assured']) ?? 0,
        other: asInt(json['other']) ?? 0,
        clientCount: asInt(json['client_count']) ?? 0,
        remoteCount: asInt(json['remote_count']) ?? 0,
      );
}

class ConnectionDeviceAgg {
  final String key;
  final String ip;
  final String? mac;
  final String name;
  final String? icon;
  final bool isRouter;
  final bool isClient;
  final int count;
  final int tcp;
  final int udp;

  const ConnectionDeviceAgg({
    required this.key,
    required this.ip,
    this.mac,
    required this.name,
    this.icon,
    this.isRouter = false,
    this.isClient = true,
    this.count = 0,
    this.tcp = 0,
    this.udp = 0,
  });

  factory ConnectionDeviceAgg.fromJson(Map<String, dynamic> json) =>
      ConnectionDeviceAgg(
        key: asStr(json['key']) ?? '',
        ip: asStr(json['ip']) ?? '',
        mac: asStr(json['mac'])?.toLowerCase(),
        name: asStr(json['name']) ?? '',
        icon: asStr(json['icon']),
        isRouter: asBool(json['is_router']),
        isClient: asBool(json['is_client'], fallback: true),
        count: asInt(json['count']) ?? 0,
        tcp: asInt(json['tcp']) ?? 0,
        udp: asInt(json['udp']) ?? 0,
      );
}

class ConnectionEntry {
  final String proto;
  final String state;
  final String stateGroup;
  final String srcIp;
  final int? srcPort;
  final String dstIp;
  final int? dstPort;
  final String? service;
  final String deviceName;
  final String? deviceMac;
  final String? deviceIcon;
  final bool isRouter;
  final int timeout;
  final int bytes;
  final int packets;

  const ConnectionEntry({
    required this.proto,
    required this.state,
    required this.stateGroup,
    required this.srcIp,
    this.srcPort,
    required this.dstIp,
    this.dstPort,
    this.service,
    required this.deviceName,
    this.deviceMac,
    this.deviceIcon,
    this.isRouter = false,
    this.timeout = 0,
    this.bytes = 0,
    this.packets = 0,
  });

  factory ConnectionEntry.fromJson(Map<String, dynamic> json) =>
      ConnectionEntry(
        proto: (asStr(json['proto']) ?? 'other').toLowerCase(),
        state: asStr(json['state']) ?? 'ACTIVE',
        stateGroup: asStr(json['state_group']) ?? 'other',
        srcIp: asStr(json['src_ip']) ?? '',
        srcPort: asInt(json['src_port']),
        dstIp: asStr(json['dst_ip']) ?? '',
        dstPort: asInt(json['dst_port']),
        service: asStr(json['service']),
        deviceName: asStr(json['device_name']) ?? '',
        deviceMac: asStr(json['device_mac'])?.toLowerCase(),
        deviceIcon: asStr(json['device_icon']),
        isRouter: asBool(json['is_router']),
        timeout: asInt(json['timeout']) ?? 0,
        bytes: asInt(json['bytes']) ?? 0,
        packets: asInt(json['packets']) ?? 0,
      );
}

/// MaoFan v1.3.0 bipartite connection flow graph payload (`maofan.connections`).
class ConnectionGraphLeftNode {
  const ConnectionGraphLeftNode({
    required this.id,
    required this.name,
    this.ip = '',
    this.mac,
    this.icon,
    this.isRouter = false,
    this.count = 0,
    this.tcp = 0,
    this.udp = 0,
    this.bytes = 0,
    this.rxBps = 0,
    this.txBps = 0,
    this.bps = 0,
    this.targets = 0,
  });

  final String id;
  final String name;
  final String ip;
  final String? mac;
  final String? icon;
  final bool isRouter;
  final int count;
  final int tcp;
  final int udp;
  final int bytes;
  final int rxBps;
  final int txBps;
  final int bps;
  final int targets;

  factory ConnectionGraphLeftNode.fromJson(Map<String, dynamic> json) =>
      ConnectionGraphLeftNode(
        id: asStr(json['id']) ?? '',
        name: asStr(json['name']) ?? '',
        ip: asStr(json['ip']) ?? '',
        mac: asStr(json['mac'])?.toLowerCase(),
        icon: asStr(json['icon']),
        isRouter: asBool(json['is_router']),
        count: asInt(json['count']) ?? 0,
        tcp: asInt(json['tcp']) ?? 0,
        udp: asInt(json['udp']) ?? 0,
        bytes: asInt(json['bytes']) ?? 0,
        rxBps: asInt(json['rx_bps']) ?? 0,
        txBps: asInt(json['tx_bps']) ?? 0,
        bps: asInt(json['bps']) ?? 0,
        targets: asInt(json['targets']) ?? 0,
      );
}

class ConnectionGraphRightNode {
  const ConnectionGraphRightNode({
    required this.id,
    required this.label,
    this.sublabel = '',
    this.ip = '',
    this.scope = 'wan',
    this.filterQ = '',
    this.count = 0,
    this.tcp = 0,
    this.udp = 0,
    this.bytes = 0,
    this.rxBps = 0,
    this.txBps = 0,
    this.bps = 0,
    this.devices = 0,
    this.services = const [],
    this.offload = false,
    this.inbound = false,
  });

  final String id;
  final String label;
  final String sublabel;
  final String ip;
  final String scope;
  final String filterQ;
  final int count;
  final int tcp;
  final int udp;
  final int bytes;
  final int rxBps;
  final int txBps;
  final int bps;
  final int devices;
  final List<String> services;
  final bool offload;
  final bool inbound;

  factory ConnectionGraphRightNode.fromJson(Map<String, dynamic> json) =>
      ConnectionGraphRightNode(
        id: asStr(json['id']) ?? '',
        label: asStr(json['label']) ?? '',
        sublabel: asStr(json['sublabel']) ?? '',
        ip: asStr(json['ip']) ?? '',
        scope: asStr(json['scope']) ?? 'wan',
        filterQ: asStr(json['filter_q']) ?? '',
        count: asInt(json['count']) ?? 0,
        tcp: asInt(json['tcp']) ?? 0,
        udp: asInt(json['udp']) ?? 0,
        bytes: asInt(json['bytes']) ?? 0,
        rxBps: asInt(json['rx_bps']) ?? 0,
        txBps: asInt(json['tx_bps']) ?? 0,
        bps: asInt(json['bps']) ?? 0,
        devices: asInt(json['devices']) ?? 0,
        services: asList(json['services'])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
        offload: asBool(json['offload']),
        inbound: asBool(json['inbound']),
      );
}

class ConnectionGraphEdge {
  const ConnectionGraphEdge({
    required this.id,
    required this.source,
    required this.target,
    this.targetFilterQ = '',
    this.status = 'established',
    this.count = 0,
    this.tcp = 0,
    this.udp = 0,
    this.other = 0,
    this.offload = false,
    this.inbound = false,
    this.bytes = 0,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.rxBps = 0,
    this.txBps = 0,
    this.bps = 0,
    this.services = const [],
  });

  final String id;
  final String source;
  final String target;
  final String targetFilterQ;
  final String status; // downloading | uploading | established | connecting | closing
  final int count;
  final int tcp;
  final int udp;
  final int other;
  final bool offload;
  final bool inbound;
  final int bytes;
  final int rxBytes;
  final int txBytes;
  final int rxBps;
  final int txBps;
  final int bps;
  final List<String> services;

  factory ConnectionGraphEdge.fromJson(Map<String, dynamic> json) =>
      ConnectionGraphEdge(
        id: asStr(json['id']) ?? '',
        source: asStr(json['source']) ?? '',
        target: asStr(json['target']) ?? '',
        targetFilterQ: asStr(json['target_filter_q']) ?? '',
        status: asStr(json['status']) ?? 'established',
        count: asInt(json['count']) ?? 0,
        tcp: asInt(json['tcp']) ?? 0,
        udp: asInt(json['udp']) ?? 0,
        other: asInt(json['other']) ?? 0,
        offload: asBool(json['offload']),
        inbound: asBool(json['inbound']),
        bytes: asInt(json['bytes']) ?? 0,
        rxBytes: asInt(json['rx_bytes']) ?? 0,
        txBytes: asInt(json['tx_bytes']) ?? 0,
        rxBps: asInt(json['rx_bps']) ?? 0,
        txBps: asInt(json['tx_bps']) ?? 0,
        bps: asInt(json['bps']) ?? 0,
        services: asList(json['services'])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
      );
}

class ConnectionGraphMeta {
  const ConnectionGraphMeta({
    this.groupBy = 'ip',
    this.effectiveScope = 'external',
    this.weight = 'rate',
    this.hasBytes = false,
    this.rateReady = false,
    this.hasRate = false,
    this.hasOffload = false,
    this.totalDevices = 0,
    this.totalTargets = 0,
    this.totalEdges = 0,
    this.hiddenDevices = 0,
    this.hiddenTargets = 0,
    this.fromLocalFallback = false,
  });

  final String groupBy;
  final String effectiveScope;
  final String weight;
  final bool hasBytes;
  final bool rateReady;
  final bool hasRate;
  final bool hasOffload;
  final int totalDevices;
  final int totalTargets;
  final int totalEdges;
  final int hiddenDevices;
  final int hiddenTargets;
  final bool fromLocalFallback;

  factory ConnectionGraphMeta.fromJson(Map<String, dynamic> json) =>
      ConnectionGraphMeta(
        groupBy: asStr(json['group_by']) ?? 'ip',
        effectiveScope: asStr(json['effective_scope']) ?? 'external',
        weight: asStr(json['weight']) ?? 'rate',
        hasBytes: asBool(json['has_bytes']),
        rateReady: asBool(json['rate_ready']),
        hasRate: asBool(json['has_rate']),
        hasOffload: asBool(json['has_offload']),
        totalDevices: asInt(json['total_devices']) ?? 0,
        totalTargets: asInt(json['total_targets']) ?? 0,
        totalEdges: asInt(json['total_edges']) ?? 0,
        hiddenDevices: asInt(json['hidden_devices']) ?? 0,
        hiddenTargets: asInt(json['hidden_targets']) ?? 0,
      );
}

class ConnectionsGraph {
  const ConnectionsGraph({
    this.left = const [],
    this.right = const [],
    this.edges = const [],
    this.meta = const ConnectionGraphMeta(),
  });

  final List<ConnectionGraphLeftNode> left;
  final List<ConnectionGraphRightNode> right;
  final List<ConnectionGraphEdge> edges;
  final ConnectionGraphMeta meta;

  bool get isEmpty => left.isEmpty || right.isEmpty || edges.isEmpty;

  factory ConnectionsGraph.fromJson(Map<String, dynamic> json) {
    final nodes = asMap(json['nodes']);
    return ConnectionsGraph(
      left: asList(nodes['left'])
          .map((e) => ConnectionGraphLeftNode.fromJson(asMap(e)))
          .where((e) => e.id.isNotEmpty)
          .toList(),
      right: asList(nodes['right'])
          .map((e) => ConnectionGraphRightNode.fromJson(asMap(e)))
          .where((e) => e.id.isNotEmpty)
          .toList(),
      edges: asList(json['edges'])
          .map((e) => ConnectionGraphEdge.fromJson(asMap(e)))
          .where((e) => e.source.isNotEmpty && e.target.isNotEmpty)
          .toList(),
      meta: ConnectionGraphMeta.fromJson(asMap(json['meta'])),
    );
  }
}

class ConnectionsResponse {
  final int time;
  final ConnectionsSummary summary;
  final List<ConnectionDeviceAgg> devices;
  final int devicesTotal;
  final int matched;
  final int limit;
  final List<ConnectionEntry> entries;
  final ConnectionsGraph? graph;

  const ConnectionsResponse({
    required this.time,
    required this.summary,
    this.devices = const [],
    this.devicesTotal = 0,
    this.matched = 0,
    this.limit = 200,
    this.entries = const [],
    this.graph,
  });

  factory ConnectionsResponse.fromJson(Map<String, dynamic> json) {
    final graphMap = asMap(json['graph']);
    final devs = asList(json['devices'])
        .map((e) => ConnectionDeviceAgg.fromJson(asMap(e)))
        .toList();
    return ConnectionsResponse(
      time: asInt(json['time']) ?? 0,
      summary: ConnectionsSummary.fromJson(asMap(json['summary'])),
      devices: devs,
      devicesTotal: asInt(json['devices_total']) ?? devs.length,
      matched: asInt(json['matched']) ?? 0,
      limit: asInt(json['limit']) ?? 200,
      entries: asList(json['entries'])
          .map((e) => ConnectionEntry.fromJson(asMap(e)))
          .toList(),
      graph: graphMap.isEmpty ? null : ConnectionsGraph.fromJson(graphMap),
    );
  }
}

class GatewayPreset {
  final String id;
  final String label;
  final String address;

  const GatewayPreset({
    required this.id,
    required this.label,
    required this.address,
  });

  factory GatewayPreset.fromJson(Map<String, dynamic> json) => GatewayPreset(
    id: asStr(json['id']) ?? '',
    label: asStr(json['label']) ?? '',
    address: asStr(json['address']) ?? '',
  );
}

class StaticIpBinding {
  final bool bound;
  final String source;
  final bool multiMac;
  final String ip;
  final String name;
  final String gatewayMode;
  final String dnsMode;
  final String dns;

  const StaticIpBinding({
    this.bound = false,
    this.source = 'none',
    this.multiMac = false,
    this.ip = '',
    this.name = '',
    this.gatewayMode = 'inherit',
    this.dnsMode = 'inherit',
    this.dns = '',
  });

  factory StaticIpBinding.fromJson(Map<String, dynamic> json) => StaticIpBinding(
    bound: asBool(json['bound']),
    source: asStr(json['source']) ?? 'none',
    multiMac: asBool(json['multi_mac']),
    ip: asStr(json['ip']) ?? '',
    name: asStr(json['name']) ?? '',
    gatewayMode: asStr(json['gateway_mode']) ?? 'inherit',
    dnsMode: asStr(json['dns_mode']) ?? 'inherit',
    dns: asStr(json['dns']) ?? '',
  );
}

class StaticIpResponse {
  final bool ok;
  final String? error;
  final String mode;
  final bool dgEnabled;
  final String? lanIp;
  final List<GatewayPreset> presets;
  final StaticIpBinding binding;

  const StaticIpResponse({
    required this.ok,
    this.error,
    this.mode = 'dhcp',
    this.dgEnabled = false,
    this.lanIp,
    this.presets = const [],
    this.binding = const StaticIpBinding(),
  });

  factory StaticIpResponse.fromJson(Map<String, dynamic> json) =>
      StaticIpResponse(
        ok: asBool(json['ok']),
        error: asStr(json['error']),
        mode: asStr(json['mode']) ?? 'dhcp',
        dgEnabled: asBool(json['dg_enabled']),
        lanIp: asStr(json['lan_ip']),
        presets: asList(json['presets'])
            .map((e) => GatewayPreset.fromJson(asMap(e)))
            .toList(),
        binding: StaticIpBinding.fromJson(asMap(json['binding'])),
      );
}

enum WifiConfigBackend { uci, mtwifi }

class WifiConfigItem {
  final WifiConfigBackend backend;
  final String ifaceSection;
  final String deviceSection;
  final String ssid;
  final String key;
  final String encryption;
  final bool disabled;
  final bool hidden;
  final String band;
  final String channel;
  final String htmode;
  final String country;
  final String txpower;
  final String? liveIfname;
  final int liveClients;
  final int? liveChannel;
  final String? liveHtmode;

  const WifiConfigItem({
    this.backend = WifiConfigBackend.uci,
    required this.ifaceSection,
    required this.deviceSection,
    required this.ssid,
    required this.key,
    required this.encryption,
    required this.disabled,
    required this.hidden,
    required this.band,
    required this.channel,
    required this.htmode,
    required this.country,
    required this.txpower,
    this.liveIfname,
    this.liveClients = 0,
    this.liveChannel,
    this.liveHtmode,
  });

  bool get is5g => band.contains('5');
  bool get isMtwifi => backend == WifiConfigBackend.mtwifi;
  String get txpowerUnit => isMtwifi ? '%' : 'dBm';

  WifiConfigItem copyWithLive({
    String? liveIfname,
    int? liveClients,
    int? liveChannel,
    String? liveHtmode,
    String? band,
  }) => WifiConfigItem(
    backend: backend,
    ifaceSection: ifaceSection,
    deviceSection: deviceSection,
    ssid: ssid,
    key: key,
    encryption: encryption,
    disabled: disabled,
    hidden: hidden,
    band: band ?? this.band,
    channel: channel,
    htmode: htmode,
    country: country,
    txpower: txpower,
    liveIfname: liveIfname ?? this.liveIfname,
    liveClients: liveClients ?? this.liveClients,
    liveChannel: liveChannel ?? this.liveChannel,
    liveHtmode: liveHtmode ?? this.liveHtmode,
  );
}

class InterfaceUciConfig {
  final String proto;
  final String device;
  final String ipaddr;
  final String netmask;
  final String gateway;
  final List<String> dns;
  final String mtu;
  final String username;
  final String password;
  final String metric;
  final bool peerdns;
  final bool defaultroute;
  final bool auto;
  final String ipv6;
  final String reqaddress;
  final String reqprefix;
  final String macaddr;

  const InterfaceUciConfig({
    this.proto = 'dhcp',
    this.device = '',
    this.ipaddr = '',
    this.netmask = '255.255.255.0',
    this.gateway = '',
    this.dns = const [],
    this.mtu = '',
    this.username = '',
    this.password = '',
    this.metric = '',
    this.peerdns = true,
    this.defaultroute = true,
    this.auto = true,
    this.ipv6 = 'auto',
    this.reqaddress = 'try',
    this.reqprefix = 'auto',
    this.macaddr = '',
  });

  factory InterfaceUciConfig.fromUci(Map<String, dynamic> sec) {
    final dnsRaw = sec['dns'];
    final dnsList = <String>[];
    if (dnsRaw is List) {
      for (final e in dnsRaw) {
        final s = e.toString().trim();
        if (s.isNotEmpty) dnsList.add(s);
      }
    } else if (dnsRaw is String && dnsRaw.trim().isNotEmpty) {
      for (final s in dnsRaw.trim().split(RegExp(r'[\s,]+'))) {
        if (s.isNotEmpty) dnsList.add(s);
      }
    }
    return InterfaceUciConfig(
      proto: asStr(sec['proto']) ?? 'none',
      device: asStr(sec['device']) ?? asStr(sec['ifname']) ?? '',
      ipaddr: asStr(sec['ipaddr']) ?? '',
      netmask: asStr(sec['netmask']) ?? '255.255.255.0',
      gateway: asStr(sec['gateway']) ?? '',
      dns: dnsList,
      mtu: asStr(sec['mtu']) ?? '',
      username: asStr(sec['username']) ?? '',
      password: asStr(sec['password']) ?? '',
      metric: asStr(sec['metric']) ?? '',
      peerdns: asBool(sec['peerdns'], fallback: true),
      defaultroute: asBool(sec['defaultroute'], fallback: true),
      auto: asBool(sec['auto'], fallback: true),
      ipv6: asStr(sec['ipv6']) ?? 'auto',
      reqaddress: asStr(sec['reqaddress']) ?? 'try',
      reqprefix: asStr(sec['reqprefix']) ?? 'auto',
      macaddr: asStr(sec['macaddr']) ?? '',
    );
  }
}

/// Kernel RX/TX counter snapshot for a Linux network device (`network.device status`
/// or `/proc/net/dev`).
class NetworkDeviceStats {
  const NetworkDeviceStats({
    this.rxBytes = 0,
    this.txBytes = 0,
    this.rxPackets = 0,
    this.txPackets = 0,
    this.rxErrors = 0,
    this.txErrors = 0,
    this.rxDropped = 0,
    this.txDropped = 0,
  });

  final int rxBytes;
  final int txBytes;
  final int rxPackets;
  final int txPackets;
  final int rxErrors;
  final int txErrors;
  final int rxDropped;
  final int txDropped;

  int get totalBytes => rxBytes + txBytes;
  int get totalErrors => rxErrors + txErrors;
  int get totalDropped => rxDropped + txDropped;
  int get rxIssues => rxErrors + rxDropped;
  int get txIssues => txErrors + txDropped;

  factory NetworkDeviceStats.fromJson(Map<String, dynamic> json) =>
      NetworkDeviceStats(
        rxBytes: asInt(json['rx_bytes']) ?? 0,
        txBytes: asInt(json['tx_bytes']) ?? 0,
        rxPackets: asInt(json['rx_packets']) ?? 0,
        txPackets: asInt(json['tx_packets']) ?? 0,
        rxErrors: asInt(json['rx_errors']) ?? 0,
        txErrors: asInt(json['tx_errors']) ?? 0,
        rxDropped: asInt(json['rx_dropped']) ?? 0,
        txDropped: asInt(json['tx_dropped']) ?? 0,
      );
}

/// Live link & statistics metadata for a single netdev from `network.device status`.
class NetworkDeviceStatus {
  const NetworkDeviceStatus({
    required this.name,
    this.up = false,
    this.carrier = false,
    this.mtu,
    this.macAddr,
    this.speedRaw,
    this.type,
    this.bridgeMembers = const [],
    this.stats,
  });

  final String name;
  final bool up;
  final bool carrier;
  final int? mtu;
  final String? macAddr;
  final String? speedRaw;
  final String? type;
  final List<String> bridgeMembers;
  final NetworkDeviceStats? stats;

  int? get speedMbps {
    final raw = (speedRaw ?? '').trim();
    if (raw.isEmpty) return null;
    final m = RegExp(r'^(\d+)').firstMatch(raw);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  String? get duplex {
    final raw = (speedRaw ?? '').trim().toUpperCase();
    if (raw.endsWith('F')) return 'full';
    if (raw.endsWith('H')) return 'half';
    return null;
  }

  factory NetworkDeviceStatus.fromJson(String name, Map<String, dynamic> json) {
    final statsMap = asMap(json['statistics']);
    final mac = asStr(json['macaddr'])?.trim();
    final members = asList(json['bridge-members'])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return NetworkDeviceStatus(
      name: name,
      up: asBool(json['up']),
      carrier: asBool(json['carrier'], fallback: asBool(json['up'])),
      mtu: asInt(json['mtu']),
      macAddr: (mac == null || mac.isEmpty || mac == '00:00:00:00:00:00')
          ? null
          : mac.toUpperCase(),
      speedRaw: asStr(json['speed']),
      type: asStr(json['type']),
      bridgeMembers: members,
      stats: statsMap.isEmpty ? null : NetworkDeviceStats.fromJson(statsMap),
    );
  }
}

class NetworkInterfaceDetail {
  final String name;
  final String proto;
  final bool up;
  final bool pending;
  final bool isDynamic;
  final String? device;
  final String? l3Device;
  final int? uptime;
  final int? metric;
  final List<String> ipv4;
  final List<String> ipv6;
  final List<String> ipv6Prefixes;
  final String? gateway;
  final List<String> dns;
  final InterfaceUciConfig? uci;
  final NetworkDeviceStats? stats;
  final String? macAddr;
  final int? mtu;

  const NetworkInterfaceDetail({
    required this.name,
    required this.proto,
    required this.up,
    this.pending = false,
    this.isDynamic = false,
    this.device,
    this.l3Device,
    this.uptime,
    this.metric,
    this.ipv4 = const [],
    this.ipv6 = const [],
    this.ipv6Prefixes = const [],
    this.gateway,
    this.dns = const [],
    this.uci,
    this.stats,
    this.macAddr,
    this.mtu,
  });

  NetworkInterfaceDetail copyWith({
    InterfaceUciConfig? uci,
    NetworkDeviceStats? stats,
    String? macAddr,
    int? mtu,
  }) => NetworkInterfaceDetail(
    name: name,
    proto: proto,
    up: up,
    pending: pending,
    isDynamic: isDynamic,
    device: device,
    l3Device: l3Device,
    uptime: uptime,
    metric: metric,
    ipv4: ipv4,
    ipv6: ipv6,
    ipv6Prefixes: ipv6Prefixes,
    gateway: gateway,
    dns: dns,
    uci: uci ?? this.uci,
    stats: stats ?? this.stats,
    macAddr: macAddr ?? this.macAddr,
    mtu: mtu ?? this.mtu,
  );

  NetworkInterfaceDetail withUci(InterfaceUciConfig? uciConfig) =>
      copyWith(uci: uciConfig);

  factory NetworkInterfaceDetail.fromJson(Map<String, dynamic> json) {
    final v4 = <String>[];
    for (final item in asList(json['ipv4-address'])) {
      final m = asMap(item);
      final addr = asStr(m['address']);
      final mask = asInt(m['mask']);
      if (addr != null) v4.add(mask != null ? '$addr/$mask' : addr);
    }
    final v6 = <String>[];
    for (final item in asList(json['ipv6-address'])) {
      final m = asMap(item);
      final addr = asStr(m['address']);
      final mask = asInt(m['mask']);
      if (addr != null) v6.add(mask != null ? '$addr/$mask' : addr);
    }
    final prefixes = <String>[];
    for (final item in asList(json['ipv6-prefix'])) {
      final m = asMap(item);
      final addr = asStr(m['address']);
      final mask = asInt(m['mask']);
      if (addr != null) prefixes.add(mask != null ? '$addr/$mask' : addr);
    }
    String? gw;
    for (final r in asList(json['route'])) {
      final m = asMap(r);
      if (asStr(m['target']) == '0.0.0.0' && (asInt(m['mask']) ?? -1) == 0) {
        final nh = asStr(m['nexthop']);
        if (nh != null && nh != '0.0.0.0') {
          gw = nh;
          break;
        }
      }
    }
    return NetworkInterfaceDetail(
      name: asStr(json['interface']) ?? '',
      proto: asStr(json['proto']) ?? 'none',
      up: asBool(json['up']),
      pending: asBool(json['pending']),
      isDynamic: asBool(json['dynamic']),
      device: asStr(json['device']),
      l3Device: asStr(json['l3_device']),
      uptime: asInt(json['uptime']),
      metric: asInt(json['metric']),
      ipv4: v4,
      ipv6: v6,
      ipv6Prefixes: prefixes,
      gateway: gw,
      dns: asList(json['dns-server'])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
    );
  }
}

class UpnpRule {
  final int num;
  final String proto;
  final int extPort;
  final String intAddr;
  final int intPort;
  final String descr;
  final int bytes;

  const UpnpRule({
    required this.num,
    required this.proto,
    required this.extPort,
    required this.intAddr,
    required this.intPort,
    required this.descr,
    this.bytes = 0,
  });

  factory UpnpRule.fromJson(Map<String, dynamic> json) => UpnpRule(
    num: asInt(json['num']) ?? 0,
    proto: (asStr(json['proto']) ?? 'TCP').toUpperCase(),
    extPort: asInt(json['extport']) ?? 0,
    intAddr: asStr(json['intaddr']) ?? '',
    intPort: asInt(json['intport']) ?? 0,
    descr: asStr(json['descr']) ?? 'UPnP 映射',
    bytes: asInt(json['bytes']) ?? 0,
  );
}

class UpnpPermRule {
  final String section;
  final String action; // allow | deny
  final String extPorts;
  final String intAddr;
  final String intPorts;
  final String comment;

  const UpnpPermRule({
    required this.section,
    required this.action,
    required this.extPorts,
    required this.intAddr,
    required this.intPorts,
    this.comment = '',
  });

  factory UpnpPermRule.fromUci(String section, Map<String, dynamic> json) =>
      UpnpPermRule(
        section: section,
        action: (asStr(json['action']) ?? 'allow').toLowerCase(),
        extPorts: asStr(json['ext_ports']) ?? '1024-65535',
        intAddr: asStr(json['int_addr']) ?? '0.0.0.0/0',
        intPorts: asStr(json['int_ports']) ?? '1024-65535',
        comment: asStr(json['comment']) ?? '',
      );
}

class UpnpConfig {
  final String sectionName;
  final bool enabled;
  final bool enableUpnp;
  final bool enableNatpmp;
  final bool secureMode;
  final bool igdv1;
  final bool logOutput;
  final int download; // kBytes/s
  final int upload; // kBytes/s
  final String externalIface;
  final String internalIface;
  final int port;
  final int cleanThreshold;
  final int cleanInterval;
  final String leaseFile;
  final String presentationUrl;
  final List<UpnpPermRule> permRules;

  const UpnpConfig({
    this.sectionName = 'config',
    this.enabled = false,
    this.enableUpnp = true,
    this.enableNatpmp = true,
    this.secureMode = true,
    this.igdv1 = false,
    this.logOutput = false,
    this.download = 1024,
    this.upload = 512,
    this.externalIface = 'wan',
    this.internalIface = 'lan',
    this.port = 5000,
    this.cleanThreshold = 20,
    this.cleanInterval = 600,
    this.leaseFile = '/var/run/miniupnpd.leases',
    this.presentationUrl = '',
    this.permRules = const [],
  });

  UpnpConfig copyWith({
    bool? enabled,
    bool? enableUpnp,
    bool? enableNatpmp,
    bool? secureMode,
    bool? igdv1,
    bool? logOutput,
    int? download,
    int? upload,
    String? externalIface,
    String? internalIface,
    int? port,
    int? cleanThreshold,
    int? cleanInterval,
    String? leaseFile,
    String? presentationUrl,
    List<UpnpPermRule>? permRules,
  }) => UpnpConfig(
    sectionName: sectionName,
    enabled: enabled ?? this.enabled,
    enableUpnp: enableUpnp ?? this.enableUpnp,
    enableNatpmp: enableNatpmp ?? this.enableNatpmp,
    secureMode: secureMode ?? this.secureMode,
    igdv1: igdv1 ?? this.igdv1,
    logOutput: logOutput ?? this.logOutput,
    download: download ?? this.download,
    upload: upload ?? this.upload,
    externalIface: externalIface ?? this.externalIface,
    internalIface: internalIface ?? this.internalIface,
    port: port ?? this.port,
    cleanThreshold: cleanThreshold ?? this.cleanThreshold,
    cleanInterval: cleanInterval ?? this.cleanInterval,
    leaseFile: leaseFile ?? this.leaseFile,
    presentationUrl: presentationUrl ?? this.presentationUrl,
    permRules: permRules ?? this.permRules,
  );
}

typedef ControllerOwner = ({int pid, String start, String config});

class OpenClashSummary {
  final ControllerOwner? owner;
  final bool statusKnown;
  final bool installed;
  final bool running;
  final bool enabled;
  final String? enMode;
  final String? operationMode;
  final String? dashboardPort;
  final String? dashboardPassword;
  final bool metaCore;
  final String? configPath;
  final String? coreVersion;
  final String? pluginVersion;

  const OpenClashSummary({
    this.owner,
    this.statusKnown = true,
    this.installed = false,
    this.running = false,
    this.enabled = false,
    this.enMode,
    this.operationMode,
    this.dashboardPort,
    this.dashboardPassword,
    this.metaCore = false,
    this.configPath,
    this.coreVersion,
    this.pluginVersion,
  });

  OpenClashSummary copyWith({
    bool? installed,
    bool? running,
    bool? enabled,
    String? enMode,
    String? operationMode,
    String? dashboardPort,
    String? dashboardPassword,
    bool? metaCore,
    String? configPath,
    String? coreVersion,
    String? pluginVersion,
  }) {
    return OpenClashSummary(
      owner: owner,
      statusKnown: statusKnown,
      installed: installed ?? this.installed,
      running: running ?? this.running,
      enabled: enabled ?? this.enabled,
      enMode: enMode ?? this.enMode,
      operationMode: operationMode ?? this.operationMode,
      dashboardPort: dashboardPort ?? this.dashboardPort,
      dashboardPassword: dashboardPassword ?? this.dashboardPassword,
      metaCore: metaCore ?? this.metaCore,
      configPath: configPath ?? this.configPath,
      coreVersion: coreVersion ?? this.coreVersion,
      pluginVersion: pluginVersion ?? this.pluginVersion,
    );
  }

  Map<String, dynamic> toJson() => {
    'installed': installed,
    'running': running,
    'enabled': enabled,
    'enMode': enMode,
    'operationMode': operationMode,
    'dashboardPort': dashboardPort,
    'metaCore': metaCore,
    'configPath': configPath,
    'coreVersion': coreVersion,
    'pluginVersion': pluginVersion,
  };

  factory OpenClashSummary.fromJson(Map<String, dynamic> json) =>
      OpenClashSummary(
        installed: asBool(json['installed']),
        running: asBool(json['running']),
        enabled: asBool(json['enabled']),
        enMode: asStr(json['enMode']),
        operationMode: asStr(json['operationMode']),
        dashboardPort: asStr(json['dashboardPort']),
        metaCore: asBool(json['metaCore']),
        configPath: asStr(json['configPath']),
        coreVersion: asStr(json['coreVersion']),
        pluginVersion: asStr(json['pluginVersion']),
      );
}

/// Outbound proxy IP & GeoIP metadata displayed on Home's OpenClash card
/// (modeled after FlClash's `CurrentOutboundCard`).
class ProxyOutboundIpInfo {
  const ProxyOutboundIpInfo({
    required this.ip,
    this.countryCode = '',
    this.country = '',
    this.city = '',
    this.org = '',
    this.updatedAtMs = 0,
  });

  final String ip;
  final String countryCode;
  final String country;
  final String city;
  final String org;
  final int updatedAtMs;

  String get badgeCode =>
      countryCode.trim().isNotEmpty ? countryCode.trim().toUpperCase() : 'IP';

  String get locationLabel {
    final parts = <String>[
      if (country.trim().isNotEmpty) country.trim(),
      if (city.trim().isNotEmpty && city.trim() != country.trim()) city.trim(),
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'ip': ip,
    'countryCode': countryCode,
    'country': country,
    'city': city,
    'org': org,
    'updatedAtMs': updatedAtMs,
  };

  factory ProxyOutboundIpInfo.fromJson(Map<String, dynamic> json) =>
      ProxyOutboundIpInfo(
        ip: asStr(json['ip']) ?? '',
        countryCode: asStr(json['countryCode']) ?? '',
        country: asStr(json['country']) ?? '',
        city: asStr(json['city']) ?? '',
        org: asStr(json['org']) ?? '',
        updatedAtMs: asInt(json['updatedAtMs']) ?? 0,
      );
}

// ==================== Wireless Hardware Capabilities (iwinfo) ====================

class WirelessFreqOption {
  const WirelessFreqOption({
    required this.channel,
    required this.mhz,
    this.band = '',
    this.dfs = false,
    this.restricted = false,
  });

  final int channel;
  final int mhz;
  final String band;
  final bool dfs;
  final bool restricted;

  String get displayLabel {
    final freq = mhz >= 1000 ? '${(mhz / 1000).toStringAsFixed(3)} GHz' : '$mhz MHz';
    final flags = [
      if (dfs) 'DFS',
      if (restricted) '受限',
    ];
    final suffix = flags.isEmpty ? '' : ' · ${flags.join('/')}';
    return '信道 $channel ($freq)$suffix';
  }
}

class WirelessTxPowerOption {
  const WirelessTxPowerOption({
    required this.dbm,
    required this.mw,
    this.active = false,
  });

  final int dbm;
  final int mw;
  final bool active;

  String get displayLabel => '$dbm dBm ($mw mW)';
}

class WirelessCountryOption {
  const WirelessCountryOption({required this.code, required this.name});
  final String code;
  final String name;
}

class WirelessRadioCapabilities {
  const WirelessRadioCapabilities({
    this.device = '',
    this.htmodes = const [],
    this.hwmodes = const [],
    this.channels = const [],
    this.txpowers = const [],
    this.countries = const [],
    this.currentTxPower,
    this.currentCountry,
    this.loaded = false,
  });

  final String device;
  final List<String> htmodes;
  final List<String> hwmodes;
  final List<WirelessFreqOption> channels;
  final List<WirelessTxPowerOption> txpowers;
  final List<WirelessCountryOption> countries;
  final int? currentTxPower;
  final String? currentCountry;
  final bool loaded;
}

// ==================== Network Share (Samba4 / ksmbd / Samba) ====================

enum NetworkShareBackend {
  samba4('samba4', 'Samba4'),
  ksmbd('ksmbd', 'ksmbd'),
  samba('samba', 'Samba'),
  none('', '未安装');

  const NetworkShareBackend(this.uciConfig, this.label);
  final String uciConfig;
  final String label;
}

class NetworkShareItem {
  const NetworkShareItem({
    required this.section,
    required this.name,
    required this.path,
    this.users = '',
    this.readOnly = false,
    this.guestOk = true,
    this.browseable = true,
    this.createMask = '0666',
    this.dirMask = '0777',
    this.inheritOwner = false,
    this.forceRoot = false,
  });

  final String section;
  final String name;
  final String path;
  final String users;
  final bool readOnly;
  final bool guestOk;
  final bool browseable;
  final String createMask;
  final String dirMask;
  final bool inheritOwner;
  final bool forceRoot;

  NetworkShareItem copyWith({
    String? section,
    String? name,
    String? path,
    String? users,
    bool? readOnly,
    bool? guestOk,
    bool? browseable,
    String? createMask,
    String? dirMask,
    bool? inheritOwner,
    bool? forceRoot,
  }) {
    return NetworkShareItem(
      section: section ?? this.section,
      name: name ?? this.name,
      path: path ?? this.path,
      users: users ?? this.users,
      readOnly: readOnly ?? this.readOnly,
      guestOk: guestOk ?? this.guestOk,
      browseable: browseable ?? this.browseable,
      createMask: createMask ?? this.createMask,
      dirMask: dirMask ?? this.dirMask,
      inheritOwner: inheritOwner ?? this.inheritOwner,
      forceRoot: forceRoot ?? this.forceRoot,
    );
  }

  Map<String, dynamic> toJson() => {
    'section': section,
    'name': name,
    'path': path,
    'users': users,
    'readOnly': readOnly,
    'guestOk': guestOk,
    'browseable': browseable,
    'createMask': createMask,
    'dirMask': dirMask,
    'inheritOwner': inheritOwner,
    'forceRoot': forceRoot,
  };

  factory NetworkShareItem.fromJson(Map<String, dynamic> json) =>
      NetworkShareItem(
        section: asStr(json['section']) ?? '',
        name: asStr(json['name']) ?? '',
        path: asStr(json['path']) ?? '',
        users: asStr(json['users']) ?? '',
        readOnly: asBool(json['readOnly']),
        guestOk: asBool(json['guestOk'], fallback: true),
        browseable: asBool(json['browseable'], fallback: true),
        createMask: asStr(json['createMask']) ?? '0666',
        dirMask: asStr(json['dirMask']) ?? '0777',
        inheritOwner: asBool(json['inheritOwner']),
        forceRoot: asBool(json['forceRoot']),
      );
}

class NetworkShareState {
  const NetworkShareState({
    this.backend = NetworkShareBackend.none,
    this.installed = false,
    this.running = false,
    this.enabled = false,
    this.globalSection = '',
    this.workgroup = 'WORKGROUP',
    this.description = '',
    this.interfaceName = 'lan',
    this.allowLegacyProtocols = false,
    this.shares = const [],
  });

  final NetworkShareBackend backend;
  final bool installed;
  final bool running;
  final bool enabled;
  final String globalSection;
  final String workgroup;
  final String description;
  final String interfaceName;
  final bool allowLegacyProtocols;
  final List<NetworkShareItem> shares;

  Map<String, dynamic> toJson() => {
    'backend': backend.uciConfig,
    'installed': installed,
    'running': running,
    'enabled': enabled,
    'globalSection': globalSection,
    'workgroup': workgroup,
    'description': description,
    'interfaceName': interfaceName,
    'allowLegacyProtocols': allowLegacyProtocols,
    'shares': [for (final s in shares) s.toJson()],
  };

  factory NetworkShareState.fromJson(Map<String, dynamic> json) {
    final backendKey = asStr(json['backend']) ?? '';
    final backend = NetworkShareBackend.values.firstWhere(
      (b) => b.uciConfig == backendKey,
      orElse: () => NetworkShareBackend.none,
    );
    return NetworkShareState(
      backend: backend,
      installed: asBool(json['installed']),
      running: asBool(json['running']),
      enabled: asBool(json['enabled']),
      globalSection: asStr(json['globalSection']) ?? '',
      workgroup: asStr(json['workgroup']) ?? 'WORKGROUP',
      description: asStr(json['description']) ?? '',
      interfaceName: asStr(json['interfaceName']) ?? 'lan',
      allowLegacyProtocols: asBool(json['allowLegacyProtocols']),
      shares: [
        for (final item in asList(json['shares']))
          NetworkShareItem.fromJson(asMap(item)),
      ],
    );
  }
}

enum ClientSortMode {
  rate('速率'),
  traffic('流量'),
  active('活跃'),
  name('名称'),
  signal('信号'),
  ip('IP');

  const ClientSortMode(this._label);
  final String _label;
  String get label => tr(_label);
}

/// Customizable FlClash-style Home Dashboard cards (add / remove / drag-reorder).
enum DashboardCardId {
  hero('hero', '路由器概览', false),
  traffic('traffic', '网络流量', false),
  clients('clients', '在线终端', true),
  connections('connections', '实时连接', true),
  wireless('wireless', '无线网络', true),
  natUpnp('natUpnp', 'NAT / UPnP', true),
  wan('wan', '上网与接口', false),
  systemLoad('systemLoad', '系统负载', false),
  ports('ports', '网口与加速', false),
  openclash('openclash', 'OpenClash', false),
  passwall('passwall', 'PassWall', false),
  homeproxy('homeproxy', 'HomeProxy', false),
  nikki('nikki', 'Nikki', false),
  momo('momo', 'OpenWrt MoMo', false);

  const DashboardCardId(this.key, this._label, this.isHalf);
  final String key;
  final String _label;
  String get label => tr(_label);
  final bool isHalf;

  bool get needsApps => switch (this) {
    openclash || passwall || homeproxy || nikki || momo => true,
    _ => false,
  };

  static const List<DashboardCardId> defaultOrder = [
    hero,
    traffic,
    clients,
    connections,
    wireless,
    natUpnp,
    ports,
    wan,
    systemLoad,
  ];

  static DashboardCardId? fromKey(String raw) {
    for (final id in values) {
      if (id.key == raw) return id;
    }
    return null;
  }
}

enum SshAuthMode {
  password('password', '密码登录'),
  privateKey('private_key', '私钥登录');

  const SshAuthMode(this.key, this._label);
  final String key;
  final String _label;
  String get label => tr(_label);

  static SshAuthMode fromKey(String? value) {
    for (final mode in values) {
      if (mode.key == value) return mode;
    }
    return SshAuthMode.password;
  }
}

class RouterProfile {
  const RouterProfile({
    required this.id,
    required this.name,
    required this.host,
    this.port = 80,
    this.useHttps = false,
    this.sshPort = 22,
    this.username = 'root',
    this.password = '',
    this.sshAuthMode = SshAuthMode.password,
    this.sshPrivateKey = '',
    this.sshPassphrase = '',
    this.logoKey = 'router',
    this.colorArgb = 0xFF4C7BFF,
    this.routerModel = '',
    this.tlsCertSha256 = '',
    this.sshHostKeySha256 = '',
    this.isDemo = false,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final bool useHttps;
  final int sshPort;
  final String username;
  final String password;
  final SshAuthMode sshAuthMode;
  final String sshPrivateKey;
  final String sshPassphrase;
  final String logoKey;
  final int colorArgb;
  final String routerModel;
  final String tlsCertSha256;
  final String sshHostKeySha256;
  final bool isDemo;

  static int _demoIdSeq = 0;

  static RouterProfile createDemo({String? id, String name = '测试路由器'}) {
    return RouterProfile(
      id: (id != null && id.isNotEmpty)
          ? id
          : 'router_demo_${DateTime.now().microsecondsSinceEpoch}_${++_demoIdSeq}',
      name: name,
      host: 'demo.mywrt.local',
      port: 80,
      useHttps: false,
      sshPort: 22,
      username: 'root',
      password: 'demo',
      logoKey: 'flask',
      colorArgb: 0xFF10B981,
      routerModel: 'MyWRT AX6000 Pro (Demo)',
      isDemo: true,
    );
  }

  String get scheme => useHttps ? 'https' : 'http';

  String get cleanHost {
    var value = host.trim();
    if (value.startsWith('https://')) {
      value = value.substring(8);
    } else if (value.startsWith('http://')) {
      value = value.substring(7);
    }
    final slash = value.indexOf('/');
    if (slash >= 0) value = value.substring(0, slash);
    return value;
  }

  /// Parses a full URL or raw host[:port] string (including bracketed or bare
  /// IPv6 addresses) into clean `(host, port, useHttps)`.
  static ({String host, int port, bool useHttps}) parseAddressUrl(
    String rawUrl,
  ) {
    var trimmed = rawUrl.trim();
    var useHttps = false;
    if (trimmed.toLowerCase().startsWith('https://')) {
      useHttps = true;
      trimmed = trimmed.substring(8);
    } else if (trimmed.toLowerCase().startsWith('http://')) {
      trimmed = trimmed.substring(7);
    }
    final slashIdx = trimmed.indexOf('/');
    if (slashIdx >= 0) trimmed = trimmed.substring(0, slashIdx);
    final probe = RouterProfile(
      id: '',
      name: '',
      host: trimmed,
      port: useHttps ? 443 : 80,
      useHttps: useHttps,
    );
    final parsed = probe.parsedHostPort;
    return (
      host: parsed.host,
      port: probe.effectivePort,
      useHttps: useHttps,
    );
  }

  /// Extracts unbracketed host and optional embedded port safely for IPv4,
  /// hostnames, bracketed IPv6 (`[2001:db8::1]:8443`), and bare IPv6 (`2001:db8::1`).
  ({String host, int? embeddedPort}) get parsedHostPort {
    final h = cleanHost;
    if (h.isEmpty) return (host: '', embeddedPort: null);
    if (h.startsWith('[')) {
      final close = h.indexOf(']');
      if (close > 1) {
        final ipv6 = h.substring(1, close);
        final rest = h.substring(close + 1);
        final p = rest.startsWith(':') ? int.tryParse(rest.substring(1)) : null;
        return (host: ipv6, embeddedPort: (p != null && p > 0 && p <= 65535) ? p : null);
      }
    }
    final firstColon = h.indexOf(':');
    final lastColon = h.lastIndexOf(':');
    if (firstColon >= 0 && firstColon == lastColon) {
      // Single colon: hostname/IPv4 + port
      final p = int.tryParse(h.substring(firstColon + 1));
      if (p != null && p > 0 && p <= 65535) {
        return (host: h.substring(0, firstColon), embeddedPort: p);
      }
    }
    // Bare IPv6 (multiple colons) or plain host/IPv4
    return (host: h, embeddedPort: null);
  }

  /// Unbracketed host suitable for `Uri(host: ...)` and `SSHSocket.connect`.
  String get sshHost => parsedHostPort.host;

  int get effectivePort {
    final embedded = parsedHostPort.embeddedPort;
    if (embedded != null) return embedded;
    if (port > 0 && port <= 65535) return port;
    return useHttps ? 443 : 80;
  }

  String get normalizedBaseUrl {
    final parsed = parsedHostPort;
    if (parsed.host.isEmpty) return '';
    final defaultPort = useHttps ? 443 : 80;
    final p = effectivePort;
    final uri = Uri(
      scheme: scheme,
      host: parsed.host,
      port: p == defaultPort ? null : p,
    );
    return uri.toString();
  }

  String get displayAddress {
    final parsed = parsedHostPort;
    if (parsed.host.isEmpty) return '-';
    final defaultPort = useHttps ? 443 : 80;
    final p = effectivePort;
    final isIpv6 = parsed.host.contains(':');
    final formattedHost = isIpv6 ? '[${parsed.host}]' : parsed.host;
    if (p != defaultPort) {
      return '$formattedHost:$p';
    }
    return formattedHost;
  }

  bool get hasPrivateKey => sshPrivateKey.trim().isNotEmpty;

  RouterProfile copyWith({
    String? id,
    String? name,
    String? host,
    int? port,
    bool? useHttps,
    int? sshPort,
    String? username,
    String? password,
    SshAuthMode? sshAuthMode,
    String? sshPrivateKey,
    String? sshPassphrase,
    String? logoKey,
    int? colorArgb,
    String? routerModel,
    String? tlsCertSha256,
    String? sshHostKeySha256,
    bool? isDemo,
  }) {
    return RouterProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      useHttps: useHttps ?? this.useHttps,
      sshPort: sshPort ?? this.sshPort,
      username: username ?? this.username,
      password: password ?? this.password,
      sshAuthMode: sshAuthMode ?? this.sshAuthMode,
      sshPrivateKey: sshPrivateKey ?? this.sshPrivateKey,
      sshPassphrase: sshPassphrase ?? this.sshPassphrase,
      logoKey: logoKey ?? this.logoKey,
      colorArgb: colorArgb ?? this.colorArgb,
      routerModel: routerModel ?? this.routerModel,
      tlsCertSha256: tlsCertSha256 ?? this.tlsCertSha256,
      sshHostKeySha256: sshHostKeySha256 ?? this.sshHostKeySha256,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = true}) => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'useHttps': useHttps,
        'sshPort': sshPort,
        'username': username,
        if (includeSecrets) 'password': password,
        'sshAuthMode': sshAuthMode.key,
        if (includeSecrets) 'sshPrivateKey': sshPrivateKey,
        if (includeSecrets) 'sshPassphrase': sshPassphrase,
        'logoKey': logoKey,
        'colorArgb': colorArgb,
        'routerModel': routerModel,
        if (tlsCertSha256.isNotEmpty) 'tlsCertSha256': tlsCertSha256,
        if (sshHostKeySha256.isNotEmpty) 'sshHostKeySha256': sshHostKeySha256,
        if (isDemo) 'isDemo': true,
      };

  factory RouterProfile.fromJson(Map<String, dynamic> json) {
    final hostRaw = (json['host'] ?? '').toString().trim();
    final useHttps = asBool(json['useHttps']) || hostRaw.startsWith('https://');
    final parsedPortRaw = asInt(json['port']);
    final validPort = (parsedPortRaw != null && parsedPortRaw >= 1 && parsedPortRaw <= 65535)
        ? parsedPortRaw
        : (useHttps ? 443 : 80);
    final parsedSshPortRaw = asInt(json['sshPort']);
    final validSshPort =
        (parsedSshPortRaw != null && parsedSshPortRaw >= 1 && parsedSshPortRaw <= 65535)
            ? parsedSshPortRaw
            : 22;
    final parsedColor = asInt(json['colorArgb']) ?? 0xFF4C7BFF;
    return RouterProfile(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      host: hostRaw,
      port: validPort,
      useHttps: useHttps,
      sshPort: validSshPort,
      username: (json['username'] ?? 'root').toString(),
      password: (json['password'] ?? '').toString(),
      sshAuthMode: SshAuthMode.fromKey(json['sshAuthMode']?.toString()),
      sshPrivateKey: (json['sshPrivateKey'] ?? '').toString(),
      sshPassphrase: (json['sshPassphrase'] ?? '').toString(),
      logoKey: (json['logoKey'] ?? 'router').toString(),
      colorArgb: parsedColor,
      routerModel: (json['routerModel'] ?? '').toString(),
      tlsCertSha256: (json['tlsCertSha256'] ?? '').toString().trim().toLowerCase(),
      sshHostKeySha256: (json['sshHostKeySha256'] ?? '').toString().trim().toLowerCase(),
      isDemo: asBool(json['isDemo']),
    );
  }
}

class RouterConnectionTestResult {
  const RouterConnectionTestResult({
    required this.ubusOk,
    required this.ubusMessage,
    this.ubusLatencyMs,
    this.sshOk = false,
    this.sshMessage = '',
    this.sshLatencyMs,
  });

  final bool ubusOk;
  final String ubusMessage;
  final int? ubusLatencyMs;
  final bool sshOk;
  final String sshMessage;
  final int? sshLatencyMs;

  bool get hasSshResult => sshMessage.isNotEmpty;
  bool get allOk => ubusOk && (!hasSshResult || sshOk);
}

class RealtimeSeriesPoint {
  const RealtimeSeriesPoint({
    required this.timestamp,
    required this.values,
  });

  final double timestamp;
  final List<double> values;

  double valueAt(int index) =>
      index >= 0 && index < values.length ? values[index] : 0;
}

class RealtimeStatsSnapshot {
  const RealtimeStatsSnapshot({
    this.loadPoints = const [],
    this.selectedInterface = 'br-lan',
    this.availableInterfaces = const [],
    this.interfacePoints = const [],
    this.selectedWirelessDevice = '',
    this.availableWirelessDevices = const [],
    this.wirelessPoints = const [],
    this.conntrackPoints = const [],
    this.conntrackLimit = 65536,
  });

  final List<RealtimeSeriesPoint> loadPoints;
  final String selectedInterface;
  final List<String> availableInterfaces;
  final List<RealtimeSeriesPoint> interfacePoints;
  final String selectedWirelessDevice;
  final List<String> availableWirelessDevices;
  final List<RealtimeSeriesPoint> wirelessPoints;
  final List<RealtimeSeriesPoint> conntrackPoints;
  final int conntrackLimit;
}

enum PackageBackend {
  apk('apk', 'APK'),
  opkg('opkg', 'OPKG'),
  unknown('unknown', '未知');

  const PackageBackend(this.key, this.label);
  final String key;
  final String label;
}

class RouterPackage {
  const RouterPackage({
    required this.name,
    required this.version,
    this.availableVersion,
    this.sizeBytes = 0,
    this.description = '',
    this.installed = false,
    this.upgradable = false,
  });

  final String name;
  final String version;
  final String? availableVersion;
  final int sizeBytes;
  final String description;
  final bool installed;
  final bool upgradable;

  RouterPackage copyWith({
    String? name,
    String? version,
    String? availableVersion,
    int? sizeBytes,
    String? description,
    bool? installed,
    bool? upgradable,
  }) {
    return RouterPackage(
      name: name ?? this.name,
      version: version ?? this.version,
      availableVersion: availableVersion ?? this.availableVersion,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      description: description ?? this.description,
      installed: installed ?? this.installed,
      upgradable: upgradable ?? this.upgradable,
    );
  }
}

class PackageMountPoint {
  const PackageMountPoint({
    required this.mount,
    required this.device,
    required this.sizeBytes,
    required this.freeBytes,
  });

  final String mount;
  final String device;
  final int sizeBytes;
  final int freeBytes;

  double get usedRatio {
    if (sizeBytes <= 0) return 0;
    return ((sizeBytes - freeBytes) / sizeBytes).clamp(0.0, 1.0);
  }
}

class PackageFeedsData {
  const PackageFeedsData({
    required this.backend,
    this.distFeeds = '',
    this.customFeeds = '',
    this.mounts = const [],
  });

  final PackageBackend backend;
  final String distFeeds;
  final String customFeeds;
  final List<PackageMountPoint> mounts;
}

class FirewallDefaults {
  const FirewallDefaults({
    this.section = '',
    this.synFlood = true,
    this.dropInvalid = false,
    this.input = 'ACCEPT',
    this.output = 'ACCEPT',
    this.forward = 'REJECT',
    this.flowOffloading = false,
    this.flowOffloadingHw = false,
  });

  final String section;
  final bool synFlood;
  final bool dropInvalid;
  final String input;
  final String output;
  final String forward;
  final bool flowOffloading;
  final bool flowOffloadingHw;

  FirewallDefaults copyWith({
    String? section,
    bool? synFlood,
    bool? dropInvalid,
    String? input,
    String? output,
    String? forward,
    bool? flowOffloading,
    bool? flowOffloadingHw,
  }) {
    return FirewallDefaults(
      section: section ?? this.section,
      synFlood: synFlood ?? this.synFlood,
      dropInvalid: dropInvalid ?? this.dropInvalid,
      input: input ?? this.input,
      output: output ?? this.output,
      forward: forward ?? this.forward,
      flowOffloading: flowOffloading ?? this.flowOffloading,
      flowOffloadingHw: flowOffloadingHw ?? this.flowOffloadingHw,
    );
  }
}

class FirewallZone {
  const FirewallZone({
    required this.section,
    required this.name,
    this.input = 'ACCEPT',
    this.output = 'ACCEPT',
    this.forward = 'REJECT',
    this.masq = false,
    this.mtuFix = false,
    this.networks = const [],
  });

  final String section;
  final String name;
  final String input;
  final String output;
  final String forward;
  final bool masq;
  final bool mtuFix;
  final List<String> networks;

  FirewallZone copyWith({
    String? section,
    String? name,
    String? input,
    String? output,
    String? forward,
    bool? masq,
    bool? mtuFix,
    List<String>? networks,
  }) {
    return FirewallZone(
      section: section ?? this.section,
      name: name ?? this.name,
      input: input ?? this.input,
      output: output ?? this.output,
      forward: forward ?? this.forward,
      masq: masq ?? this.masq,
      mtuFix: mtuFix ?? this.mtuFix,
      networks: networks ?? this.networks,
    );
  }
}

class FirewallForwarding {
  const FirewallForwarding({
    required this.section,
    required this.src,
    required this.dest,
    this.enabled = true,
  });

  final String section;
  final String src;
  final String dest;
  final bool enabled;
}

class FirewallRedirect {
  const FirewallRedirect({
    required this.section,
    this.name = '',
    this.target = 'DNAT',
    this.src = 'wan',
    this.dest = 'lan',
    this.proto = 'tcp udp',
    this.srcDport = '',
    this.destIp = '',
    this.destPort = '',
    this.enabled = true,
    this.reflection = true,
  });

  final String section;
  final String name;
  final String target;
  final String src;
  final String dest;
  final String proto;
  final String srcDport;
  final String destIp;
  final String destPort;
  final bool enabled;
  final bool reflection;

  FirewallRedirect copyWith({
    String? section,
    String? name,
    String? target,
    String? src,
    String? dest,
    String? proto,
    String? srcDport,
    String? destIp,
    String? destPort,
    bool? enabled,
    bool? reflection,
  }) {
    return FirewallRedirect(
      section: section ?? this.section,
      name: name ?? this.name,
      target: target ?? this.target,
      src: src ?? this.src,
      dest: dest ?? this.dest,
      proto: proto ?? this.proto,
      srcDport: srcDport ?? this.srcDport,
      destIp: destIp ?? this.destIp,
      destPort: destPort ?? this.destPort,
      enabled: enabled ?? this.enabled,
      reflection: reflection ?? this.reflection,
    );
  }
}

class FirewallRule {
  const FirewallRule({
    required this.section,
    this.name = '',
    this.src = 'wan',
    this.dest = '',
    this.proto = 'tcp udp',
    this.srcPort = '',
    this.destPort = '',
    this.target = 'ACCEPT',
    this.family = '',
    this.enabled = true,
  });

  final String section;
  final String name;
  final String src;
  final String dest;
  final String proto;
  final String srcPort;
  final String destPort;
  final String target;
  final String family;
  final bool enabled;

  FirewallRule copyWith({
    String? section,
    String? name,
    String? src,
    String? dest,
    String? proto,
    String? srcPort,
    String? destPort,
    String? target,
    String? family,
    bool? enabled,
  }) {
    return FirewallRule(
      section: section ?? this.section,
      name: name ?? this.name,
      src: src ?? this.src,
      dest: dest ?? this.dest,
      proto: proto ?? this.proto,
      srcPort: srcPort ?? this.srcPort,
      destPort: destPort ?? this.destPort,
      target: target ?? this.target,
      family: family ?? this.family,
      enabled: enabled ?? this.enabled,
    );
  }
}

class FirewallNatRule {
  const FirewallNatRule({
    required this.section,
    this.name = '',
    this.src = 'wan',
    this.proto = 'all',
    this.srcIp = '',
    this.destIp = '',
    this.target = 'MASQUERADE',
    this.snatIp = '',
    this.snatPort = '',
    this.enabled = true,
  });

  final String section;
  final String name;
  final String src;
  final String proto;
  final String srcIp;
  final String destIp;
  final String target;
  final String snatIp;
  final String snatPort;
  final bool enabled;

  FirewallNatRule copyWith({
    String? section,
    String? name,
    String? src,
    String? proto,
    String? srcIp,
    String? destIp,
    String? target,
    String? snatIp,
    String? snatPort,
    bool? enabled,
  }) {
    return FirewallNatRule(
      section: section ?? this.section,
      name: name ?? this.name,
      src: src ?? this.src,
      proto: proto ?? this.proto,
      srcIp: srcIp ?? this.srcIp,
      destIp: destIp ?? this.destIp,
      target: target ?? this.target,
      snatIp: snatIp ?? this.snatIp,
      snatPort: snatPort ?? this.snatPort,
      enabled: enabled ?? this.enabled,
    );
  }
}

class FirewallState {
  const FirewallState({
    this.defaults = const FirewallDefaults(),
    this.zones = const [],
    this.forwardings = const [],
    this.redirects = const [],
    this.rules = const [],
    this.nats = const [],
    this.availableNetworks = const [],
  });

  final FirewallDefaults defaults;
  final List<FirewallZone> zones;
  final List<FirewallForwarding> forwardings;
  final List<FirewallRedirect> redirects;
  final List<FirewallRule> rules;
  final List<FirewallNatRule> nats;
  final List<String> availableNetworks;
}

enum AutorebootSchema {
  schedule,
  login;

  String get sectionType => this == schedule ? 'schedule' : 'login';
  String get enableOption => this == schedule ? 'enabled' : 'enable';
  String get everyDayWeek => this == schedule ? '*' : '7';
}

class AutorebootRule {
  const AutorebootRule({
    required this.section,
    this.enabled = true,
    this.week = '*',
    this.hour = 4,
    this.minute = 0,
    this.month = '*',
    this.day = '*',
    this.sectionType = 'schedule',
  });

  final String section;
  final bool enabled;

  /// Canonical cron weekday: `'*'` = 每天, `'1'..'6'` = 周一..周六, `'0'` = 周日,
  /// or a custom cron expression preserved from UCI (e.g. `'1,4'`, `'1-5'`).
  final String week;
  final int hour;
  final int minute;
  final String month;
  final String day;
  final String sectionType;

  static String normalizeWeek(
    dynamic raw, {
    required AutorebootSchema schema,
  }) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty || s == '*') return '*';
    if (s == '7') {
      return schema == AutorebootSchema.login ? '*' : '0';
    }
    return s;
  }

  String uciWeekValue(AutorebootSchema schema) {
    final w = week.trim();
    if (w.isEmpty || w == '*') {
      return schema.everyDayWeek;
    }
    if (schema == AutorebootSchema.schedule && w == '7') {
      return '0';
    }
    return w;
  }

  String get weekLabel => switch (week.trim()) {
    '' || '*' => '每天',
    '1' => '周一',
    '2' => '周二',
    '3' => '周三',
    '4' => '周四',
    '5' => '周五',
    '6' => '周六',
    '0' || '7' => '周日',
    final custom => '周 $custom',
  };

  String get timeText =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String get dateConstraintText {
    final m = month.trim();
    final d = day.trim();
    final hasM = m.isNotEmpty && m != '*';
    final hasD = d.isNotEmpty && d != '*';
    if (!hasM && !hasD) return '';
    if (hasM && hasD) return '$m月$d日';
    if (hasM) return '仅$m月';
    return '每月$d日';
  }

  AutorebootRule copyWith({
    String? section,
    bool? enabled,
    String? week,
    int? hour,
    int? minute,
    String? month,
    String? day,
    String? sectionType,
  }) {
    return AutorebootRule(
      section: section ?? this.section,
      enabled: enabled ?? this.enabled,
      week: week ?? this.week,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      month: month ?? this.month,
      day: day ?? this.day,
      sectionType: sectionType ?? this.sectionType,
    );
  }
}

class ScheduledRebootState {
  const ScheduledRebootState({
    this.hasAutoreboot = false,
    this.schema = AutorebootSchema.schedule,
    this.rules = const [],
    this.crontabText = '',
    this.cronRunning = false,
  });

  final bool hasAutoreboot;
  final AutorebootSchema schema;
  final List<AutorebootRule> rules;
  final String crontabText;
  final bool cronRunning;
}

class SystemLedInfo {
  const SystemLedInfo({
    required this.name,
    this.active = 0,
    this.maxBrightness = 1,
    this.trigger = 'none',
  });

  final String name;
  final int active;
  final int maxBrightness;
  final String trigger;
}

class SystemSettingsData {
  const SystemSettingsData({
    this.section = '',
    this.hostname = '',
    this.description = '',
    this.notes = '',
    this.timezone = 'CST-8',
    this.zonename = 'Asia/Shanghai',
    this.localUnixTime = 0,
    this.routerLocalTime,
    this.availableZonenames = const [
      'UTC',
      'Asia/Shanghai',
      'Asia/Tokyo',
      'Asia/Hong_Kong',
      'Asia/Taipei',
      'Asia/Singapore',
      'America/New_York',
      'America/Los_Angeles',
      'Europe/London',
    ],
    this.conLogLevel = 7,
    this.cronLogLevel = 5,
    this.logSizeKiB = 64,
    this.logRemote = false,
    this.logIp = '',
    this.logPort = 514,
    this.ntpEnabled = true,
    this.ntpServe = false,
    this.ntpServers = const [],
    this.leds = const [],
    this.hasZram = false,
    this.zramSizeMb = 0,
    this.zramCompAlgo = 'lz4',
  });

  final String section;
  final String hostname;
  final String description;
  final String notes;
  final String timezone;
  final String zonename;
  final int localUnixTime;
  final String? routerLocalTime;
  final List<String> availableZonenames;
  final int conLogLevel;
  final int cronLogLevel;
  final int logSizeKiB;
  final bool logRemote;
  final String logIp;
  final int logPort;
  final bool ntpEnabled;
  final bool ntpServe;
  final List<String> ntpServers;
  final List<SystemLedInfo> leds;
  final bool hasZram;
  final int zramSizeMb;
  final String zramCompAlgo;

  SystemSettingsData copyWith({
    String? section,
    String? hostname,
    String? description,
    String? notes,
    String? timezone,
    String? zonename,
    int? localUnixTime,
    String? routerLocalTime,
    List<String>? availableZonenames,
    int? conLogLevel,
    int? cronLogLevel,
    int? logSizeKiB,
    bool? logRemote,
    String? logIp,
    int? logPort,
    bool? ntpEnabled,
    bool? ntpServe,
    List<String>? ntpServers,
    List<SystemLedInfo>? leds,
    bool? hasZram,
    int? zramSizeMb,
    String? zramCompAlgo,
  }) {
    return SystemSettingsData(
      section: section ?? this.section,
      hostname: hostname ?? this.hostname,
      description: description ?? this.description,
      notes: notes ?? this.notes,
      timezone: timezone ?? this.timezone,
      zonename: zonename ?? this.zonename,
      localUnixTime: localUnixTime ?? this.localUnixTime,
      routerLocalTime: routerLocalTime ?? this.routerLocalTime,
      availableZonenames: availableZonenames ?? this.availableZonenames,
      conLogLevel: conLogLevel ?? this.conLogLevel,
      cronLogLevel: cronLogLevel ?? this.cronLogLevel,
      logSizeKiB: logSizeKiB ?? this.logSizeKiB,
      logRemote: logRemote ?? this.logRemote,
      logIp: logIp ?? this.logIp,
      logPort: logPort ?? this.logPort,
      ntpEnabled: ntpEnabled ?? this.ntpEnabled,
      ntpServe: ntpServe ?? this.ntpServe,
      ntpServers: ntpServers ?? this.ntpServers,
      leds: leds ?? this.leds,
      hasZram: hasZram ?? this.hasZram,
      zramSizeMb: zramSizeMb ?? this.zramSizeMb,
      zramCompAlgo: zramCompAlgo ?? this.zramCompAlgo,
    );
  }
}

class DropbearInstance {
  const DropbearInstance({
    required this.section,
    this.enabled = true,
    this.interfaceName = '',
    this.port = 22,
    this.passwordAuth = true,
    this.rootPasswordAuth = true,
    this.gatewayPorts = false,
  });

  final String section;
  final bool enabled;
  final String interfaceName;
  final int port;
  final bool passwordAuth;
  final bool rootPasswordAuth;
  final bool gatewayPorts;

  DropbearInstance copyWith({
    String? section,
    bool? enabled,
    String? interfaceName,
    int? port,
    bool? passwordAuth,
    bool? rootPasswordAuth,
    bool? gatewayPorts,
  }) {
    return DropbearInstance(
      section: section ?? this.section,
      enabled: enabled ?? this.enabled,
      interfaceName: interfaceName ?? this.interfaceName,
      port: port ?? this.port,
      passwordAuth: passwordAuth ?? this.passwordAuth,
      rootPasswordAuth: rootPasswordAuth ?? this.rootPasswordAuth,
      gatewayPorts: gatewayPorts ?? this.gatewayPorts,
    );
  }
}

class AdminSettingsData {
  const AdminSettingsData({
    this.dropbearInstances = const [],
    this.authorizedKeysText = '',
    this.availableInterfaces = const [],
  });

  final List<DropbearInstance> dropbearInstances;
  final String authorizedKeysText;
  final List<String> availableInterfaces;

  List<String> get authorizedKeys => authorizedKeysText
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

class SysupgradeFileListResult {
  const SysupgradeFileListResult({
    this.files = const [],
    this.keepConfigText = '',
  });

  final List<String> files;
  final String keepConfigText;
}

class FirmwareValidationResult {
  const FirmwareValidationResult({
    this.valid = false,
    this.forceable = false,
    this.allowBackup = true,
    this.boardMatch = false,
    this.sha256 = '',
    this.sizeBytes = 0,
    this.message = '',
  });

  final bool valid;
  final bool forceable;
  final bool allowBackup;
  final bool boardMatch;
  final String sha256;
  final int sizeBytes;
  final String message;
}

/// Process identity for HomeProxy is independent of its rc/init service state.
class HomeProxyProcessStatus {
  const HomeProxyProcessStatus({
    this.known = false,
    this.clientRunning = false,
    this.serverRunning = false,
    this.auxiliaryRunning = false,
  });

  final bool known;
  final bool clientRunning;
  final bool serverRunning;
  final bool auxiliaryRunning;

  factory HomeProxyProcessStatus.fromServiceList(Map<String, dynamic> response) {
    if (!response.containsKey('homeproxy')) {
      return HomeProxyProcessStatus(known: response.isEmpty);
    }
    final service = response['homeproxy'];
    if (service is! Map ||
        (service['instances'] != null && service['instances'] is! Map)) {
      return const HomeProxyProcessStatus();
    }
    final instances = asMap(service['instances']);
    bool? running(String name) {
      if (!instances.containsKey(name)) return false;
      final raw = instances[name];
      if (raw is! Map || !raw.containsKey('running')) return null;
      final value = raw['running'];
      if (value is bool) return value;
      if (value == 0 || value == '0' || value == 'false') return false;
      if (value == 1 || value == '1' || value == 'true') return true;
      return null;
    }
    final client = running('sing-box-c');
    final server = running('sing-box-s');
    return HomeProxyProcessStatus(
      known: client != null && server != null,
      clientRunning: client ?? false,
      serverRunning: server ?? false,
      auxiliaryRunning: instances.keys.any((name) =>
          name != 'sing-box-c' && name != 'sing-box-s' && running(name) == true),
    );
  }
}

class RouterService {
  final String name;
  final bool enabled;
  final bool running;
  final bool statusKnown;
  final int startPriority;
  final HomeProxyProcessStatus? homeProxyStatus;

  const RouterService({
    required this.name,
    required this.enabled,
    required this.running,
    this.statusKnown = true,
    this.startPriority = 999,
    this.homeProxyStatus,
  });

  String get statusDescription {
    final hp = homeProxyStatus;
    if (name != 'homeproxy') {
      return !statusKnown ? tr("状态未知") : running ? tr("运行中") : tr("已停止");
    }
    final labels = <String>[];
    if (hp == null || !hp.known) {
      labels.add(tr("内核状态未知"));
    } else if (hp.clientRunning) {
      labels.add(tr("客户端内核运行中"));
      if (hp.serverRunning) labels.add(tr("服务端内核运行中"));
    } else if (hp.serverRunning) {
      labels.add(tr("客户端内核已停止"));
      labels.add(tr("服务端内核运行中"));
    } else {
      labels.add(tr("内核已停止"));
    }
    if (hp?.auxiliaryRunning == true) {
      labels.add(tr("辅助服务运行中"));
    } else if (running && (hp == null || !hp.known ||
        (!hp.clientRunning && !hp.serverRunning))) {
      labels.add(tr("初始化服务运行中"));
    }
    return labels.join(' · ');
  }
}

class SyslogEntry {
  final String text;
  final int? timestamp;
  final String? facility;
  final String? priority;

  const SyslogEntry({
    required this.text,
    this.timestamp,
    this.facility,
    this.priority,
  });
}

class ClientDisplayItem {
  final ClientInfo client;
  final double rxRate;
  final double txRate;
  final ByteTotals periodTotals;
  final ByteTotals todayTotals;
  final List<RatePair> liveHistory;
  final List<ByteTotals> daily7;

  const ClientDisplayItem({
    required this.client,
    this.rxRate = 0,
    this.txRate = 0,
    this.periodTotals = ByteTotals.zero,
    this.todayTotals = ByteTotals.zero,
    this.liveHistory = const [],
    this.daily7 = const [],
  });

  double get totalRate => rxRate + txRate;
}
