import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/tday_store.dart';
import '../../data/tday_store_provider.dart';
import '../../../features/integrations/data/integration_settings.dart';
import '../local_backup_service.dart';
import '../secret_store.dart';
import 'cloud_backup_providers.dart';
import 'cloud_backup_target.dart';

enum CloudBackupFrequency {
  daily('매일', Duration(days: 1)),
  weekly('매주', Duration(days: 7)),
  manual('수동', Duration(days: 36500));

  const CloudBackupFrequency(this.label, this.interval);

  final String label;
  final Duration interval;
}

enum CloudBackupTargetId {
  googleDrive('google_drive', 'Google Drive'),
  oneDrive('onedrive', 'OneDrive');

  const CloudBackupTargetId(this.id, this.displayName);

  final String id;
  final String displayName;
}

class CloudBackupTargetStatus {
  const CloudBackupTargetStatus({
    this.lastSuccessUtc,
    this.lastError,
    this.needsReauth = false,
    this.lastSnapshotName,
    this.consecutiveFailures = 0,
    this.nextRetryAfterUtc,
  });

  factory CloudBackupTargetStatus.fromJson(Map<String, Object?> json) {
    final successRaw = json['lastSuccessUtc'];
    final retryRaw = json['nextRetryAfterUtc'];
    return CloudBackupTargetStatus(
      lastSuccessUtc: successRaw is String
          ? DateTime.tryParse(successRaw)?.toUtc()
          : null,
      lastError: json['lastError'] as String?,
      needsReauth: json['needsReauth'] as bool? ?? false,
      lastSnapshotName: json['lastSnapshotName'] as String?,
      consecutiveFailures: json['consecutiveFailures'] as int? ?? 0,
      nextRetryAfterUtc: retryRaw is String
          ? DateTime.tryParse(retryRaw)?.toUtc()
          : null,
    );
  }

  final DateTime? lastSuccessUtc;
  final String? lastError;
  final bool needsReauth;
  final String? lastSnapshotName;
  final int consecutiveFailures;
  final DateTime? nextRetryAfterUtc;

  Map<String, Object?> toJson() => <String, Object?>{
    'lastSuccessUtc': lastSuccessUtc?.toIso8601String(),
    'lastError': lastError,
    'needsReauth': needsReauth,
    'lastSnapshotName': lastSnapshotName,
    'consecutiveFailures': consecutiveFailures,
    'nextRetryAfterUtc': nextRetryAfterUtc?.toIso8601String(),
  };

  CloudBackupTargetStatus copyWith({
    DateTime? lastSuccessUtc,
    String? lastError,
    bool clearError = false,
    bool? needsReauth,
    String? lastSnapshotName,
    int? consecutiveFailures,
    DateTime? nextRetryAfterUtc,
    bool clearRetry = false,
  }) {
    return CloudBackupTargetStatus(
      lastSuccessUtc: lastSuccessUtc ?? this.lastSuccessUtc,
      lastError: clearError ? null : (lastError ?? this.lastError),
      needsReauth: needsReauth ?? this.needsReauth,
      lastSnapshotName: lastSnapshotName ?? this.lastSnapshotName,
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
      nextRetryAfterUtc: clearRetry
          ? null
          : (nextRetryAfterUtc ?? this.nextRetryAfterUtc),
    );
  }
}

class CloudBackupState {
  const CloudBackupState({
    this.driveEnabled = false,
    this.oneDriveEnabled = false,
    this.frequency = CloudBackupFrequency.daily,
    this.retentionCount = 0,
    this.hasPassphrase = false,
    this.isBackingUp = false,
    this.loaded = false,
    this.statuses = const {},
  });

  final bool driveEnabled;
  final bool oneDriveEnabled;
  final CloudBackupFrequency frequency;
  final int retentionCount;
  final bool hasPassphrase;
  final bool isBackingUp;
  final bool loaded;
  final Map<CloudBackupTargetId, CloudBackupTargetStatus> statuses;

  bool isTargetEnabled(CloudBackupTargetId target) => switch (target) {
    CloudBackupTargetId.googleDrive => driveEnabled,
    CloudBackupTargetId.oneDrive => oneDriveEnabled,
  };

