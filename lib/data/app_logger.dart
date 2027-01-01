import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'homeproxy_models.dart';
import 'models.dart';
import 'openclash_models.dart';
import 'passwall_models.dart';

typedef LogFields = Map<String, Object?>;
typedef SaveDiagnostic = Future<String> Function(String path, String fileName);

enum CaptureState { idle, starting, recording, saving, retry, failed }

/// One explicit capture at a time. Stop detaches the writer before awaiting
/// disk IO. The on-disk format is UTF-8 JSON Lines, one event per line.
class AppLogger {
  AppLogger._();
  static final instance = AppLogger._();
  static final _spanKey = Object();
  final state = ValueNotifier(CaptureState.idle);
  final _clock = Stopwatch();
  IOSink? _sink;
  File? _file;
  int _sequence = 0;
  int _nextSpan = 0;
  int _errors = 0;
  int _pending = 0;
  int _generation = 0;
  String? savedPath;
  bool get active => _sink != null;
  int get count => _sequence;
  Duration get elapsed => _clock.elapsed;

  Future<void> start(String version) async {
    if (![CaptureState.idle, CaptureState.failed].contains(state.value)) return;
    state.value = CaptureState.starting;
    savedPath = null;
    _sequence = _nextSpan = _errors = _pending = 0;
    _generation++;
    try {
      final now = DateTime.now();
      final stamp = now.toIso8601String().replaceAll(RegExp('[^0-9]'), '');
      final file = File('${Directory.systemTemp.path}/MyWRT_$stamp.log');
      await file.create(exclusive: true);
      _file = file;
      final sink = _sink = file.openWrite();
      unawaited(
        sink.done.then<void>(
          (_) {},
          onError: (Object e) {
            if (_sink == sink) unawaited(_failedWrite(sink));
          },
        ),
      );
      _clock
        ..reset()
        ..start();
      event('capture.start', {
        'format': 1,
        'app': version,
        'os': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'locale': Platform.localeName,
        'utcOffsetMinutes': now.timeZoneOffset.inMinutes,
        'dart': Platform.version,
        'build': kReleaseMode
            ? 'release'
            : kProfileMode
            ? 'profile'
            : 'debug',
      });
      if (active) state.value = CaptureState.recording;
    } catch (_) {
      _sink = null;
      await _discard();
      state.value = CaptureState.failed;
    }
  }

  Future<void> _failedWrite(IOSink sink) async {
    if (_sink != sink) return;
    _sink = null;
    _aliases.clear();
    _clock.stop();
    state.value = CaptureState.saving;
    try {
      await sink.close();
    } catch (_) {}
    await _discard();
    state.value = CaptureState.failed;
  }

  Future<void> _discard() async {
    final file = _file;
    _file = null;
    try {
      await file?.delete();
    } catch (_) {}
  }

  Future<void> stop(SaveDiagnostic save) async {
    final sink = _sink;
    if (sink == null) return;
    event('capture.end', {
      'events': count + 1,
      'errors': _errors,
      'inFlight': _pending,
    });
    if (_sink != sink) return;
    _sink = null;
    _aliases.clear();
    _clock.stop();
    state.value = CaptureState.saving;
    try {
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      await _discard();
      state.value = CaptureState.failed;
      return;
    }
    await _publish(save);
  }

  Future<void> retry(SaveDiagnostic save) async {
    if (state.value != CaptureState.retry) return;
    state.value = CaptureState.saving;
    await _publish(save);
  }

  Future<void> _publish(SaveDiagnostic save) async {
    final file = _file!;
    try {
      savedPath = await save(file.path, file.uri.pathSegments.last);
      await _discard();
      state.value = CaptureState.idle;
    } catch (_) {
      // Keep the closed file for retry. Never fall back to the clipboard.
      state.value = await file.exists()
          ? CaptureState.retry
          : CaptureState.failed;
    }
  }

  int? get _parent {
    final current = Zone.current[_spanKey] as (int, int)?;
    return current?.$1 == _generation ? current?.$2 : null;
  }

  /// Pass explicitly selected diagnostics only. Never record request bodies,
  /// server text, widget labels, user input or exceptions verbatim.
  void event(String name, [LogFields fields = const {}]) {
    final sink = _sink;
    if (sink == null) return;
    final row = {
      'n': ++_sequence,
      'time': DateTime.now().toIso8601String(),
      'us': _clock.elapsedMicroseconds,
      'event': name,
      'span': ?_parent,
      if (fields.isNotEmpty) 'data': fields,
    };
    try {
      sink.writeln(jsonEncode(row));
    } on JsonUnsupportedObjectError {
      sink.writeln(jsonEncode({...row, 'data': 'unsupported fields'}));
    } catch (_) {
      unawaited(_failedWrite(sink));
    }
  }

  void failure(String name, Object error, [StackTrace? stack]) {
    if (!active) return;
    _errors++;
    event(name, {
      'error': error.runtimeType.toString(),
      if (error is SocketException) 'errno': error.osError?.errorCode,
      if (error is TimeoutException)
        'timeoutMs': error.duration?.inMilliseconds,
      if (stack != null)
        'stack': stack
            .toString()
            .split('\n')
            .where((line) => line.startsWith('#') && !line.contains('://'))
            .take(24)
            .toList(),
    });
  }

