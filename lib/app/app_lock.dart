import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/data/data.dart';

/// Whether the PIN lock gate is showing.
///
/// Starts locked on a cold start when a PIN is set, locks again each time the
/// app comes back from the background, and opens only through [unlock]. The
/// router shows the lock screen on top of the current page while `true`.
class AppLockNotifier extends Notifier<bool> {
  @override
  bool build() => _hasPin(ref.read(tdayStoreProvider));

  /// Locks the app if the user has enabled the PIN lock.
  void lockIfEnabled() {
    if (_hasPin(ref.read(tdayStoreProvider))) state = true;
  }

  /// Opens the app after a correct PIN.
  void unlock() => state = false;

  static bool _hasPin(TdayStore store) {
    final settings = store.appSettings;
    return settings.isAppLockEnabled &&
        (settings.pinCodeHash?.isNotEmpty ?? false);
  }
}

/// See [AppLockNotifier].
final appLockProvider = NotifierProvider<AppLockNotifier, bool>(
  AppLockNotifier.new,
);
