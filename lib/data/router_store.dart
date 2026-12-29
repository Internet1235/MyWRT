import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import 'app_logger.dart';
import 'demo_router_backend.dart';
import 'format_utils.dart';
import 'models.dart';
import 'local_traffic.dart';
import 'passwall_models.dart';
import 'prefs_store.dart';
import 'ssh_service.dart';
import 'ubus_client.dart';
import 'ubus_homeproxy_ext.dart';
import 'ubus_openwrt_ext.dart';
import 'ubus_passwall_ext.dart';
import 'package:maofan_router/ui/language.dart';

export 'homeproxy_models.dart';
export 'passwall_models.dart';
export 'ubus_client.dart' show InstalledRouterApp;

typedef ActionResult = ({bool ok, String message});

/// FlClash-inspired palette presets matching Prism UI's HCT seed color engine.
const themeSeedPresets = <(String name, int argb)>[
  ('蔚蓝', 0xFF2F6BFF),
  ('青碧', 0xFF0EA5E9),
  ('翡翠', 0xFF10B981),
  ('紫罗兰', 0xFF7C5CFF),
  ('玫瑰', 0xFFF43F5E),
  ('琥珀', 0xFFF59E0B),
  ('石板灰', 0xFF64748B),
];

typedef ProxyIpFetcher = Future<ProxyOutboundIpInfo?> Function();
typedef AppReleaseFetcher = Future<AppReleaseInfo?> Function();

/// Latest shared MyWRT release metadata fetched from GitHub Releases.
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.version,
    required this.tagName,
    this.name = '',
    this.notes = const [],
    this.htmlUrl = RouterStore.appReleasesUrl,
    this.apkDownloadUrl,
    this.ipaDownloadUrl,
    this.publishedDate = '',
  });

  final String version;
  final String tagName;
  final String name;
  final List<String> notes;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final String? ipaDownloadUrl;
  final String publishedDate;

  /// A release can exist before an installation package for iOS is published.
  static AppReleaseInfo? fromGithubJson(Map<String, dynamic> json) {
    final tagName = (asStr(json['tag_name']) ?? '').trim();
    final version = tagName.replaceFirst(RegExp(r'^[vV]'), '').trim();
    if (version.isEmpty || _commonAppVersion(version) == null) return null;
    final notes = (asStr(json['body']) ?? '')
        .split('\n')
        .map((l) => l.trim().replaceFirst(RegExp(r'^[-*•#]+\s*'), ''))
        .where((l) => l.isNotEmpty)
        .take(8)
        .toList();

    String? apkUrl;
    String? ipaUrl;
    var ipaRank = -1;
    for (final asset in asList(json['assets'])) {
      if (asset is! Map) continue;
      final am = asMap(asset);
      final name = (asStr(am['name']) ?? '').toLowerCase();
      final url = asStr(am['browser_download_url']) ?? '';
      if (url.isEmpty) continue;
      if (name.endsWith('.apk')) apkUrl ??= url;
      if (name.endsWith('.ipa') && !name.contains('simulator')) {
        // Do not prefer a device-specific development build over a
        // generally distributable package when both are attached.
        final rank = name.contains('development') ? 0 : 1;
        if (rank > ipaRank) {
          ipaUrl = url;
          ipaRank = rank;
        }
      }
    }
    final htmlUrl = asStr(json['html_url']);
    return AppReleaseInfo(
      version: version,
      tagName: tagName,
      name: asStr(json['name']) ?? tagName,
      notes: notes,
      htmlUrl: htmlUrl == null || htmlUrl.isEmpty
          ? RouterStore.appReleasesUrl
          : htmlUrl,
      apkDownloadUrl: apkUrl,
      ipaDownloadUrl: ipaUrl,
      publishedDate: (asStr(json['published_at']) ?? '').split('T').first,
    );
  }
}

/// Legacy tags such as 1.7.1.261224.3 encode Android build details.
/// A shared iOS marketing version only compares the three release components.
String? _commonAppVersion(String value) => RegExp(
  r'^([0-9]+\.[0-9]+\.[0-9]+)(?:[.+(\-].*)?$',
).firstMatch(value.trim().replaceFirst(RegExp(r'^[vV]'), ''))?.group(1);

class RouterStore extends ChangeNotifier {
  static const String appProjectUrl =
      'https://github.com/liuayueeryuan0313/MyWRT';
  static const String appReleasesUrl =
      'https://github.com/liuayueeryuan0313/MyWRT/releases';
  static const String appIssuesUrl =
      'https://github.com/liuayueeryuan0313/MyWRT/issues';
  static const String appDeveloperUrl = 'https://github.com/liuayueeryuan0313';
  static const String appLatestReleaseApiUrl =
      'https://api.github.com/repos/liuayueeryuan0313/MyWRT/releases/latest';

  RouterStore({
    UbusClient? client,
    PrefsStore? prefs,
    SshService? sshService,
    this.proxyIpFetcher,
    this.appReleaseFetcher,
  }) : _postOverride = client?.postOverride,
       _client = client ?? UbusClient(),
       prefs = prefs ?? PrefsStore(),
       sshService = sshService ?? const SshService() {
    _client.sshService = this.sshService;
    _client.sshProfileProvider = () => activeProfile;
    SshService.onPinHostKey = pinProfileSshHostKey;
  }

  final UbusHttpPost? _postOverride;
  UbusClient _client;
  UbusClient get client => _client;
  final PrefsStore prefs;
  final SshService sshService;
  final ProxyIpFetcher? proxyIpFetcher;
  final AppReleaseFetcher? appReleaseFetcher;
  final Map<String, DemoRouterBackend> _demoBackends = {};

  DemoRouterBackend demoBackendFor(RouterProfile profile) {
    return _demoBackends.putIfAbsent(
      profile.id,
      () => DemoRouterBackend(profileName: profile.name),
    );
  }

  DemoRouterBackend? get activeDemoBackend {
    final p = activeProfile;
    if (p == null || !p.isDemo) return null;
    return demoBackendFor(p);
  }

  bool get isDemoActive => activeProfile?.isDemo == true;

  static const _historyCap = 45;
  static const _maxSyslogEntries = 400;
  int _sessionGen = 0;
  int get sessionGen => _sessionGen;
  bool _disposed = false;
  bool get isDisposed => _disposed;

  SnapshotResponse? _clientItemsCacheSnapshot;
  final Map<(bool, ClientSortMode, bool, bool), List<ClientDisplayItem>>
      _clientItemsCache = {};

  // Fine-grained notifiers so background polling never triggers full-app
  // PrismApp/Theme rebuilds or offscreen tab repaints.
  final ValueNotifier<int> appRevision = ValueNotifier(0);
  final ValueNotifier<int> snapshotRevision = ValueNotifier(0);
  final ValueNotifier<int> connectionsRevision = ValueNotifier(0);
  final ValueNotifier<int> networkRevision = ValueNotifier(0);
  final ValueNotifier<int> systemRevision = ValueNotifier(0);
  final ValueNotifier<int> appsRevision = ValueNotifier(0);
  final ValueNotifier<int> dashboardLayoutRevision = ValueNotifier(0);
  final ValueNotifier<int> clientsFilterRevision = ValueNotifier(0);
  final ValueNotifier<int> profilesRevision = ValueNotifier(0);
  final ValueNotifier<int> realtimeRevision = ValueNotifier(0);
  final ValueNotifier<int> packagesRevision = ValueNotifier(0);
  final ValueNotifier<bool> busyNotifier = ValueNotifier(false);

  // Saved router profiles & version info
  List<RouterProfile> routerProfiles = const [];
  String activeProfileId = '';
  String appVersionName = PrefsStore.fallbackVersionName;
  int appBuildNumber = PrefsStore.fallbackBuildNumber;
  String get appVersionLabel => appVersionName.endsWith(')')
      ? 'v$appVersionName'
      : 'v$appVersionName ($appBuildNumber)';

  // Android and iOS share one GitHub Releases feed.
  bool get supportsAppUpdates =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  bool get isIOSAppUpdate => defaultTargetPlatform == TargetPlatform.iOS;
  bool get latestAppReleaseHasIOSPackage =>
      latestAppRelease?.ipaDownloadUrl?.isNotEmpty == true;
  bool autoCheckAppUpdate = true;
  bool checkingAppUpdate = false;
  AppReleaseInfo? latestAppRelease;
  String? appUpdateCheckError;
  DateTime? lastAppUpdateCheckedAt;
  bool _appAutoUpdateCheckedThisRun = false;

  bool get hasAppUpdate =>
      latestAppRelease != null &&
      latestAppRelease!.version.isNotEmpty &&
      compareAppReleaseVersions(
        latestAppRelease!.version,
        appVersionName,
        platform: defaultTargetPlatform,
      ) > 0;

  // Dashboard card layout (FlClash-style add / delete / drag-reorder)
  List<DashboardCardId> dashboardCards = List<DashboardCardId>.of(
    DashboardCardId.defaultOrder,
  );
  bool dashboardEditing = false;

  // Clients page sort & filter state (controlled via top-right PopupMenu & category bar)
  ClientSortMode clientSortMode = ClientSortMode.rate;
  bool clientSortAsc = false;
  String clientStatusFilter = 'online'; // online | offline | all
  String clientAccessFilter = 'all'; // all | wifi | 2.4g | 5g | 6g | wired
  String clientCategoryFilter = 'all'; // all | phone | laptop | tablet | ...
  bool clientGroupByCategory = false;

  // Preferences
  bool initialized = false;
  String host = 'http://10.0.0.1';
  String username = 'root';
  String savedPassword = '';
  bool rememberPassword = true;
  int refreshSeconds = 3;

  // Appearance (FlClash-inspired Prism UI settings)
  int seedArgb = 0xFF2F6BFF;
  String languageKey = 'system';

  Future<void> setLanguage(String value) async {
    if (languageKey == value) return;
    languageKey = value;
    await prefs.setString('language', value);
    _bumpApp();
  }

  String themeModeKey = 'system'; // system | light | dark
  String colorStyleKey = 'vivid'; // vivid | soft | tinted | monochrome
  String glassQualityKey = 'standard'; // standard | ultra | off
  bool pureBlack = false;

  // Auth / Connection
  bool loggedIn = false;
  bool loggingIn = false;
  bool autoConnecting = false;
  String? loginError;

  // Snapshot & live history
  SnapshotResponse? snapshot;
  bool loadingSnapshot = false;
  String? lastError;
  DateTime? lastUpdated;
  String? selectedWanName;
  DateTime? _lastSnapshotCacheSavedAt;

  CpuTicks? _prevCpu;
  ByteTotals? _prevCounters;
  int? _prevSnapshotTime;
  double? computedCpuPercent;
  RatePair currentRate = RatePair.zero;

  final List<double> rxSeries = [];
  final List<double> txSeries = [];
  int historyRevision = 0;
  bool _historyBootstrapped = false;

  // Connections (secondary page; MaoFan v1.3.0 supports list + flow graph)
  ConnectionsResponse? connections;
  bool loadingConnections = false;
  bool connectionsPaused = false;
  String connFilterIp = '';
  String connFilterProto = 'all';
  String connFilterState = 'all';
  String connFilterQuery = '';
  String connViewMode = 'list'; // list | graph
  String connGraphGroupBy = 'ip'; // ip | ip_port | subnet
  String connGraphScope = 'external'; // external | all
  String connGraphWeight = 'rate'; // rate | bytes | count

  // Network (Wireless / Interfaces / Physical Devices / UPnP)
  List<WifiConfigItem> wifiConfigs = const [];
  List<NetworkInterfaceDetail> interfaces = const [];
  Map<String, NetworkDeviceStatus> deviceStatuses = const {};
  List<UpnpRule> upnpRules = const [];
  UpnpConfig? upnpConfig;
  bool loadingNetwork = false;
  String? networkError;

  // System (Services / Logs)
  List<RouterService> services = const [];
  List<SyslogEntry> syslog = const [];
  bool loadingSystem = false;
  String? systemError;

  // Apps (OpenClash, PassWall, HomeProxy & Network Share) + Proxy Outbound IP
  OpenClashSummary openClash = const OpenClashSummary();
  PassWallSummary passWall = const PassWallSummary();
  HomeProxySummary homeProxy = const HomeProxySummary();
  UuBooster uuBooster = const UuBooster();
  NetworkShareState networkShare = const NetworkShareState();
  List<InstalledRouterApp> installedApps = const [];
  ProxyOutboundIpInfo? proxyOutboundIp;
  int _appsRequest = 0;
  bool loadingApps = false;
  bool appsEverLoaded = false;
  bool loadingProxyIp = false;
  DateTime? _lastProxyIpFetchAt;
  String? appsError;

  // Realtime Stats (OpenWrt luci.getRealtimeStats 4 views)
  RealtimeStatsSnapshot realtimeStats = const RealtimeStatsSnapshot();
  bool loadingRealtimeStats = false;
  String? realtimeStatsError;

  // Package Manager (apk / opkg)
  PackageBackend packageBackend = PackageBackend.unknown;
  List<RouterPackage> routerPackages = const [];
  List<PackageMountPoint> packageMounts = const [];
  bool loadingPackages = false;
  String? packagesError;

  // MaoFan 1.2.0 online update & notices state
  String maofanInstalledVersion = '';
  bool maofanMissing = false;
  DateTime? _nextMaofanProbe;
  LocalTraffic? _localTraffic;
  TrafficStats get trafficStats =>
      _localTraffic?.stats ?? snapshot?.trafficStats ?? const TrafficStats();
  bool get hasLiveRate => !maofanMissing || _localTraffic?.rate != null;

  String get _maofanNoticeKey => 'maofanNoticeDismissed_$activeProfileId';
  bool get showMaofanNotice =>
      maofanMissing && !prefs.getBool(_maofanNoticeKey);
  Future<void> dismissMaofanNotice() async {
    await prefs.setBool(_maofanNoticeKey, true);
    _bumpApp();
  }

  MaofanReleaseInfo? maofanLatestRelease;
  bool checkingMaofanUpdate = false;
  String? maofanUpdateCheckError;
  bool offloadNoticeDismissed = false;

  void dismissOffloadNotice() {
    if (offloadNoticeDismissed) return;
    offloadNoticeDismissed = true;
    _bumpSnapshot();
  }

  Timer? _pollTimer;
  Timer? _connTimer;
  Timer? _autoReconnectTimer;
  int _autoReconnectAttempts = 0;
  bool _pollingNow = false;
  bool _pollingConnNow = false;
  bool _connectionsActive = false;
  int _busyCount = 0;

