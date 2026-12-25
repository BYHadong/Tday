import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../core/platform/secret_store.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../settings/data/llm_runtime_controller.dart';
import '../data/integration_settings.dart';
import 'brand_service_icons.dart';
import 'integrations_app_detail_view.dart';

/// SCR-013 계정 연동 & 클라우드 백업 통합 허브.
class IntegrationsScreen extends ConsumerStatefulWidget {
  const IntegrationsScreen({super.key});

  @override
  ConsumerState<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends ConsumerState<IntegrationsScreen> {
  OAuthAccount? _googleAccount;
  OAuthAccount? _microsoftAccount;
  bool _googleBusy = false;
  bool _microsoftBusy = false;
  String? _googleError;
  String? _microsoftError;

  final _googleDesktopIdCtrl = TextEditingController();
  final _googleDesktopSecretCtrl = TextEditingController();
  final _googleServerIdCtrl = TextEditingController();
  final _msClientIdCtrl = TextEditingController();
  bool _secretObscured = true;
  bool _advancedLoaded = false;
  bool _advancedExpanded = false;
  IntegrationAppId? _selectedApp;

  StreamSubscription<OAuthAccount?>? _googleSub;
  StreamSubscription<OAuthAccount?>? _msSub;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
    _loadAdvancedFields();
  }

  Future<void> _loadAccounts() async {
    final google = ref.read(googleOAuthSessionProvider);
    final ms = ref.read(microsoftOAuthSessionProvider);
    _googleSub = google.accountChanges.listen((acc) {
      if (mounted) setState(() => _googleAccount = acc);
    });
    _msSub = ms.accountChanges.listen((acc) {
      if (mounted) setState(() => _microsoftAccount = acc);
    });
    final gAcc = await google.currentAccount();
    final mAcc = await ms.currentAccount();
    await ref.read(integrationSettingsProvider.notifier).ensureLoaded();
    if (mounted) {
      setState(() {
        _googleAccount = gAcc;
        _microsoftAccount = mAcc;
      });
    }
  }

  Future<void> _loadAdvancedFields() async {
    if (_advancedLoaded) return;
    _advancedLoaded = true;
    final settings = await ref
        .read(integrationSettingsProvider.notifier)
        .ensureLoaded();
    if (!mounted) return;
    _googleDesktopIdCtrl.text = settings.googleDesktopClientIdOverride ?? '';
    _googleServerIdCtrl.text = settings.googleServerClientIdOverride ?? '';
    _msClientIdCtrl.text = settings.msClientIdOverride ?? '';
    final secret = await ref
        .read(secretStoreProvider)
        .read(SecretKeys.googleDesktopClientSecret);
    if (mounted && secret != null) {
      _googleDesktopSecretCtrl.text = secret;
    }
  }

