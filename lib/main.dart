import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/tday_app.dart';
import 'core/data/data.dart';
import 'core/platform/platform.dart';
import 'core/services/custom_icon_processor.dart';

const String _vaultKey = 'tday_store_v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await CustomCategoryIconProcessor.ensureInitialized();
  } catch (_) {
    // Non-fatal if path_provider is unavailable in a test/headless host.
  }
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
    seed: false,
    onPersist: (json) => vault.writeJson(_vaultKey, jsonEncode(json)),
  );
  if (saved != null) {
    store.loadFromJson(saved);
    final savedSchema = (saved['schemaVersion'] as num?)?.toInt() ?? 1;
    if (savedSchema < 3) {
      store.purgeDemoSeedData();
    }
  }
  runApp(
    ProviderScope(
      overrides: [tdayStoreSourceProvider.overrideWithValue(store)],
      child: const TdayApp(),
    ),
  );
}
