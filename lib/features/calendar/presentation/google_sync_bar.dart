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
import '../../../core/widgets/tday_snackbar.dart';
import '../../../theme/tday_theme.dart';
import '../../integrations/data/integration_settings.dart';
import 'calendar_profile_palette.dart';

/// Expandable Google Calendar multi-profile selector & sync status card.
///
/// Renders nothing when all Google Calendar/Tasks/Gmail integrations are disabled
/// in Settings (Google API account setup lives in Settings).
class GoogleSyncBar extends ConsumerStatefulWidget {
  const GoogleSyncBar({
    super.key,
    this.initiallyExpanded = false,
    this.onAppliedOrClosed,
    this.onHeaderTapOverride,
  });

  final bool initiallyExpanded;
  final VoidCallback? onAppliedOrClosed;
  final VoidCallback? onHeaderTapOverride;

  @override
  ConsumerState<GoogleSyncBar> createState() => _GoogleSyncBarState();
}

class _GoogleSyncBarState extends ConsumerState<GoogleSyncBar> {
  List<GmailScheduleCandidate> _gmailCandidates = const [];
  bool _loadingGmail = false;
  String? _gmailError;
  OAuthAccount? _googleAccount;
  StreamSubscription<OAuthAccount?>? _googleSub;
  bool _expanded = false;
  bool _draftInitialized = false;
  Set<String> _draftCalendarIds = {};

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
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

  Future<void> _syncNow(IntegrationSettings settings) async {
    await ref
        .read(googleSyncControllerProvider.notifier)
        .syncAll(
          calendarEnabled: settings.googleCalendarEnabled,
          tasksEnabled: settings.googleTasksEnabled,
        );
  }

  Future<void> _fetchGmailCandidates() async {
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
    final settings = ref.read(integrationSettingsProvider);
    final syncEnabled = created.type == TodoType.schedule
        ? settings.googleCalendarEnabled
        : settings.googleTasksEnabled;
    await ref
        .read(googleSyncControllerProvider.notifier)
        .pushCreateOrUpdate(created, enabled: syncEnabled);
    if (!mounted) return;
    setState(() {
      _gmailCandidates = _gmailCandidates
          .where((e) => e.messageId != c.messageId)
          .toList();
    });
    showTdaySnackBar(context, message: '${c.suggestedTitle} 일정을 추가했습니다.');
  }

  void _dismissCandidate(GmailScheduleCandidate c) {
    ref.read(tdayStoreProvider).markGmailProcessed(c.messageId);
    setState(() {
      _gmailCandidates = _gmailCandidates
          .where((e) => e.messageId != c.messageId)
          .toList();
    });
  }

