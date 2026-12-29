import '../domain/domain.dart';

/// Pure merge and payload helpers used by `TdayStore` for LAN and Drive sync.
abstract final class TdayStoreSyncHelper {
  /// Extracts `integrationSettings` from a sync payload if present.
  static Map<String, Object?>? extractIntegrationSettings(
    Map<String, Object?> payload,
  ) {
    final raw = payload['integrationSettings'];
    if (raw is Map<String, Object?>) return raw;
    if (raw is Map) {
      return {
        for (final entry in raw.entries)
          if (entry.key is String) entry.key as String: entry.value,
      };
    }
    return null;
  }

  /// Merges incoming [tombstones] into [local], returning `true` if updated.
  static bool mergeTombstones(
    Map<String, DateTime> local,
    Object? incomingRaw,
  ) {
    if (incomingRaw is! Map) return false;
    var changed = false;
    for (final entry in incomingRaw.entries) {
      final key = entry.key;
      final val = entry.value;
      if (key is! String || val is! String) continue;
      final parsed = DateTime.tryParse(val)?.toUtc();
      if (parsed == null) continue;
      final existing = local[key];
      if (existing == null || parsed.isAfter(existing)) {
        local[key] = parsed;
        changed = true;
      }
    }
    return changed;
  }

  /// Returns `true` when [tombstones] has a deletion timestamp newer than [updatedAtUtc].
  static bool isTombstoned(
    Map<String, DateTime> tombstones,
    String key,
    DateTime? updatedAtUtc,
  ) {
    final deletedAt = tombstones[key];
    if (deletedAt == null) return false;
    if (updatedAtUtc == null) return true;
    return !updatedAtUtc.isAfter(deletedAt);
  }

  /// Merges incoming [PaymentLog] list with user-edit protection and timestamps.
  static ({int accepted, int protectedCount}) mergePayments({
    required List<PaymentLog> local,
    required Object? raw,
  }) {
    if (raw is! List) return (accepted: 0, protectedCount: 0);
    var accepted = 0;
    var protectedCount = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = PaymentLog.fromJson(item);
      final idx = local.indexWhere((p) => p.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if (existing.sourceVersion == SourceVersion.userEdited &&
          incoming.sourceVersion == SourceVersion.aiDraft) {
        protectedCount++;
        continue;
      }
      final shouldUpdate =
          (incoming.isDeleted && !existing.isDeleted) ||
          _isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc) ||
          (existing.updatedAtUtc == null &&
              _paymentDiffers(existing, incoming));
      if (shouldUpdate) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return (accepted: accepted, protectedCount: protectedCount);
  }

  static bool _paymentDiffers(PaymentLog a, PaymentLog b) =>
      a.amount != b.amount ||
      a.merchant != b.merchant ||
      a.categoryId != b.categoryId ||
      a.activityBlockId != b.activityBlockId ||
      a.skipActivityLink != b.skipActivityLink ||
      a.isCancelled != b.isCancelled ||
      a.isRefund != b.isRefund ||
      a.refundedAmount != b.refundedAmount ||
      a.isDutchPay != b.isDutchPay ||
      a.isDutchSettled != b.isDutchSettled ||
      a.memo != b.memo ||
      a.isDeleted != b.isDeleted;

