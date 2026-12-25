import 'package:material_ui/material_ui.dart';

import '../../../core/platform/cloud_backup/cloud_backup_target.dart';
import '../../../core/platform/local_backup_service.dart';
import '../../../theme/tday_theme.dart';

/// Shared crash-free dialog for setting or updating the encrypted backup
/// passphrase. Owns and disposes its [TextEditingController]s inside
/// [State.dispose] so route exit animations and IME dismissal never race with
/// synchronous disposal after `showDialog` returns.
class CloudBackupPassphraseDialog extends StatefulWidget {
  const CloudBackupPassphraseDialog({super.key, required this.onSave});

  final Future<void> Function(String passphrase) onSave;

  static Future<bool?> show(
    BuildContext context, {
    required Future<void> Function(String passphrase) onSave,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => CloudBackupPassphraseDialog(onSave: onSave),
    );
  }

  @override
  State<CloudBackupPassphraseDialog> createState() =>
      _CloudBackupPassphraseDialogState();
}

class _CloudBackupPassphraseDialogState
    extends State<CloudBackupPassphraseDialog> {
  final _passController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _errorText;
  bool _isSaving = false;

  @override
  void dispose() {
    _passController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final p1 = _passController.text;
    final p2 = _confirmController.text;
    if (p1.length < 8) {
      setState(() => _errorText = '암호는 8자 이상이어야 합니다.');
      return;
    }
    if (p1 != p2) {
      setState(() => _errorText = '암호가 일치하지 않습니다.');
      return;
    }
    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    try {
      await widget.onSave(p1);
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = '암호 저장 실패: $e';
      });
    }
  }

  void _cancel() {
    if (_isSaving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('백업 암호 설정'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('백업 파일은 이 암호로 암호화됩니다. 암호를 잃어버리면 백업을 복구할 수 없습니다.'),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _passController,
            obscureText: true,
            enabled: !_isSaving,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '백업 암호 (8자 이상)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: TdaySpace.s8),
          TextField(
            controller: _confirmController,
            obscureText: true,
            enabled: !_isSaving,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: '백업 암호 확인',
              border: OutlineInputBorder(),
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: TdaySpace.s4),
            Text(
              _errorText!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : _cancel,
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('저장'),
        ),
      ],
    );
  }
}

/// Shared crash-free 2-step restore dialog (decrypt/preview -> confirm).
/// Owns and disposes its passphrase [TextEditingController] inside
/// [State.dispose] so route exit animations and IME dismissal stay safe.
class ThreeStepRestoreDialog extends StatefulWidget {
  const ThreeStepRestoreDialog({
    super.key,
    required this.snapshot,
    required this.onDecryptAndPreview,
  });

  final CloudBackupSnapshot snapshot;
  final Future<BackupRestorePreview> Function(String passphrase)
  onDecryptAndPreview;

  static Future<BackupRestorePreview?> show(
    BuildContext context, {
    required CloudBackupSnapshot snapshot,
    required Future<BackupRestorePreview> Function(String passphrase)
    onDecryptAndPreview,
  }) {
    return showDialog<BackupRestorePreview>(
      context: context,
      builder: (_) => ThreeStepRestoreDialog(
        snapshot: snapshot,
        onDecryptAndPreview: onDecryptAndPreview,
      ),
    );
  }

  @override
  State<ThreeStepRestoreDialog> createState() => _ThreeStepRestoreDialogState();
}

class _ThreeStepRestoreDialogState extends State<ThreeStepRestoreDialog> {
  final _passController = TextEditingController();
  String? _stepError;
  BackupRestorePreview? _preview;
  bool _isDecrypting = false;

  @override
  void dispose() {
    _passController.dispose();
    super.dispose();
  }

  Future<void> _decrypt() async {
    if (_isDecrypting) return;
    setState(() {
      _isDecrypting = true;
      _stepError = null;
    });
    try {
      final result = await widget.onDecryptAndPreview(_passController.text);
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _preview = result;
        _isDecrypting = false;
      });
    } on LocalBackupException {
      if (!mounted) return;
      setState(() {
        _stepError = '암호가 올바르지 않거나 파일이 손상되었습니다.';
        _isDecrypting = false;
      });
    } on CloudBackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _stepError = e.message;
        _isDecrypting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stepError = '복원 준비 실패: $e';
        _isDecrypting = false;
      });
    }
  }

  void _cancel() {
    if (_isDecrypting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(null);
  }

  void _confirmRestore() {
    final preview = _preview;
    if (preview == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pop(preview);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    if (preview == null) {
      return AlertDialog(
        scrollable: true,
        title: const Text('백업 복원 (1/2단계)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('스냅샷: ${widget.snapshot.name}'),
            const SizedBox(height: TdaySpace.s8),
            TextField(
              controller: _passController,
              obscureText: true,
              enabled: !_isDecrypting,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _decrypt(),
              decoration: const InputDecoration(
                labelText: '백업 암호 입력',
                border: OutlineInputBorder(),
              ),
            ),
            if (_stepError != null) ...[
              const SizedBox(height: TdaySpace.s4),
              Text(
                _stepError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _isDecrypting ? null : _cancel,
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: _isDecrypting ? null : _decrypt,
            child: _isDecrypting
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

    return AlertDialog(
      scrollable: true,
      title: const Text('백업 복원 확인 (2/2단계)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('생성 시각: ${preview.createdAtUtc.toLocal()}'),
          Text('포함된 레코드: ${preview.recordCount}개'),
          const SizedBox(height: TdaySpace.s8),
          const Text('복원을 진행하면 현재 로컬 데이터가 이 백업으로 대체됩니다.'),
        ],
      ),
      actions: [
        TextButton(onPressed: _cancel, child: const Text('취소')),
        FilledButton(onPressed: _confirmRestore, child: const Text('복원 실행')),
      ],
    );
  }
}
