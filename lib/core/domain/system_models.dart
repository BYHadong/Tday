/// Raw notification captured by Android NotificationListenerService.
class RawNotificationItem {
  const RawNotificationItem({
    required this.id,
    required this.packageName,
    required this.title,
    required this.body,
    required this.receivedAtUtc,
    this.isParsed = false,
  });

  final String id;
  final String packageName;
  final String title;
  final String body;
  final DateTime receivedAtUtc;
  final bool isParsed;

  Map<String, Object?> toJson() => {
    'id': id,
    'packageName': packageName,
    'title': title,
    'body': body,
    'receivedAtUtc': receivedAtUtc.toIso8601String(),
    'isParsed': isParsed,
  };

  factory RawNotificationItem.fromJson(Map<String, Object?> json) =>
      RawNotificationItem(
        id: json['id'] as String,
        packageName: json['packageName'] as String,
        title: json['title'] as String,
        body: json['body'] as String,
        receivedAtUtc: DateTime.parse(json['receivedAtUtc'] as String),
        isParsed: json['isParsed'] as bool? ?? false,
      );
}

/// Indexed text chunk with optional vector embedding for hybrid RAG search.
class RagChunk {
  const RagChunk({
    required this.id,
    required this.sourceType,
    required this.sourceId,
    required this.dateKey,
    required this.text,
    this.embedding = const [],
  });

  final String id;
  final String sourceType;
  final String sourceId;
  final String dateKey;
  final String text;
  final List<double> embedding;

  Map<String, Object?> toJson() => {
    'id': id,
    'sourceType': sourceType,
    'sourceId': sourceId,
    'dateKey': dateKey,
    'text': text,
    'embedding': embedding,
  };

  factory RagChunk.fromJson(Map<String, Object?> json) => RagChunk(
    id: json['id'] as String,
    sourceType: json['sourceType'] as String,
    sourceId: json['sourceId'] as String,
    dateKey: json['dateKey'] as String,
    text: json['text'] as String,
    embedding:
        (json['embedding'] as List<Object?>?)
            ?.map((e) => (e as num).toDouble())
            .toList() ??
        const [],
  );
}

/// Paired desktop or mobile device for local LAN sync.
///
/// [authToken] is the per-device secret issued by the PC hub at pairing time.
/// The hub uses it to recognise the phone and the phone sends it with every
/// sync request; it is stored only in the encrypted local vault.
class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.host,
    required this.port,
    this.authToken = '',
    this.lastSyncedAtUtc,
    this.isConnected = false,
  });

  final String id;
  final String name;
  final String platform;
  final String host;
  final int port;
  final String authToken;
  final DateTime? lastSyncedAtUtc;
  final bool isConnected;

  PairedDevice copyWith({
    String? name,
    String? host,
    int? port,
    String? authToken,
    DateTime? lastSyncedAtUtc,
    bool? isConnected,
  }) {
    return PairedDevice(
      id: id,
      name: name ?? this.name,
      platform: platform,
      host: host ?? this.host,
      port: port ?? this.port,
      authToken: authToken ?? this.authToken,
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      isConnected: isConnected ?? this.isConnected,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'platform': platform,
    'host': host,
    'port': port,
    'authToken': authToken,
    'lastSyncedAtUtc': lastSyncedAtUtc?.toIso8601String(),
    'isConnected': isConnected,
  };

  factory PairedDevice.fromJson(Map<String, Object?> json) => PairedDevice(
    id: json['id'] as String,
    name: json['name'] as String,
    platform: json['platform'] as String,
    host: json['host'] as String,
    port: json['port'] as int,
    authToken: json['authToken'] as String? ?? '',
    lastSyncedAtUtc: json['lastSyncedAtUtc'] == null
        ? null
        : DateTime.parse(json['lastSyncedAtUtc'] as String),
    isConnected: json['isConnected'] as bool? ?? false,
  );
}

/// Status of an imported Excel/CSV file job.
class ImportJob {
  const ImportJob({
    required this.id,
    required this.fileName,
    required this.format,
    required this.totalRows,
    required this.importedRows,
    required this.skippedRows,
    required this.createdAtUtc,
    required this.status,
  });

  final String id;
  final String fileName;
  final String format;
  final int totalRows;
  final int importedRows;
  final int skippedRows;
  final DateTime createdAtUtc;
  final String status;
}