  void _pushBusy(bool delta) {
    if (_disposed) return;
    _busyCount = math.max(0, _busyCount + (delta ? 1 : -1));
    final next = _busyCount > 0;
    if (busyNotifier.value != next) {
      busyNotifier.value = next;
    }
  }

  void _bumpApp() {
    if (_disposed) return;
    appRevision.value++;
    notifyListeners();
  }

  void _bumpSnapshot() {
    if (_disposed) return;
    snapshotRevision.value++;
  }

  void _bumpConnections() {
    if (_disposed) return;
    connectionsRevision.value++;
  }

  void _bumpNetwork() {
    if (_disposed) return;
    networkRevision.value++;
  }

  void _bumpSystem() {
    if (_disposed) return;
    systemRevision.value++;
  }

  void _bumpApps() {
    if (_disposed) return;
    appsRevision.value++;
  }

  /// Safe external hook for controllers (e.g. OpenClashController) to notify
  /// Apps listeners after checking session generation and disposal.
  void notifyAppsUpdated() => _bumpApps();

  void _bumpProfiles() {
    if (_disposed) return;
    profilesRevision.value++;
  }

  void _bumpRealtime() {
    if (_disposed) return;
    realtimeRevision.value++;
  }

  void _bumpPackages() {
    if (_disposed) return;
    packagesRevision.value++;
  }

  RouterProfile? _profileById(String id) {
    if (id.isEmpty) return activeProfile;
    for (final p in routerProfiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  UbusClient _createClientForProfile({
    String? profileId,
    RouterProfile? profile,
    String pinnedTlsSha256 = '',
    void Function(String sha256)? onPinTlsFingerprint,
  }) {
    final targetProfile =
        profile ??
        (profileId != null && profileId.isNotEmpty
            ? _profileById(profileId)
            : null);
    final demo = targetProfile?.isDemo == true
        ? demoBackendFor(targetProfile!)
        : null;
    final c = UbusClient(
      postOverride: demo != null ? null : _postOverride,
      demoBackend: demo,
      pinnedTlsSha256: pinnedTlsSha256,
      onPinTlsFingerprint:
          onPinTlsFingerprint ??
          (profileId != null && profileId.isNotEmpty
              ? (fp) => pinProfileTlsFingerprint(profileId, fp)
              : null),
    );
    c.sshService = sshService;
    c.sshProfileProvider = () => profileId != null && profileId.isNotEmpty
        ? _profileById(profileId)
        : activeProfile;
    return c;
  }

  void pinProfileTlsFingerprint(String profileId, String sha256) {
    if (_disposed || profileId.isEmpty || sha256.isEmpty) return;
    final idx = routerProfiles.indexWhere((p) => p.id == profileId);
    if (idx < 0) return;
    if (routerProfiles[idx].tlsCertSha256.toLowerCase() ==
        sha256.toLowerCase()) {
      return;
    }
    final next = List<RouterProfile>.of(routerProfiles);
    next[idx] = next[idx].copyWith(tlsCertSha256: sha256.toLowerCase());
    routerProfiles = next;
    if (profileId == activeProfileId) {
      _client.updatePinnedTlsSha256(sha256.toLowerCase());
    }
    unawaited(_persistProfiles());
    _bumpProfiles();
  }

  void pinProfileSshHostKey(String profileId, String sha256) {
    if (_disposed || profileId.isEmpty || sha256.isEmpty) return;
    if (profileId.startsWith('terminal:')) {
      final current = terminalProfile;
      if (current.id == profileId && current.sshHostKeySha256.isEmpty) {
        unawaited(saveTerminalProfile(current.copyWith(sshHostKeySha256: sha256)));
      }
      return;
    }
    final idx = routerProfiles.indexWhere((p) => p.id == profileId);
    if (idx < 0) return;
    if (routerProfiles[idx].sshHostKeySha256.toLowerCase() ==
        sha256.toLowerCase()) {
      return;
    }
    final next = List<RouterProfile>.of(routerProfiles);
    next[idx] = next[idx].copyWith(sshHostKeySha256: sha256.toLowerCase());
    routerProfiles = next;
    unawaited(_persistProfiles());
    _bumpProfiles();
  }

  Future<void> clearProfileTrustedFingerprints(String profileId) async {
    final idx = routerProfiles.indexWhere((p) => p.id == profileId);
    if (idx < 0) return;
    final next = List<RouterProfile>.of(routerProfiles);
    next[idx] = next[idx].copyWith(tlsCertSha256: '', sshHostKeySha256: '');
    routerProfiles = next;
    if (profileId == activeProfileId) {
      _client.updatePinnedTlsSha256('');
    }
    await _persistProfiles();
    _bumpProfiles();
  }

  RouterProfile? get activeProfile {
    if (routerProfiles.isEmpty) return null;
    for (final p in routerProfiles) {
      if (p.id == activeProfileId) return p;
    }
    return routerProfiles.first;
  }

  RouterProfile get sshProfile {
    final profile = activeProfile;
    if (profile != null && profile.cleanHost.isNotEmpty) return profile;
    return RouterProfile(
      id: 'ad_hoc',
      name: activeRouterDisplayName,
      host: host,
      username: username,
      password: savedPassword,
    );
  }

  // Terminal overrides are separate from uBus, SFTP and management commands.
  String _terminalKey(String id) => 'terminal_profile_$id';

  RouterProfile get terminalProfile {
    final base = sshProfile;
    final raw = prefs.getSecret(_terminalKey(base.id));
    if (raw.isEmpty) return base;
    try {
      return RouterProfile.fromJson(asMap(jsonDecode(raw)));
    } on FormatException {
      return base;
    }
  }

  Future<void> saveTerminalProfile(RouterProfile? draft) async {
    final base = sshProfile;
    final key = _terminalKey(base.id);
    if (draft == null) {
      await prefs.removeSecret(key);
    } else {
      final profile = draft.copyWith(
        id: 'terminal:${base.id}:${draft.sshHost}:${draft.sshPort}',
        password: draft.sshAuthMode == SshAuthMode.password
            ? draft.password
            : '',
        sshPrivateKey: draft.sshAuthMode == SshAuthMode.privateKey
            ? draft.sshPrivateKey
            : '',
        sshPassphrase: draft.sshAuthMode == SshAuthMode.privateKey
            ? draft.sshPassphrase
            : '',
        tlsCertSha256: '',
      );
      await prefs.setSecret(key, jsonEncode(profile.toJson()));
    }
    _bumpProfiles();
  }

  String get activeRouterDisplayName {
    final p = activeProfile;
    if (p != null && p.name.trim().isNotEmpty) {
      return p.name.trim();
    }
    final hn = snapshot?.board.hostname.trim() ?? '';
    if (hn.isNotEmpty) return hn;
    final model = snapshot?.board.model.trim() ?? '';
    if (model.isNotEmpty && model != 'OpenWrt Router') return model;
    if (p != null && p.displayAddress != '-') return p.displayAddress;
    return 'MyWRT';
  }

  String get activeRouterLogoKey => activeProfile?.logoKey ?? 'router';

  Color get activeRouterColor => Color(activeProfile?.colorArgb ?? seedArgb);

  ui.ThemeMode get themeMode => switch (themeModeKey) {
    'light' => ui.ThemeMode.light,
    'dark' => ui.ThemeMode.dark,
    _ => ui.ThemeMode.system,
  };

  ui.ColorStyle get colorStyle => switch (colorStyleKey) {
    'soft' => ui.ColorStyle.soft,
    'tinted' => ui.ColorStyle.tinted,
    'monochrome' => ui.ColorStyle.monochrome,
    _ => ui.ColorStyle.vivid,
  };

  ui.LiquidGlassQuality? get liquidGlassQuality => switch (glassQualityKey) {
    'ultra' => ui.LiquidGlassQuality.ultra,
    'off' => null,
    _ => ui.LiquidGlassQuality.standard,
  };

  Color get seedColor => Color(seedArgb);

  WanItem? get activeWan {
    final s = snapshot;
    if (s == null || s.wans.isEmpty) return null;
    if (selectedWanName != null) {
      for (final w in s.wans) {
        if (w.name == selectedWanName) return w;
      }
    }
    for (final w in s.wans) {
      if (w.name == s.wan.name) return w;
    }
    return s.wans.first;
  }

  double get effectiveCpuPercent {
    final s = snapshot;
    if (s == null) return 0;
    return (s.cpuPercent ?? computedCpuPercent ?? 0).clamp(0.0, 100.0);
  }

  /// Merges the latest `snapshot.radios` live client counts onto UCI wireless
  /// configs so each wireless radio always displays real-time associated clients.
  List<WifiConfigItem> get resolvedWifiConfigs {
    final radios = snapshot?.radios ?? const <RadioSummary>[];
    if (wifiConfigs.isEmpty) return const [];
    if (radios.isEmpty) return wifiConfigs;
    return [
      for (final item in wifiConfigs)
        () {
          if (item.disabled) return item.copyWithLive(liveClients: 0);
          final matched = UbusClient.matchRadioForWifi(item, radios);
          if (matched == null) return item;
          return item.copyWithLive(
            liveIfname: item.liveIfname ?? matched.device,
            liveClients: matched.clients,
            liveChannel: matched.channel ?? item.liveChannel,
            liveHtmode: matched.htmode ?? item.liveHtmode,
            band: matched.band.isNotEmpty ? matched.band : item.band,
          );
        }(),
    ];
  }

  Future<void> init() async {
    await prefs.init();
    final pkgInfo = await prefs.getPackageInfo();
    appVersionName = pkgInfo.versionName;
    appBuildNumber = pkgInfo.versionCode;
    autoCheckAppUpdate = supportsAppUpdates &&
        prefs.getBool('autoCheckAppUpdate', fallback: true);
    await AppLogger.instance.init(prefs, appVersion: appVersionLabel);

    host = prefs.getString('host', fallback: 'http://10.0.0.1');
    username = prefs.getString('username', fallback: 'root');
    rememberPassword = prefs.getBool('remember', fallback: true);
    final secretFallback = prefs.getSecret('fallback_password');
    final legacyPlainPassword = prefs.getString('password');
    savedPassword = rememberPassword
        ? (secretFallback.isNotEmpty ? secretFallback : legacyPlainPassword)
        : '';
    refreshSeconds = prefs.getInt('refreshSeconds', fallback: 3).clamp(2, 15);
    seedArgb = prefs.getInt('seedArgb', fallback: 0xFF2F6BFF).toUnsigned(32);
    languageKey = prefs.getString('language', fallback: 'system');
    themeModeKey = prefs.getString('themeMode', fallback: 'system');
    colorStyleKey = prefs.getString('colorStyle', fallback: 'vivid');
    glassQualityKey = prefs.getString('glassQuality', fallback: 'standard');
    pureBlack = prefs.getBool('pureBlack', fallback: false);

    final needsSecretMigration = _loadSavedProfiles() ||
        legacyPlainPassword.isNotEmpty;
    if (needsSecretMigration) {
      unawaited(_persistProfiles());
    }

    final rawCards = prefs.getString('dashboardCards');
    if (rawCards.isNotEmpty) {
      final parsed = <DashboardCardId>[];
      for (final token in rawCards.split(',')) {
        final id = DashboardCardId.fromKey(token.trim());
        if (id != null && !parsed.contains(id)) parsed.add(id);
      }
      if (parsed.isNotEmpty) {
        dashboardCards = parsed;
      }
    }

    if (autoCheckAppUpdate &&
        !_appAutoUpdateCheckedThisRun &&
        (appReleaseFetcher != null || prefs.isNativeAvailable)) {
      _appAutoUpdateCheckedThisRun = true;
      unawaited(checkAppUpdate(silent: true));
    }

    final initialProfile = activeProfile;
    final isInitialDemo = initialProfile != null && initialProfile.isDemo;
    final hasAutoLogin =
        isInitialDemo ||
        (rememberPassword &&
            ((initialProfile != null && initialProfile.password.isNotEmpty) ||
                savedPassword.isNotEmpty));

    if (hasAutoLogin) {
      // Immediately hydrate remembered Home snapshot + Apps cache so launching
      // the app avoids flashing Login while verification runs on an isolated
      // candidate client. Notice `_client` is NOT given credentials until
      // login succeeds, preventing early unverified RPCs.
      _hydrateProfileCache(activeProfileId);
      loggedIn = true;
      autoConnecting = true;
      initialized = true;
      _bumpApp();
      _bumpSnapshot();
      _bumpApps();

      final targetUrl =
          isInitialDemo || (initialProfile != null && initialProfile.password.isNotEmpty)
          ? initialProfile.normalizedBaseUrl
          : host;
      final targetUser =
          isInitialDemo || (initialProfile != null && initialProfile.password.isNotEmpty)
          ? initialProfile.username
          : username;
      final targetPass = isInitialDemo
          ? 'demo'
          : (initialProfile != null && initialProfile.password.isNotEmpty
                ? initialProfile.password
                : savedPassword);
      final targetProfileId =
          isInitialDemo || (initialProfile != null && initialProfile.password.isNotEmpty)
          ? initialProfile.id
          : null;

      unawaited(
        login(
          baseUrl: targetUrl,
          user: targetUser,
          password: targetPass,
          remember: true,
          silent: true,
          profileId: targetProfileId,
          preserveShellOnTransientError: true,
        ),
      );
      return;
    }

    initialized = true;
    _bumpApp();
  }

  String _snapshotCacheKey(String profileId) =>
      'snapshotCache_${profileId.isEmpty ? 'default' : profileId}';

  String _appsCacheKey(String profileId) =>
      'appsCache_${profileId.isEmpty ? 'default' : profileId}';

  String _profileSecretKey(String profileId) => 'profile_sec_$profileId';

  void _hydrateProfileCache(String profileId) {
    final snapRaw = prefs.getString(_snapshotCacheKey(profileId));
    if (snapRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(snapRaw);
        if (decoded is Map) {
          final cached = SnapshotResponse.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          _ingestSnapshot(cached, fromCache: true);
        }
      } catch (_) {}
    }

    final appsRaw = prefs.getString(_appsCacheKey(profileId));
    if (appsRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(appsRaw);
        if (decoded is Map) {
          final m = Map<String, dynamic>.from(decoded);
          if (m['openClash'] is Map) {
            openClash = OpenClashSummary.fromJson(asMap(m['openClash']));
          }
          if (m['passWall'] is Map) {
            passWall = PassWallSummary.fromJson(asMap(m['passWall']));
          }
          if (m['homeProxy'] is Map) {
            homeProxy = HomeProxySummary.fromJson(asMap(m['homeProxy']));
          }
          if (m['networkShare'] is Map) {
            networkShare = NetworkShareState.fromJson(asMap(m['networkShare']));
          }
          if (m['uuBooster'] is Map) {
            uuBooster = UuBooster.fromJson(asMap(m['uuBooster']));
          }
          if (m['installedApps'] is List) {
            installedApps = [
              for (final raw in asList(m['installedApps']))
                if (raw is Map)
                  InstalledRouterApp.fromJson(asMap(raw)),
            ].where((a) => a.id.isNotEmpty).toList(growable: false);
          }
          if (m['proxyOutboundIp'] is Map) {
            final p = ProxyOutboundIpInfo.fromJson(asMap(m['proxyOutboundIp']));
            if (p.ip.isNotEmpty) proxyOutboundIp = p;
          }
          appsEverLoaded = true;
        }
      } catch (_) {}
    }
  }

