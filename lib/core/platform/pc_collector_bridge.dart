import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/telemetry_models.dart';
import '../logging/structured_file_logger.dart';

/// Platform bridge for Windows PC hybrid activity, power event log, tray,
/// startup registry, and read-only temp Chromium SQLite queries.
abstract interface class PcCollectorBridge {
  /// Updates live tracker settings on the native Win32 runner.
  Future<bool> configure({
    required bool trackingEnabled,
    required bool minimizeToTrayOnClose,
    required List<String> excludedExecutables,
  });

  /// Enables/disables launch-at-startup (`--minimized`) under `HKCU\...\Run`.
  Future<bool> setLaunchAtStartup(bool enabled);

  /// Returns whether launch-at-startup is currently registered for this user.
  Future<bool> isLaunchAtStartupEnabled();

  /// Queries retroactive Windows `System` Event Log power/boot/sleep events.
  Future<List<DeviceActivitySession>> queryPowerEvents({
    required int startUtcMs,
    required int endUtcMs,
  });

  /// Drains queued foreground window, lock, and AFK idle sessions from disk.
  Future<List<DeviceActivitySession>> drainPcActivitySessions();

  /// Reads ONLY `(visitTimeUtcMs, title)` from a temporary copy of a Chromium
  /// `History` database via Windows' built-in `winsqlite3.dll`.
  Future<List<({int visitTimeUtcMs, String title})>> queryTempChromiumHistory({
    required String tempDbPath,
    required int startUtcMs,
    required int endUtcMs,
  });

  /// Emits when the user toggles pause/resume from the Windows system tray menu.
  Stream<bool> get onTrackingToggledFromTray;
}

/// MethodChannel-backed [PcCollectorBridge] for Windows desktop.
class MethodChannelPcCollectorBridge implements PcCollectorBridge {
  MethodChannelPcCollectorBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static const String channelName = 'com.byhadong.tday/pc_collector';

  final MethodChannel _channel;
  final StreamController<bool> _trackingToggledController =
      StreamController<bool>.broadcast();

  @override
  Stream<bool> get onTrackingToggledFromTray =>
      _trackingToggledController.stream;