/// Record of a LAN sync session.
class SyncLog {
  const SyncLog({
    required this.id,
    required this.deviceId,
    required this.syncedAtUtc,
    required this.pushedCount,
    required this.pulledCount,
    this.isSuccess = true,
    this.errorMessage = '',
  });

  final String id;
  final String deviceId;
  final DateTime syncedAtUtc;
  final int pushedCount;
  final int pulledCount;
  final bool isSuccess;
  final String errorMessage;
}

/// Local or optional BYOK LLM configuration.
class LlmConfig {
  const LlmConfig({
    this.provider = 'local',
    this.endpointUrl = 'http://127.0.0.1:11434',
    this.modelName = 'qwen2.5:7b',
    this.isLocalOnly = true,
    this.hasApiKey = false,
    this.cloudProvider,
    this.cloudModel,
    this.cloudConsentAtUtc,
  });

  final String provider;
  final String endpointUrl;
  final String modelName;
  final bool isLocalOnly;
  final bool hasApiKey;
  final String? cloudProvider;
  final String? cloudModel;
  final DateTime? cloudConsentAtUtc;

  bool get isCloudReady =>
      !isLocalOnly &&
      cloudProvider != null &&
      cloudProvider!.isNotEmpty &&
      cloudConsentAtUtc != null &&
      hasApiKey;

  LlmConfig copyWith({
    String? provider,
    String? endpointUrl,
    String? modelName,
    bool? isLocalOnly,
    bool? hasApiKey,
    String? cloudProvider,
    bool clearCloudProvider = false,
    String? cloudModel,
    bool clearCloudModel = false,
    DateTime? cloudConsentAtUtc,
    bool clearCloudConsent = false,
  }) {
    return LlmConfig(
      provider: provider ?? this.provider,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      modelName: modelName ?? this.modelName,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
      hasApiKey: hasApiKey ?? this.hasApiKey,
      cloudProvider: clearCloudProvider
          ? null
          : (cloudProvider ?? this.cloudProvider),
      cloudModel: clearCloudModel ? null : (cloudModel ?? this.cloudModel),
      cloudConsentAtUtc: clearCloudConsent
          ? null
          : (cloudConsentAtUtc ?? this.cloudConsentAtUtc),
    );
  }

  Map<String, Object?> toJson() => {
    'provider': provider,
    'endpointUrl': endpointUrl,
    'modelName': modelName,
    'isLocalOnly': isLocalOnly,
    'hasApiKey': hasApiKey,
    if (cloudProvider != null) 'cloudProvider': cloudProvider,
    if (cloudModel != null) 'cloudModel': cloudModel,
    if (cloudConsentAtUtc != null)
      'cloudConsentAtUtc': cloudConsentAtUtc!.toUtc().toIso8601String(),
  };

  factory LlmConfig.fromJson(Map<String, Object?> json) => LlmConfig(
    provider: json['provider'] as String? ?? 'local',
    endpointUrl: json['endpointUrl'] as String? ?? 'http://127.0.0.1:11434',
    modelName: json['modelName'] as String? ?? 'qwen2.5:7b',
    isLocalOnly: json['isLocalOnly'] as bool? ?? true,
    hasApiKey: json['hasApiKey'] as bool? ?? false,
    cloudProvider: json['cloudProvider'] as String?,
    cloudModel: json['cloudModel'] as String?,
    cloudConsentAtUtc: json['cloudConsentAtUtc'] is String
        ? DateTime.tryParse(json['cloudConsentAtUtc'] as String)?.toUtc()
        : null,
  );
}

/// Returns whether LLM-powered UI/actions are allowed on the current platform.
///
/// Desktop platforms always support local Ollama inference; mobile platforms
/// only enable LLM features when a BYOK external API key + consent is ready.
bool canUseLlm(LlmConfig config, {required bool isDesktopPlatform}) =>
    isDesktopPlatform || config.isCloudReady;