  Future<void> _persistSnapshotCache(
    Map<String, dynamic> raw, {
    required String profileId,
    bool force = false,
  }) async {
    if (_disposed) return;
    final now = DateTime.now();
    if (!force &&
        _lastSnapshotCacheSavedAt != null &&
        now.difference(_lastSnapshotCacheSavedAt!) <
            const Duration(seconds: 15)) {
      return;
    }
    _lastSnapshotCacheSavedAt = now;
    try {
      await prefs.setString(
        _snapshotCacheKey(profileId),
        jsonEncode(raw),
      );
    } catch (_) {}
  }

  Future<void> _persistAppsCache({required String profileId}) async {
    if (_disposed) return;
    try {
      await prefs.setString(
        _appsCacheKey(profileId),
        jsonEncode({
          'openClash': openClash.toJson(),
          'passWall': passWall.toJson(),
          'homeProxy': homeProxy.toJson(),
          'networkShare': networkShare.toJson(),
          'uuBooster': uuBooster.toJson(),
          'installedApps': [for (final a in installedApps) a.toJson()],
          if (proxyOutboundIp != null)
            'proxyOutboundIp': proxyOutboundIp!.toJson(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _clearProfileCache(String profileId) async {
    await prefs.remove(_snapshotCacheKey(profileId));
    await prefs.remove(_appsCacheKey(profileId));
  }

  /// Loads saved profiles while isolating any malformed JSON items and merging
  /// secrets stored in platform secure storage. Returns true when legacy plaintext
  /// secrets were detected and need migration.
  bool _loadSavedProfiles() {
    final rawJson = prefs.getString('routerProfilesJson');
    final parsed = <RouterProfile>[];
    var hadPlaintextSecrets = false;
    if (rawJson.isNotEmpty) {
      try {
        final list = jsonDecode(rawJson);
        if (list is List) {
          for (final item in list) {
            if (item is! Map) continue;
            try {
              final map = Map<String, dynamic>.from(item);
              final legacyPwd = asRawStr(map['password']) ?? '';
              final legacyKey = asRawStr(map['sshPrivateKey']) ?? '';
              final legacyPass = asRawStr(map['sshPassphrase']) ?? '';
              if (legacyPwd.isNotEmpty ||
                  legacyKey.isNotEmpty ||
                  legacyPass.isNotEmpty) {
                hadPlaintextSecrets = true;
              }
              var profile = RouterProfile.fromJson(map);
              if (profile.id.isEmpty || profile.cleanHost.isEmpty) continue;
              final secRaw = prefs.getSecret(_profileSecretKey(profile.id));
              if (secRaw.isNotEmpty) {
                try {
                  final secMap = asMap(jsonDecode(secRaw));
                  profile = profile.copyWith(
                    password: secMap.containsKey('password')
                        ? (asRawStr(secMap['password']) ?? '')
                        : profile.password,
                    sshPrivateKey: secMap.containsKey('sshPrivateKey')
                        ? (asRawStr(secMap['sshPrivateKey']) ?? '')
                        : profile.sshPrivateKey,
                    sshPassphrase: secMap.containsKey('sshPassphrase')
                        ? (asRawStr(secMap['sshPassphrase']) ?? '')
                        : profile.sshPassphrase,
                  );
                } catch (_) {}
              }
              parsed.add(profile);
            } catch (_) {
              // Isolate single corrupt profile entry so valid profiles load.
            }
          }
        }
      } catch (_) {}
    }

    activeProfileId = prefs.getString('activeProfileId');
    if (parsed.isEmpty) {
      final parsedAddr = RouterProfile.parseAddressUrl(host);
      final cleanHost = parsedAddr.host.isEmpty ? '10.0.0.1' : parsedAddr.host;
      final defaultProfile = RouterProfile(
        id: 'router_default',
        name: cleanHost,
        host: cleanHost,
        port: parsedAddr.port,
        useHttps: parsedAddr.useHttps,
        username: username,
        password: savedPassword,
        logoKey: 'router',
        colorArgb: seedArgb,
      );
      parsed.add(defaultProfile);
      activeProfileId = defaultProfile.id;
    } else if (!parsed.any((e) => e.id == activeProfileId)) {
      activeProfileId = parsed.first.id;
    }

    routerProfiles = parsed;
    final active = activeProfile;
    if (active != null && active.normalizedBaseUrl.isNotEmpty) {
      host = active.normalizedBaseUrl;
      username = active.username;
      if (rememberPassword && active.password.isNotEmpty) {
        savedPassword = active.password;
      }
    }
    return hadPlaintextSecrets;
  }

  Future<void> _persistProfiles() async {
    await prefs.setString(
      'routerProfilesJson',
      jsonEncode([
        for (final p in routerProfiles) p.toJson(includeSecrets: false),
      ]),
    );
    for (final p in routerProfiles) {
      final hasSecrets =
          p.password.isNotEmpty ||
          p.sshPrivateKey.isNotEmpty ||
          p.sshPassphrase.isNotEmpty;
      if (hasSecrets) {
        await prefs.setSecret(
          _profileSecretKey(p.id),
          jsonEncode({
            'password': p.password,
            'sshPrivateKey': p.sshPrivateKey,
            'sshPassphrase': p.sshPassphrase,
          }),
        );
      } else {
        await prefs.removeSecret(_profileSecretKey(p.id));
      }
    }
    await prefs.setString('activeProfileId', activeProfileId);
    // Scrub legacy plaintext password from preferences and use platform secure storage.
    await prefs.remove('password');
    if (rememberPassword && savedPassword.isNotEmpty) {
      await prefs.setSecret('fallback_password', savedPassword);
    } else {
      await prefs.removeSecret('fallback_password');
    }
  }

  void _cancelAutoReconnect() {
    _autoReconnectTimer?.cancel();
    _autoReconnectTimer = null;
    _autoReconnectAttempts = 0;
  }

  void _scheduleAutoReconnect({
    required String baseUrl,
    required String user,
    required String password,
    String? profileId,
  }) {
    if (_disposed || !loggedIn) return;
    if (_autoReconnectAttempts >= 3) return;
    final delays = [5, 10, 20];
    final delaySec = delays[_autoReconnectAttempts.clamp(0, delays.length - 1)];
    _autoReconnectAttempts++;
    final scheduledGen = _sessionGen;
    _autoReconnectTimer?.cancel();
    _autoReconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (_disposed || _sessionGen != scheduledGen || !loggedIn || loggingIn) {
        return;
      }
      unawaited(
        login(
          baseUrl: baseUrl,
          user: user,
          password: password,
          remember: rememberPassword,
          silent: true,
          profileId: profileId,
          preserveShellOnTransientError: true,
        ),
      );
    });
  }

  Future<ActionResult> login({
    required String baseUrl,
    required String user,
    required String password,
    required bool remember,
    int? sshPort,
    SshAuthMode? sshAuthMode,
    String? sshPrivateKey,
    String? sshPassphrase,
    bool silent = false,
    String? profileId,
    bool preserveShellOnTransientError = false,
  }) async {
    final normalizedHost = FormatUtils.normalizeBaseUrl(baseUrl);
    final cleanUser = user.trim().isEmpty ? 'root' : user.trim();
    loggingIn = true;
    loginError = null;
    if (!preserveShellOnTransientError) {
      _bumpApp();
    }

    final existingProfile = profileId != null && profileId.isNotEmpty
        ? _profileById(profileId)
        : null;
    String capturedTlsPin = existingProfile?.tlsCertSha256 ?? '';
    final candidate = _createClientForProfile(
      profileId: existingProfile?.id,
      profile: existingProfile,
      pinnedTlsSha256: capturedTlsPin,
      onPinTlsFingerprint: (fp) {
        capturedTlsPin = fp;
        if (existingProfile != null) {
          pinProfileTlsFingerprint(existingProfile.id, fp);
        }
      },
    );

    try {
      await candidate.login(
        baseUrl: normalizedHost,
        username: cleanUser,
        password: password,
      );
      final initSnap = await _readSnapshot(candidate, includeHistory: true);
      final detectedMaofanMissing = initSnap.native;

      if (_disposed) {
        candidate.dispose();
        return (ok: false, message: tr("已取消"));
      }

      _cancelAutoReconnect();
      stopPolling();
      _sessionGen++;

      host = normalizedHost;
      username = cleanUser;
      rememberPassword = remember;
      savedPassword = remember ? password : '';
      await prefs.setString('host', host);
      await prefs.setString('username', username);
      await prefs.setBool('remember', remember);

      _upsertProfileFromLogin(
        normalizedHost: normalizedHost,
        cleanUser: cleanUser,
        password: password,
        remember: remember,
        sshPort: sshPort,
        sshAuthMode: sshAuthMode,
        sshPrivateKey: sshPrivateKey,
        sshPassphrase: sshPassphrase,
        preferredId: profileId,
        pinnedTlsSha256: capturedTlsPin,
      );
      candidate.sshProfileProvider = () => _profileById(activeProfileId);

      // Atomically swap active client and dispose the previous one.
      final oldClient = _client;
      _client = candidate;
      if (!identical(oldClient, candidate)) {
        unawaited(Future<void>.microtask(oldClient.dispose));
      }

      await _persistProfiles();

      // Hydrate remembered Apps cache for this profile if not already loaded.
      if (!appsEverLoaded) {
        _hydrateProfileCache(activeProfileId);
      }

      loggedIn = true;
      loggingIn = false;
      autoConnecting = false;
      maofanMissing = detectedMaofanMissing;
      _localTraffic = null;
      _prevCpu = null;
      computedCpuPercent = null;
      _prevCounters = null;
      lastError = null;
      _historyBootstrapped = false;
      rxSeries.clear();
      txSeries.clear();
      historyRevision++;
      _ingestSnapshot(initSnap.snapshot);
      lastUpdated = DateTime.now();
      if (!detectedMaofanMissing) {
        unawaited(
          _persistSnapshotCache(
            initSnap.raw,
            profileId: activeProfileId,
            force: true,
          ),
        );
      }

      _bumpProfiles();
      _bumpApp();
      _bumpSnapshot();
      _bumpApps();

      startPolling();
      // Silently pre-warm Apps status & Proxy Outbound IP in background so
      // Apps tab & Home's OpenClash/PassWall cards are always fresh!
      unawaited(refreshApps());
      AppLogger.instance.info(
        'RouterStore',
        tr("路由器连接成功：{0} (user={1}, maofan={2})", [normalizedHost, cleanUser, !detectedMaofanMissing]),
      );
      return (
        ok: true,
        message: showMaofanNotice ? tr("已连接路由器（未检测到 MaoFan 插件）") : tr("已连接路由器"),
      );
    } on UbusException catch (e) {
      AppLogger.instance.error(
        'RouterStore',
        tr("登录失败 ({0}, code={1})", [normalizedHost, e.code]),
        e,
      );
      candidate.dispose();
      loggingIn = false;
      autoConnecting = false;
      final isHardRejection =
          e.authError ||
          UbusClient.isMissingObjectCode(e.code) ||
          e.message.contains('MaoFan') ||
          e.message.contains('证书指纹');
      if (preserveShellOnTransientError && !isHardRejection) {
        // Keep user inside RouterShell on transient LAN/Wi-Fi hiccup and
        // schedule bounded background reconnect so live polling recovers.
        lastError = e.toString();
        _bumpSnapshot();
        _scheduleAutoReconnect(
          baseUrl: normalizedHost,
          user: cleanUser,
          password: password,
          profileId: profileId,
        );
        return (ok: false, message: e.toString());
      }
      _cancelAutoReconnect();
      if (isHardRejection) {
        unawaited(_clearProfileCache(activeProfileId));
      }
      loggedIn = false;
      loginError = silent && !isHardRejection ? null : e.toString();
      _bumpApp();
      return (ok: false, message: e.toString());
    } catch (e) {
      candidate.dispose();
      loggingIn = false;
      autoConnecting = false;
      if (preserveShellOnTransientError) {
        lastError = e.toString();
        _bumpSnapshot();
        _scheduleAutoReconnect(
          baseUrl: normalizedHost,
          user: cleanUser,
          password: password,
          profileId: profileId,
        );
        return (ok: false, message: e.toString());
      }
      _cancelAutoReconnect();
      loggedIn = false;
      loginError = silent ? null : e.toString();
      _bumpApp();
      return (ok: false, message: e.toString());
    }
  }

  void _upsertProfileFromLogin({
    required String normalizedHost,
    required String cleanUser,
    required String password,
    required bool remember,
    int? sshPort,
    SshAuthMode? sshAuthMode,
    String? sshPrivateKey,
    String? sshPassphrase,
    String? preferredId,
    String pinnedTlsSha256 = '',
  }) {
    final parsed = RouterProfile.parseAddressUrl(normalizedHost);
    final useHttps = parsed.useHttps;
    final cleanHost = parsed.host.isNotEmpty ? parsed.host : normalizedHost;
    final port = parsed.port;

    var index = -1;
    if (preferredId != null && preferredId.isNotEmpty) {
      index = routerProfiles.indexWhere((e) => e.id == preferredId);
    }
    if (index < 0) {
      index = routerProfiles.indexWhere(
        (e) =>
            e.cleanHost == cleanHost &&
            e.effectivePort == port &&
            e.useHttps == useHttps &&
            e.username == cleanUser,
      );
    }
    if (index >= 0) {
      final existing = routerProfiles[index];
      final updated = existing.copyWith(
        host: cleanHost,
        port: port,
        useHttps: useHttps,
        sshPort: sshPort ?? existing.sshPort,
        username: cleanUser,
        password: remember ? password : '',
        sshAuthMode: sshAuthMode ?? existing.sshAuthMode,
        sshPrivateKey: sshPrivateKey ?? existing.sshPrivateKey,
        sshPassphrase: sshPassphrase ?? existing.sshPassphrase,
        tlsCertSha256: pinnedTlsSha256.isNotEmpty
            ? pinnedTlsSha256
            : existing.tlsCertSha256,
      );
      final next = List<RouterProfile>.of(routerProfiles);
      next[index] = updated;
      routerProfiles = next;
      activeProfileId = updated.id;
    } else {
      final id = 'router_${DateTime.now().microsecondsSinceEpoch}';
      final created = RouterProfile(
        id: id,
        name: cleanHost,
        host: cleanHost,
        port: port,
        useHttps: useHttps,
        sshPort: (sshPort ?? 22).clamp(1, 65535),
        username: cleanUser,
        password: remember ? password : '',
        sshAuthMode: sshAuthMode ?? SshAuthMode.password,
        sshPrivateKey: sshPrivateKey ?? '',
        sshPassphrase: sshPassphrase ?? '',
        logoKey: 'router',
        colorArgb: seedArgb,
        tlsCertSha256: pinnedTlsSha256,
      );
      routerProfiles = [...routerProfiles, created];
      activeProfileId = id;
    }
  }

  Future<RouterProfile> saveRouterProfile(RouterProfile profile) async {
    final cleanId = profile.id.isNotEmpty
        ? profile.id
        : 'router_${DateTime.now().microsecondsSinceEpoch}';
    final normalized = profile.copyWith(
      id: cleanId,
      host: profile.cleanHost,
      username: profile.username.trim().isEmpty ? 'root' : profile.username.trim(),
    );
    final next = List<RouterProfile>.of(routerProfiles);
    final idx = next.indexWhere((e) => e.id == cleanId);
    if (idx >= 0) {
      next[idx] = normalized;
    } else {
      next.add(normalized);
    }
    routerProfiles = next;
    if (activeProfileId.isEmpty) {
      activeProfileId = cleanId;
    }
    if (cleanId == activeProfileId) {
      host = normalized.normalizedBaseUrl;
      username = normalized.username;
      if (rememberPassword) {
        savedPassword = normalized.password;
        await prefs.setString('host', host);
        await prefs.setString('username', username);
      }
      _client.updatePinnedTlsSha256(normalized.tlsCertSha256);
      _bumpApp();
    }
    await _persistProfiles();
    _bumpProfiles();
    return normalized;
  }

  Future<RouterProfile> addDemoRouterProfile() async {
    var name = tr("测试路由器");
    var seq = 2;
    while (routerProfiles.any((p) => p.name.trim() == name)) {
      name = tr("测试路由器 {0}", [seq]);
      seq++;
    }
    final demo = RouterProfile.createDemo(name: name);
    routerProfiles = [...routerProfiles, demo];
    await _persistProfiles();
    _bumpProfiles();
    return demo;
  }

  /// Enters Test Mode directly (reusing an existing demo profile if present,
  /// or creating one on demand) and switches straight into it.
  Future<ActionResult> enterDemoMode() async {
    RouterProfile? existing;
    for (final p in routerProfiles) {
      if (p.isDemo) {
        existing = p;
        break;
      }
    }
    final target = existing ?? await addDemoRouterProfile();
    return switchRouterProfile(target);
  }

  /// Resets all in-memory simulated router state for a demo profile back to
  /// factory defaults and refreshes active views if currently selected.
  Future<ActionResult> resetDemoRouterState(String profileId) async {
    final profile = _profileById(profileId);
    if (profile == null || !profile.isDemo) {
      return (ok: false, message: tr("仅测试路由器支持重置模拟数据"));
    }
    demoBackendFor(profile).reset();
    await _clearProfileCache(profileId);
    if (profileId == activeProfileId && loggedIn) {
      _historyBootstrapped = false;
      rxSeries.clear();
      txSeries.clear();
      historyRevision++;
      maofanLatestRelease = null;
      maofanUpdateCheckError = null;
      await refreshSnapshot(includeHistory: true, showIndicator: true);
      unawaited(refreshNetwork());
      unawaited(refreshSystem());
      unawaited(refreshApps());
    }
    return (ok: true, message: tr("已重置测试路由器模拟数据"));
  }

  /// Moves the router profile from [oldIndex] to [newIndex] (already adjusted,
  /// matching [SliverReorderableList.onReorderItem]).
  Future<void> reorderRouterProfiles(int oldIndex, int newIndex) async {
    if (routerProfiles.length <= 1) return;
    if (oldIndex < 0 || oldIndex >= routerProfiles.length) return;
    final targetIndex = newIndex.clamp(0, routerProfiles.length - 1);
    if (oldIndex == targetIndex) return;
    final next = List<RouterProfile>.of(routerProfiles);
    final moved = next.removeAt(oldIndex);
    next.insert(targetIndex, moved);
    routerProfiles = next;
    await _persistProfiles();
    _bumpProfiles();
  }

  Future<ActionResult> deleteRouterProfile(String id) async {
    if (routerProfiles.length <= 1) {
      return (ok: false, message: tr("至少需要保留一个路由器配置"));
    }
    if (id == activeProfileId) {
      return (ok: false, message: tr("请先切换到其他路由器再删除当前项"));
    }
    routerProfiles = [
      for (final p in routerProfiles)
        if (p.id != id) p,
    ];
    _demoBackends.remove(id);
    await prefs.removeSecret(_profileSecretKey(id));
    await prefs.removeSecret(_terminalKey(id));
    await prefs.remove('maofanNoticeDismissed_$id');
    await prefs.remove(LocalTraffic.key(id));
    await _clearProfileCache(id);
    await _persistProfiles();
    _bumpProfiles();
    return (ok: true, message: tr("已删除路由器配置"));
  }

  Future<RouterConnectionTestResult> testRouterProfile(
    RouterProfile profile,
  ) async {
    if (profile.isDemo) {
      return RouterConnectionTestResult(
        ubusOk: true,
        ubusMessage: tr("测试路由器本地模拟 · uBus + MaoFan 正常 (3ms)"),
        ubusLatencyMs: 3,
        sshOk: true,
        sshMessage: tr("模拟 SSH 终端就绪 (2ms)"),
        sshLatencyMs: 2,
      );
    }
    final baseUrl = profile.normalizedBaseUrl;
    if (baseUrl.isEmpty) {
      return RouterConnectionTestResult(
        ubusOk: false,
        ubusMessage: tr("请输入有效的路由器 IP 或域名"),
      );
    }
    final ubusRes = await _client.probeLogin(
      baseUrl: baseUrl,
      username: profile.username,
      password: profile.password,
      pinnedTlsSha256: profile.tlsCertSha256,
      onPinTlsFingerprint: profile.id.isNotEmpty
          ? (fp) => pinProfileTlsFingerprint(profile.id, fp)
          : null,
    );
    ubusRes.client?.dispose();

    String sshMsg = '';
    bool sshOk = false;
    int? sshLatency;
    if (profile.sshAuthMode == SshAuthMode.privateKey ||
        profile.password.isNotEmpty ||
        profile.hasPrivateKey) {
      final sshRes = await sshService.testConnection(profile);
      sshOk = sshRes.ok;
      sshMsg = sshRes.message;
      sshLatency = sshRes.latencyMs;
    }

    return RouterConnectionTestResult(
      ubusOk: ubusRes.ok,
      ubusMessage: ubusRes.message,
      ubusLatencyMs: ubusRes.latencyMs,
      sshOk: sshOk,
      sshMessage: sshMsg,
      sshLatencyMs: sshLatency,
    );
  }

  /// Seamlessly switches to [profile] without mutating the current active
  /// client until the target router passes login.
  Future<ActionResult> switchRouterProfile(RouterProfile profile) async {
    final saved = await saveRouterProfile(profile);
    if (loggedIn && !autoConnecting && saved.id == activeProfileId) {
      final sameTarget = _client.baseUrl == saved.normalizedBaseUrl &&
          _client.username == saved.username &&
          _client.hasSession;
      if (sameTarget) {
        unawaited(refreshSnapshot(includeHistory: true, showIndicator: true));
        return (
          ok: true,
          message:
              tr("已更新并刷新 {0}", [saved.name.isNotEmpty ? saved.name : saved.displayAddress]),
        );
      }
    }

    _pushBusy(true);
    try {
      final probe = await _client.probeLogin(
        baseUrl: saved.normalizedBaseUrl,
        username: saved.username,
        password: saved.password,
        requireMaoFan: false,
        demoBackend: saved.isDemo ? demoBackendFor(saved) : null,
        pinnedTlsSha256: saved.tlsCertSha256,
        onPinTlsFingerprint: (fp) => pinProfileTlsFingerprint(saved.id, fp),
      );
      if (!probe.ok || probe.client == null) {
        return (
          ok: false,
          message: tr("切换失败，保留当前会话：{0}", [probe.message]),
        );
      }

      if (_disposed) {
        probe.client!.dispose();
        return (ok: false, message: tr("已取消"));
      }

      _cancelAutoReconnect();
      stopPolling();
      _sessionGen++;

      final nextClient = probe.client!;
      nextClient.sshService = sshService;
      nextClient.sshProfileProvider = () => _profileById(saved.id);
      final oldClient = _client;
      _client = nextClient;
      unawaited(Future<void>.microtask(oldClient.dispose));

      activeProfileId = saved.id;
      host = saved.normalizedBaseUrl;
      username = saved.username;
      savedPassword = rememberPassword ? saved.password : '';
      await prefs.setString('host', host);
      await prefs.setString('username', username);
      await _persistProfiles();

      // Clear stale runtime state from the previous router cleanly.
      _resetRuntimeSessionState(clearSelectedWan: true);

      // Immediately restore cached Home/Apps memory for the target router!
      _hydrateProfileCache(activeProfileId);

      loggedIn = true;
      autoConnecting = false;
      _bumpProfiles();
      _bumpApp();
      _bumpSnapshot();
      _bumpNetwork();
      _bumpSystem();
      _bumpApps();

      await refreshSnapshot(includeHistory: true);
      startPolling();
      unawaited(refreshApps());

      final label = saved.name.trim().isNotEmpty
          ? saved.name.trim()
          : saved.displayAddress;
      return (ok: true, message: tr("已切换到 {0}", [label]));
    } finally {
      _pushBusy(false);
    }
  }

  Future<void> logout({bool forgetPassword = false}) async {
    _cancelAutoReconnect();
    stopPolling();
    _sessionGen++;
    final oldClient = _client;
    _client = _createClientForProfile(profileId: activeProfileId);
    try {
      await oldClient.logout();
    } catch (_) {}
    oldClient.dispose();

    if (forgetPassword) {
      savedPassword = '';
      rememberPassword = false;
      await prefs.setBool('remember', false);
      await prefs.remove('password');
      await prefs.removeSecret('fallback_password');
      final idx = routerProfiles.indexWhere((p) => p.id == activeProfileId);
      if (idx >= 0) {
        final next = List<RouterProfile>.of(routerProfiles);
        next[idx] = next[idx].copyWith(password: '');
        routerProfiles = next;
      }
      await _persistProfiles();
      _bumpProfiles();
    }
    loggedIn = false;
    autoConnecting = false;
    _resetRuntimeSessionState();
    _bumpApp();
  }

  void _resetRuntimeSessionState({bool clearSelectedWan = false}) {
    snapshot = null;
    _clearClientItemsCache();
    connections = null;
    wifiConfigs = const [];
    interfaces = const [];
    deviceStatuses = const {};
    upnpRules = const [];
    upnpConfig = null;
    services = const [];
    syslog = const [];
    openClash = const OpenClashSummary();
    passWall = const PassWallSummary();
    homeProxy = const HomeProxySummary();
    uuBooster = const UuBooster();
    networkShare = const NetworkShareState();
    installedApps = const [];
    loadingApps = false;
    proxyOutboundIp = null;
    appsEverLoaded = false;
    _lastProxyIpFetchAt = null;
    routerPackages = const [];
    packageMounts = const [];
    realtimeStats = const RealtimeStatsSnapshot();
    maofanInstalledVersion = '';
    maofanMissing = false;
    computedCpuPercent = null;
    _localTraffic = null;
    _nextMaofanProbe = null;
    maofanLatestRelease = null;
    maofanUpdateCheckError = null;
    offloadNoticeDismissed = false;
    if (clearSelectedWan) selectedWanName = null;
    lastError = null;
    _prevCpu = null;
    _prevCounters = null;
    _prevSnapshotTime = null;
    _historyBootstrapped = false;
    rxSeries.clear();
    txSeries.clear();
    historyRevision++;
  }

  void startPolling() {
    _pollTimer?.cancel();
    if (!loggedIn) return;
    _pollTimer = Timer.periodic(Duration(seconds: refreshSeconds), (_) {
      unawaited(refreshSnapshot(includeHistory: !_historyBootstrapped));
    });
    _syncConnectionsTimer();
  }

  void stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _connTimer?.cancel();
    _connTimer = null;
  }

  void setConnectionsTabActive(bool active) {
    if (_connectionsActive == active) return;
    _connectionsActive = active;
    if (active && loggedIn) {
      unawaited(refreshConnections());
    } else if (!active) {
      // Drop cached connection table when closed to keep heap lean.
      connections = null;
    }
    _syncConnectionsTimer();
  }

  void _syncConnectionsTimer() {
    _connTimer?.cancel();
    _connTimer = null;
    if (loggedIn &&
        !maofanMissing &&
        _connectionsActive &&
        !connectionsPaused) {
      _connTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        unawaited(refreshConnections());
      });
    }
  }

  void setConnectionsPaused(bool paused) {
    connectionsPaused = paused;
    _syncConnectionsTimer();
    _bumpConnections();
  }

  void setSelectedWan(String wanName) {
    if (selectedWanName == wanName) return;
    selectedWanName = wanName;
    _bumpSnapshot();
  }

  Future<({SnapshotResponse snapshot, Map<String, dynamic> raw, bool native})>
  _readSnapshot(
    UbusClient client, {
    required bool includeHistory,
    bool nativeOnly = false,
  }) async {
    if (!nativeOnly) {
      try {
        final result = await client.fetchSnapshotWithRaw(
          includeHistory: includeHistory,
        );
        return (snapshot: result.snapshot, raw: result.raw, native: false);
      } on UbusException catch (e) {
        if (!UbusClient.isMissingObjectCode(e.code) && !e.accessDenied) {
          rethrow;
        }
      }
    }
    final result = await client.fetchOpenWrtFallbackSnapshot();
    return (snapshot: result.snapshot, raw: result.raw, native: true);
  }

  Future<void> refreshSnapshot({
    bool includeHistory = false,
    bool showIndicator = false,
  }) async {
    if (!loggedIn || autoConnecting || _pollingNow || _disposed) return;
    final gen = _sessionGen;
    final profId = activeProfileId;
    final activeClient = _client;
    _pollingNow = true;
    if (showIndicator) _pushBusy(true);
    if (snapshot == null) {
      loadingSnapshot = true;
      _bumpSnapshot();
    }
    try {
      final res = await _readSnapshot(
        activeClient,
        includeHistory: includeHistory || maofanMissing,
        nativeOnly:
            maofanMissing &&
            !showIndicator &&
            (_nextMaofanProbe?.isAfter(DateTime.now()) ?? false),
      );
      if (_disposed || gen != _sessionGen) return;
      final changed = maofanMissing != res.native;
      maofanMissing = res.native;
      _ingestSnapshot(res.snapshot);
      if (changed) {
        connections = null;
        _syncConnectionsTimer();
        _bumpConnections();
        _bumpApp();
      }
      if (res.snapshot.update.version.isNotEmpty) {
        maofanInstalledVersion = res.snapshot.update.version;
      }
      lastError = null;
      lastUpdated = DateTime.now();
      if (!res.native) {
        unawaited(_persistSnapshotCache(res.raw, profileId: profId));
      }
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      lastError = e.toString();
    } finally {
      _pollingNow = false;
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingSnapshot = false;
        _bumpSnapshot();
        if (wifiConfigs.isNotEmpty) {
          _bumpNetwork();
        }
      }
    }
  }

