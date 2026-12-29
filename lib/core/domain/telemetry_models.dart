import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

/// Source device platform for a collected [DeviceActivitySession].
enum DevicePlatform {
  android,
  windows;

  static DevicePlatform fromName(String? value) {
    return DevicePlatform.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DevicePlatform.android,
    );
  }
}

/// Kind of device usage, focus, media, power, idle, or browser title session.
enum ActivitySessionKind {
  appUsage,
  windowFocus,
  mediaPlayback,
  powerState,
  afkIdle,
  browserHistory;

  static ActivitySessionKind fromName(String? value) {
    return ActivitySessionKind.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ActivitySessionKind.appUsage,
    );
  }
}

/// Normalized, privacy-sanitized device usage/power telemetry interval.
///
/// Re-querying OS historical logs (Android `UsageStatsManager` or Windows
/// `EventLog`) produces deterministic [id]s via [buildDeterministicId] so
/// repeated ingests and cross-device sync merges remain idempotent.
class DeviceActivitySession {
  const DeviceActivitySession({
    required this.id,
    required this.devicePlatform,
    required this.kind,
    required this.appId,
    required this.appLabel,
    this.detailTitle,
    required this.startedAtUtc,
    required this.endedAtUtc,
    required this.updatedAtUtc,
    this.isDeleted = false,
  });

  final String id;
  final DevicePlatform devicePlatform;
  final ActivitySessionKind kind;
  final String appId;
  final String appLabel;
  final String? detailTitle;
  final DateTime startedAtUtc;
  final DateTime endedAtUtc;
  final DateTime updatedAtUtc;
  final bool isDeleted;

  /// Duration in whole seconds (never negative).
  int get durationSeconds =>
      math.max(0, endedAtUtc.difference(startedAtUtc).inSeconds);

  /// Generates a deterministic, collision-resistant ID for idempotent upsert.
  static String buildDeterministicId({
    required DevicePlatform devicePlatform,
    required ActivitySessionKind kind,
    required String appId,
    required DateTime startedAtUtc,
  }) {
    final normalizedApp = appId.trim().toLowerCase();
    final key =
        '${devicePlatform.name}|${kind.name}|$normalizedApp|'
        '${startedAtUtc.toUtc().millisecondsSinceEpoch}';
    final digest = sha1.convert(utf8.encode(key)).toString().substring(0, 16);
    return 'tel_${devicePlatform.name}_${kind.name}_$digest';
  }

  DeviceActivitySession copyWith({
    String? id,
    DevicePlatform? devicePlatform,
    ActivitySessionKind? kind,
    String? appId,
    String? appLabel,
    String? detailTitle,
    bool clearDetailTitle = false,
    DateTime? startedAtUtc,
    DateTime? endedAtUtc,
    DateTime? updatedAtUtc,
    bool? isDeleted,
  }) {
    return DeviceActivitySession(
      id: id ?? this.id,
      devicePlatform: devicePlatform ?? this.devicePlatform,
      kind: kind ?? this.kind,
      appId: appId ?? this.appId,
      appLabel: appLabel ?? this.appLabel,
      detailTitle: clearDetailTitle ? null : (detailTitle ?? this.detailTitle),
      startedAtUtc: startedAtUtc ?? this.startedAtUtc,
      endedAtUtc: endedAtUtc ?? this.endedAtUtc,
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'devicePlatform': devicePlatform.name,
    'kind': kind.name,
    'appId': appId,
    'appLabel': appLabel,
    if (detailTitle != null) 'detailTitle': detailTitle,
    'startedAtUtc': startedAtUtc.toUtc().toIso8601String(),
    'endedAtUtc': endedAtUtc.toUtc().toIso8601String(),
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'isDeleted': isDeleted,
  };

  factory DeviceActivitySession.fromJson(Map<String, Object?> json) {
    final platform = DevicePlatform.fromName(json['devicePlatform'] as String?);
    final kind = ActivitySessionKind.fromName(json['kind'] as String?);
    final appId = (json['appId'] as String? ?? '').trim();
    final start =
        DateTime.tryParse(json['startedAtUtc'] as String? ?? '')?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final rawEnd =
        DateTime.tryParse(json['endedAtUtc'] as String? ?? '')?.toUtc() ??
        start;
    final end = rawEnd.isBefore(start) ? start : rawEnd;
    final updated =
        DateTime.tryParse(json['updatedAtUtc'] as String? ?? '')?.toUtc() ??
        end;
    final rawId = (json['id'] as String? ?? '').trim();
    return DeviceActivitySession(
      id: rawId.isEmpty
          ? buildDeterministicId(
              devicePlatform: platform,
              kind: kind,
              appId: appId,
              startedAtUtc: start,
            )
          : rawId,
      devicePlatform: platform,
      kind: kind,
      appId: appId,
      appLabel: (json['appLabel'] as String? ?? appId).trim(),
      detailTitle: json['detailTitle'] as String?,
      startedAtUtc: start,
      endedAtUtc: end,
      updatedAtUtc: updated,
      isDeleted: json['isDeleted'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceActivitySession &&
          id == other.id &&
          devicePlatform == other.devicePlatform &&
          kind == other.kind &&
          appId == other.appId &&
          appLabel == other.appLabel &&
          detailTitle == other.detailTitle &&
          startedAtUtc == other.startedAtUtc &&
          endedAtUtc == other.endedAtUtc &&
          updatedAtUtc == other.updatedAtUtc &&
          isDeleted == other.isDeleted;

  @override
  int get hashCode => Object.hash(
    id,
    devicePlatform,
    kind,
    appId,
    appLabel,
    detailTitle,
    startedAtUtc,
    endedAtUtc,
    updatedAtUtc,
    isDeleted,
  );
}
