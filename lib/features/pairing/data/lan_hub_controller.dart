import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';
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
  });

  final LanHubStatus status;
  final int port;
  final List<String> addresses;
  final String? selectedHost;
  final String pairingCode;
  final String hubId;
  final String hubName;
  final LanFailureKind? failure;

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
    );
  }
}

/// PC hub: runs the LAN server, owns the one-time pairing code, registers
/// phones and merges the data they send.
class LanHubController extends Notifier<LanHubState>
    implements LanRequestHandler {
  late PairingCodeGate _gate;

  LanSyncService get _service => ref.read(lanSyncServiceProvider);
  TdayStore get _store => ref.read(tdayStoreProvider);

  @override
  LanHubState build() {
    _gate = PairingCodeGate(
      secrets: ref.read(pairingSecretsProvider),
      codeLength: LanProtocol.pairingCodeLength,
    );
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
      state = state.copyWith(
        status: LanHubStatus.running,
        port: port,
        addresses: addresses,
        selectedHost: addresses.isEmpty ? null : addresses.first,
        hubId: ensureLocalDeviceId(_store, ref.read(pairingSecretsProvider)),
        hubName: name,
      );
    } on LanSyncException catch (e) {
      state = state.copyWith(status: LanHubStatus.failed, failure: e.kind);
    } on Object catch (e) {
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
    );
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
    if (!accepted) return null;
    final token = ref.read(pairingSecretsProvider).newAuthToken();
    _store.upsertPairedDevice(
      PairedDevice(
        id: request.deviceId,
        name: request.deviceName,
        platform: request.platform,
        host: remoteHost,
        port: 0,
        authToken: token,
        isConnected: true,
      ),
    );
    return LanPairGrant(
      hubId: state.hubId,
      hubName: state.hubName,
      authToken: token,
    );
  }

  @override
  FutureOr<Map<String, Object?>?> onSync({
    required String authToken,
    required Map<String, Object?> payload,
    required String remoteHost,
  }) {
    final device = _store.pairedDevices
        .where(
          (d) =>
              d.authToken.isNotEmpty &&
              PairingSecrets.constantTimeEquals(d.authToken, authToken),
        )
        .firstOrNull;
    if (device == null) return null;
    final merged = _store.mergeSyncPayload(payload);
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
      ..._store.buildSyncPayload(),
      'acceptedCount': merged.acceptedCount,
      'protectedCount': merged.protectedCount,
    };
  }
}

/// See [LanHubController].
final lanHubProvider = NotifierProvider<LanHubController, LanHubState>(
  LanHubController.new,
);
