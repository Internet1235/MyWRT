import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_logger.dart';
import 'json_offload.dart';
import 'models.dart';
import 'openclash_models.dart';
import 'security_utils.dart';

enum ControllerProofStage {
  beforeConnect,
  connectedPeer,
  afterResponse,
  watchdog,
}

/// Share only work whose fresh observation starts *after* every caller in
/// the same security phase has arrived. Never return a completed/in-flight
/// verdict to a later socket. Serialize expensive work on small routers.
class FreshControllerProofs {
  FreshControllerProofs(
    this.verify, {
    this.batch = const Duration(milliseconds: 6),
  });
  final Future<void> Function() verify;
  final Duration batch;
  final _waiting = <ControllerProofStage, Completer<void>>{};
  bool _busy = false;
  bool get pending => _busy || _waiting.isNotEmpty;

  Future<void> require(ControllerProofStage stage) {
    final existing = _waiting[stage];
    if (existing != null) return existing.future;
    final waiter = Completer<void>();
    _waiting[stage] = waiter;
    if (!_busy) {
      _busy = true;
      unawaited(_drain());
    }
    return waiter.future;
  }

  Future<void> _drain() async {
    await Future<void>.delayed(batch);
    while (_waiting.isNotEmpty) {
      final group = _waiting.remove(_waiting.keys.first)!;
      try {
        await verify();
        group.complete();
      } catch (error, stack) {
        group.completeError(error, stack);
      }
    }
    _busy = false;
  }
}

class MihomoException implements Exception {
  const MihomoException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Pure `dart:io` Mihomo / Clash Meta external-controller REST + WebSocket client
/// implementing Zashboard's full API surface with zero WebView and zero extra packages.
class MihomoClient {
  MihomoClient({
    required String baseUrl,
    this.secret = '',
    this._connectTimeout = const Duration(seconds: 6),
    this._requestTimeout = const Duration(seconds: 12),
    String pinnedTlsSha256 = '',
    void Function(String sha256)? onPinTlsFingerprint,
  }) : _baseUri = _normalizeBaseUri(baseUrl) {
    _tlsPolicy = TofuTlsPolicy(
      pinnedSha256: pinnedTlsSha256,
      expectedHost: _baseUri.host,
      onPinFingerprint: onPinTlsFingerprint,
    );
    _http = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = _connectTimeout
      ..idleTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 10
      ..badCertificateCallback = _tlsPolicy.verifyBadCertificate;
  }

  Future<void> Function(ControllerProofStage stage)? authorize;
  Future<void> _checkOwner(ControllerProofStage stage) async {
    if (_closed) throw const MihomoException('控制器已断开');
    await authorize?.call(stage);
    if (_closed) throw const MihomoException('控制器已断开');
  }

  // Check the owner after TCP connect, before attaching credentials or
  // writing a request. The connection is pinned to that peer for this call.
  Future<void> _prepare(HttpClientRequest request) async {
    request.followRedirects = false;
    try {
      if (authorize != null) {
        final destination = InternetAddress.tryParse(_baseUri.host);
        final peer = request.connectionInfo;
        if (destination == null ||
            peer == null ||
            peer.remoteAddress != destination ||
            peer.remotePort != _baseUri.port) {
          throw const MihomoException('控制器连接地址与已验证端点不一致');
        }
      }
      await _checkOwner(ControllerProofStage.connectedPeer);
    } catch (_) {
      // abort completes done with an exception; a request which was never
      // handed to the caller must not leak that unobserved future.
      unawaited(request.done.then<void>((_) {}, onError: (Object _) {}));
      request.abort();
      rethrow;
    }
  }

  final Uri _baseUri;
  final String secret;
  final Duration _connectTimeout;
  final Duration _requestTimeout;
  late final TofuTlsPolicy _tlsPolicy;
  late final HttpClient _http;
  bool _closed = false;

  Uri get baseUri => _baseUri;
  bool get isClosed => _closed;

  static Uri _normalizeBaseUri(String raw) {
    final trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return Uri.parse(trimmed);
    }
    return Uri.parse('http://$trimmed');
  }

