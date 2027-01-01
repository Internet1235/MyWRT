import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart' show listEquals;

import 'app_logger.dart';
import 'models.dart';
import 'ssh_service.dart';

enum RouterFileKind { directory, file, link, other }

class RouterFileException implements Exception {
  const RouterFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract final class RouterFilePath {
  static String absolute(String path) {
    if (!path.startsWith('/') || path.contains('\x00')) {
      throw const RouterFileException('请输入以 / 开头的路由器路径');
    }
    final parts = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    return '/${parts.join('/')}';
  }

  static String parent(String path) {
    final index = path.lastIndexOf('/');
    return index <= 0 ? '/' : path.substring(0, index);
  }

  static String name(String path) => path.substring(path.lastIndexOf('/') + 1);

  static String child(String directory, String name) {
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains('\x00')) {
      throw const RouterFileException('请输入有效的文件或文件夹名称');
    }
    return directory == '/' ? '/$name' : '$directory/$name';
  }
}

class RouterFileEntry {
  const RouterFileEntry(this.path, this.kind, {this.size});

  final String path;
  final RouterFileKind kind;
  final int? size;

  String get name => RouterFilePath.name(path);
}

class RouterTextFile {
  RouterTextFile._(this.path, this._original)
    : _hasBom =
          _original.length >= 3 &&
          _original[0] == 0xef &&
          _original[1] == 0xbb &&
          _original[2] == 0xbf {
    if (_original.length > RouterFileService.maxTextBytes) {
      throw const RouterFileException('文件超过 256 KiB，请保存到本地查看');
    }
    try {
      final decoded = utf8.decode(_original);
      if (_nonText.hasMatch(decoded)) throw const FormatException();
      _usesCrLf =
          decoded.contains('\r\n') &&
          !decoded.replaceAll('\r\n', '').contains('\n');
      text = _usesCrLf ? decoded.replaceAll('\r\n', '\n') : decoded;
    } on FormatException {
      throw const RouterFileException('此文件不是 UTF-8 文本，请保存到本地查看');
    }
  }

  static final _nonText = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1B\x7F]');
  final String path;
  final Uint8List _original;
  final bool _hasBom;
  late final bool _usesCrLf;
  late final String text;

  Uint8List _encode(String input) {
    final content = _usesCrLf
        ? input.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n')
        : input;
    final bytes = utf8.encode(_hasBom ? '\uFEFF$content' : content);
    if (bytes.length > RouterFileService.maxTextBytes) {
      throw const RouterFileException('保存的文本不能超过 256 KiB');
    }
    return bytes;
  }
}

abstract class RouterFileService {
  static const maxTextBytes = 256 * 1024;

  Future<List<RouterFileEntry>> list(String directory);
  Future<RouterFileEntry> inspect(String path);
  Future<RouterTextFile> readText(String path);
  Future<void> saveText(RouterTextFile document, String text);
  Future<void> createFile(String path);
  Future<void> createDirectory(String path);
  Future<void> move(RouterFileEntry entry, String destination);
  Future<void> copy(String source, String destination);
  Future<void> delete(RouterFileEntry entry);
  Future<void> download(String path, File destination);
  Future<void> upload(File source, String path);

  void close() {}

  static List<RouterFileEntry> _sorted(List<RouterFileEntry> entries) {
    return entries..sort((a, b) {
      final aDirectory = a.kind == RouterFileKind.directory;
      final bDirectory = b.kind == RouterFileKind.directory;
      if (aDirectory != bDirectory) return aDirectory ? -1 : 1;
      final result = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return result == 0 ? a.name.compareTo(b.name) : result;
    });
  }
}

/// All operations use the current profile's existing SSH authentication and
/// host key pinning. One connection is kept open for the file manager page.
class SftpRouterFileService extends RouterFileService {
  SftpRouterFileService(this._sshService, this._profile);

  final SshService _sshService;
  final RouterProfile Function() _profile;
  SSHClient? _ssh;
  SftpClient? _sftp;
  bool _closed = false;
  String? _boundEndpoint;
  String _identity(RouterProfile p) => '${p.id}|${p.sshHost}|${p.sshPort}|${p.username}|${p.sshAuthMode}';

