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
  });

  final bool googleDriveBackupEnabled;
  final bool oneDriveBackupEnabled;
  final bool googleCalendarEnabled;
  final bool googleTasksEnabled;
  final bool gmailSuggestionsEnabled;
  final String? googleDesktopClientIdOverride;
  final String? googleServerClientIdOverride;
  final String? msClientIdOverride;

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
    final store = ref.read(secretStoreProvider);
    final raw = await store.read(_storageKey);
    if (raw == null || raw.isEmpty) return state;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        state = IntegrationSettings.fromJson(decoded);
      }
    } catch (_) {
      // Ignore malformed settings and keep defaults.
    }
    return state;
  }

  Future<void> _save(IntegrationSettings next) async {
    state = next;
    final store = ref.read(secretStoreProvider);
    await store.write(_storageKey, jsonEncode(next.toJson()));
  }

  Future<void> setGoogleDriveBackupEnabled(bool enabled) =>
      _save(state.copyWith(googleDriveBackupEnabled: enabled));

  Future<void> setOneDriveBackupEnabled(bool enabled) =>
      _save(state.copyWith(oneDriveBackupEnabled: enabled));

  Future<void> setGoogleCalendarEnabled(bool enabled) =>
      _save(state.copyWith(googleCalendarEnabled: enabled));

  Future<void> setGoogleTasksEnabled(bool enabled) =>
      _save(state.copyWith(googleTasksEnabled: enabled));

  Future<void> setGmailSuggestionsEnabled(bool enabled) =>
      _save(state.copyWith(gmailSuggestionsEnabled: enabled));

  Future<void> clearGoogleServices() => _save(
    state.copyWith(
      googleDriveBackupEnabled: false,
      googleCalendarEnabled: false,
      googleTasksEnabled: false,
      gmailSuggestionsEnabled: false,
    ),
  );

  Future<void> clearMicrosoftServices() =>
      _save(state.copyWith(oneDriveBackupEnabled: false));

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
      ),
    );
  }
}

final integrationSettingsProvider =
    NotifierProvider<IntegrationSettingsNotifier, IntegrationSettings>(
      IntegrationSettingsNotifier.new,
    );
