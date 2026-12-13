import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tday_store.dart';

/// The single [TdayStore] instance the app works on.
///
/// `main()` overrides it with the vault-backed store
/// (`overrideWithValue`); tests override it with their own store. The default
/// is a seeded in-memory store so widget tests and the web preview run
/// without setup.
final tdayStoreSourceProvider = Provider<TdayStore>((ref) {
  final store = TdayStore();
  ref.onDispose(store.dispose);
  return store;
});

/// The store that widgets read. Watching it rebuilds the widget whenever the
/// store changes; use `select` to rebuild only for the part a widget shows:
///
/// ```dart
/// final store = ref.watch(tdayStoreProvider);
/// final pending = ref.watch(
///   tdayStoreProvider.select((s) => s.pendingQueueCount),
/// );
/// ```
///
/// Mutations go through the store's methods (`ref.read(tdayStoreProvider)
/// .upsertActivity(...)`), which persist and then notify, so every watcher
/// sees the new data. This is the only write path for app data.
final tdayStoreProvider = Provider<TdayStore>((ref) {
  final store = ref.watch(tdayStoreSourceProvider);
  void onStoreChanged() => ref.notifyListeners();
  store.addListener(onStoreChanged);
  ref.onDispose(() => store.removeListener(onStoreChanged));
  return store;
});
