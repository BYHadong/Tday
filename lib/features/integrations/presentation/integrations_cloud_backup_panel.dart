import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/cloud_backup/cloud_backup_target.dart';
import '../../../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../core/widgets/tday_snackbar.dart';
import '../../../theme/tday_theme.dart';
import '../../cloud_backup/presentation/cloud_backup_dialogs.dart';

/// Unified Cloud Backup & 2-Step Encrypted Restore panel embedded in
/// `IntegrationAppDetailView` for Google Drive and Microsoft OneDrive.
class IntegrationsCloudBackupPanel extends ConsumerStatefulWidget {
  const IntegrationsCloudBackupPanel({
    super.key,
    required this.target,
    required this.account,
    required this.onConnectTarget,
  });

  final CloudBackupTargetId target;
  final OAuthAccount? account;
  final Future<void> Function() onConnectTarget;

  @override
  ConsumerState<IntegrationsCloudBackupPanel> createState() =>
      _IntegrationsCloudBackupPanelState();
}

class _IntegrationsCloudBackupPanelState
    extends ConsumerState<IntegrationsCloudBackupPanel> {
  List<CloudBackupSnapshot> _snapshots = const [];
  bool _loadingList = false;
  String? _listError;

  @override
  void initState() {
    super.initState();
    Future.microtask(_maybeRefreshSnapshots);
  }

  @override
  void didUpdateWidget(covariant IntegrationsCloudBackupPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account?.email != widget.account?.email ||
        oldWidget.target != widget.target) {
      Future.microtask(_maybeRefreshSnapshots);
    }
  }

  Set<String> get _requiredScopes => switch (widget.target) {
    CloudBackupTargetId.googleDrive => OAuthScopes.googleDrive,
    CloudBackupTargetId.oneDrive => OAuthScopes.oneDrive,
  };

  Future<void> _maybeRefreshSnapshots() async {
    final acc = widget.account;
    if (acc == null ||
        !OAuthScopes.hasAllScopes(acc.grantedScopes, _requiredScopes)) {
      if (mounted) {
        setState(() {
          _snapshots = const [];
          _listError = null;
          _loadingList = false;
        });
      }
      return;
    }
    await _refreshSnapshots();
  }

  Future<void> _refreshSnapshots() async {
    if (!mounted) return;
    setState(() {
      _loadingList = true;
      _listError = null;
    });
    try {
      final list = await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .listSnapshots(widget.target);
      if (!mounted) return;
      setState(() {
        _snapshots = list;
        _loadingList = false;
      });
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _listError = e.message;
        _loadingList = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _listError = '목록을 불러오지 못했습니다: $e';
        _loadingList = false;
      });
    }
  }

  Future<void> _runBackupNow() async {
    try {
      await ref.read(cloudBackupSchedulerProvider.notifier).runNow();
      if (!mounted) return;
      showTdaySnackBar(context, message: '클라우드 백업이 완료되었습니다.');
      unawaited(_maybeRefreshSnapshots());
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      showTdaySnackBar(context, message: e.message);
    }
  }

  Future<void> _showPassphraseDialog() async {
    final saved = await CloudBackupPassphraseDialog.show(
      context,
      onSave: (passphrase) => ref
          .read(cloudBackupSchedulerProvider.notifier)
          .setPassphrase(passphrase),
    );
    if (saved == true && mounted) {
      showTdaySnackBar(context, message: '백업 암호가 저장되었습니다.');
    }
  }

  Future<void> _startThreeStepRestore(CloudBackupSnapshot snapshot) async {
    final preview = await ThreeStepRestoreDialog.show(
      context,
      snapshot: snapshot,
      onDecryptAndPreview: (passphrase) => ref
          .read(cloudBackupSchedulerProvider.notifier)
          .downloadAndPreview(
            targetId: widget.target,
            snapshotId: snapshot.id,
            passphrase: passphrase,
          ),
    );
    if (preview != null) {
      await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .restoreFromPreview(preview);
      if (mounted) {
        showTdaySnackBar(context, message: '백업에서 데이터를 복원했습니다.');
      }
    }
  }

  Future<void> _deleteSnapshot(CloudBackupSnapshot snapshot) async {
    try {
      await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .deleteSnapshot(widget.target, snapshot.id);
      if (!mounted) return;
      unawaited(_refreshSnapshots());
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      showTdaySnackBar(context, message: e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final backupState = ref.watch(cloudBackupSchedulerProvider);
    final liveSync = ref.watch(googleDriveLiveSyncProvider);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isGoogle = widget.target == CloudBackupTargetId.googleDrive;
    final status = backupState.statusOf(widget.target);
    final folderCaption = isGoogle
        ? 'Google Drive 내 "Tday/backups" 폴더의 암호화 스냅샷(.tdayenc)'
        : 'OneDrive 앱 전용 폴더의 암호화 스냅샷(.tdayenc)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isGoogle) ...[
          Card(
            child: ListTile(
              leading: Icon(Icons.sync_rounded, color: cs.primary),
              title: const Text('실시간 기기 간 데이터 동기화'),
              subtitle: Text(
                liveSync.lastError != null
                    ? liveSync.lastError!
                    : (liveSync.lastSyncedAtUtc != null
                          ? '가계부 · 캘린더 · 작성 · 계정연동 자동 동기화 (${liveSync.lastSyncedAtUtc!.toLocal()})'
                          : '가계부 · 캘린더 · 작성 · 계정연동 설정을 다른 기기와 자동 동기화합니다.'),
                style: tt.bodySmall?.copyWith(
                  color: liveSync.lastError != null
                      ? cs.error
                      : cs.onSurfaceVariant,
                ),
              ),
              trailing: FilledButton.tonal(
                onPressed: liveSync.isSyncing
                    ? null
                    : () => ref
                          .read(googleDriveLiveSyncProvider.notifier)
                          .syncNow(),
                child: liveSync.isSyncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('지금 동기화'),
              ),
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
        ],
        Card(
          child: ListTile(
            leading: Icon(
              backupState.hasPassphrase ? Icons.lock : Icons.lock_open,
              color: backupState.hasPassphrase ? cs.primary : cs.error,
            ),
            title: Text(
              backupState.hasPassphrase ? '백업 암호 설정됨' : '백업 암호가 필요합니다',
            ),
            subtitle: const Text('암호를 잃어버리면 백업을 복구할 수 없습니다.'),
            trailing: FilledButton.tonal(
              onPressed: _showPassphraseDialog,
              child: Text(backupState.hasPassphrase ? '변경' : '설정'),
            ),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('자동 백업 설정', style: tt.titleMedium),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: backupState.isBackingUp ? null : _runBackupNow,
                      icon: backupState.isBackingUp
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_upload, size: 18),
                      label: const Text('지금 백업'),
                    ),
                  ],
                ),
                const SizedBox(height: TdaySpace.s8),
                Wrap(
                  spacing: TdaySpace.s8,
                  children: [
                    for (final freq in CloudBackupFrequency.values)
                      ChoiceChip(
                        label: Text(freq.label),
                        selected: backupState.frequency == freq,
                        onSelected: (_) => ref
                            .read(cloudBackupSchedulerProvider.notifier)
                            .setFrequency(freq),
                      ),
                  ],
                ),
                const SizedBox(height: TdaySpace.s8),
                Row(
                  children: [
                    const Text('보관 개수: '),
                    DropdownButton<int>(
                      value:
                          const [
                            0,
                            7,
                            14,
                            30,
                          ].contains(backupState.retentionCount)
                          ? backupState.retentionCount
                          : 0,
                      items: const [0, 7, 14, 30]
                          .map(
                            (n) => DropdownMenuItem<int>(
                              value: n,
                              child: Text(
                                n == 0 ? '무제한' : '$n개',
                                style: tt.bodyMedium?.tabular,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          ref
                              .read(cloudBackupSchedulerProvider.notifier)
                              .setRetentionCount(v);
                        }
                      },
                    ),
                  ],
                ),
                if (status.lastSuccessUtc != null)
                  Padding(
                    padding: const EdgeInsets.only(top: TdaySpace.s4),
                    child: Text(
                      '마지막 성공: ${status.lastSuccessUtc!.toLocal()}',
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (status.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: TdaySpace.s4),
                    child: Text(
                      status.lastError!,
                      style: tt.bodySmall?.copyWith(color: cs.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('저장된 클라우드 백업', style: tt.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            folderCaption,
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '목록 새로고침',
                      onPressed: widget.account == null
                          ? null
                          : _refreshSnapshots,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                const Divider(height: TdaySpace.s16),
                if (widget.account == null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '계정이 연결되지 않았습니다.',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: widget.onConnectTarget,
                        child: const Text('계정 연결'),
                      ),
                    ],
                  )
                else if (_loadingList)
                  const Padding(
                    padding: EdgeInsets.all(TdaySpace.s16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_listError != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _listError!,
                          style: tt.bodySmall?.copyWith(color: cs.error),
                        ),
                      ),
                      if (!OAuthScopes.hasAllScopes(
                        widget.account!.grantedScopes,
                        _requiredScopes,
                      ))
                        TextButton(
                          onPressed: widget.onConnectTarget,
                          child: const Text('권한 허용'),
                        ),
                    ],
                  )
                else if (_snapshots.isEmpty)
                  Text(
                    '저장된 클라우드 백업이 없습니다.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  )
                else
                  for (final snap in _snapshots)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(snap.name),
                      subtitle: Text(
                        '${snap.createdAtUtc.toLocal()} · ${(snap.sizeBytes / 1024).toStringAsFixed(1)} KB',
                        style: tt.bodySmall?.tabular,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => _startThreeStepRestore(snap),
                            child: const Text('복원'),
                          ),
                          IconButton(
                            tooltip: '삭제',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _deleteSnapshot(snap),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
