import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../cloud_endpoints.dart';
import '../oauth/authorized_client.dart';
import '../oauth/oauth_session.dart';
import 'cloud_backup_scheduler.dart';
import 'cloud_backup_target.dart';
import 'google_drive_backup_target.dart';
import 'onedrive_backup_target.dart';

const Set<String> _driveScopes = {'https://www.googleapis.com/auth/drive.file'};
const Set<String> _oneDriveScopes = {
  'Files.ReadWrite.AppFolder',
  'offline_access',
  'User.Read',
};

final cloudBackupClockProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);

final googleDriveBackupTargetProvider = Provider<CloudBackupTarget>((ref) {
  final session = ref.watch(googleOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) =>
        session.accessToken(scopes: _driveScopes),
  );
  ref.onDispose(client.close);
  return GoogleDriveBackupTarget(client: client, endpoints: endpoints);
});

final oneDriveBackupTargetProvider = Provider<CloudBackupTarget>((ref) {
  final session = ref.watch(microsoftOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) =>
        session.accessToken(scopes: _oneDriveScopes),
  );
  ref.onDispose(client.close);
  return OneDriveBackupTarget(client: client, endpoints: endpoints);
});

final cloudBackupSchedulerProvider =
    NotifierProvider<CloudBackupScheduler, CloudBackupState>(
      CloudBackupScheduler.new,
    );
