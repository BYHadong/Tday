import 'dart:io';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../integrations/data/integration_settings.dart';
import 'app_update_card.dart';
import 'mobile_permissions_card.dart';
import 'pc_telemetry_settings_card.dart';

/// SCR-010: Settings, theme/language, local encrypted backup, and data wipe.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.backupService, this.fileService});
  final LocalBackupService? backupService;
  final PlatformFileService? fileService;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  late final LocalBackupService _backup =
      widget.backupService ?? createLocalBackupService();
  late final PlatformFileService _files =
      widget.fileService ?? createPlatformFileService();

  @override
  void initState() {
    super.initState();
    _initBackupDir();
  }

  Future<void> _initBackupDir() async {
    if (_store.appSettings.backupDirPath.isNotEmpty) return;
    final dir = await _backup.defaultBackupDirectory();
    if (!mounted) return;
    _store.updateAppSettings(_store.appSettings.copyWith(backupDirPath: dir));
  }

  void _showPinDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => _PinSetupDialog(store: _store),
    );
  }

  Future<void> _exportBackup() async {
    final result = await showDialog<({String passphrase, bool saveExternal})>(
      context: context,
      builder: (ctx) => const _BackupPassphraseDialog(),
    );
    if (result == null) return;

    final dir = _store.appSettings.backupDirPath.isNotEmpty
        ? _store.appSettings.backupDirPath
        : await _backup.defaultBackupDirectory();
    final meta = await _backup.exportSnapshot(
      backupDirPath: dir,
      data: _store.toJson(),
      retainCount: _store.appSettings.backupRetainCount,
      passphrase: result.passphrase,
    );

    if (result.saveExternal && !kIsWeb) {
      final bytes = await File(meta.filePath).readAsBytes();
      await _files.saveFile(
        suggestedName: '${meta.id}.tdayenc',
        bytes: bytes,
        mimeType: 'application/octet-stream',
      );
    }

    if (!mounted) return;
    showTdaySnackBar(context, message: '암호화 백업 완료: ${meta.id}');
  }

  void _showRestoreModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => _BackupRestoreDialog(
        store: _store,
        backupService: _backup,
        fileService: _files,
      ),
    );
  }

  void _showDeleteStep1() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('모든 로컬 데이터 영구 삭제 (1/2)'),
        content: const Text('모든 일과, 결제 내역, 메모, 로컬 DB가 삭제됩니다. 계속할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _showDeleteStep2();
            },
            child: const Text('다음'),
          ),
        ],
      ),
    );
  }

  void _showDeleteStep2() {
    final scheme = Theme.of(context).colorScheme;
    var deleteSnapshots = true;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('최종 확인 (2/2)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('이 작업은 되돌릴 수 없습니다. 영구 삭제를 실행할까요?'),
              const SizedBox(height: TdaySpace.s8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: deleteSnapshots,
                onChanged: (v) =>
                    setDialogState(() => deleteSnapshots = v ?? true),
                title: const Text('기기 내 백업 스냅샷(.tdayenc)도 함께 삭제'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('취소'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: () async {
                if (deleteSnapshots) {
                  final dir = _store.appSettings.backupDirPath.isNotEmpty
                      ? _store.appSettings.backupDirPath
                      : await _backup.defaultBackupDirectory();
                  await _backup.deleteAllSnapshots(dir);
                }
                _store.wipeAllData();
                try {
                  await ref.read(secretStoreProvider).deleteAll();
                } catch (_) {}
                try {
                  await ref.read(googleOAuthSessionProvider).signOut();
                } catch (_) {}
                try {
                  await ref.read(microsoftOAuthSessionProvider).signOut();
                } catch (_) {}
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('영구 삭제'),
            ),
          ],
        ),
      ),
    );
  }

  bool get _isDesktopPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 1024;
    final hideAppBar = TdayDesktopShellScope.isActive(context) && isWide;

    return Scaffold(
      appBar: hideAppBar ? null : AppBar(title: const Text('설정')),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(tdayStoreProvider);
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isWide ? 840 : double.infinity,
                ),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    TdaySpace.s16,
                    TdaySpace.s16,
                    TdaySpace.s16,
                    TdaySpace.listBottom,
                  ),
                  children: [
                    _GeneralSection(
                      themeMode: _store.themeMode,
                      onThemeChanged: _store.setThemeMode,
                      language: _store.appSettings.languageCode == 'en'
                          ? 'English'
                          : '한국어',
                      onLanguageChanged: (v) => _store.updateAppSettings(
                        _store.appSettings.copyWith(
                          languageCode: v == 'English' ? 'en' : 'ko',
                        ),
                      ),
                      appLockEnabled: _store.appSettings.isAppLockEnabled,
                      onConfigurePin: _showPinDialog,
                      targetActiveMinutes:
                          _store.appSettings.targetActiveMinutes,
                      onTargetActiveMinutesChanged: (mins) =>
                          _store.updateAppSettings(
                            _store.appSettings.copyWith(
                              targetActiveMinutes: mins,
                            ),
                          ),
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    _NavigationSection(
                      showLlmSettings: isWide,
                      onOpenCategories: () =>
                          context.push(TdayRoute.categories),
                      onOpenPairing: () => context.push(TdayRoute.pairing),
                      onOpenIntegrations: () =>
                          context.push(TdayRoute.integrations),
                      onOpenLlmSettings: () => context.push(TdayRoute.llm),
                      onOpenExportImport: () =>
                          context.push(TdayRoute.exportImport),
                      onOpenOnboarding: () =>
                          context.push(TdayRoute.onboarding),
                    ),
                    if (!_isDesktopPlatform) ...[
                      const SizedBox(height: TdaySpace.s16),
                      const MobilePermissionsSectionCard(),
                    ],
                    if (_isDesktopPlatform) ...[
                      const SizedBox(height: TdaySpace.s16),
                      const PcTelemetrySettingsCard(),
                    ],
                    const SizedBox(height: TdaySpace.s16),
                    const AppUpdateCard(),
                    const SizedBox(height: TdaySpace.s16),
                    _PrivacyBackupSection(
                      backupFolder: _store.appSettings.backupDirPath,
                      retentionCount: _store.appSettings.backupRetainCount,
                      onExportBackup: _exportBackup,
                      onRetentionChanged: (v) => _store.updateAppSettings(
                        _store.appSettings.copyWith(backupRetainCount: v),
                      ),
                      onOpenRestore: _showRestoreModal,
                      onDeleteAll: _showDeleteStep1,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GeneralSection extends StatelessWidget {
  const _GeneralSection({
    required this.themeMode,
    required this.onThemeChanged,
    required this.language,
    required this.onLanguageChanged,
    required this.appLockEnabled,
    required this.onConfigurePin,
    required this.targetActiveMinutes,
    required this.onTargetActiveMinutesChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String language;
  final ValueChanged<String> onLanguageChanged;
  final bool appLockEnabled;
  final VoidCallback onConfigurePin;
  final int targetActiveMinutes;
  final ValueChanged<int> onTargetActiveMinutesChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('화면 및 일반', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: TdaySpace.s12),
            SizedBox(
              width: double.infinity,
              child: TdayPillTabBar<ThemeMode>(
                compact: true,
                items: const [
                  TdayPillTabItem(value: ThemeMode.light, label: 'Light'),
                  TdayPillTabItem(value: ThemeMode.dark, label: 'Dark'),
                  TdayPillTabItem(value: ThemeMode.system, label: '시스템'),
                ],
                selected: themeMode,
                onChanged: onThemeChanged,
              ),
            ),
            const SizedBox(height: TdaySpace.s12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('언어'),
              trailing: DropdownButton<String>(
                value: language,
                items: const [
                  DropdownMenuItem(value: '한국어', child: Text('한국어')),
                  DropdownMenuItem(value: 'English', child: Text('English')),
                ],
                onChanged: (v) {
                  if (v != null) onLanguageChanged(v);
                },
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('목표 활동 시간'),
              subtitle: const Text('홈 화면 진행 링의 일일 목표'),
              trailing: DropdownButton<int>(
                value:
                    const [
                      240,
                      300,
                      360,
                      420,
                      480,
                      540,
                      600,
                      720,
                    ].contains(targetActiveMinutes)
                    ? targetActiveMinutes
                    : 480,
                items: const [
                  DropdownMenuItem(value: 240, child: Text('4시간')),
                  DropdownMenuItem(value: 300, child: Text('5시간')),
                  DropdownMenuItem(value: 360, child: Text('6시간')),
                  DropdownMenuItem(value: 420, child: Text('7시간')),
                  DropdownMenuItem(value: 480, child: Text('8시간')),
                  DropdownMenuItem(value: 540, child: Text('9시간')),
                  DropdownMenuItem(value: 600, child: Text('10시간')),
                  DropdownMenuItem(value: 720, child: Text('12시간')),
                ],
                onChanged: (v) {
                  if (v != null) onTargetActiveMinutesChanged(v);
                },
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('앱 잠금 (생체인증 / PIN)'),
              subtitle: Text(appLockEnabled ? 'PIN 활성화됨' : '미설정'),
              trailing: OutlinedButton(
                onPressed: onConfigurePin,
                child: const Text('PIN 설정'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavigationSection extends StatelessWidget {
  const _NavigationSection({
    required this.showLlmSettings,
    required this.onOpenCategories,
    required this.onOpenPairing,
    required this.onOpenIntegrations,
    required this.onOpenLlmSettings,
    required this.onOpenExportImport,
    required this.onOpenOnboarding,
  });

  final bool showLlmSettings;
  final VoidCallback onOpenCategories;
  final VoidCallback onOpenPairing;
  final VoidCallback onOpenIntegrations;
  final VoidCallback onOpenLlmSettings;
  final VoidCallback onOpenExportImport;
  final VoidCallback onOpenOnboarding;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('카테고리 관리'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenCategories,
          ),
          ListTile(
            leading: const Icon(Icons.qr_code_2),
            title: const Text('PC LAN 연동'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenPairing,
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('계정 연동'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenIntegrations,
          ),
          if (showLlmSettings)
            ListTile(
              leading: const Icon(Icons.memory),
              title: const Text('PC 로컬 LLM & BYOK'),
              trailing: const Icon(Icons.chevron_right),
              onTap: onOpenLlmSettings,
            ),
          ListTile(
            leading: const Icon(Icons.import_export),
            title: const Text('리포트 Export / Import'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenExportImport,
          ),
          ListTile(
            leading: const Icon(Icons.waving_hand_outlined),
            title: const Text('온보딩 다시 보기'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenOnboarding,
          ),
        ],
      ),
    );
  }
}

class _PrivacyBackupSection extends ConsumerWidget {
  const _PrivacyBackupSection({
    required this.backupFolder,
    required this.retentionCount,
    required this.onExportBackup,
    required this.onRetentionChanged,
    required this.onOpenRestore,
    required this.onDeleteAll,
  });

  final String backupFolder;
  final int retentionCount;
  final VoidCallback onExportBackup;
  final ValueChanged<int> onRetentionChanged;
  final VoidCallback onOpenRestore;
  final VoidCallback onDeleteAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final driveEnabled = ref.watch(
      integrationSettingsProvider.select((s) => s.googleDriveBackupEnabled),
    );
    final liveSync = ref.watch(googleDriveLiveSyncProvider);
    final lastAt = liveSync.lastSyncedAtUtc?.toLocal();
    final lastLabel = lastAt == null
        ? '아직 동기화 기록 없음'
        : '${lastAt.month}월 ${lastAt.day}일 '
              '${lastAt.hour.toString().padLeft(2, '0')}:'
              '${lastAt.minute.toString().padLeft(2, '0')}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text('프라이버시 & 데이터 주권', style: text.titleMedium),
                Chip(
                  avatar: Icon(
                    Icons.verified_user,
                    size: 16,
                    color: scheme.primary,
                  ),
                  label: const Text('100% 로컬 처리'),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            Text('로컬 암호화 백업 폴더: $backupFolder', style: text.bodyMedium),
            const SizedBox(height: TdaySpace.s8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cloud_sync_outlined),
              title: const Text('Google Drive > Tday'),
              subtitle: Text(
                driveEnabled
                    ? '최근 클라우드 동기화: $lastLabel'
                    : '계정 연동에서 Google Drive 활성화 시 LAN 없이 동기화됩니다.',
              ),
              trailing: FilledButton.tonal(
                onPressed: (!driveEnabled || liveSync.isSyncing)
                    ? null
                    : () => ref
                          .read(googleDriveLiveSyncProvider.notifier)
                          .syncNow(),
                child: Text(liveSync.isSyncing ? '동기화 중...' : '클라우드 동기화'),
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    retentionCount <= 0
                        ? '일일 스냅샷 보관 개수: 무제한'
                        : '일일 스냅샷 보관 개수: $retentionCount개',
                    style: text.bodyMedium?.tabular,
                  ),
                ),
                DropdownButton<int>(
                  value: const [0, 7, 14, 30].contains(retentionCount)
                      ? retentionCount
                      : 0,
                  items: const [0, 7, 14, 30]
                      .map(
                        (n) => DropdownMenuItem<int>(
                          value: n,
                          child: Text(n == 0 ? '무제한' : '$n개'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) onRetentionChanged(v);
                  },
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s8),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              children: [
                OutlinedButton(
                  onPressed: onExportBackup,
                  child: const Text('수동 백업 내보내기'),
                ),
                FilledButton.tonal(
                  onPressed: onOpenRestore,
                  child: const Text('백업 불러오기 / 복원'),
                ),
              ],
            ),
            const Divider(height: TdaySpace.s24),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: onDeleteAll,
              child: const Text('모든 로컬 데이터 영구 삭제'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinSetupDialog extends StatefulWidget {
  const _PinSetupDialog({required this.store});

  final TdayStore store;

  @override
  State<_PinSetupDialog> createState() => _PinSetupDialogState();
}

class _PinSetupDialogState extends State<_PinSetupDialog> {
  final _pinCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _pinCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('앱 잠금 PIN 설정'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _pinCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 6,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: '4~6자리 PIN',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _confirmCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 6,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'PIN 확인',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        if (widget.store.appSettings.isAppLockEnabled)
          TextButton(
            onPressed: () {
              widget.store.updateAppSettings(
                widget.store.appSettings.copyWith(
                  isAppLockEnabled: false,
                  clearPinCodeHash: true,
                ),
              );
              Navigator.of(context).pop();
            },
            child: const Text('잠금 해제'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final p = _pinCtrl.text.trim();
            final c = _confirmCtrl.text.trim();
            if (!RegExp(r'^\d{4,6}$').hasMatch(p)) {
              setState(() => _errorText = '4~6자리 숫자를 입력하세요.');
              return;
            }
            if (p != c) {
              setState(() => _errorText = 'PIN이 일치하지 않습니다.');
              return;
            }
            widget.store.updateAppSettings(
              widget.store.appSettings.copyWith(
                isAppLockEnabled: true,
                pinCodeHash: TdayCrypto.hashPin(p),
              ),
            );
            Navigator.of(context).pop();
          },
          child: const Text('저장'),
        ),
      ],
    );
  }
}

class _BackupPassphraseDialog extends StatefulWidget {
  const _BackupPassphraseDialog();

  @override
  State<_BackupPassphraseDialog> createState() =>
      _BackupPassphraseDialogState();
}

class _BackupPassphraseDialogState extends State<_BackupPassphraseDialog> {
  final _passCtrl = TextEditingController();
  bool _saveExternal = false;
  String? _errorText;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('암호화 백업'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _passCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: '백업 암호',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: TdaySpace.s8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _saveExternal,
            onChanged: (v) => setState(() => _saveExternal = v ?? false),
            title: const Text('외부 폴더로 파일 저장 (.tdayenc)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final pass = _passCtrl.text.trim();
            if (pass.isEmpty) {
              setState(() => _errorText = '백업 암호를 입력해 주세요.');
              return;
            }
            Navigator.of(context)
                .pop((passphrase: pass, saveExternal: _saveExternal));
          },
          child: const Text('백업'),
        ),
      ],
    );
  }
}

class _BackupRestoreDialog extends StatefulWidget {
  const _BackupRestoreDialog({
    required this.store,
    required this.backupService,
    required this.fileService,
  });

  final TdayStore store;
  final LocalBackupService backupService;
  final PlatformFileService fileService;

  @override
  State<_BackupRestoreDialog> createState() => _BackupRestoreDialogState();
}

class _BackupRestoreDialogState extends State<_BackupRestoreDialog> {
  int _step = 0;
  List<BackupSnapshotMeta> _snapshots = const [];
  String? _selectedPath;
  PickedPlatformFile? _pickedExternalFile;
  BackupRestorePreview? _preview;
  final _passCtrl = TextEditingController();
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
  }

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSnapshots() async {
    final dir = widget.store.appSettings.backupDirPath.isNotEmpty
        ? widget.store.appSettings.backupDirPath
        : await widget.backupService.defaultBackupDirectory();
    final list = await widget.backupService.listSnapshots(dir);
    if (!mounted) return;
    setState(() {
      _snapshots = list;
      _selectedPath = list.isNotEmpty ? list.first.filePath : null;
    });
  }

  Future<void> _pickExternalFile() async {
    final picked = await widget.fileService.pickFile(
      allowedExtensions: const ['tdayenc'],
    );
    if (picked == null || !mounted) return;
    setState(() {
      _pickedExternalFile = picked;
      _selectedPath = null;
      _errorText = null;
    });
  }

  Future<void> _nextStep() async {
    if (_step == 0) {
      final pass = _passCtrl.text.trim();
      if (pass.isEmpty) {
        setState(() => _errorText = '백업 암호를 입력해 주세요.');
        return;
      }
      try {
        if (_pickedExternalFile != null) {
          final prev = await widget.backupService.importSnapshotBytes(
            _pickedExternalFile!.bytes,
            passphrase: pass,
          );
          if (!mounted) return;
          setState(() {
            _preview = prev;
            _errorText = null;
            _step = 1;
          });
        } else if (_selectedPath != null) {
          final prev = await widget.backupService.previewSnapshot(
            _selectedPath!,
            passphrase: pass,
          );
          if (!mounted) return;
          setState(() {
            _preview = prev;
            _errorText = null;
            _step = 1;
          });
        }
      } catch (_) {
        if (!mounted) return;
        setState(() => _errorText = '복호화에 실패했습니다. 암호를 확인해 주세요.');
      }
    } else if (_step == 1) {
      setState(() => _step = 2);
    } else if (_step == 2) {
      if (_selectedPath != null) {
        final data = await widget.backupService.restoreSnapshot(
          _selectedPath!,
          passphrase: _passCtrl.text.trim(),
        );
        widget.store.loadFromJson(data);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('백업 복원 (${_step + 1}/3)'),
      content: switch (_step) {
        0 => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_snapshots.isEmpty && _pickedExternalFile == null)
              const Text('1단계: 저장된 .tdayenc 스냅샷이 없습니다.')
            else ...[
              for (final s in _snapshots)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _selectedPath == s.filePath
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(s.id),
                  onTap: () => setState(() {
                    _selectedPath = s.filePath;
                    _pickedExternalFile = null;
                  }),
                ),
              if (_pickedExternalFile != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.radio_button_checked),
                  title: Text(_pickedExternalFile!.name),
                ),
            ],
            const SizedBox(height: TdaySpace.s8),
            OutlinedButton.icon(
              onPressed: _pickExternalFile,
              icon: const Icon(Icons.folder_open),
              label: const Text('외부 백업 파일 선택 (.tdayenc)'),
            ),
            const SizedBox(height: TdaySpace.s12),
            TextField(
              controller: _passCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: '백업 암호',
                errorText: _errorText,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        1 => Text(
          '2단계: 미리보기\n'
          '스냅샷: ${_preview?.snapshotId ?? '-'} · '
          '총 ${_preview?.recordCount ?? 0}건',
        ),
        _ => const Text('3단계: 적용\n선택한 스냅샷을 현재 로컬 DB에 복원합니다.'),
      },
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _nextStep,
          child: Text(_step < 2 ? '다음' : '적용'),
        ),
      ],
    );
  }
}
