import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'app_profile.dart';
import 'local_vault_storage.dart';
import 'tday_crypto.dart';

LocalVaultStorage createLocalVaultStorageImpl({
  required String passphrase,
  String? desktopVaultPath,
}) {
  if (Platform.isAndroid) {
    return AndroidMethodChannelVaultStorage();
  }
  return DesktopEncryptedVaultStorage(
    passphrase: passphrase,
    vaultFilePath: desktopVaultPath ?? _defaultDesktopVaultPath(),
  );
}

String _defaultDesktopVaultPath() {
  final profile = sanitizeProfileName(tdayProfileEnv);
  final suffix = profile.isEmpty
      ? 'vault.tdaydb'
      : 'profiles${Platform.pathSeparator}$profile${Platform.pathSeparator}vault.tdaydb';
  if (Platform.isWindows) {
    final appData =
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return '$appData\\Tday\\$suffix';
  }
  if (Platform.isMacOS) {
    final home = Platform.environment['HOME'] ?? '.';
    return '$home/Library/Application Support/Tday/$suffix';
  }
  final home = Platform.environment['HOME'] ?? '.';
  return '$home/.local/share/tday/$suffix';
}

/// Android [LocalVaultStorage] backed by `MethodChannel("com.byhadong.tday/storage")`
/// (SQLiteDatabase + AndroidKeyStore AES-256-GCM).
class AndroidMethodChannelVaultStorage implements LocalVaultStorage {
  AndroidMethodChannelVaultStorage({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.byhadong.tday/storage';
  final MethodChannel _channel;

  @override
  Future<String?> readJson(String key) async {
    try {
      return await _channel.invokeMethod<String>('readJson', {'key': key});
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> writeJson(String key, String jsonValue) async {
    try {
      await _channel.invokeMethod<void>('writeJson', {
        'key': key,
        'value': jsonValue,
      });
    } on MissingPluginException {
      // No-op when running without Android host (e.g., unit tests).
    }
  }

  @override
  Future<void> deleteKey(String key) async {
    try {
      await _channel.invokeMethod<void>('deleteKey', {'key': key});
    } on MissingPluginException {
      // No-op when running without Android host.
    }
  }

  @override
  Future<void> clearAll() async {
    try {
      await _channel.invokeMethod<void>('clearAll');
    } on MissingPluginException {
      // No-op when running without Android host.
    }
  }
}

/// Desktop [LocalVaultStorage] persisting an AES-256-GCM encrypted `.tdaydb` file.
class DesktopEncryptedVaultStorage implements LocalVaultStorage {
  DesktopEncryptedVaultStorage({
    required this.passphrase,
    required this.vaultFilePath,
  });

  final String passphrase;
  final String vaultFilePath;

  @override
  Future<String?> readJson(String key) async {
    final map = await _readVaultMap();
    final value = map[key];
    return value is String ? value : null;
  }

  @override
  Future<void> writeJson(String key, String jsonValue) async {
    final map = await _readVaultMap();
    map[key] = jsonValue;
    await _writeVaultMap(map);
  }

  @override
  Future<void> deleteKey(String key) async {
    final map = await _readVaultMap();
    map.remove(key);
    await _writeVaultMap(map);
  }

  @override
  Future<void> clearAll() async {
    final file = File(vaultFilePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<Map<String, Object?>> _readVaultMap() async {
    final file = File(vaultFilePath);
    if (!await file.exists()) return {};
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return {};
    final plain = TdayCrypto.decryptBytes(
      ciphertext: bytes,
      passphrase: passphrase,
    );
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is Map<String, Object?>) {
      return Map<String, Object?>.from(decoded);
    }
    return {};
  }

  Future<void> _writeVaultMap(Map<String, Object?> map) async {
    final file = File(vaultFilePath);
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(map)));
    final encrypted = TdayCrypto.encryptBytes(
      plaintext: plain,
      passphrase: passphrase,
    );
    await file.writeAsBytes(encrypted, flush: true);
  }
}
