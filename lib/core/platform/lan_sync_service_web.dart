import 'lan_sync_service.dart';

LanSyncService createLanSyncServiceImpl() => WebLanSyncService();

/// Web build of [LanSyncService]: browsers cannot open a LAN server or reach
/// the hub over plain HTTP, so every network call fails as unsupported.
class WebLanSyncService implements LanSyncService {
  static const LanSyncException _unsupported = LanSyncException(
    'LAN sync is not supported on Web.',
    kind: LanFailureKind.unsupported,
  );

  @override
  int get boundPort => 0;

  @override
  bool get isRunning => false;

  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    required LanRequestHandler handler,
  }) async {
    throw _unsupported;
  }

  @override
  Future<void> stopServer() async {}

  @override
  Future<LanPairGrant> requestPairing({
    required Uri hubUri,
    required LanPairRequest request,
  }) async {
    LanHostGuard.assertAllowedUri(hubUri);
    throw _unsupported;
  }

  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri hubUri,
    required String authToken,
    required Map<String, Object?> payload,
  }) async {
    LanHostGuard.assertAllowedUri(hubUri);
    throw _unsupported;
  }

  @override
  Future<List<String>> findMissingAudioChunks({
    required Uri hubUri,
    required String authToken,
    required List<String> chunkIds,
  }) async {
    LanHostGuard.assertAllowedUri(hubUri);
    throw _unsupported;
  }

  @override
  Future<Map<String, Object?>> uploadAudioChunk({
    required Uri hubUri,
    required String authToken,
    required String chunkId,
    required String audioSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
  }) async {
    LanHostGuard.assertAllowedUri(hubUri);
    throw _unsupported;
  }

  @override
  Future<List<String>> listLanAddresses() async => const [];

  @override
  Future<String> localDeviceName() async => 'Tday Web';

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
