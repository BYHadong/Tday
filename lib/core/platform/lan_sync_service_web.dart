import 'dart:async';

import 'lan_sync_service.dart';

LanSyncService createLanSyncServiceImpl() => WebLanSyncService();

/// Web-safe stub for [LanSyncService].
class WebLanSyncService implements LanSyncService {
  @override
  int get boundPort => 0;

  @override
  bool get isRunning => false;

  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    FutureOr<Map<String, Object?>> Function(Map<String, Object?> payload)?
    onSyncPayload,
  }) async {
    throw const LanSyncException('LAN sync server is not supported on Web.');
  }

  @override
  Future<void> stopServer() async {}

  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri peerUri,
    required Map<String, Object?> payload,
    String? pinnedCertSha256,
  }) async {
    LanHostGuard.assertAllowedUri(peerUri);
    throw const LanSyncException('LAN sync client is not supported on Web.');
  }

  @override
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  }) async {
    return const LanDiagnostics(
      isPortAvailable: false,
      apIsolationSuspected: false,
      vpnActive: false,
      firewallBlocked: false,
      summary: 'LAN diagnostics unavailable on Web.',
    );
  }
}
