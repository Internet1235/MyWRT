import 'models.dart';
import 'package:maofan_router/ui/language.dart';

/// MaoFan v1.1.0 formatting & classification utilities (ported cleanly from core.js).
abstract final class FormatUtils {
  /// Match MaoFan static_ip.uc's single DNS label, or optional empty name.
  static bool isValidDhcpHostname(String name) =>
      name.isEmpty ||
      (name.length <= 63 &&
          RegExp(r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$')
                  .stringMatch(name) ==
              name);

  /// Existing binding names (including empty or invalid legacy values) are
  /// authoritative. Only a new binding may suggest a valid observed hostname.
  static String staticIpHostname(ClientInfo client, StaticIpBinding? binding) {
    if (binding?.bound == true) return binding!.name;
    final hostname = client.hostname.trim();
    return isValidDhcpHostname(hostname) ? hostname : '';
  }

  static String formatRate(double? bytesPerSec) {
    if (bytesPerSec == null || !bytesPerSec.isFinite || bytesPerSec < 0) {
      return '--';
    }
    if (bytesPerSec < 1024) {
      return '${bytesPerSec.round()} B/s';
    }
    if (bytesPerSec < 1024 * 1024) {
      final kb = bytesPerSec / 1024;
      return '${kb >= 100 ? kb.toStringAsFixed(0) : kb.toStringAsFixed(1)} KB/s';
    }
    if (bytesPerSec < 1024 * 1024 * 1024) {
      final mb = bytesPerSec / (1024 * 1024);
      return '${mb >= 100 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(mb >= 10 ? 1 : 2)} MB/s';
    }
    return '${(bytesPerSec / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB/s';
  }

  /// Splits rate into (value, unit) for FlClash-style large tabular counters.
  static ({String value, String unit}) splitRate(double? bytesPerSec) {
    if (bytesPerSec == null || !bytesPerSec.isFinite || bytesPerSec < 0) {
      return (value: '0', unit: 'B/s');
    }
    if (bytesPerSec < 1024) {
      return (value: '${bytesPerSec.round()}', unit: 'B/s');
    }
    if (bytesPerSec < 1024 * 1024) {
      final kb = bytesPerSec / 1024;
      return (
        value: kb >= 100 ? kb.toStringAsFixed(0) : kb.toStringAsFixed(1),
        unit: 'KB/s',
      );
    }
    if (bytesPerSec < 1024 * 1024 * 1024) {
      final mb = bytesPerSec / (1024 * 1024);
      return (
        value: mb >= 100
            ? mb.toStringAsFixed(0)
            : mb.toStringAsFixed(mb >= 10 ? 1 : 2),
        unit: 'MB/s',
      );
    }
    return (
      value: (bytesPerSec / (1024 * 1024 * 1024)).toStringAsFixed(2),
      unit: 'GB/s',
    );
  }

  static String formatBytes(num? bytes) {
    if (bytes == null || !bytes.isFinite || bytes < 0) return '--';
    final b = bytes.toDouble();
    if (b < 1024) return '${b.round()} B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    if (b < 1024 * 1024 * 1024) {
      final mb = b / (1024 * 1024);
      return '${mb >= 100 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(1)} MB';
    }
    if (b < 1024.0 * 1024 * 1024 * 1024) {
      final gb = b / (1024 * 1024 * 1024);
      return '${gb >= 100 ? gb.toStringAsFixed(0) : gb.toStringAsFixed(2)} GB';
    }
    return '${(b / (1024.0 * 1024 * 1024 * 1024)).toStringAsFixed(2)} TB';
  }

  static String formatCompactCount(num? value) {
    if (value == null || !value.isFinite || value < 0) return '--';
    final v = value.toDouble();
    if (v < 1000) return '${v.round()}';
    if (v < 1000000) {
      final k = v / 1000;
      return '${k >= 100 ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}K';
    }
    if (v < 1000000000) {
      final m = v / 1000000;
      return '${m >= 100 ? m.toStringAsFixed(0) : m.toStringAsFixed(1)}M';
    }
    return '${(v / 1000000000).toStringAsFixed(2)}B';
  }

