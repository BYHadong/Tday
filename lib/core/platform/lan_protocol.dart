import 'dart:async';

/// HTTP paths and header names of the Tday PC-hub LAN protocol.
///
/// The phone pairs once with `POST /pair` (one-time code from the PC's QR),
/// receives a per-device token, and sends it as a bearer token on every
/// `POST /sync`.
abstract final class LanProtocol {
  static const String healthPath = '/health';
  static const String pairPath = '/pair';
  static const String syncPath = '/sync';
  static const String audioChunksMissingPath = '/audio/chunks/missing';
  static const String audioChunksPath = '/audio/chunks';
  static const String authorizationHeader = 'authorization';
  static const String bearerPrefix = 'Bearer ';
  static const String chunkIdHeader = 'x-chunk-id';
  static const String chunkSha256Header = 'x-chunk-sha256';
  static const String chunkMetaHeader = 'x-chunk-meta';

  /// Largest request body the hub accepts (a full store export is far smaller).
  static const int maxBodyBytes = 32 * 1024 * 1024;

  /// Digits in the one-time pairing code shown next to the QR.
  static const int pairingCodeLength = 6;
}

/// What went wrong in a LAN call, so the UI can show a precise message.
enum LanFailureKind {
  /// The peer could not be reached (offline, wrong IP, firewall, AP isolation).
  unreachable,

  /// The pairing code was wrong or expired.
  pairingRejected,

  /// The device token is unknown to the hub (unpaired on the PC).
  unauthorized,

  /// The peer answered with something that is not a valid Tday reply.
  badResponse,

  /// The platform cannot run LAN sync (web preview).
  unsupported,
}

class LanSyncException implements Exception {
  const LanSyncException(
    this.message, {
    this.kind = LanFailureKind.badResponse,
  });

  final String message;
  final LanFailureKind kind;

  @override
  String toString() => 'LanSyncException(${kind.name}): $message';
}

/// Phone -> PC pairing request carrying the one-time code from the QR.
class LanPairRequest {
  const LanPairRequest({
    required this.pairingCode,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
  });

  final String pairingCode;
  final String deviceId;
  final String deviceName;
  final String platform;

  Map<String, Object?> toJson() => {
    'code': pairingCode,
    'deviceId': deviceId,
    'deviceName': deviceName,
    'platform': platform,
  };

  /// Parses an untrusted request body; returns `null` when a field is missing.
  static LanPairRequest? tryParse(Map<String, Object?> json) {
    final code = json['code'];
    final id = json['deviceId'];
    final name = json['deviceName'];
    final platform = json['platform'];
    if (code is! String || id is! String || name is! String) return null;
    if (code.isEmpty || id.isEmpty) return null;
    return LanPairRequest(
      pairingCode: code,
      deviceId: id,
      deviceName: name.isEmpty ? 'Phone' : name,
      platform: platform is String && platform.isNotEmpty ? platform : 'mobile',
    );
  }
}

/// PC -> phone pairing reply: the hub identity and the device token.
class LanPairGrant {
  const LanPairGrant({
    required this.hubId,
    required this.hubName,
    required this.authToken,
  });

  final String hubId;
  final String hubName;
  final String authToken;

  Map<String, Object?> toJson() => {
    'hubId': hubId,
    'hubName': hubName,
    'token': authToken,
  };

  /// Parses an untrusted reply; throws [LanSyncException] when invalid.
  factory LanPairGrant.fromJson(Map<String, Object?> json) {
    final id = json['hubId'];
    final name = json['hubName'];
    final token = json['token'];
    if (id is! String || name is! String || token is! String) {
      throw const LanSyncException('Invalid pairing reply');
    }
    if (id.isEmpty || token.isEmpty) {
      throw const LanSyncException('Incomplete pairing reply');
    }
    return LanPairGrant(hubId: id, hubName: name, authToken: token);
  }
}

/// Server-side callbacks of the PC hub. Each returns `null` to reject.
abstract interface class LanRequestHandler {
  /// Handles `POST /pair`; `null` means the code was wrong (HTTP 403).
  FutureOr<LanPairGrant?> onPair(LanPairRequest request, String remoteHost);

  /// Handles `POST /sync`; `null` means the token is unknown (HTTP 401).
  FutureOr<Map<String, Object?>?> onSync({
    required String authToken,
    required Map<String, Object?> payload,
    required String remoteHost,
  });

  /// Handles `POST /audio/chunks/missing`; `null` means unauthorized (HTTP 401).
  FutureOr<List<String>?> onMissingAudioChunks({
    required String authToken,
    required List<String> chunkIds,
    required String remoteHost,
  });

  /// Handles `POST /audio/chunks`; `null` means unauthorized (HTTP 401).
  FutureOr<Map<String, Object?>?> onAudioChunkUpload({
    required String authToken,
    required String chunkId,
    required String? expectedSha256,
    required Map<String, Object?> meta,
    required List<int> bytes,
    required String remoteHost,
  });
}
