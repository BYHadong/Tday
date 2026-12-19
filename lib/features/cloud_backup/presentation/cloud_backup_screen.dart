import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/cloud_backup/cloud_backup_target.dart';
import '../../../core/platform/local_backup_service.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../theme/tday_theme.dart';
import '../../../core/widgets/tday_state_view.dart';

/// SCR-014: 클라우드 백업 (Google Drive + OneDrive 자동 암호화 백업 및 3단계 복원).
class CloudBackupScreen extends ConsumerStatefulWidget {
  const CloudBackupScreen({super.key});

  @override
  ConsumerState<CloudBackupScreen> createState() => _CloudBackupScreenState();
}

class _CloudBackupScreenState extends ConsumerState<CloudBackupScreen> {
  OAuthAccount? _googleAccount;
  OAuthAccount? _msAccount;
  bool _accountsLoaded = false;

  final Map<CloudBackupTargetId, List<CloudBackupSnapshot>> _snapshots = {};
  final Map<CloudBackupTargetId, bool> _loadingLists = {};
  final Map<CloudBackupTargetId, String?> _listErrors = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadAccountsAndLists);
  }

  Future<void> _loadAccountsAndLists() async {
    final google = await _safeCurrentAccount(
      ref.read(googleOAuthSessionProvider),
    );
    final ms = await _safeCurrentAccount(
      ref.read(microsoftOAuthSessionProvider),
    );
    if (!mounted) return;
    setState(() {
      _googleAccount = google;
      _msAccount = ms;
      _accountsLoaded = true;
    });
    if (google != null) {
      unawaited(_refreshSnapshots(CloudBackupTargetId.googleDrive));
    }
    if (ms != null) {
      unawaited(_refreshSnapshots(CloudBackupTargetId.oneDrive));
    }
  }

  Future<OAuthAccount?> _safeCurrentAccount(OAuthSession session) async {
    try {
      return await session.currentAccount();
    } catch (_) {
      return null;
    }
  }

  Future<void> _refreshSnapshots(CloudBackupTargetId target) async {
    setState(() {
      _loadingLists[target] = true;
      _listErrors[target] = null;
    });
    try {
      final list = await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .listSnapshots(target);
      if (!mounted) return;
      setState(() {
        _snapshots[target] = list;
        _loadingLists[target] = false;
      });
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _listErrors[target] = e.message;
        _loadingLists[target] = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _listErrors[target] = '목록을 불러오지 못했습니다: $e';
        _loadingLists[target] = false;
      });
    }
  }

  Future<void> _runBackupNow() async {
    try {
      await ref.read(cloudBackupSchedulerProvider.notifier).runNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('클라우드 백업이 완료되었습니다.')));
      if (_googleAccount != null) {
        unawaited(_refreshSnapshots(CloudBackupTargetId.googleDrive));
      }
      if (_msAccount != null) {
        unawaited(_refreshSnapshots(CloudBackupTargetId.oneDrive));
      }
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

  Future<void> _startThreeStepRestore(
    CloudBackupTargetId target,
    CloudBackupSnapshot snapshot,
  ) async {
    final passController = TextEditingController();
    String? step2Error;
    BackupRestorePreview? preview;
    var isDecrypting = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          if (preview == null) {
            // Step 1 & 2: Download + enter passphrase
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
                                  targetId: target,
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

          // Step 3: Preview & confirm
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

  Future<void> _deleteSnapshot(
    CloudBackupTargetId target,
    CloudBackupSnapshot snapshot,
  ) async {
    try {
      await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .deleteSnapshot(target, snapshot.id);
      if (!mounted) return;
      unawaited(_refreshSnapshots(target));
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(uiStateModeProvider);
    final backupState = ref.watch(cloudBackupSchedulerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('클라우드 백업'),
        actions: [
          IconButton(
            tooltip: '새로고침',
            onPressed: _loadAccountsAndLists,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: TdayStateView(
        mode: mode,
        emptyTitle: '연결된 클라우드 백업 대상이 없습니다.',
        onRetry: () =>
            ref.read(uiStateModeProvider.notifier).set(UiStateMode.content),
        child: ListView(
          padding: const EdgeInsets.all(TdaySpace.s16),
          children: [
            _buildPassphraseCard(backupState),
            const SizedBox(height: TdaySpace.s16),
            _buildScheduleCard(backupState),
            const SizedBox(height: TdaySpace.s16),
            _buildTargetCard(
              target: CloudBackupTargetId.googleDrive,
              account: _googleAccount,
              state: backupState,
            ),
            const SizedBox(height: TdaySpace.s16),
            _buildTargetCard(
              target: CloudBackupTargetId.oneDrive,
              account: _msAccount,
              state: backupState,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPassphraseCard(CloudBackupState state) {
    return Card(
      child: ListTile(
        leading: Icon(
          state.hasPassphrase ? Icons.lock : Icons.lock_open,
          color: state.hasPassphrase
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.error,
        ),
        title: Text(state.hasPassphrase ? '백업 암호 설정됨' : '백업 암호가 필요합니다'),
        subtitle: const Text('암호를 잃어버리면 백업을 복구할 수 없습니다.'),
        trailing: FilledButton.tonal(
          onPressed: _showPassphraseDialog,
          child: Text(state.hasPassphrase ? '변경' : '설정'),
        ),
      ),
    );
  }

  Widget _buildScheduleCard(CloudBackupState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '자동 백업 설정',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: state.isBackingUp ? null : _runBackupNow,
                  icon: state.isBackingUp
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_upload),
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
                    selected: state.frequency == freq,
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
                  value: state.retentionCount,
                  items: const [3, 5, 7, 14, 30]
                      .map(
                        (n) =>
                            DropdownMenuItem<int>(value: n, child: Text('$n개')),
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
          ],
        ),
      ),
    );
  }

  Widget _buildTargetCard({
    required CloudBackupTargetId target,
    required OAuthAccount? account,
    required CloudBackupState state,
  }) {
    final enabled = state.isTargetEnabled(target);
    final status = state.statusOf(target);
    final snapshots = _snapshots[target] ?? const [];
    final isLoading = _loadingLists[target] ?? false;
    final listError = _listErrors[target];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        target.displayName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        !_accountsLoaded
                            ? '계정 확인 중...'
                            : (account != null
                                  ? '연결됨: ${account.email}'
                                  : '계정이 연결되지 않았습니다.'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (account == null)
                  OutlinedButton(
                    onPressed: () => context.push(TdayRoute.integrations),
                    child: const Text('계정 연결'),
                  )
                else
                  Switch(
                    value: enabled,
                    onChanged: (v) => ref
                        .read(cloudBackupSchedulerProvider.notifier)
                        .setTargetEnabled(target, v),
                  ),
              ],
            ),
            if (status.lastSuccessUtc != null)
              Padding(
                padding: const EdgeInsets.only(top: TdaySpace.s4),
                child: Text(
                  '마지막 성공: ${status.lastSuccessUtc!.toLocal()}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (status.lastError != null)
              Padding(
                padding: const EdgeInsets.only(top: TdaySpace.s4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        status.lastError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                    if (status.needsReauth)
                      TextButton(
                        onPressed: () => context.push(TdayRoute.integrations),
                        child: const Text('다시 연결'),
                      ),
                  ],
                ),
              ),
            if (account != null) ...[
              const Divider(),
              if (isLoading)
                const Center(child: CircularProgressIndicator())
              else if (listError != null)
                Text(
                  listError,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                )
              else if (snapshots.isEmpty)
                const Text('저장된 클라우드 백업이 없습니다.')
              else
                for (final snap in snapshots)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(snap.name),
                    subtitle: Text(
                      '${snap.createdAtUtc.toLocal()} · ${(snap.sizeBytes / 1024).toStringAsFixed(1)} KB',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => _startThreeStepRestore(target, snap),
                          child: const Text('복원'),
                        ),
                        IconButton(
                          tooltip: '삭제',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteSnapshot(target, snap),
                        ),
                      ],
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}
