import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../../theme/tday_theme.dart';
import '../cloud_endpoints.dart';
import '../oauth/authorized_client.dart';
import '../oauth/oauth_session.dart';

/// Metadata for a Google Drive image file selectable in photo attachment.
class GoogleDrivePhotoItem {
  const GoogleDrivePhotoItem({
    required this.id,
    required this.name,
    this.mimeType = 'image/jpeg',
    this.modifiedTime,
  });

  final String id;
  final String name;
  final String mimeType;
  final String? modifiedTime;
}

/// Lists and caches image files from the user's Google Drive (`drive.file`).
class GoogleDrivePhotoService {
  GoogleDrivePhotoService({required this._client, required this._endpoints});

  final AuthorizedClient _client;
  final CloudEndpoints _endpoints;

  Future<List<GoogleDrivePhotoItem>> listPhotos() async {
    final uri = Uri.parse('${_endpoints.googleApisBase}/drive/v3/files')
        .replace(
          queryParameters: const <String, String>{
            'q': "mimeType contains 'image/' and trashed=false",
            'orderBy': 'modifiedTime desc',
            'fields': 'files(id,name,mimeType,modifiedTime)',
            'pageSize': '30',
          },
        );
    final res = await _client.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(
        'Google Drive 사진 목록을 불러오지 못했습니다. (HTTP ${res.statusCode})',
      );
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) return const [];
    final files = decoded['files'];
    if (files is! List) return const [];
    return files
        .whereType<Map<String, dynamic>>()
        .where((f) => f['id'] is String && f['name'] is String)
        .map(
          (f) => GoogleDrivePhotoItem(
            id: f['id']! as String,
            name: f['name']! as String,
            mimeType: f['mimeType'] as String? ?? 'image/jpeg',
            modifiedTime: f['modifiedTime'] as String?,
          ),
        )
        .toList();
  }

  Future<String> downloadToLocalCache(GoogleDrivePhotoItem item) async {
    final uri = Uri.parse(
      '${_endpoints.googleApisBase}/drive/v3/files/${item.id}',
    ).replace(queryParameters: const <String, String>{'alt': 'media'});
    final res = await _client.get(uri).timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('사진을 내려받지 못했습니다. (HTTP ${res.statusCode})');
    }
    final appDir = await getApplicationSupportDirectory();
    final cacheDir = Directory(
      '${appDir.path}${Platform.pathSeparator}photo_cache',
    );
    if (!cacheDir.existsSync()) {
      cacheDir.createSync(recursive: true);
    }
    final safeName = item.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final file = File(
      '${cacheDir.path}${Platform.pathSeparator}drive_${item.id}_$safeName',
    );
    await file.writeAsBytes(res.bodyBytes, flush: true);
    return file.path;
  }
}

/// Opens a sheet to pick an image from Google Drive and returns the local cached path.
Future<String?> showGoogleDrivePhotoPickerSheet(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final session = container.read(googleOAuthSessionProvider);
  final endpoints = container.read(cloudEndpointsProvider);
  final account = await session.currentAccount();
  if (!context.mounted) return null;

  if (account == null || endpoints.isFake) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Google 계정 연결 필요'),
        content: const Text(
          'Google Drive에서 사진을 불러오려면 먼저 설정 → 계정 연동에서 Google 계정을 연결해 주세요.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('확인'),
          ),
        ],
      ),
    );
    return null;
  }

  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.googleDrive,
      forceRefresh: forceRefresh,
      interactive: true,
    ),
  );
  final service = GoogleDrivePhotoService(client: client, endpoints: endpoints);

  try {
    return await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _GoogleDrivePhotoSheet(service: service),
    );
  } finally {
    client.close();
  }
}

class _GoogleDrivePhotoSheet extends StatefulWidget {
  const _GoogleDrivePhotoSheet({required this.service});

  final GoogleDrivePhotoService service;

  @override
  State<_GoogleDrivePhotoSheet> createState() => _GoogleDrivePhotoSheetState();
}

class _GoogleDrivePhotoSheetState extends State<_GoogleDrivePhotoSheet> {
  late Future<List<GoogleDrivePhotoItem>> _future;
  String? _downloadingId;

  @override
  void initState() {
    super.initState();
    _future = widget.service.listPhotos();
  }

  Future<void> _pick(GoogleDrivePhotoItem item) async {
    setState(() => _downloadingId = item.id);
    try {
      final path = await widget.service.downloadToLocalCache(item);
      if (!mounted) return;
      Navigator.of(context).pop(path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloadingId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('사진을 불러오지 못했습니다. 다시 시도해 주세요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: SizedBox(
          height: 380,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Google Drive 사진 선택',
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: TdaySpace.s12),
              Expanded(
                child: FutureBuilder<List<GoogleDrivePhotoItem>>(
                  future: _future,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snap.hasError) {
                      return Center(
                        child: Text(
                          'Google Drive 사진을 불러오지 못했습니다.',
                          style: tt.bodyMedium,
                        ),
                      );
                    }
                    final items = snap.data ?? const [];
                    if (items.isEmpty) {
                      return Center(
                        child: Text(
                          'Drive에 이미지 파일이 없습니다.',
                          style: tt.bodyMedium,
                        ),
                      );
                    }
                    return ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final busy = _downloadingId == item.id;
                        return ListTile(
                          leading: const Icon(Icons.photo_outlined),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.download_rounded, size: 18),
                          onTap: _downloadingId == null
                              ? () => _pick(item)
                              : null,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