  void _ingestSnapshot(SnapshotResponse next, {bool fromCache = false}) {
    final native = maofanMissing && !fromCache;
    if (native != (_localTraffic != null)) {
      _prevCpu = null;
      computedCpuPercent = null;
      _prevCounters = null;
      _historyBootstrapped = false;
      rxSeries.clear();
      txSeries.clear();
      historyRevision++;
      _localTraffic = native ? LocalTraffic(prefs, activeProfileId) : null;
      _nextMaofanProbe = null;
      if (native) unawaited(prefs.remove(_snapshotCacheKey(activeProfileId)));
    }
    if (native) {
      if (!(_nextMaofanProbe?.isAfter(DateTime.now()) ?? false)) {
        _nextMaofanProbe = DateTime.now().add(const Duration(seconds: 60));
      }
      _localTraffic!.sample(next, refreshSeconds);
      if (next.cpu == null) computedCpuPercent = null;
    }
    final deltaCpu = FormatUtils.computeCpuPercent(_prevCpu, next.cpu);
    if (deltaCpu != null) {
      computedCpuPercent = deltaCpu;
    }
    _prevCpu = next.cpu;

    RatePair rate = _localTraffic?.rate ?? next.latestRate ?? RatePair.zero;
    if (!native &&
        !fromCache &&
        next.latestRate == null &&
        _prevCounters != null &&
        _prevSnapshotTime != null) {
      final dt = next.time - _prevSnapshotTime!;
      if (dt > 0) {
        final dRx = math.max(0, next.counters.rx - _prevCounters!.rx);
        final dTx = math.max(0, next.counters.tx - _prevCounters!.tx);
        rate = RatePair(rx: dRx / dt, tx: dTx / dt);
      }
    }
    _prevCounters = next.counters;
    _prevSnapshotTime = next.time;
    currentRate = rate;

    if (!_historyBootstrapped && next.wanHistory.isNotEmpty) {
      rxSeries.clear();
      txSeries.clear();
      final tail = next.wanHistory.length > _historyCap
          ? next.wanHistory.sublist(next.wanHistory.length - _historyCap)
          : next.wanHistory;
      for (final pt in tail) {
        rxSeries.add(pt.rx);
        txSeries.add(pt.tx);
      }
      _historyBootstrapped = !fromCache;
      historyRevision += tail.length + 1;
    } else if (!fromCache && hasLiveRate) {
      rxSeries.add(rate.rx);
      txSeries.add(rate.tx);
      if (rxSeries.length > _historyCap) {
        rxSeries.removeAt(0);
        txSeries.removeAt(0);
      }
      historyRevision++;
    }

    snapshot = next;
    _clearClientItemsCache();
    // Sync router board model/hostname back onto the active profile so Router
    // List always displays the real device name.
    final detectedModel = next.board.model.trim().isNotEmpty
        ? next.board.model.trim()
        : next.board.hostname.trim();
    if (!fromCache && detectedModel.isNotEmpty) {
      final idx = routerProfiles.indexWhere((p) => p.id == activeProfileId);
      if (idx >= 0 && routerProfiles[idx].routerModel != detectedModel) {
        final updated = List<RouterProfile>.of(routerProfiles);
        updated[idx] = updated[idx].copyWith(routerModel: detectedModel);
        routerProfiles = updated;
        unawaited(_persistProfiles());
        _bumpProfiles();
      }
    }
  }

