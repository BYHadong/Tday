import 'dart:developer' as developer;

import 'package:flutter/services.dart';

import 'external_activity.dart';
import 'platform_models.dart';

/// Platform bridge for Android native collector (notifications & geofence visits).
abstract interface class CollectorPlatformBridge {
  /// Returns true if NotificationListenerService access is granted.
  Future<bool> isNotificationListenerEnabled();

  /// Opens Android Notification Listener settings.
  Future<bool> openNotificationListenerSettings();

  /// Opens Android App Details settings (for Android 13+ restricted settings).
  Future<bool> openAppDetailsSettings();

  /// Opens Android battery optimization settings (prevents One UI sleep).
  Future<bool> openBatteryOptimizationSettings();

  /// Drains and clears queued notifications from native storage.
  Future<List<CapturedNotification>> drainQueuedNotifications();

  /// Clears queued notifications without returning them.
  Future<void> clearQueuedNotifications();

  /// Drains and clears queued geofence/activity visits.
  Future<List<GeofenceVisit>> drainGeofenceVisits();

  /// Returns current OS permission & collector toggle status.
  Future<MobilePermissionStatus> getPermissionStatus();

  /// Requests Android 13+ POST_NOTIFICATIONS runtime permission.
  Future<bool> requestPostNotificationsPermission();

  /// Requests foreground (and optionally background) location permission.
  Future<bool> requestLocationPermission({bool backgroundOnly = false});

  /// Enables or disables low-power background dwell location tracking.
  Future<bool> setLocationTrackingEnabled(bool enabled);

  /// Loads per-channel payment notification collection preferences.
  Future<NotificationCollectionPrefs> getNotificationFilterPrefs();

  /// Saves per-channel payment notification collection preferences.
  Future<bool> setNotificationFilterPrefs(NotificationCollectionPrefs prefs);

  /// Posts a local reminder notification (requires POST_NOTIFICATIONS).
  Future<bool> postLocalNotification({
    required int id,
    required String title,
    required String body,
  });
}

/// MethodChannel-backed [CollectorPlatformBridge] for Android.
class MethodChannelCollectorBridge implements CollectorPlatformBridge {
  MethodChannelCollectorBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.byhadong.tday/collector';

  final MethodChannel _channel;

