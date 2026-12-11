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
}

/// Paired desktop or mobile device for local LAN sync.
class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.name,
    required this.platform,
    required this.host,
    required this.port,
    this.lastSyncedAtUtc,
    this.isConnected = false,
  });

  final String id;
  final String name;
  final String platform;
  final String host;
  final int port;
  final DateTime? lastSyncedAtUtc;
  final bool isConnected;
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
  });

  final String provider;
  final String endpointUrl;
  final String modelName;
  final bool isLocalOnly;
  final bool hasApiKey;

  LlmConfig copyWith({
    String? provider,
    String? endpointUrl,
    String? modelName,
    bool? isLocalOnly,
    bool? hasApiKey,
  }) {
    return LlmConfig(
      provider: provider ?? this.provider,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      modelName: modelName ?? this.modelName,
      isLocalOnly: isLocalOnly ?? this.isLocalOnly,
      hasApiKey: hasApiKey ?? this.hasApiKey,
    );
  }
}
