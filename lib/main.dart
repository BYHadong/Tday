import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'app/tday_app.dart';
import 'core/data/data.dart';
import 'core/platform/platform.dart';

const String _vaultKey = 'tday_store_v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final vault = createLocalVaultStorage();
  final raw = await vault.readJson(_vaultKey);
  Map<String, Object?>? saved;
  if (raw != null && raw.isNotEmpty) {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, Object?>) {
      saved = decoded;
    }
  }
  final store = TdayStore(
    seed: saved == null,
    onPersist: (json) => vault.writeJson(_vaultKey, jsonEncode(json)),
  );
  if (saved != null) {
    store.loadFromJson(saved);
  }
  runApp(TdayApp(store: store));
}
