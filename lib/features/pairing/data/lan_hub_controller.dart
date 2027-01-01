import 'dart:async';
import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/logging/structured_file_logger.dart';
import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/oauth/oauth_config.dart';
import '../../../core/platform/pc_audio_vault.dart';
import '../../../core/platform/platform.dart';
import '../../home/data/voice_lifelog_coordinator.dart';
import '../../integrations/data/integration_settings.dart';
import '../domain/pairing_secrets.dart';
import 'lan_device_identity.dart';
import 'lan_providers.dart';

/// Lifecycle of the PC hub server.
enum LanHubStatus { stopped, starting, running, failed }

/// What the PC pairing screen shows: server status, addresses and the QR.
class LanHubState {
  const LanHubState({
    this.status = LanHubStatus.stopped,
    this.port = 0,
    this.addresses = const [],
    this.selectedHost,
    this.pairingCode = '',
    this.hubId = '',
    this.hubName = '',
    this.failure,
    this.firewallBlocked = false,
    this.fixingFirewall = false,
    this.firewallProfileLabel = '',
    this.firewallErrorDetail,
  });

  final LanHubStatus status;
  final int port;
  final List<String> addresses;
  final String? selectedHost;
  final String pairingCode;
  final String hubId;
  final String hubName;
  final LanFailureKind? failure;
  final bool firewallBlocked;
  final bool fixingFirewall;
  final String firewallProfileLabel;
  final String? firewallErrorDetail;

  /// The QR payload, or `null` while the hub cannot be reached by a phone.
  LanPairingPayload? get pairingPayload {
    final host = selectedHost;
    if (status != LanHubStatus.running || host == null) return null;
    return LanPairingPayload(
      host: host,
      port: port,
      pairingCode: pairingCode,
      hubId: hubId,
      hubName: hubName,
    );
  }

  LanHubState copyWith({
    LanHubStatus? status,
    int? port,
    List<String>? addresses,
    String? selectedHost,
    String? pairingCode,
    String? hubId,
    String? hubName,
    LanFailureKind? failure,
    bool clearFailure = false,
    bool? firewallBlocked,
    bool? fixingFirewall,
    String? firewallProfileLabel,
    String? firewallErrorDetail,
    bool clearFirewallError = false,
  }) {
    return LanHubState(
      status: status ?? this.status,
      port: port ?? this.port,
      addresses: addresses ?? this.addresses,
      selectedHost: selectedHost ?? this.selectedHost,
      pairingCode: pairingCode ?? this.pairingCode,
      hubId: hubId ?? this.hubId,
      hubName: hubName ?? this.hubName,
      failure: clearFailure ? null : (failure ?? this.failure),
      firewallBlocked: firewallBlocked ?? this.firewallBlocked,
      fixingFirewall: fixingFirewall ?? this.fixingFirewall,
      firewallProfileLabel: firewallProfileLabel ?? this.firewallProfileLabel,
      firewallErrorDetail: clearFirewallError
          ? null
          : (firewallErrorDetail ?? this.firewallErrorDetail),
    );
  }
}

