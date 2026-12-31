import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/platform/pc_collector_bridge.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// Desktop-only settings card for Windows hybrid activity/power telemetry,
/// lightweight system tray behavior, startup registration, opt-in browser
/// title backfill, and excluded executable management.
class PcTelemetrySettingsCard extends ConsumerStatefulWidget {
  const PcTelemetrySettingsCard({super.key});

  @override
  ConsumerState<PcTelemetrySettingsCard> createState() =>
      _PcTelemetrySettingsCardState();
}

class _PcTelemetrySettingsCardState
    extends ConsumerState<PcTelemetrySettingsCard> {
  final _excludeCtrl = TextEditingController();
  String? _excludeError;

  TdayStore get _store => ref.read(tdayStoreProvider);
  PcCollectorBridge get _bridge => ref.read(pcCollectorBridgeProvider);

  @override
  void initState() {
    super.initState();
    _syncStartupFlag();
  }

  @override
  void dispose() {
    _excludeCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncStartupFlag() async {
    final registered = await _bridge.isLaunchAtStartupEnabled();
    if (!mounted) return;
    final s = _store.appSettings;
    if (!s.pcLaunchAtStartupConfigured && s.pcLaunchAtStartup && !registered) {
      await _bridge.setLaunchAtStartup(true);
      return;
    }
    if (s.pcLaunchAtStartupConfigured && registered != s.pcLaunchAtStartup) {
      _store.updateAppSettings(s.copyWith(pcLaunchAtStartup: registered));
    }
  }

  Future<void> _pushNativeConfig() async {
    final s = _store.appSettings;
    await _bridge.configure(
      trackingEnabled: s.pcActivityTelemetryEnabled,
      minimizeToTrayOnClose: s.pcMinimizeToTrayOnClose,
      excludedExecutables: s.pcExcludedExecutables,
    );
  }

  Future<void> _toggleTracking(bool enabled) async {
    _store.updateAppSettings(
      _store.appSettings.copyWith(pcActivityTelemetryEnabled: enabled),
    );
    await _pushNativeConfig();
    if (!mounted) return;
    showTdaySnackBar(
      context,
      message: enabled ? 'PC 활동 기록을 재개했습니다.' : 'PC 활동 기록을 일시정지했습니다.',
    );
  }

  Future<void> _toggleMinimizeToTray(bool enabled) async {
    _store.updateAppSettings(
      _store.appSettings.copyWith(pcMinimizeToTrayOnClose: enabled),
    );
    await _pushNativeConfig();
  }

  Future<void> _toggleLaunchAtStartup(bool enabled) async {
    final ok = await _bridge.setLaunchAtStartup(enabled);
    if (!mounted) return;
    if (!ok) {
      showTdaySnackBar(context, message: 'Windows 자동 실행 설정을 변경할 수 없습니다.');
      return;
    }
    _store.updateAppSettings(
      _store.appSettings.copyWith(
        pcLaunchAtStartup: enabled,
        pcLaunchAtStartupConfigured: true,
      ),
    );
    showTdaySnackBar(
      context,
      message: enabled
          ? 'Windows 시작 시 트레이로 자동 실행됩니다.'
          : 'Windows 시작 자동 실행을 해제했습니다.',
    );
  }

  void _toggleBrowserBackfill(bool enabled) {
    _store.updateAppSettings(
      _store.appSettings.copyWith(pcBrowserHistoryBackfillEnabled: enabled),
    );
    showTdaySnackBar(
      context,
      message: enabled
          ? '브라우저 제목 보조 수집이 활성화되었습니다 (URL·시크릿 기록 제외).'
          : '브라우저 제목 보조 수집을 껐습니다.',
    );
  }

  Future<void> _addExcludedExe() async {
    final raw = _excludeCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _excludeError = '제외할 실행 파일 이름을 입력하세요 (예: game.exe)');
      return;
    }
    if (raw.contains('/') ||
        raw.contains('\\') ||
        raw.contains('..') ||
        raw.contains('<') ||
        raw.contains('>')) {
      setState(() => _excludeError = '경로나 특수문자 없이 파일명만 입력하세요.');
      return;
    }
    final normalized = raw.toLowerCase().endsWith('.exe') ? raw : '$raw.exe';
    final current = _store.appSettings.pcExcludedExecutables;
    if (current.any((e) => e.toLowerCase() == normalized.toLowerCase())) {
      setState(() => _excludeError = '이미 제외 목록에 등록된 파일입니다.');
      return;
    }
    final updated = [...current, normalized];
    _store.updateAppSettings(
      _store.appSettings.copyWith(pcExcludedExecutables: updated),
    );
    _excludeCtrl.clear();
    setState(() => _excludeError = null);
    await _pushNativeConfig();
    if (!mounted) return;
    showTdaySnackBar(context, message: '추적 제외 추가: $normalized');
  }

  Future<void> _removeExcludedExe(String exe) async {
    final updated = _store.appSettings.pcExcludedExecutables
        .where((e) => e != exe)
        .toList(growable: false);
    _store.updateAppSettings(
      _store.appSettings.copyWith(pcExcludedExecutables: updated),
    );
    await _pushNativeConfig();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final s = ref.watch(tdayStoreProvider.select((st) => st.appSettings));

    return Card(
      key: const ValueKey('pc_telemetry_settings_card'),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.monitor_heart_outlined, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(child: Text('PC 활동·전원 기록', style: tt.titleMedium)),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    s.pcActivityTelemetryEnabled ? '수집 중' : '일시정지',
                    style: tt.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s4),
            Text(
              'Windows 전원/절전 로그(Event Log)와 경량 트레이 기반 활성 창·자리 비움·오디오 재생을 로컬에서만 기록합니다. 키 입력은 절대 수집하지 않습니다.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s8),
            SwitchListTile(
              key: const ValueKey('pc_telemetry_enabled_toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('실시간 활성 창·자리 비움·오디오 감지'),
              subtitle: const Text('5초 주기 경량 감시 · 오디오 재생 중에는 자리 비움 오탐 방지'),
              value: s.pcActivityTelemetryEnabled,
              onChanged: _toggleTracking,
            ),
            const Divider(height: 1),
            SwitchListTile(
              key: const ValueKey('pc_minimize_to_tray_toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('닫기(X) 시 시스템 트레이로 최소화'),
              subtitle: const Text('창을 닫아도 트레이에서 최소 자원으로 기록을 유지합니다.'),
              value: s.pcMinimizeToTrayOnClose,
              onChanged: _toggleMinimizeToTray,
            ),
            const Divider(height: 1),
            SwitchListTile(
              key: const ValueKey('pc_launch_at_startup_toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Windows 시작 시 트레이 자동 실행'),
              subtitle: const Text(
                '로그인 시 --minimized 옵션으로 조용히 실행됩니다 (관리자 권한 불필요).',
              ),
              value: s.pcLaunchAtStartup,
              onChanged: _toggleLaunchAtStartup,
            ),
            const Divider(height: 1),
            SwitchListTile(
              key: const ValueKey('pc_browser_history_toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('브라우저 페이지·유튜브 제목 보조 수집 (선택)'),
              subtitle: const Text(
                '기본 OFF · Chrome/Edge/Whale/Brave의 제목만 읽기 전용 임시 복사본으로 읽으며 URL·쿼리·시크릿 기록은 제외합니다.',
              ),
              value: s.pcBrowserHistoryBackfillEnabled,
              onChanged: _toggleBrowserBackfill,
            ),
            const Divider(height: TdaySpace.s16),
            Text('추적 제외 프로그램 (.exe)', style: tt.titleSmall),
            const SizedBox(height: TdaySpace.s4),
            Text(
              '비밀번호 관리자나 개인 앱 등 기록에서 제외할 실행 파일명을 추가하세요.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('pc_exclude_exe_input'),
                    controller: _excludeCtrl,
                    maxLength: 64,
                    decoration: InputDecoration(
                      hintText: '예: KeePass.exe',
                      errorText: _excludeError,
                      isDense: true,
                      border: const OutlineInputBorder(),
                      counterText: '',
                    ),
                    onSubmitted: (_) => _addExcludedExe(),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                FilledButton.tonal(
                  key: const ValueKey('pc_exclude_exe_add_btn'),
                  onPressed: _addExcludedExe,
                  child: const Text('추가'),
                ),
              ],
            ),
            if (s.pcExcludedExecutables.isNotEmpty) ...[
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s4,
                children: [
                  for (final exe in s.pcExcludedExecutables)
                    InputChip(
                      label: Text(exe),
                      onDeleted: () => _removeExcludedExe(exe),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