  CloudBackupTargetStatus statusOf(CloudBackupTargetId target) =>
      statuses[target] ?? const CloudBackupTargetStatus();

  CloudBackupState copyWith({
    bool? driveEnabled,
    bool? oneDriveEnabled,
    CloudBackupFrequency? frequency,
    int? retentionCount,
    bool? hasPassphrase,
    bool? isBackingUp,
    bool? loaded,
    Map<CloudBackupTargetId, CloudBackupTargetStatus>? statuses,
  }) {
    return CloudBackupState(
      driveEnabled: driveEnabled ?? this.driveEnabled,
      oneDriveEnabled: oneDriveEnabled ?? this.oneDriveEnabled,
      frequency: frequency ?? this.frequency,
      retentionCount: retentionCount ?? this.retentionCount,
      hasPassphrase: hasPassphrase ?? this.hasPassphrase,
      isBackingUp: isBackingUp ?? this.isBackingUp,
      loaded: loaded ?? this.loaded,
      statuses: statuses ?? this.statuses,
    );
  }
}

/// Manages scheduled and manual encrypted cloud backups to Google Drive and OneDrive.
class CloudBackupScheduler extends Notifier<CloudBackupState> {
  static const String _metaKey = 'cloud_backup_meta';
  static const Duration _resumeCooldown = Duration(minutes: 3);

  Timer? _hourlyTimer;
  Future<void>? _inFlight;
  bool _initialized = false;
  DateTime? _lastAutoCheckUtc;

  SecretStore get _secrets => ref.read(secretStoreProvider);
  TdayStore get _store => ref.read(tdayStoreProvider);
  DateTime Function() get _nowUtc => ref.read(cloudBackupClockProvider);

  @override
  CloudBackupState build() {
    ref.onDispose(() {
      _hourlyTimer?.cancel();
      _hourlyTimer = null;
    });
    Future.microtask(ensureLoaded);
    return const CloudBackupState();
  }

