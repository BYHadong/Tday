import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/services.dart';

import '../domain/sleep_models.dart';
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

  /// Broadcast stream emitting `chunkId` whenever the phone seals a watch chunk.
  Stream<String> get onWatchVoiceChunkReceived;

  /// Lists encrypted voice chunks stored in Android `PhoneAudioVault`.
  Future<List<Map<String, Object?>>> listVoiceChunks();

  /// Unseals a voice chunk into memory for LAN/Drive upload (never written plaintext to disk).
  Future<Uint8List?> readVoiceChunkBytes(String chunkId);

  /// Marks [chunkId] as transcribed on phone, notifies Watch, and runs Priority 2 cleanup.
  Future<bool> markVoiceChunkTranscribed(
    String chunkId,
    int transcribedAtUtcMs,
  );

  /// Revokes recent voice chunks (`chunkId:epoch` idempotency + Priority 1 guard).
  Future<Map<String, String>> revokeVoiceChunks({
    required int cutoffUtcMs,
    required int epoch,
    required bool forceRevoke,
    List<String> chunkIds = const [],
  });

  /// Returns current Phone low-power 2-stage VAD capture status.
  Future<Map<String, Object?>> getPhoneVoiceCaptureStatus();

  /// Toggles Phone low-power 2-stage VAD capture (offloads watch battery).
  Future<Map<String, Object?>> togglePhoneVoiceCapture();

  /// Returns Health Connect & Activity Recognition permission state for sleep detection.
  Future<SleepPermissionStatus> getSleepPermissionStatus();

  /// Requests Health Connect `READ_SLEEP` and/or `ACTIVITY_RECOGNITION`.
  Future<SleepPermissionStatus> requestSleepPermissions();

  /// Registers Google Play Services Sleep API segment updates.
  Future<bool> registerSleepApiUpdates();

  /// Unregisters Google Play Services Sleep API segment updates.
  Future<bool> unregisterSleepApiUpdates();

  /// Returns normalized sleep candidate maps for `[startUtcMs, endUtcMs)`.
  Future<List<SleepCandidate>> getDetectedSleepCandidates({
    required int startUtcMs,
    required int endUtcMs,
  });

  /// Returns `true` if Android Usage Access (`PACKAGE_USAGE_STATS`) is granted.
  Future<bool> hasUsageAccessPermission();

  /// Opens Android Usage Access settings screen.
  Future<bool> openUsageAccessSettings();

  /// Queries retroactive Android app usage and screen/power sessions.
  Future<List<Map<String, Object?>>> queryUsageSessions({
    required int startUtcMs,
    required int endUtcMs,
  });

  /// Drains queued Android media playback sessions captured via NotificationListener.
  Future<List<Map<String, Object?>>> drainMediaSessions();

  /// Returns installed package version and installer source info (`com.android.vending`).
  Future<Map<String, Object?>> getAppInstallInfo();
}

/// MethodChannel-backed [CollectorPlatformBridge] for Android.
class MethodChannelCollectorBridge implements CollectorPlatformBridge {
  MethodChannelCollectorBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static const String channelName = 'com.byhadong.tday/collector';

  final MethodChannel _channel;
  final StreamController<String> _watchChunkController =
      StreamController<String>.broadcast();

  @override
  Stream<String> get onWatchVoiceChunkReceived => _watchChunkController.stream;

