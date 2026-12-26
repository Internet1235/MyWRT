part of 'ubus_client.dart';

class UuBooster {
  const UuBooster({
    this.section = '',
    this.options = const {},
    this.status = const {},
    this.running = false,
  });

  final String section;
  final Map<String, dynamic> options;
  final Map<String, dynamic> status;
  final bool running;
  bool get installed => section.isNotEmpty;
  bool get enabled => asBool(options['enabled']);
  String get phase => !running
      ? tr('已停止')
      : status['ready'] == true
      ? tr('已就绪')
      : status['phase'] == 'starting'
      ? tr('正在连接')
      : tr('运行中');
}

extension UuBoosterApi on UbusClient {
  Future<UuBooster> fetchUuBooster(List<RouterService> services) async {
    final service = services.where((s) => s.name == 'uuplugin').firstOrNull;
    if (service == null || !hasSession) return const UuBooster();
    try {
      final config = await call('uci', 'get', {'config': 'uuplugin'});
      final entry = asMap(config['values']).entries
          .where((e) => asMap(e.value)['.type'] == 'uuplugin')
          .firstOrNull;
      if (entry == null) return const UuBooster();
      final status = await fetchUuStatus();
      return UuBooster(
        section: entry.key,
        options: asMap(entry.value),
        status: status,
        running: asBool(status['running'], fallback: service.running),
      );
    } on UbusException {
      return const UuBooster();
    }
  }

  Future<Map<String, dynamic>> fetchUuStatus() async {
    if (!hasSession) return {};
    if (isDemo) return demoBackend!.uuStatus;
    if (isMocked) return {};
    try {
      final uri = Uri.parse(
        '$baseUrl/cgi-bin/luci/admin/services/uuplugin/status',
      );
      final request = await _ensureHttp()
          .getUrl(uri)
          .timeout(const Duration(seconds: 3));
      request.followRedirects = false;
      final cookie = uri.scheme == 'https' ? 'sysauth_https' : 'sysauth_http';
      request.headers.set(
        HttpHeaders.cookieHeader,
        '$cookie=$sessionId; sysauth=$sessionId',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) return asMap(jsonDecode(body));
    } catch (_) {
      // Some LuCI installations require a separate web login. Keep rc status.
    }
    return {};
  }

  Future<void> applyUuBooster(
    UuBooster current,
    Map<String, dynamic> changes,
  ) async {
    if (!current.installed) throw const UbusException('未安装 UU 加速器');
    if (changes.isNotEmpty) {
      await call('uci', 'set', {
        'config': 'uuplugin',
        'section': current.section,
        'values': changes,
      });
      await call('uci', 'commit', {'config': 'uuplugin'});
    }
    final enabled = asBool(changes['enabled'], fallback: current.enabled);
    await controlService('uuplugin', enabled ? 'restart' : 'stop');
  }
}
