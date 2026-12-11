import '../core/domain/domain.dart';

/// Parsed route and optional `?state=` simulation mode.
class TdayRoute {
  const TdayRoute({required this.path, this.stateMode = UiStateMode.content});

  final String path;
  final UiStateMode stateMode;

  static const String onboarding = '/onboarding';
  static const String pairing = '/pairing';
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

  static const List<String> allPaths = [
    onboarding,
    pairing,
    home,
    timeline,
    ledger,
    calendar,
    stats,
    search,
    exportImport,
    settings,
    categories,
    llm,
  ];

  /// Parses a route string or browser hash fragment such as `#/home?state=empty`.
  factory TdayRoute.parse(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('#')) {
      cleaned = cleaned.substring(1);
    }
    if (cleaned.isEmpty || cleaned == '/') {
      return const TdayRoute(path: home);
    }
    final uri = Uri.tryParse(cleaned);
    if (uri == null) {
      return const TdayRoute(path: home);
    }
    final path = uri.path.isEmpty ? home : uri.path;
    final stateParam = uri.queryParameters['state'];
    final mode = switch (stateParam) {
      'empty' => UiStateMode.empty,
      'loading' => UiStateMode.loading,
      'error' => UiStateMode.error,
      _ => UiStateMode.content,
    };
    return TdayRoute(
      path: allPaths.contains(path) ? path : home,
      stateMode: mode,
    );
  }
}