  static const _requestDeadline = Duration(seconds: 20);
  static const _transferDeadline = Duration(minutes: 5);
  static const _handshakeDeadline = Duration(seconds: 8);
  static const _privateFile = SftpFileMode.value(0x180); // 0600
  static final _newFile =
      SftpFileOpenMode.write |
      SftpFileOpenMode.create |
      SftpFileOpenMode.exclusive;

  Future<SftpClient> _connect(RouterProfile profile) async {
    _disconnect();
    final ssh = await _sshService.connectClient(profile);
    if (_closed) {
      ssh.close();
      throw const RouterFileException('文件管理已关闭');
    }
    _ssh = ssh;
    try {
      final sftp = await ssh.sftp().timeout(_handshakeDeadline);
      await sftp.handshake.timeout(_handshakeDeadline);
      return _sftp = sftp;
    } catch (_) {
      _disconnect();
      throw const RouterFileException(
        '无法启动 SFTP。使用 Dropbear 的路由器请确认已安装 openssh-sftp-server。',
      );
    }
  }

  Future<T> _use<T>(
    String action,
    Future<T> Function(SftpClient sftp) operation, {
    Duration timeout = _requestDeadline,
  }) => AppLogger.instance.trace('sftp.$action', () async {
    if (_closed) throw const RouterFileException('文件管理已关闭');
    final profile = _profile();
    final identity = _identity(profile);
    if (_boundEndpoint != null && _boundEndpoint != identity) {
      close();
      throw const RouterFileException('路由器连接已切换，请重新打开文件管理');
    }
    _boundEndpoint = identity;
    final sftp = _ssh?.isClosed == false && _sftp != null
        ? _sftp!
        : await _connect(profile);
    try {
      if (_closed || _identity(_profile()) != identity) {
        close();
        throw const RouterFileException('路由器连接已切换，请重新打开文件管理');
      }
      return await operation(sftp).timeout(timeout);
    } on TimeoutException {
      _disconnect();
      throw const RouterFileException('SFTP 操作超时，请刷新后重试');
    } on SftpAbortError {
      _disconnect();
      throw const RouterFileException('SFTP 连接已断开，请刷新后重试');
    } on SSHError {
      _disconnect();
      throw const RouterFileException('SSH 连接已断开，请刷新后重试');
    } on SftpStatusError catch (error) {
      throw RouterFileException(switch (error.code) {
        SftpStatusCode.noSuchFile => '路径已不存在，请刷新目录',
        SftpStatusCode.permissionDenied => 'SSH 用户没有权限执行此操作',
        SftpStatusCode.opUnsupported => '路由器的 SFTP 服务不支持此操作',
        _ => 'SFTP 操作失败（${error.code}）：${error.message}',
      });
    }
  });

  void _disconnect() {
    _sftp = null;
    _ssh?.close();
    _ssh = null;
  }

  @override
  void close() {
    _closed = true;
    _disconnect();
  }

  static RouterFileEntry _entry(String path, SftpFileAttrs attrs) {
    final kind = switch (attrs.mode?.type) {
      SftpFileType.directory => RouterFileKind.directory,
      SftpFileType.regularFile => RouterFileKind.file,
      SftpFileType.symbolicLink => RouterFileKind.link,
      _ => RouterFileKind.other,
    };
    return RouterFileEntry(path, kind, size: attrs.size);
  }

  @override
  Future<List<RouterFileEntry>> list(String directory) => _use('list', (sftp) async {
    final names = await sftp.listdir(directory);
    return RouterFileService._sorted([
      for (final item in names)
        if (item.filename != '.' && item.filename != '..')
          _entry(RouterFilePath.child(directory, item.filename), item.attr),
    ]);
  });

  @override
  Future<RouterFileEntry> inspect(String path) =>
      _use('inspect', (sftp) async => _entry(path, await sftp.stat(path)));

