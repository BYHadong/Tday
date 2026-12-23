import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:typed_data';

import 'lan_address_picker.dart';
import 'lan_sync_service.dart';

LanSyncService createLanSyncServiceImpl() => IoLanSyncService();

/// `dart:io`-backed [LanSyncService] for Android and desktop.
class IoLanSyncService implements LanSyncService {
  static const Duration _connectTimeout = Duration(seconds: 5);
  static const Duration _requestTimeout = Duration(seconds: 30);

  HttpServer? _server;
  LanRequestHandler? _handler;

  @override
  int get boundPort => _server?.port ?? 0;

  @override
  bool get isRunning => _server != null;

  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    required LanRequestHandler handler,
  }) async {
    _handler = handler;
    final running = _server;
    if (running != null) return running.port;
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      // Preferred port is taken: use an OS-assigned one; the QR carries it.
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = server;
    server.listen((request) => unawaited(_handleRequest(request)));
    developer.log('LAN hub listening on ${server.port}', name: 'tday.lan');
    return server.port;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      final (status, body) = await _route(request);
      response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
    } on Object catch (e) {
      // Log only the error type: request bodies hold personal data.
      developer.log('LAN request failed: ${e.runtimeType}', name: 'tday.lan');
      response.statusCode = HttpStatus.badRequest;
    }
    await response.close();
  }

  static const Map<String, Object?> _empty = {};

  Future<(int, Map<String, Object?>)> _route(HttpRequest request) async {
    final path = request.uri.path;
    final handler = _handler;
    if (request.method == 'GET' && path == LanProtocol.healthPath) {
      return (HttpStatus.ok, {'status': 'ok', 'port': boundPort});
    }
    if (request.method != 'POST' || handler == null) {
      return (HttpStatus.notFound, _empty);
    }
    final remoteHost = request.connectionInfo?.remoteAddress.address ?? '';
    if (path == LanProtocol.pairPath) {
      final pair = LanPairRequest.tryParse(await _readJson(request));
      if (pair == null) return (HttpStatus.badRequest, _empty);
      final grant = await handler.onPair(pair, remoteHost);
      if (grant == null) return (HttpStatus.forbidden, _empty);
      return (HttpStatus.ok, grant.toJson());
    }
    if (path == LanProtocol.syncPath) {
      final token = _bearerToken(request);
      if (token == null) return (HttpStatus.unauthorized, _empty);
      final reply = await handler.onSync(
        authToken: token,
        payload: await _readJson(request),
        remoteHost: remoteHost,
      );
      if (reply == null) return (HttpStatus.unauthorized, _empty);
      return (HttpStatus.ok, reply);
    }
    if (path == LanProtocol.audioChunksMissingPath) {
      final token = _bearerToken(request);
      if (token == null) return (HttpStatus.unauthorized, _empty);
      final body = await _readJson(request);
      final rawIds = body['chunkIds'];
      final ids = rawIds is List
          ? rawIds.whereType<String>().toList()
          : <String>[];
      final missing = await handler.onMissingAudioChunks(
        authToken: token,
        chunkIds: ids,
        remoteHost: remoteHost,
      );
      if (missing == null) return (HttpStatus.unauthorized, _empty);
      return (HttpStatus.ok, {'missingChunkIds': missing});
    }
    if (path == LanProtocol.audioChunksPath) {
      final token = _bearerToken(request);
      if (token == null) return (HttpStatus.unauthorized, _empty);
      final chunkId = request.headers.value(LanProtocol.chunkIdHeader) ?? '';
      if (chunkId.isEmpty) return (HttpStatus.badRequest, _empty);
      final expectedSha = request.headers.value(LanProtocol.chunkSha256Header);
      final rawMeta = request.headers.value(LanProtocol.chunkMetaHeader);
      var meta = const <String, Object?>{};
      if (rawMeta != null && rawMeta.isNotEmpty) {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map<String, Object?>) meta = decoded;
      }
      final bytes = await _readBytes(request);
      final reply = await handler.onAudioChunkUpload(
        authToken: token,
        chunkId: chunkId,
        expectedSha256: expectedSha,
        meta: meta,
        bytes: bytes,
        remoteHost: remoteHost,
      );
      if (reply == null) return (HttpStatus.unauthorized, _empty);
      return (HttpStatus.ok, reply);
    }
    return (HttpStatus.notFound, _empty);
  }

  static String? _bearerToken(HttpRequest request) {
    final raw = request.headers.value(LanProtocol.authorizationHeader);
    if (raw == null || !raw.startsWith(LanProtocol.bearerPrefix)) return null;
    final token = raw.substring(LanProtocol.bearerPrefix.length).trim();
    return token.isEmpty ? null : token;
  }

  static Future<Uint8List> _readBytes(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request) {
      bytes.add(chunk);
      if (bytes.length > LanProtocol.maxBodyBytes) {
        throw const LanSyncException('Request body too large');
      }
    }
    return bytes.takeBytes();
  }

  static Future<Map<String, Object?>> _readJson(HttpRequest request) async {
    final raw = await _readBytes(request);
    final decoded = jsonDecode(utf8.decode(raw));
    if (decoded is Map<String, Object?>) return decoded;
    throw const FormatException('Request body is not a JSON object');
  }

  @override
  Future<void> stopServer() async {
    await _server?.close(force: true);
    _server = null;
  }

  @override
  Future<LanPairGrant> requestPairing({
    required Uri hubUri,
    required LanPairRequest request,
  }) async {
    final reply = await _postJson(
      hubUri.replace(path: LanProtocol.pairPath),
      request.toJson(),
    );
    return LanPairGrant.fromJson(reply);
  }

  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri hubUri,
    required String authToken,
    required Map<String, Object?> payload,
  }) {
    return _postJson(
      hubUri.replace(path: LanProtocol.syncPath),
      payload,
      authToken: authToken,
    );
  }

  @override
  Future<List<String>> findMissingAudioChunks({
    required Uri hubUri,
    required String authToken,
    required List<String> chunkIds,
  }) async {
    if (chunkIds.isEmpty) return const [];
    final reply = await _postJson(
      hubUri.replace(path: LanProtocol.audioChunksMissingPath),
      {'chunkIds': chunkIds},
      authToken: authToken,
    );
    final raw = reply['missingChunkIds'];
    if (raw is List) {
      return raw.whereType<String>().toList(growable: false);
    }
    return const [];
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
    final uri = hubUri.replace(path: LanProtocol.audioChunksPath);
    LanHostGuard.assertAllowedUri(uri);
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    try {
      final request = await client.postUrl(uri).timeout(_requestTimeout);
      request.headers.contentType = ContentType.binary;
      request.headers.set(
        LanProtocol.authorizationHeader,
        '${LanProtocol.bearerPrefix}$authToken',
      );
      request.headers.set(LanProtocol.chunkIdHeader, chunkId);
      request.headers.set(LanProtocol.chunkSha256Header, audioSha256);
      request.headers.set(LanProtocol.chunkMetaHeader, jsonEncode(meta));
      request.add(bytes);
      final response = await request.close().timeout(_requestTimeout);
      final text = await utf8.decoder.bind(response).join();
      _throwForStatus(response.statusCode);
      final decoded = jsonDecode(text);
      if (decoded is Map<String, Object?>) return decoded;
      return const {};
    } on SocketException catch (e) {
      throw LanSyncException(
        e.osError?.message ?? e.message,
        kind: LanFailureKind.unreachable,
      );
    } on TimeoutException {
      throw const LanSyncException(
        'Timed out',
        kind: LanFailureKind.unreachable,
      );
    } on HttpException catch (e) {
      throw LanSyncException(e.message, kind: LanFailureKind.unreachable);
    } on FormatException {
      throw const LanSyncException('Reply is not valid JSON');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _postJson(
    Uri uri,
    Map<String, Object?> body, {
    String? authToken,
  }) async {
    LanHostGuard.assertAllowedUri(uri);
    try {
      return await _postJsonOnce(
        uri,
        body,
        authToken: authToken,
        connectTimeout: _connectTimeout,
      );
    } on LanSyncException catch (e) {
      final isLoopback = uri.host == '127.0.0.1' || uri.host == 'localhost';
      if (e.kind == LanFailureKind.unreachable && !isLoopback) {
        try {
          return await _postJsonOnce(
            uri.replace(host: '127.0.0.1'),
            body,
            authToken: authToken,
            connectTimeout: const Duration(milliseconds: 1500),
          );
        } on LanSyncException {
          // Preserve the original unreachable failure if USB reverse is inactive.
        }
      }
      rethrow;
    }
  }

  Future<Map<String, Object?>> _postJsonOnce(
    Uri uri,
    Map<String, Object?> body, {
    String? authToken,
    required Duration connectTimeout,
  }) async {
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final request = await client.postUrl(uri).timeout(_requestTimeout);
      request.headers.contentType = ContentType.json;
      if (authToken != null) {
        request.headers.set(
          LanProtocol.authorizationHeader,
          '${LanProtocol.bearerPrefix}$authToken',
        );
      }
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(_requestTimeout);
      final text = await utf8.decoder.bind(response).join();
      _throwForStatus(response.statusCode);
      final decoded = jsonDecode(text);
      if (decoded is Map<String, Object?>) return decoded;
      throw const LanSyncException('Reply is not a JSON object');
    } on SocketException catch (e) {
      throw LanSyncException(
        e.osError?.message ?? e.message,
        kind: LanFailureKind.unreachable,
      );
    } on TimeoutException {
      throw const LanSyncException(
        'Timed out',
        kind: LanFailureKind.unreachable,
      );
    } on HttpException catch (e) {
      throw LanSyncException(e.message, kind: LanFailureKind.unreachable);
    } on FormatException {
      throw const LanSyncException('Reply is not valid JSON');
    } finally {
      client.close(force: true);
    }
  }

  static void _throwForStatus(int status) {
    if (status >= 200 && status < 300) return;
    throw LanSyncException(
      'Hub returned HTTP $status',
      kind: switch (status) {
        HttpStatus.forbidden => LanFailureKind.pairingRejected,
        HttpStatus.unauthorized => LanFailureKind.unauthorized,
        _ => LanFailureKind.badResponse,
      },
    );
  }

  @override
  Future<List<String>> listLanAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      return LanAddressPicker.rank([
        for (final nic in interfaces)
          for (final address in nic.addresses)
            LanAddressCandidate(nic.name, address.address),
      ]);
    } on SocketException {
      return const [];
    }
  }

  @override
  Future<String> localDeviceName() async {
    final name = Platform.localHostname.trim();
    return name.isEmpty ? 'Tday PC' : name;
  }

  @override
  Future<LanDiagnostics> runDiagnostics({
    int port = kTdayDefaultLanPort,
    Uri? peerUri,
  }) async {
    var portAvailable = true;
    try {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      await probe.close();
    } on SocketException {
      portAvailable = false;
    }

    var vpnActive = false;
    try {
      final interfaces = await NetworkInterface.list();
      vpnActive = interfaces.any(
        (nic) => LanAddressPicker.isVpnInterface(nic.name),
      );
    } on SocketException {
      vpnActive = false;
    }

    var firewallBlocked = false;
    if (peerUri != null && LanHostGuard.isAllowedLanHost(peerUri.host)) {
      try {
        final socket = await Socket.connect(
          peerUri.host,
          peerUri.port,
          timeout: const Duration(seconds: 2),
        );
        await socket.close();
      } on SocketException {
        firewallBlocked = true;
      }
    }

    return LanDiagnostics(
      isPortAvailable: portAvailable,
      apIsolationSuspected: firewallBlocked && !vpnActive,
      vpnActive: vpnActive,
      firewallBlocked: firewallBlocked,
      summary: firewallBlocked
          ? 'Peer unreachable on LAN; check firewall or AP isolation.'
          : 'LAN diagnostics passed.',
    );
  }
}