  Future<void> ensureLoaded() async {
    if (_initialized) return;
    _initialized = true;
    final passphrase = await _secrets.read(SecretKeys.cloudBackupPassphrase);
    final rawMeta = await _secrets.read(_metaKey);
    var next = state.copyWith(
      hasPassphrase: passphrase != null && passphrase.length >= 8,
      loaded: true,
    );
    if (rawMeta != null && rawMeta.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map<String, Object?>) {
          final freqName = decoded['frequency'] as String?;
          final freq = CloudBackupFrequency.values.firstWhere(
            (f) => f.name == freqName,
            orElse: () => CloudBackupFrequency.daily,
          );
          final rawRetention = decoded['retentionCount'] as int? ?? 0;
          final retention = rawRetention <= 0 ? 0 : rawRetention.clamp(1, 30);
          final rawStatuses = decoded['statuses'];
          final statuses = <CloudBackupTargetId, CloudBackupTargetStatus>{};
          if (rawStatuses is Map<String, Object?>) {
            for (final target in CloudBackupTargetId.values) {
              final item = rawStatuses[target.id];
              if (item is Map<String, Object?>) {
                statuses[target] = CloudBackupTargetStatus.fromJson(item);
              }
            }
          }
          next = next.copyWith(
            driveEnabled: decoded['driveEnabled'] as bool? ?? false,
            oneDriveEnabled: decoded['oneDriveEnabled'] as bool? ?? false,
            frequency: freq,
            retentionCount: retention,
            statuses: statuses,
          );
        }
      } catch (_) {
        // Ignore corrupted metadata and keep defaults.
      }
    }
    final intSettings = await ref
        .read(integrationSettingsProvider.notifier)
        .ensureLoaded();
    final reconciledDrive =
        next.driveEnabled || intSettings.googleDriveBackupEnabled;
    final reconciledOneDrive =
        next.oneDriveEnabled || intSettings.oneDriveBackupEnabled;
    final changed =
        reconciledDrive != next.driveEnabled ||
        reconciledOneDrive != next.oneDriveEnabled;
    state = next.copyWith(
      driveEnabled: reconciledDrive,
      oneDriveEnabled: reconciledOneDrive,
    );
    if (changed) {
      await _persistMeta();
    }
  }

  Future<void> _persistMeta() async {
    final encodedStatuses = <String, Object?>{};
    for (final entry in state.statuses.entries) {
      encodedStatuses[entry.key.id] = entry.value.toJson();
    }
    await _secrets.write(
      _metaKey,
      jsonEncode(<String, Object?>{
        'driveEnabled': state.driveEnabled,
        'oneDriveEnabled': state.oneDriveEnabled,
        'frequency': state.frequency.name,
        'retentionCount': state.retentionCount,
        'statuses': encodedStatuses,
      }),
    );
  }

  Future<void> setTargetEnabled(
    CloudBackupTargetId target,
    bool enabled, {
    bool syncSettings = true,
  }) async {
    await ensureLoaded();
    state = switch (target) {
      CloudBackupTargetId.googleDrive => state.copyWith(driveEnabled: enabled),
      CloudBackupTargetId.oneDrive => state.copyWith(oneDriveEnabled: enabled),
    };
    await _persistMeta();
    if (syncSettings) {
      final intNotifier = ref.read(integrationSettingsProvider.notifier);
      switch (target) {
        case CloudBackupTargetId.googleDrive:
          await intNotifier.setGoogleDriveBackupEnabled(enabled);
        case CloudBackupTargetId.oneDrive:
          await intNotifier.setOneDriveBackupEnabled(enabled);
      }
    }
  }

  Future<void> setFrequency(CloudBackupFrequency frequency) async {
    await ensureLoaded();
    state = state.copyWith(frequency: frequency);
    await _persistMeta();
  }

  Future<void> setRetentionCount(int count) async {
    await ensureLoaded();
    final nextCount = count <= 0 ? 0 : count.clamp(1, 30);
    state = state.copyWith(retentionCount: nextCount);
    await _persistMeta();
  }

  Future<void> setPassphrase(String passphrase) async {
    if (passphrase.length < 8) {
      throw const CloudBackupException('백업 암호는 8자 이상이어야 합니다.');
    }
    await _secrets.write(SecretKeys.cloudBackupPassphrase, passphrase);
    state = state.copyWith(hasPassphrase: true);
  }

  /// Called once on app start; starts the hourly timer and runs due backups.
  Future<void> onAppStart() async {
    await ensureLoaded();
    _lastAutoCheckUtc = _nowUtc();
    _hourlyTimer ??= Timer.periodic(
      const Duration(hours: 1),
      (_) => unawaited(runDueBackups()),
    );
    await runDueBackups();
  }

  /// Called when the app returns to foreground (throttled to 3-min cooldown).
  Future<void> onAppResume() async {
    await ensureLoaded();
    final now = _nowUtc();
    if (_lastAutoCheckUtc != null &&
        now.difference(_lastAutoCheckUtc!) < _resumeCooldown) {
      return;
    }
    _lastAutoCheckUtc = now;
    await runDueBackups();
  }

  Future<void> runDueBackups() async {
    await ensureLoaded();
    if (state.frequency == CloudBackupFrequency.manual) return;
    await _runWithLock(force: false);
  }

  Future<void> runNow() async {
    await ensureLoaded();
    await _runWithLock(force: true);
  }

  Future<void> _runWithLock({required bool force}) {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _executeBackup(force: force).whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<void> _executeBackup({required bool force}) async {
    final enabledTargets = CloudBackupTargetId.values
        .where(state.isTargetEnabled)
        .toList();
    if (enabledTargets.isEmpty) return;

    final passphrase = await _secrets.read(SecretKeys.cloudBackupPassphrase);
    if (passphrase == null || passphrase.length < 8) {
      if (force) {
        throw const CloudBackupException('백업 암호를 먼저 설정해 주세요.');
      }
      return;
    }

    final now = _nowUtc();
    final dueTargets = <CloudBackupTargetId>[];
    for (final target in enabledTargets) {
      if (force || _isTargetDue(target, now)) {
        dueTargets.add(target);
      }
    }
    if (dueTargets.isEmpty) return;

    state = state.copyWith(isBackingUp: true);
    try {
      final bytes = encodeEncryptedBackupBytes(
        data: _store.toJson(),
        passphrase: passphrase,
        nowUtc: _nowUtc,
      );
      final fileName = _buildSnapshotFileName(now);

      for (final targetId in dueTargets) {
        await _backupToTarget(targetId, fileName, bytes, now);
      }
    } finally {
      state = state.copyWith(isBackingUp: false);
      await _persistMeta();
    }
  }

  bool _isTargetDue(CloudBackupTargetId targetId, DateTime now) {
    final status = state.statusOf(targetId);
    final retryAt = status.nextRetryAfterUtc;
    if (retryAt != null && now.isBefore(retryAt)) {
      return false;
    }
    final lastSuccess = status.lastSuccessUtc;
    if (lastSuccess == null) return true;
    return now.difference(lastSuccess) >= state.frequency.interval;
  }

  Future<void> _backupToTarget(
    CloudBackupTargetId targetId,
    String fileName,
    Uint8List bytes,
    DateTime now,
  ) async {
    final target = _targetFor(targetId);
    try {
      final snapshot = await target.upload(fileName, bytes);
      await _pruneOldSnapshots(target);
      final nextStatuses =
          Map<CloudBackupTargetId, CloudBackupTargetStatus>.from(
            state.statuses,
          );
      nextStatuses[targetId] = CloudBackupTargetStatus(
        lastSuccessUtc: now,
        lastSnapshotName: snapshot.name,
        consecutiveFailures: 0,
      );
      state = state.copyWith(statuses: nextStatuses);
    } on CloudBackupException catch (e) {
      _recordFailure(targetId, e.message, e.needsReauth, now);
    } catch (e) {
      _recordFailure(targetId, '백업 실패: $e', false, now);
    }
  }

  void _recordFailure(
    CloudBackupTargetId targetId,
    String message,
    bool needsReauth,
    DateTime now,
  ) {
    final prev = state.statusOf(targetId);
    final failures = prev.consecutiveFailures + 1;
    final backoffMinutes = 1 << min(failures - 1, 6);
    final nextStatuses = Map<CloudBackupTargetId, CloudBackupTargetStatus>.from(
      state.statuses,
    );
    nextStatuses[targetId] = prev.copyWith(
      lastError: message,
      needsReauth: needsReauth,
      consecutiveFailures: failures,
      nextRetryAfterUtc: now.add(Duration(minutes: backoffMinutes)),
    );
    state = state.copyWith(statuses: nextStatuses);
  }

  Future<void> _pruneOldSnapshots(CloudBackupTarget target) async {
    if (state.retentionCount <= 0) return;
    final snapshots = await target.list();
    if (snapshots.length <= state.retentionCount) return;
    final toDelete = snapshots.skip(state.retentionCount);
    for (final snap in toDelete) {
      try {
        await target.delete(snap.id);
      } catch (_) {
        // Best-effort pruning; do not fail the backup itself.
      }
    }
  }

  Future<List<CloudBackupSnapshot>> listSnapshots(
    CloudBackupTargetId targetId,
  ) async {
    return _targetFor(targetId).list();
  }

  Future<BackupRestorePreview> downloadAndPreview({
    required CloudBackupTargetId targetId,
    required String snapshotId,
    required String passphrase,
  }) async {
    final bytes = await _targetFor(targetId).download(snapshotId);
    return decodeEncryptedBackupBytes(
      bytes: bytes,
      snapshotId: snapshotId,
      passphrase: passphrase,
    );
  }

  Future<void> restoreFromPreview(BackupRestorePreview preview) async {
    _store.loadFromJson(preview.payload);
  }

  Future<void> deleteSnapshot(
    CloudBackupTargetId targetId,
    String snapshotId,
  ) async {
    await _targetFor(targetId).delete(snapshotId);
  }

  CloudBackupTarget _targetFor(CloudBackupTargetId targetId) =>
      switch (targetId) {
        CloudBackupTargetId.googleDrive => ref.read(
          googleDriveBackupTargetProvider,
        ),
        CloudBackupTargetId.oneDrive => ref.read(oneDriveBackupTargetProvider),
      };

  static String _buildSnapshotFileName(DateTime utcNow) {
    final local = utcNow.toLocal();
    final rawHost = Platform.localHostname.toLowerCase();
    final device = rawHost.replaceAll(RegExp(r'[^a-z0-9_-]'), '');
    final safeDevice = device.isEmpty ? 'device' : device;
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return 'tday-$safeDevice-$y$m$d-$hh$mm$ss.tdayenc';
  }
}