  Future<SftpFileAttrs> _regularFile(
    SftpClient sftp,
    String path, {
    bool followLink = true,
  }) async {
    final attrs = await sftp.stat(path, followLink: followLink);
    if (_entry(path, attrs).kind != RouterFileKind.file) {
      throw const RouterFileException('此操作仅支持普通文件');
    }
    return attrs;
  }

  Future<Uint8List> _readTextBytes(SftpClient sftp, String path) async {
    final file = await sftp.open(path);
    try {
      return await file.readBytes(length: RouterFileService.maxTextBytes + 1);
    } finally {
      await file.close();
    }
  }

  @override
  Future<RouterTextFile> readText(String path) => _use('readText', (sftp) async {
    final resolved = await sftp.absolute(path);
    final attrs = await _regularFile(sftp, resolved, followLink: false);
    if ((attrs.size ?? 0) > RouterFileService.maxTextBytes) {
      throw const RouterFileException('文件超过 256 KiB，请保存到本地查看');
    }
    return RouterTextFile._(resolved, await _readTextBytes(sftp, resolved));
  });

  @override
  Future<void> saveText(RouterTextFile document, String text) => _use('saveText', (
    sftp,
  ) async {
    final bytes = document._encode(text);
    final path = document.path;
    final attrs = await _regularFile(sftp, path, followLink: false);
    final extensions = (await sftp.handshake).extensions;
    if (extensions['posix-rename@openssh.com'] != '1') {
      throw const RouterFileException('此 SFTP 服务不支持安全替换文件，请使用 OpenSSH SFTP');
    }
    final temp = _stagingPath(path);
    await _writeNew(sftp, temp, Stream.value(bytes));
    try {
      final stagingAttrs = await sftp.stat(temp);
      final preserveOwnership =
          attrs.userID != stagingAttrs.userID ||
          attrs.groupID != stagingAttrs.groupID;
      final current = await _regularFile(sftp, path, followLink: false);
      if (current.modifyTime != attrs.modifyTime ||
          current.mode?.value != attrs.mode?.value ||
          current.userID != attrs.userID ||
          current.groupID != attrs.groupID ||
          !listEquals(await _readTextBytes(sftp, path), document._original)) {
        throw const RouterFileException('路由器上的文件已被修改，请重新打开后再编辑');
      }
      await sftp.setStat(
        temp,
        SftpFileAttrs(
          mode: SftpFileMode.value(attrs.mode!.value & 0xFFF),
          userID: preserveOwnership ? attrs.userID : null,
          groupID: preserveOwnership ? attrs.groupID : null,
        ),
      );
      await sftp.rename(temp, path);
    } catch (_) {
      await _removeStagingFile(sftp, temp);
      rethrow;
    }
  });

  static String _stagingPath(String path) {
    final suffix = Random.secure().nextInt(1 << 30).toRadixString(16);
    final name = '.mywrt-${DateTime.now().microsecondsSinceEpoch}-$suffix.tmp';
    return RouterFilePath.child(RouterFilePath.parent(path), name);
  }

  Future<void> _requireNew(SftpClient sftp, String path) async {
    try {
      await sftp.stat(path, followLink: false);
    } on SftpStatusError catch (error) {
      if (error.code == SftpStatusCode.noSuchFile) return;
      rethrow;
    }
    throw const RouterFileException('目标已存在，请换一个名称或路径');
  }

  Future<void> _writeNew(
    SftpClient sftp,
    String path,
    Stream<Uint8List> bytes,
  ) async {
    await _requireNew(sftp, path);
    final file = await sftp.open(path, mode: _newFile);
    try {
      try {
        await file.setStat(SftpFileAttrs(mode: _privateFile));
        await file.write(bytes).done;
      } finally {
        await file.close();
      }
    } catch (_) {
      await _removeStagingFile(sftp, path);
      rethrow;
    }
  }

  Future<void> _removeStagingFile(SftpClient sftp, String path) async {
    try {
      await sftp.remove(path).timeout(const Duration(seconds: 2));
    } catch (_) {
      // A dropped connection can prevent cleanup. Keep the original error.
    }
  }

