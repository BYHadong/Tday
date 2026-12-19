import '../domain/domain.dart';

/// Route paths of every Tday screen (SCR-001..SCR-012).
///
/// Screens navigate with go_router using these constants only:
/// `context.go(TdayRoute.home)` for a top-level destination (tab / sidebar),
/// `context.push(TdayRoute.stats)` for a screen the user returns from with
/// the back button.
abstract final class TdayRoute {
  static const String onboarding = '/onboarding';
  static const String lock = '/lock';
  static const String pairing = '/pairing';

  /// Full-screen camera for the PC pairing QR (phone only, no shell).
  static const String pairingScan = '/pairing-scan';
  static const String home = '/home';
  static const String timeline = '/timeline';
  static const String ledger = '/ledger';
  static const String calendar = '/calendar';
  static const String stats = '/stats';
  static const String search = '/search';
  static const String exportImport = '/export';
  static const String settings = '/settings';
  static const String categories = '/categories';
  static const String llm = '/llm';
  static const String integrations = '/integrations';
  static const String cloudBackup = '/cloud-backup';

  /// Query parameter that forces a screen state for QA (`?state=empty`).
  static const String stateQuery = 'state';

  /// Query parameter on [lock] that holds the location to return to.
  static const String fromQuery = 'from';

  /// Normalizes a deep link or legacy hash fragment (`#/ledger?state=empty`)
  /// into a router location. Empty input maps to [home].
  static String normalize(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('#')) cleaned = cleaned.substring(1);
    if (cleaned.isEmpty || cleaned == '/') return home;
    return cleaned.startsWith('/') ? cleaned : '/$cleaned';
  }

  /// Reads the `?state=` QA override from a router location.
  static UiStateMode stateModeOf(Uri uri) {
    return switch (uri.queryParameters[stateQuery]) {
      'empty' => UiStateMode.empty,
      'loading' => UiStateMode.loading,
      'error' => UiStateMode.error,
      _ => UiStateMode.content,
    };
  }

  /// Maps sub-routes to their parent desktop navigation drawer path.
  static String desktopMenuPathOf(String path) {
    return switch (path) {
      exportImport => stats,
      categories || llm || pairing || integrations || cloudBackup => settings,
      _ => path,
    };
  }

  /// Maps a route path to its mobile/tablet bottom/rail tab index, or `null`
  /// when the route is not represented by a tab (e.g., [search]).
  static int? mobileTabIndexOf(String path) {
    return switch (path) {
      home => 0,
      calendar => 1,
      timeline => 2,
      ledger || stats || exportImport => 3,
      settings ||
      categories ||
      llm ||
      pairing ||
      integrations ||
      cloudBackup => 4,
      _ => null,
    };
  }
}
