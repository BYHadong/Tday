import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/tday_app.dart';
import 'core/data/data.dart';
import 'core/platform/platform.dart';

const String _vaultKey = 'tday_store_v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final vault = await openLocalVaultStorage();
  Map<String, Object?>? saved;
  try {
    final raw = await vault.readJson(_vaultKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, Object?>) {
        saved = decoded;
      }
    }
  } catch (_) {
    saved = null;
  }
  final store = TdayStore(
    seed: saved == null,
    onPersist: (json) => vault.writeJson(_vaultKey, jsonEncode(json)),
  );
  if (saved != null) {
    store.loadFromJson(saved);
  }
  runApp(
    ProviderScope(
      overrides: [tdayStoreSourceProvider.overrideWithValue(store)],
      child: const TdayApp(),
    ),
  );
}
