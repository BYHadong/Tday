import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'lan_sync_service.dart';

LanSyncService createLanSyncServiceImpl() => IoLanSyncService();

/// `dart:io`-backed [LanSyncService] for Android and Desktop.
class IoLanSyncService implements LanSyncService {
  HttpServer? _server;
  int _boundPort = 0;
  FutureOr<Map<String, Object?>> Function(Map<String, Object?> payload)?
  _onSyncPayload;

  @override
  int get boundPort => _boundPort;

  @override
  bool get isRunning => _server != null;

  @override
  Future<int> startServer({
    int preferredPort = kTdayDefaultLanPort,
    FutureOr<Map<String, Object?>> Function(Map<String, Object?> payload)?
    onSyncPayload,
  }) async {
    _onSyncPayload = onSyncPayload;
    if (_server != null) return _boundPort;
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } on SocketException {
      // Fallback to OS-assigned port if preferred port is occupied.
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _boundPort = _server!.port;
    _server!.listen(_handleRequest);
    developer.log('LAN sync server started on $_boundPort', name: 'tday.lan');
    return _boundPort;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      if (request.method == 'GET' && request.uri.path == '/health') {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'ok', 'port': _boundPort}));
        await request.response.close();
        return;
      }
      if (request.method == 'POST' && request.uri.path == '/sync') {
        final body = await utf8.decoder.bind(request).join();
        final decoded = jsonDecode(body);
        final map = decoded is Map<String, Object?>
            ? decoded
            : <String, Object?>{};
        final count = map.length;
        final reply = _onSyncPayload != null
            ? await _onSyncPayload!(map)
            : const <String, Object?>{};
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'accepted': true, 'fields': count, ...reply}));
        await request.response.close();
        return;
      }
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (e) {
      developer.log('LAN server request error: $e', name: 'tday.lan');
      request.response.statusCode = HttpStatus.internalServerError;
      await request.response.close();
    }
  }

  @override
  Future<void> stopServer() async {
    await _server?.close(force: true);
    _server = null;
    _boundPort = 0;
  }

  @override
  Future<Map<String, Object?>> sendSyncPayload({
    required Uri peerUri,
    required Map<String, Object?> payload,
    String? pinnedCertSha256,
  }) async {
    LanHostGuard.assertAllowedUri(peerUri);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.postUrl(peerUri);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(payload));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LanSyncException('Peer returned HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is Map<String, Object?>) return decoded;
      return const {'accepted': true};
    } finally {
      client.close(force: true);
    }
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
        (nic) =>
            nic.name.toLowerCase().contains('tun') ||
            nic.name.toLowerCase().contains('wg') ||
            nic.name.toLowerCase().contains('tailscale'),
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