  Uri _buildHttpUri(
    String path, [
    Map<String, String>? query,
    List<String>? pathSegments,
  ]) {
    if (pathSegments != null) {
      final baseSegments = _baseUri.pathSegments.where((s) => s.isNotEmpty);
      return Uri(
        scheme: _baseUri.scheme,
        host: _baseUri.host,
        port: _baseUri.hasPort ? _baseUri.port : null,
        pathSegments: [...baseSegments, ...pathSegments],
        queryParameters: query != null && query.isNotEmpty ? query : null,
      );
    }
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final basePath = _baseUri.path.replaceAll(RegExp(r'/+$'), '');
    final fullPath = '$basePath$cleanPath';
    return Uri(
      scheme: _baseUri.scheme,
      host: _baseUri.host,
      port: _baseUri.hasPort ? _baseUri.port : null,
      path: fullPath,
      queryParameters: query != null && query.isNotEmpty ? query : null,
    );
  }

  Uri _buildWsUri(String path, [Map<String, String>? query]) {
    final scheme = _baseUri.scheme == 'https' ? 'wss' : 'ws';
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final basePath = _baseUri.path.replaceAll(RegExp(r'/+$'), '');
    final mergedQuery = <String, String>{...?query};
    return Uri(
      scheme: scheme,
      host: _baseUri.host,
      port: _baseUri.hasPort ? _baseUri.port : null,
      path: '$basePath$cleanPath',
      queryParameters: mergedQuery.isNotEmpty ? mergedQuery : null,
    );
  }

  Map<String, dynamic> _wsHeaders() {
    return <String, dynamic>{
      if (secret.isNotEmpty) HttpHeaders.authorizationHeader: 'Bearer $secret',
    };
  }

