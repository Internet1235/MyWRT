import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_logger.dart';
import 'demo_router_backend.dart';
import 'format_utils.dart';
import 'json_offload.dart';
import 'models.dart';
import 'security_utils.dart';
import 'ubus_mtwifi_ext.dart';
import 'ubus_openclash_ext.dart';
import 'ssh_service.dart';

class UbusException implements Exception {
  final String message;
  final int? code;
  final bool authError;
  final bool accessDenied;

  const UbusException(
    this.message, {
    this.code,
    this.authError = false,
    this.accessDenied = false,
  });

  @override
  String toString() => message;
}

typedef UbusHttpPost = Future<String> Function(Uri uri, String body);

/// Pure-Dart OpenWrt `/ubus` JSON-RPC 2.0 client (zero WebView, zero third-party deps).
class UbusClient {
  static const _zeroSid = '00000000000000000000000000000000';

  UbusClient({
    UbusHttpPost? postOverride,
    this.demoBackend,
    String pinnedTlsSha256 = '',
    void Function(String sha256)? onPinTlsFingerprint,
  }) : _customPostOverride = postOverride,
       _tlsPolicy = TofuTlsPolicy(
          pinnedSha256: pinnedTlsSha256,
          onPinFingerprint: onPinTlsFingerprint,
        );

  final UbusHttpPost? _customPostOverride;
  final DemoRouterBackend? demoBackend;
  UbusHttpPost? get postOverride =>
      _customPostOverride ?? demoBackend?.handleUbusPost;
  final TofuTlsPolicy _tlsPolicy;
  RouterProfile? Function()? sshProfileProvider;
  SshService sshService = const SshService();
  HttpClient? _http;
  bool _disposed = false;

  String _baseUrl = 'http://10.0.0.1';
  String _username = 'root';
  String _password = '';
  String? _sid;
  int _rpcId = 1;
  Set<String> _aclObjects = const {};
  Map<String, Set<String>> _ubusAclMethods = const {};
  final Set<String> _sshStagedUciConfigs = <String>{};
  Future<void>? _loginInFlight;

  String get baseUrl => _baseUrl;
  String get username => _username;
  String? get sessionId => _sid;
  bool get hasSession => _sid != null && _sid!.isNotEmpty;
  bool get isDisposed => _disposed;
  bool get isDemo => demoBackend != null;
  bool get isMocked => postOverride != null;
  Set<String> get aclObjects => _aclObjects;
  bool hasAcl(String object) => _aclObjects.contains(object);

  bool _hasUbusMethodAcl(String object, String method) {
    if (_ubusAclMethods.isEmpty) return true;
    final wildcard = _ubusAclMethods['*'];
    if (wildcard != null &&
        (wildcard.contains('*') || wildcard.contains(method))) {
      return true;
    }
    final methods = _ubusAclMethods[object];
    if (methods == null) return false;
    return methods.contains('*') || methods.contains(method);
  }

  String get pinnedTlsSha256 => _tlsPolicy.pinnedSha256;

  void updatePinnedTlsSha256(String sha256) {
    _tlsPolicy.updatePin(sha256);
  }

  /// Pre-configures credentials before the initial session login finishes so
  /// any early RPC transparently awaits/performs login instead of failing.
  void configureCredentials({
    required String baseUrl,
    required String username,
    required String password,
    String? pinnedTlsSha256,
  }) {
    _baseUrl = FormatUtils.normalizeBaseUrl(baseUrl);
    _username = username.trim().isEmpty ? 'root' : username.trim();
    _password = password;
    if (pinnedTlsSha256 != null) {
      _tlsPolicy.updatePin(pinnedTlsSha256);
    }
  }

  static String shellQuote(String arg) {
    return "'${arg.replaceAll("'", "'\\''")}'";
  }

  /// True once any Qualcomm Wi-Fi 7 MLO (`mld-*` / `mld-phy*`) interface is
  /// observed on this router, guarding against `rpcd-mod-iwinfo` SIGSEGV
  /// crashes on direct `ubus iwinfo.*` calls (MaoFan v1.2.0 Issue #11).
  bool detectedMldWifi = false;

  bool _lastUciCommitTriggeredReload = false;

  /// True when the most recent `uci.commit` executed via `uci.apply`, which
  /// already fires `procd` config reload triggers (`reload_config`).
  bool get lastUciCommitTriggeredReload => _lastUciCommitTriggeredReload;

  static bool isMldWirelessDevice(String? name) {
    final s = (name ?? '').trim().toLowerCase();
    return s.startsWith('mld-') || s.contains('mld-phy');
  }

  static bool isMtwifiWirelessDevice(String? name) =>
      RegExp(r'^ra[ixyez]?\d+$').hasMatch(name ?? '');

  void adoptSession(UbusClient other) {
    _baseUrl = other._baseUrl;
    _username = other._username;
    _password = other._password;
    _sid = other._sid;
    _aclObjects = Set<String>.from(other._aclObjects);
    _ubusAclMethods = {
      for (final e in other._ubusAclMethods.entries)
        e.key: Set<String>.from(e.value),
    };
    _sshStagedUciConfigs
      ..clear()
      ..addAll(other._sshStagedUciConfigs);
    detectedMldWifi = other.detectedMldWifi;
    _tlsPolicy.updatePin(other._tlsPolicy.pinnedSha256);
  }

  static const maofanRequiredMessage =
      '该路由器未安装 MaoFan 插件，MyWRT 仅支持已安装 MaoFan 的 OpenWrt 路由器';

  /// Returns whether [code] indicates a missing uBus object or method
  /// (`ubus` status 3/4 or JSON-RPC `-32000` Object not found / `-32601` Method not found).
  static bool isMissingObjectCode(int? code) =>
      code == 4 || code == 3 || code == -32000 || code == -32601;

  static String _formatErrorCodeSuffix(int? code) {
    if (code == null) return '';
    return code < 0 ? ' ($code)' : ' (ubus $code)';
  }

  /// Verifies that the connected router exposes the required `maofan` ubus
  /// backend object and returns a non-empty valid snapshot payload.
  /// Throws [UbusException] when MaoFan is absent, preserving the error code.
  Future<void> verifyMaoFanInstalled() async {
    try {
      final data = await call('maofan', 'snapshot', {'history': false});
      if (!SnapshotResponse.isValidPayload(data)) {
        throw const UbusException('$maofanRequiredMessage (ubus 4)', code: 4);
      }
    } on UbusException catch (e) {
      if (isMissingObjectCode(e.code)) {
        final code = e.code ?? 4;
        throw UbusException(
          '$maofanRequiredMessage${_formatErrorCodeSuffix(code)}',
          code: code,
        );
      }
      rethrow;
    }
  }

  Future<({bool ok, String message, int latencyMs, UbusClient? client})>
  probeLogin({
    required String baseUrl,
    required String username,
    required String password,
    bool requireMaoFan = true,
    DemoRouterBackend? demoBackend,
    String pinnedTlsSha256 = '',
    void Function(String sha256)? onPinTlsFingerprint,
  }) async {
    final sw = Stopwatch()..start();
    final candidate = UbusClient(
      postOverride: demoBackend != null ? null : _customPostOverride,
      demoBackend: demoBackend,
      pinnedTlsSha256: pinnedTlsSha256,
      onPinTlsFingerprint: onPinTlsFingerprint,
    );
    try {
      await candidate.login(
        baseUrl: baseUrl,
        username: username,
        password: password,
      );
      if (requireMaoFan) {
        await candidate.verifyMaoFanInstalled();
      }
      String boardSummary = '';
      try {
        final board = await candidate.call('system', 'board');
        final model = asStr(board['model']);
        final hostname = asStr(board['hostname']);
        if (hostname != null || model != null) {
          boardSummary = ' · ${hostname ?? ''}${hostname != null && model != null ? ' ' : ''}${model ?? ''}';
        }
      } catch (_) {}
      sw.stop();
      return (
        ok: true,
        message: 'uBus + MaoFan 验证成功$boardSummary (${sw.elapsedMilliseconds}ms)',
        latencyMs: sw.elapsedMilliseconds,
        client: candidate,
      );
    } on UbusException catch (e) {
      sw.stop();
      candidate.dispose();
      return (
        ok: false,
        message: e.message,
        latencyMs: sw.elapsedMilliseconds,
        client: null,
      );
    } catch (e) {
      sw.stop();
      candidate.dispose();
      return (
        ok: false,
        message: '连接失败：$e',
        latencyMs: sw.elapsedMilliseconds,
        client: null,
      );
    }
  }

  HttpClient _ensureHttp() {
    if (_disposed) {
      throw const UbusException('客户端会话已关闭');
    }
    final existing = _http;
    if (existing != null) return existing;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..idleTimeout = const Duration(seconds: 15)
      ..badCertificateCallback = _tlsPolicy.verifyBadCertificate;
    _http = client;
    return client;
  }

  void dispose() {
    _disposed = true;
    _http?.close(force: true);
    _http = null;
  }