  Future<Object?> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onTrackingToggledFromTray') {
      final enabled = call.arguments is bool ? call.arguments as bool : true;
      _trackingToggledController.add(enabled);
    }
    return null;
  }

  @override
  Future<bool> configure({
    required bool trackingEnabled,
    required bool minimizeToTrayOnClose,
    required List<String> excludedExecutables,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('configure', {
        'trackingEnabled': trackingEnabled,
        'minimizeToTrayOnClose': minimizeToTrayOnClose,
        'excludedExecutables': excludedExecutables,
      });
      return ok ?? false;
    } on PlatformException catch (e) {
      TdayLog.warning('PcCollectorBridge.configure', e.message ?? e.code);
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async {
    try {
      final ok = await _channel.invokeMethod<bool>('setLaunchAtStartup', {
        'enabled': enabled,
      });
      return ok ?? false;
    } on PlatformException catch (e) {
      TdayLog.warning(
        'PcCollectorBridge.setLaunchAtStartup',
        e.message ?? e.code,
      );
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> isLaunchAtStartupEnabled() async {
    try {
      final ok = await _channel.invokeMethod<bool>('isLaunchAtStartupEnabled');
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<List<DeviceActivitySession>> queryPowerEvents({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'queryPowerEvents',
        {'startUtcMs': startUtcMs, 'endUtcMs': endUtcMs},
      );
      if (raw == null) return const [];
      return _decodeSessions(raw);
    } on PlatformException catch (e) {
      TdayLog.warning(
        'PcCollectorBridge.queryPowerEvents',
        e.message ?? e.code,
      );
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<List<DeviceActivitySession>> drainPcActivitySessions() async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'drainPcActivitySessions',
      );
      if (raw == null) return const [];
      return _decodeSessions(raw);
    } on PlatformException catch (e) {
      TdayLog.warning(
        'PcCollectorBridge.drainPcActivitySessions',
        e.message ?? e.code,
      );
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<List<({int visitTimeUtcMs, String title})>> queryTempChromiumHistory({
    required String tempDbPath,
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'queryTempChromiumHistory',
        {
          'tempDbPath': tempDbPath,
          'startUtcMs': startUtcMs,
          'endUtcMs': endUtcMs,
        },
      );
      if (raw == null) return const [];
      final out = <({int visitTimeUtcMs, String title})>[];
      for (final row in raw) {
        final ts = (row['visitTimeUtcMs'] as num?)?.toInt();
        final title = (row['title'] as String? ?? '').trim();
        if (ts == null || title.isEmpty) continue;
        out.add((visitTimeUtcMs: ts, title: title));
      }
      return out;
    } on PlatformException catch (e) {
      TdayLog.warning(
        'PcCollectorBridge.queryTempChromiumHistory',
        e.message ?? e.code,
      );
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  List<DeviceActivitySession> _decodeSessions(List<Map<Object?, Object?>> raw) {
    final now = DateTime.now().toUtc();
    final out = <DeviceActivitySession>[];
    for (final item in raw) {
      final appId = (item['appId'] as String? ?? '').trim();
      final sMs = (item['startedAtUtcMs'] as num?)?.toInt();
      if (appId.isEmpty || sMs == null) continue;
      final eMs = (item['endedAtUtcMs'] as num?)?.toInt() ?? sMs;
      final startUtc = DateTime.fromMillisecondsSinceEpoch(sMs, isUtc: true);
      final rawEnd = DateTime.fromMillisecondsSinceEpoch(eMs, isUtc: true);
      final endUtc = rawEnd.isBefore(startUtc) ? startUtc : rawEnd;
      final kind = ActivitySessionKind.fromName(item['kind'] as String?);
      final appLabel = (item['appLabel'] as String? ?? appId).trim();
      final detail = (item['detailTitle'] as String?)?.trim();
      out.add(
        DeviceActivitySession(
          id: DeviceActivitySession.buildDeterministicId(
            devicePlatform: DevicePlatform.windows,
            kind: kind,
            appId: appId,
            startedAtUtc: startUtc,
          ),
          devicePlatform: DevicePlatform.windows,
          kind: kind,
          appId: appId,
          appLabel: appLabel.isEmpty ? appId : appLabel,
          detailTitle: (detail == null || detail.isEmpty) ? null : detail,
          startedAtUtc: startUtc,
          endedAtUtc: endUtc,
          updatedAtUtc: now,
        ),
      );
    }
    return out;
  }
}

/// No-op / test-controllable [PcCollectorBridge] for non-Windows hosts & tests.
class SimulatedPcCollectorBridge implements PcCollectorBridge {
  bool trackingEnabled = true;
  bool minimizeToTrayOnClose = true;
  bool launchAtStartup = false;
  List<String> excludedExecutables = const [];

  final List<DeviceActivitySession> _powerEvents = [];
  final List<DeviceActivitySession> _queuedSessions = [];
  final StreamController<bool> _trackingToggledController =
      StreamController<bool>.broadcast();

  void seedPowerEvents(Iterable<DeviceActivitySession> events) {
    _powerEvents.addAll(events);
  }

  void seedActivitySessions(Iterable<DeviceActivitySession> sessions) {
    _queuedSessions.addAll(sessions);
  }

  void emitTrayTrackingToggle(bool enabled) {
    trackingEnabled = enabled;
    _trackingToggledController.add(enabled);
  }

  @override
  Stream<bool> get onTrackingToggledFromTray =>
      _trackingToggledController.stream;

  @override
  Future<bool> configure({
    required bool trackingEnabled,
    required bool minimizeToTrayOnClose,
    required List<String> excludedExecutables,
  }) async {
    this.trackingEnabled = trackingEnabled;
    this.minimizeToTrayOnClose = minimizeToTrayOnClose;
    this.excludedExecutables = List.unmodifiable(excludedExecutables);
    return true;
  }

  @override
  Future<bool> setLaunchAtStartup(bool enabled) async {
    launchAtStartup = enabled;
    return true;
  }

  @override
  Future<bool> isLaunchAtStartupEnabled() async => launchAtStartup;

  @override
  Future<List<DeviceActivitySession>> queryPowerEvents({
    required int startUtcMs,
    required int endUtcMs,
  }) async {
    final s = DateTime.fromMillisecondsSinceEpoch(startUtcMs, isUtc: true);
    final e = DateTime.fromMillisecondsSinceEpoch(endUtcMs, isUtc: true);
    return _powerEvents
        .where(
          (ev) => !ev.startedAtUtc.isBefore(s) && ev.startedAtUtc.isBefore(e),
        )
        .toList(growable: false);
  }

  @override
  Future<List<DeviceActivitySession>> drainPcActivitySessions() async {
    final out = List<DeviceActivitySession>.unmodifiable(_queuedSessions);
    _queuedSessions.clear();
    return out;
  }

  @override
  Future<List<({int visitTimeUtcMs, String title})>> queryTempChromiumHistory({
    required String tempDbPath,
    required int startUtcMs,
    required int endUtcMs,
  }) async => const [];
}

/// Real Win32 collector bridge on Windows desktop; simulated no-op elsewhere.
final pcCollectorBridgeProvider = Provider<PcCollectorBridge>((ref) {
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.windows
      ? MethodChannelPcCollectorBridge()
      : SimulatedPcCollectorBridge();
});
