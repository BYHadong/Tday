import 'local_vault_storage_web.dart'
    if (dart.library.io) 'local_vault_storage_io.dart' as impl;
import 'platform_file_service.dart';

/// Encrypted local key-value/JSON vault storage for Tday state.
abstract interface class LocalVaultStorage {
  Future<String?> readJson(String key);
  Future<void> writeJson(String key, String jsonValue);
  Future<void> deleteKey(String key);
  Future<void> clearAll();
}

/// In-memory [LocalVaultStorage] for deterministic unit tests.
class InMemoryVaultStorage implements LocalVaultStorage {
  final Map<String, String> _store = {};

  @override
  Future<String?> readJson(String key) async => _store[key];

  @override
  Future<void> writeJson(String key, String jsonValue) async {
    _store[key] = jsonValue;
  }

  @override
  Future<void> deleteKey(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> clearAll() async {
    _store.clear();
  }
}

Future<LocalVaultStorage> openLocalVaultStorage({
  String? desktopVaultPath,
}) async {
  final passphrase = await createPlatformFileService().resolveDeviceSecretKey();
  return impl.createLocalVaultStorageImpl(
    passphrase: passphrase,
    desktopVaultPath: desktopVaultPath,
  );
}

LocalVaultStorage createLocalVaultStorage({
  required String passphrase,
  String? desktopVaultPath,
}) =>
    impl.createLocalVaultStorageImpl(
      passphrase: passphrase,
      desktopVaultPath: desktopVaultPath,
    );