  @override
  Future<bool> isNotificationListenerEnabled() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'isNotificationListenerEnabled',
      );
      return result ?? false;
    } on PlatformException catch (e) {
      developer.log('Collector check failed: ${e.code}', name: 'tday.platform');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openNotificationListenerSettings() async {
    externalActivity.expectReturn();
    return _invokeBool('openNotificationListenerSettings');
  }

  @override
  Future<bool> openAppDetailsSettings() async {
    externalActivity.expectReturn();
    return _invokeBool('openAppDetailsSettings');
  }

  @override
  Future<bool> openBatteryOptimizationSettings() async {
    externalActivity.expectReturn();
    return _invokeBool('openBatteryOptimizationSettings');
  }

  @override
  Future<List<CapturedNotification>> drainQueuedNotifications() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'drainQueuedNotifications',
      );
      if (raw == null) return const [];
      final items = raw
          .map((e) => CapturedNotification.fromMap(_stringKeyMap(e)))
          .toList(growable: false);
      developer.log(
        'Drained ${items.length} queued notifications',
        name: 'tday.platform',
      );
      return items;
    } on PlatformException catch (e) {
      throw PlatformBridgeException(
        e.code,
        e.message ?? 'Failed to drain queued notifications',
      );
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<void> clearQueuedNotifications() async {
    await _invokeBool('clearQueuedNotifications');
  }

  @override
  Future<List<GeofenceVisit>> drainGeofenceVisits() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'drainGeofenceVisits',
      );
      if (raw == null) return const [];
      final items = raw
          .map((e) => GeofenceVisit.fromMap(_stringKeyMap(e)))
          .toList(growable: false);
      developer.log(
        'Drained ${items.length} geofence visits',
        name: 'tday.platform',
      );
      return items;
    } on PlatformException catch (e) {
      throw PlatformBridgeException(
        e.code,
        e.message ?? 'Failed to drain geofence visits',
      );
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<MobilePermissionStatus> getPermissionStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getPermissionStatus',
      );
      if (raw == null) return const MobilePermissionStatus();
      return MobilePermissionStatus.fromMap(_stringKeyMap(raw));
    } on PlatformException {
      return const MobilePermissionStatus();
    } on MissingPluginException {
      return const MobilePermissionStatus();
    }
  }

  @override
  Future<bool> requestPostNotificationsPermission() =>
      _invokeBool('requestPostNotificationsPermission');

  @override
  Future<bool> requestLocationPermission({bool backgroundOnly = false}) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'requestLocationPermission',
        {'backgroundOnly': backgroundOnly},
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> setLocationTrackingEnabled(bool enabled) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'setLocationTrackingEnabled',
        {'enabled': enabled},
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<NotificationCollectionPrefs> getNotificationFilterPrefs() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getNotificationFilterPrefs',
      );
      if (raw == null) return const NotificationCollectionPrefs();
      return NotificationCollectionPrefs.fromMap(_stringKeyMap(raw));
    } on PlatformException {
      return const NotificationCollectionPrefs();
    } on MissingPluginException {
      return const NotificationCollectionPrefs();
    }
  }

  @override
  Future<bool> setNotificationFilterPrefs(
    NotificationCollectionPrefs prefs,
  ) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'setNotificationFilterPrefs',
        prefs.toMap(),
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> postLocalNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'postLocalNotification',
        {'id': id, 'title': title, 'body': body},
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> _invokeBool(String method) async {
    try {
      final result = await _channel.invokeMethod<bool>(method);
      return result ?? false;
    } on PlatformException catch (e) {
      developer.log(
        'Collector $method failed: ${e.code}',
        name: 'tday.platform',
      );
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Map<String, Object?> _stringKeyMap(Map<Object?, Object?> raw) {
    return {
      for (final entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
}

/// In-memory simulated [CollectorPlatformBridge] for desktop, web, and tests.
class SimulatedCollectorBridge implements CollectorPlatformBridge {
  SimulatedCollectorBridge({
    bool listenerEnabled = false,
    bool postNotificationsGranted = false,
    bool foregroundLocationGranted = false,
    bool backgroundLocationGranted = false,
    bool locationTrackingEnabled = true,
    bool batteryOptimizationIgnored = false,
    NotificationCollectionPrefs filterPrefs =
        const NotificationCollectionPrefs(),
    List<CapturedNotification>? initialNotifications,
    List<GeofenceVisit>? initialVisits,
  }) // Named parameters cannot be private initializing formals in Dart.
    // ignore: prefer_initializing_formals
    : _listenerEnabled = listenerEnabled,
       // ignore: prefer_initializing_formals
       _postNotificationsGranted = postNotificationsGranted,
       // ignore: prefer_initializing_formals
       _foregroundLocationGranted = foregroundLocationGranted,
       // ignore: prefer_initializing_formals
       _backgroundLocationGranted = backgroundLocationGranted,
       // ignore: prefer_initializing_formals
       _locationTrackingEnabled = locationTrackingEnabled,
       // ignore: prefer_initializing_formals
       _batteryOptimizationIgnored = batteryOptimizationIgnored,
       // ignore: prefer_initializing_formals
       _filterPrefs = filterPrefs,
       _notifications = List.of(initialNotifications ?? const []),
       _visits = List.of(initialVisits ?? const []);

  bool _listenerEnabled;
  bool _postNotificationsGranted;
  bool _foregroundLocationGranted;
  bool _backgroundLocationGranted;
  bool _locationTrackingEnabled;
  final bool _batteryOptimizationIgnored;
  NotificationCollectionPrefs _filterPrefs;
  final List<CapturedNotification> _notifications;
  final List<GeofenceVisit> _visits;

  void setListenerEnabled(bool enabled) => _listenerEnabled = enabled;

  void enqueueNotification(CapturedNotification notification) {
    _notifications.add(notification);
  }

  void enqueueVisit(GeofenceVisit visit) {
    _visits.add(visit);
  }

  @override
  Future<bool> isNotificationListenerEnabled() async => _listenerEnabled;

  @override
  Future<bool> openNotificationListenerSettings() async => true;

  @override
  Future<bool> openAppDetailsSettings() async => true;

  @override
  Future<bool> openBatteryOptimizationSettings() async => true;

  @override
  Future<List<CapturedNotification>> drainQueuedNotifications() async {
    final drained = List<CapturedNotification>.unmodifiable(_notifications);
    _notifications.clear();
    return drained;
  }

  @override
  Future<void> clearQueuedNotifications() async {
    _notifications.clear();
  }

  @override
  Future<List<GeofenceVisit>> drainGeofenceVisits() async {
    final drained = List<GeofenceVisit>.unmodifiable(_visits);
    _visits.clear();
    return drained;
  }

  @override
  Future<MobilePermissionStatus> getPermissionStatus() async {
    return MobilePermissionStatus(
      notificationListenerEnabled: _listenerEnabled,
      postNotificationsGranted: _postNotificationsGranted,
      foregroundLocationGranted: _foregroundLocationGranted,
      backgroundLocationGranted: _backgroundLocationGranted,
      locationTrackingEnabled: _locationTrackingEnabled,
      batteryOptimizationIgnored: _batteryOptimizationIgnored,
    );
  }

  @override
  Future<bool> requestPostNotificationsPermission() async {
    _postNotificationsGranted = true;
    return true;
  }

  @override
  Future<bool> requestLocationPermission({bool backgroundOnly = false}) async {
    _foregroundLocationGranted = true;
    if (backgroundOnly) {
      _backgroundLocationGranted = true;
    }
    return true;
  }

  @override
  Future<bool> setLocationTrackingEnabled(bool enabled) async {
    _locationTrackingEnabled = enabled;
    return true;
  }

  @override
  Future<NotificationCollectionPrefs> getNotificationFilterPrefs() async =>
      _filterPrefs;

  @override
  Future<bool> setNotificationFilterPrefs(
    NotificationCollectionPrefs prefs,
  ) async {
    _filterPrefs = prefs;
    return true;
  }

  @override
  Future<bool> postLocalNotification({
    required int id,
    required String title,
    required String body,
  }) async => _postNotificationsGranted;
}
