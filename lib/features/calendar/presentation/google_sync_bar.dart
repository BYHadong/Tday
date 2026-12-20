import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/google/gmail_suggestion_service.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../theme/tday_theme.dart';
import '../../integrations/data/integration_settings.dart';

/// Compact Google Calendar/Tasks sync status bar + Gmail candidate trigger.
class GoogleSyncBar extends ConsumerStatefulWidget {
  const GoogleSyncBar({super.key});

  @override
  ConsumerState<GoogleSyncBar> createState() => _GoogleSyncBarState();
}

class _GoogleSyncBarState extends ConsumerState<GoogleSyncBar> {
  List<GmailScheduleCandidate> _gmailCandidates = const [];
  bool _loadingGmail = false;
  String? _gmailError;
  OAuthAccount? _googleAccount;
  StreamSubscription<OAuthAccount?>? _googleSub;

  @override
  void initState() {
    super.initState();
    final session = ref.read(googleOAuthSessionProvider);
    _googleSub = session.accountChanges.listen((acc) {
      if (mounted) setState(() => _googleAccount = acc);
    });
    session.currentAccount().then((acc) {
      if (mounted) setState(() => _googleAccount = acc);
    });
  }

  @override
  void dispose() {
    _googleSub?.cancel();
    super.dispose();
  }