/// Persisted application settings stored in the local vault.
class AppSettings {
  const AppSettings({
    this.hasCompletedOnboarding = false,
    this.languageCode = 'ko',
    this.pinCodeHash,
    this.isAppLockEnabled = false,
    this.backupDirPath = '',
    this.backupRetainCount = 0,
    this.isLanConnected = false,
    this.isVaultInitialized = false,
    this.localDeviceId = '',
    this.targetActiveMinutes = 480,
    this.sleepDetectionEnabled = false,
    this.sleepHeuristicFallbackEnabled = true,
    this.mobileUsageTelemetryEnabled = true,
    this.pcActivityTelemetryEnabled = true,
    this.pcMinimizeToTrayOnClose = true,
    this.pcLaunchAtStartup = true,
    this.pcLaunchAtStartupConfigured = false,
    this.pcBrowserHistoryBackfillEnabled = false,
    this.pcExcludedExecutables = const [],
    this.lastSeenAppVersion = '',
  });

  final bool hasCompletedOnboarding;
  final String languageCode;
  final String? pinCodeHash;
  final bool isAppLockEnabled;
  final String backupDirPath;
  final int backupRetainCount;
  final bool isLanConnected;
  final bool isVaultInitialized;

  /// Stable random ID of this install, used as the LAN pairing identity.
  final String localDeviceId;

  /// Daily target active time in minutes used on Home progress rings.
  final int targetActiveMinutes;

  /// Enables 3-tier privacy-first sleep detection on Android.
  final bool sleepDetectionEnabled;

  /// Allows Tier 3 overnight screen-off heuristic fallback when Tiers 1/2 are absent.
  final bool sleepHeuristicFallbackEnabled;

  /// Enables retroactive Android app usage, screen/power, and media title collection.
  final bool mobileUsageTelemetryEnabled;

  /// Enables Windows hybrid foreground focus, AFK, audio, and power log collection.
  final bool pcActivityTelemetryEnabled;

  /// Hides the Windows desktop window to the system tray when clicking close (X).
  final bool pcMinimizeToTrayOnClose;

  /// Launches Tday minimized to the system tray on Windows sign-in (`HKCU\...\Run`).
  final bool pcLaunchAtStartup;

  /// Tracks whether the user explicitly toggled [pcLaunchAtStartup].
  /// Legacy vaults without this flag auto-upgrade to `true` once.
  final bool pcLaunchAtStartupConfigured;

  /// Strictly opt-in read-only Chromium browser title backfill (default OFF).
  final bool pcBrowserHistoryBackfillEnabled;

  /// User-configured executable basenames excluded from PC foreground tracking.
  final List<String> pcExcludedExecutables;

  /// Last app version observed on startup (used to detect post-upgrade runs).
  final String lastSeenAppVersion;

  AppSettings copyWith({
    bool? hasCompletedOnboarding,
    String? languageCode,
    String? pinCodeHash,
    bool clearPinCodeHash = false,
    bool? isAppLockEnabled,
    String? backupDirPath,
    int? backupRetainCount,
    bool? isLanConnected,
    bool? isVaultInitialized,
    String? localDeviceId,
    int? targetActiveMinutes,
    bool? sleepDetectionEnabled,
    bool? sleepHeuristicFallbackEnabled,
    bool? mobileUsageTelemetryEnabled,
    bool? pcActivityTelemetryEnabled,
    bool? pcMinimizeToTrayOnClose,
    bool? pcLaunchAtStartup,
    bool? pcLaunchAtStartupConfigured,
    bool? pcBrowserHistoryBackfillEnabled,
    List<String>? pcExcludedExecutables,
    String? lastSeenAppVersion,
  }) {
    return AppSettings(
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      languageCode: languageCode ?? this.languageCode,
      pinCodeHash: clearPinCodeHash ? null : (pinCodeHash ?? this.pinCodeHash),
      isAppLockEnabled: isAppLockEnabled ?? this.isAppLockEnabled,
      backupDirPath: backupDirPath ?? this.backupDirPath,
      backupRetainCount: backupRetainCount ?? this.backupRetainCount,
      isLanConnected: isLanConnected ?? this.isLanConnected,
      isVaultInitialized: isVaultInitialized ?? this.isVaultInitialized,
      localDeviceId: localDeviceId ?? this.localDeviceId,
      targetActiveMinutes: targetActiveMinutes ?? this.targetActiveMinutes,
      sleepDetectionEnabled:
          sleepDetectionEnabled ?? this.sleepDetectionEnabled,
      sleepHeuristicFallbackEnabled:
          sleepHeuristicFallbackEnabled ?? this.sleepHeuristicFallbackEnabled,
      mobileUsageTelemetryEnabled:
          mobileUsageTelemetryEnabled ?? this.mobileUsageTelemetryEnabled,
      pcActivityTelemetryEnabled:
          pcActivityTelemetryEnabled ?? this.pcActivityTelemetryEnabled,
      pcMinimizeToTrayOnClose:
          pcMinimizeToTrayOnClose ?? this.pcMinimizeToTrayOnClose,
      pcLaunchAtStartup: pcLaunchAtStartup ?? this.pcLaunchAtStartup,
      pcLaunchAtStartupConfigured:
          pcLaunchAtStartupConfigured ?? this.pcLaunchAtStartupConfigured,
      pcBrowserHistoryBackfillEnabled:
          pcBrowserHistoryBackfillEnabled ??
          this.pcBrowserHistoryBackfillEnabled,
      pcExcludedExecutables:
          pcExcludedExecutables ?? this.pcExcludedExecutables,
      lastSeenAppVersion: lastSeenAppVersion ?? this.lastSeenAppVersion,
    );
  }

