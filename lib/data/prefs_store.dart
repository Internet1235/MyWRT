import 'package:flutter/services.dart';

/// Shared Android and iOS bridge for settings, credentials and system dialogs.
/// Tests can use the in-memory implementation without a platform channel.
class PrefsStore {
  PrefsStore({bool nativeChannel = true}) : _nativeAvailable = nativeChannel;

  PrefsStore.inMemory() : _nativeAvailable = false;

  static const _channel = MethodChannel('maofan_router/prefs');
  static const fallbackVersionName = '1.7.2.261227(2)';
  static const fallbackBuildNumber = 29;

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

  Future<void> setSecret(String key, String value) async {
    if (value.isEmpty) {
      await removeSecret(key);
      return;
    }
    _secrets[key] = value;
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('setSecret', {
        'key': key,
        'value': value,
      });
    } catch (_) {}
  }

  Future<void> removeSecret(String key) async {
    _secrets.remove(key);
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('removeSecret', {'key': key});
    } catch (_) {}
  }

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

  Future<void> setString(String key, String value) async {
    _cache[key] = value;
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('setString', {
        'key': key,
        'value': value,
      });
    } catch (_) {}
  }

  Future<void> setInt(String key, int value) async {
    _cache[key] = value;
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('setInt', {
        'key': key,
        'value': value,
      });
    } catch (_) {}
  }

  Future<void> setBool(String key, bool value) async {
    _cache[key] = value;
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('setBool', {
        'key': key,
        'value': value,
      });
    } catch (_) {}
  }

  Future<void> remove(String key) async {
    _cache.remove(key);
    if (!_nativeAvailable) return;
    try {
      await _channel.invokeMethod<void>('remove', {'key': key});
    } catch (_) {}
  }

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
  }) async {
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
  }

  Future<bool> saveFile({
    required String srcPath,
    required String fileName,
    String mimeType = 'application/gzip',
  }) async {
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
  }

  Future<bool> openUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty || !_nativeAvailable) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {'url': trimmed});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}
