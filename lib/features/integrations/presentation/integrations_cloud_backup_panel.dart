import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/cloud_backup/cloud_backup_target.dart';
import '../../../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../../../core/platform/local_backup_service.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../theme/tday_theme.dart';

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
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('클라우드 백업이 완료되었습니다.')));
      unawaited(_maybeRefreshSnapshots());
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _showPassphraseDialog() async {
    final passController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorText;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('백업 암호 설정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('백업 파일은 이 암호로 암호화됩니다. 암호를 잃어버리면 백업을 복구할 수 없습니다.'),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: passController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '백업 암호 (8자 이상)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: confirmController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '백업 암호 확인',
                  border: OutlineInputBorder(),
                ),
              ),
              if (errorText != null) ...[
                const SizedBox(height: TdaySpace.s4),
                Text(
                  errorText!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () async {
                final p1 = passController.text;
                final p2 = confirmController.text;
                if (p1.length < 8) {
                  setDialogState(() => errorText = '암호는 8자 이상이어야 합니다.');
                  return;
                }
                if (p1 != p2) {
                  setDialogState(() => errorText = '암호가 일치하지 않습니다.');
                  return;
                }
                await ref
                    .read(cloudBackupSchedulerProvider.notifier)
                    .setPassphrase(p1);
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
    passController.dispose();
    confirmController.dispose();

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('백업 암호가 저장되었습니다.')));
    }
  }

  Future<void> _startThreeStepRestore(CloudBackupSnapshot snapshot) async {
    final passController = TextEditingController();
    String? step2Error;
    BackupRestorePreview? preview;
    var isDecrypting = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (preview == null) {
            return AlertDialog(
              title: const Text('백업 복원 (1/2단계)'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('스냅샷: ${snapshot.name}'),
                  const SizedBox(height: TdaySpace.s8),
                  TextField(
                    controller: passController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '백업 암호 입력',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (step2Error != null) ...[
                    const SizedBox(height: TdaySpace.s4),
                    Text(
                      step2Error!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isDecrypting
                      ? null
                      : () => Navigator.of(ctx).pop(false),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: isDecrypting
                      ? null
                      : () async {
                          setDialogState(() {
                            isDecrypting = true;
                            step2Error = null;
                          });
                          try {
                            final result = await ref
                                .read(cloudBackupSchedulerProvider.notifier)
                                .downloadAndPreview(
                                  targetId: widget.target,
                                  snapshotId: snapshot.id,
                                  passphrase: passController.text,
                                );
                            setDialogState(() {
                              preview = result;
                              isDecrypting = false;
                            });
                          } on LocalBackupException {
                            setDialogState(() {
                              step2Error = '암호가 올바르지 않거나 파일이 손상되었습니다.';
                              isDecrypting = false;
                            });
                          } on CloudBackupException catch (e) {
                            setDialogState(() {
                              step2Error = e.message;
                              isDecrypting = false;
                            });
                          } catch (e) {
                            setDialogState(() {
                              step2Error = '복원 준비 실패: $e';
                              isDecrypting = false;
                            });
                          }
                        },
                  child: isDecrypting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('복호화 및 미리보기'),
                ),
              ],
            );
          }

          final p = preview!;
          return AlertDialog(
            title: const Text('백업 복원 확인 (2/2단계)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('생성 시각: ${p.createdAtUtc.toLocal()}'),
                Text('포함된 레코드: ${p.recordCount}개'),
                const SizedBox(height: TdaySpace.s8),
                const Text('복원을 진행하면 현재 로컬 데이터가 이 백업으로 대체됩니다.'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('복원 실행'),
              ),
            ],
          );
        },
      ),
    );
    passController.dispose();

    if (confirmed == true && preview != null) {
      await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .restoreFromPreview(preview!);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('백업에서 데이터를 복원했습니다.')));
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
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
                      value: backupState.retentionCount,
                      items: const [3, 5, 7, 14, 30]
                          .map(
                            (n) => DropdownMenuItem<int>(
                              value: n,
                              child: Text('$n개', style: tt.bodyMedium?.tabular),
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
