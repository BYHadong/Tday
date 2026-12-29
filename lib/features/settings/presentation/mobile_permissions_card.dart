import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';
import '../../../features/pairing/data/lan_providers.dart';
import '../../../theme/tday_theme.dart';

/// Settings card for Android/mobile permissions, low-power background dwell
/// location tracking, and 4-stage payment notification collection rules.
class MobilePermissionsSectionCard extends ConsumerStatefulWidget {
  const MobilePermissionsSectionCard({super.key});

  @override
  ConsumerState<MobilePermissionsSectionCard> createState() =>
      _MobilePermissionsSectionCardState();
}

class _MobilePermissionsSectionCardState
    extends ConsumerState<MobilePermissionsSectionCard>
    with WidgetsBindingObserver {
  MobilePermissionStatus _status = const MobilePermissionStatus();
  NotificationCollectionPrefs _prefs = const NotificationCollectionPrefs();
  SleepPermissionStatus _sleepStatus = const SleepPermissionStatus();

  CollectorPlatformBridge get _bridge => ref.read(collectorBridgeProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final status = await _bridge.getPermissionStatus();
    final prefs = await _bridge.getNotificationFilterPrefs();
    final sleepStatus = await _bridge.getSleepPermissionStatus();
    if (!mounted) return;
    setState(() {
      _status = status;
      _prefs = prefs;
      _sleepStatus = sleepStatus;
    });
  }

  Future<void> _requestSleepPermissions() async {
    final updated = await _bridge.requestSleepPermissions();
    if (!mounted) return;
    setState(() => _sleepStatus = updated);
    if (updated.activityRecognitionGranted) {
      await _bridge.registerSleepApiUpdates();
    }
    await _refresh();
  }

  Future<void> _toggleSleepDetection(bool enabled) async {
    final store = ref.read(tdayStoreProvider);
    store.updateAppSettings(
      store.appSettings.copyWith(sleepDetectionEnabled: enabled),
    );
    if (enabled) {
      if (_sleepStatus.activityRecognitionGranted) {
        await _bridge.registerSleepApiUpdates();
      }
      await ref
          .read(sleepDetectionServiceProvider)
          .refreshForDate(store: store, localDate: DateTime.now());
    } else {
      await _bridge.unregisterSleepApiUpdates();
    }
    await _refresh();
  }

  Future<void> _requestPostNotifications() async {
    final granted = await _bridge.requestPostNotificationsPermission();
    if (!granted) {
      await _bridge.openAppDetailsSettings();
    }
    await _refresh();
  }

  Future<void> _openListenerSettings() async {
    await _bridge.openNotificationListenerSettings();
    await _refresh();
  }

  Future<void> _openUsageAccessSettings() async {
    await _bridge.openUsageAccessSettings();
    await _refresh();
  }

  Future<void> _requestLocation() async {
    final fg = await _bridge.requestLocationPermission(backgroundOnly: false);
    if (fg) {
      await _bridge.requestLocationPermission(backgroundOnly: true);
      await _bridge.setLocationTrackingEnabled(true);
    }
    await _refresh();
  }

  Future<void> _toggleLocationTracking(bool enabled) async {
    if (enabled && !_status.foregroundLocationGranted) {
      await _requestLocation();
      return;
    }
    await _bridge.setLocationTrackingEnabled(enabled);
    await _refresh();
  }

  Future<void> _openRulesModal() async {
    final updated = await showPaymentNotificationRulesModal(
      context,
      bridge: _bridge,
      initialPrefs: _prefs,
    );
    if (updated != null && mounted) {
      setState(() => _prefs = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;

    final locationSubtitle = !_status.foregroundLocationGranted
        ? '100m 반경 15분 이상 체류 시 저전력으로 장소를 기록합니다.'
        : !_status.backgroundLocationGranted
        ? '포그라운드만 허용됨 · 백그라운드 수집을 위해 "항상 허용" 권장'
        : '백그라운드 저전력 체류 감지 활성 (100m · 15분+)';

    final enabledChannelCount = [
      _prefs.financeAppsEnabled,
      _prefs.smsEnabled,
      _prefs.kakaoAlimtalkEnabled,
    ].where((e) => e).length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.verified_user_outlined, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(child: Text('모바일 권한 및 자동 수집', style: tt.titleMedium)),
                IconButton(
                  tooltip: '권한 상태 새로고침',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s4),
            Text(
              '알림·위치 권한과 결제 알림 필터링 규칙을 관리합니다. 모든 수집 데이터는 기기 내에 안전하게 저장됩니다.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _status.postNotificationsGranted
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
                color: _status.postNotificationsGranted
                    ? tday.success
                    : cs.onSurfaceVariant,
              ),
              title: const Text('앱 알림 표시 권한'),
              subtitle: Text(
                _status.postNotificationsGranted
                    ? '허용됨 · Android 알림 설정이 활성화되었습니다.'
                    : '일정 리마인더 및 알림 설정 해제를 위해 허용이 필요합니다.',
              ),
              trailing: _status.postNotificationsGranted
                  ? _StatusPill(label: '허용됨', color: tday.success)
                  : FilledButton.tonal(
                      onPressed: _requestPostNotifications,
                      child: const Text('허용하기'),
                    ),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _status.notificationListenerEnabled
                    ? Icons.mark_chat_read_outlined
                    : Icons.speaker_notes_off_outlined,
                color: _status.notificationListenerEnabled
                    ? tday.success
                    : cs.onSurfaceVariant,
              ),
              title: const Text('결제 알림 접근 (NotificationListener)'),
              subtitle: Text(
                _status.notificationListenerEnabled
                    ? '허용됨 · 금융·SMS·알림톡 결제만 선별 수집합니다.'
                    : '제한된 설정 허용 후 알림 접근을 켜주세요.',
              ),
              trailing: _status.notificationListenerEnabled
                  ? _StatusPill(label: '허용됨', color: tday.success)
                  : FilledButton.tonal(
                      onPressed: _openListenerSettings,
                      child: const Text('설정 열기'),
                    ),
            ),
            const Divider(height: 1),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                Icons.location_on_outlined,
                color: _status.foregroundLocationGranted
                    ? tday.success
                    : cs.onSurfaceVariant,
              ),
              title: const Text('백그라운드 체류 위치 수집'),
              subtitle: Text(locationSubtitle),
              value:
                  _status.locationTrackingEnabled &&
                  _status.foregroundLocationGranted,
              onChanged: _toggleLocationTracking,
            ),
            if (!_status.backgroundLocationGranted)
              Padding(
                padding: const EdgeInsets.only(bottom: TdaySpace.s8),
                child: Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _requestLocation,
                      icon: const Icon(Icons.my_location_outlined, size: 18),
                      label: Text(
                        _status.foregroundLocationGranted
                            ? '백그라운드 항상 허용'
                            : '위치 권한 허용',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _bridge.openAppDetailsSettings,
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: const Text('앱 정보 열기'),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _status.batteryOptimizationIgnored
                    ? Icons.battery_saver_outlined
                    : Icons.battery_alert_outlined,
                color: _status.batteryOptimizationIgnored
                    ? tday.success
                    : cs.onSurfaceVariant,
              ),
              title: const Text('백그라운드 절전 제외 (One UI)'),
              subtitle: Text(
                _status.batteryOptimizationIgnored
                    ? '해제됨 · 삼성월렛 알림을 백그라운드에서 안정적으로 수신합니다.'
                    : '절전 상태면 삼성페이/월렛 결제 알림이 누락될 수 있습니다.',
              ),
              trailing: _status.batteryOptimizationIgnored
                  ? _StatusPill(label: '해제됨', color: tday.success)
                  : OutlinedButton(
                      onPressed: _bridge.openBatteryOptimizationSettings,
                      child: const Text('설정 열기'),
                    ),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.tune_outlined, color: cs.primary),
              title: const Text('결제 알림 수집 규칙 및 채널'),
              subtitle: Text(
                '활성 채널 $enabledChannelCount/3 · 개인 카톡 차단 · 3분 중복 제거',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _openRulesModal,
            ),
            const Divider(height: 1),
            Consumer(
              builder: (context, ref, _) {
                final store = ref.watch(tdayStoreProvider);
                final usageEnabled =
                    store.appSettings.mobileUsageTelemetryEnabled;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('mobile_usage_telemetry_toggle'),
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        Icons.query_stats_outlined,
                        color: usageEnabled ? cs.primary : cs.onSurfaceVariant,
                      ),
                      title: const Text('모바일 앱 사용·화면 기록 수집'),
                      subtitle: const Text(
                        '앱이 꺼져 있어도 OS 사용 기록·화면 켜짐/꺼짐·미디어 재생 제목을 안전하게 수집합니다.',
                      ),
                      value: usageEnabled,
                      onChanged: (v) => store.updateAppSettings(
                        store.appSettings.copyWith(
                          mobileUsageTelemetryEnabled: v,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: TdaySpace.s8),
                      child: Wrap(
                        spacing: TdaySpace.s8,
                        runSpacing: TdaySpace.s4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _StatusPill(
                            label: _status.usageAccessGranted ? '허용됨' : '권한 필요',
                            color: _status.usageAccessGranted
                                ? tday.success
                                : cs.onSurfaceVariant,
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('usage_access_settings_btn'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _openUsageAccessSettings,
                            icon: const Icon(Icons.apps_outlined, size: 16),
                            label: const Text('사용정보 접근 권한 허용'),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const Divider(height: 1),
            Consumer(
              builder: (context, ref, _) {
                final store = ref.watch(tdayStoreProvider);
                final sleepEnabled = store.appSettings.sleepDetectionEnabled;
                final heuristicEnabled =
                    store.appSettings.sleepHeuristicFallbackEnabled;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('sleep_detection_toggle'),
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        Icons.bedtime_outlined,
                        color: sleepEnabled ? cs.primary : cs.onSurfaceVariant,
                      ),
                      title: const Text('수면 자동 감지'),
                      subtitle: const Text(
                        '우선순위: Health Connect → Sleep API → 화면 꺼짐 자동 추정',
                      ),
                      value: sleepEnabled,
                      onChanged: _toggleSleepDetection,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: TdaySpace.s8),
                      child: Wrap(
                        spacing: TdaySpace.s8,
                        runSpacing: TdaySpace.s4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _StatusPill(
                            label: _sleepStatus.healthConnectReadSleepGranted
                                ? 'Health Connect 연결됨'
                                : 'Health Connect 미연결',
                            color: _sleepStatus.healthConnectReadSleepGranted
                                ? tday.success
                                : cs.onSurfaceVariant,
                          ),
                          _StatusPill(
                            label: _sleepStatus.activityRecognitionGranted
                                ? 'Sleep API 허용됨'
                                : 'Sleep API 미허용',
                            color: _sleepStatus.activityRecognitionGranted
                                ? tday.success
                                : cs.onSurfaceVariant,
                          ),
                          OutlinedButton(
                            key: const ValueKey(
                              'sleep_connect_permissions_btn',
                            ),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _requestSleepPermissions,
                            child: const Text('권한 연결'),
                          ),
                        ],
                      ),
                    ),
                    SwitchListTile(
                      key: const ValueKey('sleep_heuristic_fallback_toggle'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('휴리스틱 폴백'),
                      subtitle: const Text(
                        '센서/권한이 없을 때 야간 화면 꺼짐·충전 시간으로 추정합니다.',
                      ),
                      value: heuristicEnabled,
                      onChanged: sleepEnabled
                          ? (v) => store.updateAppSettings(
                              store.appSettings.copyWith(
                                sleepHeuristicFallbackEnabled: v,
                              ),
                            )
                          : null,
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s12,
        vertical: TdaySpace.s4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(TdayRadius.full),
      ),
      child: Text(
        label,
        style: tt.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Modal dialog for configuring the 4-stage payment notification rules & channels.
Future<NotificationCollectionPrefs?> showPaymentNotificationRulesModal(
  BuildContext context, {
  required CollectorPlatformBridge bridge,
  required NotificationCollectionPrefs initialPrefs,
}) {
  return showDialog<NotificationCollectionPrefs>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => _PaymentNotificationRulesDialog(
      bridge: bridge,
      initialPrefs: initialPrefs,
    ),
  );
}

class _PaymentNotificationRulesDialog extends StatefulWidget {
  const _PaymentNotificationRulesDialog({
    required this.bridge,
    required this.initialPrefs,
  });

  final CollectorPlatformBridge bridge;
  final NotificationCollectionPrefs initialPrefs;

  @override
  State<_PaymentNotificationRulesDialog> createState() =>
      _PaymentNotificationRulesDialogState();
}

class _PaymentNotificationRulesDialogState
    extends State<_PaymentNotificationRulesDialog> {
  late NotificationCollectionPrefs _prefs = widget.initialPrefs;
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    await widget.bridge.setNotificationFilterPrefs(_prefs);
    if (!mounted) return;
    Navigator.of(context).pop(_prefs);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return AlertDialog(
      title: const Text('결제 알림 수집 규칙'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1단계 · 허용 채널 선택',
                style: tt.titleSmall?.copyWith(color: cs.primary),
              ),
              const SizedBox(height: TdaySpace.s4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('금융 · 카드 · 페이 앱'),
                subtitle: const Text('삼성페이, 토스, 카카오페이, 주요 은행·카드 앱'),
                value: _prefs.financeAppsEnabled,
                onChanged: (v) => setState(
                  () => _prefs = _prefs.copyWith(financeAppsEnabled: v),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('문자(SMS) 금융 알림'),
                subtitle: const Text('[Web발신] 또는 카드·은행 승인 문자만 수집'),
                value: _prefs.smsEnabled,
                onChanged: (v) =>
                    setState(() => _prefs = _prefs.copyWith(smsEnabled: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('카카오톡 금융 공식 알림톡'),
                subtitle: const Text('개인 채팅·단톡방은 절대 수집하지 않습니다.'),
                value: _prefs.kakaoAlimtalkEnabled,
                onChanged: (v) => setState(
                  () => _prefs = _prefs.copyWith(kakaoAlimtalkEnabled: v),
                ),
              ),
              const Divider(height: TdaySpace.s24),
              Text(
                '2~4단계 · 자동 필터 및 중복 제거 규칙',
                style: tt.titleSmall?.copyWith(color: cs.primary),
              ),
              const SizedBox(height: TdaySpace.s8),
              const _RuleSummaryRow(
                step: '2',
                title: '광고 · 포인트 · 명세서 차단',
                description: '이벤트, 캐시백, 쿠폰, 명세서 도착 안내 알림을 제외합니다.',
              ),
              const SizedBox(height: TdaySpace.s8),
              const _RuleSummaryRow(
                step: '3',
                title: '지출(-), 입금·환불(+) 자동 구분',
                description: '잔액·누적 금액을 제외하고 실제 결제/출금과 입금/환불을 분류합니다.',
              ),
              const SizedBox(height: TdaySpace.s8),
              const _RuleSummaryRow(
                step: '4',
                title: '3분 이내 교차 앱 중복 제거',
                description: '삼성페이·카드앱·토스 등에서 동일 금액이 동시 수신되면 1건만 반영합니다.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('저장'),
        ),
      ],
    );
  }
}

class _RuleSummaryRow extends StatelessWidget {
  const _RuleSummaryRow({
    required this.step,
    required this.title,
    required this.description,
  });

  final String step;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: cs.primaryContainer,
          child: Text(
            step,
            style: tt.labelSmall?.copyWith(
              color: cs.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: TdaySpace.s8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: tt.labelLarge),
              Text(
                description,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
