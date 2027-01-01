import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/data/data.dart';
import '../core/logging/structured_file_logger.dart';
import '../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../core/platform/platform.dart';
import '../core/services/telemetry_session_coalescer.dart';
import '../features/pairing/data/collected_data_ingest.dart';
import '../features/pairing/data/lan_client_controller.dart';
import '../features/pairing/data/lan_hub_controller.dart';
import '../features/pairing/data/lan_providers.dart';
import '../theme/tday_theme.dart';
import 'app_lock.dart';
import 'tday_router.dart';

/// Root Tday application widget.
///
/// Must sit under a `ProviderScope` (see `main.dart`). Navigation is owned by
/// [tdayRouterProvider]; this widget only applies the theme and locks the app
/// again when it comes back from the background, unless it is returning from
/// a system screen it opened itself (see [ExternalActivity]).
class TdayApp extends ConsumerStatefulWidget {
  const TdayApp({super.key});

  @override
  ConsumerState<TdayApp> createState() => _TdayAppState();
}

class _TdayAppState extends ConsumerState<TdayApp> with WidgetsBindingObserver {
  StreamSubscription<String>? _watchChunkSub;
  StreamSubscription<bool>? _trayTrackingSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      final store = ref.read(tdayStoreProvider);
      final prevVersion = store.appSettings.lastSeenAppVersion;
      if (prevVersion.isEmpty) {
        store.updateAppSettings(
          store.appSettings.copyWith(lastSeenAppVersion: kTdayAppVersion),
        );
      } else if (AppUpdateService.compareVersions(
            kTdayAppVersion,
            prevVersion,
          ) >
          0) {
        TdayLog.info(
          'TdayApp.upgrade',
          'App upgraded from v$prevVersion to v$kTdayAppVersion',
        );
        store.updateAppSettings(
          store.appSettings.copyWith(lastSeenAppVersion: kTdayAppVersion),
        );
      }
    });
    // A PC is the LAN hub while Tday runs, so a paired phone can sync any
    // time, not only while the pairing screen is open.
    if (ref.read(lanRoleProvider) == LanRole.hub) {
      Future.microtask(() async {
        unawaited(ref.read(lanHubProvider.notifier).start());
        final pcBridge = ref.read(pcCollectorBridgeProvider);
        final store = ref.read(tdayStoreProvider);
        final s = store.appSettings;
        await pcBridge.configure(
          trackingEnabled: s.pcActivityTelemetryEnabled,
          minimizeToTrayOnClose: s.pcMinimizeToTrayOnClose,
          excludedExecutables: s.pcExcludedExecutables,
        );
        if (s.pcLaunchAtStartup) {
          await pcBridge.setLaunchAtStartup(true);
        }
        _trayTrackingSub = pcBridge.onTrackingToggledFromTray.listen((enabled) {
          store.updateAppSettings(
            store.appSettings.copyWith(pcActivityTelemetryEnabled: enabled),
          );
        });
        if (s.pcActivityTelemetryEnabled) {
          final now = DateTime.now().toUtc();
          final powerEvents = await pcBridge.queryPowerEvents(
            startUtcMs: now
                .subtract(const Duration(hours: 48))
                .millisecondsSinceEpoch,
            endUtcMs: now.millisecondsSinceEpoch,
          );
          final queued = await pcBridge.drainPcActivitySessions();
          final coalesced = TelemetrySessionCoalescer.coalesce([
            ...powerEvents,
            ...queued,
          ]);
          if (coalesced.isNotEmpty) {
            store.upsertDeviceActivitySessions(coalesced);
            store.pruneOldDeviceActivitySessions(retainDays: 30);
          }
        }
      });
    } else if (ref.read(lanRoleProvider) == LanRole.client) {
      final bridge = ref.read(collectorBridgeProvider);
      _watchChunkSub = bridge.onWatchVoiceChunkReceived.listen((_) {
        unawaited(ingestCollectedData(ref.read(tdayStoreProvider), bridge));
      });
      Future.microtask(() async {
        await ingestCollectedData(ref.read(tdayStoreProvider), bridge);
        if (ref.read(lanClientProvider.notifier).pairedHub != null) {
          unawaited(ref.read(lanClientProvider.notifier).syncNow());
        }
        ref.read(lanClientProvider.notifier).startHeartbeat();
      });
    }
    Future.microtask(() {
      ref.read(cloudBackupSchedulerProvider.notifier).onAppStart();
      unawaited(ref.read(googleDriveLiveSyncProvider.notifier).syncNow());
    });
  }

  @override
  void dispose() {
    _watchChunkSub?.cancel();
    _trayTrackingSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Set once the app has really left the screen (`hidden`/`paused`), so a
  /// brief `inactive` (notification shade, permission dialog) does not lock.
  bool _wentToBackground = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _wentToBackground = true;
        if (ref.read(lanRoleProvider) == LanRole.client) {
          ref.read(lanClientProvider.notifier).stopHeartbeat();
        }
        TdayLog.info('TdayApp.lifecycle', 'App paused/hidden');
      case AppLifecycleState.resumed:
        TdayLog.info('TdayApp.lifecycle', 'App resumed');
        final returnedFromAppTrip = externalActivity.takeReturn();
        if (_wentToBackground && !returnedFromAppTrip) {
          ref.read(appLockProvider.notifier).lockIfEnabled();
        }
        _wentToBackground = false;
        Future.microtask(() async {
          ref.read(cloudBackupSchedulerProvider.notifier).onAppResume();
          if (ref.read(lanRoleProvider) == LanRole.client) {
            await ingestCollectedData(
              ref.read(tdayStoreProvider),
              ref.read(collectorBridgeProvider),
            );
            if (ref.read(lanClientProvider.notifier).pairedHub != null) {
              unawaited(ref.read(lanClientProvider.notifier).syncNow());
            }
            ref.read(lanClientProvider.notifier).startHeartbeat();
          }
          unawaited(
            ref.read(googleDriveLiveSyncProvider.notifier).onAppResume(),
          );
        });
      case AppLifecycleState.detached:
        if (ref.read(lanRoleProvider) == LanRole.client) {
          ref.read(lanClientProvider.notifier).stopHeartbeat();
        }
        TdayLog.info('TdayApp.lifecycle', 'App detached; flushing logs');
        unawaited(TdayLog.flush());
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(tdayStoreProvider.select((s) => s.themeMode));
    return MaterialApp.router(
      title: 'Tday',
      debugShowCheckedModeBanner: false,
      theme: TdayTheme.light,
      darkTheme: TdayTheme.dark,
      themeMode: themeMode,
      routerConfig: ref.watch(tdayRouterProvider),
    );
  }
}