  static String formatUptime(int? seconds) {
    if (seconds == null || seconds < 0) return '--';
    final d = seconds ~/ 86400;
    final h = (seconds % 86400) ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (d > 0) return tr("{0} 天 {1} 时 {2} 分", [d, h, m]);
    if (h > 0) return tr("{0} 时 {1} 分", [h, m]);
    if (m > 0) return tr("{0} 分钟", [m]);
    return tr("{0} 秒", [seconds]);
  }

  static String formatUptimeCompact(int? seconds) {
    if (seconds == null || seconds < 0) return '--';
    final d = seconds ~/ 86400;
    final h = (seconds % 86400) ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (d > 0) return tr("{0}天 {1}时", [d, h]);
    if (h > 0) return tr("{0}时 {1}分", [h, m]);
    if (m > 0) return tr("{0}分", [m]);
    return tr("{0}秒", [seconds]);
  }

  /// Numeric IPv4 comparator so 10.0.0.2 comes before 10.0.0.10.
  static int compareIp(String? a, String? b) {
    final sa = (a ?? '').split('/').first.trim();
    final sb = (b ?? '').split('/').first.trim();
    if (sa == sb) return 0;
    if (sa.isEmpty) return 1;
    if (sb.isEmpty) return -1;
    final pa = sa.split('.');
    final pb = sb.split('.');
    if (pa.length == 4 && pb.length == 4) {
      for (var i = 0; i < 4; i++) {
        final na = int.tryParse(pa[i]) ?? -1;
        final nb = int.tryParse(pb[i]) ?? -1;
        if (na != nb) return na.compareTo(nb);
      }
      return 0;
    }
    return sa.compareTo(sb);
  }

  static String formatLastSeen(int? epochSec, int nowSec) {
    if (epochSec == null || epochSec <= 0) return tr("未知时间");
    final diff = nowSec - epochSec;
    if (diff < 60) return tr("刚刚离线");
    if (diff < 3600) return tr("{0} 分钟前", [diff ~/ 60]);
    if (diff < 86400) return tr("{0} 小时前", [diff ~/ 3600]);
    return tr("{0} 天前", [diff ~/ 86400]);
  }

