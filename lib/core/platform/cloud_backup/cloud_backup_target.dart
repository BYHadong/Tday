import 'dart:typed_data';

/// Metadata for a single encrypted backup snapshot stored in the cloud.
class CloudBackupSnapshot {
  const CloudBackupSnapshot({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.createdAtUtc,
    required this.targetId,
  });

  final String id;
  final String name;
  final int sizeBytes;
  final DateTime createdAtUtc;
  final String targetId;
}

/// Error thrown by [CloudBackupTarget] operations.
class CloudBackupException implements Exception {
  const CloudBackupException(
    this.message, {
    this.statusCode,
    this.needsReauth = false,
    this.isOffline = false,
  });

  final String message;
  final int? statusCode;
  final bool needsReauth;
  final bool isOffline;

  @override
  String toString() => 'CloudBackupException($message)';
}

/// Abstraction over a remote cloud storage target for `.tdayenc` backups.
abstract interface class CloudBackupTarget {
  String get targetId;
  String get displayName;

  Future<CloudBackupSnapshot> upload(String name, Uint8List bytes);

  /// Returns snapshots ordered newest-first.
  Future<List<CloudBackupSnapshot>> list();

  Future<Uint8List> download(String id);

  Future<void> delete(String id);
}
