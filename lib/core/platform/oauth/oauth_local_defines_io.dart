import 'dart:convert';
import 'dart:io';

/// Loads key/value string pairs from `dart_defines.local.json` on desktop IO
/// when compile-time `--dart-define` values are absent (e.g. `flutter run`).
Future<Map<String, String>> loadLocalDartDefines({String? explicitPath}) async {
  if (explicitPath == null &&
      Platform.environment.containsKey('FLUTTER_TEST')) {
    return const {};
  }
  if (explicitPath == null &&
      !(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
    return const {};
  }

  final file = _findDefinesFile(explicitPath: explicitPath);
  if (file == null) return const {};

  try {
    final raw = await file.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return const {};
    final result = <String, String>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (value is String) {
        result[entry.key] = value;
      } else if (value is num || value is bool) {
        result[entry.key] = value.toString();
      }
    }
    return result;
  } catch (_) {
    return const {};
  }
}

File? _findDefinesFile({String? explicitPath}) {
  if (explicitPath != null) {
    final file = File(explicitPath);
    return file.existsSync() ? file : null;
  }

  final visitedDirs = <String>{};
  final roots = <Directory>[
    Directory.current,
    File(Platform.resolvedExecutable).parent,
  ];

  for (final root in roots) {
    var dir = root;
    for (var depth = 0; depth <= 6; depth++) {
      final pathKey = dir.path.toLowerCase();
      if (visitedDirs.add(pathKey)) {
        final candidate = File(
          '${dir.path}${Platform.pathSeparator}dart_defines.local.json',
        );
        if (candidate.existsSync()) {
          return candidate;
        }
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  return null;
}