  Future<void> _applyProfileSelection(
    TdayStore store,
    IntegrationSettings settings,
    List<GoogleCalendarInfo> calendars,
  ) async {
    final primaryCal = calendars.cast<GoogleCalendarInfo?>().firstWhere(
      (c) => c?.primary == true,
      orElse: () => null,
    );
    store.setSelectedGoogleCalendarIds(
      _draftCalendarIds,
      primaryCalendarId: primaryCal?.id,
    );
    setState(() => _expanded = false);
    widget.onAppliedOrClosed?.call();
    if (_draftCalendarIds.isNotEmpty) {
      await _syncNow(settings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(integrationSettingsProvider);
    if (!settings.googleCalendarEnabled &&
        !settings.googleTasksEnabled &&
        !settings.gmailSuggestionsEnabled) {
      if (!widget.initiallyExpanded) {
        return const SizedBox.shrink();
      }
      final cs = Theme.of(context).colorScheme;
      final text = Theme.of(context).textTheme;
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s16,
            vertical: TdaySpace.s12,
          ),
          child: Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 18, color: cs.primary),
              const SizedBox(width: TdaySpace.s12),
              Expanded(
                child: Text(
                  'Google 캘린더를 연동하면 프로필별로 일정을 필터링할 수 있습니다.',
                  style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              TextButton(
                onPressed: () {
                  widget.onAppliedOrClosed?.call();
                  context.push(TdayRoute.integrations);
                },
                child: const Text('계정 연동'),
              ),
              IconButton(
                tooltip: '닫기',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onAppliedOrClosed,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ),
      );
    }

    final syncState = ref.watch(googleSyncControllerProvider);
    final store = ref.watch(tdayStoreProvider);
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final lastSync = syncState.lastSyncedAtUtc ?? store.lastGoogleSyncAtUtc;

    final sortedCalendars =
        List<GoogleCalendarInfo>.from(
          syncState.calendars.isNotEmpty
              ? syncState.calendars
              : store.knownGoogleCalendars,
        )..sort((a, b) {
          if (a.primary != b.primary) return a.primary ? -1 : 1;
          return a.summary.toLowerCase().compareTo(b.summary.toLowerCase());
        });
    final availableIds = sortedCalendars.map((c) => c.id).toSet();
    final activeSelectedIds = availableIds.isEmpty
        ? store.selectedGoogleCalendarIds
        : store.selectedGoogleCalendarIds.intersection(availableIds);
    if (_expanded && !_draftInitialized) {
      _draftCalendarIds = Set<String>.from(activeSelectedIds);
      _draftInitialized = true;
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (settings.googleCalendarEnabled)
              _buildCalendarHeader(
                context: context,
                cs: cs,
                text: text,
                settings: settings,
                syncState: syncState,
                lastSync: lastSync,
                sortedCalendars: sortedCalendars,
                activeSelectedIds: activeSelectedIds,
              )
            else
              _buildCompactHeader(
                context: context,
                cs: cs,
                text: text,
                settings: settings,
                syncState: syncState,
                lastSync: lastSync,
              ),
            if (settings.googleCalendarEnabled)
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: _expanded
                    ? Padding(
                        padding: const EdgeInsets.only(top: TdaySpace.s12),
                        child: _buildProfileChecklist(
                          context: context,
                          cs: cs,
                          text: text,
                          store: store,
                          settings: settings,
                          syncState: syncState,
                          sortedCalendars: sortedCalendars,
                          activeSelectedIds: activeSelectedIds,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            if (syncState.lastError != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      syncState.lastError!,
                      style: text.bodySmall?.copyWith(color: cs.error),
                    ),
                  ),
                  if (syncState.needsReauth)
                    TextButton(
                      onPressed: () => context.push(TdayRoute.integrations),
                      child: const Text('설정에서 확인'),
                    ),
                ],
              ),
            ],
            if (_gmailError != null) ...[
              const SizedBox(height: TdaySpace.s8),
              Text(
                _gmailError!,
                style: text.bodySmall?.copyWith(color: cs.error),
              ),
            ],
            if (_gmailCandidates.isNotEmpty) ...[
              const Divider(height: TdaySpace.s16),
              Text(
                '메일에서 찾은 일정 (${_gmailCandidates.length})',
                style: text.labelMedium,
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

  Widget _buildCalendarHeader({
    required BuildContext context,
    required ColorScheme cs,
    required TextTheme text,
    required IntegrationSettings settings,
    required GoogleSyncState syncState,
    required DateTime? lastSync,
    required List<GoogleCalendarInfo> sortedCalendars,
    required Set<String> activeSelectedIds,
  }) {
    final hasGoogleAccount = _googleAccount != null;
    final statusParts = <String>[
      if (hasGoogleAccount) '연결됨: ${_googleAccount!.email}' else '미연결 · 로그인 필요',
      if (hasGoogleAccount && syncState.isSyncing)
        '동기화 중...'
      else if (hasGoogleAccount && lastSync != null)
        '마지막 동기화 ${_formatTime(lastSync.toLocal())}',
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: InkWell(
            key: const ValueKey('calendar_profile_expand_trigger'),
            borderRadius: BorderRadius.circular(TdayRadius.sm),
            onTap: () {
              if (widget.onHeaderTapOverride != null) {
                widget.onHeaderTapOverride!();
                return;
              }
              final nextExpanded = !_expanded;
              if (!nextExpanded && widget.initiallyExpanded) {
                setState(() => _expanded = false);
                widget.onAppliedOrClosed?.call();
                return;
              }
              setState(() {
                _expanded = nextExpanded;
                if (_expanded) {
                  _draftCalendarIds = Set<String>.from(activeSelectedIds);
                  _draftInitialized = true;
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('Google 캘린더', style: text.titleSmall),
                      if (sortedCalendars.isNotEmpty) ...[
                        const SizedBox(width: TdaySpace.s8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer,
                            borderRadius: BorderRadius.circular(TdayRadius.sm),
                          ),
                          child: Text(
                            '${activeSelectedIds.length}/${sortedCalendars.length} 프로필',
                            style: text.labelSmall?.copyWith(
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: TdaySpace.s4),
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: cs.primary,
                      ),
                    ],
                  ),
                  if (statusParts.isNotEmpty)
                    Text(
                      statusParts.join(' · '),
                      style: text.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _expanded
                          ? '표시할 캘린더 프로필을 아래에서 체크한 뒤 적용해 주세요.'
                          : (sortedCalendars.isEmpty
                                ? '새로고침을 눌러 캘린더 프로필을 불러오세요.'
                                : '눌러서 표시할 캘린더 프로필 선택 (${_formatProfileSummary(sortedCalendars, activeSelectedIds)})'),
                      style: text.labelSmall?.copyWith(color: cs.primary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!hasGoogleAccount)
          TextButton(
            onPressed: () => context.push(TdayRoute.integrations),
            child: const Text('계정 연결'),
          )
        else ...[
          if (settings.gmailSuggestionsEnabled)
            IconButton(
              tooltip: '메일에서 찾은 일정',
              visualDensity: VisualDensity.compact,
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
            visualDensity: VisualDensity.compact,
            icon: syncState.isSyncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 18),
            onPressed: syncState.isSyncing ? null : () => _syncNow(settings),
          ),
        ],
      ],
    );
  }

  Widget _buildCompactHeader({
    required BuildContext context,
    required ColorScheme cs,
    required TextTheme text,
    required IntegrationSettings settings,
    required GoogleSyncState syncState,
    required DateTime? lastSync,
  }) {
    final hasGoogleAccount = _googleAccount != null;
    final label = settings.googleTasksEnabled ? 'Google Tasks' : 'Gmail 일정 추천';
    return Row(
      children: [
        Icon(Icons.cloud_sync_outlined, size: 18, color: cs.primary),
        const SizedBox(width: TdaySpace.s8),
        Expanded(
          child: Text(
            !hasGoogleAccount
                ? '$label · 로그인 필요'
                : syncState.isSyncing
                ? 'Google 동기화 중...'
                : lastSync != null
                ? '$label · ${_formatTime(lastSync.toLocal())}'
                : label,
            style: text.bodySmall,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (!hasGoogleAccount)
          TextButton(
            onPressed: () => context.push(TdayRoute.integrations),
            child: const Text('계정 연결'),
          )
        else ...[
          if (settings.gmailSuggestionsEnabled)
            IconButton(
              tooltip: '메일에서 찾은 일정',
              visualDensity: VisualDensity.compact,
              icon: _loadingGmail
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.mark_email_read_outlined, size: 18),
              onPressed: _loadingGmail ? null : _fetchGmailCandidates,
            ),
          if (settings.googleTasksEnabled)
            IconButton(
              tooltip: '지금 동기화',
              visualDensity: VisualDensity.compact,
              icon: syncState.isSyncing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 18),
              onPressed: syncState.isSyncing ? null : () => _syncNow(settings),
            ),
        ],
      ],
    );
  }

  Widget _buildProfileChecklist({
    required BuildContext context,
    required ColorScheme cs,
    required TextTheme text,
    required TdayStore store,
    required IntegrationSettings settings,
    required GoogleSyncState syncState,
    required List<GoogleCalendarInfo> sortedCalendars,
    required Set<String> activeSelectedIds,
  }) {
    final profileColors = CalendarProfilePalette.resolveAll(
      calendars: sortedCalendars,
      brightness: Theme.of(context).brightness,
    );
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s12,
              vertical: TdaySpace.s4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '표시할 Google 캘린더 프로필 (${sortedCalendars.length}개)',
                    style: text.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: sortedCalendars.isEmpty
                      ? null
                      : () => setState(() {
                          _draftCalendarIds = sortedCalendars
                              .map((c) => c.id)
                              .toSet();
                        }),
                  child: const Text('전체 선택'),
                ),
                TextButton(
                  onPressed: sortedCalendars.isEmpty
                      ? null
                      : () => setState(() => _draftCalendarIds = {}),
                  child: const Text('초기화'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (sortedCalendars.isEmpty)
            Padding(
              padding: const EdgeInsets.all(TdaySpace.s12),
              child: Text(
                '불러온 캘린더 프로필이 없습니다. 우측 새로고침 버튼을 눌러 주세요.',
                style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            )
          else
            for (final cal in sortedCalendars)
              InkWell(
                key: ValueKey('calendar_profile_item_${cal.id}'),
                onTap: () {
                  setState(() {
                    final next = Set<String>.from(_draftCalendarIds);
                    if (next.contains(cal.id)) {
                      next.remove(cal.id);
                    } else {
                      next.add(cal.id);
                    }
                    _draftCalendarIds = next;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                    vertical: 2,
                  ),
                  child: Row(
                    children: [
                      Checkbox(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        value: _draftCalendarIds.contains(cal.id),
                        onChanged: (v) {
                          setState(() {
                            final next = Set<String>.from(_draftCalendarIds);
                            if (v == true) {
                              next.add(cal.id);
                            } else {
                              next.remove(cal.id);
                            }
                            _draftCalendarIds = next;
                          });
                        },
                      ),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: profileColors[cal.id]?.accent ?? cs.primary,
                        ),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                cal.summary,
                                style: text.bodyMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (cal.primary) ...[
                              const SizedBox(width: TdaySpace.s4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.secondaryContainer,
                                  borderRadius: BorderRadius.circular(
                                    TdayRadius.sm,
                                  ),
                                ),
                                child: Text(
                                  '기본',
                                  style: text.labelSmall?.copyWith(
                                    color: cs.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: TdaySpace.s8),
                            Text(
                              cal.primary
                                  ? '기본 캘린더'
                                  : (cal.isWritable ? '내 캘린더' : '구독 · 읽기 전용'),
                              style: text.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (activeSelectedIds.contains(cal.id)) ...[
                        const SizedBox(width: TdaySpace.s8),
                        Text(
                          '표시 중',
                          style: text.labelSmall?.copyWith(color: cs.primary),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s12,
              vertical: TdaySpace.s8,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_draftCalendarIds.length}개 프로필 선택됨',
                    style: text.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() => _expanded = false);
                    if (widget.initiallyExpanded) {
                      widget.onAppliedOrClosed?.call();
                    }
                  },
                  child: const Text('접기'),
                ),
                const SizedBox(width: TdaySpace.s8),
                FilledButton.tonal(
                  key: const ValueKey('calendar_profile_apply_button'),
                  onPressed: syncState.isSyncing
                      ? null
                      : () => _applyProfileSelection(
                          store,
                          settings,
                          sortedCalendars,
                        ),
                  child: const Text('선택 프로필 적용'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatProfileSummary(
    List<GoogleCalendarInfo> calendars,
    Set<String> selectedIds,
  ) {
    if (selectedIds.isEmpty) return '선택된 프로필 없음';
    if (selectedIds.length == calendars.length && calendars.length > 1) {
      return '전체 ${calendars.length}개';
    }
    final names = [
      for (final c in calendars)
        if (selectedIds.contains(c.id)) c.summary,
    ];
    if (names.isEmpty) return '${selectedIds.length}개 선택';
    if (names.length <= 2) return names.join(' · ');
    return '${names.take(2).join(' · ')} 외 ${names.length - 2}개';
  }

  String _formatTime(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _formatDateTime(DateTime d) => '${d.month}/${d.day} ${_formatTime(d)}';
}