  @override
  void dispose() {
    _googleSub?.cancel();
    _msSub?.cancel();
    _googleDesktopIdCtrl.dispose();
    _googleDesktopSecretCtrl.dispose();
    _googleServerIdCtrl.dispose();
    _msClientIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _grantGoogleServiceScopes(Set<String> scopes) async {
    setState(() {
      _googleBusy = true;
      _googleError = null;
    });
    try {
      final account = await ref
          .read(googleOAuthSessionProvider)
          .signIn(scopes: scopes);
      if (!mounted) return;
      setState(() => _googleAccount = account);
      final settings = await ref
          .read(integrationSettingsProvider.notifier)
          .ensureLoaded();
      if (settings.googleCalendarEnabled || settings.googleTasksEnabled) {
        unawaited(
          ref
              .read(googleSyncControllerProvider.notifier)
              .syncAll(
                calendarEnabled: settings.googleCalendarEnabled,
                tasksEnabled: settings.googleTasksEnabled,
              ),
        );
      }
    } on OAuthException catch (e) {
      if (mounted && !e.cancelled) {
        setState(() => _googleError = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _googleError = '권한 승인 실패: $e');
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  Future<void> _connectMicrosoft() async {
    setState(() {
      _microsoftBusy = true;
      _microsoftError = null;
    });
    try {
      final settings = await ref
          .read(integrationSettingsProvider.notifier)
          .ensureLoaded();
      final scopes = <String>{
        ...OAuthScopes.msBase,
        if (settings.oneDriveBackupEnabled) ...OAuthScopes.oneDrive,
      };
      final account = await ref
          .read(microsoftOAuthSessionProvider)
          .signIn(scopes: scopes);
      if (mounted) setState(() => _microsoftAccount = account);
    } on OAuthException catch (e) {
      if (mounted && !e.cancelled) {
        setState(() => _microsoftError = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _microsoftError = '연결 실패: $e');
    } finally {
      if (mounted) setState(() => _microsoftBusy = false);
    }
  }

  Future<void> _disconnectMicrosoft() async {
    setState(() {
      _microsoftBusy = true;
      _microsoftError = null;
    });
    try {
      await ref.read(microsoftOAuthSessionProvider).signOut();
      await ref
          .read(integrationSettingsProvider.notifier)
          .clearMicrosoftServices();
      await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .setTargetEnabled(
            CloudBackupTargetId.oneDrive,
            false,
            syncSettings: false,
          );
      if (mounted) setState(() => _microsoftAccount = null);
    } finally {
      if (mounted) setState(() => _microsoftBusy = false);
    }
  }

  Future<void> _toggleService({
    required bool nextValue,
    required OAuthProviderId provider,
    required Set<String> requiredScopes,
    required String title,
    required String consentBody,
    required Future<void> Function(bool) onApply,
  }) async {
    if (!nextValue) {
      await onApply(false);
      return;
    }
    final agreed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$title 사용 동의'),
        content: Text(consentBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('동의 및 활성화'),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;

    final session = provider == OAuthProviderId.google
        ? ref.read(googleOAuthSessionProvider)
        : ref.read(microsoftOAuthSessionProvider);
    final acc = await session.currentAccount();
    if (acc == null ||
        !OAuthScopes.hasAllScopes(acc.grantedScopes, requiredScopes)) {
      setState(() {
        if (provider == OAuthProviderId.google) {
          _googleBusy = true;
          _googleError = null;
        } else {
          _microsoftBusy = true;
          _microsoftError = null;
        }
      });
      try {
        final signedIn = await session.signIn(scopes: requiredScopes);
        if (!mounted) return;
        setState(() {
          if (provider == OAuthProviderId.google) {
            _googleAccount = signedIn;
          } else {
            _microsoftAccount = signedIn;
          }
        });
      } on OAuthException catch (e) {
        if (!mounted) return;
        if (!e.cancelled) {
          setState(() {
            if (provider == OAuthProviderId.google) {
              _googleError = e.message;
            } else {
              _microsoftError = e.message;
            }
          });
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
        return;
      } catch (e) {
        if (!mounted) return;
        final msg = '연결 실패: $e';
        setState(() {
          if (provider == OAuthProviderId.google) {
            _googleError = msg;
          } else {
            _microsoftError = msg;
          }
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
        return;
      } finally {
        if (mounted) {
          setState(() {
            _googleBusy = false;
            _microsoftBusy = false;
          });
        }
      }
    }

    await onApply(true);
  }

  Future<void> _toggleByok(bool enable) async {
    final store = ref.read(tdayStoreProvider);
    if (!enable) {
      store.updateLlmConfig(
        store.llmConfig.copyWith(isLocalOnly: true, provider: 'local'),
      );
      return;
    }
    final consented = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('BYOK 클라우드 AI 사용 동의'),
        content: const Text(
          '외부 LLM API 사용 시 입력한 일정·메모 요약이 선택한 API 제공자로 전송됩니다. 계속할까요?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('동의 및 활성화'),
          ),
        ],
      ),
    );
    if (consented != true || !mounted) return;
    store.updateLlmConfig(
      store.llmConfig.copyWith(
        isLocalOnly: false,
        provider: 'byok',
        cloudConsentAtUtc: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> _handleAppToggle(IntegrationAppId appId, bool nextValue) async {
    final notifier = ref.read(integrationSettingsProvider.notifier);
    final settings = ref.read(integrationSettingsProvider);
    switch (appId) {
      case IntegrationAppId.googleDrive:
        await _toggleService(
          nextValue: nextValue,
          provider: OAuthProviderId.google,
          requiredScopes: OAuthScopes.googleDrive,
          title: 'Google Drive 백업',
          consentBody: '암호화된 로컬 백업(.tdayenc) 파일만 Google Drive의 "Tday/backups" 폴더로 전송됩니다.',
          onApply: (enabled) async {
            await ref
                .read(cloudBackupSchedulerProvider.notifier)
                .setTargetEnabled(
                  CloudBackupTargetId.googleDrive,
                  enabled,
                  syncSettings: false,
                );
            await notifier.setGoogleDriveBackupEnabled(enabled);
            if (enabled) {
              unawaited(
                ref.read(googleDriveLiveSyncProvider.notifier).syncNow(),
              );
            }
          },
        );
      case IntegrationAppId.googleCalendar:
        await _toggleService(
          nextValue: nextValue,
          provider: OAuthProviderId.google,
          requiredScopes: OAuthScopes.googleCalendar,
          title: 'Google 캘린더',
          consentBody: 'Tday의 일정(제목, 시간, 장소, 메모)이 Google 캘린더 API로 전송·동기화됩니다.',
          onApply: (enabled) async {
            await notifier.setGoogleCalendarEnabled(enabled);
            if (enabled) {
              unawaited(
                ref
                    .read(googleSyncControllerProvider.notifier)
                    .syncAll(
                      calendarEnabled: true,
                      tasksEnabled: settings.googleTasksEnabled,
                    ),
              );
            }
          },
        );
      case IntegrationAppId.googleTasks:
        await _toggleService(
          nextValue: nextValue,
          provider: OAuthProviderId.google,
          requiredScopes: OAuthScopes.googleTasks,
          title: 'Google Tasks',
          consentBody:
              'Tday의 할 일(제목, 마감일, 완료 여부, 메모)이 Google Tasks API로 전송·동기화됩니다.',
          onApply: (enabled) async {
            await notifier.setGoogleTasksEnabled(enabled);
            if (enabled) {
              unawaited(
                ref
                    .read(googleSyncControllerProvider.notifier)
                    .syncAll(
                      calendarEnabled: settings.googleCalendarEnabled,
                      tasksEnabled: true,
                    ),
              );
            }
          },
        );
      case IntegrationAppId.gmail:
        await _toggleService(
          nextValue: nextValue,
          provider: OAuthProviderId.google,
          requiredScopes: OAuthScopes.gmailReadonly,
          title: 'Gmail 일정 추천',
          consentBody:
              '최근 14일 이내 메일의 메타데이터와 요약(snippet)을 읽기 전용으로 조회해 일정 후보를 추출합니다.',
          onApply: notifier.setGmailSuggestionsEnabled,
        );
      case IntegrationAppId.oneDrive:
        await _toggleService(
          nextValue: nextValue,
          provider: OAuthProviderId.microsoft,
          requiredScopes: OAuthScopes.oneDrive,
          title: 'OneDrive 백업',
          consentBody: '암호화된 로컬 백업(.tdayenc) 파일만 OneDrive 앱 전용 폴더로 전송됩니다.',
          onApply: (enabled) async {
            await ref
                .read(cloudBackupSchedulerProvider.notifier)
                .setTargetEnabled(
                  CloudBackupTargetId.oneDrive,
                  enabled,
                  syncSettings: false,
                );
            await notifier.setOneDriveBackupEnabled(enabled);
          },
        );
      case IntegrationAppId.microsoftTodo:
        if (nextValue) {
          await _connectMicrosoft();
        } else {
          await _disconnectMicrosoft();
        }
      case IntegrationAppId.geminiApi:
        await _toggleByok(nextValue);
      case IntegrationAppId.localAi:
        if (mounted) {
          setState(() => _selectedApp = IntegrationAppId.localAi);
        }
        final runtime = ref.read(llmRuntimeProvider.notifier);
        runtime.refresh();
        runtime.detectHardware();
    }
  }

  Future<void> _handleAppDelete(IntegrationAppId appId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('연동 삭제'),
        content: const Text('이 앱 연동을 비활성화하고 저장된 인증·연동 상태를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final notifier = ref.read(integrationSettingsProvider.notifier);
    switch (appId) {
      case IntegrationAppId.googleDrive:
        await ref
            .read(cloudBackupSchedulerProvider.notifier)
            .setTargetEnabled(
              CloudBackupTargetId.googleDrive,
              false,
              syncSettings: false,
            );
        await notifier.setGoogleDriveBackupEnabled(false);
        await _signOutGoogleIfAllDisabled();
      case IntegrationAppId.googleCalendar:
        await notifier.setGoogleCalendarEnabled(false);
        await _signOutGoogleIfAllDisabled();
      case IntegrationAppId.googleTasks:
        await notifier.setGoogleTasksEnabled(false);
        await _signOutGoogleIfAllDisabled();
      case IntegrationAppId.gmail:
        await notifier.setGmailSuggestionsEnabled(false);
        await _signOutGoogleIfAllDisabled();
      case IntegrationAppId.oneDrive:
      case IntegrationAppId.microsoftTodo:
        await _disconnectMicrosoft();
      case IntegrationAppId.geminiApi:
        final store = ref.read(tdayStoreProvider);
        store.updateLlmConfig(
          store.llmConfig.copyWith(isLocalOnly: true, provider: 'local'),
        );
        await ref.read(secretStoreProvider).deleteAll();
      case IntegrationAppId.localAi:
        break;
    }

    if (mounted) {
      setState(() => _selectedApp = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('연동이 삭제되었습니다.')));
    }
  }

  Future<void> _signOutGoogleIfAllDisabled() async {
    final s = ref.read(integrationSettingsProvider);
    if (!s.googleCalendarEnabled &&
        !s.googleTasksEnabled &&
        !s.googleDriveBackupEnabled &&
        !s.gmailSuggestionsEnabled) {
      await ref.read(googleOAuthSessionProvider).signOut();
      if (mounted) setState(() => _googleAccount = null);
    }
  }

  Future<void> _saveAdvancedConfig() async {
    final desktopId = _googleDesktopIdCtrl.text.trim();
    final desktopSecret = _googleDesktopSecretCtrl.text.trim();
    final serverId = _googleServerIdCtrl.text.trim();
    final msId = _msClientIdCtrl.text.trim();

    await ref
        .read(integrationSettingsProvider.notifier)
        .setClientIdOverrides(
          googleDesktopClientId: desktopId,
          googleServerClientId: serverId,
          msClientId: msId,
        );
    final secrets = ref.read(secretStoreProvider);
    if (desktopSecret.isEmpty) {
      await secrets.delete(SecretKeys.googleDesktopClientSecret);
    } else {
      await secrets.write(SecretKeys.googleDesktopClientSecret, desktopSecret);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('OAuth 클라이언트 설정을 저장했습니다.')));
  }

  Future<void> _resetAdvancedConfig() async {
    _googleDesktopIdCtrl.clear();
    _googleDesktopSecretCtrl.clear();
    _googleServerIdCtrl.clear();
    _msClientIdCtrl.clear();
    await ref.read(integrationSettingsProvider.notifier).setClientIdOverrides();
    await ref
        .read(secretStoreProvider)
        .delete(SecretKeys.googleDesktopClientSecret);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('기본 OAuth 설정으로 초기화했습니다.')));
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(integrationSettingsProvider);
    final store = ref.watch(tdayStoreProvider);
    final isWide = MediaQuery.sizeOf(context).width >= 1024;
    final hideAppBar = TdayDesktopShellScope.isActive(context) && isWide;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final activeSelectedApp =
        !isWide &&
            (_selectedApp == IntegrationAppId.geminiApi ||
                _selectedApp == IntegrationAppId.localAi)
        ? null
        : _selectedApp;

    return PopScope(
      canPop: activeSelectedApp == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && activeSelectedApp != null) {
          setState(() => _selectedApp = null);
        }
      },
      child: Scaffold(
        appBar: hideAppBar ? null : AppBar(title: const Text('계정 연동')),
        body: TdayStateView(
          mode: ref.watch(uiStateModeProvider),
          child: AnimatedSwitcher(
            duration: disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOutCubic,
            child: activeSelectedApp != null
                ? IntegrationAppDetailView(
                    key: ValueKey('detail_${activeSelectedApp.name}'),
                    appId: activeSelectedApp,
                    googleAccount: _googleAccount,
                    microsoftAccount: _microsoftAccount,
                    settings: settings,
                    isBusy: _googleBusy || _microsoftBusy,
                    onBack: () => setState(() => _selectedApp = null),
                    onToggleEnabled: (v) =>
                        _handleAppToggle(activeSelectedApp, v),
                    onDeleteApp: () => _handleAppDelete(activeSelectedApp),
                    onGrantMissingScopes: _grantGoogleServiceScopes,
                    onToggleByok: _toggleByok,
                  )
                : _buildHubBody(
                    context,
                    isWide: isWide,
                    settings: settings,
                    store: store,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildHubBody(
    BuildContext context, {
    required bool isWide,
    required IntegrationSettings settings,
    required TdayStore store,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final isGoogleConnected = _googleAccount != null;
    final isMsConnected = _microsoftAccount != null;

    final calMissingScope =
        settings.googleCalendarEnabled &&
        isGoogleConnected &&
        !OAuthScopes.hasAllScopes(
          _googleAccount!.grantedScopes,
          OAuthScopes.googleCalendarEvents,
        );
    final tasksMissingScope =
        settings.googleTasksEnabled &&
        isGoogleConnected &&
        !OAuthScopes.hasAllScopes(
          _googleAccount!.grantedScopes,
          OAuthScopes.googleTasks,
        );
    final driveMissingScope =
        settings.googleDriveBackupEnabled &&
        isGoogleConnected &&
        !OAuthScopes.hasAllScopes(
          _googleAccount!.grantedScopes,
          OAuthScopes.googleDrive,
        );
    final gmailMissingScope =
        settings.gmailSuggestionsEnabled &&
        isGoogleConnected &&
        !OAuthScopes.hasAllScopes(
          _googleAccount!.grantedScopes,
          OAuthScopes.gmailReadonly,
        );

    final googleTiles = [
      _ServiceHubTile(
        appId: IntegrationAppId.googleDrive,
        brandKind: BrandServiceKind.googleDrive,
        title: 'Google Drive',
        subtitle: '암호화 백업(.tdayenc) 자동 저장 및 복원',
        isEnabled: settings.googleDriveBackupEnabled,
        statusLabel: settings.googleDriveBackupEnabled
            ? (!isGoogleConnected
                  ? 'PC 연동 · 로그인'
                  : (driveMissingScope ? '권한 필요' : '연결됨'))
            : null,
        statusIsError: isGoogleConnected && driveMissingScope,
        onTap: () =>
            setState(() => _selectedApp = IntegrationAppId.googleDrive),
        onToggle: (v) => _handleAppToggle(IntegrationAppId.googleDrive, v),
        onDelete: () => _handleAppDelete(IntegrationAppId.googleDrive),
      ),
      _ServiceHubTile(
        appId: IntegrationAppId.googleCalendar,
        brandKind: BrandServiceKind.googleCalendar,
        title: 'Google Calendar',
        subtitle: '일정 양방향 동기화 및 프로필별 색상 구분',
        isEnabled: settings.googleCalendarEnabled,
        statusLabel: settings.googleCalendarEnabled
            ? (!isGoogleConnected
                  ? 'PC 연동 · 로그인'
                  : (calMissingScope ? '권한 필요' : '연결됨'))
            : null,
        statusIsError: isGoogleConnected && calMissingScope,
        onTap: () =>
            setState(() => _selectedApp = IntegrationAppId.googleCalendar),
        onToggle: (v) => _handleAppToggle(IntegrationAppId.googleCalendar, v),
        onDelete: () => _handleAppDelete(IntegrationAppId.googleCalendar),
      ),
      _ServiceHubTile(
        appId: IntegrationAppId.googleTasks,
        brandKind: BrandServiceKind.googleTasks,
        title: 'Google Tasks',
        subtitle: '할 일 목록 실시간 양방향 동기화',
        isEnabled: settings.googleTasksEnabled,
        statusLabel: settings.googleTasksEnabled
            ? (!isGoogleConnected
                  ? 'PC 연동 · 로그인'
                  : (tasksMissingScope ? '권한 필요' : '연결됨'))
            : null,
        statusIsError: isGoogleConnected && tasksMissingScope,
        onTap: () =>
            setState(() => _selectedApp = IntegrationAppId.googleTasks),
        onToggle: (v) => _handleAppToggle(IntegrationAppId.googleTasks, v),
        onDelete: () => _handleAppDelete(IntegrationAppId.googleTasks),
      ),
      _ServiceHubTile(
        appId: IntegrationAppId.gmail,
        brandKind: BrandServiceKind.gmail,
        title: 'Gmail',
        subtitle: '최근 메일에서 일정 후보 자동 추출 (읽기 전용)',
        isEnabled: settings.gmailSuggestionsEnabled,
        statusLabel: settings.gmailSuggestionsEnabled
            ? (!isGoogleConnected
                  ? 'PC 연동 · 로그인'
                  : (gmailMissingScope ? '권한 필요' : '연결됨'))
            : null,
        statusIsError: isGoogleConnected && gmailMissingScope,
        onTap: () => setState(() => _selectedApp = IntegrationAppId.gmail),
        onToggle: (v) => _handleAppToggle(IntegrationAppId.gmail, v),
        onDelete: () => _handleAppDelete(IntegrationAppId.gmail),
      ),
    ];

    final cloudAiTiles = [
      _ServiceHubTile(
        appId: IntegrationAppId.oneDrive,
        brandKind: BrandServiceKind.oneDrive,
        title: 'Microsoft OneDrive',
        subtitle: isMsConnected
            ? '${_microsoftAccount!.email} · OneDrive 암호화 백업'
            : 'OneDrive 클라우드 암호화 백업 연결',
        isEnabled: settings.oneDriveBackupEnabled,
        statusLabel: settings.oneDriveBackupEnabled ? '연결됨' : null,
        onTap: () => setState(() => _selectedApp = IntegrationAppId.oneDrive),
        onToggle: (v) => _handleAppToggle(IntegrationAppId.oneDrive, v),
        onDelete: () => _handleAppDelete(IntegrationAppId.oneDrive),
      ),
      _ServiceHubTile(
        appId: IntegrationAppId.microsoftTodo,
        brandKind: BrandServiceKind.microsoftTodo,
        title: 'Microsoft To Do',
        subtitle: isMsConnected
            ? '${_microsoftAccount!.email} · 연결됨'
            : 'Microsoft 계정 할 일 동기화 (선택)',
        isEnabled: isMsConnected,
        statusLabel: isMsConnected ? '연결됨' : null,
        onTap: () =>
            setState(() => _selectedApp = IntegrationAppId.microsoftTodo),
        onToggle: (v) => _handleAppToggle(IntegrationAppId.microsoftTodo, v),
        onDelete: () => _handleAppDelete(IntegrationAppId.microsoftTodo),
      ),
      if (isWide) ...[
        _ServiceHubTile(
          appId: IntegrationAppId.geminiApi,
          brandKind: BrandServiceKind.gemini,
          title: 'Gemini API',
          subtitle: 'BYOK 클라우드 AI 추론 및 일정/지출 파싱',
          isEnabled: !store.llmConfig.isLocalOnly,
          statusLabel: !store.llmConfig.isLocalOnly ? '연결됨' : null,
          onTap: () =>
              setState(() => _selectedApp = IntegrationAppId.geminiApi),
          onToggle: (v) => _handleAppToggle(IntegrationAppId.geminiApi, v),
          onDelete: () => _handleAppDelete(IntegrationAppId.geminiApi),
        ),
        _ServiceHubTile(
          appId: IntegrationAppId.localAi,
          brandKind: BrandServiceKind.localAi,
          title: 'Local AI Engine',
          subtitle: 'Qwen2.5 / Gemma4 온디바이스 100% 로컬 추론',
          isEnabled:
              ref.watch(llmRuntimeProvider).connection ==
              OllamaConnection.connected,
          statusLabel: switch (ref.watch(llmRuntimeProvider).connection) {
            OllamaConnection.connected => '연결됨',
            OllamaConnection.checking => '확인 중',
            OllamaConnection.notRunning => '로컬 준비',
          },
          statusBgColor:
              ref.watch(llmRuntimeProvider).connection ==
                  OllamaConnection.connected
              ? tday.mint
              : null,
          statusFgColor:
              ref.watch(llmRuntimeProvider).connection ==
                  OllamaConnection.connected
              ? tday.onPastel
              : null,
          onTap: () {
            setState(() => _selectedApp = IntegrationAppId.localAi);
            final runtime = ref.read(llmRuntimeProvider.notifier);
            runtime.refresh();
            runtime.detectHardware();
          },
          onToggle: (v) => _handleAppToggle(IntegrationAppId.localAi, v),
          onDelete: () => _handleAppDelete(IntegrationAppId.localAi),
        ),
      ],
    ];

    return Align(
      key: const ValueKey('integrations_hub_view'),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isWide ? 1080 : double.infinity),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            isWide ? TdaySpace.s24 : TdaySpace.s16,
            TdaySpace.s24,
            isWide ? TdaySpace.s24 : TdaySpace.s16,
            TdaySpace.listBottom,
          ),
          children: [
            Card(
              child: Padding(
                padding: EdgeInsets.all(isWide ? TdaySpace.s24 : TdaySpace.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Google Workspace',
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: TdaySpace.s4),
                              Text(
                                isGoogleConnected
                                    ? '${_googleAccount!.email} · 앱을 선택해 상세 설정 및 백업을 관리하세요.'
                                    : 'Google Drive 백업, Calendar, Tasks, Gmail을 선택해 연결하세요.',
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_googleBusy)
                          const Padding(
                            padding: EdgeInsets.all(TdaySpace.s8),
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                      ],
                    ),
                    if (_googleError != null) ...[
                      const SizedBox(height: TdaySpace.s8),
                      Text(_googleError!, style: TextStyle(color: cs.error)),
                    ],
                    const SizedBox(height: TdaySpace.s16),
                    _ResponsiveServiceGrid(
                      isWide: isWide,
                      children: googleTiles,
                    ),
                    const SizedBox(height: TdaySpace.s24),
                    const Divider(),
                    const SizedBox(height: TdaySpace.s16),
                    Text(
                      isWide ? 'Cloud & AI' : 'Microsoft Cloud',
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: TdaySpace.s4),
                    Text(
                      isWide
                          ? '클라우드 암호화 백업 스토리지 및 온디바이스/클라우드 AI 추론 엔진을 관리합니다.'
                          : 'Microsoft 클라우드 암호화 백업 및 할 일 동기화를 관리합니다.',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    if (_microsoftBusy) ...[
                      const SizedBox(height: TdaySpace.s8),
                      const LinearProgressIndicator(),
                    ],
                    if (_microsoftError != null) ...[
                      const SizedBox(height: TdaySpace.s8),
                      Text(_microsoftError!, style: TextStyle(color: cs.error)),
                    ],
                    const SizedBox(height: TdaySpace.s16),
                    _ResponsiveServiceGrid(
                      isWide: isWide,
                      children: cloudAiTiles,
                    ),
                    const SizedBox(height: TdaySpace.s16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(
                          () => _advancedExpanded = !_advancedExpanded,
                        ),
                        icon: Icon(
                          _advancedExpanded ? Icons.expand_less : Icons.add,
                          size: 18,
                        ),
                        label: const Text(
                          '고급 OAuth 클라이언트 ID 직접 설정 (Desktop / Server)',
                        ),
                      ),
                    ),
                    if (_advancedExpanded) ...[
                      const SizedBox(height: TdaySpace.s12),
                      _buildAdvancedForm(context),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedForm(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _googleDesktopIdCtrl,
          decoration: const InputDecoration(
            labelText: 'Google Desktop Client ID',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        TextField(
          controller: _googleDesktopSecretCtrl,
          obscureText: _secretObscured,
          decoration: InputDecoration(
            labelText: 'Google Desktop Client Secret (SecretStore 저장)',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: Icon(
                _secretObscured ? Icons.visibility : Icons.visibility_off,
              ),
              onPressed: () =>
                  setState(() => _secretObscured = !_secretObscured),
            ),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        TextField(
          controller: _googleServerIdCtrl,
          decoration: const InputDecoration(
            labelText: 'Google Server Client ID (Android용)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: TdaySpace.s12),
        TextField(
          controller: _msClientIdCtrl,
          decoration: const InputDecoration(
            labelText: 'Microsoft Client ID',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: TdaySpace.s8),
        Text(
          '비워 두면 앱에 내장된 기본 Google OAuth 설정을 사용합니다.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: TdaySpace.s12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: _resetAdvancedConfig,
              child: const Text('기본값으로 초기화'),
            ),
            const SizedBox(width: TdaySpace.s8),
            FilledButton(
              onPressed: _saveAdvancedConfig,
              child: const Text('설정 저장'),
            ),
          ],
        ),
      ],
    );
  }
}

class _ResponsiveServiceGrid extends StatelessWidget {
  const _ResponsiveServiceGrid({required this.isWide, required this.children});

  final bool isWide;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!isWide) {
      return Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: TdaySpace.s12),
            children[i],
          ],
        ],
      );
    }
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      final left = children[i];
      final right = i + 1 < children.length ? children[i + 1] : null;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: TdaySpace.s24),
            Expanded(child: right ?? const SizedBox.shrink()),
          ],
        ),
      );
      if (i + 2 < children.length) {
        rows.add(const SizedBox(height: TdaySpace.s16));
      }
    }
    return Column(children: rows);
  }
}

class _ServiceHubTile extends StatelessWidget {
  const _ServiceHubTile({
    required this.appId,
    required this.brandKind,
    required this.title,
    required this.subtitle,
    required this.isEnabled,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
    this.statusLabel,
    this.statusIsError = false,
    this.statusBgColor,
    this.statusFgColor,
  });

  final IntegrationAppId appId;
  final BrandServiceKind brandKind;
  final String title;
  final String subtitle;
  final bool isEnabled;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;
  final String? statusLabel;
  final bool statusIsError;
  final Color? statusBgColor;
  final Color? statusFgColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return InkWell(
      key: Key('integration_tile_${appId.name}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s8,
          vertical: TdaySpace.s8,
        ),
        child: Row(
          children: [
            TdayBrandServiceBadge(kind: brandKind, size: 36),
            const SizedBox(width: TdaySpace.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: tt.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (statusLabel != null) ...[
                        const SizedBox(width: TdaySpace.s8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: statusIsError
                                ? cs.errorContainer
                                : (statusBgColor ?? cs.primaryContainer),
                            borderRadius: BorderRadius.circular(TdayRadius.xs),
                          ),
                          child: Text(
                            statusLabel!,
                            style: tt.labelSmall?.copyWith(
                              color: statusIsError
                                  ? cs.onErrorContainer
                                  : (statusFgColor ?? cs.onPrimaryContainer),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: TdaySpace.s8),
            PopupMenuButton<String>(
              key: Key('integration_menu_${appId.name}'),
              tooltip: '$title 메뉴',
              onSelected: (v) {
                if (v == 'toggle') onToggle(!isEnabled);
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'toggle',
                  child: Row(
                    children: [
                      Icon(
                        isEnabled
                            ? Icons.toggle_off_outlined
                            : Icons.toggle_on_outlined,
                        size: 18,
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      Text(isEnabled ? '비연결' : '연결'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: cs.error,
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      Text('삭제', style: TextStyle(color: cs.error)),
                    ],
                  ),
                ),
              ],
              icon: Icon(
                Icons.more_vert_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