  /// Merges incoming [TodoSchedule] list matching by `id` or `externalId`.
  static int mergeTodos({
    required List<TodoSchedule> local,
    required Object? raw,
  }) {
    if (raw is! List) return 0;
    var accepted = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = TodoSchedule.fromJson(item);
      final extId = incoming.externalId;
      final idx = local.indexWhere(
        (t) => t.id == incoming.id || (extId != null && t.externalId == extId),
      );
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      final shouldUpdate =
          (incoming.isDeleted && !existing.isDeleted) ||
          _isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc) ||
          (existing.updatedAtUtc == null && _todoDiffers(existing, incoming));
      if (shouldUpdate) {
        local[idx] = incoming.copyWith(id: existing.id);
        accepted++;
      }
    }
    return accepted;
  }

  static bool _todoDiffers(TodoSchedule a, TodoSchedule b) =>
      a.title != b.title ||
      a.isCompleted != b.isCompleted ||
      a.dueAtUtc != b.dueAtUtc ||
      a.endAtUtc != b.endAtUtc ||
      a.categoryId != b.categoryId ||
      a.notes != b.notes ||
      a.externalCalendarId != b.externalCalendarId ||
      a.isDeleted != b.isDeleted;

  /// Merges incoming [Subscription] list respecting [tombstones].
  static int mergeSubscriptions({
    required List<Subscription> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((s) {
      if (isTombstoned(tombstones, 'subscription:${s.id}', s.updatedAtUtc)) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = Subscription.fromJson(item);
      if (isTombstoned(
        tombstones,
        'subscription:${incoming.id}',
        incoming.updatedAtUtc,
      )) {
        continue;
      }
      final idx = local.indexWhere((s) => s.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if (_isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc)) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [Budget] list matching by `id` or `(categoryId, monthKey)`.
  static int mergeBudgets({
    required List<Budget> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((b) {
      if (isTombstoned(tombstones, 'budget:${b.id}', b.updatedAtUtc)) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = Budget.fromJson(item);
      if (isTombstoned(
        tombstones,
        'budget:${incoming.id}',
        incoming.updatedAtUtc,
      )) {
        continue;
      }
      final idx = local.indexWhere(
        (b) =>
            b.id == incoming.id ||
            (b.categoryId == incoming.categoryId &&
                b.monthKey == incoming.monthKey),
      );
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if (_isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc)) {
        local[idx] = incoming.copyWith(id: existing.id);
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [Category] list respecting [tombstones].
  static int mergeCategories({
    required List<Category> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((c) {
      if (!c.isDefault && tombstones.containsKey('category:${c.id}')) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = Category.fromJson(item);
      if (tombstones.containsKey('category:${incoming.id}')) continue;
      final idx = local.indexWhere((c) => c.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
      } else {
        final existing = local[idx];
        if (existing.name != incoming.name ||
            existing.type != incoming.type ||
            existing.tone != incoming.tone ||
            existing.iconName != incoming.iconName ||
            existing.parentCategoryId != incoming.parentCategoryId) {
          local[idx] = incoming;
          accepted++;
        }
      }
    }
    return accepted;
  }

  /// Merges incoming [HabitLog] list by `(todoScheduleId, dateKey)`.
  static int mergeHabitLogs({
    required List<HabitLog> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((h) {
      final key = 'habitLog:${h.todoScheduleId}:${h.dateKey}';
      if (isTombstoned(tombstones, key, h.completedAtUtc)) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = HabitLog.fromJson(item);
      final tKey = 'habitLog:${incoming.todoScheduleId}:${incoming.dateKey}';
      if (isTombstoned(tombstones, tKey, incoming.completedAtUtc)) continue;
      final idx = local.indexWhere(
        (h) =>
            h.todoScheduleId == incoming.todoScheduleId &&
            h.dateKey == incoming.dateKey,
      );
      if (idx < 0) {
        local.add(incoming);
        accepted++;
      } else if (incoming.completedAtUtc.isAfter(local[idx].completedAtUtc)) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [QuickNote] list with user-edit protection.
  static ({int accepted, int protectedCount}) mergeQuickNotes({
    required List<QuickNote> local,
    required Object? raw,
  }) {
    if (raw is! List) return (accepted: 0, protectedCount: 0);
    var accepted = 0;
    var protectedCount = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = QuickNote.fromJson(item);
      final idx = local.indexWhere((n) => n.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if (existing.sourceVersion == SourceVersion.userEdited &&
          incoming.sourceVersion == SourceVersion.aiDraft) {
        protectedCount++;
        continue;
      }
      if ((incoming.isDeleted && !existing.isDeleted) ||
          _isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc) ||
          (incoming.isProcessed && !existing.isProcessed)) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return (accepted: accepted, protectedCount: protectedCount);
  }

  /// Merges incoming [RoutineTemplate] list respecting [tombstones].
  static int mergeRoutineTemplates({
    required List<RoutineTemplate> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((r) {
      if (isTombstoned(tombstones, 'routineTemplate:${r.id}', r.updatedAtUtc)) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = RoutineTemplate.fromJson(item);
      if (isTombstoned(
        tombstones,
        'routineTemplate:${incoming.id}',
        incoming.updatedAtUtc,
      )) {
        continue;
      }
      final idx = local.indexWhere((r) => r.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
      } else if (_isIncomingNewer(
        incoming.updatedAtUtc,
        local[idx].updatedAtUtc,
      )) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [DebtLoanRecord] list respecting [tombstones].
  static int mergeDebtLoans({
    required List<DebtLoanRecord> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((d) {
      if (isTombstoned(
        tombstones,
        'debtLoan:${d.id}',
        d.updatedAtUtc ?? d.createdAtUtc,
      )) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = DebtLoanRecord.fromJson(item);
      if (isTombstoned(
        tombstones,
        'debtLoan:${incoming.id}',
        incoming.updatedAtUtc ?? incoming.createdAtUtc,
      )) {
        continue;
      }
      final idx = local.indexWhere((d) => d.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
      } else if (_isIncomingNewer(
        incoming.updatedAtUtc ?? incoming.createdAtUtc,
        local[idx].updatedAtUtc ?? local[idx].createdAtUtc,
      )) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [DailyDiary] list respecting [tombstones] and user edits.
  static int mergeDailyDiaries({
    required List<DailyDiary> local,
    required Object? raw,
    required Map<String, DateTime> tombstones,
  }) {
    var accepted = 0;
    local.removeWhere((d) {
      if (isTombstoned(tombstones, 'diary:${d.dateKey}', d.createdAtUtc)) {
        accepted++;
        return true;
      }
      return false;
    });
    if (raw is! List) return accepted;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = DailyDiary.fromJson(item);
      if (incoming.dateKey.isEmpty) continue;
      if (isTombstoned(
        tombstones,
        'diary:${incoming.dateKey}',
        incoming.createdAtUtc,
      )) {
        continue;
      }
      final idx = local.indexWhere((d) => d.dateKey == incoming.dateKey);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if (existing.isUserEdited && !incoming.isUserEdited) continue;
      if (incoming.createdAtUtc.isAfter(existing.createdAtUtc)) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges known Google Calendar profile metadata (including custom aliases).
  static int mergeKnownGoogleCalendars({
    required List<GoogleCalendarInfo> local,
    required Object? raw,
  }) {
    if (raw is! List) return 0;
    var accepted = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = GoogleCalendarInfo.fromJson(item);
      final idx = local.indexWhere((c) => c.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
      } else {
        final existing = local[idx];
        if (existing.summary != incoming.summary ||
            existing.primary != incoming.primary ||
            existing.backgroundColor != incoming.backgroundColor ||
            existing.accessRole != incoming.accessRole) {
          local[idx] = incoming;
          accepted++;
        }
      }
    }
    return accepted;
  }

  /// Merges incoming [VoiceCaptureChunk] list (protecting `transcribedAtUtc` & `isDeleted`).
  static int mergeVoiceChunks({
    required List<VoiceCaptureChunk> local,
    required Object? raw,
  }) {
    if (raw is! List) return 0;
    var accepted = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = VoiceCaptureChunk.fromJson(item);
      if (incoming.id.isEmpty) continue;
      final idx = local.indexWhere((c) => c.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      final incomingTranscribed = incoming.transcribedAtUtc;
      final existingTranscribed = existing.transcribedAtUtc;
      final mergedTranscribed = existingTranscribed ?? incomingTranscribed;
      final shouldUpdate =
          (incoming.isDeleted && !existing.isDeleted) ||
          (incomingTranscribed != null && existingTranscribed == null) ||
          _isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc);
      if (shouldUpdate) {
        local[idx] = incoming.copyWith(
          transcribedAtUtc: mergedTranscribed,
          syncState: mergedTranscribed != null && !incoming.isDeleted
              ? (incoming.syncState == VoiceSyncState.audioPurged
                    ? VoiceSyncState.audioPurged
                    : VoiceSyncState.transcribed)
              : incoming.syncState,
        );
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [VoiceTranscriptSegment] list.
  static int mergeVoiceTranscripts({
    required List<VoiceTranscriptSegment> local,
    required Object? raw,
  }) {
    if (raw is! List) return 0;
    var accepted = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = VoiceTranscriptSegment.fromJson(item);
      if (incoming.id.isEmpty) continue;
      final idx = local.indexWhere((s) => s.id == incoming.id);
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if ((incoming.isDeleted && !existing.isDeleted) ||
          _isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc)) {
        local[idx] = incoming;
        accepted++;
      }
    }
    return accepted;
  }

  /// Merges incoming [DeviceActivitySession] records by `(id, updatedAtUtc)`.
  static int mergeDeviceActivitySessions({
    required List<DeviceActivitySession> local,
    required Object? raw,
  }) {
    if (raw is! List) return 0;
    var accepted = 0;
    for (final item in raw.whereType<Map<String, Object?>>()) {
      final incoming = DeviceActivitySession.fromJson(item);
      if (incoming.id.isEmpty || incoming.appId.isEmpty) continue;
      final idx = local.indexWhere(
        (s) =>
            s.id == incoming.id ||
            (s.devicePlatform == incoming.devicePlatform &&
                s.kind == incoming.kind &&
                s.appId.toLowerCase() == incoming.appId.toLowerCase() &&
                s.startedAtUtc == incoming.startedAtUtc),
      );
      if (idx < 0) {
        local.add(incoming);
        accepted++;
        continue;
      }
      final existing = local[idx];
      if ((incoming.isDeleted && !existing.isDeleted) ||
          _isIncomingNewer(incoming.updatedAtUtc, existing.updatedAtUtc) ||
          incoming.endedAtUtc.isAfter(existing.endedAtUtc)) {
        local[idx] = incoming.copyWith(id: existing.id);
        accepted++;
      }
    }
    return accepted;
  }

  static bool _isIncomingNewer(DateTime? incoming, DateTime? existing) {
    if (incoming == null) return false;
    if (existing == null) return true;
    return incoming.isAfter(existing);
  }
}