  Future<Object?> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onWatchVoiceChunkReceived') {
      final args = call.arguments;
      final chunkId = args is Map ? (args['chunkId'] as String? ?? '') : '';
      _watchChunkController.add(chunkId);
    }
    return null;
  }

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

  @override
  Future<List<Map<String, Object?>>> listVoiceChunks() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'listVoiceChunks',
      );
      if (raw == null) return const [];
      return raw.map(_stringKeyMap).toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<Uint8List?> readVoiceChunkBytes(String chunkId) async {
    try {
      return await _channel.invokeMethod<Uint8List>('readVoiceChunkBytes', {
        'chunkId': chunkId,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> markVoiceChunkTranscribed(
    String chunkId,
    int transcribedAtUtcMs,
  ) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'markVoiceChunkTranscribed',
        {'chunkId': chunkId, 'transcribedAtUtcMs': transcribedAtUtcMs},
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<Map<String, String>> revokeVoiceChunks({
    required int cutoffUtcMs,
    required int epoch,
    required bool forceRevoke,
    List<String> chunkIds = const [],
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'revokeVoiceChunks',
        {
          'cutoffUtcMs': cutoffUtcMs,
          'epoch': epoch,
          'forceRevoke': forceRevoke,
          'chunkIds': chunkIds,
        },
      );
      if (raw == null) return const {};
      return {
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  @override
  Future<Map<String, Object?>> getPhoneVoiceCaptureStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getPhoneVoiceCaptureStatus',
      );
      return raw == null ? const {} : _stringKeyMap(raw);
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  @override
  Future<Map<String, Object?>> togglePhoneVoiceCapture() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'togglePhoneVoiceCapture',
      );
      return raw == null ? const {} : _stringKeyMap(raw);
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  @override
  Future<SleepPermissionStatus> getSleepPermissionStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getSleepPermissionStatus',
      );
      if (raw == null) return const SleepPermissionStatus();
      return SleepPermissionStatus.fromMap(_stringKeyMap(raw));
    } on PlatformException {
      return const SleepPermissionStatus();
    } on MissingPluginException {
      return const SleepPermissionStatus();
    }
  }

  @override
  Future<SleepPermissionStatus> requestSleepPermissions() async {
    externalActivity.expectReturn();
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'requestSleepPermissions',
      );
      if (raw == null) return const SleepPermissionStatus();
      return SleepPermissionStatus.fromMap(_stringKeyMap(raw));
    } on PlatformException {
      return const SleepPermissionStatus();
    } on MissingPluginException {
      return const SleepPermissionStatus();
    }
  }

  @override
  Future<bool> registerSleepApiUpdates() =>
      _invokeBool('registerSleepApiUpdates');

  @override
  Future<bool> unregisterSleepApiUpdates() =>
      _invokeBool('unregisterSleepApiUpdates');

  @override
  Future<List<SleepCandidate>> getDetectedSleepCandidates({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'getDetectedSleepCandidates',
        {'startUtcMs': startUtcMs, 'endUtcMs': endUtcMs},
      );
      if (raw == null) return const [];
      return raw
          .map((e) => SleepCandidate.fromJson(_stringKeyMap(e)))
          .where((c) => c.id.isNotEmpty && c.endUtc.isAfter(c.startUtc))
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  @override
  Future<bool> hasUsageAccessPermission() =>
      _invokeBool('hasUsageAccessPermission');

  @override
  Future<bool> openUsageAccessSettings() async {
    externalActivity.expectReturn();
    return _invokeBool('openUsageAccessSettings');
  }

  @override
  Future<List<Map<String, Object?>>> queryUsageSessions({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'queryUsageSessions',
        {'startUtcMs': startUtcMs, 'endUtcMs': endUtcMs},
      );
      if (raw == null) return const [];
      return raw.map(_stringKeyMap).toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<List<Map<String, Object?>>> drainMediaSessions() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'drainMediaSessions',
      );
      if (raw == null) return const [];
      return raw.map(_stringKeyMap).toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<Map<String, Object?>> getAppInstallInfo() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getAppInstallInfo',
      );
      return raw == null ? const {} : _stringKeyMap(raw);
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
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
      usageAccessGranted: _usageAccessGranted,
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

  final List<Map<String, Object?>> _voiceChunks = [];
  final Map<String, Uint8List> _voiceChunkBytes = {};
  final Set<String> _processedRevokes = {};
  final StreamController<String> _watchChunkController =
      StreamController<String>.broadcast();

  @override
  Stream<String> get onWatchVoiceChunkReceived => _watchChunkController.stream;

  void seedVoiceChunk(Map<String, Object?> meta, Uint8List audioBytes) {
    final id = (meta['chunkId'] ?? meta['id']) as String? ?? '';
    if (id.isEmpty) return;
    _voiceChunks.removeWhere((c) => (c['chunkId'] ?? c['id']) == id);
    _voiceChunks.add(Map<String, Object?>.from(meta));
    _voiceChunkBytes[id] = Uint8List.fromList(audioBytes);
    _watchChunkController.add(id);
  }

  @override
  Future<List<Map<String, Object?>>> listVoiceChunks() async =>
      List<Map<String, Object?>>.unmodifiable(_voiceChunks);

  @override
  Future<Uint8List?> readVoiceChunkBytes(String chunkId) async =>
      _voiceChunkBytes[chunkId];

  @override
  Future<bool> markVoiceChunkTranscribed(
    String chunkId,
    int transcribedAtUtcMs,
  ) async {
    final idx = _voiceChunks.indexWhere(
      (c) => (c['chunkId'] ?? c['id']) == chunkId,
    );
    if (idx < 0) return false;
    final next = Map<String, Object?>.from(_voiceChunks[idx]);
    next['transcribedAtUtcMs'] ??= transcribedAtUtcMs;
    next['syncState'] = 'transcribed';
    _voiceChunks[idx] = next;
    return true;
  }

  @override
  Future<Map<String, String>> revokeVoiceChunks({
    required int cutoffUtcMs,
    required int epoch,
    required bool forceRevoke,
    List<String> chunkIds = const [],
  }) async {
    final out = <String, String>{};
    final targets = chunkIds.isNotEmpty
        ? chunkIds
        : _voiceChunks
              .where(
                (c) =>
                    ((c['startedAtUtcMs'] as num?)?.toInt() ?? 0) >=
                    cutoffUtcMs,
              )
              .map((c) => (c['chunkId'] ?? c['id']) as String? ?? '')
              .where((id) => id.isNotEmpty)
              .toList();
    for (final id in targets) {
      final key = '$id:$epoch';
      if (_processedRevokes.contains(key)) {
        out[id] = 'ALREADY_PROCESSED';
        continue;
      }
      final idx = _voiceChunks.indexWhere(
        (c) => (c['chunkId'] ?? c['id']) == id,
      );
      if (idx < 0) {
        out[id] = 'NOT_FOUND';
        continue;
      }
      final rec = _voiceChunks[idx];
      if (rec['transcribedAtUtcMs'] == null && !forceRevoke) {
        out[id] = 'GUARD_BLOCKED_UNTRANSCRIBED';
        continue;
      }
      _voiceChunkBytes.remove(id);
      _voiceChunks[idx] = {...rec, 'syncState': 'revoked', 'isRevoked': true};
      _processedRevokes.add(key);
      out[id] = 'FORCE_REVOKED_WIPED';
    }
    return out;
  }

  String _phoneVadState = 'off';
  bool _watchVadActive = false;
  int? _watchBatteryPct;

  /// Updates simulated Watch VAD state and runs baton-pass transitions.
  void setWatchVadState({required bool active, int? batteryPct}) {
    _watchVadActive = active;
    if (batteryPct != null && batteryPct >= 0 && batteryPct <= 100) {
      _watchBatteryPct = batteryPct;
    }
    if (_phoneVadState == 'armed_standby' && !active) {
      _phoneVadState = 'recording';
    } else if (_phoneVadState == 'recording' && active) {
      _phoneVadState = 'armed_standby';
    }
  }

  @override
  Future<Map<String, Object?>> getPhoneVoiceCaptureStatus() async => {
    'isRecording': _phoneVadState == 'recording',
    'isSpeechActive': false,
    'savedChunkCount': _voiceChunks.length,
    'vadState': _phoneVadState,
    'watchVadActive': _watchVadActive,
    'watchBatteryPct': _watchBatteryPct,
  };

  @override
  Future<Map<String, Object?>> togglePhoneVoiceCapture() async {
    if (_phoneVadState == 'off') {
      _phoneVadState = _watchVadActive ? 'armed_standby' : 'recording';
    } else {
      _phoneVadState = 'off';
    }
    return getPhoneVoiceCaptureStatus();
  }

  SleepPermissionStatus _sleepPermissions = const SleepPermissionStatus();
  final List<SleepCandidate> _sleepCandidates = [];

  void setSleepPermissions(SleepPermissionStatus status) {
    _sleepPermissions = status;
  }

  void seedSleepCandidate(SleepCandidate candidate) {
    _sleepCandidates.removeWhere((c) => c.id == candidate.id);
    _sleepCandidates.add(candidate);
  }

  @override
  Future<SleepPermissionStatus> getSleepPermissionStatus() async =>
      _sleepPermissions;

  @override
  Future<SleepPermissionStatus> requestSleepPermissions() async {
    _sleepPermissions = const SleepPermissionStatus(
      healthConnectAvailable: true,
      healthConnectReadSleepGranted: true,
      activityRecognitionGranted: true,
      sleepApiRegistered: true,
    );
    return _sleepPermissions;
  }

  @override
  Future<bool> registerSleepApiUpdates() async {
    if (!_sleepPermissions.activityRecognitionGranted) return false;
    _sleepPermissions = SleepPermissionStatus(
      healthConnectAvailable: _sleepPermissions.healthConnectAvailable,
      healthConnectReadSleepGranted:
          _sleepPermissions.healthConnectReadSleepGranted,
      activityRecognitionGranted: _sleepPermissions.activityRecognitionGranted,
      sleepApiRegistered: true,
    );
    return true;
  }

  @override
  Future<bool> unregisterSleepApiUpdates() async {
    _sleepPermissions = SleepPermissionStatus(
      healthConnectAvailable: _sleepPermissions.healthConnectAvailable,
      healthConnectReadSleepGranted:
          _sleepPermissions.healthConnectReadSleepGranted,
      activityRecognitionGranted: _sleepPermissions.activityRecognitionGranted,
      sleepApiRegistered: false,
    );
    return true;
  }

  @override
  Future<List<SleepCandidate>> getDetectedSleepCandidates({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    final s = DateTime.fromMillisecondsSinceEpoch(startUtcMs, isUtc: true);
    final e = DateTime.fromMillisecondsSinceEpoch(endUtcMs, isUtc: true);
    return _sleepCandidates
        .where((c) => c.overlaps(s, e))
        .toList(growable: false);
  }

  bool _usageAccessGranted = false;
  final List<Map<String, Object?>> _usageSessions = [];
  final List<Map<String, Object?>> _mediaSessions = [];

  void setUsageAccessGranted(bool granted) => _usageAccessGranted = granted;

  void seedUsageSessions(Iterable<Map<String, Object?>> sessions) {
    _usageSessions.addAll(sessions.map(Map<String, Object?>.from));
  }

  void seedMediaSessions(Iterable<Map<String, Object?>> sessions) {
    _mediaSessions.addAll(sessions.map(Map<String, Object?>.from));
  }

  @override
  Future<bool> hasUsageAccessPermission() async => _usageAccessGranted;

  @override
  Future<bool> openUsageAccessSettings() async => true;

  @override
  Future<List<Map<String, Object?>>> queryUsageSessions({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    if (!_usageAccessGranted) return const [];
    return _usageSessions
        .where((s) {
          final start = (s['startedAtUtcMs'] as num?)?.toInt() ?? 0;
          final end = (s['endedAtUtcMs'] as num?)?.toInt() ?? start;
          return end >= startUtcMs && start <= endUtcMs;
        })
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, Object?>>> drainMediaSessions() async {
    final out = List<Map<String, Object?>>.unmodifiable(_mediaSessions);
    _mediaSessions.clear();
    return out;
  }

  @override
  Future<Map<String, Object?>> getAppInstallInfo() async => const {
    'versionName': '0.2.7',
    'versionCode': 10073,
    'installerPackage': null,
    'isPlayStoreInstall': false,
  };
}
