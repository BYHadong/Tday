import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// SCR-010: Settings, theme/language, local encrypted backup, and data wipe.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    this.backupService,
    this.mode = UiStateMode.content,
    this.onOpenCategories,
    this.onOpenPairing,
    this.onOpenLlmSettings,
    this.onOpenExportImport,
    this.onOpenOnboarding,
  });

  final TdayStore store;
  final LocalBackupService? backupService;
  final UiStateMode mode;
  final VoidCallback? onOpenCategories;
  final VoidCallback? onOpenPairing;
  final VoidCallback? onOpenLlmSettings;
  final VoidCallback? onOpenExportImport;
  final VoidCallback? onOpenOnboarding;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final LocalBackupService _backup =
      widget.backupService ?? createLocalBackupService();

  @override
  void initState() {
    super.initState();
    _initBackupDir();
  }

  Future<void> _initBackupDir() async {
    if (widget.store.appSettings.backupDirPath.isNotEmpty) return;
    final dir = await _backup.defaultBackupDirectory();
    if (!mounted) return;
    widget.store.updateAppSettings(
      widget.store.appSettings.copyWith(backupDirPath: dir),
    );
  }

  void _showPinDialog() {
    final pinCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? errorText;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('앱 잠금 PIN 설정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '4~6자리 PIN',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: TdaySpace.s8),
              TextField(
                controller: confirmCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'PIN 확인',
                  errorText: errorText,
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
                      pinCodeHash: '',
                    ),
                  );
                  Navigator.of(ctx).pop();
                },
                child: const Text('잠금 해제'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                final p = pinCtrl.text.trim();
                final c = confirmCtrl.text.trim();
                if (p.length < 4 || p.length > 6) {
                  setDialogState(() => errorText = '4~6자리 숫자를 입력하세요.');
                  return;
                }
                if (p != c) {
                  setDialogState(() => errorText = 'PIN이 일치하지 않습니다.');
                  return;
                }
                widget.store.updateAppSettings(
                  widget.store.appSettings.copyWith(
                    isAppLockEnabled: true,
                    pinCodeHash: p,
                  ),
                );
                Navigator.of(ctx).pop();
              },
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportBackup() async {
    final dir = widget.store.appSettings.backupDirPath.isNotEmpty
        ? widget.store.appSettings.backupDirPath
        : await _backup.defaultBackupDirectory();
    final meta = await _backup.exportSnapshot(
      backupDirPath: dir,
      data: widget.store.toJson(),
      retainCount: widget.store.appSettings.backupRetainCount,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('암호화 백업 완료: ${meta.id}')),
    );
  }

  void _showRestoreModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => _BackupRestoreDialog(
        store: widget.store,
        backupService: _backup,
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
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('최종 확인 (2/2)'),
        content: const Text('이 작업은 되돌릴 수 없습니다. 영구 삭제를 실행할까요?'),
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
            onPressed: () {
              widget.store.wipeAllData();
              Navigator.of(ctx).pop();
            },
            child: const Text('영구 삭제'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 1024;

    return Scaffold(
      appBar: AppBar(title: const Text('설정 & 데이터 주권')),
      body: TdayStateView(
        mode: widget.mode,
        child: ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) {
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
                    96,
                  ),
                  children: [
                    _GeneralSection(
                      themeMode: widget.store.themeMode,
                      onThemeChanged: widget.store.setThemeMode,
                      language: widget.store.appSettings.languageCode == 'en'
                          ? 'English'
                          : '한국어',
                      onLanguageChanged: (v) => widget.store.updateAppSettings(
                        widget.store.appSettings.copyWith(
                          languageCode: v == 'English' ? 'en' : 'ko',
                        ),
                      ),
                      appLockEnabled: widget.store.appSettings.isAppLockEnabled,
                      onConfigurePin: _showPinDialog,
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    _NavigationSection(
                      onOpenCategories: widget.onOpenCategories,
                      onOpenPairing: widget.onOpenPairing,
                      onOpenLlmSettings: widget.onOpenLlmSettings,
                      onOpenExportImport: widget.onOpenExportImport,
                      onOpenOnboarding: widget.onOpenOnboarding,
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    _PrivacyBackupSection(
                      backupFolder: widget.store.appSettings.backupDirPath,
                      retentionCount: widget.store.appSettings.backupRetainCount,
                      onExportBackup: _exportBackup,
                      onRetentionChanged: (v) => widget.store.updateAppSettings(
                        widget.store.appSettings.copyWith(backupRetainCount: v),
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
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String language;
  final ValueChanged<String> onLanguageChanged;
  final bool appLockEnabled;
  final VoidCallback onConfigurePin;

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
            SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('Light', maxLines: 1, softWrap: false),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('Dark', maxLines: 1, softWrap: false),
                ),
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('시스템', maxLines: 1, softWrap: false),
                ),
              ],
              selected: {themeMode},
              onSelectionChanged: (s) => onThemeChanged(s.first),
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
    this.onOpenCategories,
    this.onOpenPairing,
    this.onOpenLlmSettings,
    this.onOpenExportImport,
    this.onOpenOnboarding,
  });

  final VoidCallback? onOpenCategories;
  final VoidCallback? onOpenPairing;
  final VoidCallback? onOpenLlmSettings;
  final VoidCallback? onOpenExportImport;
  final VoidCallback? onOpenOnboarding;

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
          if (onOpenOnboarding != null)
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

class _PrivacyBackupSection extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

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
                  avatar: Icon(Icons.verified_user, size: 16, color: scheme.primary),
                  label: const Text('100% 로컬 처리'),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            Text('PC 로컬 암호화 백업 폴더: $backupFolder', style: text.bodyMedium),
            const SizedBox(height: TdaySpace.s8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '일일 스냅샷 보관 개수: $retentionCount개',
                    style: text.bodyMedium?.tabular,
                  ),
                ),
                IconButton(
                  tooltip: '보관 개수 감소',
                  onPressed: retentionCount > 1
                      ? () => onRetentionChanged(retentionCount - 1)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                IconButton(
                  tooltip: '보관 개수 증가',
                  onPressed: () => onRetentionChanged(retentionCount + 1),
                  icon: const Icon(Icons.add_circle_outline),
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

class _BackupRestoreDialog extends StatefulWidget {
  const _BackupRestoreDialog({
    required this.store,
    required this.backupService,
  });

  final TdayStore store;
  final LocalBackupService backupService;

  @override
  State<_BackupRestoreDialog> createState() => _BackupRestoreDialogState();
}

class _BackupRestoreDialogState extends State<_BackupRestoreDialog> {
  int _step = 0;
  List<BackupSnapshotMeta> _snapshots = const [];
  String? _selectedPath;
  BackupRestorePreview? _preview;

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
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

  Future<void> _nextStep() async {
    if (_step == 0 && _selectedPath != null) {
      final prev = await widget.backupService.previewSnapshot(_selectedPath!);
      if (!mounted) return;
      setState(() {
        _preview = prev;
        _step = 1;
      });
    } else if (_step == 1) {
      setState(() => _step = 2);
    } else if (_step == 2 && _selectedPath != null) {
      final data = await widget.backupService.restoreSnapshot(_selectedPath!);
      widget.store.loadFromJson(data);
      if (!mounted) return;
      Navigator.of(context).pop();
    } else {
      setState(() => _step += 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('백업 복원 (${_step + 1}/3)'),
      content: switch (_step) {
        0 => _snapshots.isEmpty
            ? const Text('1단계: 저장된 .tdayenc 스냅샷이 없습니다.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: _snapshots
                    .map(
                      (s) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          _selectedPath == s.filePath
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                        ),
                        title: Text(s.id),
                        onTap: () => setState(() => _selectedPath = s.filePath),
                      ),
                    )
                    .toList(),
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