  Map<String, Object?> toJson() => {
    'hasCompletedOnboarding': hasCompletedOnboarding,
    'languageCode': languageCode,
    'pinCodeHash': pinCodeHash,
    'isAppLockEnabled': isAppLockEnabled,
    'backupDirPath': backupDirPath,
    'backupRetainCount': backupRetainCount,
    'isLanConnected': isLanConnected,
    'isVaultInitialized': isVaultInitialized,
    'localDeviceId': localDeviceId,
    'targetActiveMinutes': targetActiveMinutes,
    'sleepDetectionEnabled': sleepDetectionEnabled,
    'sleepHeuristicFallbackEnabled': sleepHeuristicFallbackEnabled,
    'mobileUsageTelemetryEnabled': mobileUsageTelemetryEnabled,
    'pcActivityTelemetryEnabled': pcActivityTelemetryEnabled,
    'pcMinimizeToTrayOnClose': pcMinimizeToTrayOnClose,
    'pcLaunchAtStartup': pcLaunchAtStartup,
    'pcLaunchAtStartupConfigured': pcLaunchAtStartupConfigured,
    'pcBrowserHistoryBackfillEnabled': pcBrowserHistoryBackfillEnabled,
    'pcExcludedExecutables': pcExcludedExecutables,
    'lastSeenAppVersion': lastSeenAppVersion,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    final launchConfigured =
        json['pcLaunchAtStartupConfigured'] as bool? ?? false;
    return AppSettings(
      hasCompletedOnboarding: json['hasCompletedOnboarding'] as bool? ?? false,
      languageCode: json['languageCode'] as String? ?? 'ko',
      pinCodeHash: json['pinCodeHash'] as String?,
      isAppLockEnabled: json['isAppLockEnabled'] as bool? ?? false,
      backupDirPath: json['backupDirPath'] as String? ?? '',
      backupRetainCount: json['backupRetainCount'] as int? ?? 0,
      isLanConnected: json['isLanConnected'] as bool? ?? false,
      isVaultInitialized: json['isVaultInitialized'] as bool? ?? false,
      localDeviceId: json['localDeviceId'] as String? ?? '',
      targetActiveMinutes: (json['targetActiveMinutes'] as int? ?? 480).clamp(
        60,
        1440,
      ),
      sleepDetectionEnabled: json['sleepDetectionEnabled'] as bool? ?? false,
      sleepHeuristicFallbackEnabled:
          json['sleepHeuristicFallbackEnabled'] as bool? ?? true,
      mobileUsageTelemetryEnabled:
          json['mobileUsageTelemetryEnabled'] as bool? ?? true,
      pcActivityTelemetryEnabled:
          json['pcActivityTelemetryEnabled'] as bool? ?? true,
      pcMinimizeToTrayOnClose: json['pcMinimizeToTrayOnClose'] as bool? ?? true,
      pcLaunchAtStartup: launchConfigured
          ? (json['pcLaunchAtStartup'] as bool? ?? true)
          : true,
      pcLaunchAtStartupConfigured: launchConfigured,
      pcBrowserHistoryBackfillEnabled:
          json['pcBrowserHistoryBackfillEnabled'] as bool? ?? false,
      pcExcludedExecutables:
          (json['pcExcludedExecutables'] as List<Object?>?)
              ?.whereType<String>()
              .toList(growable: false) ??
          const [],
      lastSeenAppVersion: json['lastSeenAppVersion'] as String? ?? '',
    );
  }
}
