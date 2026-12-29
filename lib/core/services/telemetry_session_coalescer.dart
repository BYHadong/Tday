import '../domain/telemetry_models.dart';

/// Denoises, merges, privacy-redacts, and compacts [DeviceActivitySession]
/// records before storage or LLM prompt injection.
abstract final class TelemetrySessionCoalescer {
  /// Minimum duration for non-powerState sessions to survive noise filtering.
  static const int minSessionSeconds = 20;

  /// Maximum gap between consecutive same-app sessions to merge.
  static const Duration mergeGapThreshold = Duration(minutes: 2);

  static const int _maxTitleLength = 120;

  static const List<String> _sensitiveAppKeywords = [
    'bitwarden',
    '1password',
    'keepass',
    'lastpass',
    'dashlane',
    'authenticator',
    'authy',
    'otp',
    '비밀번호',
    '은행',
    'bank',
    '뱅킹',
    '증권',
    '카드',
    '페이',
    'toss',
    'kakaobank',
    'kbank',
    'kbstar',
    'shinhan',
    'woori',
    'nhbank',
    'hana',
    'ibk',
    'samsungpay',
    'spay',
  ];

  static const List<String> _privateTitleMarkers = [
    'inprivate',
    'incognito',
    '시크릿 모드',
    '시크릿 창',
    '사생활 보호',
    'private browsing',
  ];

  static final RegExp _urlPattern = RegExp(
    r'https?://\S+',
    caseSensitive: false,
  );
  static final RegExp _queryPattern = RegExp(r'\?[A-Za-z0-9_%\-&=+.]+');
  static final RegExp _bearerPattern = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _openAiKeyPattern = RegExp(r'\bsk-[A-Za-z0-9_\-]{12,}');
  static final RegExp _googleKeyPattern = RegExp(r'\bAIza[0-9A-Za-z\-_]{20,}');
  static final RegExp _kvSecretPattern = RegExp(
    r'(?:token|api[_-]?key|access[_-]?token|secret|password|passwd|auth)=[^\s&]+',
    caseSensitive: false,
  );
  static final RegExp _creditCardPattern = RegExp(r'\b(?:\d[ -]*?){13,19}\b');
  static final RegExp _rrnPattern = RegExp(r'\b\d{6}[- ]?[1-4]\d{6}\b');
  static final RegExp _accountPattern = RegExp(r'\b\d{2,6}-\d{2,6}-\d{3,8}\b');
  static final RegExp _longDigitsPattern = RegExp(r'\b\d{10,}\b');
  static final RegExp _multiSpacePattern = RegExp(r'\s+');

  /// Returns `true` if [session]'s app or title indicates sensitive/private
  /// context whose `detailTitle` must be completely stripped.
  static bool isSensitiveContext({
    required String appId,
    required String appLabel,
    String? detailTitle,
  }) {
    final appHaystack = '${appId.toLowerCase()} ${appLabel.toLowerCase()}';
    if (_sensitiveAppKeywords.any(appHaystack.contains)) return true;
    final lowerTitle = (detailTitle ?? '').toLowerCase();
    if (_privateTitleMarkers.any(lowerTitle.contains)) return true;
    return false;
  }

  /// Redacts sensitive titles, URLs, query parameters, tokens, and PII numbers.
  static String? sanitizeTitle({
    required String appId,
    required String appLabel,
    required String? rawTitle,
    ActivitySessionKind kind = ActivitySessionKind.windowFocus,
  }) {
    if (rawTitle == null) return null;
    final trimmed = rawTitle.trim();
    if (trimmed.isEmpty) return null;

    // Power state labels like "PC 켜짐", "절전 모드" are safe system events.
    if (kind == ActivitySessionKind.powerState ||
        kind == ActivitySessionKind.afkIdle) {
      return _collapseAndCap(trimmed);
    }

    if (isSensitiveContext(
      appId: appId,
      appLabel: appLabel,
      detailTitle: trimmed,
    )) {
      return null;
    }

    var out = trimmed;
    out = out.replaceAll(_bearerPattern, '');
    out = out.replaceAll(_openAiKeyPattern, '');
    out = out.replaceAll(_googleKeyPattern, '');
    out = out.replaceAll(_kvSecretPattern, '');
    out = out.replaceAll(_urlPattern, '');
    out = out.replaceAll(_queryPattern, '');
    out = out.replaceAll(_rrnPattern, '');
    out = out.replaceAll(_creditCardPattern, '');
    out = out.replaceAll(_accountPattern, '');
    out = out.replaceAll(_longDigitsPattern, '');
    out = _collapseAndCap(out);
    if (out.isEmpty) return null;
    return out;
  }

