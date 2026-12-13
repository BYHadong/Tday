import 'dart:typed_data';

import 'platform_file_service.dart';

PlatformFileService createPlatformFileServiceImpl() =>
    WebPlatformFileService();

/// Web-safe stub for [PlatformFileService].
class WebPlatformFileService implements PlatformFileService {
  @override
  Future<PickedPlatformFile?> pickFile({
    List<String> allowedExtensions = const [],
  }) async =>
      null;

  @override
  Future<String?> saveFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async =>
      null;

  @override
  Future<String> resolveDeviceSecretKey() async => 'web-ephemeral-session-key';
}
