import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tday/core/platform/cloud_backup/cloud_backup_target.dart';
import 'package:tday/core/platform/cloud_backup/google_drive_backup_target.dart';
import 'package:tday/core/platform/cloud_backup/onedrive_backup_target.dart';
import 'package:tday/core/platform/cloud_endpoints.dart';

void main() {
  const endpoints = CloudEndpoints.production();

  group('GoogleDriveBackupTarget', () {
    test(
      'creates folder if missing, uploads multipart, lists, downloads, deletes',
      () async {
        final stored = <String, Uint8List>{};
        var folderCreated = false;

        final client = MockClient((request) async {
          final path = request.url.path;
          if (request.method == 'GET' && path == '/drive/v3/files') {
            final q = request.url.queryParameters['q'] ?? '';
            if (q.contains("name='Tday'") || q.contains("name='backups'")) {
              return http.Response(
                jsonEncode({
                  'files': folderCreated
                      ? [
                          {'id': 'folder-1', 'name': 'Tday'},
                        ]
                      : [],
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'files': [
                  {
                    'id': 'file-1',
                    'name': 'tday-pc-20261220.tdayenc',
                    'size': '${stored['file-1']?.length ?? 0}',
                    'createdTime': '2026-12-20T05:00:00Z',
                  },
                ],
              }),
              200,
            );
          }
          if (request.method == 'POST' && path == '/drive/v3/files') {
            folderCreated = true;
            return http.Response(
              jsonEncode({'id': 'folder-1', 'name': 'Tday'}),
              200,
            );
          }
          if (request.method == 'POST' && path == '/upload/drive/v3/files') {
            expect(request.url.queryParameters['uploadType'], 'multipart');
            stored['file-1'] = Uint8List.fromList([1, 2, 3, 4]);
            return http.Response(
              jsonEncode({
                'id': 'file-1',
                'name': 'tday-pc-20261220.tdayenc',
                'size': '4',
                'createdTime': '2026-12-20T05:00:00Z',
              }),
              200,
            );
          }
          if (request.method == 'GET' && path == '/drive/v3/files/file-1') {
            return http.Response.bytes(stored['file-1']!, 200);
          }
          if (request.method == 'DELETE' && path == '/drive/v3/files/file-1') {
            stored.remove('file-1');
            return http.Response('', 204);
          }
          return http.Response('Not found', 404);
        });

        final target = GoogleDriveBackupTarget(
          client: client,
          endpoints: endpoints,
        );
        final snap = await target.upload(
          'tday-pc-20261220.tdayenc',
          Uint8List.fromList([1, 2, 3, 4]),
        );
        expect(snap.id, 'file-1');
        expect(folderCreated, isTrue);

        final list = await target.list();
        expect(list, hasLength(1));
        expect(list.first.name, 'tday-pc-20261220.tdayenc');

        final downloaded = await target.download('file-1');
        expect(downloaded, Uint8List.fromList([1, 2, 3, 4]));

        await target.delete('file-1');
        expect(stored, isEmpty);
      },
    );

    test('throws CloudBackupException with needsReauth on 401', () async {
      final client = MockClient(
        (_) async => http.Response('Unauthorized', 401),
      );
      final target = GoogleDriveBackupTarget(
        client: client,
        endpoints: endpoints,
      );
      await expectLater(
        target.list(),
        throwsA(
          isA<CloudBackupException>().having(
            (e) => e.needsReauth,
            'needsReauth',
            isTrue,
          ),
        ),
      );
    });
  });

  group('OneDriveBackupTarget', () {
    test('uploads simple PUT, lists, downloads, deletes', () async {
      final stored = <String, Uint8List>{};

      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'PUT' &&
            path.endsWith(':/content') &&
            path.contains('/approot:/')) {
          stored['od-1'] = request.bodyBytes;
          return http.Response(
            jsonEncode({
              'id': 'od-1',
              'name': 'tday-pc-20261220.tdayenc',
              'size': request.bodyBytes.length,
              'createdDateTime': '2026-12-20T05:00:00Z',
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            path == '/v1.0/me/drive/special/approot/children') {
          return http.Response(
            jsonEncode({
              'value': [
                {
                  'id': 'od-1',
                  'name': 'tday-pc-20261220.tdayenc',
                  'size': 3,
                  'createdDateTime': '2026-12-20T05:00:00Z',
                },
              ],
            }),
            200,
          );
        }
        if (request.method == 'GET' &&
            path == '/v1.0/me/drive/items/od-1/content') {
          return http.Response.bytes(stored['od-1']!, 200);
        }
        if (request.method == 'DELETE' && path == '/v1.0/me/drive/items/od-1') {
          stored.remove('od-1');
          return http.Response('', 204);
        }
        return http.Response('Not found', 404);
      });

      final target = OneDriveBackupTarget(client: client, endpoints: endpoints);
      final snap = await target.upload(
        'tday-pc-20261220.tdayenc',
        Uint8List.fromList([7, 8, 9]),
      );
      expect(snap.id, 'od-1');

      final list = await target.list();
      expect(list, hasLength(1));

      final downloaded = await target.download('od-1');
      expect(downloaded, Uint8List.fromList([7, 8, 9]));

      await target.delete('od-1');
      expect(stored, isEmpty);
    });
  });
}