  /// Applies privacy redaction to a single [DeviceActivitySession].
  static DeviceActivitySession sanitizeSession(DeviceActivitySession session) {
    final start = session.startedAtUtc.toUtc();
    final end = session.endedAtUtc.isBefore(start)
        ? start
        : session.endedAtUtc.toUtc();
    final sanitizedTitle = sanitizeTitle(
      appId: session.appId,
      appLabel: session.appLabel,
      rawTitle: session.detailTitle,
      kind: session.kind,
    );
    return session.copyWith(
      appId: session.appId.trim(),
      appLabel: session.appLabel.trim().isEmpty
          ? session.appId.trim()
          : session.appLabel.trim(),
      detailTitle: sanitizedTitle,
      clearDetailTitle: sanitizedTitle == null,
      startedAtUtc: start,
      endedAtUtc: end,
      updatedAtUtc: session.updatedAtUtc.toUtc(),
    );
  }

  /// Filters noise (`< 20s` except `powerState`), redacts titles, and merges
  /// consecutive same-`(devicePlatform, kind, appId)` sessions within 2 minutes.
  static List<DeviceActivitySession> coalesce(
    Iterable<DeviceActivitySession> rawSessions, {
    Duration gapThreshold = mergeGapThreshold,
    int minSeconds = minSessionSeconds,
  }) {
    final sanitized = rawSessions
        .where((s) => !s.isDeleted && s.appId.trim().isNotEmpty)
        .map(sanitizeSession)
        .toList();
    if (sanitized.isEmpty) return const [];

    sanitized.sort((a, b) {
      final cmpStart = a.startedAtUtc.compareTo(b.startedAtUtc);
      if (cmpStart != 0) return cmpStart;
      final cmpPlatform = a.devicePlatform.index.compareTo(
        b.devicePlatform.index,
      );
      if (cmpPlatform != 0) return cmpPlatform;
      return a.kind.index.compareTo(b.kind.index);
    });

    // Merge first per (devicePlatform, kind, normalizedAppId) so rapid flickers
    // that belong to the same continuous session accumulate past 20s.
    final groups = <String, List<_MergedBucket>>{};
    for (final s in sanitized) {
      final key =
          '${s.devicePlatform.name}|${s.kind.name}|${s.appId.toLowerCase()}';
      final list = groups.putIfAbsent(key, () => []);
      if (s.kind != ActivitySessionKind.powerState && list.isNotEmpty) {
        final prev = list.last;
        final gap = s.startedAtUtc.difference(prev.endedAtUtc);
        if (gap <= gapThreshold) {
          prev.absorb(s);
          continue;
        }
      }
      // Deduplicate identical powerState transitions within 60 seconds.
      if (s.kind == ActivitySessionKind.powerState && list.isNotEmpty) {
        final prev = list.last;
        if (prev.latestTitle == s.detailTitle &&
            s.startedAtUtc.difference(prev.startedAtUtc).abs() <=
                const Duration(seconds: 60)) {
          continue;
        }
      }
      list.add(_MergedBucket(s));
    }

    final result = <DeviceActivitySession>[];
    for (final list in groups.values) {
      for (final bucket in list) {
        final built = bucket.build();
        if (built.kind != ActivitySessionKind.powerState &&
            built.durationSeconds < minSeconds) {
          continue;
        }
        result.add(built);
      }
    }

    result.sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
    return result;
  }

