import 'dart:async';
import 'dart:convert';

import 'lan_sync_service_web.dart'
    if (dart.library.io) 'lan_sync_service_io.dart'
    as impl;

/// Dedicated Tday LAN sync port avoiding LocalSend (53317) and Windows
/// dynamic/ephemeral port range (49152..65535).
const int kTdayDefaultLanPort = 42817;

/// Source version of a synced record for conflict resolution.
enum SyncSourceVersion { aiDraft, userEdited }

/// Resolution outcome when comparing local and remote records.
enum SyncConflictResolution {
  keepLocal,
  acceptRemote,
  keepUserEditAsPrimaryWithAiSuggestion,
}

/// Incremental sync cursor based on UTC timestamp and last seen record ID.
class SyncCursor {
  const SyncCursor({required this.updatedAtUtc, this.lastRecordId = ''});

  final DateTime updatedAtUtc;
  final String lastRecordId;

  Map<String, Object?> toJson() => {
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'lastRecordId': lastRecordId,
  };

  factory SyncCursor.fromJson(Map<String, Object?> json) {
    final rawTime = json['updatedAtUtc'];
    final parsed = rawTime is String ? DateTime.tryParse(rawTime) : null;
    return SyncCursor(
      updatedAtUtc:
          (parsed ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true))
              .toUtc(),
      lastRecordId: (json['lastRecordId'] as String?) ?? '',
    );
  }
}

/// A minimal syncable record metadata descriptor for conflict resolution.
class SyncRecordMeta {
  const SyncRecordMeta({
    required this.id,
    required this.updatedAtUtc,
    required this.sourceVersion,
    this.isDeleted = false,
  });

  final String id;
  final DateTime updatedAtUtc;
  final SyncSourceVersion sourceVersion;
  final bool isDeleted;
}

/// Resolves sync conflicts according to Tday rules:
/// 1. User-edited records are never overwritten by AI drafts.
/// 2. Two user-edited records resolve by latest [updatedAtUtc].
class SyncConflictResolver {
  const SyncConflictResolver._();

  static SyncConflictResolution resolve({
    required SyncRecordMeta local,
    required SyncRecordMeta remote,
  }) {
    if (local.sourceVersion == SyncSourceVersion.userEdited &&
        remote.sourceVersion == SyncSourceVersion.aiDraft) {
      return SyncConflictResolution.keepUserEditAsPrimaryWithAiSuggestion;
    }
    if (local.sourceVersion == SyncSourceVersion.aiDraft &&
        remote.sourceVersion == SyncSourceVersion.userEdited) {
      return SyncConflictResolution.acceptRemote;
    }
    if (remote.updatedAtUtc.isAfter(local.updatedAtUtc)) {
      return SyncConflictResolution.acceptRemote;
    }
    return SyncConflictResolution.keepLocal;
  }
}

/// QR certificate-pinning payload exchanged during initial mobile-PC pairing.
class LanPairingPayload {
  const LanPairingPayload({
    required this.host,
    required this.port,
    required this.certSha256,
    required this.deviceId,
  });

  final String host;
  final int port;
  final String certSha256;
  final String deviceId;

  /// Encodes this payload as a compact `tday://pair?...` URI for QR codes.
  String encodeQr() {
    final encoded = base64Url.encode(
      utf8.encode(
        jsonEncode({'h': host, 'p': port, 'c': certSha256, 'd': deviceId}),
      ),
    );
    return 'tday://pair?v=1&data=$encoded';
  }

  /// Decodes a `tday://pair?...` QR string, validating host and port.
  static LanPairingPayload decodeQr(String qrString) {
    final uri = Uri.tryParse(qrString.trim());
    if (uri == null || uri.scheme != 'tday' || uri.host != 'pair') {
      throw const FormatException('Invalid Tday pairing QR URI');
    }
    final data = uri.queryParameters['data'];
    if (data == null || data.isEmpty) {
      throw const FormatException('Missing pairing payload data');
    }
    final decoded = jsonDecode(utf8.decode(base64Url.decode(data)));
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Invalid pairing payload JSON');
    }
    final host = decoded['h'];
    final port = decoded['p'];
    final cert = decoded['c'];
    final deviceId = decoded['d'];
    if (host is! String ||
        port is! int ||
        cert is! String ||
        deviceId is! String ||
        host.isEmpty ||
        cert.isEmpty ||
        deviceId.isEmpty) {
      throw const FormatException('Incomplete pairing payload fields');
    }
    if (!LanHostGuard.isAllowedLanHost(host)) {
      throw LanSyncException('Blocked non-LAN host in pairing QR: $host');
    }
    return LanPairingPayload(
      host: host,
      port: port,
      certSha256: cert,
      deviceId: deviceId,
    );
  }
}

/// Strict RFC1918 + loopback host guard rejecting external/public hosts.
class LanHostGuard {
  const LanHostGuard._();

  static bool isAllowedLanHost(String host) {
    final normalized = host.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    if (normalized == 'localhost' || normalized == '::1') return true;

    final parts = normalized.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      octets.add(value);
    }

    final a = octets[0];
    final b = octets[1];
    // Loopback 127.0.0.0/8
    if (a == 127) return true;
    // RFC1918 10.0.0.0/8
    if (a == 10) return true;
    // RFC1918 172.16.0.0/12
    if (a == 172 && b >= 16 && b <= 31) return true;
    // RFC1918 192.168.0.0/16
    if (a == 192 && b == 168) return true;
    return false;
  }

  static void assertAllowedUri(Uri uri) {
    if (!isAllowedLanHost(uri.host)) {
      throw LanSyncException(
        'External host blocked by LAN-only policy: ${uri.host}',
      );
    }
  }
}

/// Network diagnostics for AP isolation, VPN conflicts, and firewall reachability.
class LanDiagnostics {
  const LanDiagnostics({
    required this.isPortAvailable,
    required this.apIsolationSuspected,
    required this.vpnActive,
    required this.firewallBlocked,
    this.summary = '',
  });

  final bool isPortAvailable;
  final bool apIsolationSuspected;
  final bool vpnActive;
  final bool firewallBlocked;
  final String summary;
}

class LanSyncException implements Exception {
  const LanSyncException(this.message);
  final String message;

  @override
  String toString() => 'LanSyncException: $message';
}

/// Local LAN HTTP/HTTPS sync server & client abstraction.
abstract interface class LanSyncService {
  int get boundPort;
  bool get isRunning;

  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    FutureOr<Map<String, Object?>> Function(Map<String, Object?> payload)?
    onSyncPayload,
  });
  Future<void> stopServer();

  /// Sends an incremental sync payload to a paired LAN peer.
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri peerUri,
    required Map<String, Object?> payload,
    String? pinnedCertSha256,
  });

  /// Checks local port availability and common LAN blockers (AP isolation/VPN/firewall).
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  });
}

LanSyncService createLanSyncService() => impl.createLanSyncServiceImpl();
