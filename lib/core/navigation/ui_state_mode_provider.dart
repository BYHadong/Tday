import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/domain.dart';
import 'tday_routes.dart';

/// Deep link the app was opened with (web hash such as `#/ledger?state=empty`,
/// empty on a normal launch). `TdayApp(initialRoute: ...)` overrides it.
final initialDeepLinkProvider = Provider<String>((ref) => Uri.base.fragment);

/// Screen state override (content / empty / loading / error).
///
/// Starts from the `?state=` query of the launch deep link, follows the
/// `?state=` query of the current location after each navigation (the router
/// updates it), and a screen's retry button sets it back to
/// [UiStateMode.content].
class UiStateModeNotifier extends Notifier<UiStateMode> {
  @override
  UiStateMode build() {
    final location = TdayRoute.normalize(ref.read(initialDeepLinkProvider));
    return TdayRoute.stateModeOf(Uri.parse(location));
  }

  /// Switches every screen to [mode].
  void set(UiStateMode mode) => state = mode;
}

/// See [UiStateModeNotifier].
final uiStateModeProvider = NotifierProvider<UiStateModeNotifier, UiStateMode>(
  UiStateModeNotifier.new,
);
