import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/secret_store.dart';

/// Persisted user preferences for cloud integrations and OAuth client overrides.
///
/// Secrets (like `googleDesktopClientSecret`) are NEVER stored here; they live
/// exclusively in [SecretStore].
class IntegrationSettings {
  const IntegrationSettings({
    this.googleDriveBackupEnabled = false,
    this.oneDriveBackupEnabled = false,
    this.googleCalendarEnabled = false,
    this.googleTasksEnabled = false,
    this.gmailSuggestionsEnabled = false,
    this.googleDesktopClientIdOverride,
    this.googleServerClientIdOverride,
    this.msClientIdOverride,
    this.updatedAtUtc,
  });

  final bool googleDriveBackupEnabled;
  final bool oneDriveBackupEnabled;
  final bool googleCalendarEnabled;
  final bool googleTasksEnabled;
  final bool gmailSuggestionsEnabled;
  final String? googleDesktopClientIdOverride;
  final String? googleServerClientIdOverride;
  final String? msClientIdOverride;
  final DateTime? updatedAtUtc;

  IntegrationSettings copyWith({
    bool? googleDriveBackupEnabled,
    bool? oneDriveBackupEnabled,
    bool? googleCalendarEnabled,
    bool? googleTasksEnabled,
    bool? gmailSuggestionsEnabled,
    String? googleDesktopClientIdOverride,
    bool clearGoogleDesktopClientIdOverride = false,
    String? googleServerClientIdOverride,
    bool clearGoogleServerClientIdOverride = false,
    String? msClientIdOverride,
    bool clearMsClientIdOverride = false,
    DateTime? updatedAtUtc,
  }) {
    return IntegrationSettings(
      googleDriveBackupEnabled:
          googleDriveBackupEnabled ?? this.googleDriveBackupEnabled,
      oneDriveBackupEnabled:
          oneDriveBackupEnabled ?? this.oneDriveBackupEnabled,
      googleCalendarEnabled:
          googleCalendarEnabled ?? this.googleCalendarEnabled,
      googleTasksEnabled: googleTasksEnabled ?? this.googleTasksEnabled,
      gmailSuggestionsEnabled:
          gmailSuggestionsEnabled ?? this.gmailSuggestionsEnabled,
      googleDesktopClientIdOverride: clearGoogleDesktopClientIdOverride
          ? null
          : (googleDesktopClientIdOverride ??
                this.googleDesktopClientIdOverride),
      googleServerClientIdOverride: clearGoogleServerClientIdOverride
          ? null
          : (googleServerClientIdOverride ?? this.googleServerClientIdOverride),
      msClientIdOverride: clearMsClientIdOverride
          ? null
          : (msClientIdOverride ?? this.msClientIdOverride),
      updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    );
  }

  Map<String, dynamic> toJson() => {
    'googleDriveBackupEnabled': googleDriveBackupEnabled,
    'oneDriveBackupEnabled': oneDriveBackupEnabled,
    'googleCalendarEnabled': googleCalendarEnabled,
    'googleTasksEnabled': googleTasksEnabled,
    'gmailSuggestionsEnabled': gmailSuggestionsEnabled,
    if (googleDesktopClientIdOverride != null)
      'googleDesktopClientIdOverride': googleDesktopClientIdOverride,
    if (googleServerClientIdOverride != null)
      'googleServerClientIdOverride': googleServerClientIdOverride,
    if (msClientIdOverride != null) 'msClientIdOverride': msClientIdOverride,
    if (updatedAtUtc != null)
      'updatedAtUtc': updatedAtUtc!.toUtc().toIso8601String(),
  };

  factory IntegrationSettings.fromJson(Map<String, dynamic> json) {
    return IntegrationSettings(
      googleDriveBackupEnabled:
          json['googleDriveBackupEnabled'] as bool? ?? false,
      oneDriveBackupEnabled: json['oneDriveBackupEnabled'] as bool? ?? false,
      googleCalendarEnabled: json['googleCalendarEnabled'] as bool? ?? false,
      googleTasksEnabled: json['googleTasksEnabled'] as bool? ?? false,
      gmailSuggestionsEnabled:
          json['gmailSuggestionsEnabled'] as bool? ?? false,
      googleDesktopClientIdOverride:
          json['googleDesktopClientIdOverride'] as String?,
      googleServerClientIdOverride:
          json['googleServerClientIdOverride'] as String?,
      msClientIdOverride: json['msClientIdOverride'] as String?,
      updatedAtUtc: json['updatedAtUtc'] is String
          ? DateTime.tryParse(json['updatedAtUtc'] as String)?.toUtc()
          : null,
    );
  }
}

