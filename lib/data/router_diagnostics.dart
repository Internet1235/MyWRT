part of 'router_store.dart';

/// Snapshots of the data the UI actually received, including cached results.
/// Never serialize an entire model: router and plugin models contain secrets.
extension RouterDiagnostics on RouterStore {
  void logDiagnosticState(String stage) {
    final log = AppLogger.instance;
    if (!log.active) return;
    log.event('state.$stage', {
      'session': _sessionGen,
      'polling': _pollTimer?.isActive ?? false,
      'pollSeconds': refreshSeconds,
      'requests': _busyCount,
    });
    for (final section in const [
      'app',
      'profiles',
      'snapshot',
      'connections',
      'network',
      'system',
      'apps',
      'realtime',
      'packages',
    ]) {
      _recordSection(section);
    }
  }

  void _recordSection(String section) {
    final log = AppLogger.instance;
    if (!log.active) return;
    final s = snapshot;
    final fields = switch (section) {
      'app' => {
        'loggedIn': loggedIn,
        'connecting': loggingIn,
        'automatic': autoConnecting,
        'demo': isDemoActive,
        'maofanMissing': maofanMissing,
        'theme': themeModeKey,
        'colorStyle': colorStyleKey,
        'pureBlack': pureBlack,
        'language': languageKey,
        'autoCheckUpdate': autoCheckAppUpdate,
        'updateAvailable': hasAppUpdate,
        'checking': checkingAppUpdate,
        'updateError': appUpdateCheckError != null,
        'dashboard': dashboardCards.map((e) => e.name).toList(),
      },
      'profiles' => {
        'count': routerProfiles.length,
        'selectedIndex': routerProfiles.indexWhere(
          (p) => p.id == activeProfileId,
        ),
      },
      'snapshot' => {
        'loading': loadingSnapshot,
        'error': lastError != null,
        'source': maofanMissing ? 'openwrt' : 'maofan',
        'lastUpdate': lastUpdated?.toIso8601String(),
        'available': s != null,
        if (s != null) ...{
          'routerTime': s.time,
          'uptime': s.uptime,
          'cpuPercent': computedCpuPercent ?? s.cpuPercent,
          'cores': s.cpuCores,
          'frequencyMHz': s.cpuFreqMhz,
          'memoryTotal': s.memory.total,
          'memoryAvailable': s.memory.available,
          'rx': s.counters.rx,
          'tx': s.counters.tx,
          'rxRate': s.latestRate?.rx,
          'txRate': s.latestRate?.tx,
          'history': s.wanHistory.length,
          'online': s.clients.where((c) => c.online).length,
          'clients': [
            for (final c in s.clients)
              {
                'deviceRef': log.alias(c.mac),
                'online': c.online,
                'connections': c.conns,
                'hasIPv4': c.ip?.isNotEmpty == true,
                'hasIPv6': c.ipv6?.isNotEmpty == true,
                'staticDhcp': c.dhcpStatic,
                'signal': c.signal ?? c.wireless?.signal,
                'band': AppLogger.identifier(c.wireless?.band),
                'rxRate': c.wireless?.rxRate,
                'txRate': c.wireless?.txRate,
              },
          ],
          'offline': s.offlineClients.length,
          'wans': s.wans.length,
          'radios': s.radios.length,
          'natRunning': s.natRunning,
          'ports': [
            for (final p in s.ports)
              {
                'port': AppLogger.identifier(p.name),
                'up': p.up,
                'speed': p.speed,
              },
          ],
        },
      },
      'connections' => {
        'loading': loadingConnections,
        'paused': connectionsPaused,
        'active': _connectionsActive,
        'matched': connections?.matched,
        'devices': connections?.devicesTotal,
        'returned': connections?.entries.length,
        'mode': connViewMode,
        'protocol': AppLogger.identifier(connFilterProto),
        'hasFilter': connFilterQuery.isNotEmpty,
      },
      'network' => {
        'loading': loadingNetwork,
        'error': networkError != null,
        'upnpRules': upnpRules.length,
        'interfaces': [
          for (final i in interfaces)
            {
              'name': AppLogger.identifier(i.name),
              'protocol': AppLogger.identifier(i.proto),
              'up': i.up,
              'pending': i.pending,
              'uptime': i.uptime,
              'ipv4': i.ipv4.length,
              'ipv6': i.ipv6.length,
            },
        ],
        'devices': [
          for (final d in deviceStatuses.values)
            {
              'name': AppLogger.identifier(d.name),
              'up': d.up,
              'carrier': d.carrier,
              'speed': d.speedMbps,
              'rxBytes': d.stats?.rxBytes,
              'txBytes': d.stats?.txBytes,
              'rxErrors': d.stats?.rxErrors,
              'txErrors': d.stats?.txErrors,
              'rxDropped': d.stats?.rxDropped,
              'txDropped': d.stats?.txDropped,
            },
        ],
        'wifi': [
          for (final w in wifiConfigs)
            {
              'device': AppLogger.identifier(w.deviceSection),
              'band': AppLogger.identifier(w.band),
              'disabled': w.disabled,
              'hidden': w.hidden,
              'clients': w.liveClients,
              'channel': w.liveChannel,
            },
        ],
      },
      'system' => {
        'loading': loadingSystem,
        'error': systemError != null,
        'logEntries': syslog.length,
        'services': [
          for (final svc in services)
            {
              'service': AppLogger.identifier(svc.name),
              'running': svc.running,
              'enabled': svc.enabled,
            },
        ],
      },
      'apps' => {
        'request': _appsRequest,
        'loaded': appsEverLoaded,
        'loading': loadingApps,
        'error': appsError != null,
        'proxyIpAvailable': proxyOutboundIp != null,
        'loadingProxyIp': loadingProxyIp,
        'plugins': [
          for (final p in plugins) {
            'id': p.id, 'enabled': p.enabled, 'pid': p.pid, 'manageable': p.manageable,
            'controllerVerified': p.controller != null, 'conflict': p.conflict,
          }
        ],
        'openclash': {
          'statusKnown': openClash.statusKnown,
          'installed': openClash.installed,
          'running': openClash.running,
          'enabled': openClash.enabled,
          'version': AppLogger.identifier(openClash.pluginVersion),
          'core': AppLogger.identifier(openClash.coreVersion),
          'mode': AppLogger.identifier(openClash.operationMode),
          'meta': openClash.metaCore,
        },
        'passwall': {
          'installed': passWall.installed,
          'running': passWall.running,
          'enabled': passWall.enabled,
          'backend': AppLogger.identifier(passWall.backend),
          'version': AppLogger.identifier(passWall.version),
          'nodes': passWall.nodeCount,
          'subscriptions': passWall.subscriptionCount,
        },
        'homeproxy': {
          'installed': homeProxy.installed,
          'running': homeProxy.running,
          'enabled': homeProxy.enabled,
          'server': homeProxy.serverRunning,
          'version': AppLogger.identifier(homeProxy.version),
          'core': AppLogger.identifier(homeProxy.coreVersion),
          'mode': AppLogger.identifier(homeProxy.routingMode),
        },
        'share': {
          'installed': networkShare.installed,
          'running': networkShare.running,
          'enabled': networkShare.enabled,
          'backend': networkShare.backend.name,
          'shares': networkShare.shares.length,
        },
        'uu': {
          'installed': uuBooster.installed,
          'running': uuBooster.running,
          'enabled': uuBooster.enabled,
          'config': AppLogger.identifier(uuBooster.configName),
          'serviceOnly': uuBooster.serviceOnly,
          'status': AppLogger.summary(uuBooster.status),
        },
        'other': [
          for (final a in installedApps)
            {
              'id': AppLogger.identifier(a.id),
              'service': AppLogger.identifier(a.serviceName),
              'enabled': a.enabled,
              'running': a.running,
            },
        ],
      },
      'realtime' => {
        'loading': loadingRealtimeStats,
        'error': realtimeStatsError != null,
        'loadPoints': realtimeStats.loadPoints.length,
        'interfacePoints': realtimeStats.interfacePoints.length,
        'wirelessPoints': realtimeStats.wirelessPoints.length,
        'conntrackPoints': realtimeStats.conntrackPoints.length,
      },
      'packages' => {
        'loading': loadingPackages,
        'error': packagesError != null,
        'backend': packageBackend.name,
        'packages': routerPackages.length,
        'mounts': packageMounts.length,
      },
      _ => const <String, Object?>{},
    };
    log.event('state.$section', {'session': _sessionGen, ...fields});
  }
}
