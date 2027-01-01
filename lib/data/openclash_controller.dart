import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'mihomo_client.dart';
import 'models.dart';
import 'plugin_runtime.dart';
import 'openclash_models.dart';
import 'proxy_icon_library.dart';
import 'router_store.dart';
import 'ssh_service.dart';
import 'ubus_openclash_ext.dart';
import 'ubus_client.dart';

import 'package:maofan_router/ui/language.dart';

import 'app_logger.dart';

export 'proxy_icon_library.dart';

enum ManagementEntry { verifying, ready, denied }

typedef MihomoClientFactory = MihomoClient Function(
  String baseUrl,
  String secret,
);

/// Scoped, lazy-streaming controller for the full OpenClash workspace
/// (OpenClash LuCI homepage + Zashboard Overview/Proxies/Connections/Rules/Logs).
///
/// Created when `OpenClashPage` opens and completely torn down on dispose so
/// background memory & network usage stays zero when outside OpenClash.
class OpenClashController {
  OpenClashController({
    required this.store,
    this.initialPlugin,
    this.verifyAtEntry = false,
    MihomoClientFactory? clientFactory,
    this.iconUrlFetcher,
  }) : entry = ValueNotifier(verifyAtEntry && !store.client.isDemo
           ? ManagementEntry.verifying : ManagementEntry.ready),
       _entryOwner = store.openClash.owner,
       _boundSessionGen = store.sessionGen,
       _boundRouter = store.client,
       _boundBase = store.client.baseUrl,
       _boundAuth = store.client.authBinding,
       _boundProfile = store.activeProfileId,
       _clientFactory =
           clientFactory ??
           ((baseUrl, secret) {
             final demo = store.activeDemoBackend;
             if (demo != null) {
               return demo.createMihomoClient();
             }
             // The controller and router UI are separate TLS identities.
             // Never read or update the LuCI certificate pin here. Real TLS
             // controller routes stay unavailable until their independent
             // endpoint/identity can be verified.
             return MihomoClient(baseUrl: baseUrl, secret: secret);
           });

  final RouterStore store;
  final bool verifyAtEntry;
  final ValueNotifier<ManagementEntry> entry;
  final ControllerOwner? _entryOwner;

  /// An explicitly selected plugin never falls back to OpenClash, or to
  /// another plugin variant. Only a freshly verified instance may obtain
  /// an API client; the workspace remains visible while it is stopped.
  final PluginRuntime? initialPlugin;
  bool get isPlugin => initialPlugin != null;
  bool get isMomo => initialPlugin?.id == 'momo';
  String get panelTitle => initialPlugin?.title ?? 'OpenClash';

  String get pluginVersionLabel {
    final core = plugin?.core ?? initialPlugin?.core ?? '';
    final reported = version?.version.trim() ?? '';
    if (reported.isEmpty) return core;
    if (core.isEmpty || reported.toLowerCase().startsWith(core.toLowerCase())) {
      return reported;
    }
    return '$core · $reported';
  }

  // sing-box's Clash compatibility API does not manually fix URLTest
  // outbounds, reload the live config, or update named providers.
  bool get supportsProviderActions => !isMomo;
  bool get supportsFixedAutoGroup => !isMomo;
  bool canSelectProxyGroup(MihomoProxyNode group) =>
      !isMomo || {'selector', 'select'}.contains(group.type.toLowerCase());

  PluginRuntime? get plugin => !_current || initialPlugin == null
      ? null
      : store.plugins.where((p) => p.id == initialPlugin!.id).firstOrNull;
  PluginRuntime? _clientPlugin;
  bool get pluginCurrent {
    final bound = _clientPlugin;
    final current = plugin;
    return bound != null &&
        current != null &&
        current.hasController &&
        bound.sameInstance(current);
  }

  bool get serviceRunning => isPlugin ? plugin?.running == true : uci.running;
  bool get serviceStatusKnown => isPlugin
      ? plugin?.manageable == true && plugin?.conflict != true
      : uci.statusKnown;

  List<String> get outboundModes {
    if (!isMomo) return const ['rule', 'global', 'direct'];
    // sing-box can expose custom and case-sensitive mode names. Avoid
    // inventing a mode the installed backend did not advertise.
    return configs.modeList.any(
          (mode) => mode.toLowerCase() == configs.mode.toLowerCase(),
        )
        ? configs.modeList
        : (configs.mode.isNotEmpty ? [configs.mode] : const []);
  }

  final int _boundSessionGen;
  final MihomoClientFactory _clientFactory;
  final Future<String> Function(Uri uri)? iconUrlFetcher;

  static const int maxTrafficPoints = 60;
  static const int maxClosedConnections = 200;
  static const int maxCoreLogs = 500;
  static const int maxDelayConcurrency = 6;

  // Granular revision notifiers to avoid full-tree rebuilds during 1Hz streams.
  final ValueNotifier<int> statusRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> telemetryRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> proxiesRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> connectionsRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> connectionsUiRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> rulesRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> logsRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> logsUiRevision = ValueNotifier<int>(0);
  final ValueNotifier<bool> busyNotifier = ValueNotifier<bool>(false);

  // Per-node latency ValueNotifiers so testing latency repaints only that card.
  final Map<String, _DelayValueNotifier> _delayNotifiers = {};
  final ValueNotifier<Set<String>> testingNodes = ValueNotifier<Set<String>>(
    const {},
  );
  final ValueNotifier<Set<String>> testingGroups = ValueNotifier<Set<String>>(
    const {},
  );

  // OpenClash UCI + service state
  OpenClashUciConfig uci = const OpenClashUciConfig();
  OpenClashEndpointOverride endpointOverride =
      const OpenClashEndpointOverride();
  bool loadingUci = false;
  bool loadingConfigInventory = false;
  String? uciError;

  // Mihomo panel state
  MihomoClient? _mihomo;
  SshLocalTunnel? _sshTunnel;
  Timer? _tunnelReconnect;
  int _tunnelReconnectAttempts = 0;
  int _trafficGen = 0;
  int _memoryGen = 0;
  int _connectionsGen = 0;
  int _logsGen = 0;
  bool _trafficConnecting = false;
  bool _memoryConnecting = false;
  bool _connectionsConnecting = false;
  bool _logsConnecting = false;
  bool usingSshTunnel = false;
  bool mihomoConnected = false;
  bool connectingMihomo = false;
  String? mihomoError;
  String resolvedEndpointLabel = '';
  MihomoVersion? version;
  MihomoConfigs configs = const MihomoConfigs();

  // Telemetry (Overview)
  final List<MihomoTrafficSample> trafficHistory = [];
  MihomoTrafficSample? latestTraffic;
  MihomoMemorySample memory = const MihomoMemorySample();
  int downloadTotal = 0;
  int uploadTotal = 0;
  int activeConnectionCount = 0;

  // Proxies & Providers
  Map<String, MihomoProxyNode> proxies = const {};
  List<MihomoProxyProvider> proxyProviders = const [];
  final Set<String> _rootProxyNames = {};
  final Map<String, List<String>> _nodeProviders = {};
  bool _hasCustomDelayTestUrl = false;
  String? selectedGroupName;
  ProxyViewStyle proxyViewStyle = ProxyViewStyle.expanded;
  ProxySortMode proxySortMode = ProxySortMode.defaultOrder;
  int proxyColumns = 2; // 1, 2, or 3
  bool hideUnavailableProxies = false;
  bool showHiddenGroups = false;
  String delayTestUrl = 'https://www.gstatic.com/generate_204';
  int delayTimeoutMs = 5000;
  bool loadingProxies = false;
  final Set<String> updatingProxyProviders = {};

  // Zashboard-style Proxy Group Icon Libraries & Icon Reflect Rules
  bool showGroupIcons = true;
  int proxyGroupIconSize = 24;
  bool preferIconLibraryOverConfig = false;
  bool iconCdnAcceleration = true;
  List<ProxyIconLibrarySource> iconLibraries = const [];
  List<ProxyIconReflectRule> iconReflectRules = const [];
  bool loadingIconLibrary = false;
  ProxyIconResolver? _iconResolver;

  // OpenClash & Core Update Check
  bool checkingUpdate = false;
  String? latestPluginVersion;
  String? latestCoreVersion;
  final List<String> _pinnedGroups = [];
  String? updateCheckError;
  DateTime? lastUpdateCheckedAt;

  bool get isAlphaCore =>
      (version?.version ??
              (isPlugin ? null : store.openClash.coreVersion) ??
              '')
          .toLowerCase()
          .contains('alpha');

  bool get isSmartCore =>
      uci.smartEnable ||
      (version?.version ??
              (isPlugin ? null : store.openClash.coreVersion) ??
              '')
          .toLowerCase()
          .contains('smart');

  String get openClashReleaseBranch =>
      uci.releaseBranch == 'dev' ? 'dev' : 'master';

  String get updateChannelLabel =>
      openClashReleaseBranch == 'dev' ? tr("测试版") : tr("正式版");

  bool get pluginUpdateAvailable =>
      !isPlugin &&
      _isRemoteNewer(
        uci.pluginVersion ?? store.openClash.pluginVersion,
        latestPluginVersion,
      );
  bool get coreUpdateAvailable =>
      _isRemoteNewer(version?.version, latestCoreVersion);
  bool get hasAnyUpdate =>
      !isPlugin && (pluginUpdateAvailable || coreUpdateAvailable);

  // Connections
  List<MihomoConnection> activeConnections = const [];
  final List<MihomoConnection> closedConnections = [];
  Map<String, MihomoConnection> _prevActiveConnMap = const {};
  DateTime? _prevConnTick;
  bool connectionsPaused = false;
  bool showClosedConnections = false;
  ConnectionSortMode connectionSortMode = ConnectionSortMode.time;
  bool connectionSortAsc = false;
  String connectionNetworkFilter = 'all'; // all | tcp | udp
  String connectionChainFilter = ''; // empty = all

  // Rules & Rule Providers
  List<MihomoRule> rules = const [];
  List<MihomoRuleProvider> ruleProviders = const [];
  bool rulesLoaded = false;
  bool rulesUnreported = false;
  bool loadingRules = false;
  final Set<String> updatingRuleProviders = {};

  // Logs (Core WS + OpenClash /tmp/openclash.log)
  final List<MihomoLogEntry> coreLogs = [];
  List<String> openClashRunLog = const [];
  bool loadingRunLog = false;
  int _nextLogId = 1;
  int logSourceIndex = 0; // 0 = Mihomo core WS, 1 = /tmp/openclash.log
  MihomoLogLevel logStreamLevel = MihomoLogLevel.info;
  String logFilterLevel = 'all'; // all | debug | info | warning | error
  bool logsPaused = false;

  // Active tab & lifecycle tracking
  int _activeTab = 0;
  bool _logsPageOpen = false;
  bool _appPaused = false;
  bool _disposed = false;
  int _busyCounter = 0;

  // WebSocket handles & reconnect timers
  WebSocket? _trafficWs;
  StreamSubscription<dynamic>? _trafficSub;
  Timer? _trafficReconnect;

  WebSocket? _memoryWs;
  StreamSubscription<dynamic>? _memorySub;
  Timer? _memoryReconnect;

  WebSocket? _connectionsWs;
  StreamSubscription<dynamic>? _connectionsSub;
  Timer? _connectionsReconnect;

  WebSocket? _logsWs;
  StreamSubscription<dynamic>? _logsSub;
  Timer? _logsReconnect;

  int get activeTab => _activeTab;
  bool get isDisposed => _disposed;
  bool get sessionCurrent => _current;
  bool get serviceCurrent =>
      !isPlugin &&
      _current &&
      (_boundRouter.isDemo ||
          (uci.installed &&
              uci.statusKnown &&
              store.openClash.statusKnown &&
              uci.owner == store.openClash.owner));

  final UbusClient _boundRouter;
  final String _boundBase;
  final int _boundAuth;
  final String _boundProfile;
  Timer? _ownerWatch;
  Timer? _memoryFallbackTimer;
  int _connectionEpoch = 0;
  int _uciEpoch = 0;
  bool get _current =>
      !_disposed &&
      !store.isDisposed &&
      store.sessionGen == _boundSessionGen &&
      identical(store.client, _boundRouter) &&
      store.client.baseUrl == _boundBase &&
      store.client.authBinding == _boundAuth &&
      store.activeProfileId == _boundProfile &&
      (store.activeProfile == null ||
          _boundRouter.isDemo ||
          store.activeProfile!.normalizedBaseUrl == _boundBase);

  bool _live(MihomoClient client) =>
      _current &&
      identical(client, _mihomo) &&
      !client.isClosed &&
      (!isPlugin || pluginCurrent);

  void _sessionChanged() {
    if (_current || _disposed) return;
    if (verifyAtEntry) {
      AppLogger.instance.event('openclash.routeChanged',{
        'sameGeneration': store.sessionGen==_boundSessionGen,
        'sameRouter':identical(store.client,_boundRouter),'sameBase':store.client.baseUrl==_boundBase,
        'sameProfile':store.activeProfileId==_boundProfile,
      });
      entry.value = ManagementEntry.denied;
    }
    uci = const OpenClashUciConfig(statusKnown: false);
    endpointOverride = const OpenClashEndpointOverride();
    openClashRunLog = const [];
    mihomoError = tr('路由器已切换');
    unawaited(_disconnectMihomo(clearError: false));
  }

  void _profileChanged() {
    if (!_current) return _sessionChanged();
    final tunnel = _sshTunnel;
    if (tunnel != null && store.activeProfile?.sshPort != tunnel.routerPort) {
      unawaited(_disconnectMihomo());
    }
  }

  void _serviceChanged() {
    if (!_current) return _sessionChanged();
    if (isPlugin) {
      if (!pluginCurrent && (_mihomo != null || connectingMihomo)) {
        mihomoError = tr('服务状态已变化或无操作权限，请刷新');
        unawaited(_disconnectMihomo(clearError: false));
      } else {
        _bumpStatus();
      }
      return;
    }
    if (_boundRouter.isDemo || uci.owner == null) return;
    final summary = store.openClash;
    if (!summary.running ||
        summary.owner != uci.owner ||
        (summary.dashboardPort ?? '9090') != uci.cnPort.toString() ||
        (summary.dashboardPassword ?? '') != uci.dashboardPassword) {
      uci = const OpenClashUciConfig(statusKnown: false);
      mihomoError = tr('无法确认 OpenClash 控制器归属');
      unawaited(_disconnectMihomo(clearError: false));
    }
  }

  bool _targetMatches(String host, bool tunnel) {
    final routerHost = Uri.tryParse(_boundBase)?.host;
    return _current &&
        routerHost == host &&
        InternetAddress.tryParse(host) != null &&
        (!tunnel || store.activeProfile?.sshHost == host);
  }

  Future<void> _guard(
    MihomoClient client,
    String host,
    int port,
    SshLocalTunnel? tunnel, {
    bool watch = false,
  }) async {
    if (!_current) throw const MihomoException('路由器已切换');
    if (_boundRouter.isDemo) return;
    final expected = uci.owner;
    final epoch = _connectionEpoch;
    final profile = store.activeProfile;
    bool matches() =>
        _targetMatches(host, tunnel != null) &&
        !client.isClosed &&
        _connectionEpoch == epoch &&
        (!watch || identical(client, _mihomo)) &&
        expected != null &&
        uci.owner == expected &&
        client.baseUri.scheme == 'http' &&
        (tunnel == null
            ? client.baseUri.host == host && client.baseUri.port == port
            : !tunnel.isClosed &&
                  tunnel.remoteHost == '127.0.0.1' &&
                  tunnel.remotePort == port &&
                  tunnel.routerProfileId == _boundProfile &&
                  tunnel.routerHost == host &&
                  tunnel.routerPort == profile?.sshPort &&
                  store.activeProfile?.sshPort == profile?.sshPort &&
                  client.baseUri.host == '127.0.0.1' &&
                  client.baseUri.port == tunnel.localPort &&
                  (!watch || identical(tunnel, _sshTunnel)));
    Future<void> check() async {
      final actual = matches()
          ? await _boundRouter.openClashOwner(
              host,
              port,
              tunnel: tunnel != null,
            )
          : null;
      if (actual == null || actual != expected || !matches()) {
        client.close();
        if (identical(_mihomo, client)) {
          // A controller can fail its own socket/TLS gate while OpenClash's
          // service owner remains valid. Keep the management shell usable;
          // re-probe service identity independently before its actions.
          mihomoError = tr('无法确认 OpenClash 控制器归属');
          unawaited(_disconnectMihomo(clearError: false));
          if (_current) unawaited(store.refreshApps());
        }
        final reason = _current && actual == null
            ? await _boundRouter.openClashControllerMessage(
                host,
                port,
                tunnel: tunnel != null,
              )
            : '无法确认 OpenClash 控制器归属';
        if (_current && _mihomo == null && _connectionEpoch == epoch + 1) {
          mihomoError = tr(reason);
          _bumpStatus();
        }
        throw MihomoException(tr(reason));
      }
    }

    await _authorizeController(client, check, watch: watch);
  }

