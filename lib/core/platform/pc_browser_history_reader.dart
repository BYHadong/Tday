import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/telemetry_models.dart';
import '../logging/structured_file_logger.dart';
import '../services/telemetry_session_coalescer.dart';
import 'pc_collector_bridge.dart';

/// Optional read-only Chromium browser history title backfill for Windows.
///
/// Strictly opt-in (controlled by `AppSettings.pcBrowserHistoryBackfillEnabled`,
/// default `false`). Copies each browser's `History` SQLite DB to a temporary
/// file, reads ONLY `(visit_time, title)` (never URLs or query strings), and
/// deletes the temp copy immediately in a `finally` block.
class PcBrowserHistoryReader {
  PcBrowserHistoryReader({
    required PcCollectorBridge bridge,
    DateTime Function()? clock,
  }) : _bridge = bridge, // ignore: prefer_initializing_formals
       _clock = clock ?? (() => DateTime.now().toUtc());

  final PcCollectorBridge _bridge;
  final DateTime Function() _clock;

  static const List<({String appId, String appLabel, String relativeRoot})>
  _browsers = [
    (
      appId: 'chrome.exe',
      appLabel: 'Chrome',
      relativeRoot: r'Google\Chrome\User Data',
    ),
    (
      appId: 'msedge.exe',
      appLabel: 'Microsoft Edge',
      relativeRoot: r'Microsoft\Edge\User Data',
    ),
    (
      appId: 'whale.exe',
      appLabel: 'Naver Whale',
      relativeRoot: r'Naver\Naver Whale\User Data',
    ),
    (
      appId: 'brave.exe',
      appLabel: 'Brave',
      relativeRoot: r'BraveSoftware\Brave-Browser\User Data',
    ),
  ];

  static const List<String> _profiles = [
    'Default',
    'Profile 1',
    'Profile 2',
    'Profile 3',
  ];

  /// Reads sanitized browser title sessions for `[startUtcMs, endUtcMs)`.
  Future<List<DeviceActivitySession>> readSessions({
    required bool enabled,
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    if (!enabled) return const [];
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return const [];
    }
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData == null || localAppData.isEmpty) return const [];

    final now = _clock();
    final sessions = <DeviceActivitySession>[];

    for (final browser in _browsers) {
      for (final profile in _profiles) {
        final historyPath =
            '$localAppData\\${browser.relativeRoot}\\$profile\\History';
        final sourceFile = File(historyPath);
        if (!sourceFile.existsSync()) continue;

        final tempPath =
            '${Directory.systemTemp.path}\\tday_hist_${browser.appId}_${DateTime.now().microsecondsSinceEpoch}.db';
        final tempFile = File(tempPath);
        try {
          await sourceFile.copy(tempPath);
          final rows = await _bridge.queryTempChromiumHistory(
            tempDbPath: tempPath,
            startUtcMs: startUtcMs,
            endUtcMs: endUtcMs,
          );
          if (rows.isEmpty) continue;
          for (var i = 0; i < rows.length; i++) {
            final row = rows[i];
            final startUtc = DateTime.fromMillisecondsSinceEpoch(
              row.visitTimeUtcMs,
              isUtc: true,
            );
            var endUtc = startUtc.add(const Duration(minutes: 5));
            if (i + 1 < rows.length) {
              final nextStart = DateTime.fromMillisecondsSinceEpoch(
                rows[i + 1].visitTimeUtcMs,
                isUtc: true,
              );
              final gap = nextStart.difference(startUtc);
              if (gap.inSeconds > 0 && gap.inMinutes <= 15) {
                endUtc = nextStart;
              }
            }
            final raw = DeviceActivitySession(
              id: DeviceActivitySession.buildDeterministicId(
                devicePlatform: DevicePlatform.windows,
                kind: ActivitySessionKind.browserHistory,
                appId: browser.appId,
                startedAtUtc: startUtc,
              ),
              devicePlatform: DevicePlatform.windows,
              kind: ActivitySessionKind.browserHistory,
              appId: browser.appId,
              appLabel: browser.appLabel,
              detailTitle: row.title,
              startedAtUtc: startUtc,
              endedAtUtc: endUtc,
              updatedAtUtc: now,
            );
            final sanitized = TelemetrySessionCoalescer.sanitizeSession(raw);
            if (sanitized.detailTitle != null &&
                sanitized.detailTitle!.isNotEmpty) {
              sessions.add(sanitized);
            }
          }
        } catch (e) {
          TdayLog.warning(
            'PcBrowserHistoryReader.readSessions',
            'Skipped ${browser.appLabel}/$profile: $e',
          );
        } finally {
          try {
            if (tempFile.existsSync()) {
              await tempFile.delete();
            }
          } catch (_) {}
        }
      }
    }

    return TelemetrySessionCoalescer.coalesce(sessions);
  }
}

final pcBrowserHistoryReaderProvider = Provider<PcBrowserHistoryReader>(
  (ref) => PcBrowserHistoryReader(bridge: ref.watch(pcCollectorBridgeProvider)),
);
