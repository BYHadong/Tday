import 'dart:async';
import 'dart:convert';

import 'lan_protocol.dart';
import 'lan_sync_service_web.dart'
    if (dart.library.io) 'lan_sync_service_io.dart'
    as impl;

export 'lan_protocol.dart';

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

/// Pairing payload shown as a QR code on the PC hub and scanned by the phone.
///
/// It carries where the hub listens and a one-time [pairingCode]; the hub
/// answers a correct code with a per-device token (see `LanPairGrant`).
class LanPairingPayload {
  const LanPairingPayload({
    required this.host,
    required this.port,
    required this.pairingCode,
    required this.hubId,
    required this.hubName,
  });

  final String host;
  final int port;
  final String pairingCode;
  final String hubId;
  final String hubName;

  static const String _scheme = 'tday';
  static const String _host = 'pair';
  static const String _version = '2';

  /// Base URI of the hub's LAN HTTP server.
  Uri get hubUri => Uri(scheme: 'http', host: host, port: port);

  /// Encodes this payload as a compact `tday://pair?...` URI for QR codes.
  String encodeQr() {
    final encoded = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'h': host,
          'p': port,
          'c': pairingCode,
          'd': hubId,
          'n': hubName,
        }),
      ),
    );
    return '$_scheme://$_host?v=$_version&data=$encoded';
  }

  /// Whether [text] looks like a Tday pairing URI (before full validation).
  static bool looksLikePairingUri(String text) =>
      text.trim().startsWith('$_scheme://$_host');

  /// Decodes a `tday://pair?...` QR string, validating host and port.
  ///
  /// Throws [FormatException] for a malformed QR and [LanSyncException] for a
  /// host outside the local network.
  static LanPairingPayload decodeQr(String qrString) {
    final uri = Uri.tryParse(qrString.trim());
    if (uri == null || uri.scheme != _scheme || uri.host != _host) {
      throw const FormatException('Invalid Tday pairing QR URI');
    }
    if (uri.queryParameters['v'] != _version) {
      throw const FormatException('Unsupported pairing QR version');
    }
    final data = uri.queryParameters['data'];
    if (data == null || data.isEmpty) {
      throw const FormatException('Missing pairing payload data');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(base64Url.decode(data)));
    } on Object {
      throw const FormatException('Invalid pairing payload encoding');
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('Invalid pairing payload JSON');
    }
    final host = decoded['h'];
    final port = decoded['p'];
    final code = decoded['c'];
    final hubId = decoded['d'];
    final hubName = decoded['n'];
    if (host is! String ||
        port is! int ||
        code is! String ||
        hubId is! String ||
        hubName is! String ||
        host.isEmpty ||
        code.isEmpty ||
        hubId.isEmpty ||
        port <= 0 ||
        port > 65535) {
      throw const FormatException('Incomplete pairing payload fields');
    }
    if (!LanHostGuard.isAllowedLanHost(host)) {
      throw LanSyncException(
        'Blocked non-LAN host in pairing QR: $host',
        kind: LanFailureKind.unreachable,
      );
    }
    return LanPairingPayload(
      host: host,
      port: port,
      pairingCode: code,
      hubId: hubId,
      hubName: hubName,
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

/// Local LAN HTTP sync server (PC hub) and client (phone).
abstract interface class LanSyncService {
  int get boundPort;
  bool get isRunning;

  /// Starts the hub server, falling back to an OS-assigned port when
  /// [preferredPort] is taken. Returns the bound port.
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    required LanRequestHandler handler,
  });
  Future<void> stopServer();

  /// Sends the one-time pairing code to the hub and returns its grant.
  Future<LanPairGrant> requestPairing({
    required Uri hubUri,
    required LanPairRequest request,
  });

  /// Sends an incremental sync payload to a paired hub and returns its reply.
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri hubUri,
    required String authToken,
    required Map<String, Object?> payload,
  });

  /// Queries which [chunkIds] are missing on the PC hub (`POST /audio/chunks/missing`).
  Future<List<String>> findMissingAudioChunks({
    required Uri hubUri,
    required String authToken,
    required List<String> chunkIds,
  });

  /// Streams raw encrypted/unsealed audio bytes to `POST /audio/chunks`.
  Future<Map<String, Object?>> uploadAudioChunk({
    required Uri hubUri,
    required String authToken,
    required String chunkId,
    required String audioSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
  });

  /// Private IPv4 addresses of this machine, best LAN candidate first.
  Future<List<String>> listLanAddresses();

  /// Human-readable name of this machine (host name), for the peer's list.
  Future<String> localDeviceName();

  /// Checks local port availability and common LAN blockers (AP isolation/VPN/firewall).
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  });
}

LanSyncService createLanSyncService() => impl.createLanSyncServiceImpl();