/// PC hub: runs the LAN server, owns the one-time pairing code, registers
/// phones and merges the data they send.
class LanHubController extends Notifier<LanHubState>
    implements LanRequestHandler {
  late PairingCodeGate _gate;
  String _resolvedGoogleServerClientId = '';
  Timer? _heartbeatTimer;

  LanSyncService get _service => ref.read(lanSyncServiceProvider);
  TdayStore get _store => ref.read(tdayStoreProvider);

  @override
  LanHubState build() {
    _gate = PairingCodeGate(
      secrets: ref.read(pairingSecretsProvider),
      codeLength: LanProtocol.pairingCodeLength,
    );
    ref.onDispose(() {
      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;
    });
    return LanHubState(pairingCode: _gate.code);
  }

  /// Starts the server (no-op when it already runs) and finds LAN addresses.
  Future<void> start() async {
    if (state.status case LanHubStatus.running || LanHubStatus.starting) {
      return;
    }
    state = state.copyWith(status: LanHubStatus.starting, clearFailure: true);
    try {
      final port = await _service.startServer(handler: this);
      final addresses = await _service.listLanAddresses();
      final name = await _service.localDeviceName();
      try {
        final oauthCfg = await OAuthClientConfig.resolve(
          secretStore: ref.read(secretStoreProvider),
        );
        _resolvedGoogleServerClientId = oauthCfg.googleServerClientId;
      } catch (_) {
        _resolvedGoogleServerClientId = '';
      }
      state = state.copyWith(
        status: LanHubStatus.running,
        port: port,
        addresses: addresses,
        selectedHost: addresses.isEmpty ? null : addresses.first,
        hubId: ensureLocalDeviceId(_store, ref.read(pairingSecretsProvider)),
        hubName: name,
      );
      unawaited(_checkFirewall(port));
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => recomputeLanConnection(),
      );
      recomputeLanConnection();
      TdayLog.info(
        'LanHubController.start',
        'LAN hub started on port $port (${addresses.length} addresses)',
      );
    } on LanSyncException catch (e) {
      TdayLog.error('LanHubController.start', 'LAN hub failed', error: e);
      state = state.copyWith(status: LanHubStatus.failed, failure: e.kind);
    } on Object catch (e, st) {
      TdayLog.error(
        'LanHubController.start',
        'LAN hub crashed',
        error: e,
        stack: st,
      );
      developer.log('Hub start failed: ${e.runtimeType}', name: 'tday.lan');
      state = state.copyWith(
        status: LanHubStatus.failed,
        failure: LanFailureKind.unreachable,
      );
    }
  }

  /// Re-reads the network addresses (Wi-Fi changed, cable plugged in).
  Future<void> refreshAddresses() async {
    final addresses = await _service.listLanAddresses();
    final current = state.selectedHost;
    state = LanHubState(
      status: state.status,
      port: state.port,
      addresses: addresses,
      selectedHost: addresses.contains(current)
          ? current
          : (addresses.isEmpty ? null : addresses.first),
      pairingCode: state.pairingCode,
      hubId: state.hubId,
      hubName: state.hubName,
      failure: state.failure,
      firewallBlocked: state.firewallBlocked,
      fixingFirewall: state.fixingFirewall,
      firewallProfileLabel: state.firewallProfileLabel,
      firewallErrorDetail: state.firewallErrorDetail,
    );
    if (state.port > 0) {
      unawaited(_checkFirewall(state.port));
    }
  }

  Future<void> _checkFirewall(int port) async {
    final fw = await WindowsFirewallHelper.checkHubFirewall(port: port);
    state = state.copyWith(
      firewallBlocked: fw.isBlockedOnActiveProfile,
      firewallProfileLabel: fw.activeCategoriesLabel,
      clearFirewallError: !fw.isBlockedOnActiveProfile,
    );
  }

  /// Opens the Windows UAC prompt to allow inbound Tday LAN traffic on
  /// Private, Public, and Domain profiles.
  Future<bool> allowWindowsFirewall() async {
    final port = state.port > 0 ? state.port : kTdayDefaultLanPort;
    state = state.copyWith(fixingFirewall: true, clearFirewallError: true);
    final result = await WindowsFirewallHelper.requestAllowFirewallWithDetail(
      port: port,
    );
    state = state.copyWith(
      fixingFirewall: false,
      firewallBlocked: !result.allowed,
      firewallErrorDetail: result.allowed ? null : result.errorDetail,
      clearFirewallError: result.allowed,
    );
    return result.allowed;
  }

  /// Shows the QR for [host] when the PC has several network adapters.
  void selectHost(String host) {
    if (!state.addresses.contains(host)) return;
    state = state.copyWith(selectedHost: host);
  }

  /// Invalidates the current QR/code and shows a new one.
  void regenerateCode() {
    _gate.rotate();
    state = state.copyWith(pairingCode: _gate.code);
  }

  @override
  FutureOr<LanPairGrant?> onPair(LanPairRequest request, String remoteHost) {
    final accepted = _gate.consume(request.pairingCode);
    state = state.copyWith(pairingCode: _gate.code);
    if (!accepted) {
      TdayLog.warning(
        'LanHubController.onPair',
        'Rejected pairing code from $remoteHost',
      );
      return null;
    }
    TdayLog.info(
      'LanHubController.onPair',
      'Paired device ${request.deviceName} (${request.platform}) from $remoteHost',
    );
    final token = ref.read(pairingSecretsProvider).newAuthToken();
    final nowUtc = ref.read(lanClockProvider)();
    _store.upsertPairedDevice(
      PairedDevice(
        id: request.deviceId,
        name: request.deviceName,
        platform: request.platform,
        host: remoteHost,
        port: 0,
        authToken: token,
        lastSyncedAtUtc: nowUtc,
        isConnected: true,
      ),
    );
    if (!_store.appSettings.isLanConnected) {
      _store.updateAppSettings(
        _store.appSettings.copyWith(isLanConnected: true),
      );
    }
    return LanPairGrant(
      hubId: state.hubId,
      hubName: state.hubName,
      authToken: token,
    );
  }

  /// Recomputes each paired device's connection status based on [timeout]
  /// and updates [AppSettings.isLanConnected].
  void recomputeLanConnection({Duration timeout = const Duration(minutes: 7)}) {
    final nowUtc = ref.read(lanClockProvider)();
    var anyConnected = false;
    for (final device in _store.pairedDevices) {
      final last = device.lastSyncedAtUtc;
      final connected = last != null && nowUtc.difference(last) < timeout;
      if (connected) anyConnected = true;
      if (device.isConnected != connected) {
        _store.upsertPairedDevice(device.copyWith(isConnected: connected));
      }
    }
    if (_store.appSettings.isLanConnected != anyConnected) {
      _store.updateAppSettings(
        _store.appSettings.copyWith(isLanConnected: anyConnected),
      );
    }
  }

  /// Removes a paired device from the store and updates connection status.
  void removePairedDevice(String id) {
    _store.removePairedDevice(id);
    recomputeLanConnection();
  }

  PairedDevice? _authenticateDevice(String authToken) {
    return _store.pairedDevices
        .where(
          (d) =>
              d.authToken.isNotEmpty &&
              PairingSecrets.constantTimeEquals(d.authToken, authToken),
        )
        .firstOrNull;
  }

  @override
  FutureOr<Map<String, Object?>?> onSync({
    required String authToken,
    required Map<String, Object?> payload,
    required String remoteHost,
  }) {
    final device = _authenticateDevice(authToken);
    if (device == null) return null;
    final merged = _store.mergeSyncPayload(payload);
    final remoteInt = TdayStoreSyncHelper.extractIntegrationSettings(payload);
    if (remoteInt != null) {
      unawaited(_applyRemoteIntegrationSettings(remoteInt));
    }
    _store.upsertPairedDevice(
      device.copyWith(
        host: remoteHost.isEmpty ? device.host : remoteHost,
        lastSyncedAtUtc: ref.read(lanClockProvider)(),
        isConnected: true,
      ),
    );
    final settings = _store.appSettings;
    if (!settings.isLanConnected) {
      _store.updateAppSettings(settings.copyWith(isLanConnected: true));
    }
    return {
      ..._store.buildSyncPayload(
        integrationSettings: _buildOutgoingIntegrationSettingsJson(),
      ),
      'acceptedCount': merged.acceptedCount,
      'protectedCount': merged.protectedCount,
    };
  }

  @override
  FutureOr<List<String>?> onMissingAudioChunks({
    required String authToken,
    required List<String> chunkIds,
    required String remoteHost,
  }) async {
    if (_authenticateDevice(authToken) == null) return null;
    return ref.read(pcAudioVaultProvider).missingChunkIds(chunkIds);
  }

  @override
  FutureOr<Map<String, Object?>?> onAudioChunkUpload({
    required String authToken,
    required String chunkId,
    required String? expectedSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
    required String remoteHost,
  }) async {
    if (_authenticateDevice(authToken) == null) return null;
    final chunk = VoiceCaptureChunk.fromJson({
      ...meta,
      'chunkId': chunkId,
      if (expectedSha256 != null && expectedSha256.isNotEmpty)
        'audioSha256': expectedSha256,
    });
    final updated = await ref
        .read(voiceLifelogCoordinatorProvider)
        .processIncomingChunk(
          chunk: chunk,
          rawAudioBytes: Uint8List.fromList(bytes),
        );
    return {
      'chunkId': updated.id,
      'syncState': updated.syncState.name,
      if (updated.transcribedAtUtc != null)
        'transcribedAtUtc': updated.transcribedAtUtc!.toUtc().toIso8601String(),
    };
  }

  Map<String, Object?> _buildOutgoingIntegrationSettingsJson() {
    final json = ref.read(integrationSettingsProvider).toJson();
    final override = json['googleServerClientIdOverride'] as String?;
    if ((override == null || override.trim().isEmpty) &&
        _resolvedGoogleServerClientId.isNotEmpty) {
      json['googleServerClientIdOverride'] = _resolvedGoogleServerClientId;
    }
    return json;
  }

  Future<void> _applyRemoteIntegrationSettings(
    Map<String, Object?> remoteInt,
  ) async {
    final changed = await ref
        .read(integrationSettingsProvider.notifier)
        .mergeRemoteJson(remoteInt);
    if (!changed) return;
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

/// See [LanHubController].
final lanHubProvider = NotifierProvider<LanHubController, LanHubState>(
  LanHubController.new,
);