  /// Zone values follow parallel requests, including retries and fallbacks.
  /// A late completion cannot close a span in a subsequent capture.
  Future<T> trace<T>(String name, Future<T> Function() work) {
    if (!active) return work();
    final generation = _generation;
    final id = ++_nextSpan;
    final startUs = _clock.elapsedMicroseconds;
    _pending++;
    event('$name.begin', {'id': id});
    return runZoned(() async {
      try {
        final result = await work();
        if (active && generation == _generation) {
          event('$name.end', {
            'durationUs': _clock.elapsedMicroseconds - startUs,
            if (result is List) 'items': result.length,
            if (result is Map) 'fields': result.length,
            if (result is String) 'chars': result.length,
            if (result is bool) 'value': result,
            if (result case (ok: final bool ok, message: String _)) 'ok': ok,
            if (result is int) 'result': result,
            ..._resultFields(result),
          });
        }
        return result;
      } catch (e, stack) {
        if (active && generation == _generation) {
          failure('$name.error', e, stack);
          event('$name.failed', {
            'durationUs': _clock.elapsedMicroseconds - startUs,
          });
        }
        rethrow;
      } finally {
        if (generation == _generation) _pending--;
      }
    }, zoneValues: {_spanKey: (generation, id)});
  }

  static LogFields _resultFields(Object? data) => switch (data) {
    PassWallConfig c => {
      'backend': identifier(c.backend),
      'installed': c.installed,
      'running': c.running,
      'enabled': c.enabled,
      'uciEnabled': c.uciEnabled,
      'nodes': c.nodes.length,
      'subscriptions': c.subscriptions.length,
      'tcpMode': identifier(c.tcpProxyMode),
      'udpMode': identifier(c.udpProxyMode),
      'localhostProxy': c.localhostProxy,
      'clientProxy': c.clientProxy,
    },
    HomeProxyConfig c => {
      'installed': c.installed,
      'running': c.running,
      'enabled': c.enabled,
      'serverRunning': c.serverRunning,
      'serverEnabled': c.serverEnabled,
      'routingMode': identifier(c.routingMode),
      'proxyMode': identifier(c.proxyMode),
      'ipv6': c.ipv6Support,
      'nodes': c.nodes.length,
      'routingNodes': c.routingNodes.length,
      'subscriptions': c.subscriptions.length,
      'resources': c.resources.length,
    },
    OpenClashUciConfig c => {
      'installed': c.installed,
      'running': c.running,
      'enabled': c.enabled,
      'uciEnabled': c.uciEnable,
      'mode': identifier(c.operationMode),
      'enMode': identifier(c.enMode),
      'meta': c.enableMetaCore,
      'udp': c.enableUdpProxy,
      'ipv6': c.ipv6Enable,
      'customDns': c.enableCustomDns,
      'smart': c.smartEnable,
      'autoUpdate': c.autoUpdate,
      'channel': identifier(c.releaseBranch),
      'configs': c.configFiles.length,
      'subscriptions': c.subscriptions.length,
    },
    FirewallState f => {
      'zones': f.zones.length,
      'forwardings': f.forwardings.length,
      'redirects': f.redirects.length,
      'rules': f.rules.length,
      'nats': f.nats.length,
      'networks': f.availableNetworks.length,
    },
    (
      ok: final bool ok,
      code: final int code,
      stdout: String _,
      stderr: String _,
    ) =>
      {'ok': ok, 'exitCode': code},
    _ => const {},
  };

  /// A session-local alias links the same proxy/device across operations
  /// without retaining names in the exported log.
  final _aliases = <String, int>{};
  int? alias(String? value) {
    if (!active || value == null || value.isEmpty) return null;
    return _aliases.putIfAbsent(value, () => _aliases.length + 1);
  }

  static final _identifier = RegExp(r'^[a-zA-Z0-9_.+@-]{1,80}$');
  static String? identifier(Object? value) =>
      value is String && _identifier.hasMatch(value) ? value : null;

  /// Closed schema. In particular, UCI values may contain credentials under
  /// arbitrary keys, so do not recurse into configuration or generic data.
  static LogFields summary(Map data) {
    final result = <String, Object?>{'fields': data.length};
    for (final key in const [
      'config',
      'type',
      'action',
      'interface',
      'device',
      'proto',
      'mode',
      'version',
      'backend',
      'phase',
      'method',
      'family',
      'level',
    ]) {
      if (identifier(data[key]) case final value?) result[key] = value;
    }
    for (final key in const [
      'code',
      'status',
      'running',
      'ready',
      'started',
      'installed',
      'enabled',
      'disabled',
      'active',
      'available',
      'pending',
      'up',
      'down',
      'success',
      'ok',
      'unsupported',
      'rollback',
      'timeout',
      'limit',
      'offset',
      'total',
      'count',
      'time',
      'uptime',
      'delay',
      'uploadTotal',
      'downloadTotal',
      'inuse',
      'oslimit',
      'include_history',
      'rx_bytes',
      'tx_bytes',
      'rx_errors',
      'tx_errors',
    ]) {
      final value = data[key];
      if (value is bool || value is num || value == '0' || value == '1') {
        result[key] = value;
      }
    }
    for (final key in const [
      'values',
      'entries',
      'interfaces',
      'devices',
      'clients',
      'rules',
      'connections',
      'proxies',
      'providers',
      'params',
      'stdout',
      'stderr',
      'data',
      'results',
      'radios',
    ]) {
      final v = data[key];
      if (v is List) result['$key.count'] = v.length;
      if (v is Map) result['$key.count'] = v.length;
      if (v is String) result['$key.chars'] = v.length;
    }
    return result;
  }
}
