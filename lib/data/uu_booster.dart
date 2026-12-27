part of 'ubus_client.dart';

class UuBooster {
  const UuBooster({
    this.configName = 'uuplugin',
    this.section = '',
    this.options = const {},
    this.status = const {},
    this.running = false,
  });

  final String configName;
  final String section;
  final Map<String, dynamic> options;
  final Map<String, dynamic> status;
  final bool running;
  bool get installed => section.isNotEmpty;
  bool get isUuPlugin => configName == 'uuplugin';
  bool get enabled => asBool(options['enabled']);
  String get phase => !running
      ? tr('已停止')
      : status['ready'] == true
      ? tr('已就绪')
      : status['phase'] == 'starting'
      ? tr('正在连接')
      : tr('运行中');

  Map<String, dynamic> toJson() => {
    'configName': configName,
    'section': section,
    'options': options,
    'status': status,
    'running': running,
  };

  factory UuBooster.fromJson(Map<String, dynamic> json) => UuBooster(
    configName: asStr(json['configName']) ?? 'uuplugin',
    section: asStr(json['section']) ?? '',
    options: asMap(json['options']),
    status: asMap(json['status']),
    running: asBool(json['running']),
  );
}

extension UuBoosterApi on UbusClient {
  static const _candidates = ['uuplugin', 'uugamebooster'];

  Future<UuBooster> fetchUuBooster(List<RouterService> services) async {
    if (!hasSession) return const UuBooster();
    RouterService? service;
    String? detectedConfig;
    for (final name in _candidates) {
      final found = services.where((s) => s.name == name).firstOrNull;
      if (found != null) {
        service = found;
        detectedConfig = name;
        break;
      }
    }
    final probeOrder = detectedConfig != null ? [detectedConfig] : _candidates;
    for (final configName in probeOrder) {
      try {
        final config = await call('uci', 'get', {'config': configName});
        final entry = asMap(config['values']).entries
            .where((e) {
              final type = asStr(asMap(e.value)['.type']);
              return type == configName || _candidates.contains(type);
            })
            .firstOrNull;
        if (entry == null) continue;
        final opts = asMap(entry.value);
        final status = await fetchUuStatus(configName: configName);
        return UuBooster(
          configName: configName,
          section: entry.key,
          options: opts,
          status: status,
          running: asBool(
            status['running'],
            fallback: service?.running ?? asBool(opts['enabled']),
          ),
        );
      } catch (_) {
        // Fall through to next candidate or rc.list fallback.
      }
    }
    if (service != null && detectedConfig != null) {
      final status = await fetchUuStatus(configName: detectedConfig);
      return UuBooster(
        configName: detectedConfig,
        section: detectedConfig == 'uugamebooster' ? 'config' : '@uuplugin[0]',
        options: {'enabled': service.running ? '1' : '0'},
        status: status,
        running: asBool(status['running'], fallback: service.running),
      );
    }
    return const UuBooster();
  }

  Future<Map<String, dynamic>> fetchUuStatus({
    String configName = 'uuplugin',
  }) async {
    if (!hasSession) return {};
    if (isDemo) return demoBackend!.uuStatus;
    if (isMocked) return {};
    try {
      final uri = Uri.parse(
        '$baseUrl/cgi-bin/luci/admin/services/$configName/status',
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
    final cfg = current.configName;
    if (changes.isNotEmpty) {
      await call('uci', 'set', {
        'config': cfg,
        'section': current.section,
        'values': changes,
      });
      await call('uci', 'commit', {'config': cfg});
    }
    final enabled = asBool(changes['enabled'], fallback: current.enabled);
    await controlService(cfg, enabled ? 'restart' : 'stop');
  }
}
