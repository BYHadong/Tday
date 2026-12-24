import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

/// Supported structured log severity stages.
enum LogStage { info, warning, error }

/// Normalizes string stage aliases (including `warn` / `warring`) to [LogStage].
LogStage parseStage(String raw) {
  final normalized = raw.trim().toLowerCase();
  return switch (normalized) {
    'info' => LogStage.info,
    'warn' || 'warning' || 'warring' => LogStage.warning,
    'error' || 'err' => LogStage.error,
    _ => LogStage.info,
  };
}

/// Deterministic, concurrency-safe 3-level structured file logger.
///
/// Format:
/// `YYYY-MM-dd HH:mm:ss.ffff >> "<functionName>" >> "<message>"`
///
/// Files are named `YYYY_MM_dd_<stage>.log` and `warning`/`error` files are
/// strictly created lazily on their first write.
class StructuredFileLogger {
  StructuredFileLogger({
    required this.logDir,
    DateTime Function()? clock,
    this.retentionDays = 30,
    this.maxFileBytes = 5 * 1024 * 1024,
  }) : _clock = clock ?? DateTime.now;

  final Directory logDir;
  final DateTime Function() _clock;
  final int retentionDays;
  final int maxFileBytes;

  final Map<LogStage, Future<void>> _queues = {
    LogStage.info: Future<void>.value(),
    LogStage.warning: Future<void>.value(),
    LogStage.error: Future<void>.value(),
  };

  String? _lastRetentionSweepDay;
  bool _closed = false;

  static final RegExp _bearerRegex = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _kvSecretRegex = RegExp(
    r'(access_token|refresh_token|api[_-]?key|password|authToken|authorization)\s*[:=]\s*(?!Bearer\b)("[^"]*"|[^\s,;]+)',
    caseSensitive: false,
  );
  static final RegExp _skKeyRegex = RegExp(r'\bsk-[A-Za-z0-9_-]{10,}\b');
  static final RegExp _dailyLogFileRegex = RegExp(
    r'^(\d{4})_(\d{2})_(\d{2})_(?:info|warning|error)(?:_\d+)?\.log$',
  );

  /// Formats a single log line matching `structured-file-logger` specification.
  static String formatLine(DateTime ts, String fn, String msg) {
    final ffff = ((ts.millisecond * 1000 + ts.microsecond) ~/ 100)
        .toString()
        .padLeft(4, '0');
    final stamp =
        '${ts.year.toString().padLeft(4, '0')}-'
        '${_p2(ts.month)}-${_p2(ts.day)} '
        '${_p2(ts.hour)}:${_p2(ts.minute)}:${_p2(ts.second)}.$ffff';
    final safeFn = _escapeField(maskSecrets(fn));
    final safeMsg = _escapeField(maskSecrets(msg));
    return '$stamp >> "$safeFn" >> "$safeMsg"';
  }

  /// Redacts tokens, API keys, passwords, and auth headers before writing.
  static String maskSecrets(String input) {
    if (input.isEmpty) return input;
    var out = input.replaceAll(_bearerRegex, 'Bearer ***');
    out = out.replaceAllMapped(_kvSecretRegex, (m) => '${m.group(1)}=***');
    out = out.replaceAll(_skKeyRegex, '***');
    return out;
  }

