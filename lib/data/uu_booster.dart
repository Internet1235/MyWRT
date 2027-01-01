part of 'ubus_client.dart';

class UuBooster {
  const UuBooster({
    this.configName = 'uuplugin',
    this.section = '',
    this.options = const {},
    this.status = const {},
    this.running = false,
    this.serviceOnly = false,
  });

  final String configName;
  final String section;
  final Map<String, dynamic> options;
  final Map<String, dynamic> status;
  final bool running;
  final bool serviceOnly;
  bool get installed => section.isNotEmpty || serviceOnly;
  String get enableKey =>
      options.containsKey('enable') && !options.containsKey('enabled')
      ? 'enable'
      : 'enabled';
  bool get isUuPlugin => configName == 'uuplugin';
  bool get enabled => asBool(options[enableKey], fallback: running);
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
    'serviceOnly': serviceOnly,
  };

  factory UuBooster.fromJson(Map<String, dynamic> json) => UuBooster(
    configName: asStr(json['configName']) ?? 'uuplugin',
    section: asStr(json['section']) ?? '',
    options: asMap(json['options']),
    status: asMap(json['status']),
    running: asBool(json['running']),
    serviceOnly: asBool(json['serviceOnly']),
  );
}

extension UuBoosterApi on UbusClient {
  static const _candidates = ['uuplugin', 'uugamebooster'];

  Future<UuBooster> fetchUuBooster(
    List<RouterService> services, {
    String? preferred,
  }) => AppLogger.instance.trace('uu.fetchUuBooster', () async {
    if (!hasSession) return const UuBooster();
    final matches = {
      for (final service in services)
        if (_candidates.contains(service.name)) service.name: service,
    };
    // Prefer a running service, then one with a confirmed UCI section.
    // A leftover init script must not mask the other plugin.
    final order = <String>{
      for (final service in matches.values)
        if (service.running) service.name,
      if (preferred != null && matches.containsKey(preferred)) preferred,
      ...matches.keys,
      if (matches.isEmpty && _candidates.contains(preferred)) preferred!,
      if (matches.isEmpty) ..._candidates,
    };
    for (final name in order) {
      final service = matches[name];
      try {
        final config = await call('uci', 'get', {'config': name});
        final entry = asMap(config['values']).entries
            .where((e) => asMap(e.value)['.type'] == name)
            .firstOrNull;
        if (entry == null) continue;
        final options = asMap(entry.value);
        final status = await fetchUuStatus(configName: name);
        return UuBooster(
          configName: name,
          section: entry.key,
          options: options,
          status: status,
          running: asBool(
            status['running'],
            fallback:
                service?.running ??
                asBool(options['enabled'] ?? options['enable']),
          ),
        );
      } on UbusException catch (error) {
        if (isDisposed) rethrow;
        if (service?.running == true &&
            !UbusClient.isMissingObjectCode(error.code)) {
          break;
        }
      }
    }
    if (matches.isNotEmpty) {
      final name = order.first;
      final status = await fetchUuStatus(configName: name);
      return UuBooster(
        configName: name,
        serviceOnly: true,
        status: status,
        running: asBool(status['running'], fallback: matches[name]!.running),
      );
    }
    return const UuBooster();
  });

  Future<Map<String, dynamic>> fetchUuStatus({
    String configName = 'uuplugin',
  }) => AppLogger.instance.trace('uu.fetchUuStatus', () async {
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
      AppLogger.instance.event('uu.http', {'status':response.statusCode, 'chars':body.length,
        'config':AppLogger.identifier(configName)});
      if (response.statusCode == 200) return asMap(jsonDecode(body));
    } catch (e) {
      AppLogger.instance.failure('uu.statusFallback', e);
      // Some LuCI installations require a separate web login. Keep rc status.
    }
    return {};
  });

  Future<void> applyUuBooster(
    UuBooster current,
    Map<String, dynamic> changes,
  ) => AppLogger.instance.trace('uu.applyUuBooster', () async {
    if (!current.installed) throw const UbusException('未安装 UU 加速器');
    final cfg = current.configName;
    final enabled = asBool(changes['enabled'], fallback: current.enabled);
    if (current.serviceOnly) {
      await controlService(
        cfg,
        enabled ? (current.running ? 'restart' : 'start') : 'stop',
      );
      return;
    }
    final values = <String, dynamic>{if (current.isUuPlugin) ...changes};
    if (changes.containsKey('enabled')) {
      values.remove('enabled');
      values[current.enableKey] = enabled ? '1' : '0';
    }
    if (values.isNotEmpty) {
      await call('uci', 'set', {
        'config': cfg,
        'section': current.section,
        'values': values,
      });
      await call('uci', 'commit', {'config': cfg});
    }
    await controlService(cfg, enabled ? 'restart' : 'stop');
  });
}
