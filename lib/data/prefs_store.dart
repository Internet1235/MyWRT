import 'package:flutter/services.dart';
import 'app_logger.dart';

/// Shared Android and iOS bridge for settings, credentials and system dialogs.
/// Tests can use the in-memory implementation without a platform channel.
class PrefsStore {
  PrefsStore({bool nativeChannel = true}) : _nativeAvailable = nativeChannel;

  PrefsStore.inMemory() : _nativeAvailable = false;

  static const _channel = MethodChannel('maofan_router/prefs');
  static const fallbackVersionName = '1.7.3.270101.1';
  static const fallbackBuildNumber = 38;

  final Map<String, Object?> _cache = {};
  final Map<String, String> _secrets = {};
  bool _nativeAvailable;

  bool get isNativeAvailable => _nativeAvailable;

  Future<void> init() async {
    if (!_nativeAvailable) return;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('getAll');
      if (raw != null) {
        _cache.clear();
        raw.forEach((k, v) {
          if (k != null) _cache[k.toString()] = v;
        });
      }
      // One-time cleanup of legacy automatic launch history.
      if (_cache.containsKey('app_launch_logs_v1')) {
        await remove('app_launch_logs_v1');
      }
      try {
        final secRaw = await _channel.invokeMethod<Map<Object?, Object?>>(
          'getAllSecrets',
        );
        if (secRaw != null) {
          _secrets.clear();
          secRaw.forEach((k, v) {
            if (k != null && v != null) _secrets[k.toString()] = v.toString();
          });
        }
      } catch (_) {}
    } on MissingPluginException {
      _nativeAvailable = false;
    } on PlatformException {
      _nativeAvailable = false;
    }
  }

  String getSecret(String key, {String fallback = ''}) {
    return _secrets[key] ?? fallback;
  }

  Future<bool> setSecretVerified(String key, String value) async {
    if (value.isNotEmpty && _secrets[key] == value) return true;
    if (value.isEmpty) {
      if (_nativeAvailable) {
        try { await _channel.invokeMethod<void>('removeSecret', {'key': key}); }
        catch (e) { AppLogger.instance.failure('storage.native', e); return false; }
      }
      _secrets.remove(key);
      return true;
    }
    if (_nativeAvailable) {
      try {
        await _channel.invokeMethod<void>('setSecret', {'key': key, 'value': value});
        final verify = await _channel.invokeMethod<Map<Object?, Object?>>('getAllSecrets');
        if (verify?[key] != value) return false;
      } catch (e) {
        AppLogger.instance.failure('storage.native', e);
        return false;
      }
    }
    _secrets[key] = value;
    return true;
  }

  Future<void> setSecret(String key, String value) =>
      AppLogger.instance.trace('storage.setSecret', () async {
    if (!await setSecretVerified(key, value)) {
      throw StateError('Secure storage write failed');
    }
  });

  /// Actual Android supported ABI list. Empty means cannot safely select APK.
  Future<List<String>> getSupportedAndroidAbis() async {
    if (!_nativeAvailable) return const [];
    try {
      return (await _channel.invokeListMethod<String>('getSupportedAndroidAbis')) ?? const [];
    } catch (_) { return const []; }
  }

  Future<void> removeSecret(String key) => AppLogger.instance.trace('storage.removeSecret', () async {
    _secrets.remove(key);
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('removeSecret', {'key': key});
    } catch (e) {
      AppLogger.instance.failure('storage.native', e);
    }
  });

  String getString(String key, {String fallback = ''}) {
    final v = _cache[key];
    return v is String ? v : fallback;
  }

  int getInt(String key, {int fallback = 0}) {
    final v = _cache[key];
    return v is int ? v : fallback;
  }

  bool getBool(String key, {bool fallback = false}) {
    final v = _cache[key];
    return v is bool ? v : fallback;
  }

  Future<void> _writePreference(String method, String key, {Object? value}) =>
      AppLogger.instance.trace('storage.$method', () async {
    if (method == 'remove') {
      _cache.remove(key);
    } else {
      _cache[key] = value;
    }
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>(method, {
        'key': key,
        if (method != 'remove') 'value': value,
      });
    } catch (e) {
      AppLogger.instance.failure('storage.native', e);
    }
  });

  Future<void> setString(String key, String value) =>
      _writePreference('setString', key, value: value);

  // Keep the source of a migration if a platform write silently failed.
  Future<bool> persisted(String key, String value, {bool secret = false}) async {
    if (!_nativeAvailable) return false;
    try {
      final saved = await _channel.invokeMethod<Map<Object?, Object?>>(
        secret ? 'getAllSecrets' : 'getAll',
      );
      return saved?[key] == value;
    } catch (e) {
      AppLogger.instance.failure('storage.native', e);
      return false;
    }
  }

  Future<void> setInt(String key, int value) =>
      _writePreference('setInt', key, value: value);
  Future<void> setBool(String key, bool value) =>
      _writePreference('setBool', key, value: value);
  Future<void> remove(String key) => _writePreference('remove', key);

  Future<({String versionName, int versionCode})> getPackageInfo() async {
    if (!_nativeAvailable) {
      return (versionName: fallbackVersionName, versionCode: fallbackBuildNumber);
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getPackageInfo',
      );
      if (raw != null) {
        final name = raw['versionName']?.toString() ?? fallbackVersionName;
        final codeRaw = raw['versionCode'];
        final code = codeRaw is int
            ? codeRaw
            : int.tryParse(codeRaw?.toString() ?? '') ?? fallbackBuildNumber;
        return (versionName: name, versionCode: code);
      }
    } catch (_) {}
    return (versionName: fallbackVersionName, versionCode: fallbackBuildNumber);
  }

  Future<({String name, String path, int size})?> pickFile({
    String mimeType = '*/*',
  }) => AppLogger.instance.trace('storage.pickFile', () async {
    if (!_nativeAvailable) return null;
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'pickFile',
        {'mimeType': mimeType},
      );
      if (raw == null) return null;
      final path = raw['path']?.toString() ?? '';
      if (path.isEmpty) return null;
      final sizeRaw = raw['size'];
      final size = sizeRaw is int
          ? sizeRaw
          : int.tryParse(sizeRaw?.toString() ?? '') ?? 0;
      return (
        name: raw['name']?.toString() ?? 'upload.bin',
        path: path,
        size: size,
      );
    } catch (_) {
      return null;
    }
  });

  Future<String> saveDiagnostic(String path, String name) async {
    final saved = await _channel.invokeMethod<String>('saveDiagnostic', {
      'srcPath': path,
    });
    if (saved == null || saved.isEmpty) throw StateError('Diagnostic not saved');
    return saved;
  }

  Future<bool> saveFile({
    required String srcPath,
    required String fileName,
    String mimeType = 'application/gzip',
  }) => AppLogger.instance.trace('storage.saveFile', () async {
    if (!_nativeAvailable) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('saveFile', {
        'srcPath': srcPath,
        'fileName': fileName,
        'mimeType': mimeType,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  });

  Future<bool> openUrl(String url) => AppLogger.instance.trace('storage.openUrl', () async {
    final trimmed = url.trim();
    if (trimmed.isEmpty || !_nativeAvailable) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {'url': trimmed});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  });
}
