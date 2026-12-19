import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Build-time profile name (`--dart-define=TDAY_PROFILE=<name>`).
/// Empty string means the default production profile.
const String tdayProfileEnv = String.fromEnvironment('TDAY_PROFILE');

/// Active profile name exposed to services and providers.
final tdayProfileProvider = Provider<String>((ref) => tdayProfileEnv);

/// Sanitizes a profile name for safe use in filesystem paths and key prefixes.
String sanitizeProfileName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
}