  void _clearClientItemsCache() {
    _clientItemsCacheSnapshot = null;
    _clientItemsCache.clear();
  }

  List<ClientDisplayItem> buildClientItems({
    required bool online,
    ClientSortMode sortBy = ClientSortMode.rate,
    bool descending = true,
    bool todayPeriod = false,
  }) {
    final s = snapshot;
    if (s == null) return const [];
    if (!identical(_clientItemsCacheSnapshot, s)) {
      _clientItemsCache.clear();
      _clientItemsCacheSnapshot = s;
    }
    final cacheKey = (online, sortBy, descending, todayPeriod);
    final cached = _clientItemsCache[cacheKey];
    if (cached != null) return cached;

    final raw = online ? s.clients : s.offlineClients;
    final items = raw.map((c) {
      final key = c.mac.toLowerCase();
      final rateEntry = s.accounting.rates[key];
      final periodTot = s.accounting.totals[key] ?? ByteTotals.zero;
      final todayTot = s.accounting.today[key] ?? ByteTotals.zero;
      final daily7 = s.accounting.dailyByMac[key] ?? const <ByteTotals>[];
      return ClientDisplayItem(
        client: c,
        rxRate: online ? (rateEntry?.rx ?? 0) : 0,
        txRate: online ? (rateEntry?.tx ?? 0) : 0,
        periodTotals: periodTot,
        todayTotals: todayTot,
        liveHistory: rateEntry?.history ?? const [],
        daily7: daily7,
      );
    }).toList(growable: false);

    int cmpDir(int v) => descending ? -v : v;

    items.sort((a, b) {
      int primary;
      switch (sortBy) {
        case ClientSortMode.rate:
          primary = a.totalRate.compareTo(b.totalRate);
          if (primary == 0) {
            primary = (todayPeriod ? a.todayTotals.total : a.periodTotals.total)
                .compareTo(
                  todayPeriod ? b.todayTotals.total : b.periodTotals.total,
                );
          }
          return cmpDir(primary);
        case ClientSortMode.traffic:
          final at = todayPeriod ? a.todayTotals.total : a.periodTotals.total;
          final bt = todayPeriod ? b.todayTotals.total : b.periodTotals.total;
          primary = at.compareTo(bt);
          if (primary == 0) primary = a.totalRate.compareTo(b.totalRate);
          return cmpDir(primary);
        case ClientSortMode.active:
          if (online) {
            primary = a.client.conns.compareTo(b.client.conns);
            if (primary == 0) primary = a.totalRate.compareTo(b.totalRate);
          } else {
            primary = (a.client.lastSeen ?? 0).compareTo(
              b.client.lastSeen ?? 0,
            );
          }
          return cmpDir(primary);
        case ClientSortMode.name:
          final nameCmp = a.client.name.toLowerCase().compareTo(
            b.client.name.toLowerCase(),
          );
          return descending ? nameCmp : -nameCmp;
        case ClientSortMode.signal:
          final sa = a.client.signal ?? (a.client.isWifi ? -120 : 10);
          final sb = b.client.signal ?? (b.client.isWifi ? -120 : 10);
          primary = sa.compareTo(sb);
          return cmpDir(primary);
        case ClientSortMode.ip:
          final ipCmp = FormatUtils.compareIp(a.client.ip, b.client.ip);
          return descending ? ipCmp : -ipCmp;
      }
    });
    final frozen = List<ClientDisplayItem>.unmodifiable(items);
    if (_clientItemsCache.length >= 6) {
      _clientItemsCache.clear();
    }
    _clientItemsCache[cacheKey] = frozen;
    return frozen;
  }

  // ==================== Connections ====================

  void updateConnectionFilters({
    String? ip,
    String? proto,
    String? state,
    String? q,
    String? viewMode,
    String? groupBy,
    String? scope,
    String? weight,
  }) {
    if (ip != null) connFilterIp = ip;
    if (proto != null) connFilterProto = proto;
    if (state != null) connFilterState = state;
    if (q != null) connFilterQuery = q;
    if (viewMode != null) connViewMode = viewMode;
    if (groupBy != null) connGraphGroupBy = groupBy;
    if (scope != null) connGraphScope = scope;
    if (weight != null) connGraphWeight = weight;
    _bumpConnections();
    unawaited(refreshConnections());
  }