  /// Returns a compact chronological digest (capped to [maxSessions]) for
  /// direct injection into `TimelineAiGenerator`'s prompt.
  static List<DeviceActivitySession> buildCompactDigestForDate(
    List<DeviceActivitySession> sessions,
    DateTime dayStartLocal, {
    int maxSessions = 36,
    int maxPowerEvents = 10,
  }) {
    final dayStart = DateTime(
      dayStartLocal.year,
      dayStartLocal.month,
      dayStartLocal.day,
    );
    final dayEnd = dayStart.add(const Duration(days: 1));
    final dayStartUtc = dayStart.toUtc();
    final dayEndUtc = dayEnd.toUtc();

    final clipped = <DeviceActivitySession>[];
    for (final s in sessions) {
      if (s.isDeleted) continue;
      final isPoint = s.kind == ActivitySessionKind.powerState;
      if (isPoint) {
        final local = s.startedAtUtc.toLocal();
        if (local.isBefore(dayStart) || !local.isBefore(dayEnd)) continue;
        clipped.add(s);
        continue;
      }
      if (!s.endedAtUtc.isAfter(dayStartUtc) ||
          !s.startedAtUtc.isBefore(dayEndUtc)) {
        continue;
      }
      final start = s.startedAtUtc.isBefore(dayStartUtc)
          ? dayStartUtc
          : s.startedAtUtc;
      final end = s.endedAtUtc.isAfter(dayEndUtc) ? dayEndUtc : s.endedAtUtc;
      clipped.add(s.copyWith(startedAtUtc: start, endedAtUtc: end));
    }

    final coalesced = coalesce(clipped);
    if (coalesced.length <= maxSessions) return coalesced;

    final powerEvents = coalesced
        .where((s) => s.kind == ActivitySessionKind.powerState)
        .toList();
    final activeSessions = coalesced
        .where((s) => s.kind != ActivitySessionKind.powerState)
        .toList();

    final keptPower = powerEvents.length <= maxPowerEvents
        ? powerEvents
        : [
            ...powerEvents.take(maxPowerEvents ~/ 2),
            ...powerEvents.skip(powerEvents.length - (maxPowerEvents ~/ 2)),
          ];

    final activeBudget = (maxSessions - keptPower.length).clamp(1, maxSessions);
    activeSessions.sort(
      (a, b) => b.durationSeconds.compareTo(a.durationSeconds),
    );
    final keptActive = activeSessions.take(activeBudget).toList();

    final combined = [...keptPower, ...keptActive]
      ..sort((a, b) => a.startedAtUtc.compareTo(b.startedAtUtc));
    return combined;
  }

  static String _collapseAndCap(String text) {
    final collapsed = text.replaceAll(_multiSpacePattern, ' ').trim();
    if (collapsed.length <= _maxTitleLength) return collapsed;
    return '${collapsed.substring(0, _maxTitleLength - 1).trimRight()}…';
  }
}

class _MergedBucket {
  _MergedBucket(DeviceActivitySession first)
    : devicePlatform = first.devicePlatform,
      kind = first.kind,
      appId = first.appId,
      appLabel = first.appLabel,
      startedAtUtc = first.startedAtUtc,
      endedAtUtc = first.endedAtUtc,
      updatedAtUtc = first.updatedAtUtc,
      latestTitle = first.detailTitle {
    if (first.detailTitle != null && first.detailTitle!.isNotEmpty) {
      _titleDurations[first.detailTitle!] = first.durationSeconds + 1;
    }
  }

  final DevicePlatform devicePlatform;
  final ActivitySessionKind kind;
  final String appId;
  String appLabel;
  DateTime startedAtUtc;
  DateTime endedAtUtc;
  DateTime updatedAtUtc;
  String? latestTitle;
  final Map<String, int> _titleDurations = {};

  void absorb(DeviceActivitySession next) {
    if (next.startedAtUtc.isBefore(startedAtUtc)) {
      startedAtUtc = next.startedAtUtc;
    }
    if (next.endedAtUtc.isAfter(endedAtUtc)) {
      endedAtUtc = next.endedAtUtc;
    }
    if (next.updatedAtUtc.isAfter(updatedAtUtc)) {
      updatedAtUtc = next.updatedAtUtc;
    }
    if (appLabel.isEmpty && next.appLabel.isNotEmpty) {
      appLabel = next.appLabel;
    }
    final title = next.detailTitle;
    if (title != null && title.isNotEmpty) {
      latestTitle = title;
      _titleDurations[title] =
          (_titleDurations[title] ?? 0) + next.durationSeconds + 1;
    }
  }

  DeviceActivitySession build() {
    String? chosenTitle = latestTitle;
    if (_titleDurations.isNotEmpty) {
      final ranked = _titleDurations.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      chosenTitle = ranked.first.key;
    }
    return DeviceActivitySession(
      id: DeviceActivitySession.buildDeterministicId(
        devicePlatform: devicePlatform,
        kind: kind,
        appId: appId,
        startedAtUtc: startedAtUtc,
      ),
      devicePlatform: devicePlatform,
      kind: kind,
      appId: appId,
      appLabel: appLabel,
      detailTitle: chosenTitle,
      startedAtUtc: startedAtUtc,
      endedAtUtc: endedAtUtc,
      updatedAtUtc: updatedAtUtc,
    );
  }
}
