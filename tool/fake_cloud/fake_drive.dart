import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'server.dart';

class _DriveFile {
  _DriveFile({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.parents,
    required this.createdTime,
    required this.bytes,
  });

  final String id;
  final String name;
  final String mimeType;
  final List<String> parents;
  final DateTime createdTime;
  final Uint8List bytes;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'mimeType': mimeType,
    'parents': parents,
    'size': '${bytes.length}',
    'createdTime': createdTime.toUtc().toIso8601String(),
  };
}

class _DriveSession {
  _DriveSession({required this.name, required this.parents});

  final String name;
  final List<String> parents;
}

class _FakeDriveStore {
  final Map<String, _DriveFile> files = {};
  final Map<String, _DriveSession> uploadSessions = {};
  int nextId = 1;
}

final Expando<_FakeDriveStore> _driveStores = Expando<_FakeDriveStore>();

_FakeDriveStore _storeFor(FakeCloudState state) {
  var store = _driveStores[state];
  if (store == null) {
    store = _FakeDriveStore();
    _driveStores[state] = store;
  }
  return store;
}

Future<void> handleFakeDrive(HttpRequest request, FakeCloudState state) async {
  final store = _storeFor(state);
  final path = request.uri.path;
  final method = request.method;

  // Resumable upload PUT: /googleapis/upload/drive/v3/files/session/<id>
  if (method == 'PUT' &&
      path.startsWith('/googleapis/upload/drive/v3/files/session/')) {
    final sessionId = path.split('/').last;
    final session = store.uploadSessions.remove(sessionId);
    if (session == null) {
      sendJson(request.response, HttpStatus.notFound, {
        'error': {'code': 404, 'message': 'Upload session not found'},
      });
      return;
    }
    final bytes = await _readAllBytes(request);
    final id = 'drv_${store.nextId++}';
    final file = _DriveFile(
      id: id,
      name: session.name,
      mimeType: 'application/octet-stream',
      parents: session.parents,
      createdTime: DateTime.now().toUtc(),
      bytes: bytes,
    );
    store.files[id] = file;
    sendJson(request.response, HttpStatus.ok, file.toJson());
    return;
  }

  // Upload endpoint: /googleapis/upload/drive/v3/files
  if (method == 'POST' && path == '/googleapis/upload/drive/v3/files') {
    final uploadType = request.uri.queryParameters['uploadType'];
    if (uploadType == 'resumable') {
      final body = await utf8.decoder.bind(request).join();
      final meta = jsonDecode(body) as Map<String, Object?>;
      final name = meta['name'] as String? ?? 'backup.tdayenc';
      final parents = (meta['parents'] as List?)?.cast<String>() ?? const [];
      final sessionId = 'sess_${store.nextId++}';
      store.uploadSessions[sessionId] = _DriveSession(
        name: name,
        parents: parents,
      );
      final host = request.headers.value(HttpHeaders.hostHeader) ?? '127.0.0.1';
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.set(
        'location',
        'http://$host/googleapis/upload/drive/v3/files/session/$sessionId',
      );
      await request.response.close();
      return;
    }

    if (uploadType == 'multipart') {
      final contentType = request.headers.contentType;
      final boundary = contentType?.parameters['boundary'];
      final rawBytes = await _readAllBytes(request);
      final parsed = _parseMultipart(rawBytes, boundary ?? '');
      final id = 'drv_${store.nextId++}';
      final file = _DriveFile(
        id: id,
        name: parsed.name,
        mimeType: 'application/octet-stream',
        parents: parsed.parents,
        createdTime: DateTime.now().toUtc(),
        bytes: parsed.bytes,
      );
      store.files[id] = file;
      sendJson(request.response, HttpStatus.ok, file.toJson());
      return;
    }
  }

  // Files collection: /googleapis/drive/v3/files
  if (path == '/googleapis/drive/v3/files') {
    if (method == 'GET') {
      final q = request.uri.queryParameters['q'] ?? '';
      var results = store.files.values.toList();
      if (q.isNotEmpty) {
        results = results.where((f) => _matchesQuery(f, q)).toList();
      }
      results.sort((a, b) => b.createdTime.compareTo(a.createdTime));
      sendJson(request.response, HttpStatus.ok, {
        'files': results.map((f) => f.toJson()).toList(),
      });
      return;
    }

    if (method == 'POST') {
      final body = await utf8.decoder.bind(request).join();
      final meta = jsonDecode(body) as Map<String, Object?>;
      final id = 'drv_${store.nextId++}';
      final file = _DriveFile(
        id: id,
        name: meta['name'] as String? ?? 'untitled',
        mimeType: meta['mimeType'] as String? ?? 'application/octet-stream',
        parents: (meta['parents'] as List?)?.cast<String>() ?? const [],
        createdTime: DateTime.now().toUtc(),
        bytes: Uint8List(0),
      );
      store.files[id] = file;
      sendJson(request.response, HttpStatus.ok, file.toJson());
      return;
    }
  }

  // Single file: /googleapis/drive/v3/files/<id>
  if (path.startsWith('/googleapis/drive/v3/files/')) {
    final id = path.substring('/googleapis/drive/v3/files/'.length);
    final file = store.files[id];
    if (method == 'GET') {
      if (file == null) {
        sendJson(request.response, HttpStatus.notFound, {
          'error': {'code': 404, 'message': 'File not found'},
        });
        return;
      }
      if (request.uri.queryParameters['alt'] == 'media') {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.binary;
        request.response.add(file.bytes);
        await request.response.close();
        return;
      }
      sendJson(request.response, HttpStatus.ok, file.toJson());
      return;
    }
    if (method == 'DELETE') {
      store.files.remove(id);
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
      return;
    }
  }

  sendNotImplemented(request, 'fake_drive');
}

bool _matchesQuery(_DriveFile file, String q) {
  final nameMatch = RegExp(r"name='([^']+)'").firstMatch(q);
  if (nameMatch != null && file.name != nameMatch.group(1)) return false;

  final mimeMatch = RegExp(r"mimeType='([^']+)'").firstMatch(q);
  if (mimeMatch != null && file.mimeType != mimeMatch.group(1)) return false;

  final parentMatch = RegExp(r"'([^']+)' in parents").firstMatch(q);
  if (parentMatch != null && !file.parents.contains(parentMatch.group(1))) {
    return false;
  }

  return true;
}

Future<Uint8List> _readAllBytes(HttpRequest request) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in request) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

({String name, List<String> parents, Uint8List bytes}) _parseMultipart(
  Uint8List raw,
  String boundary,
) {
  final text = latin1.decode(raw);
  final parts = text.split('--$boundary');
  var name = 'backup.tdayenc';
  var parents = <String>[];
  var dataBytes = Uint8List(0);

  for (final part in parts) {
    final sepIndex = part.indexOf('\r\n\r\n');
    if (sepIndex == -1) continue;
    final header = part.substring(0, sepIndex);
    var body = part.substring(sepIndex + 4);
    if (body.endsWith('\r\n')) {
      body = body.substring(0, body.length - 2);
    }
    if (header.contains('application/json')) {
      final meta = jsonDecode(body) as Map<String, Object?>;
      name = meta['name'] as String? ?? name;
      parents = (meta['parents'] as List?)?.cast<String>() ?? const [];
    } else if (header.contains('application/octet-stream')) {
      dataBytes = Uint8List.fromList(latin1.encode(body));
    }
  }
  return (name: name, parents: parents, bytes: dataBytes);
}