  Future<dynamic> _requestJson(
    String method,
    String path, {
    List<String>? pathSegments,
    Map<String, String>? query,
    Object? body,
    Duration? timeout,
    bool expectBody = true,
  }) => AppLogger.instance.trace('mihomo.requestJson', () async {
    if (_closed) throw const MihomoException('Mihomo 客户端已关闭');
    final uri = _buildHttpUri(path, query, pathSegments);
    final effectiveTimeout = timeout ?? _requestTimeout;
    if (AppLogger.instance.active) {
      AppLogger.instance.event('mihomo.request', {
        'method': method,
        'timeoutMs': effectiveTimeout.inMilliseconds,
        'resource': AppLogger.identifier(
          pathSegments?.firstOrNull ??
              path.split('/').where((s) => s.isNotEmpty).firstOrNull,
        ),
        'queryFields': query?.length,
        'tls': uri.scheme == 'https',
        if (body is Map) 'body': AppLogger.summary(body),
      });
    }
    try {
      await _checkOwner(ControllerProofStage.beforeConnect);
      final req = await _http.openUrl(method, uri).timeout(effectiveTimeout);
      await _prepare(req);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (secret.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      }
      if (body != null) {
        final encoded = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.headers.contentLength = encoded.length;
        req.add(encoded);
      }
      final resp = await req.close().timeout(effectiveTimeout);
      AppLogger.instance.event('http.response', {
        'status': resp.statusCode,
        'contentLength': resp.contentLength,
      });
      final text = await utf8.decodeStream(resp).timeout(effectiveTimeout);
      AppLogger.instance.event('mihomo.response', {
        'status': resp.statusCode,
        'chars': text.length,
      });
      await _checkOwner(ControllerProofStage.afterResponse);
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw MihomoException(
          '控制面板认证失败 (${resp.statusCode})，请检查面板密钥 (Secret)',
          statusCode: resp.statusCode,
        );
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        String detail = text.trim();
        try {
          final parsed = jsonDecode(detail);
          if (parsed is Map && parsed['message'] != null) {
            detail = parsed['message'].toString();
          }
        } catch (_) {}
        throw MihomoException(
          detail.isNotEmpty
              ? '$detail (HTTP ${resp.statusCode})'
              : 'HTTP ${resp.statusCode}',
          statusCode: resp.statusCode,
        );
      }
      if (!expectBody || text.trim().isEmpty) return null;
      final decoded = await decodeJsonSmart(text);
      if (AppLogger.instance.active && decoded is Map) {
        AppLogger.instance.event('mihomo.decoded', AppLogger.summary(decoded));
      }
      return decoded;
    } on MihomoException {
      rethrow;
    } on TimeoutException {
      throw MihomoException('连接 Mihomo 面板超时 (${uri.host}:${uri.port})');
    } on SocketException catch (e) {
      throw MihomoException(
        '无法连接 Mihomo 面板 (${uri.host}:${uri.port})：${e.osError?.message ?? e.message}',
      );
    } on HandshakeException catch (e) {
      throw MihomoException('TLS 握手失败：${e.message}');
    } catch (e) {
      throw MihomoException('Mihomo 请求异常：$e');
    }
  });

  // ==================== Core & Overview ====================

  Future<MihomoVersion> getVersion() =>
      AppLogger.instance.trace('mihomo.getVersion', () async {
        final data = await _requestJson('GET', '/version');
        return MihomoVersion.fromJson(asMap(data));
      });

  /// Reads one streaming NDJSON frame from HTTP `GET /memory` as a fallback
  /// when WebSocket `/memory` isn't pushed promptly by the core.
  Future<MihomoMemorySample?> getMemoryOnce() =>
      AppLogger.instance.trace('mihomo.getMemoryOnce', () async {
        if (_closed) return null;
        final uri = _buildHttpUri('/memory');
        HttpClientRequest? req;
        StreamSubscription<String>? sub;
        Timer? timer;
        try {
          await _checkOwner(ControllerProofStage.beforeConnect);
          req = await _http.getUrl(uri).timeout(const Duration(seconds: 4));
          await _prepare(req);
          if (secret.isNotEmpty) {
            req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
          }
          final resp = await req.close().timeout(const Duration(seconds: 4));
          AppLogger.instance.event('http.response', {
            'status': resp.statusCode,
            'contentLength': resp.contentLength,
          });
          if (resp.statusCode != 200) {
            unawaited(resp.drain<void>().catchError((_) {}));
            return null;
          }
          final completer = Completer<String?>();
          sub = resp
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .listen(
                (line) {
                  if (line.trim().isNotEmpty && !completer.isCompleted) {
                    completer.complete(line);
                  }
                },
                onError: (_) {
                  if (!completer.isCompleted) completer.complete(null);
                },
                onDone: () {
                  if (!completer.isCompleted) completer.complete(null);
                },
                cancelOnError: true,
              );
          timer = Timer(const Duration(seconds: 3), () {
            if (!completer.isCompleted) completer.complete(null);
          });
          final line = await completer.future;
          await _checkOwner(ControllerProofStage.afterResponse);
          if (line == null || line.trim().isEmpty) return null;
          final m = asMap(jsonDecode(line));
          return MihomoMemorySample(
            inuse: asInt(m['inuse'] ?? m['Inuse']) ?? 0,
            oslimit: asInt(m['oslimit'] ?? m['OSLimit']) ?? 0,
          );
        } catch (_) {
          try {
            req?.abort();
          } catch (_) {}
          return null;
        } finally {
          timer?.cancel();
          try {
            await sub?.cancel();
          } catch (_) {}
        }
      });

  Future<MihomoConfigs> getConfigs() =>
      AppLogger.instance.trace('mihomo.getConfigs', () async {
        final data = await _requestJson('GET', '/configs');
        return MihomoConfigs.fromJson(asMap(data));
      });

  Future<void> patchConfigs(Map<String, dynamic> patch) =>
      AppLogger.instance.trace('mihomo.patchConfigs', () async {
        await _requestJson('PATCH', '/configs', body: patch, expectBody: false);
      });

  Future<void> reloadConfig({String? path, bool force = true}) =>
      AppLogger.instance.trace('mihomo.reloadConfig', () async {
        await _requestJson(
          'PUT',
          '/configs',
          query: force ? const {'force': 'true'} : null,
          body: <String, dynamic>{'path': path ?? '', 'payload': ''},
          expectBody: false,
          timeout: const Duration(seconds: 20),
        );
      });

  Future<void> restartCore() => AppLogger.instance.trace(
    'mihomo.restartCore',
    () async {
      await _requestJson('POST', '/restart', body: const {}, expectBody: false);
    },
  );

  Future<void> upgradeGeo() =>
      AppLogger.instance.trace('mihomo.upgradeGeo', () async {
        await _requestJson(
          'POST',
          '/upgrade/geo',
          body: const {},
          expectBody: false,
          timeout: const Duration(seconds: 45),
        );
      });

  Future<void> flushFakeIpCache() =>
      AppLogger.instance.trace('mihomo.flushFakeIpCache', () async {
        await _requestJson('POST', '/cache/fakeip/flush', expectBody: false);
      });

  Future<void> flushDnsCache() =>
      AppLogger.instance.trace('mihomo.flushDnsCache', () async {
        await _requestJson('POST', '/cache/dns/flush', expectBody: false);
      });

  Future<MihomoDnsResult> queryDns(String name, {String type = 'A'}) =>
      AppLogger.instance.trace('mihomo.queryDns', () async {
        final data = await _requestJson(
          'GET',
          '/dns/query',
          query: {'name': name.trim(), 'type': type.trim().toUpperCase()},
        );
        return MihomoDnsResult.fromJson(asMap(data));
      });

  // ==================== Proxies & Providers ====================

  Future<Map<String, MihomoProxyNode>> getProxies() =>
      AppLogger.instance.trace('mihomo.getProxies', () async {
        final data = await _requestJson('GET', '/proxies');
        final raw = asMap(asMap(data)['proxies']);
        final out = <String, MihomoProxyNode>{};
        raw.forEach((key, value) {
          if (value is Map) {
            out[key] = MihomoProxyNode.fromJson(key, asMap(value));
          }
        });
        return out;
      });

  Future<void> selectProxy(String groupName, String proxyName) =>
      AppLogger.instance.trace('mihomo.selectProxy', () async {
        await _requestJson(
          'PUT',
          '',
          pathSegments: ['proxies', groupName],
          body: {'name': proxyName},
          expectBody: false,
        );
      });

  /// Clears fixed selection on URLTest / Fallback / Smart group (Mihomo API).
  Future<void> unfixProxyGroup(String groupName) =>
      AppLogger.instance.trace('mihomo.unfixProxyGroup', () async {
        await _requestJson(
          'DELETE',
          '',
          pathSegments: ['proxies', groupName],
          expectBody: false,
        );
      });

  String? lastDelayErrorMessage;

  static int _normalizeDelay(int? raw) {
    if (raw == null || raw <= 0 || raw >= 65535) return 0;
    return raw;
  }

  /// Tests a single proxy node delay via `/proxies/{name}/delay`.
  ///
  /// Returns delay in ms (> 0), or `0` on genuine node timeout/unreachable
  /// (HTTP 408/503/504 or sentinel >= 65535).
  /// Rethrows HTTP 404/405/501/400 (e.g. provider-only nodes on Mihomo
  /// v1.19.29+/alpha or invalid params), auth failures (401/403), and local
  /// transport errors so callers can fall back or surface exact diagnostics.
  Future<int> testProxyDelay(
    String proxyName, {
    required String testUrl,
    int timeoutMs = 5000,
    String? expectedStatus,
  }) => AppLogger.instance.trace('mihomo.testProxyDelay', () async {
    lastDelayErrorMessage = null;
    try {
      final data = await _requestJson(
        'GET',
        '',
        pathSegments: ['proxies', proxyName, 'delay'],
        query: {
          'url': testUrl,
          'timeout': timeoutMs.toString(),
          if (expectedStatus != null && expectedStatus.isNotEmpty)
            'expected': expectedStatus,
        },
        timeout: Duration(milliseconds: timeoutMs + 3000),
      );
      return _normalizeDelay(asInt(asMap(data)['delay']));
    } on MihomoException catch (e) {
      if (e.statusCode == 408 || e.statusCode == 503 || e.statusCode == 504) {
        lastDelayErrorMessage = e.message;
        return 0;
      }
      rethrow;
    }
  });

  /// Tests a single proxy-provider node delay via
  /// `GET /providers/proxies/{providerName}/{proxyName}/healthcheck`.
  ///
  /// Required on Mihomo v1.19.29+ / alpha where provider nodes are decoupled
  /// from `GET /proxies` and `/proxies/{name}/delay` returns HTTP 404.
  Future<int> testProviderProxyDelay(
    String providerName,
    String proxyName, {
    required String testUrl,
    int timeoutMs = 5000,
    String? expectedStatus,
  }) => AppLogger.instance.trace('mihomo.testProviderProxyDelay', () async {
    lastDelayErrorMessage = null;
    try {
      final data = await _requestJson(
        'GET',
        '',
        pathSegments: [
          'providers',
          'proxies',
          providerName,
          proxyName,
          'healthcheck',
        ],
        query: {
          'url': testUrl,
          'timeout': timeoutMs.toString(),
          if (expectedStatus != null && expectedStatus.isNotEmpty)
            'expected': expectedStatus,
        },
        timeout: Duration(milliseconds: timeoutMs + 3000),
      );
      if (data == null) return 0;
      return _normalizeDelay(asInt(asMap(data)['delay']));
    } on MihomoException catch (e) {
      if (e.statusCode == 408 || e.statusCode == 503 || e.statusCode == 504) {
        lastDelayErrorMessage = e.message;
        return 0;
      }
      rethrow;
    }
  });

  /// Uses Mihomo's native `/group/{name}/delay` endpoint to test an entire group
  /// in one round trip. Throws if the core does not support this endpoint so
  /// the caller can gracefully fall back to bounded per-node delay tests.
  Future<Map<String, int>> testGroupDelay(
    String groupName, {
    required String testUrl,
    int timeoutMs = 5000,
    String? expectedStatus,
  }) => AppLogger.instance.trace('mihomo.testGroupDelay', () async {
    final data = await _requestJson(
      'GET',
      '',
      pathSegments: ['group', groupName, 'delay'],
      query: {
        'url': testUrl,
        'timeout': timeoutMs.toString(),
        if (expectedStatus != null && expectedStatus.isNotEmpty)
          'expected': expectedStatus,
      },
      timeout: Duration(milliseconds: timeoutMs + 6000),
    );
    final raw = asMap(data);
    final result = <String, int>{};
    raw.forEach((k, v) {
      result[k] = _normalizeDelay(asInt(v));
    });
    return result;
  });

  Future<List<MihomoProxyProvider>> getProxyProviders() =>
      AppLogger.instance.trace('mihomo.getProxyProviders', () async {
        final data = await _requestJson('GET', '/providers/proxies');
        final raw = asMap(asMap(data)['providers']);
        final out = <MihomoProxyProvider>[];
        raw.forEach((key, value) {
          if (value is Map) {
            final m = asMap(value);
            final vehicle = (asStr(m['vehicleType']) ?? '').toLowerCase();
            // Exclude Mihomo's implicit "Compatible" pseudo-provider (same as Zashboard).
            if (vehicle == 'compatible') return;
            out.add(MihomoProxyProvider.fromJson(key, m));
          }
        });
        out.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return out;
      });

  Future<void> updateProxyProvider(String providerName) =>
      AppLogger.instance.trace('mihomo.updateProxyProvider', () async {
        await _requestJson(
          'PUT',
          '',
          pathSegments: ['providers', 'proxies', providerName],
          expectBody: false,
          timeout: const Duration(seconds: 30),
        );
      });

  Future<void> healthcheckProxyProvider(
    String providerName, {
    String? testUrl,
    int timeoutMs = 5000,
  }) => AppLogger.instance.trace('mihomo.healthcheckProxyProvider', () async {
    await _requestJson(
      'GET',
      '',
      pathSegments: ['providers', 'proxies', providerName, 'healthcheck'],
      query: {
        if (testUrl != null && testUrl.isNotEmpty) 'url': testUrl,
        'timeout': timeoutMs.toString(),
      },
      expectBody: false,
      timeout: Duration(milliseconds: timeoutMs + 10000),
    );
  });

  // ==================== Rules & Rule Providers ====================

  // Some Clash-compatible cores (including sing-box) return null rather
  // than an actual rule list. Do not misrepresent that as a zero-rule router.
  bool rulesUnreported = false;

  Future<List<MihomoRule>> getRules() =>
      AppLogger.instance.trace('mihomo.getRules', () async {
        final data = await _requestJson('GET', '/rules');
        final raw = asMap(data)['rules'];
        rulesUnreported = raw is! List;
        final list = asList(raw);
        final out = <MihomoRule>[];
        for (var i = 0; i < list.length; i++) {
          final item = list[i];
          if (item is Map) {
            out.add(MihomoRule.fromJson(i + 1, asMap(item)));
          }
        }
        return out;
      });

  Future<List<MihomoRuleProvider>> getRuleProviders() =>
      AppLogger.instance.trace('mihomo.getRuleProviders', () async {
        final data = await _requestJson('GET', '/providers/rules');
        final raw = asMap(asMap(data)['providers']);
        final out = <MihomoRuleProvider>[];
        raw.forEach((key, value) {
          if (value is Map) {
            out.add(MihomoRuleProvider.fromJson(key, asMap(value)));
          }
        });
        out.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return out;
      });

  Future<void> updateRuleProvider(String providerName) =>
      AppLogger.instance.trace('mihomo.updateRuleProvider', () async {
        await _requestJson(
          'PUT',
          '',
          pathSegments: ['providers', 'rules', providerName],
          expectBody: false,
          timeout: const Duration(seconds: 30),
        );
      });

  // ==================== Connections ====================

  Future<MihomoConnectionsSnapshot> getConnections() =>
      AppLogger.instance.trace('mihomo.getConnections', () async {
        final data = await _requestJson('GET', '/connections');
        return MihomoConnectionsSnapshot.fromJson(asMap(data));
      });

  Future<void> closeAllConnections() =>
      AppLogger.instance.trace('mihomo.closeAllConnections', () async {
        await _requestJson('DELETE', '/connections', expectBody: false);
      });

  Future<void> closeConnection(String id) =>
      AppLogger.instance.trace('mihomo.closeConnection', () async {
        await _requestJson(
          'DELETE',
          '',
          pathSegments: ['connections', id],
          expectBody: false,
        );
      });

  // ==================== WebSocket Streams ====================

  Future<WebSocket> connectTrafficSocket() => _openSocket('/traffic');

  Future<WebSocket> connectMemorySocket() => _openSocket('/memory');

  Future<WebSocket> connectConnectionsSocket() => _openSocket('/connections');

  Future<WebSocket> connectLogsSocket({String level = 'info'}) =>
      _openSocket('/logs', {'level': level});

  Future<WebSocket> _openSocket(
    String path, [
    Map<String, String>? query,
  ]) => AppLogger.instance.trace('mihomo.openSocket', () async {
    if (_closed) throw const MihomoException('Mihomo 客户端已关闭');
    AppLogger.instance.event('mihomo.ws.connect', {'resource': path});
    final uri = _buildWsUri(path, query);
    await _checkOwner(ControllerProofStage.beforeConnect);
    var timedOutOrClosed = false;
    final connectFuture = WebSocket.connect(
      uri.toString(),
      headers: _wsHeaders(),
      customClient: _UpgradeClient(_http, _prepare),
    );
    // Ensure a late handshake that resolves after timeout or client close is
    // immediately closed instead of leaking an unreferenced WebSocket.
    unawaited(
      connectFuture.then((ws) {
        if (timedOutOrClosed || _closed) {
          unawaited(ws.close().catchError((_) {}));
        }
      }, onError: (_) {}),
    );
    try {
      final ws = await connectFuture.timeout(_connectTimeout);
      try {
        await _checkOwner(ControllerProofStage.afterResponse);
      } catch (_) {
        unawaited(ws.close());
        rethrow;
      }
      if (_closed) {
        timedOutOrClosed = true;
        unawaited(ws.close().catchError((_) {}));
        throw const MihomoException('Mihomo 客户端已关闭');
      }
      return ws;
    } catch (_) {
      timedOutOrClosed = true;
      rethrow;
    }
  });

  void close() {
    if (_closed) return;
    _closed = true;
    _http.close(force: true);
  }
}

/// WebSocket.connect calls openUrl and otherwise follows HTTP redirects.
/// Keep the TLS policy of the original client and guard the upgrade itself.
class _UpgradeClient implements HttpClient {
  _UpgradeClient(this.client, this.prepare);
  final HttpClient client;
  final Future<void> Function(HttpClientRequest) prepare;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = await client.openUrl(method, url);
    await prepare(request);
    return request;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