  static String formatClockTime(int? epochSec) {
    if (epochSec == null || epochSec <= 0) return '--:--:--';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.hour)}:${p(dt.minute)}:${p(dt.second)}';
  }

  static bool isPublicIpv4(String? ip) {
    if (ip == null) return false;
    final parts = ip.trim().split('.');
    if (parts.length != 4) return false;
    final nums = <int>[];
    for (final part in parts) {
      final v = int.tryParse(part);
      if (v == null || v < 0 || v > 255) return false;
      nums.add(v);
    }
    final a = nums[0], b = nums[1];
    if (a == 10 || a == 127 || a == 0) return false;
    if (a == 100 && b >= 64 && b <= 127) return false; // CGNAT
    if (a == 169 && b == 254) return false; // link-local
    if (a == 172 && b >= 16 && b <= 31) return false;
    if (a == 192 && b == 168) return false;
    if (a >= 224) return false;
    return true;
  }

  static ({String label, String tone, String desc}) describeNat(
    NatInfo? nat, {
    bool running = false,
  }) {
    if (running) {
      return (label: tr("检测中…"), tone: 'info', desc: tr("正在通过 STUN 检测 NAT 类型"));
    }
    final rawType = (nat?.type ?? '').trim().toLowerCase();
    final t = rawType.replaceAll('-', '_').replaceFirst(RegExp(r'^nat[_ ]'), 'nat');
    return switch (t) {
      'open' || 'open_internet' => (
        label: tr("公网直连"),
        tone: 'success',
        desc: tr("无 NAT 转发，公网直通"),
      ),
      'full_cone' || 'nat1' => (
        label: tr("NAT1 全锥型"),
        tone: 'success',
        desc: tr("Full Cone，P2P 与联机最佳"),
      ),
      'restricted' || 'restricted_cone' || 'nat2' => (
        label: tr("NAT2 受限锥型"),
        tone: 'info',
        desc: 'Address-Restricted Cone',
      ),
      'port_restricted' || 'port_restricted_cone' || 'nat3' => (
        label: tr("NAT3 端口受限"),
        tone: 'warning',
        desc: 'Port-Restricted Cone',
      ),
      'symmetric' || 'nat4' => (
        label: tr("NAT4 对称型"),
        tone: 'error',
        desc: tr("Symmetric NAT，P2P 打洞较难"),
      ),
      'blocked' || 'udp_blocked' => (
        label: tr("UDP 受阻"),
        tone: 'error',
        desc: tr("STUN 探测未收到 UDP 响应"),
      ),
      _ => (label: tr("未检测"), tone: 'muted', desc: tr("点击可执行 STUN 探测")),
    };
  }

  static String formatPortSpeed(PortInfo port) {
    if (!port.up) return tr("未连接");
    final s = port.speed;
    if (s == null || s <= 0) return tr("已连接");
    if (port.isUsb) {
      if (s >= 10000) return '10G';
      if (s >= 5000) return '5G';
      return '${s}M';
    }
    if (s >= 10000) return '10G';
    if (s >= 2500) return '${(s / 1000).toStringAsFixed(1)}G';
    if (s >= 1000) return '1G';
    return '${s}M';
  }

  static String formatPortSpeedFull(PortInfo port) {
    if (!port.up) return port.isUsb ? tr("空闲") : tr("未插线");
    final s = port.speed;
    if (s == null || s <= 0) return port.isUsb ? tr("已接入") : tr("已连通");
    if (s >= 10000) return '${(s / 1000).toStringAsFixed(0)} Gbps';
    if (s >= 2500) return '${(s / 1000).toStringAsFixed(1)} Gbps';
    if (s >= 1000) return '1 Gbps';
    return '$s Mbps';
  }

  static String formatDuplex(String? duplex) {
    final d = (duplex ?? '').trim().toLowerCase();
    if (d == 'full' || d == 'f') return tr("全双工");
    if (d == 'half' || d == 'h') return tr("半双工");
    return d.isEmpty ? '--' : d;
  }

  /// Visual tone for TCP congestion control algorithm (MaoFan v1.3.0:
  /// `BBR*` is green/success, `CUBIC` is neutral blue/info, others muted).
  static ({String label, String tone, bool isBbr}) describeCongestion(
    FeatureItem feat,
  ) {
    final raw = (feat.mode ?? feat.label).trim();
    final lower = raw.toLowerCase();
    final upper = raw.isEmpty ? 'CUBIC' : raw.toUpperCase();
    if (lower.startsWith('bbr')) {
      return (label: upper, tone: 'success', isBbr: true);
    }
    if (lower == 'cubic') {
      return (label: 'CUBIC', tone: 'info', isBbr: false);
    }
    return (label: upper, tone: 'muted', isBbr: false);
  }

  static String formatClientAccessFilterLabel(String filter) =>
      switch (filter) {
        'wifi' => 'Wi-Fi',
        '2.4g' => '2.4 GHz',
        '5g' => '5 GHz',
        '6g' => '6 GHz',
        'wired' => tr("有线"),
        _ => tr("全部"),
      };

  static ({String label, String tone}) describeSignal(int? dbm) {
    if (dbm == null) return (label: tr("有线"), tone: 'info');
    if (dbm >= -55) return (label: tr("极佳"), tone: 'success');
    if (dbm >= -67) return (label: tr("良好"), tone: 'success');
    if (dbm >= -75) return (label: tr("一般"), tone: 'warning');
    return (label: tr("较弱"), tone: 'error');
  }

  static double? computeCpuPercent(CpuTicks? prev, CpuTicks? curr) {
    if (prev == null || curr == null) return null;
    final dTotal = curr.total - prev.total;
    final dIdle = curr.idle - prev.idle;
    if (dTotal <= 0) return null;
    return (((dTotal - dIdle) * 100.0) / dTotal).clamp(0.0, 100.0);
  }

  static String resolveDeviceIconKey(ClientInfo c) {
    final explicit = c.icon?.trim().toLowerCase();
    if (explicit != null && explicit.isNotEmpty && explicit != 'auto') {
      return explicit;
    }
    final hay = '${c.name} ${c.hostname}'.toLowerCase();
    if (RegExp(r'apple-?tv|tv|sony|lg|hisense(?!-?ac)|tcl|mi-?box|chromecast|shield|projector').hasMatch(hay)) {
      return 'tv';
    }
    if (RegExp(r'ps5|ps4|playstation|xbox|switch|nintendo|steam|rog-?ally').hasMatch(hay)) {
      return 'game';
    }
    if (RegExp(r'camera|ipc|ezviz|tapo|imou|hikvision|dahua|cam\b').hasMatch(hay)) {
      return 'camera';
    }
    if (RegExp(r'printer|epson|canon|brother|hp-?laser|hp-?desk|hp-?envy').hasMatch(hay)) {
      return 'printer';
    }
    if (RegExp(r'gree|midea|haier|daikin|aircon|washer|fridge|hisense-?ac').hasMatch(hay)) {
      return 'ac';
    }
    if (RegExp(r'docker|proxmox|pve|qemu|esxi|lxc|k8s|ubuntu|debian|centos|alpine|vm-').hasMatch(hay)) {
      return 'docker';
    }
    if (RegExp(r'ipad|tablet|matepad|mipad|pad\b').hasMatch(hay)) {
      return 'tablet';
    }
    if (RegExp(r'iphone|pixel|xiaomi|redmi|huawei|honor|oppo|vivo|oneplus|samsung|galaxy|phone|android|mi-').hasMatch(hay)) {
      return 'phone';
    }
    if (RegExp(r'nas|synology|qnap|unraid|truenas|fnos|server').hasMatch(hay)) {
      return 'nas';
    }
    if (RegExp(r'homepod|sonos|echo|speaker|xiaoai|mi?ai|tmall|alexa').hasMatch(hay)) {
      return 'speaker';
    }
    if (RegExp(r'router|openwrt|immortalwrt|mesh|ap-|gateway|ax\d+|be\d+').hasMatch(hay)) {
      return 'router';
    }
    if (RegExp(r'esp|tuya|aqara|mijia|lumi|yeelight|plug|sensor|iot|smart|watch|band|vacuum|roborock').hasMatch(hay)) {
      return 'iot';
    }
    if (RegExp(r'desktop|imac|workstation|win-|win11|windows|\bpc\b').hasMatch(hay)) {
      return 'desktop';
    }
    if (RegExp(r'macbook|laptop|thinkpad|surface|mbp|mba|\bmac\b|book').hasMatch(hay)) {
      return 'laptop';
    }
    return 'devices';
  }

  /// All 15 built-in device icon categories synced with MaoFan v1.2.0.
  static const deviceIconChoices = <(String key, String label)>[
    ('auto', '自动识别'),
    ('phone', '手机'),
    ('laptop', '笔记本'),
    ('desktop', '台式机'),
    ('tablet', '平板'),
    ('tv', '电视'),
    ('nas', 'NAS/主机'),
    ('router', '路由/AP'),
    ('speaker', '音箱'),
    ('game', '游戏机'),
    ('camera', '摄像头'),
    ('printer', '打印机'),
    ('ac', '空调家电'),
    ('docker', '容器/VM'),
    ('iot', '智能家居'),
    ('devices', '通用设备'),
  ];

  /// Custom device access overrides synced with MaoFan v1.2.0 `device_save`.
  static const deviceAccessChoices = <(String key, String label)>[
    ('auto', '自动识别'),
    ('wired', '有线'),
    ('wifi', 'Wi-Fi'),
    ('2.4g', '2.4 GHz'),
    ('5g', '5 GHz'),
  ];

  static String formatClientAccessShort(ClientInfo c) {
    final raw = c.access.trim();
    if (raw.isEmpty || raw == '有线／待识别' || raw == '有线') return tr("有线");
    if (raw == '无线') return tr("无线");
    return raw;
  }

  static String accountingPeriodLabel(String? period) {
    if (period == null || period.isEmpty) return tr("7天");
    final days = RegExp(r'^近\s*([0-9]+)\s*天$').firstMatch(period.trim());
    return days == null ? period : tr("近{0}天", [days[1]]);
  }

  static String deviceCategoryLabel(String key) {
    for (final item in deviceIconChoices) {
      if (item.$1 == key) return tr(item.$2);
    }
    return tr("通用设备");
  }

  static String normalizeBaseUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return 'http://10.0.0.1';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'http://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('/ubus')) {
      s = s.substring(0, s.length - 5);
    }
    return s;
  }
}
