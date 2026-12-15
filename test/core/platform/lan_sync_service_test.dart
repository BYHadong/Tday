import 'package:flutter_test/flutter_test.dart';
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
    test('encodes and decodes QR pairing payload', () {
      const payload = LanPairingPayload(
        host: '192.168.0.15',
        port: kTdayDefaultLanPort,
        certSha256: 'abc123def456',
        deviceId: 'pc-home-01',
      );
      final qr = payload.encodeQr();
      final decoded = LanPairingPayload.decodeQr(qr);
      expect(decoded.host, '192.168.0.15');
      expect(decoded.port, kTdayDefaultLanPort);
      expect(decoded.certSha256, 'abc123def456');
      expect(decoded.deviceId, 'pc-home-01');
    });

    test('default LAN port avoids 53317 and 49152..65535', () {
      expect(kTdayDefaultLanPort, isNot(53317));
      expect(kTdayDefaultLanPort < 49152, isTrue);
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
    test(
      'starts local server on loopback and exchanges sync payload',
      () async {
        final service = createLanSyncService();
        final port = await service.startServer(preferredPort: 0);
        addTearDown(service.stopServer);

        expect(service.isRunning, isTrue);
        expect(port, greaterThan(0));

        final response = await service.sendSyncPayload(
          peerUri: Uri.parse('http://127.0.0.1:$port/sync'),
          payload: {'cursor': '2026-12-12T00:00:00Z'},
        );
        expect(response['accepted'], isTrue);
      },
    );

    test(
      'IoLanSyncService includes onSyncPayload reply in POST /sync',
      () async {
        final service = createLanSyncService();
        final port = await service.startServer(
          preferredPort: 0,
          onSyncPayload: (payload) => {'merged': payload.length},
        );
        addTearDown(service.stopServer);

        final reply = await service.sendSyncPayload(
          peerUri: Uri.parse('http://127.0.0.1:$port/sync'),
          payload: {'a': 1, 'b': 2},
        );
        expect(reply['accepted'], isTrue);
        expect(reply['merged'], 2);
      },
    );
  });
}