  Future<void> _authorizeController(
    MihomoClient client,
    Future<void> Function() check, {
    required bool watch,
  }) async {
    final gate = FreshControllerProofs(check);
    client.authorize = gate.require;
    // Installation itself sends nothing; the first REST/WS *always* checks
    // before opening, after connecting (before auth), and after its response.
    // A separate eager probe immediately before the first preflight gave no
    // extra protection and made every fresh workspace pay an extra RTT.
    if (!watch || !_live(client)) return;
    _ownerWatch?.cancel();
    _ownerWatch = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (!_live(client)) {
        timer.cancel();
      } else if (!_appPaused && mihomoConnected && !gate.pending) {
        unawaited(gate.require(ControllerProofStage.watchdog).catchError((Object _) {}));
      }
    });
  }

  static OpenClashEndpointOverride _readEndpoint(
    RouterStore store,
    String key,
  ) {
    final p = store.prefs;
    final raw = p.getString('oc_endpoint_$key', fallback: '');
    if (raw.isEmpty) return const OpenClashEndpointOverride();
    try {
      return OpenClashEndpointOverride.fromJson({
        ...asMap(jsonDecode(raw)),
        'customSecret': p.getSecret('oc_key_$key'),
      });
    } catch (_) {
      return const OpenClashEndpointOverride();
    }
  }

  /// The route may paint its title, back button and spinner immediately.
  /// It does not grant access. The first fresh service/UCI/owner proof below
  /// releases the management UI; transport and actions retain separate gates.
  static bool canShowManagementShell(RouterStore store) =>
      !store.isDisposed && store.loggedIn && (store.client.isDemo ||
        (store.openClash.installed && store.openClash.statusKnown &&
         (store.activeProfile == null ||
          store.activeProfile!.normalizedBaseUrl == store.client.baseUrl)));

  Future<void> _verifyTunnelTarget(String host, int port) async {
    final expected = uci.owner;
    if (expected == null ||
        !_targetMatches(host, true) ||
        await _boundRouter.openClashOwner(host, port, tunnel: true) !=
            expected ||
        !_targetMatches(host, true) ||
        expected != uci.owner) {
      throw const MihomoException('无法确认 OpenClash 控制器归属');
    }
  }

  String get _profileKey =>
      '${initialPlugin?.id ?? 'openclash'}:$_boundBase:$_boundProfile';

  void _bumpStatus() {
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.status', {
        'plugin': initialPlugin?.id ?? 'openclash',
        'tab': _activeTab,
        'connecting': connectingMihomo,
        'connected': mihomoConnected,
        'tunnel': usingSshTunnel,
        'loadingUci': loadingUci,
        'uciError': uciError != null,
        'mihomoError': mihomoError != null,
        'checkingUpdate': checkingUpdate,
      });
    if (!_disposed) statusRevision.value++;
  }

  void _bumpTelemetry() {
    if (!_disposed) telemetryRevision.value++;
  }

  void _bumpProxies() {
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.proxies', {
        'loading': loadingProxies,
        'proxies': proxies.length,
        'providers': proxyProviders.length,
        'pinned': _pinnedGroups.length,
      });
    if (!_disposed) proxiesRevision.value++;
  }

  void _bumpConnections() {
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.connections', {
        'active': activeConnections.length,
        'closed': closedConnections.length,
        'paused': connectionsPaused,
      });
    if (!_disposed) connectionsRevision.value++;
  }

  void _bumpConnectionsUi() {
    if (!_disposed) connectionsUiRevision.value++;
  }

  void _bumpRules() {
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.rules', {
        'loading': loadingRules,
        'rules': rules.length,
        'providers': ruleProviders.length,
      });
    if (!_disposed) rulesRevision.value++;
  }

  void _bumpLogs() {
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.logs', {
        'core': coreLogs.length,
        'run': openClashRunLog.length,
        'paused': logsPaused,
      });
    if (!_disposed) logsRevision.value++;
  }

  void _bumpLogsUi() {
    if (!_disposed) logsUiRevision.value++;
  }

  void _pushBusy(bool busy) {
    if (_disposed) return;
    if (busy) {
      _busyCounter++;
    } else {
      _busyCounter = (_busyCounter - 1).clamp(0, 999);
    }
    busyNotifier.value = _busyCounter > 0;
  }

  ValueNotifier<int?> delayNotifierFor(String proxyName) {
    return _delayNotifiers.putIfAbsent(
      proxyName,
      () => _DelayValueNotifier(proxies[proxyName]?.latestDelay),
    );
  }

  void _syncDelayNotifier(String proxyName, int? delay) {
    final notifier = _delayNotifiers[proxyName];
    if (notifier != null && notifier.value != delay) {
      notifier.value = delay;
    }
  }

  // ==================== Initialization & Preferences ====================

  Future<void> init() => AppLogger.instance.trace('openclash.init', () async {
    store.sessionRevision.addListener(_sessionChanged);
    store.profilesRevision.addListener(_profileChanged);
    store.appsRevision.addListener(_serviceChanged);
    _loadPrefs();
    await refreshAll(showIndicator: true);
    if (_current && !isPlugin && entry.value == ManagementEntry.ready) {
      unawaited(checkForUpdates(silent: true));
    }
  });

  void _loadPrefs() {
    final p = store.prefs;
    _pinnedGroups.clear();
    try {
      final names = jsonDecode(
        p.getString('oc_pins_$_profileKey', fallback: '[]'),
      );
      if (names is List)
        _pinnedGroups.addAll(names.whereType<String>().toSet());
    } on FormatException {
      // Leave the router's original ordering intact.
    }
    proxyColumns = p.getInt('oc_proxy_cols', fallback: 2).clamp(1, 3);
    final styleKey = p.getString('oc_proxy_style', fallback: 'expanded');
    proxyViewStyle = styleKey == 'tabs'
        ? ProxyViewStyle.tabs
        : ProxyViewStyle.expanded;
    final sortIdx = p.getInt('oc_proxy_sort', fallback: 0);
    proxySortMode =
        ProxySortMode.values[sortIdx.clamp(0, ProxySortMode.values.length - 1)];
    hideUnavailableProxies = p.getBool('oc_hide_unavail', fallback: false);
    showHiddenGroups = p.getBool('oc_show_hidden', fallback: false);
    final url = p.getString('oc_delay_url', fallback: '');
    if (url.isNotEmpty) {
      delayTestUrl = url;
      _hasCustomDelayTestUrl = true;
    }
    delayTimeoutMs = p
        .getInt('oc_delay_timeout', fallback: 5000)
        .clamp(1500, 15000);
    logStreamLevel = MihomoLogLevel.fromString(
      p.getString('oc_log_level', fallback: 'info'),
    );

    if (!isPlugin) endpointOverride = _readEndpoint(store, _profileKey);

    showGroupIcons = p.getBool('oc_show_group_icons', fallback: true);
    proxyGroupIconSize = p
        .getInt('oc_group_icon_size', fallback: 24)
        .clamp(18, 36);
    preferIconLibraryOverConfig = p.getBool(
      'oc_prefer_icon_lib',
      fallback: false,
    );
    iconCdnAcceleration = p.getBool('oc_icon_cdn_accel', fallback: true);
    final rawLibs = p.getString('oc_icon_libraries', fallback: '');
    if (rawLibs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLibs);
        if (decoded is List) {
          iconLibraries = [
            for (final item in decoded)
              if (item is Map) ProxyIconLibrarySource.fromJson(asMap(item)),
          ];
        }
      } catch (_) {
        iconLibraries = const [];
      }
    }
    final rawReflects = p.getString('oc_icon_reflect_rules', fallback: '');
    if (rawReflects.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawReflects);
        if (decoded is List) {
          iconReflectRules = [
            for (final item in decoded)
              if (item is Map) ProxyIconReflectRule.fromJson(asMap(item)),
          ];
        }
      } catch (_) {
        iconReflectRules = const [];
      }
    }
    _iconResolver = null;
  }

  Future<void> setProxyViewStyle(ProxyViewStyle style) =>
      AppLogger.instance.trace('openclash.setProxyViewStyle', () async {
        proxyViewStyle = style;
        await store.prefs.setString(
          'oc_proxy_style',
          style == ProxyViewStyle.expanded ? 'expanded' : 'tabs',
        );
        _bumpProxies();
      });

  Future<void> setProxyColumns(int cols) =>
      AppLogger.instance.trace('openclash.setProxyColumns', () async {
        proxyColumns = cols.clamp(1, 3);
        await store.prefs.setInt('oc_proxy_cols', proxyColumns);
        _bumpProxies();
      });

  Future<void> setProxySortMode(ProxySortMode mode) =>
      AppLogger.instance.trace('openclash.setProxySortMode', () async {
        proxySortMode = mode;
        await store.prefs.setInt('oc_proxy_sort', mode.index);
        _bumpProxies();
      });

  Future<void> setHideUnavailableProxies(bool value) =>
      AppLogger.instance.trace('openclash.setHideUnavailableProxies', () async {
        hideUnavailableProxies = value;
        await store.prefs.setBool('oc_hide_unavail', value);
        _bumpProxies();
      });

  Future<void> setShowHiddenGroups(bool value) =>
      AppLogger.instance.trace('openclash.setShowHiddenGroups', () async {
        showHiddenGroups = value;
        await store.prefs.setBool('oc_show_hidden', value);
        _ensureSelectedGroupValid();
        _bumpProxies();
      });

  Future<void> setDelayTestConfig(String url, int timeoutMs) =>
      AppLogger.instance.trace('openclash.setDelayTestConfig', () async {
        final trimmed = url.trim();
        if (trimmed.isNotEmpty) {
          delayTestUrl = trimmed;
          _hasCustomDelayTestUrl = true;
          await store.prefs.setString('oc_delay_url', delayTestUrl);
        }
        delayTimeoutMs = timeoutMs.clamp(1500, 15000);
        await store.prefs.setInt('oc_delay_timeout', delayTimeoutMs);
        _bumpProxies();
      });

  Future<ActionResult> saveEndpointOverride(OpenClashEndpointOverride next) =>
      AppLogger.instance.trace('openclash.saveEndpointOverride', () async {
        if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        if (!_boundRouter.isDemo && next.hasOverride) {
          final target = resolveTargetEndpoint(next);
          if (target.https) {
            return (ok: false, message: tr('尚未验证 TLS 控制器的独立证书，不会发送密钥'));
          }
          if (!_targetMatches(target.host, next.preferSshTunnel)) {
            return (ok: false, message: tr('控制器地址与已验证的路由器会话不一致'));
          }
          if ((next.customPort != null &&
                  (next.customPort! < 1 || next.customPort! > 65535)) ||
              next.customSecret.contains(RegExp(r'[\r\n]'))) {
            return (ok: false, message: tr('控制器端口或密钥无效'));
          }
          final owner = uci.owner;
          if (owner != null &&
              await _boundRouter.openClashOwner(
                    target.host,
                    target.port,
                    tunnel: next.preferSshTunnel,
                  ) !=
                  owner) {
            return (ok: false, message: tr('未验证控制器监听地址或套接字归属，不会发送密钥'));
          }
          if (!_current) return (ok: false, message: tr('路由器已切换'));
        }
        await _disconnectMihomo();
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        endpointOverride = next;
        await store.prefs.setSecret('oc_key_$_profileKey', next.customSecret);
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        await store.prefs.setString(
          'oc_endpoint_$_profileKey',
          jsonEncode(next.toJson()..remove('customSecret')),
        );
        _bumpStatus();
        if (uci.running || next.hasOverride) {
          await connectMihomo(forceReconnect: true);
        }
        return (
          ok: true,
          message: mihomoConnected ? tr('控制器连接设置已保存') : tr('控制器连接设置已保存（尚未连接）'),
        );
      });

  // ==================== Endpoint Resolution & Connection ====================

  ({String host, int port, String secret, bool https}) resolveTargetEndpoint([
    OpenClashEndpointOverride? override,
  ]) {
    final ov = override ?? endpointOverride;
    final profileHost =
        store.activeProfile?.sshHost ?? _extractHost(store.host);
    final host = ov.customHost.trim().isNotEmpty
        ? _extractHost(ov.customHost)
        : profileHost;
    final port = (ov.customPort != null && ov.customPort! > 0)
        ? ov.customPort!
        : (uci.cnPort > 0 ? uci.cnPort : 9090);
    final secret = ov.customSecret.isNotEmpty
        ? ov.customSecret
        : uci.dashboardPassword;
    return (host: host, port: port, secret: secret, https: ov.useHttps);
  }

  static String _extractHost(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '10.0.0.1';
    final normalized = trimmed.contains('://')
        ? trimmed
        : (trimmed.contains(':') &&
                  !trimmed.startsWith('[') &&
                  trimmed.indexOf(':') != trimmed.lastIndexOf(':')
              ? 'http://[$trimmed]'
              : 'http://$trimmed');
    final parsed = Uri.tryParse(normalized);
    if (parsed != null && parsed.host.isNotEmpty) return parsed.host;
    return trimmed.replaceFirst(RegExp(r'^https?://'), '').split('/').first;
  }

  static String _formatEndpointUrl({
    required bool https,
    required String host,
    required int port,
  }) {
    return Uri(
      scheme: https ? 'https' : 'http',
      host: host,
      port: port,
    ).toString();
  }

  static String _formatHostPort(String host, int port) {
    return host.contains(':') ? '[$host]:$port' : '$host:$port';
  }

  Future<void> refreshAll({bool showIndicator = false}) =>
      AppLogger.instance.trace('openclash.refreshAll', () async {
        if (_disposed) return;
        if (showIndicator) _pushBusy(true);
        try {
          if (isPlugin) {
            if (!_current) return;
            // Only the three proxy plugins are relevant here. A full Apps
            // refresh also interrogates SSH, packages, shares and accelerators.
            if (!store.loggedIn || store.autoConnecting) return;
            final pluginEpoch = ++_uciEpoch;
            try {
              final refreshed = await store.refreshProxyPlugins();
              if (!_current || pluginEpoch != _uciEpoch) return;
              if (!refreshed) {
                await _disconnectMihomo(clearError: false);
                if (_current) {
                  mihomoError = tr('无法确认服务归属');
                  _bumpStatus();
                }
                return;
              }
              await _connectPlugin();
            } catch (error) {
              if (!_current || pluginEpoch != _uciEpoch) return;
              AppLogger.instance.failure('plugins.refresh', error);
              await _disconnectMihomo(clearError: false);
              if (_current) {
                mihomoError = tr('无法确认服务归属');
                _bumpStatus();
              }
            }
            return;
          }
          await refreshUciConfig();
          if (!_current || entry.value != ManagementEntry.ready) return;
          if (uci.running || endpointOverride.hasOverride) {
            await connectMihomo(forceReconnect: false);
          } else {
            await _disconnectMihomo(clearError: true);
          }
        } finally {
          if (showIndicator) _pushBusy(false);
        }
      });

  Future<void> refreshUciConfig() =>
      AppLogger.instance.trace('openclash.refreshUciConfig', () async {
        if (isPlugin || !_current) return;
        final gen = _boundSessionGen;
        final fetch = ++_uciEpoch;
        final client = store.client;
        if (store.sessionGen != gen) return;
        loadingUci = true;
        uciError = null;
        _bumpStatus();
        try {
          final atEntry = entry.value == ManagementEntry.verifying;
          Future<OpenClashUciConfig> Function()? inventory;
          loadingConfigInventory = atEntry;
          final rows = await client
              .fetchInitRows(const {'openclash'})
              .catchError((_) => const <RouterService>[]);
          if (!_current || fetch != _uciEpoch) return;
          if (rows.isNotEmpty &&
              store.services.any((s) => s.name == 'openclash')) {
            store.services = [
              for (final current in store.services)
                if (current.name == 'openclash') rows.first else current,
            ];
          }
          final next = await client.fetchOpenClashUciConfig(
            cachedServices: rows,
            onDeferredInventory: atEntry
                ? (pending) => inventory = pending
                : null,
          );
          if (!_current || fetch != _uciEpoch) return;
          if (entry.value != ManagementEntry.ready) {
            if (entry.value == ManagementEntry.denied ||
                !canShowManagementShell(store) ||
                !next.installed ||
                !next.statusKnown ||
                next.owner != _entryOwner ||
                store.openClash.owner != _entryOwner) {
              AppLogger.instance.event('openclash.entryDenied', {
                'routeCurrent': _current,
                'shell': canShowManagementShell(store),
                'installed': next.installed,
                'known': next.statusKnown,
                'hadOwner': _entryOwner != null,
                'freshOwner': next.owner != null,
                'sameAtTap': next.owner == _entryOwner,
                'sameInStore': store.openClash.owner == _entryOwner,
              });
              entry.value = ManagementEntry.denied;
              unawaited(store.refreshApps());
              return;
            }
            entry.value = ManagementEntry.ready;
          }
          if (next.releaseBranch != uci.releaseBranch ||
              next.smartEnable != uci.smartEnable) {
            latestPluginVersion = null;
            latestCoreVersion = null;
            lastUpdateCheckedAt = null;
          }
          if (!_current) return;
          if (!next.running ||
              next.owner != uci.owner ||
              next.cnPort != uci.cnPort ||
              next.dashboardPassword != uci.dashboardPassword) {
            await _disconnectMihomo();
            if (!_current) return;
          }
          if (!_current || fetch != _uciEpoch) return;
          uci = next;
          if (_disposed || store.isDisposed || store.sessionGen != gen) return;
          // Keep store's summary synced for Home / Apps cards.
          store.openClash = OpenClashSummary(
            installed: uci.installed,
            owner: uci.owner,
            statusKnown: uci.statusKnown,
            running: uci.running,
            enabled: uci.enabled,
            enMode: uci.enMode,
            operationMode: uci.operationMode,
            dashboardPort: uci.cnPort.toString(),
            dashboardPassword: uci.dashboardPassword,
            metaCore: uci.enableMetaCore,
            configPath: uci.configPath,
            coreVersion:
                version?.version ??
                (store.openClash.owner == uci.owner
                    ? store.openClash.coreVersion
                    : null),
            pluginVersion: uci.pluginVersion ?? store.openClash.pluginVersion,
          );
          store.notifyAppsUpdated();
          final remaining = inventory;
          if (remaining != null) {
            unawaited(() async {
              try {
                final full = await remaining();
                if (!serviceCurrent ||
                    fetch != _uciEpoch ||
                    !identical(uci, next))
                  return;
                uci = full; // Only the file list and installed version differ.
                if (full.pluginVersion != null &&
                    store.openClash.pluginVersion != full.pluginVersion) {
                  store.openClash = store.openClash.copyWith(
                    pluginVersion: full.pluginVersion,
                  );
                  store.notifyAppsUpdated();
                }
              } catch (e) {
                AppLogger.instance.failure('openclash.inventory', e);
              } finally {
                if (_current && fetch == _uciEpoch) {
                  loadingConfigInventory = false;
                  _bumpStatus();
                }
              }
            }());
          }
        } catch (e) {
          if (!_current || fetch != _uciEpoch) return;
          if (entry.value == ManagementEntry.verifying) {
            AppLogger.instance.event('openclash.entryError', {
              'type': e.runtimeType.toString(),
            });
            entry.value = ManagementEntry.denied;
          }
          uci = const OpenClashUciConfig(statusKnown: false);
          await _disconnectMihomo();
          if (!_disposed) uciError = e.toString();
        } finally {
          if (fetch == _uciEpoch) loadingUci = false;
          _bumpStatus();
        }
      });

  Future<void> connectMihomo({
    bool forceReconnect = false,
    bool forceSshTunnel = false,
  }) => AppLogger.instance.trace('openclash.connectMihomo', () async {
    if (!_current || connectingMihomo) return;
    if (isPlugin) return _connectPlugin();
    _tunnelReconnect?.cancel();
    _tunnelReconnect = null;
    connectingMihomo = true;
    mihomoError = null;
    _bumpStatus();

    final target = resolveTargetEndpoint();
    final wantTunnel = forceSshTunnel || endpointOverride.preferSshTunnel;
    if (!_boundRouter.isDemo && target.https) {
      mihomoError = tr('尚未验证 TLS 控制器的独立证书，不会发送密钥');
      await _disconnectMihomo(clearError: false);
      return;
    }
    if (!_boundRouter.isDemo &&
        (!_targetMatches(target.host, wantTunnel) || uci.owner == null)) {
      mihomoError =
          InternetAddress.tryParse(target.host) == null ||
              InternetAddress.tryParse(Uri.parse(_boundBase).host) == null
          ? tr('域名登录的控制器地址尚未绑定到已验证的路由器会话；请使用路由器 IP 登录')
          : tr('无法确认 OpenClash 控制器归属');
      await _disconnectMihomo(clearError: false);
      return;
    }
    final directUrl = _formatEndpointUrl(
      https: target.https,
      host: target.host,
      port: target.port,
    );
    final tunnelDead =
        usingSshTunnel && (_sshTunnel == null || _sshTunnel!.isClosed);

    if (forceReconnect ||
        _mihomo == null ||
        _mihomo!.isClosed ||
        wantTunnel != usingSshTunnel ||
        tunnelDead) {
      final epoch = _connectionEpoch + 1;
      await _disconnectMihomo(clearError: false, connecting: true);
      if (!_current || epoch != _connectionEpoch) return;

      try {
        String effectiveUrl = directUrl;
        final isDemo = store.activeDemoBackend != null;
        if (isDemo) {
          usingSshTunnel = false;
          resolvedEndpointLabel = tr("测试模拟内核 · {0}", [target.port]);
        } else if (wantTunnel) {
          await _verifyTunnelTarget(target.host, target.port);
          if (epoch != _connectionEpoch) return;
          final profile = store.activeProfile;
          if (profile == null) {
            throw MihomoException(tr("未找到当前路由器配置，无法建立 SSH 隧道"));
          }
          SshLocalTunnel? created;
          created = await store.sshService.openLocalTunnel(
            profile,
            remoteHost: '127.0.0.1',
            remotePort: target.port,
            onClosed: () {
              final t = created;
              if (t != null) _handleTunnelClosed(t);
            },
          );
          if (!_current || epoch != _connectionEpoch) {
            await created.close();
            return;
          }
          _sshTunnel = created;
          _tunnelReconnectAttempts = 0;
          usingSshTunnel = true;
          effectiveUrl = 'http://127.0.0.1:${created.localPort}';
          resolvedEndpointLabel = tr("SSH 隧道 → 127.0.0.1:{0}", [target.port]);
        } else {
          usingSshTunnel = false;
          resolvedEndpointLabel = _formatHostPort(target.host, target.port);
        }
        if (!_current) throw const MihomoException('路由器已切换');
        _mihomo = _clientFactory(effectiveUrl, target.secret);
        await _guard(
          _mihomo!,
          target.host,
          target.port,
          _sshTunnel,
          watch: true,
        );
        if (!_current || epoch != _connectionEpoch) return;
      } catch (e) {
        if (!_current || epoch != _connectionEpoch) return;
        mihomoError = e.toString();
        await _disconnectMihomo(clearError: false);
        return;
      }
    }

    final client = _mihomo;
    if (client != null && _live(client)) await _loadPanel(client);
  });

  Future<void> _connectPlugin() async {
    if (!_current || connectingMihomo) return;
    final selected = plugin;
    if (selected == null || !selected.hasController) {
      await _disconnectMihomo();
      if (_current &&
          selected?.running == true &&
          selected!.message.isNotEmpty) {
        mihomoError = tr(selected.message);
        _bumpStatus();
      }
      return;
    }
    final epoch = _connectionEpoch + 1;
    // All credentials, sockets and metrics belong to exactly one verified
    // process/config/listener combination. Invalidate them before reconnecting.
    await _disconnectMihomo(connecting: true);
    if (!_current || _connectionEpoch != epoch) return;
    _clientPlugin = selected;
    bool current() => _connectionEpoch == epoch && pluginCurrent;
    if (!_current || _connectionEpoch != epoch) return;
    try {
      final endpoint = selected.controller;
      if (!current() || endpoint == null) {
        throw const MihomoException('无法确认服务归属');
      }
      final demo = _boundRouter.demoBackend;
      final MihomoClient client;
      if (demo != null) {
        client = demo.createPluginClient(selected.id);
      } else {
        final secret = await _boundRouter.pluginControllerSecret(
          selected,
          current,
        );
        if (!current()) throw const MihomoException('无法确认服务归属');
        client = _clientFactory(endpoint.toString(), secret);
      }
      if (!current()) {
        client.close();
        return;
      }
      _mihomo = client;
      if (demo == null) {
        bool matches() =>
            current() && _live(client) && client.baseUri == endpoint;
        Future<void> check() async {
          try {
            await _boundRouter.checkPluginController(selected, matches);
          } catch (_) {
            if (identical(_mihomo, client) && _connectionEpoch == epoch) {
              mihomoError = tr('无法确认服务归属');
              await _disconnectMihomo(clearError: false);
              if (_current) unawaited(store.refreshApps());
            }
            throw const MihomoException('无法确认服务归属');
          }
        }

        // No requests, even reads, until the current root+argv+config+socket
        // owner has been verified. Recheck before every subsequent operation.
        await _authorizeController(client, check, watch: true);
        if (!matches()) return;
      }
      resolvedEndpointLabel = _formatHostPort(endpoint.host, endpoint.port);
      await _loadPanel(client);
    } catch (error) {
      if (!_current || epoch != _connectionEpoch) return;
      mihomoError = error is UbusException
          ? tr(error.message)
          : error is MihomoException
          ? tr(error.message)
          : tr('服务状态已变化或无操作权限，请刷新');
      await _disconnectMihomo(clearError: false);
      if (_current) unawaited(store.refreshApps());
    }
  }

  Future<void> _loadPanel(MihomoClient client) async {
    try {
      final results = await Future.wait<dynamic>([
        client.getVersion(),
        client.getConfigs(),
      ]);
      if (!_live(client)) return;
      version = results[0] as MihomoVersion;
      configs = results[1] as MihomoConfigs;
      if (!isPlugin) {
        store.openClash = store.openClash.copyWith(
          coreVersion: version?.version,
          pluginVersion: uci.pluginVersion ?? store.openClash.pluginVersion,
        );
        store.notifyAppsUpdated();
      }
      if (!_live(client)) return;
      mihomoConnected = true;
      mihomoError = null;
      connectingMihomo = false;
      _bumpStatus();

      // These subscriptions only start after verified metadata, but do not
      // wait for the entire ruleset, a full connections list or a silent
      // streaming HTTP /memory response before showing live traffic.
      _syncWebSocketsForActiveTab();
      _memoryFallbackTimer?.cancel();
      if (memory.inuse <= 0) {
        _memoryFallbackTimer = Timer(const Duration(milliseconds: 1100), () {
          if (_live(client) && !_appPaused && memory.inuse <= 0) {
            unawaited(_fetchOneShotMemoryFallback());
          }
        });
      }

      await Future.wait<void>([
        refreshProxies(),
        _fetchOneShotConnectionsSummary(),
        if (_activeTab == 3 || !rulesLoaded) refreshRules(silent: true),
      ]);
    } catch (e) {
      if (!_live(client)) return;
      mihomoError = e.toString();
      await _disconnectMihomo(clearError: false);
    }
  }

  /// Tests a candidate Mihomo endpoint configuration without disturbing the live panel.
  Future<({bool ok, String message, int latencyMs})> testEndpoint(
    OpenClashEndpointOverride candidate,
  ) => AppLogger.instance.trace('openclash.testEndpoint', () async {
    if (isPlugin) return (ok: false, message: tr('无法确认服务归属'), latencyMs: 0);
    final target = resolveTargetEndpoint(candidate);
    if (!_boundRouter.isDemo && target.https) {
      return (ok: false, message: tr('尚未验证 TLS 控制器的独立证书，不会发送密钥'), latencyMs: 0);
    }
    if (!_boundRouter.isDemo &&
        (InternetAddress.tryParse(target.host) == null ||
            InternetAddress.tryParse(Uri.parse(_boundBase).host) == null)) {
      return (
        ok: false,
        message: tr('域名登录的控制器地址尚未绑定到已验证的路由器会话；请使用路由器 IP 登录'),
        latencyMs: 0,
      );
    }
    if (!_current ||
        (!_boundRouter.isDemo &&
            (!_targetMatches(target.host, candidate.preferSshTunnel) ||
                uci.owner == null))) {
      return (ok: false, message: tr('无法确认 OpenClash 控制器归属'), latencyMs: 0);
    }
    final sw = Stopwatch()..start();
    SshLocalTunnel? tunnel;
    MihomoClient? probe;
    try {
      String url;
      if (store.activeDemoBackend != null) {
        url = _formatEndpointUrl(
          https: false,
          host: 'demo.mywrt.local',
          port: target.port,
        );
      } else if (candidate.preferSshTunnel) {
        await _verifyTunnelTarget(target.host, target.port);
        final profile = store.activeProfile;
        if (profile == null) {
          return (ok: false, message: tr("缺少路由器 SSH 配置"), latencyMs: 0);
        }
        tunnel = await store.sshService.openLocalTunnel(
          profile,
          remoteHost: '127.0.0.1',
          remotePort: target.port,
        );
        url = 'http://127.0.0.1:${tunnel.localPort}';
      } else {
        url = _formatEndpointUrl(
          https: target.https,
          host: target.host,
          port: target.port,
        );
      }
      if (!_current) throw const MihomoException('路由器已切换');
      probe = _clientFactory(url, target.secret);
      await _guard(probe, target.host, target.port, tunnel);
      final ver = await probe.getVersion();
      sw.stop();
      final via = candidate.preferSshTunnel
          ? tr("SSH 隧道")
          : _formatHostPort(target.host, target.port);
      return (
        ok: true,
        message: tr("连接成功 ({0}) · {1} · {2}ms", [
          via,
          ver.version,
          sw.elapsedMilliseconds,
        ]),
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      return (
        ok: false,
        message: e.toString(),
        latencyMs: sw.elapsedMilliseconds,
      );
    } finally {
      probe?.close();
      await tunnel?.close();
    }
  });

  void _handleTunnelClosed(SshLocalTunnel closedTunnel) {
    if (_disposed || !identical(_sshTunnel, closedTunnel)) return;
    unawaited(_disconnectMihomo(clearError: false));
    mihomoError = tr("SSH 隧道已断开，正在尝试重连…");
    _bumpStatus();
    if (!_appPaused && _tunnelReconnectAttempts < 4) {
      final delaySec = 2 * (1 << _tunnelReconnectAttempts);
      _tunnelReconnectAttempts++;
      _tunnelReconnect?.cancel();
      _tunnelReconnect = Timer(Duration(seconds: delaySec), () {
        if (!_disposed && !_appPaused && !mihomoConnected) {
          unawaited(connectMihomo(forceReconnect: true, forceSshTunnel: true));
        }
      });
    }
  }

  Future<void> _disconnectMihomo({
    bool clearError = true,
    bool connecting = false,
  }) => AppLogger.instance.trace('openclash.disconnectMihomo', () async {
    _connectionEpoch++;
    connectingMihomo = connecting;
    _ownerWatch?.cancel();
    _memoryFallbackTimer?.cancel();
    _tunnelReconnect?.cancel();
    _tunnelReconnect = null;
    _stopAllSockets();
    _mihomo?.close();
    _mihomo = null;
    _clientPlugin = null;
    final oldTunnel = _sshTunnel;
    _sshTunnel = null;
    mihomoConnected = false;
    version = null;
    configs = const MihomoConfigs();
    _modePending = false;
    resolvedEndpointLabel = '';
    proxies = const {};
    proxyProviders = const [];
    _nodeProviders.clear();
    _rootProxyNames.clear();
    selectedGroupName = null;
    for (final value in _delayNotifiers.values) {
      value.value = null;
    }
    testingNodes.value = const {};
    testingGroups.value = const {};
    activeConnections = const [];
    closedConnections.clear();
    _prevActiveConnMap = const {};
    rules = const [];
    ruleProviders = const [];
    rulesLoaded = false;
    rulesUnreported = false;
    coreLogs.clear();
    trafficHistory.clear();
    latestTraffic = null;
    memory = const MihomoMemorySample();
    downloadTotal = uploadTotal = activeConnectionCount = 0;
    _bumpProxies();
    _bumpConnections();
    _bumpRules();
    _bumpLogs();
    _bumpTelemetry();
    usingSshTunnel = false;
    mihomoConnected = false;
    if (clearError) mihomoError = null;
    _bumpStatus();
    await oldTunnel?.close();
  });

  // ==================== Lazy Per-Tab WebSocket Lifecycle ====================

  void setActiveTab(int index) {
    AppLogger.instance.event('openclash.setActiveTab', {
      'from': _activeTab,
      'to': index,
    });
    if (_disposed || _activeTab == index) return;
    _activeTab = index;
    _syncWebSocketsForActiveTab();
    if (index == 1 && proxies.isEmpty && mihomoConnected) {
      unawaited(refreshProxies());
    } else if (index == 3 && !rulesLoaded && mihomoConnected) {
      unawaited(refreshRules());
    } else if (index == 4 && logSourceIndex == 1 && openClashRunLog.isEmpty) {
      unawaited(refreshOpenClashRunLog());
    }
  }

  void setLogsPageActive(bool active) {
    AppLogger.instance.event('openclash.setLogsPageActive');
    if (_disposed || _logsPageOpen == active) return;
    _logsPageOpen = active;
    _syncWebSocketsForActiveTab();
    if (active && logSourceIndex == 1 && openClashRunLog.isEmpty) {
      unawaited(refreshOpenClashRunLog());
    }
  }

  void setAppPaused(bool paused) {
    AppLogger.instance.event('openclash.setAppPaused');
    if (_disposed || _appPaused == paused) return;
    _appPaused = paused;
    if (paused) {
      _stopAllSockets();
    } else {
      _syncWebSocketsForActiveTab();
    }
  }

  void _syncWebSocketsForActiveTab() {
    if (_disposed || _appPaused || !mihomoConnected || _mihomo == null) {
      _stopAllSockets();
      return;
    }

    // Tab 0 (Overview): lightweight /traffic & /memory WS
    if (_activeTab == 0) {
      _startTrafficSocket();
      _startMemorySocket();
    } else {
      _stopTrafficSocket();
      _stopMemorySocket();
    }

    // Tab 2 (Connections): /connections WS only while viewing Connections tab
    if (_activeTab == 2 && !connectionsPaused) {
      _startConnectionsSocket();
    } else {
      _stopConnectionsSocket();
    }

    // Logs page (pushed from top-right menu): /logs WS only while open
    if ((_logsPageOpen || _activeTab == 4) &&
        logSourceIndex == 0 &&
        !logsPaused) {
      _startLogsSocket();
    } else {
      _stopLogsSocket();
    }
  }

  void _stopAllSockets() {
    _stopTrafficSocket();
    _stopMemorySocket();
    _stopConnectionsSocket();
    _stopLogsSocket();
  }

  void _startTrafficSocket() {
    if (_trafficWs != null ||
        _trafficSub != null ||
        _trafficConnecting ||
        _mihomo == null) {
      return;
    }
    _trafficReconnect?.cancel();
    unawaited(_connectTrafficSocket());
  }

  Future<void> _connectTrafficSocket() => AppLogger.instance.trace(
    'openclash.connectTrafficSocket',
    () async {
      final client = _mihomo;
      if (_disposed ||
          client == null ||
          client.isClosed ||
          _activeTab != 0 ||
          _appPaused) {
        return;
      }
      final gen = ++_trafficGen;
      _trafficConnecting = true;
      try {
        final ws = await client.connectTrafficSocket();
        if (_disposed ||
            gen != _trafficGen ||
            !identical(client, _mihomo) ||
            _activeTab != 0 ||
            _appPaused) {
          unawaited(ws.close());
          return;
        }
        _trafficWs = ws;
        _trafficSub = ws.listen(
          (raw) {
            if (_disposed || gen != _trafficGen) return;
            try {
              final sample = MihomoTrafficSample.fromJson(
                asMap(jsonDecode(raw.toString())),
              );
              if (AppLogger.instance.active)
                AppLogger.instance.event('ws.traffic.frame', {
                  'up': sample.up,
                  'down': sample.down,
                  'upTotal': sample.upTotal,
                  'downTotal': sample.downTotal,
                });
              latestTraffic = sample;
              if (sample.upTotal > 0) uploadTotal = sample.upTotal;
              if (sample.downTotal > 0) downloadTotal = sample.downTotal;
              trafficHistory.add(sample);
              if (trafficHistory.length > maxTrafficPoints) {
                trafficHistory.removeAt(0);
              }
              _bumpTelemetry();
            } catch (e) {
              AppLogger.instance.failure('ws.traffic.decode', e);
            }
          },
          onError: (Object error) {
            AppLogger.instance.failure('ws.traffic.error', error);
            if (gen == _trafficGen) _scheduleTrafficReconnect();
          },
          onDone: () {
            AppLogger.instance.event('ws.traffic.done', {'code': ws.closeCode});
            if (gen == _trafficGen) _scheduleTrafficReconnect();
          },
          cancelOnError: true,
        );
      } catch (_) {
        if (gen == _trafficGen) _scheduleTrafficReconnect();
      } finally {
        if (gen == _trafficGen) _trafficConnecting = false;
      }
    },
  );

  void _scheduleTrafficReconnect() {
    AppLogger.instance.event('openclash.scheduleTrafficReconnect');
    _stopTrafficSocket();
    if (_disposed || _appPaused || !mihomoConnected || _activeTab != 0) return;
    if (usingSshTunnel && (_sshTunnel == null || _sshTunnel!.isClosed)) return;
    _trafficReconnect = Timer(const Duration(seconds: 3), _startTrafficSocket);
  }

  void _stopTrafficSocket() {
    _trafficGen++;
    _trafficConnecting = false;
    _trafficReconnect?.cancel();
    _trafficReconnect = null;
    unawaited(_trafficSub?.cancel());
    _trafficSub = null;
    final ws = _trafficWs;
    _trafficWs = null;
    if (ws != null) unawaited(ws.close());
  }

  Future<void> _fetchOneShotMemoryFallback() => AppLogger.instance.trace(
    'openclash.fetchOneShotMemoryFallback',
    () async {
      final client = _mihomo;
      if (_disposed || client == null || client.isClosed) return;
      if (memory.inuse > 0) return;
      final sample = await client.getMemoryOnce();
      if (_live(client) && sample != null && sample.inuse > 0) {
        memory = sample;
        _bumpTelemetry();
      }
    },
  );

  Future<void> checkForUpdates({bool silent = false}) =>
      AppLogger.instance.trace('openclash.checkForUpdates', () async {
        if (isPlugin || _disposed || checkingUpdate) return;
        checkingUpdate = true;
        updateCheckError = null;
        _bumpStatus();
        try {
          if (!silent) await refreshUciConfig();
          if (_disposed || store.sessionGen != _boundSessionGen) return;
          if (uciError != null || !uci.installed) {
            updateCheckError = tr("无法读取路由器的更新通道");
            return;
          }
          final branch = openClashReleaseBranch;
          final smart = isSmartCore;
          final rel = await store.client.fetchOpenClashLatestReleases(
            releaseBranch: branch,
            smartCore: smart,
          );
          if (_disposed ||
              store.sessionGen != _boundSessionGen ||
              branch != openClashReleaseBranch ||
              smart != isSmartCore) {
            return;
          }
          latestPluginVersion = rel.pluginLatest;
          latestCoreVersion = rel.coreLatest;
          lastUpdateCheckedAt = DateTime.now();
          if (rel.pluginLatest == null || rel.coreLatest == null) {
            updateCheckError = tr("未能获取完整的{0}版本信息，请重新检查", [updateChannelLabel]);
          }
        } catch (e) {
          if (!silent) updateCheckError = e.toString();
        } finally {
          checkingUpdate = false;
          _bumpStatus();
        }
      });

  static String? _extractAlphaHash(String raw) {
    final m = RegExp(
      r'alpha-(?:smart-)?g?([0-9a-f]{6,12})',
      caseSensitive: false,
    ).firstMatch(raw);
    return m?.group(1)?.toLowerCase();
  }

  static bool _isRemoteNewer(String? localRaw, String? remoteRaw) {
    final local = (localRaw ?? '').trim();
    final remote = (remoteRaw ?? '').trim();
    if (remote.isEmpty) return false;
    if (local.isEmpty) return false;

    final lAlpha = _extractAlphaHash(local);
    final rAlpha = _extractAlphaHash(remote);
    if (lAlpha != null) {
      // Never flag a stable semver release as newer than an Alpha channel core.
      if (rAlpha == null) return false;
      if (lAlpha == rAlpha ||
          lAlpha.startsWith(rAlpha) ||
          rAlpha.startsWith(lAlpha)) {
        return false;
      }
      return true;
    }

    final lParts = _extractVersionNums(local);
    final rParts = _extractVersionNums(remote);
    if (lParts.isEmpty || rParts.isEmpty) {
      return false;
    }
    final maxLen = lParts.length > rParts.length
        ? lParts.length
        : rParts.length;
    for (var i = 0; i < maxLen; i++) {
      final lv = i < lParts.length ? lParts[i] : 0;
      final rv = i < rParts.length ? rParts[i] : 0;
      if (rv != lv) return rv > lv;
    }
    return false;
  }

  static List<int> _extractVersionNums(String raw) {
    final m = RegExp(r'(\d+(?:\.\d+)+)').firstMatch(raw);
    if (m == null) return const [];
    return m
        .group(1)!
        .split('.')
        .map((e) => int.tryParse(e) ?? 0)
        .toList(growable: false);
  }

  void _startMemorySocket() {
    if (_memoryWs != null ||
        _memorySub != null ||
        _memoryConnecting ||
        _mihomo == null) {
      return;
    }
    _memoryReconnect?.cancel();
    unawaited(_connectMemorySocket());
  }

  Future<void> _connectMemorySocket() => AppLogger.instance.trace(
    'openclash.connectMemorySocket',
    () async {
      final client = _mihomo;
      if (_disposed ||
          client == null ||
          client.isClosed ||
          _activeTab != 0 ||
          _appPaused) {
        return;
      }
      final gen = ++_memoryGen;
      _memoryConnecting = true;
      try {
        final ws = await client.connectMemorySocket();
        if (_disposed ||
            gen != _memoryGen ||
            !identical(client, _mihomo) ||
            _activeTab != 0 ||
            _appPaused) {
          unawaited(ws.close());
          return;
        }
        _memoryWs = ws;
        _memorySub = ws.listen(
          (raw) {
            if (_disposed || gen != _memoryGen) return;
            try {
              final m = asMap(jsonDecode(raw.toString()));
              final inuse = asInt(m['inuse'] ?? m['Inuse']) ?? 0;
              final oslimit = asInt(m['oslimit'] ?? m['OSLimit']) ?? 0;
              if (AppLogger.instance.active)
                AppLogger.instance.event('ws.memory.frame', {
                  'inuse': inuse,
                  'limit': oslimit,
                });
              if (inuse > 0) {
                memory = MihomoMemorySample(inuse: inuse, oslimit: oslimit);
                _bumpTelemetry();
              }
            } catch (e) {
              AppLogger.instance.failure('ws.memory.decode', e);
            }
          },
          onError: (Object error) {
            AppLogger.instance.failure('ws.memory.error', error);
            if (gen == _memoryGen) _scheduleMemoryReconnect();
          },
          onDone: () {
            AppLogger.instance.event('ws.memory.done', {'code': ws.closeCode});
            if (gen == _memoryGen) _scheduleMemoryReconnect();
          },
          cancelOnError: true,
        );
      } catch (_) {
        if (gen == _memoryGen) _scheduleMemoryReconnect();
      } finally {
        if (gen == _memoryGen) _memoryConnecting = false;
      }
    },
  );

  void _scheduleMemoryReconnect() {
    AppLogger.instance.event('openclash.scheduleMemoryReconnect');
    _stopMemorySocket();
    if (_disposed || _appPaused || !mihomoConnected || _activeTab != 0) return;
    if (usingSshTunnel && (_sshTunnel == null || _sshTunnel!.isClosed)) return;
    _memoryReconnect = Timer(const Duration(seconds: 4), _startMemorySocket);
  }

  void _stopMemorySocket() {
    _memoryGen++;
    _memoryConnecting = false;
    _memoryReconnect?.cancel();
    _memoryReconnect = null;
    unawaited(_memorySub?.cancel());
    _memorySub = null;
    final ws = _memoryWs;
    _memoryWs = null;
    if (ws != null) unawaited(ws.close());
  }

  void _startConnectionsSocket() {
    if (_connectionsWs != null ||
        _connectionsSub != null ||
        _connectionsConnecting ||
        _mihomo == null) {
      return;
    }
    _connectionsReconnect?.cancel();
    unawaited(_connectConnectionsSocket());
  }

  Future<void> _connectConnectionsSocket() =>
      AppLogger.instance.trace('openclash.connectConnectionsSocket', () async {
        final client = _mihomo;
        if (_disposed ||
            client == null ||
            client.isClosed ||
            _activeTab != 2 ||
            connectionsPaused ||
            _appPaused) {
          return;
        }
        final gen = ++_connectionsGen;
        _connectionsConnecting = true;
        try {
          final ws = await client.connectConnectionsSocket();
          if (_disposed ||
              gen != _connectionsGen ||
              !identical(client, _mihomo) ||
              _activeTab != 2 ||
              connectionsPaused ||
              _appPaused) {
            unawaited(ws.close());
            return;
          }
          _connectionsWs = ws;
          _connectionsSub = ws.listen(
            (raw) {
              if (_disposed || connectionsPaused || gen != _connectionsGen)
                return;
              try {
                final snap = MihomoConnectionsSnapshot.fromJson(
                  asMap(jsonDecode(raw.toString())),
                );
                if (AppLogger.instance.active)
                  AppLogger.instance.event('ws.connections.frame', {
                    'count': snap.connections.length,
                    'upload': snap.uploadTotal,
                    'download': snap.downloadTotal,
                  });
                _applyConnectionsSnapshot(snap);
              } catch (e) {
                AppLogger.instance.failure('ws.connections.decode', e);
              }
            },
            onError: (Object error) {
              AppLogger.instance.failure('ws.connections.error', error);
              if (gen == _connectionsGen) _scheduleConnectionsReconnect();
            },
            onDone: () {
              AppLogger.instance.event('ws.connections.done', {
                'code': ws.closeCode,
              });
              if (gen == _connectionsGen) _scheduleConnectionsReconnect();
            },
            cancelOnError: true,
          );
        } catch (_) {
          if (gen == _connectionsGen) {
            // Fallback: one-shot REST snapshot so UI is not blank while retrying WS.
            unawaited(_fetchOneShotConnectionsSummary());
            _scheduleConnectionsReconnect();
          }
        } finally {
          if (gen == _connectionsGen) _connectionsConnecting = false;
        }
      });

  void _applyConnectionsSnapshot(MihomoConnectionsSnapshot snap) {
    final now = DateTime.now();
    final dtSec = _prevConnTick == null
        ? 1.0
        : (now.difference(_prevConnTick!).inMilliseconds / 1000.0).clamp(
            0.5,
            10.0,
          );
    _prevConnTick = now;

    downloadTotal = snap.downloadTotal;
    uploadTotal = snap.uploadTotal;
    if (snap.memory > 0) {
      memory = MihomoMemorySample(inuse: snap.memory, oslimit: memory.oslimit);
    }

    final nextMap = <String, MihomoConnection>{};
    final withSpeeds = <MihomoConnection>[];
    for (final conn in snap.connections) {
      final prev = _prevActiveConnMap[conn.id];
      final upRate = prev == null
          ? 0.0
          : ((conn.upload - prev.upload).clamp(0, 1 << 50) / dtSec);
      final downRate = prev == null
          ? 0.0
          : ((conn.download - prev.download).clamp(0, 1 << 50) / dtSec);
      final enriched = conn.withSpeed(
        uploadSpeed: upRate,
        downloadSpeed: downRate,
      );
      nextMap[conn.id] = enriched;
      withSpeeds.add(enriched);
    }

    // Archive disappeared connections into closed history (Zashboard behavior).
    if (_prevActiveConnMap.isNotEmpty) {
      for (final entry in _prevActiveConnMap.entries) {
        if (!nextMap.containsKey(entry.key)) {
          closedConnections.insert(0, entry.value.markClosed(now));
        }
      }
      if (closedConnections.length > maxClosedConnections) {
        closedConnections.removeRange(
          maxClosedConnections,
          closedConnections.length,
        );
      }
    }

    _prevActiveConnMap = nextMap;
    activeConnections = withSpeeds;
    activeConnectionCount = withSpeeds.length;
    _bumpConnections();
    _bumpTelemetry();
  }

  Future<void> _fetchOneShotConnectionsSummary() => AppLogger.instance.trace(
    'openclash.fetchOneShotConnectionsSummary',
    () async {
      final client = _mihomo;
      if (_disposed || client == null || client.isClosed) return;
      try {
        final snap = await client.getConnections();
        if (!_live(client)) return;
        _applyConnectionsSnapshot(snap);
      } catch (_) {}
    },
  );

  void _scheduleConnectionsReconnect() {
    AppLogger.instance.event('openclash.scheduleConnectionsReconnect');
    _stopConnectionsSocket();
    if (_disposed ||
        _appPaused ||
        !mihomoConnected ||
        _activeTab != 2 ||
        connectionsPaused) {
      return;
    }
    if (usingSshTunnel && (_sshTunnel == null || _sshTunnel!.isClosed)) return;
    _connectionsReconnect = Timer(
      const Duration(seconds: 3),
      _startConnectionsSocket,
    );
  }

  void _stopConnectionsSocket() {
    _connectionsGen++;
    _connectionsConnecting = false;
    _connectionsReconnect?.cancel();
    _connectionsReconnect = null;
    unawaited(_connectionsSub?.cancel());
    _connectionsSub = null;
    final ws = _connectionsWs;
    _connectionsWs = null;
    if (ws != null) unawaited(ws.close());
  }

  void _startLogsSocket() {
    if (_logsWs != null ||
        _logsSub != null ||
        _logsConnecting ||
        _mihomo == null) {
      return;
    }
    _logsReconnect?.cancel();
    unawaited(_connectLogsSocket());
  }

  Future<void> _connectLogsSocket() =>
      AppLogger.instance.trace('openclash.connectLogsSocket', () async {
        final client = _mihomo;
        if (_disposed ||
            client == null ||
            client.isClosed ||
            (!_logsPageOpen && _activeTab != 4) ||
            logSourceIndex != 0 ||
            logsPaused ||
            _appPaused) {
          return;
        }
        final gen = ++_logsGen;
        _logsConnecting = true;
        try {
          final ws = await client.connectLogsSocket(
            level: logStreamLevel.apiValue,
          );
          if (_disposed ||
              gen != _logsGen ||
              !identical(client, _mihomo) ||
              (!_logsPageOpen && _activeTab != 4) ||
              logSourceIndex != 0 ||
              logsPaused ||
              _appPaused) {
            unawaited(ws.close());
            return;
          }
          _logsWs = ws;
          _logsSub = ws.listen(
            (raw) {
              if (_disposed || logsPaused || gen != _logsGen) return;
              try {
                final entry = MihomoLogEntry.fromJson(
                  _nextLogId++,
                  asMap(jsonDecode(raw.toString())),
                );
                if (AppLogger.instance.active)
                  AppLogger.instance.event('ws.logs.frame', {
                    'level': entry.level.name,
                  });
                coreLogs.insert(0, entry);
                if (coreLogs.length > maxCoreLogs) {
                  coreLogs.removeRange(maxCoreLogs, coreLogs.length);
                }
                _bumpLogs();
              } catch (e) {
                AppLogger.instance.failure('ws.logs.decode', e);
              }
            },
            onError: (Object error) {
              AppLogger.instance.failure('ws.logs.error', error);
              if (gen == _logsGen) _scheduleLogsReconnect();
            },
            onDone: () {
              AppLogger.instance.event('ws.logs.done', {'code': ws.closeCode});
              if (gen == _logsGen) _scheduleLogsReconnect();
            },
            cancelOnError: true,
          );
        } catch (_) {
          if (gen == _logsGen) _scheduleLogsReconnect();
        } finally {
          if (gen == _logsGen) _logsConnecting = false;
        }
      });

  void _scheduleLogsReconnect() {
    AppLogger.instance.event('openclash.scheduleLogsReconnect');
    _stopLogsSocket();
    if (_disposed ||
        _appPaused ||
        !mihomoConnected ||
        (!_logsPageOpen && _activeTab != 4) ||
        logSourceIndex != 0 ||
        logsPaused) {
      return;
    }
    if (usingSshTunnel && (_sshTunnel == null || _sshTunnel!.isClosed)) return;
    _logsReconnect = Timer(const Duration(seconds: 3), _startLogsSocket);
  }

  void _stopLogsSocket() {
    _logsGen++;
    _logsConnecting = false;
    _logsReconnect?.cancel();
    _logsReconnect = null;
    unawaited(_logsSub?.cancel());
    _logsSub = null;
    final ws = _logsWs;
    _logsWs = null;
    if (ws != null) unawaited(ws.close());
  }

  // ==================== Proxies & Providers ====================

  bool isGroupPinned(String name) => _pinnedGroups.contains(name);

  Future<void> toggleGroupPin(String name) =>
      AppLogger.instance.trace('openclash.toggleGroupPin', () async {
        if (AppLogger.instance.active)
          AppLogger.instance.event('openclash.target', {
            'groupRef': AppLogger.instance.alias(name),
          });
        if (_disposed || store.sessionGen != _boundSessionGen) return;
        if (!_pinnedGroups.remove(name)) _pinnedGroups.insert(0, name);
        _bumpProxies();
        await store.prefs.setString(
          'oc_pins_$_profileKey',
          jsonEncode(_pinnedGroups),
        );
      });

  /// Ordered list of strategy groups following Zashboard's `GLOBAL.all` ordering.
  List<MihomoProxyNode> get orderedGroups {
    final result = <MihomoProxyNode>[];
    final seen = <String>{};
    final globalGroup = proxies['GLOBAL'];

    if (configs.normalizedMode == 'global' && globalGroup != null) {
      result.add(globalGroup);
      seen.add('GLOBAL');
    }

    if (globalGroup != null) {
      for (final name in globalGroup.all) {
        final node = proxies[name];
        if (node == null || !node.isGroup) continue;
        if (node.hidden && !showHiddenGroups) continue;
        if (seen.add(name)) result.add(node);
      }
    }

    for (final node in proxies.values) {
      if (!node.isGroup || node.name == 'GLOBAL') continue;
      if (node.hidden && !showHiddenGroups) continue;
      if (seen.add(node.name)) result.add(node);
    }

    if (globalGroup != null &&
        !seen.contains('GLOBAL') &&
        (showHiddenGroups || result.isEmpty)) {
      result.add(globalGroup);
    }
    if (_pinnedGroups.isNotEmpty) {
      final remaining = {for (final group in result) group.name: group};
      return [
        for (final name in _pinnedGroups) ?remaining.remove(name),
        ...remaining.values,
      ];
    }
    return result;
  }

  int get leafProxyCount {
    var count = 0;
    for (final p in proxies.values) {
      if (!p.isGroup && !p.isBuiltin) count++;
    }
    return count;
  }

  /// Resolves nested group selections into the full routing chain (e.g.
  /// `['PROXY', '自动选择', '香港 01']`), matching Zashboard's chain indicator.
  List<String> resolveGroupChain(String groupName) {
    final chain = <String>[];
    final visited = <String>{};
    String? current = groupName;
    while (current != null && current.isNotEmpty && visited.add(current)) {
      chain.add(current);
      final node = proxies[current];
      if (node == null || !node.isGroup || node.now.isEmpty) break;
      current = node.now;
    }
    return chain;
  }

  /// Returns filtered & sorted children of [group] for the Proxies UI.
  List<MihomoProxyNode> childrenForGroup(
    MihomoProxyNode group, {
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    final list = <MihomoProxyNode>[];
    for (final name in group.all) {
      final node =
          proxies[name] ?? MihomoProxyNode(name: name, type: 'Unknown');
      if (q.isNotEmpty &&
          !node.name.toLowerCase().contains(q) &&
          !node.type.toLowerCase().contains(q)) {
        continue;
      }
      if (hideUnavailableProxies && !node.isGroup && !node.isBuiltin) {
        final d = _delayNotifiers[name]?.value ?? node.latestDelay;
        if (d != null && d <= 0) continue;
      }
      list.add(node);
    }

    int effectiveDelay(MihomoProxyNode n) {
      final d = _delayNotifiers[n.name]?.value ?? n.latestDelay;
      if (d == null) return 999998;
      if (d <= 0) return 999999;
      return d;
    }

    switch (proxySortMode) {
      case ProxySortMode.defaultOrder:
        break;
      case ProxySortMode.delayAsc:
        list.sort((a, b) {
          final cmp = effectiveDelay(a).compareTo(effectiveDelay(b));
          return cmp != 0 ? cmp : a.name.compareTo(b.name);
        });
      case ProxySortMode.delayDesc:
        list.sort((a, b) {
          final da = effectiveDelay(a);
          final db = effectiveDelay(b);
          final aTimeout = da >= 999998;
          final bTimeout = db >= 999998;
          if (aTimeout != bTimeout) return aTimeout ? 1 : -1;
          return db.compareTo(da);
        });
      case ProxySortMode.nameAsc:
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case ProxySortMode.nameDesc:
        list.sort(
          (a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()),
        );
    }
    return list;
  }

  void selectGroupTab(String groupName) {
    AppLogger.instance.event('openclash.selectGroupTab', {
      'groupRef': AppLogger.instance.alias(groupName),
    });
    if (selectedGroupName == groupName) return;
    selectedGroupName = groupName;
    _bumpProxies();
  }

  void _ensureSelectedGroupValid() {
    final groups = orderedGroups;
    if (groups.isEmpty) {
      selectedGroupName = null;
      return;
    }
    if (selectedGroupName == null ||
        !groups.any((g) => g.name == selectedGroupName)) {
      selectedGroupName = groups.first.name;
    }
  }

  Future<void> refreshProxies({
    bool showIndicator = false,
  }) => AppLogger.instance.trace('openclash.refreshProxies', () async {
    final client = _mihomo;
    if (_disposed || client == null || client.isClosed) return;
    loadingProxies = true;
    if (showIndicator) _pushBusy(true);
    _bumpProxies();
    try {
      final res = await Future.wait<dynamic>([
        client.getProxies(),
        client.getProxyProviders().catchError(
          (_) => const <MihomoProxyProvider>[],
        ),
      ]);
      if (!_live(client)) return;
      final nextProxies = res[0] as Map<String, MihomoProxyNode>;
      final nextProviders = res[1] as List<MihomoProxyProvider>;

      // Index all proxy-provider nodes first so Mihomo v1.19.29+ / alpha
      // provider-only nodes (excluded from GET /proxies) still appear with
      // full protocol metadata, history latency, and provider routing.
      final providerNamesByNode = <String, List<String>>{};
      final providerNodeByName = <String, MihomoProxyNode>{};
      for (final prov in nextProviders) {
        for (final p in prov.proxies) {
          if (p.name.isEmpty) continue;
          final list = providerNamesByNode.putIfAbsent(
            p.name,
            () => <String>[],
          );
          if (!list.contains(prov.name)) list.add(prov.name);
          providerNodeByName.putIfAbsent(p.name, () => p);
        }
      }
      final merged = <String, MihomoProxyNode>{};
      nextProxies.forEach((k, node) {
        final provList = providerNamesByNode[k];
        final provNode = providerNodeByName[k];
        var updated = (provList != null && provList.isNotEmpty)
            ? node.copyWith(providerName: provList.first)
            : node;
        if (updated.latestDelay == null && provNode?.latestDelay != null) {
          updated = updated.copyWith(latestDelay: provNode!.latestDelay);
        }
        merged[k] = updated;
        if (updated.latestDelay != null) {
          _syncDelayNotifier(k, updated.latestDelay);
        }
      });
      providerNodeByName.forEach((k, provNode) {
        if (merged.containsKey(k)) return;
        merged[k] = provNode;
        if (provNode.latestDelay != null) {
          _syncDelayNotifier(k, provNode.latestDelay);
        }
      });

      _rootProxyNames
        ..clear()
        ..addAll(nextProxies.keys);
      _nodeProviders
        ..clear()
        ..addAll(providerNamesByNode);
      proxies = merged;
      proxyProviders = nextProviders;
      // Prune delay notifiers for removed proxy nodes that have no listeners.
      final staleKeys = _delayNotifiers.entries
          .where((e) => !merged.containsKey(e.key) && !e.value.isObserved)
          .map((e) => e.key)
          .toList();
      for (final k in staleKeys) {
        _delayNotifiers.remove(k)?.dispose();
      }
      _ensureSelectedGroupValid();
    } catch (e) {
      mihomoError = e.toString();
      _bumpStatus();
    } finally {
      loadingProxies = false;
      if (showIndicator) _pushBusy(false);
      _bumpProxies();
    }
  });

  Future<ActionResult> selectProxy(String groupName, String proxyName) =>
      AppLogger.instance.trace('openclash.selectProxy', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        if (AppLogger.instance.active)
          AppLogger.instance.event('openclash.target', {
            'groupRef': AppLogger.instance.alias(groupName),
            'proxyRef': AppLogger.instance.alias(proxyName),
          });
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        final prevGroup = proxies[groupName];
        if (isMomo &&
            (prevGroup == null ||
                !canSelectProxyGroup(prevGroup) ||
                !prevGroup.all.contains(proxyName))) {
          return (ok: false, message: tr('内核不支持此操作'));
        }
        if (prevGroup != null && !isMomo) {
          final updated = Map<String, MihomoProxyNode>.of(proxies);
          updated[groupName] = prevGroup.copyWith(now: proxyName);
          proxies = updated;
          _bumpProxies();
        }
        try {
          await client.selectProxy(groupName, proxyName);
          if (!_live(client)) return (ok: false, message: tr('路由器已切换'));
          if (isMomo) {
            // A 2xx response alone does not prove this core changed its
            // selector. Use a fresh authenticated read, not optimistic state.
            final actual = (await client.getProxies())[groupName];
            if (!_live(client)) return (ok: false, message: tr('路由器已切换'));
            if (actual != null) {
              proxies = {...proxies, groupName: actual};
              _bumpProxies();
            }
            if (actual?.now != proxyName) {
              unawaited(refreshProxies());
              return (ok: false, message: tr('内核未应用所选节点'));
            }
          }
          unawaited(refreshProxies());
          if (store.activeDemoBackend != null) {
            unawaited(store.refreshProxyOutboundIp(force: true));
          }
          return (
            ok: true,
            message: tr("{0} 已切换为 {1}", [groupName, proxyName]),
          );
        } catch (e) {
          if (prevGroup != null && _live(client)) {
            final reverted = Map<String, MihomoProxyNode>.of(proxies);
            reverted[groupName] = prevGroup;
            proxies = reverted;
            _bumpProxies();
          }
          return (ok: false, message: tr("切换节点失败：{0}", [e]));
        }
      });

  Future<ActionResult> unfixGroup(String groupName) =>
      AppLogger.instance.trace('openclash.unfixGroup', () async {
        if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        try {
          await client.unfixProxyGroup(groupName);
          await refreshProxies();
          return (ok: true, message: tr("已取消固定 {0}，恢复自动优选", [groupName]));
        } catch (e) {
          return (ok: false, message: tr("取消固定失败：{0}", [e]));
        }
      });

  static bool _isRouteMismatch(MihomoException e) =>
      e.statusCode == 404 || e.statusCode == 405 || e.statusCode == 501;

  List<String> _providersForNode(String proxyName) {
    final result = <String>[];
    final tracked = _nodeProviders[proxyName];
    if (tracked != null) {
      for (final p in tracked) {
        if (p.isNotEmpty && !result.contains(p)) result.add(p);
      }
    }
    final fromNode = proxies[proxyName]?.providerName;
    if (fromNode != null && fromNode.isNotEmpty && !result.contains(fromNode)) {
      result.add(fromNode);
    }
    if (result.isEmpty) {
      for (final prov in proxyProviders) {
        if (prov.proxies.any((p) => p.name == proxyName) &&
            !result.contains(prov.name)) {
          result.add(prov.name);
        }
      }
    }
    return result;
  }

  Future<int> _queryProxyDelay(
    MihomoClient client,
    String proxyName, {
    required String testUrl,
    required int timeoutMs,
    Set<String>? visited,
  }) => AppLogger.instance.trace('openclash.queryProxyDelay', () async {
    final seen = visited ?? <String>{};
    if (!seen.add(proxyName)) return 0;

    final node = proxies[proxyName];
    var providers = _providersForNode(proxyName);
    final inRoot = _rootProxyNames.contains(proxyName);

    Future<int?> tryProviders(List<String> list) async {
      MihomoException? lastRouteErr;
      for (final provName in list) {
        try {
          return await client.testProviderProxyDelay(
            provName,
            proxyName,
            testUrl: testUrl,
            timeoutMs: timeoutMs,
          );
        } on MihomoException catch (e) {
          if (_isRouteMismatch(e)) {
            lastRouteErr = e;
            continue;
          }
          rethrow;
        }
      }
      if (lastRouteErr != null) throw lastRouteErr;
      return null;
    }

    // Provider-only nodes (Mihomo v1.19.29+ / alpha) must be queried via
    // `/providers/proxies/{provider}/{proxy}/healthcheck` to avoid instant 404s.
    if (providers.isNotEmpty && !inRoot) {
      try {
        final provDelay = await tryProviders(providers);
        if (provDelay != null) return provDelay;
      } on MihomoException catch (e) {
        if (!_isRouteMismatch(e)) rethrow;
        return client.testProxyDelay(
          proxyName,
          testUrl: testUrl,
          timeoutMs: timeoutMs,
        );
      }
    }

    try {
      return await client.testProxyDelay(
        proxyName,
        testUrl: testUrl,
        timeoutMs: timeoutMs,
      );
    } on MihomoException catch (e) {
      if (!_isRouteMismatch(e)) rethrow;

      // If providers were empty earlier (e.g. transient load race), try fetching once.
      if (providers.isEmpty && proxyProviders.isEmpty) {
        final fresh = await client.getProxyProviders().catchError(
          (_) => const <MihomoProxyProvider>[],
        );
        if (_live(client) && fresh.isNotEmpty) {
          proxyProviders = fresh;
          for (final prov in fresh) {
            for (final p in prov.proxies) {
              if (p.name.isEmpty) continue;
              final list = _nodeProviders.putIfAbsent(p.name, () => <String>[]);
              if (!list.contains(prov.name)) list.add(prov.name);
            }
          }
          providers = _providersForNode(proxyName);
        }
      }

      if (providers.isNotEmpty) {
        try {
          final provDelay = await tryProviders(providers);
          if (provDelay != null) return provDelay;
        } on MihomoException catch (provErr) {
          if (!_isRouteMismatch(provErr)) rethrow;
        }
      }

      // If testing a strategy group card hit 404, test its resolved active leaf.
      if (node != null && node.isGroup) {
        final chain = resolveGroupChain(proxyName);
        if (chain.isNotEmpty && chain.last != proxyName) {
          final leaf = chain.last;
          final leafNode = proxies[leaf];
          if (leafNode != null && !leafNode.isBuiltin) {
            return _queryProxyDelay(
              client,
              leaf,
              testUrl: testUrl,
              timeoutMs: timeoutMs,
              visited: seen,
            );
          }
        }
      }
      rethrow;
    }
  });

  Future<int> testSingleProxyDelay(
    String proxyName, {
    String? overrideTestUrl,
  }) => AppLogger.instance.trace('openclash.testSingleProxyDelay', () async {
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.target', {
        'proxyRef': AppLogger.instance.alias(proxyName),
      });
    final client = _mihomo;
    if (_disposed || client == null || !mihomoConnected) return 0;
    if (testingNodes.value.contains(proxyName)) {
      return delayNotifierFor(proxyName).value ?? 0;
    }
    testingNodes.value = {...testingNodes.value, proxyName};
    try {
      final url = (overrideTestUrl != null && overrideTestUrl.isNotEmpty)
          ? overrideTestUrl
          : delayTestUrl;
      final delay = await _queryProxyDelay(
        client,
        proxyName,
        testUrl: url,
        timeoutMs: delayTimeoutMs,
      );
      if (!_live(client)) return delay;
      delayNotifierFor(proxyName).value = delay;
      final existing = proxies[proxyName];
      if (existing != null) {
        final next = Map<String, MihomoProxyNode>.of(proxies);
        next[proxyName] = existing.copyWith(latestDelay: delay);
        proxies = next;
      }
      return delay;
    } finally {
      if (!_disposed) {
        final s = Set<String>.of(testingNodes.value)..remove(proxyName);
        testingNodes.value = s;
      }
    }
  });

  /// UI action wrapper for single-node delay taps so real API / auth / route
  /// failures (or instant 503 handshake errors) are surfaced cleanly in a toast.
  Future<ActionResult> testSingleProxyDelayAction(String proxyName) => AppLogger
      .instance
      .trace('openclash.testSingleProxyDelayAction', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (_disposed || client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        final sw = Stopwatch()..start();
        try {
          final delay = await testSingleProxyDelay(proxyName);
          sw.stop();
          if (delay > 0) {
            return (ok: true, message: '$proxyName：$delay ms');
          }
          final detail = client.lastDelayErrorMessage;
          if (detail != null &&
              detail.contains('503') &&
              sw.elapsedMilliseconds < 1500) {
            return (
              ok: false,
              message: tr("{0} 内核测速失败：{1}", [proxyName, detail]),
            );
          }
          return (ok: true, message: tr("{0}：超时", [proxyName]));
        } on MihomoException catch (e) {
          return (
            ok: false,
            message: tr("{0} 测速失败：{1}", [proxyName, e.message]),
          );
        } catch (e) {
          return (ok: false, message: tr("{0} 测速失败：{1}", [proxyName, e]));
        }
      });

  Future<ActionResult> testGroupDelay(
    String groupName,
  ) => AppLogger.instance.trace('openclash.testGroupDelay', () async {
    if (!_current) return (ok: false, message: tr('路由器已切换'));
    if (AppLogger.instance.active)
      AppLogger.instance.event('openclash.target', {
        'groupRef': AppLogger.instance.alias(groupName),
      });
    final client = _mihomo;
    if (_disposed || client == null || !mihomoConnected) {
      return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
    }
    final group = proxies[groupName];
    if (group == null)
      return (ok: false, message: tr("未找到策略组 {0}", [groupName]));
    if (testingGroups.value.contains(groupName)) {
      return (ok: true, message: tr("正在测速 {0}…", [groupName]));
    }
    testingGroups.value = {...testingGroups.value, groupName};
    try {
      // Respect user-configured speedtest URL when customized; otherwise honor
      // the group's declared testUrl if present.
      final url =
          !_hasCustomDelayTestUrl &&
              group.testUrl != null &&
              group.testUrl!.isNotEmpty
          ? group.testUrl!
          : delayTestUrl;
      final targets = group.all.where((name) {
        final n = proxies[name];
        return n != null ? !n.isBuiltin : !MihomoProxyNode.isBuiltinName(name);
      }).toList();
      final hasProviderOnlyChild = targets.any(
        (name) =>
            !_rootProxyNames.contains(name) &&
            _providersForNode(name).isNotEmpty,
      );

      // Fast path: Mihomo native `/group/{name}/delay`.
      Map<String, int>? results;
      var groupEndpointUnsupported = false;
      final sw = Stopwatch()..start();
      try {
        results = await client.testGroupDelay(
          groupName,
          testUrl: url,
          timeoutMs: delayTimeoutMs,
        );
      } on MihomoException catch (e) {
        // Surface authentication, invalid parameter, or transport errors directly
        // instead of converting them into 0/N node timeouts.
        if (e.statusCode == 401 ||
            e.statusCode == 403 ||
            e.statusCode == 400 ||
            e.statusCode == null) {
          return (ok: false, message: e.message);
        }
        if (_isRouteMismatch(e)) {
          groupEndpointUnsupported = true;
        } else if (e.statusCode == 408 ||
            e.statusCode == 503 ||
            e.statusCode == 504) {
          // If the core waited close to timeout and has no provider-only nodes,
          // treat as genuine all-timeout without slow redundant re-probing.
          if (!hasProviderOnlyChild &&
              targets.isNotEmpty &&
              sw.elapsedMilliseconds >= (delayTimeoutMs * 0.75).round()) {
            if (!_live(client)) return (ok: false, message: tr('路由器已切换'));
            final updated = Map<String, MihomoProxyNode>.of(proxies);
            for (final child in targets) {
              delayNotifierFor(child).value = 0;
              final childNode = updated[child];
              if (childNode != null) {
                updated[child] = childNode.copyWith(latestDelay: 0);
              }
            }
            proxies = updated;
            _bumpProxies();
            return (
              ok: true,
              message: tr("{0} 测速完成（0/{1} 可用）", [groupName, targets.length]),
            );
          }
          results = null;
        } else {
          return (ok: false, message: e.message);
        }
      } catch (e) {
        return (ok: false, message: tr("测速失败：{0}", [e]));
      } finally {
        sw.stop();
      }

      if (results != null && results.isNotEmpty) {
        if (!_live(client)) return (ok: false, message: tr('路由器已切换'));
        final updated = Map<String, MihomoProxyNode>.of(proxies);
        // First apply all returned delays directly (including nested leaf nodes).
        results.forEach((name, d) {
          delayNotifierFor(name).value = d;
          final node = updated[name];
          if (node != null) {
            updated[name] = node.copyWith(latestDelay: d);
          }
        });
        // Then map direct children (including nested sub-groups resolved to active leaf).
        var okCount = 0;
        var testedCount = 0;
        for (final child in group.all) {
          int? d = results[child];
          final childNode = updated[child];
          if (d == null && childNode != null && childNode.isGroup) {
            final chain = resolveGroupChain(child);
            if (chain.isNotEmpty) {
              d = results[chain.last];
            }
          }
          if (d == null &&
              (childNode != null
                  ? childNode.isBuiltin
                  : MihomoProxyNode.isBuiltinName(child))) {
            continue;
          }
          testedCount++;
          final effective = d ?? 0;
          if (effective > 0) okCount++;
          delayNotifierFor(child).value = effective;
          if (childNode != null) {
            updated[child] = childNode.copyWith(latestDelay: effective);
          }
        }
        proxies = updated;
        _bumpProxies();
        final denom = testedCount > 0 ? testedCount : group.all.length;
        return (
          ok: true,
          message: tr("{0} 测速完成（{1}/{2} 可用）", [groupName, okCount, denom]),
        );
      }

      if (!groupEndpointUnsupported &&
          results != null &&
          results.isEmpty &&
          !hasProviderOnlyChild &&
          sw.elapsedMilliseconds >= (delayTimeoutMs * 0.75).round()) {
        if (_live(client) && targets.isNotEmpty) {
          final updated = Map<String, MihomoProxyNode>.of(proxies);
          for (final child in targets) {
            delayNotifierFor(child).value = 0;
            final childNode = updated[child];
            if (childNode != null) {
              updated[child] = childNode.copyWith(latestDelay: 0);
            }
          }
          proxies = updated;
          _bumpProxies();
        }
        final denom = targets.isNotEmpty ? targets.length : group.all.length;
        return (
          ok: true,
          message: tr("{0} 测速完成（0/{1} 可用）", [groupName, denom]),
        );
      }

      // Bounded-concurrency fallback (max 6 workers) using provider-aware
      // per-node healthchecks when `/group/{name}/delay` is unavailable or
      // failed fast on provider-backed / nested groups.
      var cursor = 0;
      var okCount = 0;
      var completedCount = 0;
      MihomoException? controlPlaneError;
      MihomoException? routeError;
      final workers = <Future<void>>[];
      final workerCount = targets.length < maxDelayConcurrency
          ? targets.length
          : maxDelayConcurrency;
      for (var w = 0; w < workerCount; w++) {
        workers.add(() async {
          while (_live(client) &&
              controlPlaneError == null &&
              cursor < targets.length) {
            final name = targets[cursor++];
            try {
              final d = await testSingleProxyDelay(name, overrideTestUrl: url);
              completedCount++;
              if (d > 0) okCount++;
            } on MihomoException catch (e) {
              if (_isRouteMismatch(e)) {
                routeError ??= e;
              } else {
                controlPlaneError ??= e;
              }
            }
          }
        }());
      }
      await Future.wait(workers);
      if (controlPlaneError != null) {
        return (ok: false, message: controlPlaneError!.message);
      }
      if (completedCount == 0 && routeError != null) {
        return (
          ok: false,
          message: tr("{0} 测速失败：{1}", [groupName, routeError!.message]),
        );
      }
      if (!_disposed) _bumpProxies();
      return (
        ok: true,
        message: tr("{0} 测速完成（{1}/{2} 可用）", [
          groupName,
          okCount,
          targets.length,
        ]),
      );
    } catch (e) {
      return (ok: false, message: tr("测速失败：{0}", [e]));
    } finally {
      if (!_disposed) {
        final s = Set<String>.of(testingGroups.value)..remove(groupName);
        testingGroups.value = s;
      }
    }
  });

  Future<ActionResult> updateProxyProvider(String name) =>
      AppLogger.instance.trace('openclash.updateProxyProvider', () async {
        if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        updatingProxyProviders.add(name);
        _bumpProxies();
        try {
          await client.updateProxyProvider(name);
          await refreshProxies();
          return (ok: true, message: tr("代理集合 {0} 已更新", [name]));
        } catch (e) {
          return (ok: false, message: tr("更新失败：{0}", [e]));
        } finally {
          updatingProxyProviders.remove(name);
          _bumpProxies();
        }
      });

  Future<ActionResult> healthcheckProxyProvider(String name) =>
      AppLogger.instance.trace('openclash.healthcheckProxyProvider', () async {
        if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        updatingProxyProviders.add(name);
        _bumpProxies();
        try {
          await client.healthcheckProxyProvider(
            name,
            testUrl: delayTestUrl,
            timeoutMs: delayTimeoutMs,
          );
          await refreshProxies();
          return (ok: true, message: tr("代理集合 {0} 健康检查完成", [name]));
        } catch (e) {
          return (ok: false, message: tr("健康检查失败：{0}", [e]));
        } finally {
          updatingProxyProviders.remove(name);
          _bumpProxies();
        }
      });

  Future<ActionResult> updateAllProxyProviders() =>
      AppLogger.instance.trace('openclash.updateAllProxyProviders', () async {
        if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final httpProviders = proxyProviders
            .where((p) => p.vehicleType.toLowerCase() == 'http')
            .toList();
        if (httpProviders.isEmpty) {
          return (ok: true, message: tr("当前没有远程代理集合"));
        }
        var ok = 0;
        for (final p in httpProviders) {
          final res = await updateProxyProvider(p.name);
          if (res.ok) ok++;
        }
        return (
          ok: ok > 0,
          message: tr("已更新 {0}/{1} 个代理集合", [ok, httpProviders.length]),
        );
      });

  // ==================== Connections ====================

  void toggleConnectionsPaused() {
    AppLogger.instance.event('openclash.toggleConnectionsPaused');
    connectionsPaused = !connectionsPaused;
    _syncWebSocketsForActiveTab();
    _bumpConnectionsUi();
    _bumpConnections();
  }

  void setShowClosedConnections(bool closed) {
    AppLogger.instance.event('openclash.setShowClosedConnections');
    if (showClosedConnections == closed) return;
    showClosedConnections = closed;
    _bumpConnectionsUi();
    _bumpConnections();
  }

  void setConnectionSort(ConnectionSortMode mode, {bool? asc}) {
    AppLogger.instance.event('openclash.setConnectionSort');
    connectionSortMode = mode;
    if (asc != null) connectionSortAsc = asc;
    _bumpConnectionsUi();
    _bumpConnections();
  }

  void setConnectionNetworkFilter(String network) {
    AppLogger.instance.event('openclash.setConnectionNetworkFilter');
    connectionNetworkFilter = network;
    _bumpConnectionsUi();
    _bumpConnections();
  }

  void setConnectionChainFilter(String chain) {
    AppLogger.instance.event('openclash.setConnectionChainFilter');
    connectionChainFilter = chain;
    _bumpConnectionsUi();
    _bumpConnections();
  }

  void clearClosedConnections() {
    AppLogger.instance.event('openclash.clearClosedConnections');
    closedConnections.clear();
    _bumpConnections();
  }

  List<String> get availableConnectionChains {
    final set = <String>{};
    for (final c in activeConnections) {
      if (c.chains.isNotEmpty) set.add(c.chains.first);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<MihomoConnection> filteredConnections({String query = ''}) {
    final src = showClosedConnections ? closedConnections : activeConnections;
    final q = query.trim().toLowerCase();
    final out = <MihomoConnection>[];
    for (final c in src) {
      if (connectionNetworkFilter != 'all' &&
          c.network != connectionNetworkFilter) {
        continue;
      }
      if (connectionChainFilter.isNotEmpty &&
          !c.chains.contains(connectionChainFilter)) {
        continue;
      }
      if (q.isNotEmpty) {
        final match =
            c.displayHost.toLowerCase().contains(q) ||
            c.sourceIP.toLowerCase().contains(q) ||
            c.destinationIP.toLowerCase().contains(q) ||
            c.ruleSummary.toLowerCase().contains(q) ||
            c.chainSummary.toLowerCase().contains(q) ||
            c.processPath.toLowerCase().contains(q);
        if (!match) continue;
      }
      out.add(c);
    }

    int cmp(MihomoConnection a, MihomoConnection b) {
      return switch (connectionSortMode) {
        ConnectionSortMode.time =>
          (b.start?.millisecondsSinceEpoch ?? 0).compareTo(
            a.start?.millisecondsSinceEpoch ?? 0,
          ),
        ConnectionSortMode.downloadSpeed => b.downloadSpeed.compareTo(
          a.downloadSpeed,
        ),
        ConnectionSortMode.uploadSpeed => b.uploadSpeed.compareTo(
          a.uploadSpeed,
        ),
        ConnectionSortMode.download => b.download.compareTo(a.download),
        ConnectionSortMode.upload => b.upload.compareTo(a.upload),
        ConnectionSortMode.host => a.displayHost.toLowerCase().compareTo(
          b.displayHost.toLowerCase(),
        ),
      };
    }

    out.sort((a, b) => connectionSortAsc ? -cmp(a, b) : cmp(a, b));
    return out;
  }

  Future<ActionResult> closeConnection(String id) => AppLogger.instance.trace(
    'openclash.closeConnection',
    () async {
      if (!_current) return (ok: false, message: tr('路由器已切换'));
      final client = _mihomo;
      if (client == null || !mihomoConnected) {
        return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
      }
      try {
        await client.closeConnection(id);
        activeConnections = activeConnections.where((c) => c.id != id).toList();
        activeConnectionCount = activeConnections.length;
        _bumpConnections();
        return (ok: true, message: tr("已断开连接"));
      } catch (e) {
        return (ok: false, message: tr("断开连接失败：{0}", [e]));
      }
    },
  );

  Future<ActionResult> closeFilteredConnections(List<MihomoConnection> list) =>
      AppLogger.instance.trace('openclash.closeFilteredConnections', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        if (list.isEmpty) return (ok: true, message: tr("没有可断开的连接"));
        var closed = 0;
        for (final c in list) {
          try {
            await client.closeConnection(c.id);
            closed++;
          } catch (_) {}
        }
        await _fetchOneShotConnectionsSummary();
        return (ok: true, message: tr("已断开 {0} 条连接", [closed]));
      });

  Future<ActionResult> closeAllConnections() =>
      AppLogger.instance.trace('openclash.closeAllConnections', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        try {
          await client.closeAllConnections();
          activeConnections = const [];
          activeConnectionCount = 0;
          _bumpConnections();
          return (ok: true, message: tr("已断开全部活动连接"));
        } catch (e) {
          return (ok: false, message: tr("断开全部连接失败：{0}", [e]));
        }
      });

  // ==================== Rules & Rule Providers ====================

  Future<void> refreshRules({bool silent = false}) =>
      AppLogger.instance.trace('openclash.refreshRules', () async {
        final client = _mihomo;
        if (_disposed || client == null || client.isClosed) return;
        loadingRules = true;
        if (!silent) _pushBusy(true);
        _bumpRules();
        try {
          final res = await Future.wait<dynamic>([
            client.getRules(),
            client.getRuleProviders().catchError(
              (_) => const <MihomoRuleProvider>[],
            ),
          ]);
          if (!_live(client)) return;
          rules = res[0] as List<MihomoRule>;
          ruleProviders = res[1] as List<MihomoRuleProvider>;
          rulesUnreported = client.rulesUnreported;
          rulesLoaded = !rulesUnreported;
        } catch (_) {
          // Keep previous rules on transient error.
        } finally {
          loadingRules = false;
          if (!silent) _pushBusy(false);
          _bumpRules();
        }
      });

  Future<ActionResult> updateRuleProvider(String name) =>
      AppLogger.instance.trace('openclash.updateRuleProvider', () async {
        if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        updatingRuleProviders.add(name);
        _bumpRules();
        try {
          await client.updateRuleProvider(name);
          await refreshRules(silent: true);
          return (ok: true, message: tr("规则集合 {0} 已更新", [name]));
        } catch (e) {
          return (ok: false, message: tr("更新规则集失败：{0}", [e]));
        } finally {
          updatingRuleProviders.remove(name);
          _bumpRules();
        }
      });

  Future<ActionResult> updateAllRuleProviders() =>
      AppLogger.instance.trace('openclash.updateAllRuleProviders', () async {
        if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final remote = ruleProviders
            .where((p) => p.vehicleType.toLowerCase() == 'http')
            .toList();
        if (remote.isEmpty) return (ok: true, message: tr("当前没有远程规则集合"));
        var ok = 0;
        for (final p in remote) {
          final res = await updateRuleProvider(p.name);
          if (res.ok) ok++;
        }
        return (
          ok: ok > 0,
          message: tr("已更新 {0}/{1} 个规则集合", [ok, remote.length]),
        );
      });

  // ==================== Logs ====================

  void setLogSourceIndex(int idx) {
    AppLogger.instance.event('openclash.setLogSourceIndex');
    if (isPlugin || logSourceIndex == idx) return;
    logSourceIndex = idx;
    _syncWebSocketsForActiveTab();
    if (idx == 1) {
      unawaited(refreshOpenClashRunLog());
    }
    _bumpLogsUi();
    _bumpLogs();
  }

  Future<void> setLogStreamLevel(MihomoLogLevel level) =>
      AppLogger.instance.trace('openclash.setLogStreamLevel', () async {
        if (logStreamLevel == level) return;
        logStreamLevel = level;
        await store.prefs.setString('oc_log_level', level.apiValue);
        _stopLogsSocket();
        _syncWebSocketsForActiveTab();
        _bumpLogsUi();
        _bumpLogs();
      });

  void setLogFilterLevel(String level) {
    AppLogger.instance.event('openclash.setLogFilterLevel');
    logFilterLevel = level;
    _bumpLogsUi();
    _bumpLogs();
  }

  void toggleLogsPaused() {
    AppLogger.instance.event('openclash.toggleLogsPaused');
    logsPaused = !logsPaused;
    _syncWebSocketsForActiveTab();
    _bumpLogsUi();
    _bumpLogs();
  }

  void clearCoreLogs() {
    AppLogger.instance.event('openclash.clearCoreLogs');
    coreLogs.clear();
    _bumpLogs();
  }

  Future<void> refreshOpenClashRunLog() =>
      AppLogger.instance.trace('openclash.refreshOpenClashRunLog', () async {
        if (isPlugin) return;
        if (_disposed) return;
        loadingRunLog = true;
        _bumpLogs();
        try {
          if (!_current) return;
          final lines = await _boundRouter.fetchOpenClashRunLog();
          if (_current) openClashRunLog = lines;
        } catch (_) {
          // Keep last known lines.
        } finally {
          loadingRunLog = false;
          _bumpLogs();
        }
      });

  Future<ActionResult> clearOpenClashRunLog() =>
      AppLogger.instance.trace('openclash.clearOpenClashRunLog', () async {
        if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        try {
          await store.client.clearOpenClashRunLog();
          openClashRunLog = const [];
          _bumpLogs();
          return (ok: true, message: tr("已清空 OpenClash 运行日志"));
        } catch (e) {
          return (ok: false, message: tr("清空日志失败：{0}", [e]));
        }
      });

  // ==================== Core & OpenClash LuCI Actions ====================

  Future<ActionResult> controlService(
    String action, {
    PluginRuntime? expectedPlugin,
  }) => AppLogger.instance.trace('openclash.controlService', () async {
    if (!_current) return (ok: false, message: tr('路由器已切换'));
    if (isPlugin) {
      final selected = plugin;
      if (busyNotifier.value ||
          selected == null ||
          expectedPlugin == null ||
          !expectedPlugin.sameInstance(selected) ||
          !serviceStatusKnown) {
        return (ok: false, message: tr('服务状态已变化或无操作权限，请刷新'));
      }
      _pushBusy(true);
      try {
        await _disconnectMihomo();
        if (!_current || plugin == null || !selected.sameInstance(plugin!)) {
          return (ok: false, message: tr('服务状态已变化或无操作权限，请刷新'));
        }
        final res = await store.controlPlugin(plugin!, action);
        if (_current) {
          // Store refreshes service state after the command, so a restarted
          // process must pass the full ownership gate again.
          await _connectPlugin();
        }
        return res;
      } finally {
        _pushBusy(false);
      }
    }
    _pushBusy(true);
    try {
      await _disconnectMihomo();
      if (!_current) return (ok: false, message: tr('路由器已切换'));
      if (!serviceCurrent) {
        return (ok: false, message: tr('无法确认 OpenClash 服务归属'));
      }
      final res = await store.controlOpenClash(action);
      await refreshUciConfig();
      if (action == 'stop') {
        await _disconnectMihomo(clearError: true);
      } else if (uci.running) {
        // Give Mihomo core a brief moment to bind its external controller.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await connectMihomo(forceReconnect: true);
      }
      return res;
    } finally {
      _pushBusy(false);
    }
  });

  bool _modePending = false;

  Future<ActionResult> setOutboundMode(String mode) =>
      AppLogger.instance.trace('openclash.setOutboundMode', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final normalized = mode.toLowerCase();
        final wireMode = isMomo ? mode : normalized;
        final client = _mihomo;
        if (isPlugin &&
            (!pluginCurrent ||
                client == null ||
                !mihomoConnected ||
                !outboundModes.contains(wireMode))) {
          return (ok: false, message: tr('未连接到控制面板'));
        }
        if (client == null || !mihomoConnected) {
          // Fall back to UCI operation_mode update when core is stopped.
          try {
            if (!serviceCurrent)
              return (ok: false, message: tr('无法确认 OpenClash 服务归属'));
            await _boundRouter.saveOpenClashUciOptions({
              'operation_mode': normalized,
            }, expected: uci.owner);
            await refreshUciConfig();
            return (ok: true, message: tr("已保存默认出站模式：{0}", [normalized]));
          } catch (e) {
            return (ok: false, message: tr("保存模式失败：{0}", [e]));
          }
        }
        if (_modePending) return (ok: false, message: tr('处理中'));
        _modePending = true;
        final prev = configs;
        configs = configs.copyWith(mode: wireMode);
        _ensureSelectedGroupValid();
        _bumpStatus();
        _bumpProxies();
        try {
          await client.patchConfigs({'mode': wireMode});
          if (!_live(client)) return (ok: false, message: tr('路由器已切换'));
          if (isPlugin) {
            final actual = await client.getConfigs();
            if (!_live(client)) return (ok: false, message: tr('路由器已切换'));
            configs = actual;
            _ensureSelectedGroupValid();
            _bumpStatus();
            _bumpProxies();
            if (actual.mode.toLowerCase() != normalized) {
              return (ok: false, message: tr('内核未应用所选模式'));
            }
          }
          return (
            ok: true,
            message: switch (normalized) {
              'rule' => tr("已切换至规则分流 (Rule)"),
              'global' => tr("已切换至全局代理 (Global)"),
              'direct' => tr("已切换至全局直连 (Direct)"),
              _ => tr("已切换至 {0} 模式", [normalized]),
            },
          );
        } catch (e) {
          if (_live(client)) {
            configs = prev;
            _ensureSelectedGroupValid();
          }
          _bumpStatus();
          _bumpProxies();
          return (ok: false, message: tr("切换出站模式失败：{0}", [e]));
        } finally {
          if (identical(client, _mihomo)) _modePending = false;
        }
      });

  Future<ActionResult> patchCoreConfig(
    Map<String, dynamic> patch,
    String label,
  ) => AppLogger.instance.trace('openclash.patchCoreConfig', () async {
    if (!_current) return (ok: false, message: tr('路由器已切换'));
    final client = _mihomo;
    if (client == null || !mihomoConnected) {
      return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
    }
    try {
      await client.patchConfigs(patch);
      final updated = await client.getConfigs();
      if (_live(client)) configs = updated;
      _bumpStatus();
      return (ok: true, message: label);
    } catch (e) {
      return (ok: false, message: tr("更新内核运行配置失败：{0}", [e]));
    }
  });

  Future<ActionResult> reloadCoreConfig() => AppLogger.instance.trace(
    'openclash.reloadCoreConfig',
    () async {
      if (isMomo) return (ok: false, message: tr('内核不支持此操作'));
      if (!_current) return (ok: false, message: tr('路由器已切换'));
      final client = _mihomo;
      if (client == null || !mihomoConnected) {
        return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
      }
      _pushBusy(true);
      try {
        await client.reloadConfig(force: true);
        await Future.wait<void>([refreshProxies(), refreshRules(silent: true)]);
        return (ok: true, message: tr("已热重载内核配置"));
      } catch (e) {
        return (ok: false, message: tr("重载配置失败：{0}", [e]));
      } finally {
        _pushBusy(false);
      }
    },
  );

  Future<ActionResult> restartCore() =>
      AppLogger.instance.trace('openclash.restartCore', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        _pushBusy(true);
        try {
          await client.restartCore();
          await Future<void>.delayed(const Duration(milliseconds: 900));
          await connectMihomo(forceReconnect: true);
          return (ok: true, message: tr("已触发 Mihomo 内核重启"));
        } catch (e) {
          return (ok: false, message: tr("重启内核失败：{0}", [e]));
        } finally {
          _pushBusy(false);
        }
      });

  Future<ActionResult> flushFakeIp() =>
      AppLogger.instance.trace('openclash.flushFakeIp', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        try {
          await client.flushFakeIpCache();
          return (ok: true, message: tr("已清空 Fake-IP 缓存"));
        } catch (e) {
          return (ok: false, message: tr("清空 Fake-IP 失败：{0}", [e]));
        }
      });

  Future<ActionResult> flushDnsCache() =>
      AppLogger.instance.trace('openclash.flushDnsCache', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        try {
          await client.flushDnsCache();
          return (ok: true, message: tr("已清空内核 DNS 缓存"));
        } catch (e) {
          return (ok: false, message: tr("清空 DNS 缓存失败：{0}", [e]));
        }
      });

  Future<ActionResult> upgradeGeo() =>
      AppLogger.instance.trace('openclash.upgradeGeo', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          return (ok: false, message: tr("未连接到 Mihomo 控制面板"));
        }
        _pushBusy(true);
        try {
          await client.upgradeGeo();
          return (ok: true, message: tr("已触发 GEO 数据库更新"));
        } catch (e) {
          return (ok: false, message: tr("更新 GEO 失败：{0}", [e]));
        } finally {
          _pushBusy(false);
        }
      });

  Future<MihomoDnsResult> queryDns(String domain, String type) =>
      AppLogger.instance.trace('openclash.queryDns', () async {
        final client = _mihomo;
        if (client == null || !mihomoConnected) {
          throw MihomoException(tr("请先启动 OpenClash 并连接控制面板"));
        }
        return client.queryDns(domain, type: type);
      });

  Future<ActionResult> switchConfigFile(
    String path, {
    bool restartService = true,
  }) => AppLogger.instance.trace('openclash.switchConfigFile', () async {
    if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
    if (!_current) return (ok: false, message: tr('路由器已切换'));
    _pushBusy(true);
    try {
      if (!serviceCurrent)
        return (ok: false, message: tr('无法确认 OpenClash 服务归属'));
      await _boundRouter.switchOpenClashConfigProfile(
        path,
        expected: uci.owner,
        restartService: restartService,
      );
      await refreshUciConfig();
      if (restartService && uci.running) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await connectMihomo(forceReconnect: true);
      }
      final name = path.split('/').last;
      return (
        ok: true,
        message: restartService
            ? tr("已切换配置 {0} 并重启 OpenClash", [name])
            : tr("已切换配置为 {0}", [name]),
      );
    } catch (e) {
      return (ok: false, message: tr("切换配置失败：{0}", [e]));
    } finally {
      _pushBusy(false);
    }
  });

  Future<ActionResult> deleteConfigFile(String path) =>
      AppLogger.instance.trace('openclash.deleteConfigFile', () async {
        if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        try {
          await store.client.deleteOpenClashConfigYaml(path);
          await refreshUciConfig();
          return (ok: true, message: tr("已删除配置文件 {0}", [path.split('/').last]));
        } catch (e) {
          return (ok: false, message: tr("删除配置失败：{0}", [e]));
        }
      });

  Future<ActionResult> saveSubscription(OpenClashSubscription sub) =>
      AppLogger.instance.trace('openclash.saveSubscription', () async {
        if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        try {
          await store.client.saveOpenClashSubscription(sub);
          await refreshUciConfig();
          return (ok: true, message: tr("订阅 {0} 已保存", [sub.name]));
        } catch (e) {
          return (ok: false, message: tr("保存订阅失败：{0}", [e]));
        }
      });

  Future<ActionResult> deleteSubscription(String section, String name) =>
      AppLogger.instance.trace('openclash.deleteSubscription', () async {
        if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        try {
          await store.client.deleteOpenClashSubscription(section);
          await refreshUciConfig();
          return (ok: true, message: tr("已删除订阅 {0}", [name]));
        } catch (e) {
          return (ok: false, message: tr("删除订阅失败：{0}", [e]));
        }
      });

  Future<ActionResult> runOpenClashScript(String scriptName, String label) =>
      AppLogger.instance.trace('openclash.runOpenClashScript', () async {
        if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        _pushBusy(true);
        try {
          final res = await store.client.runOpenClashScript(scriptName);
          await refreshUciConfig();
          if (res.ok) {
            return (ok: true, message: tr("{0}完成", [label]));
          }
          final detail = res.stderr.trim().isNotEmpty
              ? res.stderr.trim()
              : (res.stdout.trim().isNotEmpty
                    ? res.stdout.trim()
                    : tr("退出码 {0}", [res.code]));
          return (ok: false, message: tr("{0}失败：{1}", [label, detail]));
        } catch (e) {
          return (ok: false, message: tr("{0}异常：{1}", [label, e]));
        } finally {
          _pushBusy(false);
        }
      });

  Future<ActionResult> saveUciSettings(
    Map<String, dynamic> values, {
    bool restartService = false,
  }) => AppLogger.instance.trace('openclash.saveUciSettings', () async {
    if (isPlugin) return (ok: false, message: tr('无法确认服务归属'));
    if (!_current) return (ok: false, message: tr('路由器已切换'));
    _pushBusy(true);
    try {
      if (!_current) return (ok: false, message: tr('路由器已切换'));
      await _disconnectMihomo();
      if (!_current) return (ok: false, message: tr('路由器已切换'));
      if (!serviceCurrent)
        return (ok: false, message: tr('无法确认 OpenClash 服务归属'));
      await _boundRouter.saveOpenClashUciOptions(
        values,
        expected: uci.owner,
        restartService: restartService,
      );
      await refreshUciConfig();
      if (restartService && uci.running) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await connectMihomo(forceReconnect: true);
      }
      return (
        ok: true,
        message: restartService
            ? tr("OpenClash 设置已保存并重启生效")
            : tr("OpenClash 设置已保存"),
      );
    } catch (e) {
      return (ok: false, message: tr("保存设置失败：{0}", [e]));
    } finally {
      _pushBusy(false);
    }
  });

  // ==================== Zashboard Proxy Group Icon Libraries ====================

  ProxyIconResolver _ensureIconResolver() {
    return _iconResolver ??= ProxyIconResolver(
      libraries: iconLibraries,
      reflectRules: iconReflectRules,
      preferLibraryOverConfig: preferIconLibraryOverConfig,
      cdnAcceleration: iconCdnAcceleration,
    );
  }

  void _invalidateIconResolver() {
    _iconResolver = null;
  }

  int get totalLoadedIcons => iconLibraries
      .where((l) => l.enabled)
      .fold<int>(0, (sum, lib) => sum + lib.icons.length);

  int get matchedGroupIconCount {
    if (!showGroupIcons) return 0;
    var count = 0;
    for (final g in orderedGroups) {
      if (resolveGroupIcon(g) != null) count++;
    }
    return count;
  }

  /// Resolves the final icon URL (or `data:image/...` URI) for a proxy group,
  /// applying Zashboard `icon-reflect-list`, Mihomo `group.icon`, loaded icon
  /// libraries, and optional GitHub CDN acceleration.
  String? resolveGroupIcon(MihomoProxyNode group) {
    if (!showGroupIcons) return null;
    return _ensureIconResolver().resolve(
      groupName: group.name,
      configIcon: group.icon,
    );
  }

  /// Resolves the icon URL specifically for a group name (e.g. in the editor).
  String? resolveGroupIconByName(String groupName, {String configIcon = ''}) {
    return _ensureIconResolver().resolve(
      groupName: groupName,
      configIcon: configIcon,
    );
  }

  /// Deduplicated raster-first list of all icons across enabled libraries for
  /// visual icon browsing & binding.
  List<ProxyIconEntry> get allEnabledLibraryIcons {
    final seen = <String>{};
    final out = <ProxyIconEntry>[];
    for (final lib in iconLibraries) {
      if (!lib.enabled) continue;
      for (final icon in lib.icons) {
        if (icon.isSvg) continue;
        final resolved = ProxyIconUrlHelper.resolveDisplayUrl(
          icon.url,
          cdnAcceleration: iconCdnAcceleration,
        );
        if (seen.add(resolved)) {
          out.add(ProxyIconEntry(name: icon.name, url: resolved));
        }
      }
    }
    return out;
  }

  Future<void> _persistIconLibraries() =>
      AppLogger.instance.trace('openclash.persistIconLibraries', () async {
        await store.prefs.setString(
          'oc_icon_libraries',
          jsonEncode([for (final l in iconLibraries) l.toJson()]),
        );
      });

  Future<void> _persistIconReflectRules() =>
      AppLogger.instance.trace('openclash.persistIconReflectRules', () async {
        await store.prefs.setString(
          'oc_icon_reflect_rules',
          jsonEncode([for (final r in iconReflectRules) r.toJson()]),
        );
      });

  Future<void> setShowGroupIcons(bool value) =>
      AppLogger.instance.trace('openclash.setShowGroupIcons', () async {
        showGroupIcons = value;
        await store.prefs.setBool('oc_show_group_icons', value);
        _bumpProxies();
      });

  Future<void> setProxyGroupIconSize(int size) =>
      AppLogger.instance.trace('openclash.setProxyGroupIconSize', () async {
        proxyGroupIconSize = size.clamp(18, 36);
        await store.prefs.setInt('oc_group_icon_size', proxyGroupIconSize);
        _bumpProxies();
      });

  Future<void> setPreferIconLibraryOverConfig(bool value) => AppLogger.instance
      .trace('openclash.setPreferIconLibraryOverConfig', () async {
        preferIconLibraryOverConfig = value;
        _invalidateIconResolver();
        await store.prefs.setBool('oc_prefer_icon_lib', value);
        _bumpProxies();
      });

  Future<void> setIconCdnAcceleration(bool value) =>
      AppLogger.instance.trace('openclash.setIconCdnAcceleration', () async {
        iconCdnAcceleration = value;
        _invalidateIconResolver();
        await store.prefs.setBool('oc_icon_cdn_accel', value);
        _bumpProxies();
      });

  Future<String> _fetchRemoteText(Uri uri) =>
      AppLogger.instance.trace('openclash.fetchRemoteText', () async {
        if (iconUrlFetcher != null) {
          return iconUrlFetcher!(uri);
        }
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        try {
          final req = await client
              .getUrl(uri)
              .timeout(const Duration(seconds: 10));
          req.headers.set(
            HttpHeaders.acceptHeader,
            'application/json, text/plain, */*',
          );
          req.headers.set(HttpHeaders.userAgentHeader, 'MyWRT/1.5');
          final resp = await req.close().timeout(const Duration(seconds: 12));
          AppLogger.instance.event('http.response', {
            'status': resp.statusCode,
            'contentLength': resp.contentLength,
          });
          final text = await resp
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 12));
          if (resp.statusCode >= 400) {
            throw HttpException('HTTP ${resp.statusCode}', uri: uri);
          }
          return text;
        } finally {
          client.close(force: true);
        }
      });

  /// Loads a remote icon library JSON (Orz-3 / Qure / QuantumultX / Zashboard
  /// `icon-reflect-list` JSON) and applies it immediately to proxy groups.
  Future<ActionResult> loadIconLibraryFromUrl(
    String rawUrl, {
    String? fallbackUrl,
    String? nameOverride,
  }) => AppLogger.instance.trace('openclash.loadIconLibraryFromUrl', () async {
    if (!_current) return (ok: false, message: tr('路由器已切换'));
    final trimmed = rawUrl.trim();
    final primaryUri = Uri.tryParse(trimmed);
    if (primaryUri == null ||
        !(primaryUri.scheme == 'http' || primaryUri.scheme == 'https')) {
      return (ok: false, message: tr("请输入有效的 HTTP/HTTPS 图标库 JSON 链接"));
    }
    if (loadingIconLibrary) {
      return (ok: false, message: tr("正在加载图标库，请稍候"));
    }
    loadingIconLibrary = true;
    _bumpProxies();
    try {
      String body;
      String effectiveUrl = trimmed;
      try {
        body = await _fetchRemoteText(primaryUri);
      } catch (primaryErr) {
        final fb = fallbackUrl?.trim() ?? '';
        final fbUri = fb.isNotEmpty ? Uri.tryParse(fb) : null;
        if (fbUri == null) rethrow;
        body = await _fetchRemoteText(fbUri);
        effectiveUrl = fb;
      }
      if (_disposed) return (ok: false, message: tr("已取消"));
      final parsed = ProxyIconLibraryParser.parse(
        body,
        sourceUrl: effectiveUrl,
        fallbackName: nameOverride,
      );
      if (parsed.isEmpty) {
        return (
          ok: false,
          message: tr("未识别到有效图标数据，请确认链接返回标准 JSON 图标库或 Zashboard 映射表"),
        );
      }
      if (parsed.library != null) {
        final lib = (nameOverride != null && nameOverride.trim().isNotEmpty)
            ? parsed.library!.copyWith(name: nameOverride.trim())
            : parsed.library!;
        final next = [...iconLibraries];
        final existingIdx = next.indexWhere(
          (e) =>
              e.id == lib.id ||
              (e.url.isNotEmpty && (e.url == trimmed || e.url == effectiveUrl)),
        );
        if (existingIdx >= 0) {
          next[existingIdx] = lib;
        } else {
          next.add(lib);
        }
        iconLibraries = next;
        showGroupIcons = true;
        _invalidateIconResolver();
        await store.prefs.setBool('oc_show_group_icons', true);
        await _persistIconLibraries();
        _bumpProxies();
        final matched = matchedGroupIconCount;
        final suffix = orderedGroups.isNotEmpty
            ? tr("，已匹配 {0}/{1} 个策略组", [matched, orderedGroups.length])
            : '';
        return (
          ok: true,
          message: tr("已加载 {0}（{1} 个图标{2}）", [
            lib.name,
            lib.icons.length,
            suffix,
          ]),
        );
      }

      final added = await _mergeReflectRules(parsed.reflectRules);
      return (ok: true, message: tr("已导入 {0} 条 Zashboard 图标映射规则", [added]));
    } catch (e) {
      return (ok: false, message: tr("加载图标库失败：{0}", [e]));
    } finally {
      loadingIconLibrary = false;
      _bumpProxies();
    }
  });

  Future<ActionResult> refreshIconLibrary(String libraryId) =>
      AppLogger.instance.trace('openclash.refreshIconLibrary', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final idx = iconLibraries.indexWhere((l) => l.id == libraryId);
        if (idx < 0) return (ok: false, message: tr("未找到目标图标库"));
        final lib = iconLibraries[idx];
        if (lib.url.isEmpty) {
          return (ok: false, message: tr("本地导入的图标库不支持在线刷新"));
        }
        return loadIconLibraryFromUrl(lib.url, nameOverride: lib.name);
      });

  Future<void> toggleIconLibraryEnabled(String libraryId, bool enabled) =>
      AppLogger.instance.trace('openclash.toggleIconLibraryEnabled', () async {
        iconLibraries = [
          for (final lib in iconLibraries)
            if (lib.id == libraryId) lib.copyWith(enabled: enabled) else lib,
        ];
        _invalidateIconResolver();
        await _persistIconLibraries();
        _bumpProxies();
      });

  Future<void> removeIconLibrary(String libraryId) =>
      AppLogger.instance.trace('openclash.removeIconLibrary', () async {
        iconLibraries = iconLibraries.where((l) => l.id != libraryId).toList();
        _invalidateIconResolver();
        await _persistIconLibraries();
        _bumpProxies();
      });

  /// Imports pasted or local-file JSON (supports Orz-3/Qure gallery JSON,
  /// Zashboard `icon-reflect-list` JSON array, Zashboard full settings backup,
  /// or simple key-value map).
  Future<ActionResult> importIconJson(String rawJson, {String? fallbackName}) =>
      AppLogger.instance.trace('openclash.importIconJson', () async {
        if (!_current) return (ok: false, message: tr('路由器已切换'));
        final parsed = ProxyIconLibraryParser.parse(
          rawJson,
          fallbackName: fallbackName,
        );
        if (parsed.isEmpty) {
          return (
            ok: false,
            message: tr(
              "JSON 解析失败：请粘贴标准图标库 JSON 或 Zashboard 导出的 icon-reflect-list",
            ),
          );
        }
        if (parsed.library != null) {
          final lib = parsed.library!;
          iconLibraries = [...iconLibraries, lib];
          showGroupIcons = true;
          _invalidateIconResolver();
          await store.prefs.setBool('oc_show_group_icons', true);
          await _persistIconLibraries();
          _bumpProxies();
          return (
            ok: true,
            message: tr("已导入图标库 {0}（{1} 个图标）", [lib.name, lib.icons.length]),
          );
        }
        final count = await _mergeReflectRules(parsed.reflectRules);
        return (ok: true, message: tr("已导入 {0} 条节点组图标映射规则", [count]));
      });

  Future<int> _mergeReflectRules(List<ProxyIconReflectRule> incoming) =>
      AppLogger.instance.trace('openclash.mergeReflectRules', () async {
        final next = [...iconReflectRules];
        var count = 0;
        for (final rule in incoming) {
          final key = rule.name.trim().toLowerCase();
          if (key.isEmpty || !ProxyIconUrlHelper.isValidIconSource(rule.icon)) {
            continue;
          }
          final idx = next.indexWhere(
            (e) => e.name.trim().toLowerCase() == key,
          );
          if (idx >= 0) {
            next[idx] = next[idx].copyWith(
              name: rule.name.trim(),
              icon: rule.icon.trim(),
              isRegex: rule.isRegex,
            );
          } else {
            next.add(rule);
          }
          count++;
        }
        iconReflectRules = next;
        showGroupIcons = true;
        _invalidateIconResolver();
        await store.prefs.setBool('oc_show_group_icons', true);
        await _persistIconReflectRules();
        _bumpProxies();
        return count;
      });

  Future<void> upsertIconReflectRule({
    String? id,
    required String name,
    required String icon,
    bool isRegex = false,
  }) => AppLogger.instance.trace('openclash.upsertIconReflectRule', () async {
    final cleanName = name.trim();
    final cleanIcon = icon.trim();
    if (cleanName.isEmpty || !ProxyIconUrlHelper.isValidIconSource(cleanIcon)) {
      return;
    }
    final next = [...iconReflectRules];
    final byId = id != null ? next.indexWhere((r) => r.id == id) : -1;
    final byName = next.indexWhere(
      (r) => r.name.trim().toLowerCase() == cleanName.toLowerCase(),
    );
    final targetIdx = byId >= 0 ? byId : byName;
    if (targetIdx >= 0) {
      next[targetIdx] = next[targetIdx].copyWith(
        name: cleanName,
        icon: cleanIcon,
        isRegex: isRegex,
      );
    } else {
      next.add(
        ProxyIconReflectRule(
          id: id ?? 'rule_${DateTime.now().microsecondsSinceEpoch}',
          name: cleanName,
          icon: cleanIcon,
          isRegex: isRegex,
        ),
      );
    }
    iconReflectRules = next;
    showGroupIcons = true;
    _invalidateIconResolver();
    await store.prefs.setBool('oc_show_group_icons', true);
    await _persistIconReflectRules();
    _bumpProxies();
  });

  Future<void> removeIconReflectRule(String id) =>
      AppLogger.instance.trace('openclash.removeIconReflectRule', () async {
        iconReflectRules = iconReflectRules.where((r) => r.id != id).toList();
        _invalidateIconResolver();
        await _persistIconReflectRules();
        _bumpProxies();
      });

  Future<void> clearIconReflectRules() =>
      AppLogger.instance.trace('openclash.clearIconReflectRules', () async {
        iconReflectRules = const [];
        _invalidateIconResolver();
        await _persistIconReflectRules();
        _bumpProxies();
      });

  /// Exports current custom reflection rules in Zashboard `icon-reflect-list` JSON format.
  String exportZashboardReflectListJson() {
    return const JsonEncoder.withIndent('  ')
        .convert([for (final r in iconReflectRules) r.toZashboardJson()]);
  }

  void dispose() {
    if (_disposed) return;
    store.sessionRevision.removeListener(_sessionChanged);
    store.profilesRevision.removeListener(_profileChanged);
    store.appsRevision.removeListener(_serviceChanged);
    _disposed = true;
    _ownerWatch?.cancel();
    _memoryFallbackTimer?.cancel();
    _tunnelReconnect?.cancel();
    _tunnelReconnect = null;
    _stopAllSockets();
    _mihomo?.close();
    _mihomo = null;
    final t = _sshTunnel;
    _sshTunnel = null;
    unawaited(t?.close());
    for (final n in _delayNotifiers.values) {
      n.dispose();
    }
    _delayNotifiers.clear();
    testingNodes.dispose();
    testingGroups.dispose();
    statusRevision.dispose();
    telemetryRevision.dispose();
    proxiesRevision.dispose();
    connectionsRevision.dispose();
    connectionsUiRevision.dispose();
    rulesRevision.dispose();
    logsRevision.dispose();
    logsUiRevision.dispose();
    busyNotifier.dispose();
    entry.dispose();
  }
}

class _DelayValueNotifier extends ValueNotifier<int?> {
  _DelayValueNotifier(super.value);

  bool get isObserved => hasListeners;
}
