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

  /// Drains and clears queued notifications from native storage.
  Future<List<CapturedNotification>> drainQueuedNotifications();

  /// Clears queued notifications without returning them.
  Future<void> clearQueuedNotifications();

  /// Drains and clears queued geofence/activity visits.
  Future<List<GeofenceVisit>> drainGeofenceVisits();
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
    List<CapturedNotification>? initialNotifications,
    List<GeofenceVisit>? initialVisits,
  })  // Named parameters cannot be private initializing formals in Dart.
      // ignore: prefer_initializing_formals
      : _listenerEnabled = listenerEnabled,
       _notifications = List.of(initialNotifications ?? const []),
       _visits = List.of(initialVisits ?? const []);

  bool _listenerEnabled;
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
}