class IntegrationSettingsNotifier extends Notifier<IntegrationSettings> {
  static const _storageKey = 'integration_settings_v1';
  Future<IntegrationSettings>? _loadFuture;

  @override
  IntegrationSettings build() {
    _loadFuture = _load();
    return const IntegrationSettings();
  }

  Future<IntegrationSettings> ensureLoaded() =>
      _loadFuture ?? (_loadFuture = _load());

  Future<IntegrationSettings> _load() async {
    try {
      final store = ref.read(secretStoreProvider);
      final raw = await store.read(_storageKey);
      if (raw == null || raw.isEmpty) return state;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        state = IntegrationSettings.fromJson(decoded);
      }
    } catch (_) {
      // Ignore missing platform bindings or malformed settings and keep defaults.
    }
    return state;
  }

  Future<void> _save(IntegrationSettings next) async {
    final stamped = next.copyWith(
      updatedAtUtc: next.updatedAtUtc ?? DateTime.now().toUtc(),
    );
    state = stamped;
    try {
      final store = ref.read(secretStoreProvider);
      await store.write(_storageKey, jsonEncode(stamped.toJson()));
    } catch (_) {
      // Ignore missing platform bindings in headless unit tests.
    }
  }

  /// Merges remote integration settings when the remote timestamp is newer.
  Future<bool> mergeRemoteJson(Map<String, Object?> remoteJson) async {
    await ensureLoaded();
    final remote = IntegrationSettings.fromJson(
      Map<String, dynamic>.from(remoteJson),
    );
    final localUpdated = state.updatedAtUtc;
    final remoteUpdated = remote.updatedAtUtc;
    if (localUpdated != null &&
        (remoteUpdated == null || !remoteUpdated.isAfter(localUpdated))) {
      return false;
    }
    await _save(remote);
    return true;
  }

  Future<void> setGoogleDriveBackupEnabled(bool enabled) => _save(
    state.copyWith(
      googleDriveBackupEnabled: enabled,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> setOneDriveBackupEnabled(bool enabled) => _save(
    state.copyWith(
      oneDriveBackupEnabled: enabled,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> setGoogleCalendarEnabled(bool enabled) => _save(
    state.copyWith(
      googleCalendarEnabled: enabled,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> setGoogleTasksEnabled(bool enabled) => _save(
    state.copyWith(
      googleTasksEnabled: enabled,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> setGmailSuggestionsEnabled(bool enabled) => _save(
    state.copyWith(
      gmailSuggestionsEnabled: enabled,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> clearGoogleServices() => _save(
    state.copyWith(
      googleDriveBackupEnabled: false,
      googleCalendarEnabled: false,
      googleTasksEnabled: false,
      gmailSuggestionsEnabled: false,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> clearMicrosoftServices() => _save(
    state.copyWith(
      oneDriveBackupEnabled: false,
      updatedAtUtc: DateTime.now().toUtc(),
    ),
  );

  Future<void> setClientIdOverrides({
    String? googleDesktopClientId,
    String? googleServerClientId,
    String? msClientId,
  }) {
    final desktop = googleDesktopClientId?.trim();
    final server = googleServerClientId?.trim();
    final ms = msClientId?.trim();
    return _save(
      state.copyWith(
        googleDesktopClientIdOverride: desktop,
        clearGoogleDesktopClientIdOverride: desktop == null || desktop.isEmpty,
        googleServerClientIdOverride: server,
        clearGoogleServerClientIdOverride: server == null || server.isEmpty,
        msClientIdOverride: ms,
        clearMsClientIdOverride: ms == null || ms.isEmpty,
        updatedAtUtc: DateTime.now().toUtc(),
      ),
    );
  }
}

final integrationSettingsProvider =
    NotifierProvider<IntegrationSettingsNotifier, IntegrationSettings>(
      IntegrationSettingsNotifier.new,
    );
