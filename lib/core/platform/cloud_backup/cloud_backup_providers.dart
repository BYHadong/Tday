import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../cloud_endpoints.dart';
import '../oauth/authorized_client.dart';
import '../oauth/oauth_session.dart';
import 'cloud_backup_scheduler.dart';
import 'cloud_backup_target.dart';
import 'google_drive_backup_target.dart';
import 'onedrive_backup_target.dart';

final cloudBackupClockProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);

final googleDriveBackupTargetProvider = Provider<CloudBackupTarget>((ref) {
  final session = ref.watch(googleOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.googleDrive,
      forceRefresh: forceRefresh,
      interactive: false,
    ),
  );
  ref.onDispose(client.close);
  return GoogleDriveBackupTarget(client: client, endpoints: endpoints);
});

final oneDriveBackupTargetProvider = Provider<CloudBackupTarget>((ref) {
  final session = ref.watch(microsoftOAuthSessionProvider);
  final endpoints = ref.watch(cloudEndpointsProvider);
  final client = AuthorizedClient(
    getToken: ({bool forceRefresh = false}) => session.accessToken(
      scopes: OAuthScopes.oneDrive,
      forceRefresh: forceRefresh,
      interactive: false,
    ),
  );
  ref.onDispose(client.close);
  return OneDriveBackupTarget(client: client, endpoints: endpoints);
});

final cloudBackupSchedulerProvider =
    NotifierProvider<CloudBackupScheduler, CloudBackupState>(
      CloudBackupScheduler.new,
    );