  Future<void> refreshConnections({bool showIndicator = false}) async {
    if (!loggedIn ||
        autoConnecting ||
        maofanMissing ||
        _pollingConnNow ||
        _disposed) {
      return;
    }
    final gen = _sessionGen;
    final activeClient = _client;
    _pollingConnNow = true;
    if (showIndicator) _pushBusy(true);
    if (connections == null) {
      loadingConnections = true;
      _bumpConnections();
    }
    try {
      final wantGraph = connViewMode == 'graph';
      final res = await activeClient.fetchConnections(
        ip: connFilterIp,
        proto: connFilterProto == 'all' ? '' : connFilterProto,
        state: connFilterState == 'all' ? '' : connFilterState,
        q: connFilterQuery,
        limit: 120,
        view: wantGraph ? 'both' : 'list',
        groupBy: wantGraph ? connGraphGroupBy : null,
        scope: wantGraph ? connGraphScope : null,
        weight: wantGraph ? connGraphWeight : null,
      );
      if (_disposed || gen != _sessionGen) return;
      connections = res;
    } on UbusException catch (e) {
      if (_disposed || gen != _sessionGen) return;
      if (UbusClient.isMissingObjectCode(e.code) &&
          (e.message.contains('maofan') || e.message.contains('MaoFan'))) {
        final wasMissing = maofanMissing;
        maofanMissing = true;
        connections = const ConnectionsResponse(
          time: 0,
          summary: ConnectionsSummary(),
        );
        if (!wasMissing) _bumpApp();
      } else {
        lastError = e.toString();
      }
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      lastError = e.toString();
    } finally {
      _pollingConnNow = false;
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingConnections = false;
        _bumpConnections();
      }
    }
  }

  // ==================== Network (Wireless / Interfaces / UPnP) ====================

  Future<void> refreshNetwork({bool showIndicator = false}) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final activeClient = _client;
    final prevWifi = wifiConfigs;
    final prevIfaces = interfaces;
    final prevDevs = deviceStatuses;
    final prevUpnp = upnpConfig;
    String? wifiError;
    loadingNetwork = true;
    networkError = null;
    if (showIndicator) _pushBusy(true);
    _bumpNetwork();
    try {
      final devs = await activeClient
          .fetchDeviceStatuses()
          .catchError((_) => prevDevs);
      if (_disposed || gen != _sessionGen) return;
      final results = await Future.wait<Object?>([
        activeClient
            .fetchWifiConfigs(snapshot?.radios ?? const [])
            .catchError((Object error) {
              wifiError = error.toString();
              return prevWifi;
            }),
        activeClient
          .fetchNetworkInterfaces(deviceStatuses: devs)
          .catchError((_) => prevIfaces),
        activeClient.fetchUpnpRules().catchError((_) => const <UpnpRule>[]),
        activeClient
            .fetchUpnpConfig()
            .catchError((_) => prevUpnp ?? const UpnpConfig()),
      ]);
      if (_disposed || gen != _sessionGen) return;
      networkError = wifiError;
      deviceStatuses = devs;
      wifiConfigs = results[0]! as List<WifiConfigItem>;
      interfaces = results[1]! as List<NetworkInterfaceDetail>;
      upnpRules = results[2]! as List<UpnpRule>;
      upnpConfig = results[3] as UpnpConfig?;
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      networkError = e.toString();
    } finally {
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingNetwork = false;
        _bumpNetwork();
      }
    }
  }

  /// Lightweight refresh of only kernel device counters (`network.device status`)
  /// and network interfaces (avoids polling Wi-Fi & UPnP on every tick).
  Future<void> refreshInterfacesAndDevices({bool showIndicator = false}) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final activeClient = _client;
    final prevDevs = deviceStatuses;
    final prevIfaces = interfaces;
    if (interfaces.isEmpty) {
      loadingNetwork = true;
      _bumpNetwork();
    }
    if (showIndicator) _pushBusy(true);
    try {
      final devs = await activeClient
          .fetchDeviceStatuses()
          .catchError((_) => prevDevs);
      if (_disposed || gen != _sessionGen) return;
      final ifaces = await activeClient
          .fetchNetworkInterfaces(deviceStatuses: devs)
          .catchError((_) => prevIfaces);
      if (_disposed || gen != _sessionGen) return;
      deviceStatuses = devs;
      interfaces = ifaces;
      networkError = null;
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      networkError = e.toString();
    } finally {
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingNetwork = false;
        _bumpNetwork();
      }
    }
  }

  Future<void> refreshUpnpOnly({bool showIndicator = false}) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final activeClient = _client;
    final prevUpnp = upnpConfig;
    if (showIndicator) _pushBusy(true);
    try {
      final results = await Future.wait<Object?>([
        activeClient.fetchUpnpRules().catchError((_) => const <UpnpRule>[]),
        activeClient
            .fetchUpnpConfig()
            .catchError((_) => prevUpnp ?? const UpnpConfig()),
      ]);
      if (_disposed || gen != _sessionGen) return;
      upnpRules = results[0]! as List<UpnpRule>;
      upnpConfig = results[1] as UpnpConfig?;
    } finally {
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        _bumpNetwork();
      }
    }
  }

  // ==================== System (Services & Logs) ====================

  Future<void> refreshSystem({bool showIndicator = false}) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final activeClient = _client;
    loadingSystem = true;
    systemError = null;
    if (showIndicator) _pushBusy(true);
    _bumpSystem();
    try {
      final results = await Future.wait<Object?>([
        activeClient.fetchServices(),
        activeClient
            .fetchSystemLog(lines: 100)
            .catchError((_) => const <SyslogEntry>[]),
      ]);
      if (_disposed || gen != _sessionGen) return;
      services = results[0]! as List<RouterService>;
      final rawLog = results[1]! as List<SyslogEntry>;
      syslog = rawLog.length > _maxSyslogEntries
          ? rawLog.sublist(rawLog.length - _maxSyslogEntries)
          : rawLog;
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      systemError = e.toString();
    } finally {
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingSystem = false;
        _bumpSystem();
      }
    }
  }

  // ==================== Apps (OpenClash & Network Share) ====================

  Future<void> refreshApps({
    bool showIndicator = false,
    bool forceVersionProbe = false,
  }) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final request = ++_appsRequest;
    bool isCurrent() => !_disposed && gen == _sessionGen && request == _appsRequest;
    final profId = activeProfileId;
    final activeClient = _client;
    loadingApps = true;
    appsError = null;
    if (showIndicator) _pushBusy(true);
    _bumpApps();
    try {
      final svcs = await activeClient
          .fetchServices()
          .catchError((_) => const <RouterService>[]);
      if (!isCurrent()) return;
      if (svcs.isNotEmpty) {
        services = svcs;
      }
      final res = await Future.wait<Object>([
        activeClient
            .fetchOpenClashSummary(
              svcs,
              previous: openClash,
              forceVersionProbe: forceVersionProbe,
            )
            .catchError((_) => openClash),
        activeClient
            .fetchPassWallSummary(svcs, previous: passWall)
            .catchError((_) => passWall),
        activeClient
            .fetchHomeProxySummary(svcs, previous: homeProxy)
            .catchError((_) => homeProxy),
        activeClient
            .fetchNetworkShareState(svcs)
            .catchError((_) => networkShare),
        activeClient
            .fetchUuBooster(
              svcs,
              preferred: uuBooster.installed ? uuBooster.configName : null,
            )
            .catchError((_) => uuBooster),
        activeClient
            .fetchInstalledRouterApps(svcs)
            .catchError((_) => installedApps),
      ]);
      if (!isCurrent()) return;
      openClash = res[0] as OpenClashSummary;
      passWall = res[1] as PassWallSummary;
      homeProxy = res[2] as HomeProxySummary;
      networkShare = res[3] as NetworkShareState;
      uuBooster = res[4] as UuBooster;
      installedApps = res[5] as List<InstalledRouterApp>;
      appsEverLoaded = true;
      unawaited(_persistAppsCache(profileId: profId));
      if (openClash.running &&
          (dashboardCards.contains(DashboardCardId.openclash) ||
              proxyOutboundIp == null)) {
        unawaited(refreshProxyOutboundIp());
      }
    } catch (e) {
      if (!isCurrent()) return;
      appsError = e.toString();
    } finally {
      if (showIndicator) _pushBusy(false);
      if (isCurrent()) {
        loadingApps = false;
        _bumpApps();
      }
    }
  }

  /// Probes the active outbound proxy IP & GeoIP metadata (non-blocking,
  /// cached for 45s) for Home's OpenClash card.
  Future<void> refreshProxyOutboundIp({bool force = false}) async {
    if (loadingProxyIp || _disposed) return;
    final now = DateTime.now();
    if (!force &&
        _lastProxyIpFetchAt != null &&
        now.difference(_lastProxyIpFetchAt!) < const Duration(seconds: 45)) {
      return;
    }
    if (activeDemoBackend != null) {
      proxyOutboundIp = activeDemoBackend!.getDemoProxyOutboundIp();
      _lastProxyIpFetchAt = DateTime.now();
      _bumpApps();
      return;
    }
    if (proxyIpFetcher == null && _client.isMocked) return;
    final gen = _sessionGen;
    final profId = activeProfileId;
    loadingProxyIp = true;
    _bumpApps();
    try {
      final info = proxyIpFetcher != null
          ? await proxyIpFetcher!()
          : await _fetchGeoIpDirect();
      if (_disposed || gen != _sessionGen) return;
      if (info != null && info.ip.isNotEmpty) {
        proxyOutboundIp = info;
        _lastProxyIpFetchAt = DateTime.now();
        unawaited(_persistAppsCache(profileId: profId));
      }
    } catch (_) {
    } finally {
      loadingProxyIp = false;
      if (!_disposed && gen == _sessionGen) {
        _bumpApps();
      }
    }
  }

  Future<ProxyOutboundIpInfo?> _fetchGeoIpDirect() async {
    const endpoints = [
      'https://api.ip.sb/geoip',
      'https://ipwho.is/',
      'https://ipinfo.io/json',
    ];
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3)
      ..idleTimeout = const Duration(seconds: 4);
    try {
      for (final url in endpoints) {
        HttpClientRequest? req;
        try {
          req = await http
              .getUrl(Uri.parse(url))
              .timeout(const Duration(seconds: 3));
          req.headers.set(
            HttpHeaders.userAgentHeader,
            'MyWRT/${PrefsStore.fallbackVersionName}',
          );
          req.headers.set(HttpHeaders.acceptHeader, 'application/json');
          final resp = await req.close().timeout(const Duration(seconds: 4));
          if (resp.statusCode != 200) {
            await resp.drain<void>();
            continue;
          }
          final body = await resp
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 4));
          final m = asMap(jsonDecode(body));
          final ip = asStr(m['ip']) ?? '';
          if (ip.isEmpty) continue;
          final cc =
              asStr(m['country_code']) ??
              asStr(m['countryCode']) ??
              asStr(m['country']) ??
              '';
          final country =
              asStr(m['country']) ?? asStr(m['country_name']) ?? cc;
          final city = asStr(m['city']) ?? asStr(m['region']) ?? '';
          final connMap = asMap(m['connection']);
          final org =
              asStr(m['organization']) ??
              asStr(m['org']) ??
              asStr(m['isp']) ??
              asStr(connMap['org']) ??
              asStr(connMap['isp']) ??
              '';
          return ProxyOutboundIpInfo(
            ip: ip,
            countryCode: cc.length <= 3 ? cc.toUpperCase() : '',
            country: country,
            city: city,
            org: org,
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
        } on TimeoutException {
          try {
            req?.abort();
          } catch (_) {}
          continue;
        } catch (_) {
          continue;
        }
      }
    } finally {
      http.close(force: true);
    }
    return null;
  }

  static String _serviceActionLabel(String action) => switch (action) {
    'start' => tr("启动"),
    'stop' => tr("停止"),
    'restart' => tr("重启"),
    'reload' => tr("重载"),
    _ => action,
  };

  Future<ActionResult> saveUuBooster(Map<String, dynamic> changes) async {
    final active = client;
    try {
      await active.applyUuBooster(uuBooster, changes);
      return (ok: true, message: tr("已应用 UU 加速器设置"));
    } catch (e) {
      return (ok: false, message: tr("UU 加速器操作失败：{0}", [e]));
    } finally {
      if (!_disposed && active == client) await refreshApps();
    }
  }

  Future<ActionResult> controlInstalledApp(
    String serviceName,
    String action,
  ) async {
    final active = client;
    try {
      await active.controlService(serviceName, action);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      return (
        ok: true,
        message: tr("{0} 已{1}", [serviceName, _serviceActionLabel(action)]),
      );
    } catch (e) {
      return (ok: false, message: tr("{0} 操作失败：{1}", [serviceName, e]));
    } finally {
      if (!_disposed && active == client) await refreshApps();
    }
  }

  Future<ActionResult> controlNetworkShare(String action) async {
    final backend = networkShare.backend;
    if (backend == NetworkShareBackend.none) {
      return (ok: false, message: tr("未检测到网络共享服务"));
    }
    try {
      await client.controlService(backend.uciConfig, action);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await refreshApps();
      return (
        ok: true,
        message: tr("{0} 网络共享已{1}", [backend.label, _serviceActionLabel(action)]),
      );
    } catch (e) {
      return (ok: false, message: tr("网络共享操作失败：{0}", [e]));
    }
  }

  Future<ActionResult> saveNetworkShareGlobals({
    required String workgroup,
    required String description,
    required String interfaceName,
    required bool allowLegacyProtocols,
  }) async {
    final backend = networkShare.backend;
    if (backend == NetworkShareBackend.none) {
      return (ok: false, message: tr("未检测到网络共享服务"));
    }
    try {
      await client.saveNetworkShareGlobals(
        backend: backend,
        section: networkShare.globalSection,
        workgroup: workgroup,
        description: description,
        interfaceName: interfaceName,
        allowLegacyProtocols: allowLegacyProtocols,
      );
      await refreshApps();
      return (ok: true, message: tr("网络共享全局设置已保存"));
    } catch (e) {
      return (ok: false, message: tr("保存失败：{0}", [e]));
    }
  }

  Future<ActionResult> saveNetworkShareItem(NetworkShareItem item) async {
    final backend = networkShare.backend;
    if (backend == NetworkShareBackend.none) {
      return (ok: false, message: tr("未检测到网络共享服务"));
    }
    try {
      await client.saveNetworkShareItem(backend: backend, item: item);
      await refreshApps();
      return (ok: true, message: tr("共享目录 {0} 已保存", [item.name]));
    } catch (e) {
      return (ok: false, message: tr("保存共享目录失败：{0}", [e]));
    }
  }

  Future<ActionResult> deleteNetworkShareItem(
    String section,
    String name,
  ) async {
    final backend = networkShare.backend;
    if (backend == NetworkShareBackend.none) {
      return (ok: false, message: tr("未检测到网络共享服务"));
    }
    try {
      await client.deleteNetworkShareItem(backend: backend, section: section);
      await refreshApps();
      return (ok: true, message: tr("已删除共享目录 {0}", [name]));
    } catch (e) {
      return (ok: false, message: tr("删除共享目录失败：{0}", [e]));
    }
  }

  Future<ActionResult> controlOpenClash(String action) async {
    final gen = _sessionGen;
    try {
      await _client.controlService('openclash', action);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!_disposed && gen == _sessionGen) {
        await refreshApps(forceVersionProbe: action != 'stop');
      }
      if (action == 'start' || action == 'restart') {
        Future<void>.delayed(const Duration(seconds: 2), () {
          if (!_disposed && gen == _sessionGen) {
            unawaited(refreshProxyOutboundIp(force: true));
          }
        });
      }
      final label = _serviceActionLabel(action);
      AppLogger.instance.info('OpenClash', tr("服务操作成功：{0}", [action]));
      return (ok: true, message: tr("OpenClash 已{0}", [label]));
    } catch (e) {
      AppLogger.instance.error('OpenClash', tr("服务操作失败：{0}", [action]), e);
      return (ok: false, message: tr("OpenClash 操作失败：{0}", [e]));
    }
  }

  Future<ActionResult> controlPassWall(String action) async {
    final gen = _sessionGen;
    final backend = passWall.backend.isEmpty ? 'passwall' : passWall.backend;
    final labelName = passWall.displayName;
    try {
      await _client.controlPassWallService(backend: backend, action: action);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!_disposed && gen == _sessionGen) {
        await refreshApps();
      }
      final label = _serviceActionLabel(action);
      AppLogger.instance.info('PassWall', tr("{0} 服务操作成功：{1}", [labelName, action]));
      return (ok: true, message: tr("{0} 已{1}", [labelName, label]));
    } catch (e) {
      AppLogger.instance.error('PassWall', tr("{0} 服务操作失败：{1}", [labelName, action]), e);
      return (ok: false, message: tr("{0} 操作失败：{1}", [labelName, e]));
    }
  }

  Future<ActionResult> controlHomeProxy(String action) async {
    final gen = _sessionGen;
    try {
      if (action == 'start' &&
          homeProxy.routingMode != 'custom' &&
          (homeProxy.mainNodeId.isEmpty || homeProxy.mainNodeId == 'nil')) {
        return (ok: false, message: tr("请先进入 HomeProxy 选择一个主节点后再启动"));
      }
      await _client.controlHomeProxyService(action);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!_disposed && gen == _sessionGen) {
        await refreshApps();
      }
      final label = _serviceActionLabel(action);
      AppLogger.instance.info('HomeProxy', tr("服务操作成功：{0}", [action]));
      return (ok: true, message: tr("HomeProxy 已{0}", [label]));
    } catch (e) {
      AppLogger.instance.error('HomeProxy', tr("服务操作失败：{0}", [action]), e);
      return (ok: false, message: tr("HomeProxy 操作失败：{0}", [e]));
    }
  }

  // ==================== Actions ====================

  Future<ActionResult> triggerNatTest() async {
    try {
      if (maofanMissing) return (ok: false, message: tr("NAT 探测不可用"));
      final res = await client.startNatTest();
      if (res.started) {
        unawaited(refreshSnapshot());
        return (ok: true, message: tr("已启动 NAT 探测"));
      }
      return (ok: false, message: res.reason ?? tr("NAT 探测正在进行中"));
    } catch (e) {
      return (ok: false, message: e.toString());
    }
  }

  Future<ActionResult> saveDeviceMeta({
    required String mac,
    required String name,
    required String icon,
    String access = 'auto',
  }) async {
    try {
      if (maofanMissing) return (ok: false, message: tr("终端编辑不可用"));
      final res = await client.saveDevice(
        mac: mac,
        name: name,
        icon: icon,
        access: access,
      );
      if (res.ok) {
        await refreshSnapshot();
        return (ok: true, message: tr("已保存设备信息"));
      }
      return (ok: false, message: res.error ?? tr("保存失败"));
    } catch (e) {
      return (ok: false, message: e.toString());
    }
  }

  Future<StaticIpResponse> loadStaticIp(String mac) async {
    if (maofanMissing) throw UbusException(tr("静态 IP 绑定不可用"));
    return client.getStaticIp(mac);
  }

  Future<ActionResult> saveStaticIp({
    required String mac,
    required String action,
    String ip = '',
    String name = '',
    String gatewayMode = 'inherit',
    String dnsMode = 'inherit',
    String dns = '',
  }) async {
    try {
      if (maofanMissing) return (ok: false, message: tr("静态 IP 绑定不可用"));
      final res = await client.saveStaticIp(
        mac: mac,
        action: action,
        ip: ip,
        name: name,
        gatewayMode: gatewayMode,
        dnsMode: dnsMode,
        dns: dns,
      );
      if (res.ok) {
        await refreshSnapshot();
        return (
          ok: true,
          message: action == 'delete' ? tr("已解除静态 IP 绑定") : tr("静态 IP 已应用"),
        );
      }
      return (ok: false, message: res.error ?? tr("操作失败"));
    } catch (e) {
      return (ok: false, message: e.toString());
    }
  }

  Future<ActionResult> kickClient(ClientInfo c) async {
    try {
      final radios = (snapshot?.radios ?? const [])
          .where((r) => c.wireless == null || r.band == c.wireless!.band)
          .map((r) => r.device)
          .toList();
      final targets = radios.isNotEmpty
          ? radios
          : (snapshot?.radios ?? const []).map((r) => r.device).toList();
      await client.kickWirelessClient(c.mac, targets);
      await refreshSnapshot();
      return (ok: true, message: tr("已断开 {0}", [c.name]));
    } catch (e) {
      return (ok: false, message: tr("断开失败：{0}", [e]));
    }
  }

  Future<ActionResult> wakeClient(ClientInfo c) async {
    try {
      await client.wakeOnLan(c.mac);
      return (ok: true, message: tr("已发送唤醒包至 {0}", [c.name]));
    } catch (e) {
      return (ok: false, message: tr("唤醒失败：{0}", [e]));
    }
  }

  Future<ActionResult> toggleWifi(WifiConfigItem item, bool enabled) async {
    try {
      await client.toggleWifiInterface(item.ifaceSection, !enabled);
      await refreshNetwork();
      await refreshSnapshot();
      return (ok: true, message: tr("{0} 已{1}", [item.ssid, enabled ? tr("开启") : tr("关闭")]));
    } catch (e) {
      return (ok: false, message: tr("无线切换失败：{0}", [e]));
    }
  }

  Future<ActionResult> updateWifi({
    required WifiConfigItem item,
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
    try {
      await client.saveWifiConfig(
        ifaceSection: item.ifaceSection,
        deviceSection: item.deviceSection,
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
      await refreshNetwork();
      await refreshSnapshot();
      return (ok: true, message: tr("无线配置已保存"));
    } catch (e) {
      return (ok: false, message: tr("保存失败：{0}", [e]));
    }
  }

  Future<ActionResult> controlInterface(String name, String action) async {
    try {
      await client.controlInterface(name, action);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await refreshNetwork();
      await refreshSnapshot();
      final label = switch (action) {
        'up' => tr("启动"),
        'down' => tr("断开"),
        'renew' => tr("续租"),
        _ => tr("重连"),
      };
      return (ok: true, message: tr("接口 {0} 已{1}", [name, label]));
    } catch (e) {
      return (ok: false, message: tr("接口操作失败：{0}", [e]));
    }
  }

  Future<ActionResult> saveInterfaceConfig({
    required String name,
    required InterfaceUciConfig config,
  }) async {
    try {
      await client.saveInterfaceConfig(name: name, config: config);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await refreshNetwork();
      await refreshSnapshot();
      return (ok: true, message: tr("接口 {0} 配置已应用", [name]));
    } catch (e) {
      return (ok: false, message: tr("保存接口失败：{0}", [e]));
    }
  }

  Future<ActionResult> removeUpnpRule(UpnpRule rule) async {
    try {
      await client.deleteUpnpRule(rule.num);
      await refreshUpnpOnly();
      return (ok: true, message: tr("已删除映射 {0}:{1}", [rule.proto, rule.extPort]));
    } catch (e) {
      return (ok: false, message: tr("删除失败：{0}", [e]));
    }
  }

  Future<ActionResult> saveUpnpConfig(UpnpConfig config) async {
    try {
      await client.saveUpnpConfig(config);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await refreshUpnpOnly();
      return (ok: true, message: tr("UPnP 配置已应用"));
    } catch (e) {
      return (ok: false, message: tr("UPnP 配置保存失败：{0}", [e]));
    }
  }

  Future<ActionResult> addUpnpPermRule({
    required String action,
    required String extPorts,
    required String intAddr,
    required String intPorts,
    String comment = '',
  }) async {
    try {
      await client.addUpnpPermRule(
        action: action,
        extPorts: extPorts,
        intAddr: intAddr,
        intPorts: intPorts,
        comment: comment,
      );
      await refreshUpnpOnly();
      return (ok: true, message: tr("已添加访问控制规则"));
    } catch (e) {
      return (ok: false, message: tr("添加规则失败：{0}", [e]));
    }
  }

  Future<ActionResult> deleteUpnpPermRule(String section) async {
    try {
      await client.deleteUpnpPermRule(section);
      await refreshUpnpOnly();
      return (ok: true, message: tr("已删除访问控制规则"));
    } catch (e) {
      return (ok: false, message: tr("删除规则失败：{0}", [e]));
    }
  }

  Future<ActionResult> controlService(String name, String action) async {
    try {
      await client.controlService(name, action);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await refreshSystem();
      return (ok: true, message: tr("服务 {0} 已执行 {1}", [name, action]));
    } catch (e) {
      return (ok: false, message: tr("服务操作失败：{0}", [e]));
    }
  }

  Future<String> fetchMaofanWifiQuery() => _client.fetchMaofanWifiQuery();

  Future<ActionResult> saveMaofanWifiQuery(String mode) async {
    final res = await _client.saveMaofanWifiQuery(mode);
    if (res.ok) {
      unawaited(refreshSnapshot(includeHistory: false));
      return (ok: true, message: tr("无线查询方式已保存"));
    }
    return (ok: false, message: res.error ?? tr("无线查询方式保存失败"));
  }

  Future<ActionResult> saveMaofanSettings({
    required String wan,
    required String navLayout,
    required String tempLayout,
    required String brandTitle,
    required String wallpaperMode,
    required bool updateCheck,
  }) async {
    try {
      final res = await client.saveSettings(
        wan: wan,
        navLayout: navLayout,
        tempLayout: tempLayout,
        brandTitle: brandTitle,
        wallpaperMode: wallpaperMode,
        updateCheck: updateCheck,
      );
      if (res.ok) {
        await refreshSnapshot();
        return (
          ok: true,
          message: res.restarted ? tr("配置已保存并重启采集器") : tr("配置已保存"),
        );
      }
      return (ok: false, message: res.error ?? tr("保存失败"));
    } catch (e) {
      return (ok: false, message: e.toString());
    }
  }

  Future<({bool ok, bool unsupported, String? jsonText, String message})>
  exportMaofanConfig() async {
    try {
      final res = await _client.exportMaofanConfig();
      if (!res.ok || res.payload == null) {
        return (
          ok: false,
          unsupported: res.unsupported,
          jsonText: null,
          message: res.error ?? tr("导出配置失败"),
        );
      }
      const encoder = JsonEncoder.withIndent('  ');
      return (
        ok: true,
        unsupported: false,
        jsonText: encoder.convert(res.payload),
        message: tr("已导出 MaoFan 配置备份"),
      );
    } catch (e) {
      return (
        ok: false,
        unsupported: false,
        jsonText: null,
        message: tr("导出配置失败：{0}", [e]),
      );
    }
  }

  Future<ActionResult> importMaofanConfig(String payloadJson) async {
    try {
      final res = await _client.importMaofanConfig(payloadJson);
      if (!res.ok) {
        return (ok: false, message: res.error ?? tr("恢复配置失败"));
      }
      await refreshSnapshot(includeHistory: false);
      final parts = <String>[
        if (res.updatedSettings) tr("面板配置"),
        if (res.importedDevices > 0) tr("{0} 台设备信息", [res.importedDevices]),
      ];
      return (
        ok: true,
        message: parts.isEmpty ? tr("配置已恢复") : tr("已恢复 {0}", [parts.join(tr("与"))]),
      );
    } catch (e) {
      return (ok: false, message: tr("恢复配置失败：{0}", [e]));
    }
  }

  Future<ActionResult> rebootRouter() async {
    try {
      await client.rebootRouter();
      return (ok: true, message: tr("已发送重启指令"));
    } catch (e) {
      return (ok: false, message: tr("重启失败：{0}", [e]));
    }
  }

  // ==================== Appearance & App Prefs ====================

  Future<void> setSeedArgb(int argb) async {
    if (seedArgb == argb) return;
    seedArgb = argb;
    // Android SharedPreferences stores signed 32-bit integers.
    await prefs.setInt('seedArgb', argb.toSigned(32));
    _bumpApp();
  }

  Future<void> setThemeModeKey(String mode) async {
    if (themeModeKey == mode) return;
    themeModeKey = mode;
    await prefs.setString('themeMode', mode);
    _bumpApp();
  }

  Future<void> setColorStyleKey(String style) async {
    if (colorStyleKey == style) return;
    colorStyleKey = style;
    await prefs.setString('colorStyle', style);
    _bumpApp();
  }

  Future<void> setGlassQualityKey(String quality) async {
    if (glassQualityKey == quality) return;
    glassQualityKey = quality;
    await prefs.setString('glassQuality', quality);
    _bumpApp();
  }

  Future<void> setPureBlack(bool value) async {
    if (pureBlack == value) return;
    pureBlack = value;
    await prefs.setBool('pureBlack', value);
    _bumpApp();
  }

  Future<void> setRefreshSeconds(int seconds) async {
    final clamped = seconds.clamp(2, 15);
    if (refreshSeconds == clamped) return;
    refreshSeconds = clamped;
    await prefs.setInt('refreshSeconds', refreshSeconds);
    startPolling();
    _bumpApp();
  }

  List<DashboardCardId> get availableDashboardCards => [
    for (final id in DashboardCardId.values)
      if (!dashboardCards.contains(id)) id,
  ];

  void setDashboardEditing(bool editing) {
    if (dashboardEditing == editing) return;
    dashboardEditing = editing;
    dashboardLayoutRevision.value++;
  }

  Future<void> _saveDashboardCards() async {
    await prefs.setString(
      'dashboardCards',
      dashboardCards.map((e) => e.key).join(','),
    );
  }

  Future<void> addDashboardCard(DashboardCardId id) async {
    if (dashboardCards.contains(id)) return;
    dashboardCards = [...dashboardCards, id];
    dashboardLayoutRevision.value++;
    await _saveDashboardCards();
    if ((id == DashboardCardId.openclash || id == DashboardCardId.passwall) &&
        loggedIn) {
      if (!appsEverLoaded) {
        unawaited(refreshApps());
      } else if (id == DashboardCardId.openclash && openClash.running) {
        unawaited(refreshProxyOutboundIp());
      }
    }
  }

  Future<void> removeDashboardCard(DashboardCardId id) async {
    if (!dashboardCards.contains(id)) return;
    dashboardCards = [
      for (final c in dashboardCards)
        if (c != id) c,
    ];
    dashboardLayoutRevision.value++;
    await _saveDashboardCards();
  }

  Future<void> moveDashboardCard(
    DashboardCardId dragged,
    DashboardCardId target,
  ) async {
    if (dragged == target) return;
    final from = dashboardCards.indexOf(dragged);
    final to = dashboardCards.indexOf(target);
    if (from < 0 || to < 0) return;
    final next = List<DashboardCardId>.of(dashboardCards);
    final item = next.removeAt(from);
    next.insert(to, item);
    dashboardCards = next;
    dashboardLayoutRevision.value++;
    await _saveDashboardCards();
  }

  Future<void> resetDashboardCards() async {
    dashboardCards = List<DashboardCardId>.of(DashboardCardId.defaultOrder);
    dashboardLayoutRevision.value++;
    await _saveDashboardCards();
  }

  void setClientSort(ClientSortMode mode, {bool? ascending}) {
    if (ascending != null) {
      clientSortMode = mode;
      clientSortAsc = ascending;
    } else if (clientSortMode == mode) {
      clientSortAsc = !clientSortAsc;
    } else {
      clientSortMode = mode;
      clientSortAsc = mode == ClientSortMode.name || mode == ClientSortMode.ip;
    }
    clientsFilterRevision.value++;
  }

  void setClientSortAsc(bool ascending) {
    if (clientSortAsc == ascending) return;
    clientSortAsc = ascending;
    clientsFilterRevision.value++;
  }

  void setClientStatusFilter(String status) {
    if (clientStatusFilter == status) return;
    clientStatusFilter = status;
    clientsFilterRevision.value++;
  }

  void setClientAccessFilter(String access) {
    if (clientAccessFilter == access) return;
    clientAccessFilter = access;
    clientsFilterRevision.value++;
  }

  void setClientCategoryFilter(String category) {
    if (clientCategoryFilter == category) return;
    clientCategoryFilter = category;
    clientsFilterRevision.value++;
  }

  void setClientGroupByCategory(bool grouped) {
    if (clientGroupByCategory == grouped) return;
    clientGroupByCategory = grouped;
    clientsFilterRevision.value++;
  }

  Future<void> refreshRealtimeStats({
    String? ifaceDevice,
    String? wirelessDevice,
    bool showIndicator = false,
  }) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final activeClient = _client;
    loadingRealtimeStats = true;
    final hadError = realtimeStatsError != null;
    realtimeStatsError = null;
    if (showIndicator) _pushBusy(true);
    if (hadError) _bumpRealtime();
    try {
      final nextStats = await activeClient.fetchRealtimeStatsSnapshot(
        ifaceDevice: ifaceDevice ?? realtimeStats.selectedInterface,
        wirelessDevice:
            wirelessDevice ?? realtimeStats.selectedWirelessDevice,
      );
      if (_disposed || gen != _sessionGen) return;
      realtimeStats = nextStats;
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      realtimeStatsError = e.toString();
    } finally {
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingRealtimeStats = false;
        _bumpRealtime();
      }
    }
  }

  Future<void> refreshPackages({
    bool includeAvailable = true,
    bool showIndicator = false,
  }) async {
    if (!loggedIn || autoConnecting || _disposed) return;
    final gen = _sessionGen;
    final activeClient = _client;
    loadingPackages = true;
    packagesError = null;
    if (showIndicator) _pushBusy(true);
    _bumpPackages();
    try {
      final mountsFuture = activeClient.fetchMountPoints();
      final pkgsFuture = activeClient.fetchRouterPackages(
        includeAvailable: includeAvailable,
      );
      final mounts = await mountsFuture;
      final pkgsRes = await pkgsFuture;
      if (_disposed || gen != _sessionGen) return;
      packageMounts = mounts;
      packageBackend = pkgsRes.backend;
      routerPackages = pkgsRes.packages;
    } catch (e) {
      if (_disposed || gen != _sessionGen) return;
      packagesError = e.toString();
    } finally {
      if (showIndicator) _pushBusy(false);
      if (!_disposed && gen == _sessionGen) {
        loadingPackages = false;
        _bumpPackages();
      }
    }
  }

  // ==================== MaoFan 1.2.0 Online Update ====================

  static int compareSemver(String a, String b) {
    List<int> parse(String s) {
      final cleaned = s.trim().replaceFirst(RegExp(r'^[vV]'), '');
      final main = cleaned
          .split(RegExp(r'[-+]'))
          .first
          .replaceFirstMapped(RegExp(r'\((\d+)\)$'), (match) => '.${match[1]}');
      return main
          .split('.')
          .map((part) => int.tryParse(part.trim()) ?? 0)
          .toList();
    }

    final pa = parse(a);
    final pb = parse(b);
    final len = math.max(pa.length, pb.length);
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Compare the shared release number on iOS, leaving the older Android
  /// date/build tag comparison (and router firmware comparison) unchanged.
  static int compareAppReleaseVersions(
    String release,
    String installed, {
    required TargetPlatform platform,
  }) {
    if (platform == TargetPlatform.iOS) {
      final releaseVersion = _commonAppVersion(release);
      final installedVersion = _commonAppVersion(installed);
      if (releaseVersion == null || installedVersion == null) return 0;
      return compareSemver(releaseVersion, installedVersion);
    }
    return compareSemver(release, installed);
  }

  /// Checks both the installed MaoFan version on the router and the latest
  /// release metadata from `snapshot.update.url` (default
  /// `https://mao.fan/openwrt/theme/latest.json`, with GitHub Releases fallback).
  Future<({
    bool ok,
    String installedVersion,
    MaofanReleaseInfo? release,
    bool hasUpdate,
    String message,
  })> checkMaofanUpdate() async {
    if (!loggedIn || _disposed) {
      return (
        ok: false,
        installedVersion: maofanInstalledVersion,
        release: maofanLatestRelease,
        hasUpdate: false,
        message: tr("未连接到路由器"),
      );
    }
    final gen = _sessionGen;
    final activeClient = _client;
    checkingMaofanUpdate = true;
    maofanUpdateCheckError = null;
    _bumpSnapshot();

    try {
      String installed = snapshot?.update.version.trim() ?? '';
      if (installed.isEmpty) {
        installed = await activeClient.detectMaofanInstalledVersion();
      }
      if (_disposed || gen != _sessionGen) {
        return (
          ok: false,
          installedVersion: installed,
          release: null,
          hasUpdate: false,
          message: tr("会话已切换"),
        );
      }
      if (installed.isNotEmpty) {
        maofanInstalledVersion = installed;
      }

      final primaryUrl = (snapshot?.update.url.trim().isNotEmpty ?? false)
          ? snapshot!.update.url.trim()
          : 'https://mao.fan/openwrt/theme/latest.json';
      final release = activeDemoBackend != null
          ? activeDemoBackend!.getDemoMaofanRelease()
          : await _fetchMaofanReleaseMetadata(primaryUrl);
      if (_disposed || gen != _sessionGen) {
        return (
          ok: false,
          installedVersion: maofanInstalledVersion,
          release: null,
          hasUpdate: false,
          message: tr("会话已切换"),
        );
      }
      if (release == null || release.version.isEmpty) {
        maofanUpdateCheckError = tr("无法获取最新版本信息，请检查网络连接");
        return (
          ok: false,
          installedVersion: maofanInstalledVersion,
          release: null,
          hasUpdate: false,
          message: maofanUpdateCheckError!,
        );
      }
      maofanLatestRelease = release;
      final hasUpdate =
          maofanInstalledVersion.isEmpty ||
          compareSemver(release.version, maofanInstalledVersion) > 0;
      return (
        ok: true,
        installedVersion: maofanInstalledVersion,
        release: release,
        hasUpdate: hasUpdate,
        message: hasUpdate
            ? tr("发现新版本 v{0}", [release.version])
            : tr("当前已是最新版本 v{0}", [maofanInstalledVersion]),
      );
    } catch (e) {
      maofanUpdateCheckError = tr("检查更新失败：{0}", [e]);
      return (
        ok: false,
        installedVersion: maofanInstalledVersion,
        release: maofanLatestRelease,
        hasUpdate: false,
        message: maofanUpdateCheckError!,
      );
    } finally {
      if (!_disposed && gen == _sessionGen) {
        checkingMaofanUpdate = false;
        _bumpSnapshot();
      }
    }
  }

  // ==================== MyWRT App Update Check ====================

  Future<void> setAutoCheckAppUpdate(bool value) async {
    if (!supportsAppUpdates || autoCheckAppUpdate == value) return;
    autoCheckAppUpdate = value;
    _bumpApp();
    await prefs.setBool('autoCheckAppUpdate', value);
    if (value && autoCheckAppUpdate && !checkingAppUpdate) {
      await checkAppUpdate(silent: true);
    }
  }

  Future<({
    bool ok,
    bool hasUpdate,
    AppReleaseInfo? release,
    String message,
  })> checkAppUpdate({bool silent = false}) async {
    if (!supportsAppUpdates) {
      return (ok: false, hasUpdate: false, release: null, message: '');
    }
    if (_disposed) {
      return (
        ok: false,
        hasUpdate: false,
        release: latestAppRelease,
        message: tr("应用已退出"),
      );
    }
    if (checkingAppUpdate) {
      return (
        ok: false,
        hasUpdate: hasAppUpdate,
        release: latestAppRelease,
        message: tr("正在检查更新，请稍候"),
      );
    }
    checkingAppUpdate = true;
    if (!silent) appUpdateCheckError = null;
    _bumpApp();
    try {
      final release = appReleaseFetcher != null
          ? await appReleaseFetcher!()
          : await _fetchLatestAppRelease();
      if (_disposed) {
        return (
          ok: false,
          hasUpdate: false,
          release: null,
          message: tr("应用已退出"),
        );
      }
      if (release == null || release.version.isEmpty) {
        final msg = tr("无法获取最新版本信息，请检查网络连通性");
        if (!silent) appUpdateCheckError = msg;
        return (
          ok: false,
          hasUpdate: false,
          release: latestAppRelease,
          message: msg,
        );
      }
      latestAppRelease = release;
      appUpdateCheckError = null;
      lastAppUpdateCheckedAt = DateTime.now();
      final update = hasAppUpdate;
      return (
        ok: true,
        hasUpdate: update,
        release: release,
        message: update
            ? (isIOSAppUpdate && !latestAppReleaseHasIOSPackage
                ? tr("发现新版本 v{0}，暂未提供 iOS 安装包", [release.version])
                : tr("发现新版本 v{0}", [release.version]))
            : tr("当前已是最新版本 (v{0})", [appVersionName]),
      );
    } catch (e) {
      final msg = tr("检查更新失败：{0}", [e]);
      if (!silent) appUpdateCheckError = msg;
      return (
        ok: false,
        hasUpdate: false,
        release: latestAppRelease,
        message: msg,
      );
    } finally {
      if (!_disposed) {
        checkingAppUpdate = false;
        _bumpApp();
      }
    }
  }

  Future<AppReleaseInfo?> _fetchLatestAppRelease() async {
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 7)
      ..idleTimeout = const Duration(seconds: 8);
    try {
      final req = await http
          .getUrl(Uri.parse(appLatestReleaseApiUrl))
          .timeout(const Duration(seconds: 7));
      req.headers.set(HttpHeaders.userAgentHeader, 'MyWRT/$appVersionName');
      req.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      final body = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      return AppReleaseInfo.fromGithubJson(asMap(jsonDecode(body)));
    } finally {
      http.close(force: true);
    }
  }

  Future<MaofanReleaseInfo?> _fetchMaofanReleaseMetadata(
    String primaryUrl,
  ) async {
    const githubFallback =
        'https://api.github.com/repos/huladabang/luci-theme-maofan/releases/latest';
    final urls = <String>[
      primaryUrl,
      if (primaryUrl != 'https://mao.fan/openwrt/theme/latest.json')
        'https://mao.fan/openwrt/theme/latest.json',
      githubFallback,
    ];
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 6);
    try {
      for (final url in urls) {
        HttpClientRequest? req;
        try {
          req = await http
              .getUrl(Uri.parse(url))
              .timeout(const Duration(seconds: 5));
          req.headers.set(
            HttpHeaders.userAgentHeader,
            'MyWRT/${PrefsStore.fallbackVersionName}',
          );
          req.headers.set(HttpHeaders.acceptHeader, 'application/json');
          final resp = await req.close().timeout(const Duration(seconds: 8));
          if (resp.statusCode != 200) {
            await resp.drain<void>();
            continue;
          }
          final body = await resp
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 8));
          final m = asMap(jsonDecode(body));
          if (m.isEmpty) continue;
          if (url == githubFallback) {
            final tag = (asStr(m['tag_name']) ?? '')
                .replaceFirst(RegExp(r'^[vV]'), '');
            if (tag.isEmpty) continue;
            final rawBody = asStr(m['body']) ?? '';
            final notes = rawBody
                .split('\n')
                .map((l) => l.trim().replaceFirst(RegExp(r'^[-*•]\s*'), ''))
                .where((l) => l.isNotEmpty)
                .take(8)
                .toList();
            return MaofanReleaseInfo(
              version: tag,
              date: (asStr(m['published_at']) ?? '').split('T').first,
              notes: notes,
              releaseUrl:
                  asStr(m['html_url']) ??
                  'https://github.com/huladabang/luci-theme-maofan/releases',
              installCmd: MaofanReleaseInfo.defaultInstallCmd,
            );
          }
          final parsed = MaofanReleaseInfo.fromJson(m);
          if (parsed.version.isNotEmpty) return parsed;
        } on TimeoutException {
          try {
            req?.abort();
          } catch (_) {}
          continue;
        } catch (_) {
          continue;
        }
      }
    } finally {
      http.close(force: true);
    }
    return null;
  }

  Future<({
    bool ok,
    bool started,
    bool running,
    bool unsupported,
    String message,
  })> startMaofanUpgrade({
    bool useMirror = true,
    String target = '',
  }) => _client.startMaofanUpgrade(useMirror: useMirror, target: target);

  Future<MaofanUpgradeStatus> fetchMaofanUpgradeStatus() =>
      _client.fetchMaofanUpgradeStatus();

  /// Fallback upgrade over SSH for routers running MaoFan `< 1.2.0` that do
  /// not yet expose `maofan.upgrade_start`.
  Future<ActionResult> runMaofanSshUpgrade({
    bool useMirror = true,
    String? installCmd,
  }) async {
    if (activeDemoBackend != null) {
      await startMaofanUpgrade(useMirror: useMirror, target: '1.3.0');
      unawaited(refreshSnapshot(includeHistory: false));
      return (ok: true, message: tr("测试路由器模拟 SSH 升级已启动"));
    }
    final profile = activeProfile;
    if (profile == null ||
        (profile.password.isEmpty && !profile.hasPrivateKey)) {
      return (ok: false, message: tr("请先在路由器配置中设置密码或 SSH 私钥"));
    }
    final cmd = (installCmd != null && installCmd.trim().isNotEmpty)
        ? installCmd.trim()
        : (useMirror
              ? MaofanReleaseInfo.defaultInstallCmd
              : MaofanReleaseInfo.directInstallCmd);
    try {
      final res = await sshService.runCommand(
        profile,
        cmd,
        timeout: const Duration(seconds: 120),
      );
      if (res.ok) {
        unawaited(refreshSnapshot(includeHistory: false));
        return (
          ok: true,
          message: res.stdout.trim().isNotEmpty
              ? tr("SSH 升级执行完成")
              : tr("MaoFan 升级脚本已执行完成"),
        );
      }
      final err = res.stderr.trim().isNotEmpty
          ? res.stderr.trim()
          : res.stdout.trim();
      return (
        ok: false,
        message: tr("SSH 升级失败 (exit {0})：{1}", [res.exitCode, err.isEmpty ? tr("请检查网络与权限") : err]),
      );
    } catch (e) {
      return (ok: false, message: tr("SSH 升级异常：{0}", [e]));
    }
  }

  void trimPackagesMemory() {
    if (routerPackages.isEmpty && packageMounts.isEmpty) return;
    routerPackages = const [];
    packageMounts = const [];
    _bumpPackages();
  }

  void trimConnectionsMemory() {
    if (connections == null) return;
    connections = null;
    _bumpConnections();
  }

  void trimRealtimeStatsMemory() {
    if (realtimeStats.loadPoints.isEmpty &&
        realtimeStats.interfacePoints.isEmpty &&
        realtimeStats.wirelessPoints.isEmpty &&
        realtimeStats.conntrackPoints.isEmpty) {
      return;
    }
    realtimeStats = const RealtimeStatsSnapshot();
    _bumpRealtime();
  }

  void trimSystemLogsMemory() {
    if (syslog.isEmpty) return;
    syslog = const [];
    _bumpSystem();
  }

  /// Releases reconstructible secondary buffers in response to OS memory
  /// pressure (`WidgetsBindingObserver.didHaveMemoryPressure`) without
  /// disrupting the active Home/Clients session.
  void handleMemoryPressure() {
    if (_disposed) return;
    _clearClientItemsCache();
    if (!_connectionsActive) {
      trimConnectionsMemory();
    }
    trimRealtimeStatsMemory();
    trimSystemLogsMemory();
    trimPackagesMemory();
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionGen++;
    _cancelAutoReconnect();
    stopPolling();
    if (identical(SshService.onPinHostKey, pinProfileSshHostKey)) {
      SshService.onPinHostKey = null;
    }
    _client.dispose();
    appRevision.dispose();
    snapshotRevision.dispose();
    connectionsRevision.dispose();
    networkRevision.dispose();
    systemRevision.dispose();
    appsRevision.dispose();
    dashboardLayoutRevision.dispose();
    clientsFilterRevision.dispose();
    profilesRevision.dispose();
    realtimeRevision.dispose();
    packagesRevision.dispose();
    busyNotifier.dispose();
    super.dispose();
  }
}
