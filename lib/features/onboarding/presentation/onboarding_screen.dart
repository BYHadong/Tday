import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/platform.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';

/// SCR-001: 3-step local-first onboarding, Android 13+ sideload permission
/// guidance, and optional PIN lock setup.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({
    super.key,
    this.collectorBridge,
    this.isDesktopOverride,
  });
  final CollectorPlatformBridge? collectorBridge;
  final bool? isDesktopOverride;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with WidgetsBindingObserver {
  TdayStore get _store => ref.read(tdayStoreProvider);

  int _step = 0;
  bool _notificationGranted = false;
  bool _postNotificationsGranted = false;
  bool _locationGranted = false;
  bool _backgroundLocationGranted = false;
  bool _sideloadAllowed = false;
  bool _pinEnabled = false;
  String _pinCode = '';
  String _pinConfirm = '';
  String? _pinError;

  late final CollectorPlatformBridge _bridge =
      widget.collectorBridge ??
      (defaultTargetPlatform == TargetPlatform.android
          ? MethodChannelCollectorBridge()
          : SimulatedCollectorBridge());

  bool get _isDesktop =>
      widget.isDesktopOverride ??
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshNotificationPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshNotificationPermission();
    }
  }

  Future<void> _refreshNotificationPermission() async {
    final status = await _bridge.getPermissionStatus();
    if (!mounted) return;
    setState(() {
      _notificationGranted = status.notificationListenerEnabled;
      _postNotificationsGranted = status.postNotificationsGranted;
      _locationGranted = status.foregroundLocationGranted;
      _backgroundLocationGranted = status.backgroundLocationGranted;
    });
  }

  void _completeOnboarding({required bool toPairing, bool fromSkip = false}) {
    if (!fromSkip && _pinEnabled) {
      final isDigits = RegExp(r'^\d{4,6}$').hasMatch(_pinCode);
      if (!isDigits) {
        setState(() => _pinError = 'PIN은 4~6자리 숫자로 입력해 주세요.');
        return;
      }
      if (_pinCode != _pinConfirm) {
        setState(() => _pinError = 'PIN 번호가 일치하지 않습니다.');
        return;
      }
    }
    final hasValidPin =
        !fromSkip &&
        _pinEnabled &&
        RegExp(r'^\d{4,6}$').hasMatch(_pinCode) &&
        _pinCode == _pinConfirm;
    // Onboarding can be reopened from settings; keep an existing PIN unless
    // the user set a new one here.
    final settings = _store.appSettings;
    _store.updateAppSettings(
      settings.copyWith(
        hasCompletedOnboarding: true,
        isAppLockEnabled: hasValidPin || settings.isAppLockEnabled,
        pinCodeHash: hasValidPin
            ? TdayCrypto.hashPin(_pinCode)
            : settings.pinCodeHash,
      ),
    );
    context.go(toPairing && !fromSkip ? TdayRoute.pairing : TdayRoute.home);
  }

  Future<void> _requestPostNotifications() async {
    await _bridge.requestPostNotificationsPermission();
    await _refreshNotificationPermission();
  }

  Future<void> _toggleLocationPermission(bool enable) async {
    if (enable) {
      final fg = await _bridge.requestLocationPermission(backgroundOnly: false);
      if (fg && !_backgroundLocationGranted) {
        await _bridge.requestLocationPermission(backgroundOnly: true);
      }
      await _bridge.setLocationTrackingEnabled(true);
    } else {
      await _bridge.setLocationTrackingEnabled(false);
    }
    await _refreshNotificationPermission();
  }

  Future<void> _openNotificationSettings() async {
    await _bridge.openNotificationListenerSettings();
    await _refreshNotificationPermission();
  }

  Future<void> _openAppDetails() async {
    final ok = await _bridge.openAppDetailsSettings();
    if (!mounted) return;
    setState(() => _sideloadAllowed = ok);
  }

  void _nextStep() {
    if (_step < 2) {
      setState(() => _step += 1);
    } else {
      _completeOnboarding(toPairing: false);
    }
  }

  void _prevStep() {
    if (_step > 0) {
      setState(() => _step -= 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final maxWidth = width >= 1024
        ? 640.0
        : (width >= 600 ? 520.0 : double.infinity);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${_step + 1}/3',
          style: Theme.of(context).textTheme.titleMedium?.tabular,
        ),
        leading: _step > 0
            ? IconButton(
                tooltip: '이전 단계',
                icon: const Icon(Icons.arrow_back),
                onPressed: _prevStep,
              )
            : null,
        actions: [
          TextButton(
            onPressed: () =>
                _completeOnboarding(toPairing: false, fromSkip: true),
            child: const Text('건너뛰기'),
          ),
        ],
      ),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        emptyTitle: '온보딩 정보가 없습니다',
        emptySubtitle: '잠시 후 다시 시도해주세요.',
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(
                padding: const EdgeInsets.all(TdaySpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(value: (_step + 1) / 3),
                    const SizedBox(height: TdaySpace.s24),
                    Expanded(
                      child: SingleChildScrollView(
                        child: switch (_step) {
                          0 => const _LocalFirstStep(),
                          1 =>
                            _isDesktop
                                ? const _DesktopSetupStep()
                                : _PermissionStep(
                                    notificationGranted: _notificationGranted,
                                    postNotificationsGranted:
                                        _postNotificationsGranted,
                                    locationGranted: _locationGranted,
                                    backgroundLocationGranted:
                                        _backgroundLocationGranted,
                                    sideloadAllowed: _sideloadAllowed,
                                    onOpenNotificationSettings:
                                        _openNotificationSettings,
                                    onRequestPostNotifications:
                                        _requestPostNotifications,
                                    onOpenAppDetails: _openAppDetails,
                                    onToggleNotification: (v) async {
                                      if (v) {
                                        await _requestPostNotifications();
                                        if (!_notificationGranted) {
                                          await _openNotificationSettings();
                                        }
                                      }
                                    },
                                    onToggleLocation: _toggleLocationPermission,
                                    onToggleSideload: (v) =>
                                        setState(() => _sideloadAllowed = v),
                                  ),
                          _ => _PinSetupStep(
                            pinEnabled: _pinEnabled,
                            pinError: _pinError,
                            onTogglePin: (v) => setState(() {
                              _pinEnabled = v;
                              _pinError = null;
                            }),
                            onPinChanged: (v) => setState(() {
                              _pinCode = v;
                              _pinError = null;
                            }),
                            onPinConfirmChanged: (v) => setState(() {
                              _pinConfirm = v;
                              _pinError = null;
                            }),
                          ),
                        },
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    _OnboardingFooter(
                      step: _step,
                      onNext: _nextStep,
                      onGoToPairing: () => _completeOnboarding(toPairing: true),
                      onGoToTimeline: () =>
                          _completeOnboarding(toPairing: false),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LocalFirstStep extends StatelessWidget {
  const _LocalFirstStep();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s24),
            child: Column(
              children: [
                Icon(
                  Icons.phonelink_lock,
                  size: 64,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(height: TdaySpace.s12),
                Text(
                  '폰 ↔ PC 로컬 LAN 동기화',
                  style: text.titleMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TdaySpace.s24),
        Text('내 폰과 PC에만 저장되는\n완전 로컬 라이프로그 비서', style: text.headlineSmall),
        const SizedBox(height: TdaySpace.s16),
        const _BulletRow(
          icon: Icons.shield_outlined,
          text: '외부 서버 전송 0% — 모든 데이터는 기기 내부에만 보관',
        ),
        const SizedBox(height: TdaySpace.s8),
        const _BulletRow(
          icon: Icons.auto_awesome_outlined,
          text: '월 구독료 없는 PC 로컬 AI 일과·지출 정리',
        ),
        const SizedBox(height: TdaySpace.s8),
        const _BulletRow(
          icon: Icons.wifi_tethering,
          text: '같은 Wi-Fi에서 TLS 암호화 LAN 직접 동기화',
        ),
      ],
    );
  }
}

class _PermissionStep extends StatelessWidget {
  const _PermissionStep({
    required this.notificationGranted,
    required this.postNotificationsGranted,
    required this.locationGranted,
    required this.backgroundLocationGranted,
    required this.sideloadAllowed,
    required this.onOpenNotificationSettings,
    required this.onRequestPostNotifications,
    required this.onOpenAppDetails,
    required this.onToggleNotification,
    required this.onToggleLocation,
    required this.onToggleSideload,
  });

  final bool notificationGranted;
  final bool postNotificationsGranted;
  final bool locationGranted;
  final bool backgroundLocationGranted;
  final bool sideloadAllowed;
  final VoidCallback onOpenNotificationSettings;
  final VoidCallback onRequestPostNotifications;
  final VoidCallback onOpenAppDetails;
  final ValueChanged<bool> onToggleNotification;
  final ValueChanged<bool> onToggleLocation;
  final ValueChanged<bool> onToggleSideload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('알림 및 위치 권한 안내', style: text.headlineSmall),
        const SizedBox(height: TdaySpace.s8),
        Text(
          '결제 알림 자동 파싱과 체류 장소 기록을 위해 권한이 필요합니다. 거부 시에도 수동 입력 모드로 사용할 수 있습니다.',
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: TdaySpace.s16),
        SwitchListTile(
          value: postNotificationsGranted,
          onChanged: (v) {
            if (v) onRequestPostNotifications();
          },
          title: const Text('앱 알림 표시 권한 (Android 13+)'),
          subtitle: const Text('일정 리마인더 및 기기 알림 설정을 활성화합니다.'),
        ),
        SwitchListTile(
          value: notificationGranted,
          onChanged: onToggleNotification,
          title: const Text('알림 접근 권한 (NotificationListener)'),
          subtitle: const Text('금융·카드·페이·SMS·금융 알림톡만 선별 수집합니다.'),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: onOpenNotificationSettings,
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('알림 접근 설정'),
          ),
        ),
        SwitchListTile(
          value: locationGranted,
          onChanged: onToggleLocation,
          title: const Text('저전력 백그라운드 위치 권한'),
          subtitle: Text(
            backgroundLocationGranted
                ? '항상 허용됨 · 100m 반경 15분+ 체류 장소를 자동 기록합니다.'
                : '100m 반경 15분 이상 체류 시 장소를 자동 기록합니다.',
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        Card(
          color: scheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Android 13+ 사이드로드 설치 시 필수 단계',
                  style: text.titleSmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                Text(
                  'APK로 직접 설치한 경우 알림 접근이 차단될 수 있습니다.\n'
                  '설정 → 앱 → Tday → 앱 정보 → 우측 상단(⋮) → 제한된 설정 허용을 켜주세요.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                OutlinedButton.icon(
                  onPressed: onOpenAppDetails,
                  icon: const Icon(Icons.settings_applications_outlined),
                  label: const Text('앱 정보 - 제한된 설정 허용'),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: sideloadAllowed,
                  onChanged: (v) => onToggleSideload(v ?? false),
                  title: const Text('제한된 설정 허용 완료'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DesktopSetupStep extends StatelessWidget {
  const _DesktopSetupStep();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('데스크톱 로컬 허브 설정', style: text.headlineSmall),
        const SizedBox(height: TdaySpace.s8),
        const Text('PC 허브는 모바일 기기의 데이터를 로컬 네트워크로 수신하고 암호화 보관소와 로컬 AI를 실행합니다.'),
        const SizedBox(height: TdaySpace.s16),
        const _BulletRow(
          icon: Icons.folder_special_outlined,
          text: 'PC 암호화 보관소(SQLite) 및 로컬 백업 경로 자동 구성',
        ),
        const SizedBox(height: TdaySpace.s8),
        const _BulletRow(
          icon: Icons.memory_outlined,
          text: 'Ollama 로컬 LLM 연동 준비 (설정에서 모델 선택 가능)',
        ),
        const SizedBox(height: TdaySpace.s8),
        const _BulletRow(
          icon: Icons.qr_code_2_outlined,
          text: '모바일 앱에서 QR 스캔으로 즉시 LAN 동기화 연결',
        ),
      ],
    );
  }
}

class _PinSetupStep extends StatelessWidget {
  const _PinSetupStep({
    required this.pinEnabled,
    required this.pinError,
    required this.onTogglePin,
    required this.onPinChanged,
    required this.onPinConfirmChanged,
  });

  final bool pinEnabled;
  final String? pinError;
  final ValueChanged<bool> onTogglePin;
  final ValueChanged<String> onPinChanged;
  final ValueChanged<String> onPinConfirmChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('앱 잠금 설정 (선택)', style: text.headlineSmall),
        const SizedBox(height: TdaySpace.s8),
        const Text('로컬 데이터베이스 보호를 위해 4~6자리 PIN 잠금을 설정할 수 있습니다.'),
        const SizedBox(height: TdaySpace.s16),
        SwitchListTile(
          value: pinEnabled,
          onChanged: onTogglePin,
          title: const Text('PIN 잠금 사용'),
          subtitle: const Text('앱 실행 시 4~6자리 PIN을 확인합니다.'),
        ),
        if (pinEnabled) ...[
          const SizedBox(height: TdaySpace.s12),
          TextField(
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 6,
            obscureText: true,
            style: text.titleMedium?.tabular,
            decoration: const InputDecoration(
              labelText: '4~6자리 PIN 입력',
              border: OutlineInputBorder(),
            ),
            onChanged: onPinChanged,
          ),
          const SizedBox(height: TdaySpace.s12),
          TextField(
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 6,
            obscureText: true,
            style: text.titleMedium?.tabular,
            decoration: InputDecoration(
              labelText: 'PIN 확인',
              errorText: pinError,
              border: const OutlineInputBorder(),
            ),
            onChanged: onPinConfirmChanged,
          ),
        ],
      ],
    );
  }
}

class _OnboardingFooter extends StatelessWidget {
  const _OnboardingFooter({
    required this.step,
    required this.onNext,
    this.onGoToPairing,
    this.onGoToTimeline,
  });

  final int step;
  final VoidCallback onNext;
  final VoidCallback? onGoToPairing;
  final VoidCallback? onGoToTimeline;

  @override
  Widget build(BuildContext context) {
    if (step < 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(onPressed: onNext, child: const Text('다음')),
          const SizedBox(height: TdaySpace.s8),
          TextButton(
            onPressed: onGoToTimeline,
            child: const Text('나중에 PC 연결하기'),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: onGoToPairing,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('PC 연결하기'),
        ),
        const SizedBox(height: TdaySpace.s8),
        OutlinedButton(onPressed: onGoToTimeline, child: const Text('바로 시작하기')),
      ],
    );
  }
}

class _BulletRow extends StatelessWidget {
  const _BulletRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: TdaySpace.s12),
        Expanded(child: Text(text)),
      ],
    );
  }
}
