import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/platform.dart';
import '../../../core/utils/utils.dart';
import '../domain/pairing_secrets.dart';

/// Which side of the LAN link this install plays.
enum LanRole {
  /// PC hub: runs the server, shows the pairing QR, receives phone data.
  hub,

  /// Phone: scans the hub's QR and sends its collected data.
  client,
}

/// LAN transport (HTTP server + client). Tests override it with a fake.
final lanSyncServiceProvider = Provider<LanSyncService>((ref) {
  final service = createLanSyncService();
  ref.onDispose(() => service.stopServer());
  return service;
});

/// Random source for pairing codes and tokens. Tests override it.
final pairingSecretsProvider = Provider<PairingSecrets>(
  (ref) => PairingSecrets(),
);

/// Time source for sync timestamps. Tests override it.
final lanClockProvider = Provider<Clock>((ref) => defaultClock);

/// Native notification/geofence collector: real on Android, empty elsewhere.
final collectorBridgeProvider = Provider<CollectorPlatformBridge>((ref) {
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? MethodChannelCollectorBridge()
      : SimulatedCollectorBridge();
});

/// The role of this install, or `null` when it is decided by screen width.
///
/// Desktop OSes are hubs and phones are clients. The web build is only a
/// design preview (it cannot open sockets), so it shows the hub layout on
/// wide screens and the phone layout on narrow ones.
final lanRoleProvider = Provider<LanRole?>((ref) {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => LanRole.hub,
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => LanRole.client,
  };
});
