import 'dart:io';
import 'dart:typed_data';

import 'server.dart';

class _OneDriveItem {
  _OneDriveItem({
    required this.id,
    required this.name,
    required this.createdDateTime,
    required this.bytes,
  });

  final String id;
  final String name;
  final DateTime createdDateTime;
  final Uint8List bytes;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'size': bytes.length,
    'createdDateTime': createdDateTime.toUtc().toIso8601String(),
  };
}

class _FakeOneDriveStore {
  final Map<String, _OneDriveItem> items = {};
  final Map<String, String> uploadSessions = {};
  int nextId = 1;
}

final Expando<_FakeOneDriveStore> _oneDriveStores =
    Expando<_FakeOneDriveStore>();

_FakeOneDriveStore _storeFor(FakeCloudState state) {
  var store = _oneDriveStores[state];
  if (store == null) {
    store = _FakeOneDriveStore();
    _oneDriveStores[state] = store;
  }
  return store;
}

Future<void> handleFakeOneDrive(
  HttpRequest request,
  FakeCloudState state,
) async {
  final store = _storeFor(state);
  final path = request.uri.path;
  final method = request.method;

  // List children: /graph/me/drive/special/approot/children
  if (method == 'GET' && path == '/graph/me/drive/special/approot/children') {
    final list = store.items.values.toList()
      ..sort((a, b) => b.createdDateTime.compareTo(a.createdDateTime));
    sendJson(request.response, HttpStatus.ok, {
      'value': list.map((e) => e.toJson()).toList(),
    });
    return;
  }

  // Upload session PUT: /graph/me/drive/uploadSession/<sessionId>
  if (method == 'PUT' && path.startsWith('/graph/me/drive/uploadSession/')) {
    final sessionId = path.substring('/graph/me/drive/uploadSession/'.length);
    final name = store.uploadSessions.remove(sessionId);
    if (name == null) {
      sendJson(request.response, HttpStatus.notFound, {
        'error': {'code': 'itemNotFound', 'message': 'Session not found'},
      });
      return;
    }
    final bytes = await _readAllBytes(request);
    final item = _upsertItem(store, name, bytes);
    sendJson(request.response, HttpStatus.ok, item.toJson());
    return;
  }

  // Create upload session: /graph/me/drive/special/approot:/<name>:/createUploadSession
  if (method == 'POST' &&
      path.startsWith('/graph/me/drive/special/approot:/') &&
      path.endsWith(':/createUploadSession')) {
    final encodedName = path.substring(
      '/graph/me/drive/special/approot:/'.length,
      path.length - ':/createUploadSession'.length,
    );
    final name = Uri.decodeComponent(encodedName);
    final sessionId = 'od_sess_${store.nextId++}';
    store.uploadSessions[sessionId] = name;
    final host = request.headers.value(HttpHeaders.hostHeader) ?? '127.0.0.1';
    sendJson(request.response, HttpStatus.ok, {
      'uploadUrl': 'http://$host/graph/me/drive/uploadSession/$sessionId',
    });
    return;
  }

  // Simple PUT content: /graph/me/drive/special/approot:/<name>:/content
  if (method == 'PUT' &&
      path.startsWith('/graph/me/drive/special/approot:/') &&
      path.endsWith(':/content')) {
    final encodedName = path.substring(
      '/graph/me/drive/special/approot:/'.length,
      path.length - ':/content'.length,
    );
    final name = Uri.decodeComponent(encodedName);
    final bytes = await _readAllBytes(request);
    final item = _upsertItem(store, name, bytes);
    sendJson(request.response, HttpStatus.ok, item.toJson());
    return;
  }

  // Download item content: /graph/me/drive/items/<id>/content
  if (method == 'GET' &&
      path.startsWith('/graph/me/drive/items/') &&
      path.endsWith('/content')) {
    final id = path.substring(
      '/graph/me/drive/items/'.length,
      path.length - '/content'.length,
    );
    final item = store.items[id];
    if (item == null) {
      sendJson(request.response, HttpStatus.notFound, {
        'error': {'code': 'itemNotFound', 'message': 'Item not found'},
      });
      return;
    }
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.binary;
    request.response.add(item.bytes);
    await request.response.close();
    return;
  }

  // Delete item: /graph/me/drive/items/<id>
  if (method == 'DELETE' && path.startsWith('/graph/me/drive/items/')) {
    final id = path.substring('/graph/me/drive/items/'.length);
    store.items.remove(id);
    request.response.statusCode = HttpStatus.noContent;
    await request.response.close();
    return;
  }

  sendNotImplemented(request, 'fake_onedrive');
}

_OneDriveItem _upsertItem(
  _FakeOneDriveStore store,
  String name,
  Uint8List bytes,
) {
  final existing = store.items.values.where((i) => i.name == name).firstOrNull;
  final id = existing?.id ?? 'od_${store.nextId++}';
  final item = _OneDriveItem(
    id: id,
    name: name,
    createdDateTime: DateTime.now().toUtc(),
    bytes: bytes,
  );
  store.items[id] = item;
  return item;
}

Future<Uint8List> _readAllBytes(HttpRequest request) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in request) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}