  Future<void> _transferToNew(
    SftpClient sftp,
    String path,
    Stream<Uint8List> bytes,
  ) async {
    await _requireNew(sftp, path);
    final temp = _stagingPath(path);
    await _writeNew(sftp, temp, bytes);
    try {
      await _requireNew(sftp, path);
      await sftp.rename(temp, path);
    } catch (_) {
      await _removeStagingFile(sftp, temp);
      rethrow;
    }
  }

  @override
  Future<void> createFile(String path) =>
      _use('createFile', (sftp) => _writeNew(sftp, path, const Stream.empty()));

  @override
  Future<void> createDirectory(String path) => _use('createDirectory', (sftp) async {
    await _requireNew(sftp, path);
    await sftp.mkdir(path);
  });

  @override
  Future<void> move(RouterFileEntry entry, String destination) =>
      _use('move', (sftp) async {
        if (entry.path == destination) return;
        await _requireNew(sftp, destination);
        await sftp.rename(entry.path, destination);
      });

  @override
  Future<void> copy(String source, String destination) => _use('copy', (sftp) async {
    final attrs = await _regularFile(sftp, source);
    final input = await sftp.open(source);
    try {
      await _transferToNew(sftp, destination, _readChunks(input, attrs.size));
    } finally {
      await input.close();
    }
  }, timeout: _transferDeadline);

  @override
  Future<void> delete(RouterFileEntry entry) => _use('delete', (sftp) async {
    final path = entry.path;
    final current = _entry(path, await sftp.stat(path, followLink: false));
    if (current.kind != entry.kind) {
      throw const RouterFileException('文件类型已变更，请刷新目录');
    }
    if (entry.kind == RouterFileKind.directory) {
      try {
        await sftp.rmdir(path);
      } on SftpStatusError catch (error) {
        if (error.code != SftpStatusCode.failure) rethrow;
        throw const RouterFileException('无法删除文件夹，请确认文件夹为空');
      }
    } else {
      await sftp.remove(path);
    }
  });

  @override
  Future<void> download(String path, File destination) => _use('download', (sftp) async {
    final attrs = await _regularFile(sftp, path);
    final file = await sftp.open(path);
    try {
      final local = await destination.open(mode: FileMode.write);
      try {
        await for (final chunk in _readChunks(file, attrs.size)) {
          await local.writeFrom(chunk);
        }
      } finally {
        await local.close();
      }
    } finally {
      await file.close();
    }
  }, timeout: _transferDeadline);

  Stream<Uint8List> _readChunks(SftpFile file, int? size) async* {
    var bytesRead = 0;
    await for (final chunk in file.read(length: size == 0 ? null : size)) {
      bytesRead += chunk.length;
      yield chunk;
    }
    if (size != null && size > 0 && bytesRead != size) {
      throw const RouterFileException('文件在传输时发生变化，请重试');
    }
  }

  @override
  Future<void> upload(File source, String path) => _use('upload',
    (sftp) => _transferToNew(sftp, path, source.openRead().cast<Uint8List>()),
    timeout: _transferDeadline,
  );
}

/// Uses the same in-memory files as the demo router's existing RPC and CLI.
class DemoRouterFileService extends RouterFileService {
  DemoRouterFileService(this._textFiles, this._binaryFiles);

  final Map<String, String> _textFiles;
  final Map<String, Uint8List> _binaryFiles;
  final Set<String> _directories = {'/', '/root', '/tmp'};

  Set<String> get _files => {..._textFiles.keys, ..._binaryFiles.keys};

  Set<String> get _allDirectories {
    final paths = {..._directories};
    for (var path in {..._files, ..._directories}) {
      while (path != '/') {
        path = RouterFilePath.parent(path);
        paths.add(path);
      }
    }
    return paths;
  }

  Uint8List _bytes(String path) {
    final binary = _binaryFiles[path];
    if (binary != null) return binary;
    final text = _textFiles[path];
    if (text != null) return utf8.encode(text);
    throw const RouterFileException('文件已不存在，请刷新目录');
  }

