import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/tday_app.dart';
import 'core/data/data.dart';
import 'core/logging/structured_file_logger.dart';
import 'core/platform/platform.dart';
import 'core/services/custom_icon_processor.dart';

const String _vaultKey = 'tday_store_v1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await TdayLog.initialize();
  TdayLog.info('main', 'Tday app starting');

  final prevFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    TdayLog.error(
      'FlutterError.onError',
      details.exceptionAsString(),
      error: details.exception,
      stack: details.stack,
    );
    if (prevFlutterError != null) {
      prevFlutterError(details);
    } else {
      FlutterError.presentError(details);
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    TdayLog.error(
      'PlatformDispatcher.onError',
      'Unhandled platform error',
      error: error,
      stack: stack,
    );
    return true;
  };

  try {
    await CustomCategoryIconProcessor.ensureInitialized();
  } catch (e, st) {
    TdayLog.warning('main', 'CustomCategoryIconProcessor init skipped: $e');
    // Non-fatal if path_provider is unavailable in a test/headless host.
    assert(() {
      debugPrintStack(stackTrace: st);
      return true;
    }());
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
  } catch (e, st) {
    TdayLog.error('main', 'Failed to load local vault', error: e, stack: st);
    saved = null;
  }
  final store = TdayStore(
    seed: false,
    onPersist: (json) => vault.writeJson(_vaultKey, jsonEncode(json)),
  );
  if (saved != null) {
    try {
      store.loadFromJson(saved);
      final savedSchema = (saved['schemaVersion'] as num?)?.toInt() ?? 1;
      if (savedSchema < 3) {
        store.purgeDemoSeedData();
      }
    } catch (e, st) {
      TdayLog.error(
        'main',
        'Failed to hydrate TdayStore from vault',
        error: e,
        stack: st,
      );
    }
  }
  runApp(
    ProviderScope(
      overrides: [tdayStoreSourceProvider.overrideWithValue(store)],
      child: const TdayApp(),
    ),
  );
}
