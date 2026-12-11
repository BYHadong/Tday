/// Typed models and value objects for Tday platform services.
library;

/// A raw notification captured by the Android NotificationListenerService.
class CapturedNotification {
  const CapturedNotification({
    required this.id,
    required this.packageName,
    required this.title,
    required this.text,
    required this.postedAtUtc,
  });

  final String id;
  final String packageName;
  final String title;
  final String text;
  final DateTime postedAtUtc;

  factory CapturedNotification.fromMap(Map<String, Object?> map) {
    final postedAtMs = map['postedAtMs'];
    final ms = postedAtMs is int ? postedAtMs : 0;
    return CapturedNotification(
      id: (map['id'] as String?) ?? '',
      packageName: (map['packageName'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      text: (map['text'] as String?) ?? '',
      postedAtUtc: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'packageName': packageName,
    'title': title,
    'text': text,
    'postedAtMs': postedAtUtc.millisecondsSinceEpoch,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CapturedNotification &&
          id == other.id &&
          packageName == other.packageName &&
          title == other.title &&
          text == other.text &&
          postedAtUtc == other.postedAtUtc;

  @override
  int get hashCode => Object.hash(id, packageName, title, text, postedAtUtc);
}

/// A clustered location visit recorded by the mobile activity/geofence bridge.
class GeofenceVisit {
  const GeofenceVisit({
    required this.id,
    required this.label,
    required this.latitude,
    required this.longitude,
    required this.activityType,
    required this.arrivedAtUtc,
    this.departedAtUtc,
  });

  final String id;
  final String label;
  final double latitude;
  final double longitude;
  final String activityType;
  final DateTime arrivedAtUtc;
  final DateTime? departedAtUtc;

  factory GeofenceVisit.fromMap(Map<String, Object?> map) {
    final arrivedMs = map['arrivedAtMs'];
    final departedMs = map['departedAtMs'];
    final lat = map['latitude'];
    final lon = map['longitude'];
    return GeofenceVisit(
      id: (map['id'] as String?) ?? '',
      label: (map['label'] as String?) ?? '',
      latitude: lat is num ? lat.toDouble() : 0.0,
      longitude: lon is num ? lon.toDouble() : 0.0,
      activityType: (map['activityType'] as String?) ?? 'STILL',
      arrivedAtUtc: DateTime.fromMillisecondsSinceEpoch(
        arrivedMs is int ? arrivedMs : 0,
        isUtc: true,
      ),
      departedAtUtc: departedMs is int
          ? DateTime.fromMillisecondsSinceEpoch(departedMs, isUtc: true)
          : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeofenceVisit &&
          id == other.id &&
          label == other.label &&
          latitude == other.latitude &&
          longitude == other.longitude &&
          activityType == other.activityType &&
          arrivedAtUtc == other.arrivedAtUtc &&
          departedAtUtc == other.departedAtUtc;

  @override
  int get hashCode => Object.hash(
    id,
    label,
    latitude,
    longitude,
    activityType,
    arrivedAtUtc,
    departedAtUtc,
  );
}

/// Exception thrown when a platform boundary rejects an operation.
class PlatformBridgeException implements Exception {
  const PlatformBridgeException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'PlatformBridgeException($code): $message';
}
