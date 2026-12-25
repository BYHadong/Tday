import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/pairing/data/lan_providers.dart';
import '../data/data.dart';
import '../domain/domain.dart';
import 'collector_platform_bridge.dart';

/// Pure-Dart 3-tier priority resolver:
///   Tier 1 (`healthConnect`) > Tier 2 (`sleepApi`) > Tier 3 (`heuristic`).
///
/// Deduplicates by ID and overlapping overnight window, excludes dismissed IDs,
/// optionally suppresses Tier 3 heuristics, and suppresses any window already
/// covered by an existing non-deleted `cat_sleep` [ActivityBlock].
List<SleepCandidate> resolveBestSleepCandidates({
  required List<SleepCandidate> rawCandidates,
  required List<ActivityBlock> existingActivities,
  Set<String> dismissedIds = const {},
  bool heuristicFallbackEnabled = true,
}) {
  final valid = rawCandidates.where((c) {
    if (c.id.isEmpty || !c.endUtc.isAfter(c.startUtc)) return false;
    if (dismissedIds.contains(c.id)) return false;
    if (c.source == SleepSource.heuristic && !heuristicFallbackEnabled) {
      return false;
    }
    return true;
  }).toList();

  // Sort highest tier priority first, then higher confidence, then longer duration.
  valid.sort((a, b) {
    final tierCmp = a.source.tierPriority.compareTo(b.source.tierPriority);
    if (tierCmp != 0) return tierCmp;
    final confCmp = b.confidence.compareTo(a.confidence);
    if (confCmp != 0) return confCmp;
    return b.durationMinutes.compareTo(a.durationMinutes);
  });

  final confirmedSleepBlocks = existingActivities
      .where((a) => !a.isDeleted && a.categoryId == 'cat_sleep')
      .toList();

  final accepted = <SleepCandidate>[];
  final seenIds = <String>{};

  for (final candidate in valid) {
    if (!seenIds.add(candidate.id)) continue;

    final coveredByExistingSleep = confirmedSleepBlocks.any(
      (b) => candidate.overlaps(b.startUtc, b.endUtc),
    );
    if (coveredByExistingSleep) continue;

    final overlapsHigherOrEqual = accepted.any(
      (kept) => candidate.overlaps(kept.startUtc, kept.endUtc),
    );
    if (overlapsHigherOrEqual) continue;

    accepted.add(candidate);
  }

  accepted.sort((a, b) => a.startUtc.compareTo(b.startUtc));
  return accepted;
}

/// Coordinates Android 3-tier sleep detection with [TdayStore].
class SleepDetectionService {
  SleepDetectionService({required this._bridge});

  final CollectorPlatformBridge _bridge;

  Future<SleepPermissionStatus> getPermissionStatus() =>
      _bridge.getSleepPermissionStatus();

  Future<SleepPermissionStatus> requestPermissions() =>
      _bridge.requestSleepPermissions();

  Future<bool> registerSleepApiUpdates() => _bridge.registerSleepApiUpdates();

  Future<bool> unregisterSleepApiUpdates() =>
      _bridge.unregisterSleepApiUpdates();

  /// Queries candidates for the overnight window ending on [localDate] and
  /// ingests resolved winners into [store].
  Future<List<SleepCandidate>> refreshForDate({
    required TdayStore store,
    required DateTime localDate,
  }) async {
    if (!store.appSettings.sleepDetectionEnabled) return const [];
    final dayStart = DateTime(localDate.year, localDate.month, localDate.day);
    final windowStart = dayStart.subtract(const Duration(hours: 6)).toUtc();
    final windowEnd = dayStart.add(const Duration(hours: 18)).toUtc();
    final raw = await _bridge.getDetectedSleepCandidates(
      startUtcMs: windowStart.millisecondsSinceEpoch,
      endUtcMs: windowEnd.millisecondsSinceEpoch,
    );
    final resolved = resolveBestSleepCandidates(
      rawCandidates: raw,
      existingActivities: store.activities,
      dismissedIds: store.dismissedSleepCandidateIds,
      heuristicFallbackEnabled: store.appSettings.sleepHeuristicFallbackEnabled,
    );
    store.ingestSleepCandidates(resolved);
    return resolved;
  }
}

final sleepDetectionServiceProvider = Provider<SleepDetectionService>(
  (ref) => SleepDetectionService(bridge: ref.watch(collectorBridgeProvider)),
);
