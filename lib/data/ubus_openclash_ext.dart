import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'openclash_models.dart';
import 'ssh_service.dart';
import 'ubus_client.dart';
import 'ubus_openwrt_ext.dart';

/// Direct OpenWrt `/ubus` extensions for OpenClash LuCI homepage & UCI management
/// (zero HTML scraping, zero WebView).
extension UbusOpenClashExtensions on UbusClient {
  static const configDir = '/etc/openclash/config';
  static const runLogPath = '/tmp/openclash.log';

  /// Fetches full OpenClash UCI config, YAML profile list, subscriptions, and
  /// service running status directly over `/ubus`.
  Future<OpenClashUciConfig> fetchOpenClashUciConfig({
    List<RouterService>? cachedServices,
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

    final uciAllFuture = tryUciGet('openclash');
    final filesFuture = _listOpenClashConfigs();
    final verFuture = readOpenClashPluginVersion();

    final uciAll = await uciAllFuture;
    final rawFiles = await filesFuture;
    final pluginVersion = await verFuture;

    if (oc == null && uciAll.isEmpty) {
      return const OpenClashUciConfig(installed: false);
    }

    // Locate main `config` section (either named `config` or first `.type == 'openclash'`).
    Map<String, dynamic> mainSec = asMap(uciAll['config']);
    if (mainSec.isEmpty) {
      for (final entry in uciAll.entries) {
        final m = asMap(entry.value);
        if (asStr(m['.type']) == 'openclash') {
          mainSec = m;
          break;
        }
      }
    }

    final subs = <OpenClashSubscription>[];
    for (final entry in uciAll.entries) {
      final m = asMap(entry.value);
      if (asStr(m['.type']) != 'config_subscribe') continue;
      subs.add(
        OpenClashSubscription(
          section: entry.key,
          name: asStr(m['name']) ?? entry.key,
          address: asStr(m['address']) ?? '',
          enabled: asBool(m['enabled'], fallback: true),
          subUa: asStr(m['sub_ua']) ?? '',
          subConvert: asBool(m['sub_convert']),
          convertAddress: asStr(m['convert_address']) ?? '',
          template: asStr(m['template']) ?? '',
          keyword: asStr(m['keyword']) ?? '',
          exKeyword: asStr(m['ex_keyword']) ?? '',
          emoji: asBool(m['emoji']),
          udp: asBool(m['udp']),
          skipCertVerify: asBool(m['skip_cert_verify']),
          sort: asBool(m['sort']),
        ),
      );
    }

    final activePath = asStr(mainSec['config_path']) ?? '';
    final activeBase = activePath.split('/').last;
    final profiles = <OpenClashConfigProfile>[
      for (final f in rawFiles)
        OpenClashConfigProfile(
          name: f.name,
          path: f.path,
          size: f.size,
          mtime: f.mtime,
          active: f.path == activePath || f.name == activeBase,
        ),
    ];

    return OpenClashUciConfig(
      installed: true,
      running: oc?.running ?? false,
      enabled: oc?.enabled ?? false,
      uciEnable: asBool(mainSec['enable']),
      enMode: asStr(mainSec['en_mode']) ?? 'fake-ip',
      operationMode: asStr(mainSec['operation_mode']) ?? 'rule',
      cnPort: asInt(mainSec['cn_port']) ?? 9090,
      dashboardPassword: asStr(mainSec['dashboard_password']) ?? '',
      configPath: activePath,
      enableMetaCore: asBool(mainSec['enable_meta_core'], fallback: true),
      enableUdpProxy: asBool(mainSec['enable_udp_proxy'], fallback: true),
      ipv6Enable: asBool(mainSec['ipv6_enable']),
      ipv6Dns: asBool(mainSec['ipv6_dns']),
      enableCustomDns: asBool(mainSec['enable_custom_dns']),
      disableUdpQuic: asBool(mainSec['disable_udp_quic']),
      enableTcpConcurrent: asBool(mainSec['enable_tcp_concurrent']),
      smallFlashMemory: asBool(mainSec['small_flash_memory']),
      intranetAllowed: asBool(mainSec['intranet_allowed']),
      findProcessMode: asStr(mainSec['find_process_mode']) ?? 'off',
      logLevel: asStr(mainSec['log_level']) ?? 'info',
      stackType: asStr(mainSec['stack_type']) ?? 'system',
      httpPort: asInt(mainSec['http_port']) ?? 7890,
      socksPort: asInt(mainSec['socks_port']) ?? 7891,
      mixedPort: asInt(mainSec['mixed_port']) ?? 7893,
      redirPort: asInt(mainSec['redir_port']) ?? 7892,
      tproxyPort: asInt(mainSec['tproxy_port']) ?? 7895,
      dnsPort: asInt(mainSec['dns_port']) ?? 7874,
      autoUpdate: asBool(mainSec['auto_update']),
      autoUpdateGeoip: asBool(
        mainSec['geoip_auto_update'] ?? mainSec['auto_update_geoip'],
      ),
      autoUpdateGeosite: asBool(mainSec['geosite_auto_update']),
      autoUpdateChnroute: asBool(mainSec['chnr_auto_update']),
      releaseBranch:
          (asStr(mainSec['release_branch']) ?? 'master').toLowerCase() == 'dev'
              ? 'dev'
              : 'master',
      smartEnable: asBool(mainSec['smart_enable']),
      pluginVersion: pluginVersion,
      configFiles: profiles,
      subscriptions: subs,
    );
  }

  Future<List<OpenClashConfigProfile>> _listOpenClashConfigs() async {
    try {
      final res = await call('file', 'list', {'path': configDir});
      final entries = asList(res['entries']);
      final out = <OpenClashConfigProfile>[];
      for (final raw in entries) {
        final m = asMap(raw);
        final name = asStr(m['name']) ?? '';
        final type = asStr(m['type']) ?? '';
        if (name.isEmpty || (type.isNotEmpty && type != 'file')) continue;
        final lower = name.toLowerCase();
        if (!lower.endsWith('.yaml') && !lower.endsWith('.yml')) continue;
        out.add(
          OpenClashConfigProfile(
            name: name,
            path: '$configDir/$name',
            size: asInt(m['size']) ?? 0,
            mtime: asInt(m['mtime']),
          ),
        );
      }
      out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Parses an installed `luci-app-openclash` version string from package
  /// database text (`/lib/apk/db/installed`, `/usr/lib/opkg/status`,
  /// `apk info -v`, `opkg list-installed`, or `package-manager-call` JSON).
  static String? extractOpenClashVersionFromPackageData(String raw) {
    final v = UbusClient.extractPackageVersionFromData(
      raw,
      'luci-app-openclash',
    );
    return v == null ? null : _normalizePluginVersion(v);
  }

  static String _normalizePluginVersion(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return cleaned;
    if (RegExp(r'^\d').hasMatch(cleaned)) {
      return 'v$cleaned';
    }
    return cleaned;
  }

  /// Reads installed OpenClash LuCI plugin version across OpenClash version
  /// files, APK/OPKG package databases, and direct package manager queries.
  Future<String?> readOpenClashPluginVersion() async {
    for (final path in const [
      '/etc/openclash/openclash_version',
      '/usr/share/openclash/res/openclash_version',
    ]) {
      final txt = await tryReadTextFile(path);
      if (txt != null) {
        final line = txt.trim().split('\n').first.trim();
        if (line.isNotEmpty && line.length <= 48) {
          return _normalizePluginVersion(line);
        }
      }
    }

    // Read APK / OPKG installed package databases directly (works even when
    // rpcd denies `file.exec /bin/sh`).
    for (final dbPath in const [
      '/lib/apk/db/installed',
      '/usr/lib/opkg/status',
    ]) {
      final db = await tryReadTextFile(dbPath);
      if (db != null) {
        final v = extractOpenClashVersionFromPackageData(db);
        if (v != null) return v;
      }
    }

    // Try direct single-package queries via `/cgi-bin/cgi-exec` or `file.exec`.
    for (final cmd in const [
      ('/usr/bin/apk', ['info', '-v', 'luci-app-openclash']),
      ('/bin/opkg', ['list-installed', 'luci-app-openclash']),
    ]) {
      final cgi = await execDirectCgi(cmd.$1, cmd.$2);
      if (cgi != null) {
        final v = extractOpenClashVersionFromPackageData(cgi);
        if (v != null) return v;
      }
      try {
        final res = await execCommand(cmd.$1, cmd.$2);
        if (res.stdout.trim().isNotEmpty) {
          final v = extractOpenClashVersionFromPackageData(res.stdout);
          if (v != null) return v;
        }
      } catch (_) {}
    }

    // Final fallback: `/usr/libexec/package-manager-call list-installed`
    // (same transport used by OpenWrt LuCI Software page).
    final pmCgi = await execDirectCgi(
      '/usr/libexec/package-manager-call',
      const ['list-installed'],
    );
    if (pmCgi != null) {
      final v = extractOpenClashVersionFromPackageData(pmCgi);
      if (v != null) return v;
    }
    try {
      final pmExec = await execCommand(
        '/usr/libexec/package-manager-call',
        const ['list-installed'],
      );
      if (pmExec.stdout.trim().isNotEmpty) {
        final v = extractOpenClashVersionFromPackageData(pmExec.stdout);
        if (v != null) return v;
      }
    } catch (_) {}

    return null;
  }

  /// Updates OpenClash main UCI `config` options and commits.
  Future<void> saveOpenClashUciOptions(
    Map<String, dynamic> values, {
    bool restartService = false,
  }) async {
    await uciSetValues('openclash', 'config', values);
    await uciCommit('openclash');
    if (restartService) {
      await controlService('openclash', 'restart');
    }
  }

  /// Switches the active YAML profile in UCI and optionally restarts OpenClash.
  Future<void> switchOpenClashConfigProfile(
    String configPath, {
    bool restartService = true,
  }) async {
    await uciSetValues('openclash', 'config', {'config_path': configPath});
    await uciCommit('openclash');
    if (restartService) {
      await controlService('openclash', 'restart');
    }
  }

  Future<String> readOpenClashConfigYaml(
    String path, {
    RouterProfile? sshProfile,
    SshService sshService = const SshService(),
  }) async {
    // 1. Primary: ubus `file.read`
    try {
      final res = await call('file', 'read', {'path': path, 'base64': false});
      return res['data']?.toString() ?? '';
    } catch (_) {}
    // 2. Fallback: `/cgi-bin/cgi-exec` `/bin/cat`
    final cgi = await execDirectCgi('/bin/cat', [path]);
    if (cgi != null) return cgi;
    // 3. Fallback: ubus `file.exec` `/bin/cat`
    try {
      final exec = await execCommand('/bin/cat', [path]);
      if (exec.ok) return exec.stdout;
    } catch (_) {}
    // 4. Fallback: SSH direct read when rpcd ACL denies `/etc/openclash/config`
    if (sshProfile != null &&
        (sshProfile.password.isNotEmpty || sshProfile.hasPrivateKey)) {
      final safe = path.replaceAll("'", "'\\''");
      final ssh = await sshService.runCommand(sshProfile, "cat '$safe'");
      if (ssh.ok) return ssh.stdout;
      throw UbusException(
        ssh.stderr.trim().isNotEmpty
            ? ssh.stderr.trim()
            : '通过 SSH 读取配置文件失败',
      );
    }
    throw const UbusException(
      '路由器 rpcd 未开放读取该配置文件权限，请在路由器列表配置 SSH 密码或私钥以自动回退编辑',
    );
  }

  Future<void> saveOpenClashConfigYaml(
    String path,
    String content, {
    RouterProfile? sshProfile,
    SshService sshService = const SshService(),
  }) async {
    try {
      await writeTextFile(path, content);
      return;
    } catch (_) {}
    // Fallback 1: upload via `/cgi-bin/cgi-upload`
    try {
      final bytes = utf8.encode(content);
      await uploadCgiFile(
        remotePath: path,
        openStream: () => Stream<List<int>>.value(bytes),
        byteLength: bytes.length,
        fileName: path.split('/').last,
        fileMode: '0644',
      );
      return;
    } catch (_) {}
    // Fallback 2: SSH write
    if (sshProfile != null &&
        (sshProfile.password.isNotEmpty || sshProfile.hasPrivateKey)) {
      final safe = path.replaceAll("'", "'\\''");
      final b64 = base64Encode(utf8.encode(content));
      final ssh = await sshService.runCommand(
        sshProfile,
        "printf '%s' '$b64' | base64 -d > '$safe'",
      );
      if (ssh.ok) return;
      throw UbusException(
        ssh.stderr.trim().isNotEmpty ? ssh.stderr.trim() : '通过 SSH 写入配置失败',
      );
    }
    throw const UbusException(
      '路由器 rpcd 未开放写入该配置文件权限，请检查路由器 SSH 认证设置',
    );
  }

  Future<void> deleteOpenClashConfigYaml(String path) async {
    final clean = path.trim();
    if (!clean.startsWith('$configDir/') || clean.contains('..')) {
      throw const UbusException('拒绝删除非 OpenClash 配置目录内的文件');
    }
    final res = await execCommand('/bin/rm', ['-f', clean]);
    if (!res.ok) {
      throw UbusException(
        res.stderr.isNotEmpty ? res.stderr.trim() : '删除配置文件失败 (code ${res.code})',
      );
    }
  }

  /// Creates or updates a `config_subscribe` UCI section.
  Future<String> saveOpenClashSubscription(OpenClashSubscription sub) async {
    final values = <String, dynamic>{
      'name': sub.name.trim(),
      'address': sub.address.trim(),
      'enabled': sub.enabled ? '1' : '0',
      'sub_convert': sub.subConvert ? '1' : '0',
      'emoji': sub.emoji ? '1' : '0',
      'udp': sub.udp ? '1' : '0',
      'skip_cert_verify': sub.skipCertVerify ? '1' : '0',
      'sort': sub.sort ? '1' : '0',
    };
    final toDelete = <String>[];
    void optField(String key, String raw) {
      final v = raw.trim();
      if (v.isNotEmpty) {
        values[key] = v;
      } else {
        toDelete.add(key);
      }
    }

    optField('sub_ua', sub.subUa);
    optField('convert_address', sub.convertAddress);
    optField('template', sub.template);
    optField('keyword', sub.keyword);
    optField('ex_keyword', sub.exKeyword);

    String section = sub.section.trim();
    if (section.isEmpty) {
      section = await uciAddSection('openclash', 'config_subscribe', values);
    } else {
      await uciSetValues('openclash', section, values);
      for (final key in toDelete) {
        try {
          await call('uci', 'delete', {
            'config': 'openclash',
            'section': section,
            'option': key,
          });
        } on UbusException catch (e) {
          if (e.code != 4 && e.code != 5) rethrow;
        }
      }
    }
    await uciCommit('openclash');
    return section;
  }

  Future<void> deleteOpenClashSubscription(String section) async {
    await uciDeleteOptionOrSection('openclash', section);
    await uciCommit('openclash');
  }

  /// Triggers an OpenClash maintenance or updater script under `/usr/share/openclash/`.
  ///
  /// Uses exit-code-aware execution (`file.exec` with transparent SSH fallback)
  /// first so updater scripts are never accidentally launched twice on empty
  /// output or timeout; only falls back to `/cgi-bin/cgi-exec` if `file.exec`
  /// was definitively rejected by rpcd ACL before launch.
  Future<CommandExecResult> runOpenClashScript(String scriptName) async {
    const allowed = <String>{
      'openclash.sh',
      'openclash_geoip.sh',
      'openclash_geosite.sh',
      'openclash_chnroute.sh',
      'openclash_rule.sh',
      'openclash_ipdb.sh',
      'openclash_update.sh',
      'openclash_core.sh',
    };
    if (!allowed.contains(scriptName)) {
      throw UbusException('不支持的 OpenClash 脚本：$scriptName');
    }
    final scriptPath = '/usr/share/openclash/$scriptName';
    try {
      final res = await execCommand(scriptPath);
      if (res.code == 126 || res.code == 127) {
        return await execCommand('/bin/sh', [scriptPath]);
      }
      return res;
    } on UbusException catch (e) {
      if (!(e.accessDenied || e.code == 6 || e.code == -32002)) {
        // Timeout or transport uncertainty: do not re-launch the updater.
        rethrow;
      }
      // Confirmed pre-execution rpcd ACL denial (and SSH not available):
      // try direct script path over `/cgi-bin/cgi-exec` once.
      final directCgi = await execDirectCgi(
        scriptPath,
        const [],
        const Duration(seconds: 90),
      );
      if (directCgi != null) {
        return (ok: true, code: 0, stdout: directCgi, stderr: '');
      }
      rethrow;
    }
  }

  /// Parses `vernesong/OpenClash/core/{branch}/core_version` (line 1 = Meta,
  /// line 2 = Meta Smart) — identical to OpenClash's own `openclash_core.sh`.
  static String? extractOpenClashCoreVersion(
    String raw, {
    bool smart = false,
  }) {
    final lines = raw
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (lines.isEmpty) return null;
    if (smart) {
      for (final line in lines) {
        if (line.toLowerCase().contains('smart')) return line;
      }
      return lines.length >= 2 ? lines[1] : lines.first;
    }
    for (final line in lines) {
      if (!line.toLowerCase().contains('smart')) return line;
    }
    return lines.first;
  }

  /// Extracts an `alpha-xxxxxxx` tag from MetaCubeX/mihomo `Prerelease-Alpha`
  /// release assets or description text.
  static String? extractMihomoAlphaVersion(Map<String, dynamic>? releaseJson) {
    if (releaseJson == null || releaseJson.isEmpty) return null;
    final pattern = RegExp(r'alpha-[0-9a-f]{6,12}', caseSensitive: false);
    for (final item in asList(releaseJson['assets'])) {
      if (item is Map) {
        final name = asStr(asMap(item)['name']) ?? '';
        final m = pattern.firstMatch(name);
        if (m != null) return m.group(0)!.toLowerCase();
      }
    }
    for (final field in [releaseJson['name'], releaseJson['body']]) {
      final s = asStr(field);
      if (s != null) {
        final m = pattern.firstMatch(s);
        if (m != null) return m.group(0)!.toLowerCase();
      }
    }
    return asStr(releaseJson['tag_name']);
  }

  /// Checks latest upstream OpenClash plugin & Mihomo core versions matching
  /// OpenClash LuCI's own update channel (`vernesong/OpenClash/core/{branch}/core_version`).
  Future<({String? pluginLatest, String? coreLatest, String? pluginNotes})>
  fetchOpenClashLatestReleases({
    bool preferAlphaCore = false,
    String releaseBranch = 'master',
    bool smartCore = false,
  }) async {
    if (demoBackend != null) {
      return demoBackend!.fetchOpenClashLatestReleases();
    }
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 5);
    Future<String?> getText(String url, {bool githubJson = false}) async {
      try {
        final req = await http.getUrl(Uri.parse(url)).timeout(
          const Duration(seconds: 6),
        );
        req.headers.set(HttpHeaders.userAgentHeader, 'MyWRT/1.5');
        if (githubJson) {
          req.headers.set(
            HttpHeaders.acceptHeader,
            'application/vnd.github+json',
          );
        }
        final resp = await req.close().timeout(const Duration(seconds: 6));
        if (resp.statusCode != 200) return null;
        return await utf8.decodeStream(resp).timeout(
          const Duration(seconds: 6),
        );
      } catch (_) {
        return null;
      }
    }

    Future<Map<String, dynamic>?> getJson(String url) async {
      final text = await getText(url, githubJson: true);
      if (text == null || text.trim().isEmpty) return null;
      try {
        return asMap(jsonDecode(text));
      } catch (_) {
        return null;
      }
    }

    try {
      final branch = releaseBranch == 'dev' ? 'dev' : 'master';
      final ocRelFuture = getJson(
        'https://api.github.com/repos/vernesong/OpenClash/releases/latest',
      );
      final Future<String?> coreLatestFuture = preferAlphaCore
          ? () async {
              // Primary: OpenClash's own exact core channel file used by `openclash_core.sh`.
              final raw = await getText(
                'https://raw.githubusercontent.com/vernesong/OpenClash/core/$branch/core_version',
              );
              if (raw != null) {
                final v = extractOpenClashCoreVersion(raw, smart: smartCore);
                if (v != null && v.isNotEmpty) return v;
              }
              // Fallback: upstream MetaCubeX/mihomo Prerelease-Alpha.
              final rel = await getJson(
                'https://api.github.com/repos/MetaCubeX/mihomo/releases/tags/Prerelease-Alpha',
              );
              return extractMihomoAlphaVersion(rel);
            }()
          : getJson(
              'https://api.github.com/repos/MetaCubeX/mihomo/releases/latest',
            ).then((rel) => asStr(rel?['tag_name']));

      final results = await Future.wait<Object?>([
        ocRelFuture,
        coreLatestFuture,
      ]);
      final ocRel = results[0] as Map<String, dynamic>?;
      final coreLatest = results[1] as String?;
      return (
        pluginLatest: asStr(ocRel?['tag_name']),
        coreLatest: coreLatest,
        pluginNotes: asStr(ocRel?['name']),
      );
    } finally {
      http.close(force: true);
    }
  }

  /// Reads OpenClash plugin service log (`/tmp/openclash.log`), returning the
  /// newest tail lines to keep memory usage bounded.
  Future<List<String>> fetchOpenClashRunLog({int maxLines = 300}) async {
    final raw = await tryReadTextFile(runLogPath);
    if (raw == null || raw.trim().isEmpty) return const [];
    final lines = raw
        .split('\n')
        .map((e) => e.trimRight())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (lines.length <= maxLines) return lines;
    return lines.sublist(lines.length - maxLines);
  }

  Future<void> clearOpenClashRunLog() async {
    await writeTextFile(runLogPath, '');
  }
}
