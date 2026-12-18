import '../../../core/data/data.dart';
import '../domain/pairing_secrets.dart';

/// Returns this install's stable LAN identity, creating and saving it once.
String ensureLocalDeviceId(TdayStore store, PairingSecrets secrets) {
  final existing = store.appSettings.localDeviceId;
  if (existing.isNotEmpty) return existing;
  final created = secrets.newDeviceId();
  store.updateAppSettings(store.appSettings.copyWith(localDeviceId: created));
  return created;
}