  void _requireDirectory(String path) {
    if (!_allDirectories.contains(path)) {
      throw const RouterFileException('文件夹不存在');
    }
  }

  void _requireNew(String path) {
    _requireDirectory(RouterFilePath.parent(path));
    if (_files.contains(path) || _allDirectories.contains(path)) {
      throw const RouterFileException('目标已存在，请换一个名称或路径');
    }
  }

  void _write(String path, Uint8List bytes) {
    final decoded = utf8.decode(bytes, allowMalformed: true);
    if (listEquals(utf8.encode(decoded), bytes)) {
      _binaryFiles.remove(path);
      _textFiles[path] = decoded;
    } else {
      _textFiles.remove(path);
      _binaryFiles[path] = bytes;
    }
  }

  @override
  Future<List<RouterFileEntry>> list(String directory) async {
    _requireDirectory(directory);
    return RouterFileService._sorted([
      for (final path in _allDirectories)
        if (path != directory && RouterFilePath.parent(path) == directory)
          RouterFileEntry(path, RouterFileKind.directory),
      for (final path in _files)
        if (RouterFilePath.parent(path) == directory)
          RouterFileEntry(path, RouterFileKind.file, size: _bytes(path).length),
    ]);
  }

  @override
  Future<RouterFileEntry> inspect(String path) async {
    if (_allDirectories.contains(path)) {
      return RouterFileEntry(path, RouterFileKind.directory);
    }
    return RouterFileEntry(
      path,
      RouterFileKind.file,
      size: _bytes(path).length,
    );
  }

  @override
  Future<RouterTextFile> readText(String path) async =>
      RouterTextFile._(path, _bytes(path));

  @override
  Future<void> saveText(RouterTextFile document, String text) async {
    if (!listEquals(_bytes(document.path), document._original)) {
      throw const RouterFileException('路由器上的文件已被修改，请重新打开后再编辑');
    }
    _write(document.path, document._encode(text));
  }

  @override
  Future<void> createFile(String path) async {
    _requireNew(path);
    _textFiles[path] = '';
  }

  @override
  Future<void> createDirectory(String path) async {
    _requireNew(path);
    _directories.add(path);
  }

  @override
  Future<void> move(RouterFileEntry entry, String destination) async {
    final source = entry.path;
    if (source == destination) return;
    _requireNew(destination);
    if (destination.startsWith('$source/')) {
      throw const RouterFileException('不能将文件夹移动到它自身的目录中');
    }
    await inspect(source);
    // Preserve the source directory when its last file is moved out.
    _directories.add(RouterFilePath.parent(source));
    String replacement(String path) =>
        '$destination${path.substring(source.length)}';
    bool matching(String path) => path == source || path.startsWith('$source/');
    for (final path in _files.where(matching)) {
      final text = _textFiles.remove(path);
      final binary = _binaryFiles.remove(path);
      if (text != null) _textFiles[replacement(path)] = text;
      if (binary != null) _binaryFiles[replacement(path)] = binary;
    }
    for (final path in _directories.where(matching).toList()) {
      _directories.remove(path);
      _directories.add(replacement(path));
    }
  }

  @override
  Future<void> copy(String source, String destination) async {
    _requireNew(destination);
    _write(destination, _bytes(source));
  }

  @override
  Future<void> delete(RouterFileEntry entry) async {
    if (entry.kind == RouterFileKind.directory &&
        (await list(entry.path)).isNotEmpty) {
      throw const RouterFileException('请先清空文件夹再删除');
    }
    _directories.add(RouterFilePath.parent(entry.path));
    _directories.remove(entry.path);
    _textFiles.remove(entry.path);
    _binaryFiles.remove(entry.path);
  }

  @override
  Future<void> download(String path, File destination) =>
      destination.writeAsBytes(_bytes(path));

  @override
  Future<void> upload(File source, String path) async {
    if (await source.length() > 16 * 1024 * 1024) {
      throw const RouterFileException('离线测试模式支持 16 MiB 以内的文件');
    }
    final data = await source.readAsBytes();
    _requireNew(path);
    _write(path, data);
  }
}
