import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/app_update_service.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../pairing/data/lan_providers.dart';

/// Displays current app version, install channel, and manual update check/install.
///
/// Never makes background HTTP requests on startup; only queries GitHub
/// Releases when the user explicitly taps **"업데이트 확인"**.
class AppUpdateCard extends ConsumerStatefulWidget {
  const AppUpdateCard({super.key});

  @override
  ConsumerState<AppUpdateCard> createState() => _AppUpdateCardState();
}

class _AppUpdateCardState extends ConsumerState<AppUpdateCard> {
  bool _checking = false;
  bool _downloading = false;
  double _downloadProgress = 0.0;
  bool _isPlayStoreInstall = false;
  String _displayVersion = kTdayAppVersion;
  AppUpdateCheckResult? _result;
  String? _statusMessage;

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _loadInstallInfo();
  }

  Future<void> _loadInstallInfo() async {
    if (!_isAndroid) return;
    final info = await ref.read(collectorBridgeProvider).getAppInstallInfo();
    if (!mounted) return;
    setState(() {
      final vName = (info['versionName'] as String? ?? '').trim();
      if (vName.isNotEmpty) _displayVersion = vName;
      _isPlayStoreInstall = info['isPlayStoreInstall'] as bool? ?? false;
    });
  }

  Future<void> _checkForUpdates() async {
    setState(() {
      _checking = true;
      _statusMessage = null;
    });
    try {
      final res = await ref.read(appUpdateServiceProvider).checkLatestRelease();
      if (!mounted) return;
      setState(() {
        _result = res;
        _statusMessage = res.hasUpdate
            ? '새 버전 ${res.latestTag} 사용 가능 (이전 버전 자동 정리 후 업데이트)'
            : '최신 버전(v$_displayVersion)을 사용 중입니다.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = '$e');
      showTdaySnackBar(context, message: '업데이트 확인 실패');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _applyUpdate() async {
    final res = _result;
    if (res == null) return;
    final updater = ref.read(appUpdateServiceProvider);

    if (_isWindows) {
      setState(() {
        _downloading = true;
        _downloadProgress = 0.0;
        _statusMessage = '설치 파일 다운로드 중...';
      });
      try {
        await updater.downloadAndRunWindowsInstaller(
          res,
          onProgress: (p) {
            if (mounted) setState(() => _downloadProgress = p);
          },
        );
        if (!mounted) return;
        setState(() => _statusMessage = '이전 버전 정리 및 업데이트를 시작합니다...');
        showTdaySnackBar(context, message: '업데이트 설치를 시작합니다.');
      } catch (e) {
        if (!mounted) return;
        setState(() => _statusMessage = '$e');
        showTdaySnackBar(context, message: '업데이트 설치 실패');
      } finally {
        if (mounted) setState(() => _downloading = false);
      }
      return;
    }

    if (_isAndroid) {
      final ok = await updater.triggerAndroidUpdate(
        res,
        isPlayStoreInstall: _isPlayStoreInstall,
      );
      if (!mounted) return;
      showTdaySnackBar(
        context,
        message: ok
            ? (_isPlayStoreInstall
                  ? 'Google Play 스토어로 이동합니다.'
                  : '최신 APK 다운로드를 엽니다.')
            : '업데이트 화면을 열지 못했습니다.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final channelLabel = _isWindows
        ? 'Windows 설치형'
        : _isAndroid
        ? (_isPlayStoreInstall ? 'Google Play' : '직접 설치 APK')
        : '데스크톱';

    return Card(
      key: const ValueKey('app_update_card'),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.system_update_alt_rounded, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(child: Text('앱 버전 및 업데이트', style: tt.titleMedium)),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    channelLabel,
                    style: tt.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s4),
            Text(
              '현재 버전 v$_displayVersion · 로컬 데이터(%APPDATA%\\Tday / 앱 저장소)는 업데이트 시 안전하게 보존됩니다.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Text(
                _statusMessage!,
                style: tt.bodySmall?.copyWith(
                  color: (_result?.hasUpdate ?? false)
                      ? cs.primary
                      : cs.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_result?.wearVersion != null) ...[
              const SizedBox(height: TdaySpace.s4),
              Text(
                '워치 컴패니언 최신: ${_result!.wearVersion}',
                style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
            if (_downloading) ...[
              const SizedBox(height: TdaySpace.s8),
              LinearProgressIndicator(
                value: _downloadProgress > 0 ? _downloadProgress : null,
              ),
            ],
            const SizedBox(height: TdaySpace.s12),
            Wrap(
              spacing: TdaySpace.s8,
              runSpacing: TdaySpace.s8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('app_update_check_btn'),
                  onPressed: (_checking || _downloading)
                      ? null
                      : _checkForUpdates,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(_checking ? '확인 중...' : '업데이트 확인'),
                ),
                if (_result?.hasUpdate ?? false)
                  FilledButton.icon(
                    key: const ValueKey('app_update_install_btn'),
                    onPressed: _downloading ? null : _applyUpdate,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(
                      _isWindows
                          ? '업데이트 설치'
                          : (_isPlayStoreInstall
                                ? 'Google Play에서 업데이트'
                                : '최신 APK 다운로드'),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
