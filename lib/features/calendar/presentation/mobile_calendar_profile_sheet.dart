import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../integrations/data/integration_settings.dart';
import '../../pairing/data/lan_client_controller.dart';
import 'calendar_profile_palette.dart';

/// Opens the mobile/tablet calendar profile selection & alias editor sheet.
Future<void> showMobileCalendarProfileSheet(BuildContext context) {
  return showTdayAuthoringModal<void>(
    context: context,
    builder: (_) => const MobileCalendarProfileSheet(),
  );
}

/// Mobile & Fold modal sheet for managing visible calendar profiles and aliases.
class MobileCalendarProfileSheet extends ConsumerStatefulWidget {
  const MobileCalendarProfileSheet({super.key});

  @override
  ConsumerState<MobileCalendarProfileSheet> createState() =>
      _MobileCalendarProfileSheetState();
}

class _MobileCalendarProfileSheetState
    extends ConsumerState<MobileCalendarProfileSheet> {
  OAuthAccount? _googleAccount;
  StreamSubscription<OAuthAccount?>? _googleSub;
  bool _initialized = false;
  bool _reauthBusy = false;
  late Set<String> _draftIds;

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

  List<GoogleCalendarInfo> _collectProfiles(
    TdayStore store,
    GoogleSyncState syncState,
  ) {
    final byId = <String, GoogleCalendarInfo>{};
    for (final cal in store.knownGoogleCalendars) {
      byId[cal.id] = cal;
    }
    for (final cal in syncState.calendars) {
      byId[cal.id] = cal;
    }
    for (final t in store.todos) {
      if (t.type == TodoType.schedule && t.externalCalendarId != null) {
        final calId = t.externalCalendarId!;
        byId.putIfAbsent(
          calId,
          () => GoogleCalendarInfo(
            id: calId,
            summary: calId == 'primary' ? '기본 캘린더' : calId,
            primary: calId == 'primary',
          ),
        );
      }
    }
    if (byId.isEmpty) {
      byId['primary'] = const GoogleCalendarInfo(
        id: 'primary',
        summary: '기본 캘린더',
        primary: true,
      );
    }
    final list = byId.values.toList()
      ..sort((a, b) {
        if (a.primary != b.primary) return a.primary ? -1 : 1;
        return a.summary.toLowerCase().compareTo(b.summary.toLowerCase());
      });
    return list;
  }

  Future<void> _editAlias(TdayStore store, GoogleCalendarInfo cal) async {
    final ctrl = TextEditingController(text: cal.summary);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('프로필 이름 수정'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '표시 이름',
            hintText: '예: 개인 캘린더, 홀로라이브',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
    if (nextName == null || nextName.isEmpty || !mounted) return;
    store.upsertKnownGoogleCalendar(
      GoogleCalendarInfo(
        id: cal.id,
        summary: nextName,
        primary: cal.primary,
        backgroundColor: cal.backgroundColor,
        accessRole: cal.accessRole,
      ),
    );
  }

  Future<void> _handleGoogleReauth(IntegrationSettings settings) async {
    if (_reauthBusy) return;
    setState(() => _reauthBusy = true);
    try {
      final scopes = <String>{
        if (settings.googleCalendarEnabled) ...OAuthScopes.googleCalendarEvents,
        if (settings.googleTasksEnabled) ...OAuthScopes.googleTasks,
        if (settings.googleDriveBackupEnabled) ...OAuthScopes.googleDrive,
        if (settings.gmailSuggestionsEnabled) ...OAuthScopes.gmailReadonly,
      };
      if (scopes.isEmpty) {
        scopes.addAll(OAuthScopes.googleCalendarEvents);
      }
      final acc = await ref
          .read(googleOAuthSessionProvider)
          .signIn(scopes: scopes);
      if (!mounted) return;
      setState(() => _googleAccount = acc);
      await ref
          .read(googleSyncControllerProvider.notifier)
          .syncAll(
            calendarEnabled: settings.googleCalendarEnabled,
            tasksEnabled: settings.googleTasksEnabled,
          );
      if (settings.googleDriveBackupEnabled) {
        unawaited(ref.read(googleDriveLiveSyncProvider.notifier).syncNow());
      }
    } on OAuthException catch (e) {
      if (e.cancelled || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Google 로그인 실패: $e')));
    } finally {
      if (mounted) setState(() => _reauthBusy = false);
    }
  }

  Future<void> _applySelection(
    TdayStore store,
    IntegrationSettings settings,
    List<GoogleCalendarInfo> profiles,
    bool hasLocalGoogle,
  ) async {
    final primaryCal = profiles.cast<GoogleCalendarInfo?>().firstWhere(
      (c) => c?.primary == true,
      orElse: () => null,
    );
    store.setSelectedGoogleCalendarIds(
      _draftIds,
      primaryCalendarId: primaryCal?.id,
      purgeUnselected: hasLocalGoogle,
    );
    Navigator.of(context).pop();
    if (hasLocalGoogle && _draftIds.isNotEmpty) {
      await ref
          .read(googleSyncControllerProvider.notifier)
          .syncAll(
            calendarEnabled: settings.googleCalendarEnabled,
            tasksEnabled: settings.googleTasksEnabled,
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    final settings = ref.watch(integrationSettingsProvider);
    final syncState = ref.watch(googleSyncControllerProvider);
    final lanSyncing = ref.watch(lanClientProvider);
    final pairedHub = ref.read(lanClientProvider.notifier).pairedHub;
    final hasLocalGoogle =
        _googleAccount != null && settings.googleCalendarEnabled;
    final needsGoogleReauth =
        (settings.googleCalendarEnabled || settings.googleTasksEnabled) &&
        (_googleAccount == null || syncState.needsReauth);
    final profiles = _collectProfiles(store, syncState);
    final availableIds = profiles.map((c) => c.id).toSet();

    if (!_initialized) {
      _draftIds = store.hasExplicitGoogleCalendarSelection
          ? store.selectedGoogleCalendarIds.intersection(availableIds)
          : Set<String>.from(availableIds);
      _initialized = true;
    }

    final profileColors = CalendarProfilePalette.resolveAll(
      calendars: profiles,
      brightness: Theme.of(context).brightness,
    );
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return TdayAuthoringShell(
      heroIcon: Icons.calendar_month_rounded,
      title: '캘린더 프로필 설정',
      subtitle: '표시할 캘린더 프로필과 이름을 관리합니다',
      submitLabel: '선택 프로필 적용',
      onSubmit: () =>
          _applySelection(store, settings, profiles, hasLocalGoogle),
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.sync_rounded,
          title: '캘린더 연동',
          trailing: TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.push(TdayRoute.integrations);
            },
            child: const Text('계정 연동'),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  needsGoogleReauth
                      ? (pairedHub != null
                            ? '이 기기에서 Google 다시 로그인이 필요합니다 (현재 PC LAN 동기화 중).'
                            : '이 기기에서 Google 계정 다시 로그인이 필요합니다.')
                      : (_googleAccount != null
                            ? 'Google 연결됨: ${_googleAccount!.email}'
                            : (pairedHub != null
                                  ? 'PC LAN 연동됨 (${pairedHub.name})'
                                  : 'Google 계정 또는 PC LAN을 연결해 일정을 동기화하세요.')),
                  style: tt.bodySmall?.copyWith(
                    color: needsGoogleReauth ? cs.error : cs.onSurfaceVariant,
                    fontWeight: needsGoogleReauth ? FontWeight.w600 : null,
                  ),
                ),
              ),
              if (needsGoogleReauth) ...[
                const SizedBox(width: TdaySpace.s8),
                FilledButton.icon(
                  key: const ValueKey('profile_sheet_google_reauth_button'),
                  onPressed: _reauthBusy
                      ? null
                      : () => _handleGoogleReauth(settings),
                  icon: _reauthBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded, size: 16),
                  label: const Text('Google 로그인'),
                ),
              ] else if (hasLocalGoogle) ...[
                const SizedBox(width: TdaySpace.s8),
                FilledButton.tonalIcon(
                  onPressed: syncState.isSyncing
                      ? null
                      : () => ref
                            .read(googleSyncControllerProvider.notifier)
                            .syncAll(
                              calendarEnabled: settings.googleCalendarEnabled,
                              tasksEnabled: settings.googleTasksEnabled,
                            ),
                  icon: syncState.isSyncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh, size: 16),
                  label: const Text('동기화'),
                ),
              ] else if (pairedHub != null) ...[
                const SizedBox(width: TdaySpace.s8),
                FilledButton.tonalIcon(
                  onPressed: lanSyncing
                      ? null
                      : () => ref.read(lanClientProvider.notifier).syncNow(),
                  icon: lanSyncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: const Text('LAN 동기화'),
                ),
              ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.tune_rounded,
          title: '표시할 프로필',
          badgeText: '${_draftIds.length}/${profiles.length}개',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () =>
                    setState(() => _draftIds = Set<String>.from(availableIds)),
                child: const Text('전체'),
              ),
              TextButton(
                onPressed: () => setState(() => _draftIds = {}),
                child: const Text('초기화'),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < profiles.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _ProfileRow(
                  key: ValueKey(
                    'mobile_calendar_profile_row_${profiles[i].id}',
                  ),
                  profile: profiles[i],
                  accentColor:
                      profileColors[profiles[i].id]?.accent ?? cs.primary,
                  selected: _draftIds.contains(profiles[i].id),
                  onToggle: () {
                    setState(() {
                      final next = Set<String>.from(_draftIds);
                      if (!next.remove(profiles[i].id)) {
                        next.add(profiles[i].id);
                      }
                      _draftIds = next;
                    });
                  },
                  onEditName: () => _editAlias(store, profiles[i]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    super.key,
    required this.profile,
    required this.accentColor,
    required this.selected,
    required this.onToggle,
    required this.onEditName,
  });

  final GoogleCalendarInfo profile;
  final Color accentColor;
  final bool selected;
  final VoidCallback onToggle;
  final VoidCallback onEditName;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final roleLabel = profile.primary
        ? '기본 캘린더'
        : (profile.isWritable ? '내 캘린더' : '구독 · 읽기 전용');

    return InkWell(
      onTap: onToggle,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TdaySpace.s4),
          child: Row(
            children: [
              Checkbox(value: selected, onChanged: (_) => onToggle()),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      roleLabel,
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '프로필 이름 수정',
                icon: Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                onPressed: onEditName,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
