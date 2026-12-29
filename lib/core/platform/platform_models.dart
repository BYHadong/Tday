/// Typed models and value objects for Tday platform services.
library;

/// Snapshot of Android/platform collector & notification permissions.
class MobilePermissionStatus {
  const MobilePermissionStatus({
    this.notificationListenerEnabled = false,
    this.postNotificationsGranted = false,
    this.foregroundLocationGranted = false,
    this.backgroundLocationGranted = false,
    this.locationTrackingEnabled = true,
    this.batteryOptimizationIgnored = false,
    this.usageAccessGranted = false,
  });

  final bool notificationListenerEnabled;
  final bool postNotificationsGranted;
  final bool foregroundLocationGranted;
  final bool backgroundLocationGranted;
  final bool locationTrackingEnabled;
  final bool batteryOptimizationIgnored;
  final bool usageAccessGranted;

  factory MobilePermissionStatus.fromMap(Map<String, Object?> map) {
    return MobilePermissionStatus(
      notificationListenerEnabled:
          map['notificationListenerEnabled'] as bool? ?? false,
      postNotificationsGranted:
          map['postNotificationsGranted'] as bool? ?? false,
      foregroundLocationGranted:
          map['foregroundLocationGranted'] as bool? ?? false,
      backgroundLocationGranted:
          map['backgroundLocationGranted'] as bool? ?? false,
      locationTrackingEnabled: map['locationTrackingEnabled'] as bool? ?? true,
      batteryOptimizationIgnored:
          map['batteryOptimizationIgnored'] as bool? ?? false,
      usageAccessGranted: map['usageAccessGranted'] as bool? ?? false,
    );
  }
}

/// Per-channel toggles for payment notification collection.
class NotificationCollectionPrefs {
  const NotificationCollectionPrefs({
    this.financeAppsEnabled = true,
    this.smsEnabled = true,
    this.kakaoAlimtalkEnabled = true,
  });

  final bool financeAppsEnabled;
  final bool smsEnabled;
  final bool kakaoAlimtalkEnabled;

  NotificationCollectionPrefs copyWith({
    bool? financeAppsEnabled,
    bool? smsEnabled,
    bool? kakaoAlimtalkEnabled,
  }) {
    return NotificationCollectionPrefs(
      financeAppsEnabled: financeAppsEnabled ?? this.financeAppsEnabled,
      smsEnabled: smsEnabled ?? this.smsEnabled,
      kakaoAlimtalkEnabled: kakaoAlimtalkEnabled ?? this.kakaoAlimtalkEnabled,
    );
  }

  factory NotificationCollectionPrefs.fromMap(Map<String, Object?> map) {
    return NotificationCollectionPrefs(
      financeAppsEnabled: map['financeAppsEnabled'] as bool? ?? true,
      smsEnabled: map['smsEnabled'] as bool? ?? true,
      kakaoAlimtalkEnabled: map['kakaoAlimtalkEnabled'] as bool? ?? true,
    );
  }

  Map<String, Object?> toMap() => {
    'financeAppsEnabled': financeAppsEnabled,
    'smsEnabled': smsEnabled,
    'kakaoAlimtalkEnabled': kakaoAlimtalkEnabled,
  };
}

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
