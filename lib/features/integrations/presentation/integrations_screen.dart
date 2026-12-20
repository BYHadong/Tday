import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../core/platform/secret_store.dart';
import '../../../core/widgets/tday_state_view.dart';
import '../data/integration_settings.dart';

/// SCR-013 계정 연동 screen.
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

  bool _hasMissingGoogleScopes(IntegrationSettings settings) {
    final acc = _googleAccount;
    if (acc == null) return false;
    final required = <String>{
      if (settings.googleDriveBackupEnabled) ...OAuthScopes.googleDrive,
      if (settings.googleCalendarEnabled) ...OAuthScopes.googleCalendarEvents,
      if (settings.googleTasksEnabled) ...OAuthScopes.googleTasks,
      if (settings.gmailSuggestionsEnabled) ...OAuthScopes.gmailReadonly,
    };
    if (required.isEmpty) return false;
    return OAuthScopes.missingScopes(acc.grantedScopes, required).isNotEmpty;
  }

  Future<void> _connectGoogle() async {
    setState(() {
      _googleBusy = true;
      _googleError = null;
    });
    try {
      final settings = await ref
          .read(integrationSettingsProvider.notifier)
          .ensureLoaded();
      final scopes = <String>{
        ...OAuthScopes.googleBase,
        if (settings.googleDriveBackupEnabled) ...OAuthScopes.googleDrive,
        if (settings.googleCalendarEnabled) ...OAuthScopes.googleCalendar,
        if (settings.googleTasksEnabled) ...OAuthScopes.googleTasks,
        if (settings.gmailSuggestionsEnabled) ...OAuthScopes.gmailReadonly,
      };
      final account = await ref
          .read(googleOAuthSessionProvider)
          .signIn(scopes: scopes);
      if (mounted) setState(() => _googleAccount = account);
    } on OAuthException catch (e) {
      if (mounted && !e.cancelled) {
        setState(() => _googleError = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _googleError = '연결 실패: $e');
    } finally {
      if (mounted) setState(() => _googleBusy = false);
    }
  }

  Future<void> _disconnectGoogle() async {
    final confirmed = await _confirmDisconnect('Google');
    if (!confirmed) return;
    setState(() {
      _googleBusy = true;
      _googleError = null;
    });
    try {
      await ref.read(googleOAuthSessionProvider).signOut();
      await ref
          .read(integrationSettingsProvider.notifier)
          .clearGoogleServices();
      await ref
          .read(cloudBackupSchedulerProvider.notifier)
          .setTargetEnabled(
            CloudBackupTargetId.googleDrive,
            false,
            syncSettings: false,
          );
      if (mounted) setState(() => _googleAccount = null);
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
    final confirmed = await _confirmDisconnect('Microsoft');
    if (!confirmed) return;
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

  Future<bool> _confirmDisconnect(String providerName) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$providerName 연결 해제'),
        content: Text('$providerName 계정 연결을 해제할까요? 저장된 인증 토큰이 삭제됩니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('연결 해제'),
          ),
        ],
      ),
    );
    return result ?? false;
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
            if (provider == OAuthProviderId.google) {
              _googleBusy = false;
            } else {
              _microsoftBusy = false;
            }
          });
        }
      }
    }

    await onApply(true);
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
        .showSnackBar(const SnackBar(content: Text('기본 OAuth 설정으로 초기화되었습니다.')));
  }

  Future<void> _saveAdvancedConfig() async {
    await ref
        .read(integrationSettingsProvider.notifier)
        .setClientIdOverrides(
          googleDesktopClientId: _googleDesktopIdCtrl.text,
          googleServerClientId: _googleServerIdCtrl.text,
          msClientId: _msClientIdCtrl.text,
        );
    final secret = _googleDesktopSecretCtrl.text.trim();
    final secretStore = ref.read(secretStoreProvider);
    if (secret.isEmpty) {
      await secretStore.delete(SecretKeys.googleDesktopClientSecret);
    } else {
      await secretStore.write(SecretKeys.googleDesktopClientSecret, secret);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('OAuth 클라이언트 설정이 저장되었습니다.')));
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(uiStateModeProvider);
    final settings = ref.watch(integrationSettingsProvider);
    final notifier = ref.read(integrationSettingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('계정 연동')),
      body: TdayStateView(
        mode: mode,
        onRetry: () =>
            ref.read(uiStateModeProvider.notifier).set(UiStateMode.content),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _AccountCard(
              title: 'Google 계정',
              subtitle: _googleAccount != null
                  ? '${_googleAccount!.email}${_googleAccount!.displayName != null ? ' (${_googleAccount!.displayName})' : ''}'
                  : '연결되지 않음',
              isConnected: _googleAccount != null,
              isBusy: _googleBusy,
              errorText: _googleError,
              onConnect: _connectGoogle,
              onReauth: _connectGoogle,
              onDisconnect: _disconnectGoogle,
            ),
            if (_googleAccount != null &&
                _hasMissingGoogleScopes(settings)) ...[
              const SizedBox(height: 8),
              Card(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: Theme.of(context)
                            .colorScheme
                            .onTertiaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '활성화된 Google 서비스에 필요한 권한이 누락되었습니다.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onTertiaryContainer,
                              ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _googleBusy ? null : _connectGoogle,
                        icon: const Icon(Icons.verified_user_outlined),
                        label: const Text('권한 허용'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            _AccountCard(
              title: 'Microsoft 계정',
              subtitle: _microsoftAccount != null
                  ? '${_microsoftAccount!.email}${_microsoftAccount!.displayName != null ? ' (${_microsoftAccount!.displayName})' : ''}'
                  : '연결되지 않음',
              isConnected: _microsoftAccount != null,
              isBusy: _microsoftBusy,
              errorText: _microsoftError,
              onConnect: _connectMicrosoft,
              onDisconnect: _disconnectMicrosoft,
            ),
            const SizedBox(height: 20),
            Text('연동 서비스', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('Google Drive 백업'),
              subtitle: const Text(
                '암호화된 .tdayenc 백업 파일을 내 Google Drive에 저장합니다.',
              ),
              value: settings.googleDriveBackupEnabled,
              onChanged: (v) => _toggleService(
                nextValue: v,
                provider: OAuthProviderId.google,
                requiredScopes: OAuthScopes.googleDrive,
                title: 'Google Drive 백업',
                consentBody: '암호화된 로컬 백업(.tdayenc) 파일만 Google Drive의 "Tday Backups" 폴더로 전송됩니다.',
                onApply: (enabled) async {
                  await ref
                      .read(cloudBackupSchedulerProvider.notifier)
                      .setTargetEnabled(
                        CloudBackupTargetId.googleDrive,
                        enabled,
                        syncSettings: false,
                      );
                  await notifier.setGoogleDriveBackupEnabled(enabled);
                },
              ),
            ),
            SwitchListTile(
              title: const Text('OneDrive 백업'),
              subtitle: const Text(
                '암호화된 .tdayenc 백업 파일을 내 OneDrive 앱 폴더에 저장합니다.',
              ),
              value: settings.oneDriveBackupEnabled,
              onChanged: (v) => _toggleService(
                nextValue: v,
                provider: OAuthProviderId.microsoft,
                requiredScopes: OAuthScopes.oneDrive,
                title: 'OneDrive 백업',
                consentBody:
                    '암호화된 로컬 백업(.tdayenc) 파일만 OneDrive 앱 전용 폴더로 전송됩니다.',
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
              ),
            ),
            SwitchListTile(
              title: const Text('Google 캘린더'),
              subtitle: const Text('일정을 Google 캘린더와 양방향 동기화합니다.'),
              value: settings.googleCalendarEnabled,
              onChanged: (v) => _toggleService(
                nextValue: v,
                provider: OAuthProviderId.google,
                requiredScopes: OAuthScopes.googleCalendar,
                title: 'Google 캘린더',
                consentBody:
                    'Tday의 일정(제목, 시간, 장소, 메모)이 Google 캘린더 API로 전송·동기화됩니다.',
                onApply: notifier.setGoogleCalendarEnabled,
              ),
            ),
            SwitchListTile(
              title: const Text('Google Tasks'),
              subtitle: const Text('할 일을 Google Tasks와 양방향 동기화합니다.'),
              value: settings.googleTasksEnabled,
              onChanged: (v) => _toggleService(
                nextValue: v,
                provider: OAuthProviderId.google,
                requiredScopes: OAuthScopes.googleTasks,
                title: 'Google Tasks',
                consentBody: 'Tday의 할 일(제목, 마감일, 완료 여부, 메모)이 Google Tasks API로 전송·동기화됩니다.',
                onApply: notifier.setGoogleTasksEnabled,
              ),
            ),
            SwitchListTile(
              title: const Text('Gmail 일정 추천'),
              subtitle: const Text('최근 메일에서 일정 후보를 읽어와 승인 목록으로 제안합니다 (읽기 전용).'),
              value: settings.gmailSuggestionsEnabled,
              onChanged: (v) => _toggleService(
                nextValue: v,
                provider: OAuthProviderId.google,
                requiredScopes: OAuthScopes.gmailReadonly,
                title: 'Gmail 일정 추천',
                consentBody: '최근 14일 이내 메일의 메타데이터와 요약(snippet)을 읽기 전용으로 조회해 일정 후보를 추출합니다.',
                onApply: notifier.setGmailSuggestionsEnabled,
              ),
            ),
            const SizedBox(height: 16),
            ExpansionTile(
              title: const Text('고급: OAuth 클라이언트 설정'),
              subtitle: const Text(
                'dart-define 대신 직접 Client ID/Secret을 지정합니다.',
              ),
              childrenPadding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _googleDesktopIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Google Desktop Client ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _googleDesktopSecretCtrl,
                  obscureText: _secretObscured,
                  decoration: InputDecoration(
                    labelText: 'Google Desktop Client Secret (SecretStore 저장)',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _secretObscured
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () =>
                          setState(() => _secretObscured = !_secretObscured),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _googleServerIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Google Server Client ID (Android용)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _msClientIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Microsoft Client ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '비워 두면 앱에 내장된 기본 Google OAuth 설정을 사용합니다.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _resetAdvancedConfig,
                      child: const Text('기본값으로 초기화'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _saveAdvancedConfig,
                      child: const Text('설정 저장'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.title,
    required this.subtitle,
    required this.isConnected,
    required this.isBusy,
    required this.onConnect,
    required this.onDisconnect,
    this.onReauth,
    this.errorText,
  });

  final String title;
  final String subtitle;
  final bool isConnected;
  final bool isBusy;
  final String? errorText;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback? onReauth;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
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
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                if (isBusy)
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (isConnected)
                  Wrap(
                    spacing: 8,
                    children: [
                      if (onReauth != null)
                        TextButton(
                          onPressed: onReauth,
                          child: const Text('권한 재연결'),
                        ),
                      OutlinedButton(
                        onPressed: onDisconnect,
                        child: const Text('연결 해제'),
                      ),
                    ],
                  )
                else
                  FilledButton(onPressed: onConnect, child: const Text('연결')),
              ],
            ),
            if (errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
