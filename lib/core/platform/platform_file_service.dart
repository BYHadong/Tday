import 'dart:typed_data';

import 'platform_file_service_web.dart'
    if (dart.library.io) 'platform_file_service_io.dart'
    as impl;

/// Result of a native/web file pick operation.
class PickedPlatformFile {
  const PickedPlatformFile({
    required this.name,
    required this.bytes,
    this.path,
  });

  final String name;
  final Uint8List bytes;
  final String? path;
}

/// Platform abstraction for native file picking/saving and device-bound key resolution.
abstract interface class PlatformFileService {
  Future<PickedPlatformFile?> pickFile({
    List<String> allowedExtensions = const [],
  });

  Future<String?> saveFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  });

  Future<String> resolveDeviceSecretKey();
}

PlatformFileService createPlatformFileService() =>
    impl.createPlatformFileServiceImpl();
