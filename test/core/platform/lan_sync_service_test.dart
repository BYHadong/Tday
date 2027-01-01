import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/lan_address_picker.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('LanHostGuard', () {
    test('allows loopback and RFC1918 private addresses', () {
      expect(LanHostGuard.isAllowedLanHost('127.0.0.1'), isTrue);
      expect(LanHostGuard.isAllowedLanHost('localhost'), isTrue);
      expect(LanHostGuard.isAllowedLanHost('10.0.0.5'), isTrue);
      expect(LanHostGuard.isAllowedLanHost('172.16.0.1'), isTrue);
      expect(LanHostGuard.isAllowedLanHost('172.31.255.254'), isTrue);
      expect(LanHostGuard.isAllowedLanHost('192.168.1.42'), isTrue);
    });

    test('rejects external public hosts', () {
      expect(LanHostGuard.isAllowedLanHost('8.8.8.8'), isFalse);
      expect(LanHostGuard.isAllowedLanHost('172.32.0.1'), isFalse);
      expect(LanHostGuard.isAllowedLanHost('api.openai.com'), isFalse);
      expect(
        () => LanHostGuard.assertAllowedUri(Uri.parse('https://example.com')),
        throwsA(isA<LanSyncException>()),
      );
    });
  });

  group('LanPairingPayload', () {
    const payload = LanPairingPayload(
      host: '192.168.0.15',
      port: kTdayDefaultLanPort,
      pairingCode: '482913',
      hubId: 'dev_pc01',
      hubName: 'DESKTOP-HOME',
    );

    test('encodes and decodes QR pairing payload', () {
      final qr = payload.encodeQr();
      expect(LanPairingPayload.looksLikePairingUri(qr), isTrue);
      final decoded = LanPairingPayload.decodeQr(qr);
      expect(decoded.host, '192.168.0.15');
      expect(decoded.port, kTdayDefaultLanPort);
      expect(decoded.pairingCode, '482913');
      expect(decoded.hubId, 'dev_pc01');
      expect(decoded.hubName, 'DESKTOP-HOME');
      expect(decoded.hubUri.toString(), 'http://192.168.0.15:42817');
    });

    test('rejects non-Tday, corrupted and public-host QR codes', () {
      expect(
        () => LanPairingPayload.decodeQr('https://example.com'),
        throwsFormatException,
      );
      expect(
        () => LanPairingPayload.decodeQr('tday://pair?v=2&data=%%%'),
        throwsFormatException,
      );
      final public = const LanPairingPayload(
        host: '8.8.8.8',
        port: 42817,
        pairingCode: '123456',
        hubId: 'x',
        hubName: 'x',
      ).encodeQr();
      expect(
        () => LanPairingPayload.decodeQr(public),
        throwsA(isA<LanSyncException>()),
      );
    });

    test('default LAN port avoids 53317 and 49152..65535', () {
      expect(kTdayDefaultLanPort, isNot(53317));
      expect(kTdayDefaultLanPort < 49152, isTrue);
    });
  });

  group('LanAddressPicker', () {
    test('drops virtual adapters and ranks home-router ranges first', () {
      final ranked = LanAddressPicker.rank(const [
        LanAddressCandidate('vEthernet (WSL)', '172.20.80.1'),
        LanAddressCandidate('Ethernet', '10.0.0.7'),
        LanAddressCandidate('Wi-Fi', '192.168.0.12'),
        LanAddressCandidate('Tailscale', '100.64.0.3'),
        LanAddressCandidate('Loopback', '127.0.0.1'),
        LanAddressCandidate('Wi-Fi', '192.168.0.12'),
      ]);
      expect(ranked, ['192.168.0.12', '10.0.0.7']);
    });

    test('prioritizes wired Ethernet ahead of ICS 192.168.137.x and drops Wi-Fi Direct virtual adapters', () {
      final ranked = LanAddressPicker.rank(const [
        LanAddressCandidate('로컬 영역 연결* 1', '192.168.137.1'),
        LanAddressCandidate('Local Area Connection* 2', '192.168.137.2'),
        LanAddressCandidate('Radmin VPN', '10.1.1.1'),
        LanAddressCandidate('Unknown Adapter', '192.168.137.5'),
        LanAddressCandidate('이더넷', '192.168.0.15'),
        LanAddressCandidate('Ethernet', '192.168.0.16'),
      ]);
      expect(ranked, ['192.168.0.15', '192.168.0.16', '192.168.137.5']);
    });
  });

  group('SyncConflictResolver', () {
    test('user-edited record is never overwritten by AI draft', () {
      final local = SyncRecordMeta(
        id: 'r1',
        updatedAtUtc: DateTime.utc(2026, 12, 12, 10),
        sourceVersion: SyncSourceVersion.userEdited,
      );
      final remote = SyncRecordMeta(
        id: 'r1',
        updatedAtUtc: DateTime.utc(2026, 12, 12, 12),
        sourceVersion: SyncSourceVersion.aiDraft,
      );
      expect(
        SyncConflictResolver.resolve(local: local, remote: remote),
        SyncConflictResolution.keepUserEditAsPrimaryWithAiSuggestion,
      );
    });

    test('two user edits resolve to latest updatedAtUtc', () {
      final local = SyncRecordMeta(
        id: 'r2',
        updatedAtUtc: DateTime.utc(2026, 12, 12, 10),
        sourceVersion: SyncSourceVersion.userEdited,
      );
      final remote = SyncRecordMeta(
        id: 'r2',
        updatedAtUtc: DateTime.utc(2026, 12, 12, 11),
        sourceVersion: SyncSourceVersion.userEdited,
      );
      expect(
        SyncConflictResolver.resolve(local: local, remote: remote),
        SyncConflictResolution.acceptRemote,
      );
    });
  });

  group('IoLanSyncService', () {
    late LanSyncService service;
    late _FakeHandler handler;
    late Uri hub;

    setUp(() async {
      service = createLanSyncService();
      handler = _FakeHandler();
      final port = await service.startServer(
        preferredPort: 0,
        handler: handler,
      );
      hub = Uri.parse('http://127.0.0.1:$port');
    });

    tearDown(() => service.stopServer());

    test('pairs with the right code and returns the grant', () async {
      final grant = await service.requestPairing(
        hubUri: hub,
        request: const LanPairRequest(
          pairingCode: '111111',
          deviceId: 'phone1',
          deviceName: 'Galaxy',
          platform: 'android',
        ),
      );
      expect(grant.authToken, 'token-1');
      expect(handler.pairedFrom, '127.0.0.1');
    });

    test('a wrong pairing code fails as pairingRejected', () async {
      await expectLater(
        service.requestPairing(
          hubUri: hub,
          request: const LanPairRequest(
            pairingCode: '000000',
            deviceId: 'phone1',
            deviceName: 'Galaxy',
            platform: 'android',
          ),
        ),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.kind,
            'kind',
            LanFailureKind.pairingRejected,
          ),
        ),
      );
    });

    test('sync with the token returns the hub reply', () async {
      final reply = await service.sendSyncPayload(
        hubUri: hub,
        authToken: 'token-1',
        payload: {'a': 1, 'b': 2},
      );
      expect(reply['received'], 2);
    });

    test('sync with an unknown token fails as unauthorized', () async {
      await expectLater(
        service.sendSyncPayload(
          hubUri: hub,
          authToken: 'stolen',
          payload: const {},
        ),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.kind,
            'kind',
            LanFailureKind.unauthorized,
          ),
        ),
      );
    });

    test('an offline hub fails as unreachable', () async {
      await service.stopServer();
      await expectLater(
        service.sendSyncPayload(
          hubUri: hub,
          authToken: 'token-1',
          payload: const {},
        ),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.kind,
            'kind',
            LanFailureKind.unreachable,
          ),
        ),
      );
    });
  });
}

class _FakeHandler implements LanRequestHandler {
  String? pairedFrom;

  @override
  LanPairGrant? onPair(LanPairRequest request, String remoteHost) {
    if (request.pairingCode != '111111') return null;
    pairedFrom = remoteHost;
    return const LanPairGrant(
      hubId: 'hub',
      hubName: 'PC',
      authToken: 'token-1',
    );
  }

  @override
  Map<String, Object?>? onSync({
    required String authToken,
    required Map<String, Object?> payload,
    required String remoteHost,
  }) {
    if (authToken != 'token-1') return null;
    return {'received': payload.length};
  }

  @override
  List<String>? onMissingAudioChunks({
    required String authToken,
    required List<String> chunkIds,
    required String remoteHost,
  }) => authToken == 'token-1' ? chunkIds : null;

  @override
  Map<String, Object?>? onAudioChunkUpload({
    required String authToken,
    required String chunkId,
    required String? expectedSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
    required String remoteHost,
  }) => authToken == 'token-1'
      ? {'chunkId': chunkId, 'bytes': bytes.length}
      : null;
}
