import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'local_vault_storage.dart';

LocalVaultStorage createLocalVaultStorageImpl({
  required String passphrase,
  String? desktopVaultPath,
}) =>
    WebLocalVaultStorage();

/// Web [LocalVaultStorage] backed by `window.localStorage`.
class WebLocalVaultStorage implements LocalVaultStorage {
  static const String _prefix = 'tday_vault_';

  JSObject? get _storage {
    final storage = globalContext.getProperty<JSAny?>('localStorage'.toJS);
    return storage.isA<JSObject>() ? storage as JSObject : null;
  }

  @override
  Future<String?> readJson(String key) async {
    final storage = _storage;
    if (storage == null) return null;
    final val = storage.callMethod<JSAny?>('getItem'.toJS, '$_prefix$key'.toJS);
    return val.isA<JSString>() ? (val as JSString).toDart : null;
  }

  @override
  Future<void> writeJson(String key, String jsonValue) async {
    final storage = _storage;
    if (storage == null) return;
    storage.callMethod<JSAny?>(
      'setItem'.toJS,
      '$_prefix$key'.toJS,
      jsonValue.toJS,
    );
  }

  @override
  Future<void> deleteKey(String key) async {
    final storage = _storage;
    if (storage == null) return;
    storage.callMethod<JSAny?>('removeItem'.toJS, '$_prefix$key'.toJS);
  }

  @override
  Future<void> clearAll() async {
    final storage = _storage;
    if (storage == null) return;
    storage.callMethod<JSAny?>('clear'.toJS);
  }
}