  static String _escapeField(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n');

  static String _p2(int n) => n.toString().padLeft(2, '0');

  /// Logs an informational trace entry.
  Future<void> info(String functionName, String message) =>
      _enqueue(LogStage.info, functionName, message);

  /// Logs a recoverable warning and flushes promptly.
  Future<void> warning(String functionName, String message) =>
      _enqueue(LogStage.warning, functionName, message);

  /// Logs an error with optional exception/stack summary and flushes immediately.
  Future<void> error(
    String functionName,
    String message, {
    Object? error,
    StackTrace? stack,
  }) {
    final buf = StringBuffer(message);
    if (error != null) {
      buf.write(' | ${error.runtimeType}: $error');
    }
    if (stack != null) {
      final firstLines = stack
          .toString()
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .take(4)
          .join(' | ');
      if (firstLines.isNotEmpty) {
        buf.write(' | stack: $firstLines');
      }
    }
    return _enqueue(LogStage.error, functionName, buf.toString());
  }

  /// Logs using a string stage name (normalizing `warn`/`warring` -> `warning`).
  Future<void> log(String stage, String functionName, String message) =>
      _enqueue(parseStage(stage), functionName, message);

  /// Waits for all queued stage writes to complete.
  Future<void> flush() => Future.wait(_queues.values);

  /// Flushes pending writes and marks the logger closed.
  Future<void> close() async {
    _closed = true;
    await flush();
  }

  Future<void> _enqueue(LogStage stage, String functionName, String message) {
    if (_closed) return Future<void>.value();
    final ts = _clock();
    final next = _queues[stage]!.then(
      (_) => _writeEntry(stage, ts, functionName, message),
    );
    _queues[stage] = next;
    return next;
  }

  Future<void> _writeEntry(
    LogStage stage,
    DateTime ts,
    String functionName,
    String message,
  ) async {
    final dayPrefix =
        '${ts.year.toString().padLeft(4, '0')}_${_p2(ts.month)}_${_p2(ts.day)}';
    final line = '${formatLine(ts, functionName, message)}\n';
    File? targetFile;
    try {
      await logDir.create(recursive: true);
      if (_lastRetentionSweepDay != dayPrefix) {
        _lastRetentionSweepDay = dayPrefix;
        await _pruneOldLogs(ts);
      }
      targetFile = await _resolveTargetFile(dayPrefix, stage);
      await targetFile.writeAsString(
        line,
        mode: FileMode.append,
        flush: stage != LogStage.info,
      );
    } catch (ioErr) {
      stderr.writeln(
        '[StructuredFileLogger] write failed (${targetFile?.path ?? logDir.path}): $ioErr',
      );
    }
  }

  Future<File> _resolveTargetFile(String dayPrefix, LogStage stage) async {
    final sep = Platform.pathSeparator;
    final base = File('${logDir.path}$sep${dayPrefix}_${stage.name}.log');
    if (maxFileBytes <= 0) return base;
    if (!await base.exists()) return base;
    final baseLen = await base.length();
    if (baseLen < maxFileBytes) return base;

    for (var i = 1; i < 1000; i++) {
      final rotated = File(
        '${logDir.path}$sep${dayPrefix}_${stage.name}_$i.log',
      );
      if (!await rotated.exists()) return rotated;
      if (await rotated.length() < maxFileBytes) return rotated;
    }
    return base;
  }

  Future<void> _pruneOldLogs(DateTime now) async {
    if (retentionDays <= 0) return;
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: retentionDays));
    await for (final entity in logDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final match = _dailyLogFileRegex.firstMatch(name);
      if (match == null) continue;
      final y = int.tryParse(match.group(1)!);
      final m = int.tryParse(match.group(2)!);
      final d = int.tryParse(match.group(3)!);
      if (y == null || m == null || d == null) continue;
      final fileDate = DateTime(y, m, d);
      if (fileDate.isBefore(cutoff)) {
        try {
          await entity.delete();
        } catch (_) {
          // Best-effort retention cleanup.
        }
      }
    }
  }
}

/// App-wide structured log facade.
///
/// [instance] defaults to `null` so unit/widget tests never write to disk
/// unless explicitly initialized.
abstract final class TdayLog {
  static StructuredFileLogger? instance;

  /// Initializes [instance] at `<ApplicationSupportDirectory>/logs`.
  static Future<void> initialize() async {
    if (kIsWeb || instance != null) return;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final logDir = Directory(
        '${supportDir.path}${Platform.pathSeparator}logs',
      );
      instance = StructuredFileLogger(logDir: logDir);
    } catch (e) {
      stderr.writeln('[TdayLog] initialize failed: $e');
    }
  }

  static void info(String functionName, String message) {
    unawaited(instance?.info(functionName, message));
  }

  static void warning(String functionName, String message) {
    unawaited(instance?.warning(functionName, message));
  }

  static void error(
    String functionName,
    String message, {
    Object? error,
    StackTrace? stack,
  }) {
    unawaited(
      instance?.error(functionName, message, error: error, stack: stack),
    );
  }

  static Future<void> flush() async {
    await instance?.flush();
  }
}
