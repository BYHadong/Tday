import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Callback that returns a valid OAuth access token.
/// When [forceRefresh] is `true`, the provider should refresh the token
/// instead of returning a cached one.
typedef AccessTokenProvider = Future<String> Function({bool forceRefresh});

/// An [http.BaseClient] that attaches a Bearer access token and retries once
/// with a forced token refresh on HTTP 401.
class AuthorizedClient extends http.BaseClient {
  AuthorizedClient({required this._getToken, http.Client? inner})
    : _inner = inner ?? http.Client();

  final AccessTokenProvider _getToken;
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final token = await _getToken(forceRefresh: false);
    final firstRequest = _cloneRequest(request, token);
    final response = await _inner.send(firstRequest);
    if (response.statusCode != 401) {
      return response;
    }
    await response.stream.drain<void>();
    final refreshedToken = await _getToken(forceRefresh: true);
    final retryRequest = _cloneRequest(request, refreshedToken);
    return _inner.send(retryRequest);
  }

  http.BaseRequest _cloneRequest(http.BaseRequest original, String token) {
    final http.BaseRequest clone;
    if (original is http.Request) {
      final req = http.Request(original.method, original.url)
        ..encoding = original.encoding
        ..bodyBytes = original.bodyBytes;
      clone = req;
    } else if (original is http.MultipartRequest) {
      final req = http.MultipartRequest(original.method, original.url)
        ..fields.addAll(original.fields)
        ..files.addAll(original.files);
      clone = req;
    } else {
      final req = http.StreamedRequest(original.method, original.url);
      clone = req;
      original.finalize().listen(
        req.sink.add,
        onError: req.sink.addError,
        onDone: req.sink.close,
      );
    }
    clone.headers.addAll(original.headers);
    clone.headers['Authorization'] = 'Bearer $token';
    clone.followRedirects = original.followRedirects;
    clone.maxRedirects = original.maxRedirects;
    clone.persistentConnection = original.persistentConnection;
    return clone;
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}

/// Convenience helper for wrapping raw bytes in a repeatable [http.Request].
http.Request buildBytesRequest(
  String method,
  Uri url, {
  Map<String, String>? headers,
  Uint8List? bodyBytes,
}) {
  final req = http.Request(method, url);
  if (headers != null) req.headers.addAll(headers);
  if (bodyBytes != null) req.bodyBytes = bodyBytes;
  return req;
}