  Future<bool> _ensureGoogleScopes(
    Set<String> scopes, {
    String? consentTitle,
    String? consentBody,
  }) async {
    final session = ref.read(googleOAuthSessionProvider);
    final acc = await session.currentAccount();
    if (acc != null && OAuthScopes.hasAllScopes(acc.grantedScopes, scopes)) {
      return true;
    }
    if (consentTitle != null && consentBody != null && mounted) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(consentTitle),
          content: Text(consentBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('동의 및 연결'),
            ),
          ],
        ),
      );
      if (agreed != true || !mounted) return false;
    }
    try {
      await session.signIn(scopes: scopes);
      return true;
    } on OAuthException catch (e) {
      if (!mounted) return false;
      if (!e.cancelled) {
        setState(() => _gmailError = e.message);
      }
      return false;
    }
  }

  Future<void> _syncNow() async {
    final notifier = ref.read(integrationSettingsProvider.notifier);
    var settings = await notifier.ensureLoaded();
    var calEnabled = settings.googleCalendarEnabled;
    var tasksEnabled = settings.googleTasksEnabled;

    if (!calEnabled && !tasksEnabled) {
      final ok = await _ensureGoogleScopes(
        OAuthScopes.googleCalendar,
        consentTitle: 'Google 캘린더 연동 사용 동의',
        consentBody: 'Tday의 일정을 Google 캘린더와 양방향 동기화합니다.',
      );
      if (!ok || !mounted) return;
      await notifier.setGoogleCalendarEnabled(true);
      calEnabled = true;
    } else {
      final required = <String>{
        if (calEnabled) ...OAuthScopes.googleCalendar,
        if (tasksEnabled) ...OAuthScopes.googleTasks,
      };
      final ok = await _ensureGoogleScopes(required);
      if (!ok || !mounted) return;
    }

    await ref
        .read(googleSyncControllerProvider.notifier)
        .syncAll(calendarEnabled: calEnabled, tasksEnabled: tasksEnabled);
  }

  Future<void> _fetchGmailCandidates() async {
    final notifier = ref.read(integrationSettingsProvider.notifier);
    final settings = await notifier.ensureLoaded();
    final ok = await _ensureGoogleScopes(
      OAuthScopes.gmailReadonly,
      consentTitle: settings.gmailSuggestionsEnabled
          ? null
          : 'Gmail 일정 추천 사용 동의',
      consentBody: settings.gmailSuggestionsEnabled
          ? null
          : '최근 14일 이내 메일의 메타데이터와 요약(snippet)을 읽기 전용으로 조회해 일정 후보를 추출합니다.',
    );
    if (!ok || !mounted) return;
    if (!settings.gmailSuggestionsEnabled) {
      await notifier.setGmailSuggestionsEnabled(true);
    }

    setState(() {
      _loadingGmail = true;
      _gmailError = null;
    });
    try {
      final store = ref.read(tdayStoreProvider);
      final service = ref.read(gmailSuggestionServiceProvider);
      final list = await service.fetchCandidates(
        processedMessageIds: store.processedGmailIds,
      );
      if (!mounted) return;
      setState(() {
        _gmailCandidates = list;
        _loadingGmail = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gmailError = '$e';
        _loadingGmail = false;
      });
    }
  }

  Future<void> _approveCandidate(GmailScheduleCandidate c) async {
    final store = ref.read(tdayStoreProvider);
    final created = TodoSchedule(
      id: 'gmail_${c.messageId}',
      title: c.suggestedTitle,
      type: c.suggestedType,
      dueAtUtc: c.suggestedDueUtc,
      endAtUtc: c.suggestedType == TodoType.schedule
          ? c.suggestedDueUtc.add(const Duration(hours: 1))
          : null,
      notes: '${c.sender}\n${c.snippet}',
      updatedAtUtc: DateTime.now().toUtc(),
    );
    store.upsertSyncedTodoSchedule(created);
    store.markGmailProcessed(c.messageId);
    await ref
        .read(googleSyncControllerProvider.notifier)
        .pushCreateOrUpdate(created);
    if (!mounted) return;
    setState(() {
      _gmailCandidates = _gmailCandidates
          .where((e) => e.messageId != c.messageId)
          .toList();
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${c.suggestedTitle} 일정을 추가했습니다.')));
  }

  void _dismissCandidate(GmailScheduleCandidate c) {
    ref.read(tdayStoreProvider).markGmailProcessed(c.messageId);
    setState(() {
      _gmailCandidates = _gmailCandidates
          .where((e) => e.messageId != c.messageId)
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(googleSyncControllerProvider);
    final store = ref.watch(tdayStoreProvider);
    final settings = ref.watch(integrationSettingsProvider);
    final lastSync = syncState.lastSyncedAtUtc ?? store.lastGoogleSyncAtUtc;
    final missingCalScope =
        settings.googleCalendarEnabled &&
        _googleAccount != null &&
        !OAuthScopes.hasAllScopes(
          _googleAccount!.grantedScopes,
          OAuthScopes.googleCalendarEvents,
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_sync_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    syncState.isSyncing
                        ? 'Google 동기화 중...'
                        : lastSync != null
                        ? 'Google 동기화: ${_formatTime(lastSync.toLocal())}'
                        : 'Google 캘린더 · 할 일',
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (syncState.calendars.isNotEmpty)
                  DropdownButton<String>(
                    value:
                        syncState.calendars.any(
                          (c) => c.id == store.selectedGoogleCalendarId,
                        )
                        ? store.selectedGoogleCalendarId
                        : syncState.calendars.first.id,
                    isDense: true,
                    underline: const SizedBox.shrink(),
                    items: syncState.calendars
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              c.summary,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        store.setSelectedGoogleCalendarId(v);
                        ref
                            .read(googleSyncControllerProvider.notifier)
                            .syncAll(
                              calendarEnabled: settings.googleCalendarEnabled,
                              tasksEnabled: settings.googleTasksEnabled,
                            );
                      }
                    },
                  ),
                IconButton(
                  tooltip: '메일에서 찾은 일정',
                  icon: _loadingGmail
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.mark_email_read_outlined, size: 18),
                  onPressed: _loadingGmail ? null : _fetchGmailCandidates,
                ),
                IconButton(
                  tooltip: '지금 동기화',
                  icon: syncState.isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 18),
                  onPressed: syncState.isSyncing ? null : _syncNow,
                ),
              ],
            ),
            if (missingCalScope) ...[
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Google 캘린더 권한이 필요합니다.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _ensureGoogleScopes(OAuthScopes.googleCalendar),
                    child: const Text('권한 허용'),
                  ),
                ],
              ),
            ],
            if (syncState.lastError != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      syncState.lastError!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  if (syncState.needsReauth)
                    TextButton(
                      onPressed: () async {
                        final settings = ref.read(integrationSettingsProvider);
                        final required = <String>{
                          if (settings.googleCalendarEnabled)
                            ...OAuthScopes.googleCalendar,
                          if (settings.googleTasksEnabled)
                            ...OAuthScopes.googleTasks,
                        };
                        if (required.isEmpty) {
                          await context.push(TdayRoute.integrations);
                          return;
                        }
                        final ok = await _ensureGoogleScopes(required);
                        if (ok && mounted) {
                          await ref
                              .read(googleSyncControllerProvider.notifier)
                              .syncAll(
                                calendarEnabled: settings.googleCalendarEnabled,
                                tasksEnabled: settings.googleTasksEnabled,
                              );
                        }
                      },
                      child: const Text('다시 연결'),
                    ),
                ],
              ),
            ],
            if (_gmailError != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Text(
                _gmailError!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_gmailCandidates.isNotEmpty) ...[
              const Divider(height: TdaySpace.s16),
              Text(
                '메일에서 찾은 일정 (${_gmailCandidates.length})',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: TdaySpace.s8),
              for (final c in _gmailCandidates)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    c.suggestedTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${c.sender} · ${_formatDateTime(c.suggestedDueUtc.toLocal())}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '추가',
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        onPressed: () => _approveCandidate(c),
                      ),
                      IconButton(
                        tooltip: '무시',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => _dismissCandidate(c),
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

  String _formatTime(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _formatDateTime(DateTime d) => '${d.month}/${d.day} ${_formatTime(d)}';
}