  Future<String> _post(String body) async {
    if (_disposed) {
      throw const UbusException('客户端会话已关闭');
    }
    final uri = Uri.parse('$_baseUrl/ubus');
    final override = postOverride;
    if (override != null) {
      return override(uri, body);
    }
    final client = _ensureHttp();
    HttpClientRequest? request;
    try {
      request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 10));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final bytes = utf8.encode(body);
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request
          .close()
          .timeout(const Duration(seconds: 12));
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (response.statusCode >= 400) {
        AppLogger.instance.error(
          'uBus',
          'HTTP ${response.statusCode} on $_baseUrl/ubus',
        );
        throw UbusException(
          '路由器 HTTP 响应异常 (${response.statusCode})',
          code: response.statusCode,
        );
      }
      return text;
    } on TimeoutException {
      try {
        request?.abort();
      } catch (_) {}
      AppLogger.instance.warn('uBus', '请求超时：$_baseUrl/ubus');
      throw const UbusException('连接路由器超时，请检查局域网连接与地址');
    } on HandshakeException catch (e) {
      AppLogger.instance.error('uBus', 'HTTPS 握手失败', e);
      if (_tlsPolicy.lastMismatchSha256 != null) {
        throw const UbusException(
          'HTTPS 证书指纹已变更，可能存在中间人风险。如确为路由器更换证书，请在编辑路由器中重置受信任指纹后重试。',
        );
      }
      throw UbusException('HTTPS 握手失败：${e.message}');
    } on SocketException catch (e) {
      AppLogger.instance.warn(
        'uBus',
        'Socket 异常：${e.osError?.message ?? e.message}',
      );
      throw UbusException('无法连接路由器：${e.osError?.message ?? e.message}');
    } on HttpException catch (e) {
      AppLogger.instance.warn('uBus', 'HTTP 协议异常：${e.message}');
      throw UbusException('网络协议异常：${e.message}');
    }
  }

  Future<Map<String, dynamic>> _rawCall({
    required String sid,
    required String object,
    required String method,
    Map<String, dynamic> params = const {},
  }) async {
    final id = _rpcId++;
    final payload = jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': 'call',
      'params': [sid, object, method, params],
    });
    final responseText = await _post(payload);
    final Object? decoded;
    try {
      decoded = await decodeJsonSmart(responseText, allowIsolate: !isMocked);
    } catch (_) {
      throw const UbusException('路由器返回了非 JSON 数据，请确认地址正确');
    }
    final map = asMap(decoded);
    if (map.containsKey('error') && map['error'] != null) {
      final err = asMap(map['error']);
      final code = asInt(err['code']);
      final msg = asStr(err['message']) ?? 'RPC 调用失败';
      final isAuth = code == -32002;
      final label = _jsonRpcErrorLabel(code, msg, object, method);
      AppLogger.instance.warn('uBus', 'JSON-RPC $object.$method -> $label');
      throw UbusException(
        label,
        code: code,
        authError: isAuth,
      );
    }
    final result = asList(map['result']);
    if (result.isEmpty) {
      AppLogger.instance.warn('uBus', '空结果：$object.$method');
      throw const UbusException('路由器未返回有效结果');
    }
    final status = asInt(result[0]) ?? -1;
    if (status != 0) {
      // Status 6 can represent either an expired session or an rpcd ACL denial
      // (including on `file`). Mark authError so `call()` verifies/renews the
      // session once (comparing SID) before treating a repeated denial as ACL.
      final isAuthOrAcl = status == 6;
      final label = _ubusStatusLabel(status, object, method);
      AppLogger.instance.warn('uBus', 'Status $status $object.$method -> $label');
      throw UbusException(
        label,
        code: status,
        authError: isAuthOrAcl,
        accessDenied: false,
      );
    }
    if (result.length >= 2 && result[1] is Map) {
      return asMap(result[1]);
    }
    return const {};
  }

  static String _jsonRpcErrorLabel(
    int? code,
    String rawMsg,
    String obj,
    String method,
  ) {
    final trimmed = rawMsg.trim();
    return switch (code) {
      -32000 =>
        trimmed.isEmpty || trimmed.toLowerCase() == 'object not found'
            ? '未找到接口对象 $obj (-32000)'
            : '接口调用失败：$trimmed ($obj.$method, -32000)',
      -32001 => '无效的 RPC 命令 ($obj.$method, -32001)',
      -32002 => '登录会话已失效，请重新验证 (-32002)',
      -32003 => 'RPC 参数无效 ($obj.$method, -32003)',
      -32600 => 'JSON-RPC 请求格式无效 (-32600)',
      -32601 => '路由器不支持方法 $obj.$method (-32601)',
      -32602 => 'RPC 请求参数无效 ($obj.$method, -32602)',
      -32603 => '路由器 uBus 内部错误 ($obj.$method, -32603)',
      -32700 => '路由器解析请求数据失败 (-32700)',
      _ => code != null ? '$rawMsg ($code)' : rawMsg,
    };
  }

  static String _ubusStatusLabel(int status, String obj, String method) {
    return switch (status) {
      1 => '无效的 RPC 命令 ($obj.$method, ubus $status)',
      2 => '参数格式无效 ($obj.$method, ubus $status)',
      3 => '路由器不支持方法 $obj.$method (ubus $status)',
      4 => obj == 'uci'
          ? 'UCI 配置项不存在 ($obj.$method, ubus $status)'
          : (obj == 'file'
                ? '目标文件不存在 ($obj.$method, ubus $status)'
                : '未找到接口对象 $obj (ubus $status)'),
      5 => '路由器未返回目标数据 ($obj.$method, ubus $status)',
      6 => obj == 'file'
          ? 'rpcd 未授权直接访问该文件路径 ($obj.$method, ubus $status)'
          : '访问权限不足或会话已过期 ($obj.$method, ubus $status)',
      7 => '路由器执行超时 ($obj.$method, ubus $status)',
      _ => 'ubus 返回错误码 $status ($obj.$method)',
    };
  }

  Future<void> login({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    _baseUrl = FormatUtils.normalizeBaseUrl(baseUrl);
    _username = username.trim().isEmpty ? 'root' : username.trim();
    _password = password;
    _sid = null;
    detectedMldWifi = false;

    final completer = Completer<void>();
    final flight = completer.future..ignore();
    _loginInFlight = flight;
    try {
      final res = await _rawCall(
        sid: _zeroSid,
        object: 'session',
        method: 'login',
        params: {'username': _username, 'password': _password},
      );
      final sid = asStr(res['ubus_rpc_session']);
      if (sid == null) {
        throw const UbusException('登录失败：未获取到会话令牌', authError: true);
      }
      _sid = sid;
      final acls = asMap(asMap(res['acls'])['ubus']);
      _aclObjects = acls.keys.toSet();
      final methodsMap = <String, Set<String>>{};
      acls.forEach((obj, rawMethods) {
        final set = <String>{};
        for (final item in asList(rawMethods)) {
          final m = item?.toString().trim() ?? '';
          if (m.isNotEmpty) set.add(m);
        }
        if (set.isNotEmpty) methodsMap[obj] = set;
      });
      _ubusAclMethods = methodsMap;
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_loginInFlight, flight)) {
        _loginInFlight = null;
      }
    }
  }

  Future<void> logout() async {
    final sid = _sid;
    _sid = null;
    _aclObjects = const {};
    _ubusAclMethods = const {};
    _sshStagedUciConfigs.clear();
    detectedMldWifi = false;
    if (sid != null && sid.isNotEmpty) {
      try {
        await _rawCall(sid: sid, object: 'session', method: 'destroy');
      } catch (_) {}
    }
  }

  Future<void> _deduplicatedRelogin({String? failedSid}) async {
    if (_disposed) {
      throw const UbusException('客户端会话已关闭');
    }
    // If another request already rotated the session after `failedSid`, reuse
    // the fresh session instead of logging in redundantly.
    if (failedSid != null &&
        _sid != null &&
        _sid!.isNotEmpty &&
        _sid != failedSid) {
      return;
    }
    final existing = _loginInFlight;
    if (existing != null) {
      await existing;
      return;
    }
    await login(baseUrl: _baseUrl, username: _username, password: _password);
  }

  Future<Map<String, dynamic>> call(
    String object,
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    if (_disposed) {
      throw const UbusException('客户端会话已关闭');
    }
    var sid = _sid;
    if (sid == null || sid.isEmpty) {
      if (_username.isNotEmpty && (_password.isNotEmpty || postOverride != null)) {
        await _deduplicatedRelogin();
        sid = _sid;
      }
      if (sid == null || sid.isEmpty) {
        throw const UbusException('尚未登录路由器', authError: true);
      }
    }
    final usedSid = sid;

    // Special-case `uci.commit`:
    // 1. If preceding `uci.set`/`add`/`delete` for this config fell back to SSH
    //    (staging into `/tmp/.uci`), commit via SSH so deltas match.
    // 2. Modern OpenWrt / ImmortalWrt `luci-base.json` grants `uci.apply`
    //    rather than `uci.commit`. Calling `uci.commit` first and rotating SID
    //    on `-32002` would abandon the session's `/tmp/run/rpcd/uci-<sid>`
    //    delta directory! Always try `uci.apply(rollback: false)` on the SAME
    //    `usedSid` before relogin or SSH fallback.
    if (object == 'uci' && method == 'commit') {
      return _callUciCommit(usedSid: usedSid, params: params);
    }

    try {
      return await _rawCall(
        sid: usedSid,
        object: object,
        method: method,
        params: params,
      );
    } on UbusException catch (e) {
      // If `session.login` already told us this ubus method is outside the
      // session ACL (e.g. `file.read` / `file.exec`), try SSH fallback first
      // without rotating `_sid` (which would orphan any staged ubus UCI delta).
      if ((e.code == -32002 || e.code == 6) &&
          _ubusAclMethods.isNotEmpty &&
          !_hasUbusMethodAcl(object, method)) {
        final sshRes = await _trySshFallbackForUbus(object, method, params);
        if (sshRes != null) return sshRes;
      }
      // `-32002` or status 6 can mean either an expired session OR an rpcd ACL
      // restriction on a valid session. Check whether another request already
      // rotated the SID; otherwise re-login once (deduplicated) and retry once.
      if ((e.authError || e.accessDenied || e.code == -32002 || e.code == 6) &&
          _username.isNotEmpty) {
        await _deduplicatedRelogin(failedSid: usedSid);
        final freshSid = _sid;
        if (freshSid == null || freshSid.isEmpty) rethrow;
        try {
          return await _rawCall(
            sid: freshSid,
            object: object,
            method: method,
            params: params,
          );
        } on UbusException catch (retryErr) {
          // Even with a fresh valid session, ubus still returned -32002 or 6:
          // that proves an rpcd ACL restriction rather than an expired session.
          if (retryErr.code == -32002 || retryErr.code == 6) {
            final sshRes = await _trySshFallbackForUbus(object, method, params);
            if (sshRes != null) return sshRes;
            final codeTag = _formatErrorCodeSuffix(retryErr.code);
            throw UbusException(
              object == 'file'
                  ? 'rpcd 未授权直接访问该文件路径 ($object.$method)$codeTag'
                  : '路由器 rpcd 未授权执行 $object.$method（请确认路由器 SSH 密码或私钥已配置）$codeTag',
              code: retryErr.code,
              authError: false,
              accessDenied: true,
            );
          }
          rethrow;
        }
      }
      rethrow;
    }
  }

  /// Commits staged UCI changes reliably across both classic OpenWrt
  /// (`uci.commit`), modern ImmortalWrt/OpenWrt (`uci.apply` with
  /// `rollback: false` on the same RPC session), and SSH fallback (`/tmp/.uci`).
  Future<Map<String, dynamic>> _callUciCommit({
    required String usedSid,
    required Map<String, dynamic> params,
  }) async {
    _lastUciCommitTriggeredReload = false;
    final cfg = asStr(params['config']) ?? '';
    if (cfg.isNotEmpty && _sshStagedUciConfigs.remove(cfg)) {
      final sshRes = await _trySshFallbackForUbus('uci', 'commit', params);
      if (sshRes != null) return sshRes;
    }

    Future<Map<String, dynamic>> runApplyOnSid(String sid) async {
      try {
        final res = await _rawCall(
          sid: sid,
          object: 'uci',
          method: 'apply',
          params: const {'rollback': false},
        );
        _lastUciCommitTriggeredReload = true;
        return res;
      } on UbusException catch (e) {
        // `rpcd/uci.c` returns UBUS_STATUS_NO_DATA (5) when no options changed
        // (e.g. user clicked Save with identical values). Treat as a clean no-op.
        if (e.code == 5) return const {};
        rethrow;
      }
    }

    final preferApply =
        _ubusAclMethods.isNotEmpty &&
        !_hasUbusMethodAcl('uci', 'commit') &&
        _hasUbusMethodAcl('uci', 'apply');

    if (preferApply) {
      try {
        return await runApplyOnSid(usedSid);
      } on UbusException catch (e) {
        if (e.code != -32002 && e.code != 6) rethrow;
      }
    } else {
      try {
        return await _rawCall(
          sid: usedSid,
          object: 'uci',
          method: 'commit',
          params: params,
        );
      } on UbusException catch (e) {
        if (e.code != -32002 && e.code != 6) rethrow;
        // Try `uci.apply` on the EXACT same `usedSid` before rotating session!
        try {
          return await runApplyOnSid(usedSid);
        } on UbusException catch (applyErr) {
          if (applyErr.code != -32002 && applyErr.code != 6) rethrow;
        }
      }
    }

    // Both `uci.commit` and `uci.apply` returned -32002/6 on `usedSid`.
    // Try SSH fallback first if ACL doesn't allow either, else relogin once.
    if (_ubusAclMethods.isNotEmpty &&
        !_hasUbusMethodAcl('uci', 'commit') &&
        !_hasUbusMethodAcl('uci', 'apply')) {
      final sshRes = await _trySshFallbackForUbus('uci', 'commit', params);
      if (sshRes != null) return sshRes;
    }

    if (_username.isNotEmpty) {
      await _deduplicatedRelogin(failedSid: usedSid);
      final freshSid = _sid;
      if (freshSid != null && freshSid.isNotEmpty) {
        try {
          if (_ubusAclMethods.isNotEmpty &&
              !_hasUbusMethodAcl('uci', 'commit') &&
              _hasUbusMethodAcl('uci', 'apply')) {
            return await runApplyOnSid(freshSid);
          }
          return await _rawCall(
            sid: freshSid,
            object: 'uci',
            method: 'commit',
            params: params,
          );
        } on UbusException catch (retryErr) {
          if (retryErr.code == -32002 || retryErr.code == 6) {
            try {
              return await runApplyOnSid(freshSid);
            } on UbusException catch (applyErr2) {
              if (applyErr2.code != -32002 && applyErr2.code != 6) rethrow;
            }
            final sshRes = await _trySshFallbackForUbus('uci', 'commit', params);
            if (sshRes != null) return sshRes;
            throw UbusException(
              '路由器 rpcd 未授权执行 uci.commit（请确认路由器 SSH 密码或私钥已配置）',
              code: retryErr.code,
              authError: false,
              accessDenied: true,
            );
          }
          rethrow;
        }
      }
    }

    final sshRes = await _trySshFallbackForUbus('uci', 'commit', params);
    if (sshRes != null) return sshRes;
    throw const UbusException(
      '路由器 rpcd 未授权执行 uci.commit（请确认路由器 SSH 密码或私钥已配置）',
      code: 6,
      authError: false,
      accessDenied: true,
    );
  }

  /// Transparent SSH fallback when OpenWrt `rpcd` ACL rejects `file.*`, `uci.*`,
  /// `rc.init`, or `network.reload` (returns `-32002` or status `6`).
  Future<Map<String, dynamic>?> _trySshFallbackForUbus(
    String object,
    String method,
    Map<String, dynamic> params,
  ) async {
    if (postOverride != null) return null;
    final profile = sshProfileProvider?.call();
    if (profile == null) return null;
    if (profile.password.isEmpty && !profile.hasPrivateKey) return null;

    String? shellCmd;
    if (object == 'file' && method == 'exec') {
      final cmd = asStr(params['command']) ?? '';
      if (cmd.isEmpty) return null;
      final args = asList(params['params']).map((e) => e.toString()).toList();
      final parts = [shellQuote(cmd), for (final a in args) shellQuote(a)];
      shellCmd = parts.join(' ');
      try {
        final r = await sshService.runCommand(
          profile,
          shellCmd,
          timeout: const Duration(seconds: 90),
        );
        return {
          'code': r.exitCode,
          'stdout': r.stdout,
          'stderr': r.stderr,
        };
      } catch (_) {
        return null;
      }
    }

    if (object == 'file' && method == 'write') {
      final path = asStr(params['path']) ?? '';
      if (path.isEmpty) return null;
      final rawData = params['data']?.toString() ?? '';
      final isB64 = asBool(params['base64']);
      final b64 = isB64 ? rawData : base64Encode(utf8.encode(rawData));
      final mode = asInt(params['mode']);
      final qPath = shellQuote(path);
      final chmodPart = mode != null
          ? ' && chmod ${mode.toRadixString(8)} $qPath'
          : '';
      shellCmd = "printf '%s' ${shellQuote(b64)} | base64 -d > $qPath$chmodPart";
      try {
        final r = await sshService.runCommand(profile, shellCmd);
        if (r.ok) return const {};
      } catch (_) {}
      return null;
    }

    if (object == 'file' && method == 'read') {
      final path = asStr(params['path']) ?? '';
      if (path.isEmpty) return null;
      final isB64 = asBool(params['base64']);
      final qPath = shellQuote(path);
      shellCmd = isB64 ? 'base64 $qPath' : 'cat $qPath';
      try {
        final r = await sshService.runCommand(profile, shellCmd);
        if (r.ok) return {'data': r.stdout};
      } catch (_) {}
      return null;
    }

    if (object == 'uci') {
      final cfg = asStr(params['config']) ?? '';
      if (cfg.isEmpty) return null;
      if (method == 'set') {
        final sec = asStr(params['section']) ?? '';
        final values = asMap(params['values']);
        if (sec.isEmpty || values.isEmpty) return const {};
        final cmds = <String>[];
        values.forEach((k, v) {
          final target = '$cfg.$sec.$k';
          if (v is List) {
            cmds.add('uci -q delete ${shellQuote(target)} || true');
            for (final item in v) {
              cmds.add(
                'uci add_list ${shellQuote('$target=${item.toString()}')}',
              );
            }
          } else {
            cmds.add('uci set ${shellQuote('$target=${v?.toString() ?? ''}')}');
          }
        });
        try {
          final r = await sshService.runCommand(profile, cmds.join(' && '));
          if (r.ok) {
            _sshStagedUciConfigs.add(cfg);
            return const {};
          }
        } catch (_) {}
        return null;
      }
      if (method == 'add') {
        final type = asStr(params['type']) ?? '';
        if (type.isEmpty) return null;
        final values = asMap(params['values']);
        final cmds = <String>[
          'SEC=\$(uci add ${shellQuote(cfg)} ${shellQuote(type)})',
        ];
        values.forEach((k, v) {
          final key = shellQuote(k);
          if (v is List) {
            for (final item in v) {
              cmds.add(
                'uci add_list ${shellQuote(cfg)}."\${SEC}".$key=${shellQuote(item.toString())}',
              );
            }
          } else {
            cmds.add(
              'uci set ${shellQuote(cfg)}."\${SEC}".$key=${shellQuote(v?.toString() ?? '')}',
            );
          }
        });
        cmds.add('printf "%s" "\$SEC"');
        try {
          final r = await sshService.runCommand(profile, cmds.join(' && '));
          if (r.ok) {
            _sshStagedUciConfigs.add(cfg);
            return {'section': r.stdout.trim()};
          }
        } catch (_) {}
        return null;
      }
      if (method == 'delete') {
        final sec = asStr(params['section']) ?? '';
        if (sec.isEmpty) return null;
        final hasOptionsKey = params.containsKey('options');
        final hasOptionKey = params.containsKey('option');
        if (hasOptionsKey) {
          final opts = asList(params['options'])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (opts.isEmpty) return const {};
          // Delete each requested option individually; never fall back to
          // deleting the whole section when `options` is provided.
          final cmds = <String>[
            for (final o in opts)
              'uci -q delete ${shellQuote('$cfg.$sec.$o')}; rc=\$?; [ \$rc -eq 0 ] || [ \$rc -eq 1 ]',
          ];
          try {
            final r = await sshService.runCommand(profile, cmds.join(' && '));
            if (r.ok) {
              _sshStagedUciConfigs.add(cfg);
              return const {};
            }
          } catch (_) {}
          return null;
        }
        if (hasOptionKey) {
          final opt = asStr(params['option']) ?? '';
          if (opt.isEmpty) return const {};
          try {
            final r = await sshService.runCommand(
              profile,
              'uci -q delete ${shellQuote('$cfg.$sec.$opt')}; rc=\$?; [ \$rc -eq 0 ] || [ \$rc -eq 1 ]',
            );
            if (r.ok) {
              _sshStagedUciConfigs.add(cfg);
              return const {};
            }
          } catch (_) {}
          return null;
        }
        // Explicit whole-section deletion only when neither `option` nor
        // `options` was specified.
        try {
          final r = await sshService.runCommand(
            profile,
            'uci -q delete ${shellQuote('$cfg.$sec')}',
          );
          if (r.ok) {
            _sshStagedUciConfigs.add(cfg);
            return const {};
          }
        } catch (_) {}
        return null;
      }
      if (method == 'commit') {
        try {
          final r = await sshService.runCommand(
            profile,
            'uci commit ${shellQuote(cfg)}',
          );
          if (r.ok) return const {};
        } catch (_) {}
        return null;
      }
    }

    if (object == 'rc' && method == 'init') {
      final name = asStr(params['name']) ?? '';
      final action = asStr(params['action']) ?? '';
      if (name.isEmpty || action.isEmpty) return null;
      try {
        final r = await sshService.runCommand(
          profile,
          '/etc/init.d/${shellQuote(name)} ${shellQuote(action)}',
        );
        if (r.ok) return const {};
      } catch (_) {}
      return null;
    }

    if (object == 'network' && method == 'reload') {
      try {
        final r = await sshService.runCommand(
          profile,
          '/etc/init.d/network reload',
        );
        if (r.ok) return const {};
      } catch (_) {}
      return null;
    }

    return null;
  }

  // ==================== MaoFan RPCs ====================

  Future<SnapshotResponse> fetchSnapshot({bool includeHistory = false}) async {
    final data = await call('maofan', 'snapshot', {'history': includeHistory});
    return SnapshotResponse.fromJson(data);
  }

  /// Fetches `maofan.snapshot` and returns both the parsed model and raw JSON
  /// map so `RouterStore` can verify MaoFan + hydrate/cache in a single RPC.
  Future<({SnapshotResponse snapshot, Map<String, dynamic> raw})>
  fetchSnapshotWithRaw({bool includeHistory = false}) async {
    try {
      final data = await call('maofan', 'snapshot', {'history': includeHistory});
      if (!SnapshotResponse.isValidPayload(data)) {
        throw const UbusException('$maofanRequiredMessage (ubus 4)', code: 4);
      }
      var raw = data;
      var snap = SnapshotResponse.fromJson(raw);
      if (snap.radios.isEmpty) {
        try {
          final mtwifiRadios = await fetchMtwifiRadioSummaries();
          if (mtwifiRadios.isNotEmpty) {
            raw = {...raw, 'radios': mtwifiRadios};
            snap = SnapshotResponse.fromJson(raw);
          }
        } catch (_) {}
      }
      if (snap.radios.any((r) => isMldWirelessDevice(r.device))) {
        detectedMldWifi = true;
      }
      return (snapshot: snap, raw: raw);
    } on UbusException catch (e) {
      if (isMissingObjectCode(e.code)) {
        final code = e.code ?? 4;
        throw UbusException(
          '$maofanRequiredMessage${_formatErrorCodeSuffix(code)}',
          code: code,
        );
      }
      rethrow;
    }
  }

  /// Builds a lightweight OpenWrt fallback snapshot from standard built-in uBus
  /// services (`system.board`, `system.info`, `network.interface.dump`,
  /// `network.wireless.status`) so routers without MaoFan can still connect
  /// while showing the persistent MaoFan install prompt banner.
  Future<({SnapshotResponse snapshot, Map<String, dynamic> raw})>
  fetchOpenWrtFallbackSnapshot() async {
    Map<String, dynamic> board = const {};
    Map<String, dynamic> info = const {};
    Map<String, dynamic> ifaceDump = const {};
    Map<String, dynamic> wifiStatus = const {};

    await Future.wait<void>([
      call('system', 'board').then((v) => board = v).catchError((_) => const <String, dynamic>{}),
      call('system', 'info').then((v) => info = v).catchError((_) => const <String, dynamic>{}),
      call('network.interface', 'dump').then((v) => ifaceDump = v).catchError((_) => const <String, dynamic>{}),
      call('network.wireless', 'status').then((v) => wifiStatus = v).catchError((_) => const <String, dynamic>{}),
    ]);

    final releaseMap = asMap(board['release']);
    final model = asStr(board['model']) ??
        asStr(board['board_name']) ??
        asStr(board['hostname']) ??
        'OpenWrt Router';
    final releaseDesc = asStr(releaseMap['description']) ??
        asStr(releaseMap['version']) ??
        'OpenWrt';
    final uptime = asInt(info['uptime']) ?? 0;
    final memMap = asMap(info['memory']);

    final wans = <Map<String, dynamic>>[];
    for (final rawIface in asList(ifaceDump['interface'])) {
      final m = asMap(rawIface);
      final name = asStr(m['interface']) ?? '';
      if (name.isEmpty || name == 'loopback' || name == 'lan') continue;
      if (!name.toLowerCase().contains('wan') &&
          asStr(m['proto']) != 'pppoe' &&
          asStr(m['proto']) != 'dhcp') {
        continue;
      }
      final ipv4List = asList(m['ipv4-address']);
      final firstIp = ipv4List.isNotEmpty
          ? asStr(asMap(ipv4List.first)['address'])
          : null;
      final routes = asList(m['route']);
      String? gw;
      for (final r in routes) {
        final rm = asMap(r);
        if (asStr(rm['target']) == '0.0.0.0') {
          gw = asStr(rm['nexthop']);
          break;
        }
      }
      wans.add({
        'name': name,
        'label': name.toUpperCase(),
        'role': 'wan',
        'up': asBool(m['up']),
        'device': asStr(m['l3_device']) ?? asStr(m['device']) ?? name,
        'proto': asStr(m['proto']) ?? '',
        'uptime': asInt(m['uptime']) ?? 0,
        'ip': ?firstIp,
        'gateway': ?gw,
        'dns': asList(m['dns-server']).map((e) => e.toString()).toList(),
      });
    }

    final primaryWan = wans.isNotEmpty
        ? wans.firstWhere(
            (w) => w['up'] == true,
            orElse: () => wans.first,
          )
        : <String, dynamic>{
            'name': 'wan',
            'role': 'wan',
            'up': false,
          };

    final radios = <Map<String, dynamic>>[];
    wifiStatus.forEach((radioName, radioVal) {
      final rm = asMap(radioVal);
      final cfg = asMap(rm['config']);
      final bandRaw = (asStr(cfg['band']) ?? '').toLowerCase();
      final band = bandRaw.contains('6')
          ? '6 GHz'
          : (bandRaw.contains('5') ? '5 GHz' : '2.4 GHz');
      final channel = asInt(cfg['channel']);
      final htmode = asStr(cfg['htmode']);
      for (final rawIf in asList(rm['interfaces'])) {
        final im = asMap(rawIf);
        final icfg = asMap(im['config']);
        final ssid = asStr(icfg['ssid']) ?? '';
        if (ssid.isEmpty) continue;
        radios.add({
          'device': asStr(im['ifname']) ?? radioName,
          'ssid': ssid,
          'band': band,
          'channel': ?channel,
          'htmode': ?htmode,
          'encryption': asStr(icfg['encryption']) ?? 'none',
          'clients': 0,
        });
      }
    });

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final raw = <String, dynamic>{
      'time': nowSec,
      'uptime': uptime,
      'board': {
        'model': model,
        'hostname': asStr(board['hostname']) ?? model,
        'release': releaseDesc,
      },
      'wan': primaryWan,
      'wans': wans,
      'memory': memMap.isNotEmpty
          ? memMap
          : const {'total': 0, 'free': 0, 'available': 0},
      'radios': radios,
      'clients': const <dynamic>[],
      'offline_clients': const <dynamic>[],
      'ports': const <dynamic>[],
      'usb_ports': const <dynamic>[],
      'connections': const {'count': 0, 'max': 0},
      'update': const {'enabled': false, 'version': ''},
    };
    if (radios.isEmpty) {
      try {
        final mtwifiRadios = await fetchMtwifiRadioSummaries();
        if (mtwifiRadios.isNotEmpty) raw['radios'] = mtwifiRadios;
      } catch (_) {}
    }
    return (snapshot: SnapshotResponse.fromJson(raw), raw: raw);
  }

  /// Starts MaoFan 1.2.0+ background online upgrade (`maofan.upgrade_start`).
  Future<({bool ok, bool started, bool running, bool unsupported, String message})>
  startMaofanUpgrade({
    bool useMirror = true,
    String target = '',
  }) async {
    try {
      final res = await call('maofan', 'upgrade_start', {
        'use_mirror': useMirror,
        'target': target.trim().replaceFirst(RegExp(r'^[vV]'), ''),
      });
      final ok = asBool(res['ok'], fallback: true);
      final started = asBool(res['started']);
      final running = asBool(res['running']);
      final msg = asStr(res['error']) ??
          asStr(res['message']) ??
          (started ? '已启动后台在线升级' : (running ? '升级任务正在进行中' : '无法启动在线升级'));
      return (
        ok: ok,
        started: started,
        running: running,
        unsupported: false,
        message: msg,
      );
    } on UbusException catch (e) {
      if (e.code == 3 || e.code == 4) {
        return (
          ok: false,
          started: false,
          running: false,
          unsupported: true,
          message: '当前路由器上的 MaoFan 版本尚未内置在线升级接口（需 v1.2.0+）',
        );
      }
      return (
        ok: false,
        started: false,
        running: false,
        unsupported: false,
        message: e.message,
      );
    }
  }

  /// Polls MaoFan 1.2.0+ online upgrade progress (`maofan.upgrade_status`).
  Future<MaofanUpgradeStatus> fetchMaofanUpgradeStatus() async {
    try {
      final res = await call('maofan', 'upgrade_status', const {});
      return MaofanUpgradeStatus.fromJson(res);
    } on UbusException catch (e) {
      if (e.code == 3 || e.code == 4) {
        return const MaofanUpgradeStatus(
          ok: false,
          state: 'idle',
          unsupported: true,
          message: '当前路由器 MaoFan 未提供在线升级接口（需 v1.2.0+）',
        );
      }
      rethrow;
    }
  }

  /// Parses an installed package's version string from OpenWrt/ImmortalWrt
  /// package database text (`/lib/apk/db/installed`, `/usr/lib/opkg/status`,
  /// `apk info -v`, `opkg list-installed`, or `package-manager-call` JSON).
  static String? extractPackageVersionFromData(
    String raw,
    String packageName,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || packageName.isEmpty) return null;

    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final m = asMap(item);
              if (asStr(m['name']) == packageName) {
                final v = asStr(m['version']);
                if (v != null && v.isNotEmpty) return v.trim();
              }
            }
          }
        }
      } catch (_) {}
    }

    final apkHeader = 'P:$packageName';
    final opkgHeader = 'Package: $packageName';
    final escaped = RegExp.escape(packageName);
    final opkgLineRe = RegExp('^$escaped\\s*-\\s*([^\\s]+)');
    final apkLineRe = RegExp('^$escaped-([vV]?\\d[^\\s]*)');
    var inApk = false;
    var inOpkg = false;
    for (final rawLine in trimmed.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        inApk = false;
        inOpkg = false;
        continue;
      }
      if (line == apkHeader) {
        inApk = true;
        continue;
      }
      if (inApk && line.startsWith('V:')) {
        final v = line.substring(2).trim();
        if (v.isNotEmpty) return v;
      }
      if (line == opkgHeader) {
        inOpkg = true;
        continue;
      }
      if (inOpkg && line.startsWith('Version:')) {
        final v = line.substring('Version:'.length).trim();
        if (v.isNotEmpty) return v;
      }
      if (line.startsWith(packageName)) {
        final opkgMatch = opkgLineRe.firstMatch(line);
        if (opkgMatch != null) return opkgMatch.group(1)!.trim();
        final apkMatch = apkLineRe.firstMatch(line);
        if (apkMatch != null) return apkMatch.group(1)!.trim();
      }
    }
    return null;
  }

  /// Looks up the first matching package version from `/lib/apk/db/installed`
  /// and `/usr/lib/opkg/status` without shelling out.
  Future<String?> detectPackageVersion(List<String> packageNames) async {
    for (final dbPath in const [
      '/lib/apk/db/installed',
      '/usr/lib/opkg/status',
    ]) {
      try {
        final res = await call('file', 'read', {'path': dbPath});
        final text = asRawStr(res['data']) ?? '';
        if (text.isEmpty) continue;
        for (final pkg in packageNames) {
          final v = extractPackageVersionFromData(text, pkg);
          if (v != null && v.isNotEmpty) return v;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Best-effort detection of the installed MaoFan package/UI version on router.
  Future<String> detectMaofanInstalledVersion() async {
    // 1. Check dashboard.js VERSION constant (present in luci-app-maofan).
    try {
      final res = await call('file', 'read', {
        'path': '/www/luci-static/resources/maofan/dashboard.js',
      });
      final data = asRawStr(res['data']) ?? '';
      final m = RegExp(
        r'''(?:var|const|let)\s+(?:MAOFAN_)?VERSION\s*=\s*['"]([0-9]+\.[0-9]+\.[0-9]+[^'"]*)['"]''',
      ).firstMatch(data);
      if (m != null) return m.group(1)!;
    } catch (_) {}

    // 2. Check APK / OPKG installed package databases.
    final pkgVer = await detectPackageVersion(const [
      'maofan-data',
      'luci-app-maofan',
      'luci-theme-maofan',
    ]);
    if (pkgVer != null) {
      final m = RegExp(r'([0-9]+\.[0-9]+\.[0-9]+)').firstMatch(pkgVer);
      return m?.group(1) ?? pkgVer;
    }
    return '';
  }

  Future<ConnectionsResponse> fetchConnections({
    String ip = '',
    String proto = '',
    String state = '',
    String q = '',
    int limit = 200,
    String? view,
    String? groupBy,
    String? scope,
    String? weight,
  }) async {
    final data = await call('maofan', 'connections', {
      'ip': ip,
      'proto': proto,
      'state': state,
      'q': q,
      'limit': limit,
      if (view != null && view.isNotEmpty) 'view': view,
      if (groupBy != null && groupBy.isNotEmpty) 'group_by': groupBy,
      if (scope != null && scope.isNotEmpty) 'scope': scope,
      if (weight != null && weight.isNotEmpty) 'weight': weight,
    });
    return ConnectionsResponse.fromJson(data);
  }

  /// Exports MaoFan v1.3.0 settings and custom device metadata as JSON
  /// (`maofan.config_export`, schema `maofan-backup-v1`).
  Future<({bool ok, bool unsupported, Map<String, dynamic>? payload, String? error})>
  exportMaofanConfig() async {
    try {
      final res = await call('maofan', 'config_export', const {});
      if (asBool(res['ok'], fallback: res['schema'] != null)) {
        return (ok: true, unsupported: false, payload: res, error: null);
      }
      return (
        ok: false,
        unsupported: false,
        payload: null,
        error: asStr(res['error']) ?? '导出配置失败',
      );
    } on UbusException catch (e) {
      if (e.code == 3 || e.code == 4 || e.code == -32601 || e.code == -32000) {
        return (
          ok: false,
          unsupported: true,
          payload: null,
          error: '当前路由器 MaoFan 版本不支持配置导出（需 v1.3.0+）',
        );
      }
      rethrow;
    }
  }

  /// Imports MaoFan v1.3.0 backup JSON (`maofan.config_import`).
  Future<({
    bool ok,
    bool unsupported,
    int importedDevices,
    bool updatedSettings,
    String? error,
  })> importMaofanConfig(String payloadJson) async {
    try {
      final res = await call('maofan', 'config_import', {
        'payload': payloadJson,
      });
      return (
        ok: asBool(res['ok']),
        unsupported: false,
        importedDevices: asInt(res['imported_devices']) ?? 0,
        updatedSettings: asBool(res['updated_settings']),
        error: asStr(res['error']),
      );
    } on UbusException catch (e) {
      if (e.code == 3 || e.code == 4 || e.code == -32601 || e.code == -32000) {
        return (
          ok: false,
          unsupported: true,
          importedDevices: 0,
          updatedSettings: false,
          error: '当前路由器 MaoFan 版本不支持配置恢复（需 v1.3.0+）',
        );
      }
      rethrow;
    }
  }

  Future<({bool ok, String? error})> saveDevice({
    required String mac,
    required String name,
    required String icon,
    String access = 'auto',
  }) async {
    final cleanAccess = access.trim().isEmpty ? 'auto' : access.trim();
    final res = await call('maofan', 'device_save', {
      'mac': mac,
      'name': name,
      'icon': icon,
      'access': cleanAccess,
    });
    return (ok: asBool(res['ok']), error: asStr(res['error']));
  }

  Future<StaticIpResponse> getStaticIp(String mac) async {
    final res = await call('maofan', 'static_ip_get', {'mac': mac});
    return StaticIpResponse.fromJson(res);
  }

  Future<({bool ok, String? error})> saveStaticIp({
    required String mac,
    required String action,
    String ip = '',
    String name = '',
    String gatewayMode = 'inherit',
    String dnsMode = 'inherit',
    String dns = '',
  }) async {
    final res = await call('maofan', 'static_ip_save', {
      'mac': mac,
      'action': action,
      'ip': ip,
      'name': name,
      'gateway_mode': gatewayMode,
      'dns_mode': dnsMode,
      'dns': dns,
    });
    return (ok: asBool(res['ok']), error: asStr(res['error']));
  }

  Future<({bool ok, bool restarted, String? error})> saveSettings({
    required String wan,
    required String navLayout,
    required String tempLayout,
    required String brandTitle,
    required String wallpaperMode,
    required bool updateCheck,
  }) async {
    final res = await call('maofan', 'settings_save', {
      'wan': wan,
      'nav_layout': navLayout,
      'temp_layout': tempLayout,
      'brand_title': brandTitle,
      'wallpaper_mode': wallpaperMode,
      'update_check': updateCheck,
    });
    return (
      ok: asBool(res['ok']),
      restarted: asBool(res['restarted']),
      error: asStr(res['error']),
    );
  }

  /// Reads MaoFan v1.2.0 `option wifi_query` (`auto` | `ubus` | `cli`) from
  /// `/etc/config/maofan`. Returns `'auto'` if absent or unreadable.
  Future<String> fetchMaofanWifiQuery() async {
    try {
      final res = await call('uci', 'get', {
        'config': 'maofan',
        'section': 'main',
        'option': 'wifi_query',
      });
      final raw = (asStr(res['value']) ?? '').trim().toLowerCase();
      if (raw == 'ubus' || raw == 'cli') return raw;
      return 'auto';
    } catch (_) {
      return 'auto';
    }
  }

  /// Persists MaoFan v1.2.0 `option wifi_query` (`auto` | `ubus` | `cli`) via
  /// UCI and reloads `maofan-collector` if available.
  Future<({bool ok, String? error})> saveMaofanWifiQuery(String mode) async {
    final clean = switch (mode.trim().toLowerCase()) {
      'ubus' => 'ubus',
      'cli' => 'cli',
      _ => 'auto',
    };
    try {
      await call('uci', 'set', {
        'config': 'maofan',
        'section': 'main',
        'values': {'wifi_query': clean},
      });
      await call('uci', 'commit', {'config': 'maofan'});
      try {
        await call('rc', 'init', {
          'name': 'maofan-collector',
          'action': 'restart',
        });
      } catch (_) {}
      return (ok: true, error: null);
    } catch (e) {
      return (ok: false, error: e.toString());
    }
  }

  Future<({bool started, String? reason})> startNatTest() async {
    final res = await call('maofan', 'nat_start');
    return (started: asBool(res['started']), reason: asStr(res['reason']));
  }

  // ==================== Native OpenWrt RPCs ====================

  Future<void> _reloadNetwork() async {
    try {
      await call('network', 'reload');
      return;
    } catch (_) {}
    try {
      await call('rc', 'init', {'name': 'network', 'action': 'reload'});
      return;
    } catch (_) {}
    await call('network.wireless', 'reconf');
  }

  Future<List<WifiConfigItem>> fetchWifiConfigs(
    List<RadioSummary> liveRadios,
  ) async {
    Map<String, dynamic> uciRes = const {};
    Object? uciError;
    try {
      uciRes = await call('uci', 'get', {'config': 'wireless'});
    } catch (error) {
      uciError = error;
    }
    Map<String, dynamic> liveStatus = const {};
    // luci-rpc.getWirelessDevices is allowed in default rpcd ACLs where
    // network.wireless.status is often restricted (status 6).
    try {
      liveStatus = await call('luci-rpc', 'getWirelessDevices');
    } catch (_) {
      try {
        liveStatus = await call('network.wireless', 'status');
      } catch (_) {}
    }

    var items = parseWifiConfigs(uciRes, liveStatus, liveRadios);
    final mtwifiDevices = <String>{};
    for (final entry in asMap(uciRes['values']).entries) {
      final section = asMap(entry.value);
      if (asStr(section['.type']) != 'wifi-device') continue;
      final type = (asStr(section['type']) ?? '').toLowerCase();
      final vendor = (asStr(section['vendor']) ?? '').toLowerCase();
      if (type == 'mtwifi' ||
          type == 'mt_wifi' ||
          RegExp(r'^mt\d').hasMatch(type) ||
          vendor == 'ralink') {
        mtwifiDevices.add(entry.key);
      }
    }
    if (items.isEmpty ||
        mtwifiDevices.isNotEmpty ||
        liveRadios.any((radio) => isMtwifiWirelessDevice(radio.device))) {
      List<WifiConfigItem>? mtwifi;
      try {
        mtwifi = await fetchMtwifiConfigs(liveRadios);
      } catch (_) {
        if (mtwifiDevices.isNotEmpty || uciError != null) rethrow;
      }
      if (mtwifi != null && mtwifi.isNotEmpty) {
        final ifnames = mtwifi.map((item) => item.liveIfname).toSet();
        items = [
          ...mtwifi,
          ...items.where((item) =>
              !mtwifiDevices.contains(item.deviceSection) &&
              !ifnames.contains(item.liveIfname)),
        ];
        items.sort((left, right) {
          if (left.is5g != right.is5g) return left.is5g ? -1 : 1;
          return left.ssid.compareTo(right.ssid);
        });
      } else if (uciError != null) {
        throw uciError;
      }
    }

    // Detect Wi-Fi 7 MLO interfaces (`mld-*`) before issuing any direct ubus
    // `iwinfo` RPC that could crash `rpcd-mod-iwinfo` (MaoFan Issue #11).
    if (liveRadios.any((r) => isMldWirelessDevice(r.device)) ||
        items.any(
          (it) =>
              isMldWirelessDevice(it.liveIfname) ||
              isMldWirelessDevice(it.deviceSection),
        )) {
      detectedMldWifi = true;
    }

    // If any active AP still has 0 clients and we know its live ifname (or no
    // snapshot radios matched), query iwinfo.assoclist directly for ground truth
    // (skipped on Wi-Fi 7 MLO routers where ubus iwinfo crashes rpcd).
    final liveByDev = {for (final r in liveRadios) r.device: r};
    final enriched = <WifiConfigItem>[];
    for (final item in items) {
      final ifname = item.liveIfname;
      if (!detectedMldWifi &&
          !item.disabled &&
          ifname != null &&
          ifname.isNotEmpty &&
          !isMldWirelessDevice(ifname) &&
          !liveByDev.containsKey(ifname)) {
        try {
          final assoc = await call('iwinfo', 'assoclist', {'device': ifname});
          final count = asList(assoc['results']).length;
          enriched.add(item.copyWithLive(liveClients: count));
          continue;
        } catch (_) {}
      }
      enriched.add(item);
    }
    return enriched;
  }

  /// Matches a UCI [WifiConfigItem] against live [RadioSummary] entries from
  /// `maofan.snapshot`, using multiple fallbacks when `network.wireless` ACL is
  /// unavailable.
  static RadioSummary? matchRadioForWifi(
    WifiConfigItem item,
    List<RadioSummary> liveRadios,
  ) {
    if (liveRadios.isEmpty) return null;
    // 1. Exact ifname match (e.g., phy0-ap0)
    if (item.liveIfname != null && item.liveIfname!.isNotEmpty) {
      for (final r in liveRadios) {
        if (r.device == item.liveIfname) return r;
      }
    }
    // 2. radioN -> phyN prefix + SSID match (e.g., radio2 <-> phy2-ap0)
    final radioMatch = RegExp(r'(\d+)$').firstMatch(item.deviceSection);
    if (radioMatch != null) {
      final idx = radioMatch.group(1)!;
      for (final r in liveRadios) {
        if ((r.device.startsWith('phy$idx-') || r.device == 'wlan$idx') &&
            r.ssid == item.ssid) {
          return r;
        }
      }
    }
    // 3. Exact SSID + band match (preferring channel match when present)
    final bySsidBand = liveRadios
        .where((r) => r.ssid == item.ssid && r.band == item.band)
        .toList();
    if (bySsidBand.length == 1) return bySsidBand.first;
    if (bySsidBand.length > 1) {
      final ch = int.tryParse(item.channel);
      if (ch != null) {
        for (final r in bySsidBand) {
          if (r.channel == ch) return r;
        }
      }
      if (radioMatch != null) {
        final idx = radioMatch.group(1)!;
        for (final r in bySsidBand) {
          if (r.device.contains(idx)) return r;
        }
      }
      return bySsidBand.first;
    }
    // 4. Unique SSID match across radios
    final bySsid = liveRadios.where((r) => r.ssid == item.ssid).toList();
    if (bySsid.length == 1) return bySsid.first;
    // 5. Fallback: radio index match even if SSID was just renamed
    if (radioMatch != null) {
      final idx = radioMatch.group(1)!;
      for (final r in liveRadios) {
        if (r.device.startsWith('phy$idx-') || r.device == 'wlan$idx') {
          return r;
        }
      }
    }
    return null;
  }

  static List<WifiConfigItem> parseWifiConfigs(
    Map<String, dynamic> uciRes,
    Map<String, dynamic> liveStatus,
    List<RadioSummary> liveRadios,
  ) {
    final values = asMap(uciRes['values']);
    final devices = <String, Map<String, dynamic>>{};
    final ifaces = <String, Map<String, dynamic>>{};
    values.forEach((secName, raw) {
      final sec = asMap(raw);
      final type = asStr(sec['.type']);
      if (type == 'wifi-device') {
        devices[secName] = sec;
      } else if (type == 'wifi-iface') {
        ifaces[secName] = sec;
      }
    });

    final liveBySection = <String, String>{};
    final liveMetaBySection = <String, Map<String, dynamic>>{};
    liveStatus.forEach((radioName, raw) {
      final radioObj = asMap(raw);
      for (final iface in asList(radioObj['interfaces'])) {
        final m = asMap(iface);
        final sec = asStr(m['section']);
        final ifname = asStr(m['ifname']);
        if (sec != null && ifname != null) {
          liveBySection[sec] = ifname;
        }
        if (sec != null) {
          final iwinfo = asMap(m['iwinfo']);
          if (iwinfo.isNotEmpty) {
            liveMetaBySection[sec] = iwinfo;
          }
        }
      }
    });

    final items = <WifiConfigItem>[];
    ifaces.forEach((secName, iface) {
      final devName = asStr(iface['device']) ?? '';
      final dev = devices[devName] ?? const <String, dynamic>{};
      final rawBand = (asStr(dev['band']) ?? '').toLowerCase();
      final band = rawBand == '5g' || rawBand.contains('5')
          ? '5 GHz'
          : rawBand == '6g'
          ? '6 GHz'
          : '2.4 GHz';
      final liveIf = liveBySection[secName];
      final iwinfoMeta = liveMetaBySection[secName];
      final draft = WifiConfigItem(
        ifaceSection: secName,
        deviceSection: devName,
        ssid: asStr(iface['ssid']) ?? secName,
        key: asStr(iface['key']) ?? '',
        encryption: asStr(iface['encryption']) ?? 'none',
        disabled: asBool(iface['disabled']) || asBool(dev['disabled']),
        hidden: asBool(iface['hidden']),
        band: band,
        channel: asStr(dev['channel']) ?? 'auto',
        htmode: asStr(dev['htmode']) ?? '',
        country: asStr(dev['country']) ?? 'CN',
        txpower: asStr(dev['txpower']) ?? '',
        liveIfname: liveIf,
        liveChannel: asInt(iwinfoMeta?['channel']),
        liveHtmode: asStr(iwinfoMeta?['htmode']),
      );
      final liveRadio = draft.disabled
          ? null
          : matchRadioForWifi(draft, liveRadios);
      items.add(
        draft.copyWithLive(
          liveIfname: liveIf ?? liveRadio?.device,
          liveClients: liveRadio?.clients ?? 0,
          liveChannel: liveRadio?.channel ?? draft.liveChannel,
          liveHtmode: liveRadio?.htmode ?? draft.liveHtmode,
          band: liveRadio?.band ?? draft.band,
        ),
      );
    });
    items.sort((a, b) {
      if (a.is5g != b.is5g) return a.is5g ? -1 : 1;
      return a.ssid.compareTo(b.ssid);
    });
    return items;
  }

  Future<void> toggleWifiInterface(String ifaceSection, bool disabled) async {
    if (ifaceSection.startsWith('mtwifi:')) {
      await toggleMtwifiInterface(ifaceSection, disabled);
      return;
    }
    await call('uci', 'set', {
      'config': 'wireless',
      'section': ifaceSection,
      'values': {'disabled': disabled ? '1' : '0'},
    });
    await call('uci', 'commit', {'config': 'wireless'});
    await _reloadNetwork();
  }

  Future<void> saveWifiConfig({
    required String ifaceSection,
    required String deviceSection,
    required String ssid,
    required String key,
    required String encryption,
    required bool disabled,
    required bool hidden,
    required String channel,
    required String htmode,
    required String country,
    required String txpower,
  }) async {
    if (ifaceSection.startsWith('mtwifi:')) {
      await saveMtwifiConfig(
        ifaceSection: ifaceSection,
        deviceSection: deviceSection,
        ssid: ssid,
        key: key,
        encryption: encryption,
        disabled: disabled,
        hidden: hidden,
        channel: channel,
        htmode: htmode,
        country: country,
        txpower: txpower,
      );
      return;
    }
    final ifaceValues = <String, dynamic>{
      'ssid': ssid,
      'encryption': encryption,
      'disabled': disabled ? '1' : '0',
      'hidden': hidden ? '1' : '0',
    };
    if (encryption != 'none') {
      ifaceValues['key'] = key;
    }
    await call('uci', 'set', {
      'config': 'wireless',
      'section': ifaceSection,
      'values': ifaceValues,
    });
    if (deviceSection.isNotEmpty) {
      final devValues = <String, dynamic>{
        'channel': channel.trim().isEmpty ? 'auto' : channel.trim(),
      };
      if (htmode.trim().isNotEmpty) devValues['htmode'] = htmode.trim();
      if (country.trim().isNotEmpty) devValues['country'] = country.trim();
      if (txpower.trim().isNotEmpty && txpower.trim() != 'auto') {
        devValues['txpower'] = txpower.trim();
      } else {
        try {
          await call('uci', 'delete', {
            'config': 'wireless',
            'section': deviceSection,
            'option': 'txpower',
          });
        } catch (_) {}
      }
      await call('uci', 'set', {
        'config': 'wireless',
        'section': deviceSection,
        'values': devValues,
      });
    }
    await call('uci', 'commit', {'config': 'wireless'});
    await _reloadNetwork();
  }

  Future<void> kickWirelessClient(String mac, List<String> radioDevices) async {
    Object? lastError;
    var kicked = false;
    for (final dev in radioDevices) {
      if (dev.isEmpty) continue;
      try {
        await call('hostapd.$dev', 'del_client', {
          'addr': mac,
          'reason': 5,
          'deauth': true,
          'ban_time': 15000,
        });
        kicked = true;
      } catch (e) {
        lastError = e;
      }
    }
    if (!kicked && lastError != null) {
      throw lastError;
    }
  }

  Future<void> wakeOnLan(String mac, {String iface = 'br-lan'}) async {
    await call('luci.wolultra', 'wake', {'iface': iface, 'mac': mac});
  }

  /// Parses `/proc/net/dev` into a map of netdev name -> [NetworkDeviceStats].
  static Map<String, NetworkDeviceStats> parseProcNetDev(String raw) {
    final out = <String, NetworkDeviceStats>{};
    for (final line in raw.split('\n')) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final name = line.substring(0, colon).trim();
      if (name.isEmpty) continue;
      final cols = line
          .substring(colon + 1)
          .trim()
          .split(RegExp(r'\s+'))
          .where((e) => e.isNotEmpty)
          .toList();
      if (cols.length < 12) continue;
      out[name] = NetworkDeviceStats(
        rxBytes: int.tryParse(cols[0]) ?? 0,
        rxPackets: int.tryParse(cols[1]) ?? 0,
        rxErrors: int.tryParse(cols[2]) ?? 0,
        rxDropped: int.tryParse(cols[3]) ?? 0,
        txBytes: int.tryParse(cols[8]) ?? 0,
        txPackets: int.tryParse(cols[9]) ?? 0,
        txErrors: int.tryParse(cols[10]) ?? 0,
        txDropped: int.tryParse(cols[11]) ?? 0,
      );
    }
    return out;
  }

  /// Fetches live kernel network device status & RX/TX counters via
  /// `network.device status`, falling back to `/proc/net/dev` for byte counters
  /// when `network.device` is unavailable or restricted by rpcd ACL.
  Future<Map<String, NetworkDeviceStatus>> fetchDeviceStatuses() async {
    final out = <String, NetworkDeviceStatus>{};
    try {
      final res = await call('network.device', 'status');
      res.forEach((key, raw) {
        if (key.isEmpty || raw is! Map) return;
        out[key] = NetworkDeviceStatus.fromJson(key, asMap(raw));
      });
    } catch (_) {}

    final hasAnyStats = out.values.any((d) => d.stats != null);
    if (!hasAnyStats) {
      try {
        final proc = await call('file', 'read', {'path': '/proc/net/dev'});
        final parsed = parseProcNetDev(asRawStr(proc['data']) ?? '');
        parsed.forEach((name, stats) {
          final existing = out[name];
          if (existing == null) {
            out[name] = NetworkDeviceStatus(
              name: name,
              up: stats.totalBytes > 0,
              carrier: stats.totalBytes > 0,
              stats: stats,
            );
          } else if (existing.stats == null) {
            out[name] = NetworkDeviceStatus(
              name: existing.name,
              up: existing.up,
              carrier: existing.carrier,
              mtu: existing.mtu,
              macAddr: existing.macAddr,
              speedRaw: existing.speedRaw,
              type: existing.type,
              bridgeMembers: existing.bridgeMembers,
              stats: stats,
            );
          }
        });
      } catch (_) {}
    }
    return out;
  }

  Future<List<NetworkInterfaceDetail>> fetchNetworkInterfaces({
    Map<String, NetworkDeviceStatus>? deviceStatuses,
  }) async {
    final dumpFuture = call('network.interface', 'dump');
    final uciFuture = call(
      'uci',
      'get',
      {'config': 'network'},
    ).catchError((_) => const <String, dynamic>{});
    final devFuture = deviceStatuses != null
        ? Future.value(deviceStatuses)
        : fetchDeviceStatuses().catchError(
            (_) => const <String, NetworkDeviceStatus>{},
          );
    final dump = await dumpFuture;
    final uciRes = await uciFuture;
    final devs = await devFuture;
    return parseNetworkInterfaces(dump, uciRes: uciRes, deviceStatuses: devs);
  }

  static List<NetworkInterfaceDetail> parseNetworkInterfaces(
    Map<String, dynamic> res, {
    Map<String, dynamic> uciRes = const {},
    Map<String, NetworkDeviceStatus> deviceStatuses = const {},
  }) {
    final uciValues = asMap(uciRes['values']);
    final uciByName = <String, InterfaceUciConfig>{};
    uciValues.forEach((secName, raw) {
      final sec = asMap(raw);
      if (asStr(sec['.type']) == 'interface') {
        uciByName[secName] = InterfaceUciConfig.fromUci(sec);
      }
    });

    final list = asList(res['interface'])
        .map((e) {
          final detail = NetworkInterfaceDetail.fromJson(asMap(e));
          final devStatus =
              (detail.l3Device != null
                  ? deviceStatuses[detail.l3Device!]
                  : null) ??
              (detail.device != null ? deviceStatuses[detail.device!] : null) ??
              deviceStatuses[detail.name];
          return detail.copyWith(
            uci: uciByName[detail.name],
            stats: devStatus?.stats,
            macAddr: devStatus?.macAddr,
            mtu: devStatus?.mtu,
          );
        })
        .where((e) => e.name.isNotEmpty && e.name != 'loopback')
        .toList();
    list.sort((a, b) {
      if (a.up != b.up) return a.up ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return list;
  }

  Future<void> saveInterfaceConfig({
    required String name,
    required InterfaceUciConfig config,
  }) async {
    final values = <String, dynamic>{
      'proto': config.proto,
      'auto': config.auto ? '1' : '0',
      'peerdns': config.peerdns ? '1' : '0',
      'defaultroute': config.defaultroute ? '1' : '0',
    };
    final toDelete = <String>[];

    void setOrDelete(String key, String raw) {
      final v = raw.trim();
      if (v.isNotEmpty) {
        values[key] = v;
      } else {
        toDelete.add(key);
      }
    }

    void setOrDeleteRaw(String key, String raw) {
      if (raw.isNotEmpty) {
        values[key] = raw;
      } else {
        toDelete.add(key);
      }
    }

    if (config.device.trim().isNotEmpty) {
      values['device'] = config.device.trim();
    }
    setOrDelete('mtu', config.mtu);
    setOrDelete('metric', config.metric);
    setOrDelete('macaddr', config.macaddr);

    if (config.dns.isNotEmpty) {
      values['dns'] = config.dns;
    } else {
      toDelete.add('dns');
    }

    switch (config.proto) {
      case 'static':
        setOrDelete('ipaddr', config.ipaddr);
        setOrDelete('netmask', config.netmask);
        setOrDelete('gateway', config.gateway);
        toDelete.addAll(['username', 'password']);
      case 'pppoe':
        setOrDeleteRaw('username', config.username);
        setOrDeleteRaw('password', config.password);
        values['ipv6'] = config.ipv6.trim().isEmpty ? 'auto' : config.ipv6.trim();
        toDelete.addAll(['ipaddr', 'netmask', 'gateway']);
      case 'dhcpv6':
        values['reqaddress'] = config.reqaddress;
        values['reqprefix'] = config.reqprefix;
        toDelete.addAll(['ipaddr', 'netmask', 'gateway', 'username', 'password']);
      default: // dhcp / none
        toDelete.addAll(['ipaddr', 'netmask', 'gateway', 'username', 'password']);
    }

    try {
      await call('uci', 'set', {
        'config': 'network',
        'section': name,
        'values': values,
      });
    } on UbusException catch (e) {
      if (e.code == 4) {
        throw UbusException(
          '接口 $name 为动态接口或未在 /etc/config/network 中定义，无法直接修改 UCI 配置',
          code: e.code,
        );
      }
      rethrow;
    }
    for (final key in toDelete) {
      try {
        await call('uci', 'delete', {
          'config': 'network',
          'section': name,
          'option': key,
        });
      } on UbusException catch (e) {
        // OpenWrt rpcd returns UBUS_STATUS_NOT_FOUND (4) or NO_DATA (5) when
        // an optional key does not exist; rethrow real errors (e.g. ACL 6).
        if (e.code != 4 && e.code != 5) rethrow;
      }
    }
    await call('uci', 'commit', {'config': 'network'});
    await _reloadNetwork();
  }

  Future<void> controlInterface(String name, String action) async {
    await call('network.interface.$name', action);
  }

  Future<List<UpnpRule>> fetchUpnpRules() async {
    final res = await call('luci.upnp', 'get_status');
    return parseUpnpRules(res);
  }

  static List<UpnpRule> parseUpnpRules(Map<String, dynamic> res) {
    return asList(res['rules'])
        .map((e) => UpnpRule.fromJson(asMap(e)))
        .where((e) => e.extPort > 0 || e.intAddr.isNotEmpty)
        .toList();
  }

  Future<void> deleteUpnpRule(int token) async {
    await call('luci.upnp', 'delete_rule', {'token': token});
  }

  Future<UpnpConfig> fetchUpnpConfig() async {
    final res = await call('uci', 'get', {'config': 'upnpd'});
    return parseUpnpConfig(res);
  }

  static UpnpConfig parseUpnpConfig(Map<String, dynamic> uciRes) {
    final values = asMap(uciRes['values']);
    String sectionName = 'config';
    Map<String, dynamic> cfgSec = const {};
    final permRules = <UpnpPermRule>[];

    values.forEach((secName, raw) {
      final sec = asMap(raw);
      final type = asStr(sec['.type']);
      if (type == 'upnpd' && cfgSec.isEmpty) {
        sectionName = secName;
        cfgSec = sec;
      } else if (type == 'perm_rule') {
        permRules.add(UpnpPermRule.fromUci(secName, sec));
      }
    });

    if (cfgSec.isEmpty) {
      return UpnpConfig(sectionName: sectionName, permRules: permRules);
    }

    return UpnpConfig(
      sectionName: sectionName,
      enabled: asBool(cfgSec['enabled']),
      enableUpnp: asBool(cfgSec['enable_upnp'], fallback: true),
      enableNatpmp: asBool(cfgSec['enable_natpmp'], fallback: true),
      secureMode: asBool(cfgSec['secure_mode'], fallback: true),
      igdv1: asBool(cfgSec['igdv1']),
      logOutput: asBool(cfgSec['log_output']),
      download: asInt(cfgSec['download']) ?? 1024,
      upload: asInt(cfgSec['upload']) ?? 512,
      externalIface: asStr(cfgSec['external_iface']) ?? 'wan',
      internalIface: asStr(cfgSec['internal_iface']) ?? 'lan',
      port: asInt(cfgSec['port']) ?? 5000,
      cleanThreshold: asInt(cfgSec['clean_ruleset_threshold']) ?? 20,
      cleanInterval: asInt(cfgSec['clean_ruleset_interval']) ?? 600,
      leaseFile: asStr(cfgSec['upnp_lease_file']) ?? '/var/run/miniupnpd.leases',
      presentationUrl: asStr(cfgSec['presentation_url']) ?? '',
      permRules: permRules,
    );
  }

  Future<void> saveUpnpConfig(UpnpConfig cfg) async {
    final values = <String, dynamic>{
      'enabled': cfg.enabled ? '1' : '0',
      'enable_upnp': cfg.enableUpnp ? '1' : '0',
      'enable_natpmp': cfg.enableNatpmp ? '1' : '0',
      'secure_mode': cfg.secureMode ? '1' : '0',
      'igdv1': cfg.igdv1 ? '1' : '0',
      'log_output': cfg.logOutput ? '1' : '0',
      'download': '${cfg.download}',
      'upload': '${cfg.upload}',
      'external_iface': cfg.externalIface.trim().isEmpty
          ? 'wan'
          : cfg.externalIface.trim(),
      'internal_iface': cfg.internalIface.trim().isEmpty
          ? 'lan'
          : cfg.internalIface.trim(),
      'port': '${cfg.port}',
      'clean_ruleset_threshold': '${cfg.cleanThreshold}',
      'clean_ruleset_interval': '${cfg.cleanInterval}',
      'upnp_lease_file': cfg.leaseFile.trim().isEmpty
          ? '/var/run/miniupnpd.leases'
          : cfg.leaseFile.trim(),
    };
    if (cfg.presentationUrl.trim().isNotEmpty) {
      values['presentation_url'] = cfg.presentationUrl.trim();
    }
    await call('uci', 'set', {
      'config': 'upnpd',
      'section': cfg.sectionName,
      'values': values,
    });
    if (cfg.presentationUrl.trim().isEmpty) {
      try {
        await call('uci', 'delete', {
          'config': 'upnpd',
          'section': cfg.sectionName,
          'option': 'presentation_url',
        });
      } catch (_) {}
    }
    await call('uci', 'commit', {'config': 'upnpd'});
    try {
      await call('rc', 'init', {
        'name': 'miniupnpd',
        'action': cfg.enabled ? 'enable' : 'disable',
      });
    } catch (_) {}
    await call('rc', 'init', {
      'name': 'miniupnpd',
      'action': cfg.enabled ? 'restart' : 'stop',
    });
  }

  Future<void> addUpnpPermRule({
    required String action,
    required String extPorts,
    required String intAddr,
    required String intPorts,
    String comment = '',
  }) async {
    final values = <String, dynamic>{
      'action': action,
      'ext_ports': extPorts.trim().isEmpty ? '1024-65535' : extPorts.trim(),
      'int_addr': intAddr.trim().isEmpty ? '0.0.0.0/0' : intAddr.trim(),
      'int_ports': intPorts.trim().isEmpty ? '1024-65535' : intPorts.trim(),
    };
    if (comment.trim().isNotEmpty) {
      values['comment'] = comment.trim();
    }
    await call('uci', 'add', {
      'config': 'upnpd',
      'type': 'perm_rule',
      'values': values,
    });
    await call('uci', 'commit', {'config': 'upnpd'});
    try {
      await call('rc', 'init', {'name': 'miniupnpd', 'action': 'restart'});
    } catch (_) {}
  }

  Future<void> deleteUpnpPermRule(String section) async {
    await call('uci', 'delete', {'config': 'upnpd', 'section': section});
    await call('uci', 'commit', {'config': 'upnpd'});
    try {
      await call('rc', 'init', {'name': 'miniupnpd', 'action': 'restart'});
    } catch (_) {}
  }

  Future<OpenClashSummary> fetchOpenClashSummary(
    List<RouterService>? cachedServices, {
    OpenClashSummary? previous,
    bool forceVersionProbe = false,
  }) async {
    final svcs = cachedServices != null && cachedServices.isNotEmpty
        ? cachedServices
        : await fetchServices().catchError((_) => const <RouterService>[]);
    RouterService? oc;
    for (final s in svcs) {
      if (s.name == 'openclash') {
        oc = s;
        break;
      }
    }
    if (oc == null) {
      return const OpenClashSummary(installed: false);
    }

    // Fetch UCI config and lightweight version files in parallel (~40ms total).
    final fastBatch = await Future.wait<Map<String, dynamic>>([
      call('uci', 'get', {'config': 'openclash', 'section': 'config'})
          .catchError((_) => const <String, dynamic>{}),
      call('file', 'read', {
        'path': '/etc/openclash/openclash_version',
        'base64': false,
      }).catchError((_) => const <String, dynamic>{}),
      call('file', 'read', {
        'path': '/usr/share/openclash/res/openclash_version',
        'base64': false,
      }).catchError((_) => const <String, dynamic>{}),
    ]);

    final v = asMap(fastBatch[0]['values']);
    final enMode = asStr(v['en_mode']);
    final opMode = asStr(v['operation_mode']);
    final dashPort = asStr(v['cn_port']);
    final dashPassword = asStr(v['dashboard_password']);
    final metaCore = asBool(v['enable_meta_core']);
    final configPath = asStr(v['config_path']);

    String? pluginVersion;
    for (final res in [fastBatch[1], fastBatch[2]]) {
      final line =
          (res['data']?.toString() ?? '').trim().split('\n').first.trim();
      if (line.isNotEmpty && line.length <= 48) {
        pluginVersion = line;
        break;
      }
    }
    pluginVersion ??= forceVersionProbe ? null : previous?.pluginVersion;

    String? coreVersion = forceVersionProbe ? null : previous?.coreVersion;

    // Prefer ultra-fast LAN Mihomo `/version` HTTP endpoint (~5ms) over
    // spawning the heavy `clash_meta -v` Go binary on router CPU!
    if (oc.running &&
        !isMocked &&
        (coreVersion == null || forceVersionProbe) &&
        (dashPort ?? '').isNotEmpty) {
      coreVersion = await _probeMihomoVersionFast(
        port: dashPort!,
        secret: dashPassword ?? '',
      ) ?? coreVersion;
    }

    // Only run heavier shell probes when version isn't cached yet, and run in parallel.
    final slowProbes = <Future<void>>[];
    if (pluginVersion == null) {
      slowProbes.add(() async {
        try {
          final detected = await readOpenClashPluginVersion();
          if (detected != null && detected.isNotEmpty) {
            pluginVersion = detected;
          }
        } catch (_) {}
      }());
    }
    if (oc.running && coreVersion == null) {
      slowProbes.add(() async {
        try {
          final res = await call('file', 'exec', {
            'command': '/bin/sh',
            'params': [
              '-c',
              '/etc/openclash/core/clash_meta -v 2>/dev/null || /etc/openclash/core/clash -v 2>/dev/null',
            ],
          });
          final out = (asStr(res['stdout']) ?? '').trim();
          if (out.isNotEmpty) {
            final m = RegExp(
              r'(?:alpha-[a-zA-Z0-9]+|v\d+\.\d+(?:\.\d+)*[^\s]*)',
            ).firstMatch(out);
            coreVersion = m?.group(0) ?? out.split('\n').first.trim();
          }
        } catch (_) {}
      }());
    }
    if (slowProbes.isNotEmpty) {
      await Future.wait(slowProbes);
    }

    return OpenClashSummary(
      installed: true,
      running: oc.running,
      enabled: oc.enabled,
      enMode: enMode,
      operationMode: opMode,
      dashboardPort: dashPort,
      dashboardPassword: dashPassword,
      metaCore: metaCore,
      configPath: configPath,
      coreVersion: coreVersion,
      pluginVersion: pluginVersion,
    );
  }

  Future<String?> _probeMihomoVersionFast({
    required String port,
    required String secret,
  }) async {
    final hostUri = Uri.tryParse(_baseUrl);
    final host = hostUri?.host ?? '';
    final portNum = int.tryParse(port);
    if (host.isEmpty || portNum == null || portNum <= 0) return null;
    final isLoopback = host == '127.0.0.1' || host == '::1' || host == 'localhost';
    // Never transmit Mihomo bearer secret over plaintext HTTP when the router
    // connection itself is HTTPS (non-loopback).
    if (hostUri?.scheme == 'https' && secret.isNotEmpty && !isLoopback) {
      return null;
    }
    HttpClientRequest? req;
    try {
      final client = _ensureHttp();
      final uri = Uri(
        scheme: hostUri?.scheme == 'https' ? 'https' : 'http',
        host: host,
        port: portNum,
        path: '/version',
      );
      req = await client
          .getUrl(uri)
          .timeout(const Duration(milliseconds: 1200));
      if (secret.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      }
      final resp = await req.close().timeout(
        const Duration(milliseconds: 1200),
      );
      if (resp.statusCode != 200) {
        unawaited(resp.drain<void>().catchError((_) {}));
        return null;
      }
      final body = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(milliseconds: 1500));
      final map = asMap(jsonDecode(body));
      return asStr(map['version']);
    } catch (_) {
      try {
        req?.abort();
      } catch (_) {}
      return null;
    }
  }

  Future<List<RouterService>> fetchServices() async {
    final res = await call('rc', 'list');
    return parseServices(res);
  }

  static const _featuredServices = [
    'openclash',
    'homeproxy',
    'mihomo',
    'sing-box',
    'maofan-collector',
    'miniupnpd',
    'dnsmasq',
    'firewall',
    'network',
    'dropbear',
    'uhttpd',
    'adguardhome',
    'mosdns',
    'tailscale',
    'zerotier',
  ];

  static List<RouterService> parseServices(Map<String, dynamic> res) {
    final list = <RouterService>[];
    res.forEach((name, raw) {
      final m = asMap(raw);
      list.add(
        RouterService(
          name: name,
          enabled: asBool(m['enabled']),
          running: asBool(m['running']),
          startPriority: asInt(m['start']) ?? 999,
        ),
      );
    });
    list.sort((a, b) {
      final fa = _featuredServices.indexOf(a.name);
      final fb = _featuredServices.indexOf(b.name);
      if (fa >= 0 && fb >= 0) return fa.compareTo(fb);
      if (fa >= 0) return -1;
      if (fb >= 0) return 1;
      if (a.running != b.running) return a.running ? -1 : 1;
      if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return list;
  }

  Future<void> controlService(String name, String action) async {
    await call('rc', 'init', {'name': name, 'action': action});
  }

  Future<List<SyslogEntry>> fetchSystemLog({int lines = 120}) async {
    final res = await call('log', 'read', {
      'lines': lines,
      'stream': false,
      'oneshot': true,
    });
    return parseSystemLog(res);
  }

  static List<SyslogEntry> parseSystemLog(Map<String, dynamic> res) {
    final entries = <SyslogEntry>[];
    for (final raw in asList(res['log'])) {
      final m = asMap(raw);
      final text = asStr(m['text']) ?? asStr(m['msg']);
      if (text != null) {
        entries.add(
          SyslogEntry(
            text: text,
            timestamp: asInt(m['time']),
            facility: asStr(m['facility']),
            priority: asStr(m['priority']),
          ),
        );
      }
    }
    return entries.reversed.toList();
  }

  Future<void> rebootRouter() async {
    await call('system', 'reboot');
  }

  /// Downloads `/cgi-bin/cgi-backup` using the active ubus RPC session.
  Future<Uint8List> downloadCgiBackup() async {
    if (demoBackend != null) {
      return demoBackend!.downloadBackupBytes();
    }
    final sid = _sid;
    if (sid == null || sid.isEmpty) {
      throw const UbusException('尚未登录路由器', authError: true);
    }
    final client = _ensureHttp();
    final uri = Uri.parse('$_baseUrl/cgi-bin/cgi-backup');
    try {
      final request = await client.postUrl(uri).timeout(
        const Duration(seconds: 15),
      );
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
        charset: 'utf-8',
      );
      request.headers.set(
        HttpHeaders.cookieHeader,
        'sysauth_http=$sid; sysauth=$sid',
      );
      final form = 'sessionid=${Uri.encodeQueryComponent(sid)}';
      final bytes = utf8.encode(form);
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close().timeout(
        const Duration(seconds: 45),
      );
      final chunks = <int>[];
      await response.timeout(const Duration(seconds: 60)).forEach(chunks.addAll);
      if (response.statusCode >= 400 || chunks.isEmpty) {
        throw UbusException('备份下载失败 (HTTP ${response.statusCode})');
      }
      return Uint8List.fromList(chunks);
    } on TimeoutException {
      throw const UbusException('下载配置备份超时');
    } on SocketException catch (e) {
      throw UbusException('下载备份网络失败：${e.osError?.message ?? e.message}');
    }
  }

  /// Fetches exact hardware wireless capabilities (`htmodes`, `freqlist`,
  /// `txpowerlist`, `countrylist`) via OpenWrt `iwinfo` ubus service so the
  /// Wireless editor strictly mirrors the router's real hardware options.
  Future<WirelessRadioCapabilities> fetchWirelessCapabilities(
    String device, {
    String? fallbackRadio,
  }) async {
    final candidates = <String>[
      if (device.trim().isNotEmpty) device.trim(),
      if (fallbackRadio != null &&
          fallbackRadio.trim().isNotEmpty &&
          fallbackRadio.trim() != device.trim())
        fallbackRadio.trim(),
    ];
    if (candidates.isEmpty) return const WirelessRadioCapabilities();

    for (final dev in candidates) {
      if (detectedMldWifi || isMldWirelessDevice(dev)) {
        detectedMldWifi = true;
        continue;
      }
      try {
        final results = await Future.wait<Map<String, dynamic>>([
          call('iwinfo', 'info', {'device': dev})
              .catchError((_) => const <String, dynamic>{}),
          call('iwinfo', 'freqlist', {'device': dev})
              .catchError((_) => const <String, dynamic>{}),
          call('iwinfo', 'txpowerlist', {'device': dev})
              .catchError((_) => const <String, dynamic>{}),
          call('iwinfo', 'countrylist', {'device': dev})
              .catchError((_) => const <String, dynamic>{}),
        ]);
        final info = results[0];
        final freqRaw = asList(results[1]['results']);
        final txRaw = asList(results[2]['results']);
        final countryRaw = asList(results[3]['results']);
        final htmodes = [
          for (final h in asList(info['htmodes']))
            if (h.toString().trim().isNotEmpty) h.toString().trim(),
        ];
        final hwmodes = [
          for (final h in asList(info['hwmodes']))
            if (h.toString().trim().isNotEmpty) h.toString().trim(),
        ];
        final channels = <WirelessFreqOption>[];
        for (final entry in freqRaw) {
          final m = asMap(entry);
          final ch = asInt(m['channel']);
          final mhz = asInt(m['mhz']);
          if (ch == null || ch <= 0 || mhz == null) continue;
          final restricted = asBool(m['restricted']);
          final dfs = asBool(m['dfs']) ||
              asList(m['flags']).any((f) => f.toString().toUpperCase().contains('DFS'));
          channels.add(
            WirelessFreqOption(
              channel: ch,
              mhz: mhz,
              band: asStr(m['band']) ?? (mhz >= 5900 ? '6 GHz' : (mhz >= 4900 ? '5 GHz' : '2.4 GHz')),
              dfs: dfs,
              restricted: restricted,
            ),
          );
        }
        final txpowers = <WirelessTxPowerOption>[];
        for (final entry in txRaw) {
          final m = asMap(entry);
          final dbm = asInt(m['dbm']);
          if (dbm == null) continue;
          txpowers.add(
            WirelessTxPowerOption(
              dbm: dbm,
              mw: asInt(m['mw']) ?? 0,
              active: asBool(m['active']),
            ),
          );
        }
        final countries = <WirelessCountryOption>[];
        for (final entry in countryRaw) {
          final m = asMap(entry);
          final code = asStr(m['iso3166'] ?? m['ccode'] ?? m['code']) ?? '';
          if (code.isEmpty) continue;
          countries.add(
            WirelessCountryOption(
              code: code,
              name: asStr(m['country'] ?? m['name']) ?? code,
            ),
          );
        }
        if (htmodes.isNotEmpty || channels.isNotEmpty || txpowers.isNotEmpty) {
          return WirelessRadioCapabilities(
            device: dev,
            htmodes: htmodes,
            hwmodes: hwmodes,
            channels: channels,
            txpowers: txpowers,
            countries: countries,
            currentTxPower: asInt(info['txpower']),
            currentCountry: asStr(info['country']),
            loaded: true,
          );
        }
      } catch (_) {}
    }
    return WirelessRadioCapabilities(device: candidates.first, loaded: false);
  }

  /// Streams command stdout over OpenWrt's native `/cgi-bin/cgi-exec` endpoint
  /// (same mechanism as LuCI `fs.exec_direct`), bypassing ubus's 64KB payload cap.
  /// Returns `null` when unavailable (e.g. unit-test mock mode or CGI disabled).
  Future<String?> execDirectCgi(
    String command, [
    List<String> params = const [],
    Duration timeout = const Duration(seconds: 45),
  ]) async {
    if (demoBackend != null) {
      return demoBackend!.execDirectCgi(command, params);
    }
    if (postOverride != null) return null;
    final sid = _sid;
    if (sid == null || sid.isEmpty || _baseUrl.isEmpty) return null;
    final client = _ensureHttp();
    final uri = Uri.parse('$_baseUrl/cgi-bin/cgi-exec');

    String quoteArg(String arg) {
      if (arg.isEmpty) return "''";
      if (!RegExp(r'[\s"\\$]').hasMatch(arg)) return arg;
      return "'${arg.replaceAll("'", "'\\''")}'";
    }

    final cmdLine = [
      command,
      for (final p in params) quoteArg(p),
    ].join(' ');
    final form =
        'sessionid=${Uri.encodeQueryComponent(sid)}&command=${Uri.encodeQueryComponent(cmdLine)}';
    final bytes = utf8.encode(form);

    HttpClientRequest? request;
    try {
      request = await client.postUrl(uri).timeout(
        const Duration(seconds: 12),
      );
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded',
      );
      request.headers.set(
        HttpHeaders.cookieHeader,
        'sysauth_http=$sid; sysauth=$sid',
      );
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close().timeout(timeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      if (response.statusCode == 200) {
        return text;
      }
      return null;
    } catch (_) {
      try {
        request?.abort();
      } catch (_) {}
      return null;
    }
  }

  /// Streams a binary file into router [remotePath] via `/cgi-bin/cgi-upload`.
  Future<Map<String, dynamic>> uploadCgiFile({
    required String remotePath,
    required Stream<List<int>> Function() openStream,
    required int byteLength,
    String fileName = 'upload.bin',
    String fileMode = '0600',
  }) async {
    if (demoBackend != null) {
      return demoBackend!.uploadCgiFile(
        remotePath: remotePath,
        openStream: openStream,
      );
    }
    final sid = _sid;
    if (sid == null || sid.isEmpty) {
      throw const UbusException('尚未登录路由器', authError: true);
    }
    final client = _ensureHttp();
    final uri = Uri.parse('$_baseUrl/cgi-bin/cgi-upload');
    final boundary = '----MyWRTUpload${DateTime.now().microsecondsSinceEpoch}';

    final head = StringBuffer()
      ..write('--$boundary\r\n')
      ..write('Content-Disposition: form-data; name="sessionid"\r\n\r\n')
      ..write('$sid\r\n')
      ..write('--$boundary\r\n')
      ..write('Content-Disposition: form-data; name="filename"\r\n\r\n')
      ..write('$remotePath\r\n')
      ..write('--$boundary\r\n')
      ..write('Content-Disposition: form-data; name="filemode"\r\n\r\n')
      ..write('$fileMode\r\n')
      ..write('--$boundary\r\n')
      ..write(
        'Content-Disposition: form-data; name="filedata"; filename="${fileName.replaceAll('"', '_')}"\r\n',
      )
      ..write('Content-Type: application/octet-stream\r\n\r\n');
    final tail = '\r\n--$boundary--\r\n';
    final headBytes = utf8.encode(head.toString());
    final tailBytes = utf8.encode(tail);

    try {
      final request = await client.postUrl(uri).timeout(
        const Duration(seconds: 20),
      );
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      request.headers.set(
        HttpHeaders.cookieHeader,
        'sysauth_http=$sid; sysauth=$sid',
      );
      request.contentLength = headBytes.length + byteLength + tailBytes.length;
      request.add(headBytes);
      await request.addStream(openStream());
      request.add(tailBytes);

      final response = await request.close().timeout(
        const Duration(minutes: 2),
      );
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 45));
      if (response.statusCode >= 400) {
        throw UbusException(
          '文件上传失败 (HTTP ${response.statusCode})',
          code: response.statusCode,
        );
      }
      final trimmed = text.trim();
      if (trimmed.startsWith('{')) {
        try {
          return asMap(jsonDecode(trimmed));
        } catch (_) {}
      }
      return {'raw': trimmed};
    } on TimeoutException {
      throw const UbusException('文件上传超时');
    } on SocketException catch (e) {
      throw UbusException('文件上传网络失败：${e.osError?.message ?? e.message}');
    }
  }
}
