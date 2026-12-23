import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/platform.dart';
import '../../integrations/data/integration_settings.dart';
import 'collected_data_ingest.dart';
import 'lan_device_identity.dart';
import 'lan_providers.dart';

/// Result of a phone-side pairing or sync attempt, shown as a message.
sealed class LanClientOutcome {
  const LanClientOutcome();
}

/// Pairing with [hubName] succeeded.
class LanPaired extends LanClientOutcome {
  const LanPaired(this.hubName);
  final String hubName;
}

/// Sync finished; [received] records came back from the PC.
class LanSynced extends LanClientOutcome {
  const LanSynced({required this.received});
  final int received;
}

/// No PC is paired yet.
class LanNoHub extends LanClientOutcome {
  const LanNoHub();
}

/// The call failed for [kind].
class LanFailed extends LanClientOutcome {
  const LanFailed(this.kind);
  final LanFailureKind kind;
}

/// Platform value sent to the hub for this phone.
const String _phonePlatform = 'android';

/// Platform value stored for a paired PC hub.
const String hubPlatform = 'desktop';

/// Phone side of LAN sync: pairs with a PC hub from its QR and sends the
/// collected data. The state is `true` while a request is running.
class LanClientController extends Notifier<bool> {
  LanSyncService get _service => ref.read(lanSyncServiceProvider);
  TdayStore get _store => ref.read(tdayStoreProvider);

  @override
  bool build() => false;

  /// The paired PC hub, if any.
  PairedDevice? get pairedHub => _store.pairedDevices
      .where((d) => d.platform == hubPlatform && d.authToken.isNotEmpty)
      .firstOrNull;

  /// Pairs with the hub described by a scanned or typed [payload].
  Future<LanClientOutcome> pair(LanPairingPayload payload) {
    return _run(() async {
      final grant = await _service.requestPairing(
        hubUri: payload.hubUri,
        request: LanPairRequest(
          pairingCode: payload.pairingCode,
          deviceId: ensureLocalDeviceId(
            _store,
            ref.read(pairingSecretsProvider),
          ),
          deviceName: await _service.localDeviceName(),
          platform: _phonePlatform,
        ),
      );
      _replaceHub(
        PairedDevice(
          id: grant.hubId,
          name: grant.hubName.isEmpty ? payload.hubName : grant.hubName,
          platform: hubPlatform,
          host: payload.host,
          port: payload.port,
          authToken: grant.authToken,
          isConnected: true,
        ),
      );
      return LanPaired(grant.hubName);
    });
  }

  /// Moves collected notifications/visits into the store, then exchanges
  /// data with the paired hub. Local data is kept when the hub is offline
  /// and goes out with the next sync.
  Future<LanClientOutcome> syncNow() {
    return _run(() async {
      await ingestCollectedData(_store, ref.read(collectorBridgeProvider));
      final hub = pairedHub;
      if (hub == null) return const LanNoHub();
      try {
        final intNotifier = ref.read(integrationSettingsProvider.notifier);
        final intSettings = await intNotifier.ensureLoaded();
        final reply = await _service.sendSyncPayload(
          hubUri: Uri(scheme: 'http', host: hub.host, port: hub.port),
          authToken: hub.authToken,
          payload: _store.buildSyncPayload(
            integrationSettings: intSettings.toJson(),
          ),
        );
        final merged = _store.mergeSyncPayload(reply);
        final remoteInt = TdayStoreSyncHelper.extractIntegrationSettings(reply);
        if (remoteInt != null) {
          final changed = await intNotifier.mergeRemoteJson(remoteInt);
          if (changed) {
            try {
              final updated = ref.read(integrationSettingsProvider);
              final scheduler = ref.read(cloudBackupSchedulerProvider.notifier);
              await scheduler.setTargetEnabled(
                CloudBackupTargetId.googleDrive,
                updated.googleDriveBackupEnabled,
                syncSettings: false,
              );
              await scheduler.setTargetEnabled(
                CloudBackupTargetId.oneDrive,
                updated.oneDriveBackupEnabled,
                syncSettings: false,
              );
            } catch (_) {
              // Ignore missing secretStore binding in headless unit tests.
            }
          }
        }
        _markHub(hub, connected: true);
        return LanSynced(received: merged.acceptedCount);
      } on LanSyncException {
        _markHub(hub, connected: false);
        rethrow;
      }
    });
  }

  /// Forgets the paired hub; the PC keeps its entry until removed there.
  void unpair(String hubId) {
    _store.removePairedDevice(hubId);
    _setLanConnected(false);
  }

  Future<LanClientOutcome> _run(
    Future<LanClientOutcome> Function() body,
  ) async {
    if (state) return const LanFailed(LanFailureKind.badResponse);
    state = true;
    try {
      return await body();
    } on LanSyncException catch (e) {
      return LanFailed(e.kind);
    } finally {
      state = false;
    }
  }

  void _replaceHub(PairedDevice hub) {
    for (final old in _store.pairedDevices.where(
      (d) => d.platform == hubPlatform && d.id != hub.id,
    )) {
      _store.removePairedDevice(old.id);
    }
    _store.upsertPairedDevice(hub);
  }

  void _markHub(PairedDevice hub, {required bool connected}) {
    _store.upsertPairedDevice(
      hub.copyWith(
        isConnected: connected,
        lastSyncedAtUtc: connected ? ref.read(lanClockProvider)() : null,
      ),
    );
    _setLanConnected(connected);
  }

  void _setLanConnected(bool connected) {
    final settings = _store.appSettings;
    if (settings.isLanConnected == connected) return;
    _store.updateAppSettings(settings.copyWith(isLanConnected: connected));
  }
}

/// See [LanClientController].
final lanClientProvider = NotifierProvider<LanClientController, bool>(
  LanClientController.new,
);
