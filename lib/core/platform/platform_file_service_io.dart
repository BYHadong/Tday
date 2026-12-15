import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'external_activity.dart';
import 'platform_file_service.dart';
import 'tday_crypto.dart';

PlatformFileService createPlatformFileServiceImpl() => IoPlatformFileService();

/// `dart:io`-backed [PlatformFileService] for Android and Desktop.
class IoPlatformFileService implements PlatformFileService {
  IoPlatformFileService({MethodChannel? storageChannel})
    : _channel = storageChannel ?? const MethodChannel(channelName);

  static const String channelName = 'com.byhadong.tday/storage';
  static const String _fallbackKeyFileName = 'tday_test_vault_key.b64';
  final MethodChannel _channel;

  @override
  Future<PickedPlatformFile?> pickFile({
    List<String> allowedExtensions = const [],
  }) async {
    try {
      final result = await externalActivity.run(
        () => _channel.invokeMapMethod<String, Object?>('pickFile', {
          'allowedExtensions': allowedExtensions,
        }),
      );
      if (result == null) return null;
      final name = result['name'];
      final bytes = result['bytes'];
      final path = result['path'];
      if (name is String && bytes is Uint8List) {
        return PickedPlatformFile(
          name: name,
          bytes: bytes,
          path: path is String ? path : null,
        );
      }
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<String?> saveFile({
    required String suggestedName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    try {
      return await externalActivity.run(
        () => _channel.invokeMethod<String>('saveFile', {
          'suggestedName': suggestedName,
          'bytes': bytes,
          'mimeType': mimeType,
        }),
      );
    } on MissingPluginException {
      final fallbackFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$suggestedName',
      );
      await fallbackFile.writeAsBytes(bytes, flush: true);
      return fallbackFile.path;
    }
  }

  @override
  Future<String> resolveDeviceSecretKey() async {
    if (Platform.isAndroid) {
      try {
        final key = await _channel.invokeMethod<String>('getOrCreateDeviceKey');
        if (key != null && key.isNotEmpty) {
          return key;
        }
      } on MissingPluginException {
        // Fall through to headless temp key file for unit tests.
      }
    }

    if (Platform.isWindows) {
      try {
        final keyFile = File(_windowsDpapiKeyPath());
        if (await keyFile.exists()) {
          final protectedBytes = await keyFile.readAsBytes();
          if (protectedBytes.isNotEmpty) {
            final plainBytes = await _channel.invokeMethod<Uint8List>(
              'dpapiUnprotect',
              {'bytes': protectedBytes},
            );
            if (plainBytes != null && plainBytes.isNotEmpty) {
              return base64Encode(plainBytes);
            }
          }
        }
        final secret = TdayCrypto.randomBytes(32);
        final protectedBytes = await _channel.invokeMethod<Uint8List>(
          'dpapiProtect',
          {'bytes': secret},
        );
        if (protectedBytes != null && protectedBytes.isNotEmpty) {
          if (!await keyFile.parent.exists()) {
            await keyFile.parent.create(recursive: true);
          }
          await keyFile.writeAsBytes(protectedBytes, flush: true);
          return base64Encode(secret);
        }
      } on MissingPluginException {
        // Fall through to headless temp key file for unit tests.
      }
    }

    return _resolveHeadlessTempKey();
  }

  String _windowsDpapiKeyPath() {
    final appData =
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return '$appData\\Tday\\vault.key.dpapi';
  }

  Future<String> _resolveHeadlessTempKey() async {
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$_fallbackKeyFileName',
    );
    if (await file.exists()) {
      final existing = (await file.readAsString()).trim();
      if (existing.isNotEmpty) {
        return existing;
      }
    }
    final generated = base64Encode(TdayCrypto.randomBytes(32));
    await file.writeAsString(generated, flush: true);
    return generated;
  }
}
