import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/cloud_backup/google_drive_live_sync.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../core/services/missing_diary_controller.dart';
import '../../../core/services/missing_diary_scanner.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../integrations/data/integration_settings.dart';
import 'calendar_profile_palette.dart';
import 'calendar_shell_state.dart';
import 'calendar_widgets.dart';
import 'google_sync_bar.dart';
import 'mobile_calendar_profile_sheet.dart';
import 'pc_calendar_missing_diary_banner.dart';
import 'todo_authoring_modal.dart';

/// SCR-006: 캘린더 & 리마인드 (Mobile + PC).
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key, this.reservations, this.clock});
  final List<Reservation>? reservations;
  final Clock? clock;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  late DateTime _focusedMonth;
  late DateTime _selectedDate;
  bool _isWeekly = false;
  bool _mobileProfileMenuOpen = false;
  bool _reauthBusy = false;
  CalendarDetailTab _selectedTab = CalendarDetailTab.todo;
  late List<Reservation> _reservations;

  @override
  void initState() {
    super.initState();
    final now = (widget.clock ?? defaultClock)().toLocal();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
    _reservations = List.of(widget.reservations ?? const []);
    Future.microtask(() async {
      if (!mounted) return;
      ref.read(calendarShellProvider.notifier).setFocusedMonth(_focusedMonth);
      if (isPcDesktopPlatform()) {
        unawaited(
          ref
              .read(missingDiaryControllerProvider.notifier)
              .ensurePcHistoryBackfilled(todayOverride: _selectedDate),
        );
      }
      final settings = await ref
          .read(integrationSettingsProvider.notifier)
          .ensureLoaded();
      if (!mounted) return;
      if (settings.googleCalendarEnabled || settings.googleTasksEnabled) {
        await ref
            .read(googleSyncControllerProvider.notifier)
            .syncAll(
              calendarEnabled: settings.googleCalendarEnabled,
              tasksEnabled: settings.googleTasksEnabled,
            );
      }
    });
  }

  void _changeMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(
        _focusedMonth.year,
        _focusedMonth.month + delta,
        1,
      );
    });
  }

  void _changeWeek(int delta) {
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: delta * 7));
      _focusedMonth = DateTime(_selectedDate.year, _selectedDate.month, 1);
    });
  }

  Future<void> _pickCalendarDate() async {
    final picked = await showTdayDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    final normalized = DateTime(picked.year, picked.month, picked.day);
    final month = DateTime(picked.year, picked.month, 1);
    setState(() {
      _selectedDate = normalized;
      _focusedMonth = month;
    });
    ref.read(calendarShellProvider.notifier).selectDate(normalized);
  }

  Future<void> _handleGoogleReauth() async {
    if (_reauthBusy) return;
    setState(() => _reauthBusy = true);
    try {
      final settings = ref.read(integrationSettingsProvider);
      final scopes = <String>{
        if (settings.googleCalendarEnabled) ...OAuthScopes.googleCalendarEvents,
        if (settings.googleTasksEnabled) ...OAuthScopes.googleTasks,
        if (settings.googleDriveBackupEnabled) ...OAuthScopes.googleDrive,
        if (settings.gmailSuggestionsEnabled) ...OAuthScopes.gmailReadonly,
      };
      if (scopes.isEmpty) {
        scopes.addAll(OAuthScopes.googleCalendarEvents);
      }
      await ref.read(googleOAuthSessionProvider).signIn(scopes: scopes);
      if (!mounted) return;
      await ref
          .read(googleSyncControllerProvider.notifier)
          .syncAll(
            calendarEnabled: settings.googleCalendarEnabled,
            tasksEnabled: settings.googleTasksEnabled,
            force: true,
          );
      if (settings.googleDriveBackupEnabled) {
        unawaited(ref.read(googleDriveLiveSyncProvider.notifier).syncNow());
      }
    } on OAuthException catch (e) {
      if (e.cancelled || !mounted) return;
      showTdaySnackBar(
        context,
        message: e.message,
        action: SnackBarAction(
          label: '계정 연동',
          onPressed: () => context.push(TdayRoute.integrations),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      showTdaySnackBar(context, message: 'Google 로그인 실패: $e');
    } finally {
      if (mounted) setState(() => _reauthBusy = false);
    }
  }

  void _approveReservation(Reservation r) {
    if (widget.reservations == null) {
      _store.approveReservation(r.id);
      return;
    }
    setState(() {
      final idx = _reservations.indexWhere((e) => e.id == r.id);
      if (idx != -1) {
        _reservations[idx] = r.copyWith(
          sourceVersion: SourceVersion.userEdited,
        );
      }
    });
  }

  void _convertToActivity(TodoSchedule item) {
    final block = _store.convertTodoToActivity(item.id);
    if (block == null) return;
    showTdaySnackBar(context, message: '${item.title} 일과로 전환했습니다.');
    context.go(TdayRoute.timeline);
  }

  Future<void> _openTodoDialog([TodoSchedule? existing]) async {
    final result = await showTdayAuthoringModal<TodoAuthoringResult>(
      context: context,
      builder: (ctx) => TodoAuthoringModal(
        store: _store,
        initialDate: _selectedDate,
        initialTab: _selectedTab,
        existing: existing,
      ),
    );
    if (result == null || !mounted) return;
    final settings = ref.read(integrationSettingsProvider);
    final sync = ref.read(googleSyncControllerProvider.notifier);
    if (result.movedFromRemote != null && settings.googleCalendarEnabled) {
      await sync.pushDelete(result.movedFromRemote!, enabled: true);
    }
    final enabled = switch (result.item.type) {
      TodoType.schedule => settings.googleCalendarEnabled,
      TodoType.todo => settings.googleTasksEnabled,
      TodoType.habit => false,
    };
    if (!enabled) return;
    if (result.action == 'delete') {
      await sync.pushDelete(result.item, enabled: true);
    } else if (result.item.type == TodoType.schedule &&
        result.item.externalCalendarId == null) {
      return;
    } else {
      await sync.pushCreateOrUpdate(result.item, enabled: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        return TdayStateView(
          mode: ref.watch(uiStateModeProvider),
          emptyTitle: '캘린더 일정이 없습니다',
          emptySubtitle: '할일, 예정, 루틴을 추가해 일정을 관리해보세요.',
          child: Builder(
            builder: (context) {
              final isDesktop =
                  TdayDesktopShellScope.isActive(context) ||
                  MediaQuery.sizeOf(context).width >= 1024;
              return _buildBody(context, isDesktop: isDesktop);
            },
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, {required bool isDesktop}) {
    final routineDates = _store.habitLogs
        .where((l) => l.isCompleted)
        .map((l) => l.dateKey)
        .toSet();
    final expenseDates = _store.payments
        .where((p) => !p.isCancelled)
        .map((p) => formatDateKey(p.timestampUtc.toLocal()))
        .toSet();

    final now = (widget.clock ?? defaultClock)().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final reservations = widget.reservations != null
        ? _reservations
        : _store.reservations;

    final syncState = ref.watch(googleSyncControllerProvider);
    final calendars = syncState.calendars.isNotEmpty
        ? syncState.calendars
        : _store.knownGoogleCalendars;
    final extraCalendarIds = _store.todos
        .where((t) => t.type == TodoType.schedule)
        .map((t) => t.externalCalendarId)
        .whereType<String>();
    final profileColors = CalendarProfilePalette.resolveAll(
      calendars: calendars,
      brightness: Theme.of(context).brightness,
      extraCalendarIds: extraCalendarIds,
    );
    final seenLegendIds = <String>{};
    final activeProfileStyles = <CalendarProfileColorStyle>[];
    for (final cal in calendars) {
      if (_store.selectedGoogleCalendarIds.isEmpty ||
          _store.selectedGoogleCalendarIds.contains(cal.id) ||
          (cal.primary &&
              _store.selectedGoogleCalendarIds.contains('primary'))) {
        final style = profileColors[cal.id];
        if (style != null && seenLegendIds.add(style.calendarId)) {
          activeProfileStyles.add(style);
        }
      }
    }
    if (activeProfileStyles.isEmpty) {
      for (final calId in extraCalendarIds) {
        final style = profileColors[calId];
        if (style != null && seenLegendIds.add(style.calendarId)) {
          activeProfileStyles.add(style);
        }
      }
    }

    final inDesktopShell = isDesktop && TdayDesktopShellScope.isActive(context);
    final isPcDesktop = isPcDesktopPlatform();
    final settings = ref.watch(integrationSettingsProvider);
    final showGoogleReauthBanner =
        (settings.googleCalendarEnabled || settings.googleTasksEnabled) &&
        syncState.needsReauth;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final shellCalState = inDesktopShell
        ? ref.watch(calendarShellProvider)
        : null;
    final effectiveFocusedMonth = shellCalState?.focusedMonth ?? _focusedMonth;
    final effectiveIsWeekly = shellCalState?.isWeekly ?? _isWeekly;
    final effectiveSelectedDate = shellCalState?.pickedDate ?? _selectedDate;
    final visibleTodos = _store.todos
        .where(
          (t) =>
              t.type != TodoType.schedule ||
              _store.isCalendarProfileVisible(t.externalCalendarId),
        )
        .toList();
    final availableProfileIds =
        (calendars.isEmpty ? extraCalendarIds : calendars.map((c) => c.id))
            .toSet();
    final totalProfiles = availableProfileIds.length;
    final selectedProfilesCount = !_store.hasExplicitGoogleCalendarSelection
        ? totalProfiles
        : _store.selectedGoogleCalendarIds
              .intersection(availableProfileIds)
              .length;
    final profileButtonLabel = totalProfiles == 0
        ? '프로필'
        : '프로필 $selectedProfilesCount/$totalProfiles';

    final missingDiaryDateKeys = <String>{};
    final checkedMissingDiaryDateKeys = <String>{};
    final writtenDiaryDateKeys = <String>{};
    if (isPcDesktop) {
      final batchState = ref.watch(missingDiaryControllerProvider);
      final batchNotifier = ref.read(missingDiaryControllerProvider.notifier);
      final scannedMissing = MissingDiaryScanner.scanMissingDays(
        store: _store,
        todayLocal: today,
        includeEmptyRecentDays: batchState.includeEmptyRecentDays,
        extraIncludedDateKeys: batchState.manuallyCheckedDateKeys,
      );
      missingDiaryDateKeys.addAll(scannedMissing.map((e) => e.dateKey));
      checkedMissingDiaryDateKeys.addAll(
        batchNotifier.resolveCheckedKeys(
          store: _store,
          scanned: scannedMissing,
        ),
      );
      writtenDiaryDateKeys.addAll(
        MissingDiaryScanner.writtenDiaryDateKeys(_store),
      );
    }

    final calendarPane = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showGoogleReauthBanner) ...[
          Container(
            key: const ValueKey('calendar_google_reauth_banner'),
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s12,
              vertical: TdaySpace.s8,
            ),
            decoration: BoxDecoration(
              color: cs.errorContainer.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(TdayRadius.md),
              border: Border.all(color: cs.error.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.account_circle_outlined,
                  size: 18,
                  color: cs.onErrorContainer,
                ),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    syncState.lastError ?? '이 기기에서 Google 계정 다시 로그인이 필요합니다.',
                    style: tt.bodySmall?.copyWith(
                      color: cs.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                FilledButton.tonal(
                  key: const ValueKey('calendar_google_reauth_button'),
                  onPressed: _reauthBusy ? null : _handleGoogleReauth,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TdaySpace.s12,
                      vertical: TdaySpace.s4,
                    ),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: _reauthBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Google 로그인'),
                ),
              ],
            ),
          ),
          const SizedBox(height: TdaySpace.s8),
        ],
        if (!inDesktopShell) ...[
          Wrap(
            alignment: WrapAlignment.end,
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('mobile_calendar_bundle_button'),
                onPressed: () => _openMobileDetailSheet(
                  selectedDate: effectiveSelectedDate,
                  nowLocal: now,
                  reservations: reservations,
                  profileColors: profileColors,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: TdaySpace.s4,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.view_agenda_outlined, size: 16),
                label: const Text('일정 몰아 보기'),
              ),
              OutlinedButton(
                key: const ValueKey('mobile_calendar_today_button'),
                onPressed: () {
                  setState(() {
                    _focusedMonth = DateTime(today.year, today.month, 1);
                    _selectedDate = today;
                  });
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: TdaySpace.s4,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('오늘'),
              ),
              const SizedBox(width: TdaySpace.s8),
              OutlinedButton.icon(
                key: const ValueKey('mobile_calendar_profile_button'),
                onPressed: () => showMobileCalendarProfileSheet(context),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: TdaySpace.s4,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: Text(profileButtonLabel),
              ),
            ],
          ),
          const SizedBox(height: TdaySpace.s8),
        ],
        if (isPcDesktop) ...[
          PcCalendarMissingDiaryBanner(
            selectedDate: effectiveSelectedDate,
            todayLocal: today,
          ),
          const SizedBox(height: TdaySpace.s12),
        ],
        CalendarMonthGrid(
          focusedMonth: effectiveFocusedMonth,
          selectedDate: effectiveSelectedDate,
          today: today,
          isWeekly: effectiveIsWeekly,
          showHeader: !inDesktopShell,
          todos: visibleTodos,
          reservations: reservations,
          habitLogs: _store.habitLogs,
          routineDateKeys: routineDates,
          expenseDateKeys: expenseDates,
          profileColors: profileColors,
          missingDiaryDateKeys: missingDiaryDateKeys,
          checkedMissingDiaryDateKeys: checkedMissingDiaryDateKeys,
          writtenDiaryDateKeys: writtenDiaryDateKeys,
          onPickDate: _pickCalendarDate,
          onChangeWeek: inDesktopShell ? null : _changeWeek,
          bottomLegend: inDesktopShell
              ? CalendarLegendRow(
                  profileStyles: activeProfileStyles,
                  compactDotsOnly: true,
                  showDiaryLegend: isPcDesktop,
                )
              : null,
          onToggleWeekly: (v) {
            if (inDesktopShell) {
              ref.read(calendarShellProvider.notifier).setWeekly(v);
            } else {
              setState(() => _isWeekly = v);
            }
          },
          onChangeMonth: (delta) {
            if (inDesktopShell) {
              ref.read(calendarShellProvider.notifier).changeMonth(delta);
            } else {
              _changeMonth(delta);
            }
          },
          onSelectDate: (d) {
            setState(() => _selectedDate = d);
            if (inDesktopShell) {
              ref.read(calendarShellProvider.notifier).selectDate(d);
            }
          },
          onJumpToday: () {
            if (inDesktopShell) {
              ref.read(calendarShellProvider.notifier).jumpToday(today);
              setState(() => _selectedDate = today);
            } else {
              setState(() {
                _focusedMonth = DateTime(today.year, today.month, 1);
                _selectedDate = today;
              });
            }
          },
          onAddItem: () => _openTodoDialog(),
        ),
        const SizedBox(height: TdaySpace.s12),
        SelectedDateScheduleCard(
          selectedDate: effectiveSelectedDate,
          todos: visibleTodos,
          reservations: reservations,
          habitLogs: _store.habitLogs,
          profileColors: profileColors,
          onAddItem: () => _openTodoDialog(),
          onEditItem: _openTodoDialog,
          onToggleTodo: (item) => _store.toggleTodo(item.id),
          onApproveReservation: _approveReservation,
        ),
        if (!inDesktopShell) ...[
          const SizedBox(height: TdaySpace.s8),
          CalendarLegendRow(
            profileStyles: activeProfileStyles,
            onTapManageProfiles: () => showMobileCalendarProfileSheet(context),
          ),
        ],
      ],
    );
    final detailPane = CalendarDetailPanel(
      store: _store,
      selectedTab: _selectedTab,
      selectedDate: effectiveSelectedDate,
      nowLocal: now,
      reservations: reservations,
      reminderEnabled: _store.reminderOverrides,
      profileColors: profileColors,
      onTabChanged: (t) => setState(() => _selectedTab = t),
      onToggleReminder: (id, enabled) => _store.setReminderEnabled(id, enabled),
      onApproveReservation: _approveReservation,
      onConvertToActivity: _convertToActivity,
      onAddItem: () => _openTodoDialog(),
      onEditItem: _openTodoDialog,
    );

    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final overlayDuration = disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 220);

    Widget buildProfileOverlay({
      required bool open,
      required VoidCallback onClose,
      required double top,
      required double left,
      double? right,
    }) {
      return Stack(
        children: [
          if (open)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: onClose,
                child: const SizedBox.expand(),
              ),
            ),
          Positioned(
            top: top,
            left: left,
            right: right,
            child: AnimatedSwitcher(
              duration: overlayDuration,
              reverseDuration: disableAnimations
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.04),
                    end: Offset.zero,
                  ).animate(animation),
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.97,
                      end: 1.0,
                    ).animate(animation),
                    alignment: Alignment.topLeft,
                    child: child,
                  ),
                ),
              ),
              child: open
                  ? Material(
                      key: const ValueKey('calendar_profile_floating_menu'),
                      elevation: 12,
                      shadowColor: Theme.of(context).colorScheme.shadow
                          .withValues(alpha: 0.24),
                      borderRadius: BorderRadius.circular(TdayRadius.xl),
                      color: Colors.transparent,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: GoogleSyncBar(
                          initiallyExpanded: true,
                          onAppliedOrClosed: onClose,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(
                      key: ValueKey('calendar_profile_floating_empty'),
                    ),
            ),
          ),
        ],
      );
    }

    if (isDesktop) {
      final isProfileOpen =
          inDesktopShell && (shellCalState?.profileDropdownOpen ?? false);
      return Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TdaySpace.s24,
              TdaySpace.s24,
              TdaySpace.s24,
              20,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final fillHeight =
                    constraints.maxHeight.isFinite &&
                    constraints.maxHeight >= 520;
                return Row(
                  crossAxisAlignment: fillHeight
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 13,
                      child: SingleChildScrollView(child: calendarPane),
                    ),
                    const SizedBox(width: TdaySpace.s24),
                    Expanded(
                      flex: 7,
                      child: fillHeight
                          ? Card(
                              child: Padding(
                                padding: const EdgeInsets.all(TdaySpace.s16),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: CalendarDetailPanel(
                                        store: _store,
                                        selectedTab: _selectedTab,
                                        selectedDate: effectiveSelectedDate,
                                        nowLocal: now,
                                        reservations: reservations,
                                        reminderEnabled:
                                            _store.reminderOverrides,
                                        profileColors: profileColors,
                                        scrollableBody: true,
                                        onTabChanged: (t) =>
                                            setState(() => _selectedTab = t),
                                        onToggleReminder: (id, enabled) =>
                                            _store.setReminderEnabled(
                                              id,
                                              enabled,
                                            ),
                                        onApproveReservation:
                                            _approveReservation,
                                        onConvertToActivity: _convertToActivity,
                                        onAddItem: () => _openTodoDialog(),
                                        onEditItem: _openTodoDialog,
                                      ),
                                    ),
                                    const SizedBox(height: TdaySpace.s16),
                                    FilledButton.icon(
                                      onPressed: () => _openTodoDialog(),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(
                                          double.infinity,
                                          44,
                                        ),
                                      ),
                                      icon: const Icon(Icons.add, size: 18),
                                      label: const Text('일정 · 루틴 작성'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(TdaySpace.s16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      detailPane,
                                      const SizedBox(height: TdaySpace.s16),
                                      FilledButton.icon(
                                        onPressed: () => _openTodoDialog(),
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(
                                            double.infinity,
                                            44,
                                          ),
                                        ),
                                        icon: const Icon(Icons.add, size: 18),
                                        label: const Text('일정 · 루틴 작성'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (inDesktopShell)
            buildProfileOverlay(
              open: isProfileOpen,
              onClose: () => ref
                  .read(calendarShellProvider.notifier)
                  .closeProfileDropdown(),
              top: TdaySpace.s8,
              left: TdaySpace.s24,
            )
          else
            buildProfileOverlay(
              open: _mobileProfileMenuOpen,
              onClose: () => setState(() => _mobileProfileMenuOpen = false),
              top: 72,
              left: TdaySpace.s24,
            ),
        ],
      );
    }

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.listBottom,
          ),
          children: [calendarPane],
        ),
        buildProfileOverlay(
          open: _mobileProfileMenuOpen,
          onClose: () => setState(() => _mobileProfileMenuOpen = false),
          top: 84,
          left: TdaySpace.s16,
          right: TdaySpace.s16,
        ),
      ],
    );
  }

  void _openMobileDetailSheet({
    required DateTime selectedDate,
    required DateTime nowLocal,
    required List<Reservation> reservations,
    required Map<String, CalendarProfileColorStyle> profileColors,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.92,
        minChildSize: 0.5,
        maxChildSize: 0.96,
        expand: false,
        builder: (_, controller) => _MobileCalendarDetailSheet(
          scrollController: controller,
          initialTab: _selectedTab,
          selectedDate: selectedDate,
          nowLocal: nowLocal,
          reservations: reservations,
          profileColors: profileColors,
          onTabChanged: (t) {
            if (mounted) setState(() => _selectedTab = t);
          },
          onApproveReservation: _approveReservation,
          onConvertToActivity: _convertToActivity,
          onAddItem: () => _openTodoDialog(),
          onEditItem: _openTodoDialog,
        ),
      ),
    );
  }
}

class _MobileCalendarDetailSheet extends ConsumerStatefulWidget {
  const _MobileCalendarDetailSheet({
    required this.scrollController,
    required this.initialTab,
    required this.selectedDate,
    required this.nowLocal,
    required this.reservations,
    required this.profileColors,
    required this.onTabChanged,
    required this.onApproveReservation,
    required this.onConvertToActivity,
    required this.onAddItem,
    required this.onEditItem,
  });

  final ScrollController scrollController;
  final CalendarDetailTab initialTab;
  final DateTime selectedDate;
  final DateTime nowLocal;
  final List<Reservation> reservations;
  final Map<String, CalendarProfileColorStyle> profileColors;
  final ValueChanged<CalendarDetailTab> onTabChanged;
  final ValueChanged<Reservation> onApproveReservation;
  final ValueChanged<TodoSchedule> onConvertToActivity;
  final VoidCallback onAddItem;
  final ValueChanged<TodoSchedule> onEditItem;

  @override
  ConsumerState<_MobileCalendarDetailSheet> createState() =>
      _MobileCalendarDetailSheetState();
}

class _MobileCalendarDetailSheetState
    extends ConsumerState<_MobileCalendarDetailSheet> {
  late CalendarDetailTab _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(tdayStoreProvider);
    return SingleChildScrollView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.listBottom,
      ),
      child: CalendarDetailPanel(
        store: store,
        selectedTab: _tab,
        selectedDate: widget.selectedDate,
        nowLocal: widget.nowLocal,
        reservations: widget.reservations,
        reminderEnabled: store.reminderOverrides,
        profileColors: widget.profileColors,
        onTabChanged: (t) {
          setState(() => _tab = t);
          widget.onTabChanged(t);
        },
        onToggleReminder: (id, enabled) =>
            store.setReminderEnabled(id, enabled),
        onApproveReservation: widget.onApproveReservation,
        onConvertToActivity: widget.onConvertToActivity,
        onAddItem: widget.onAddItem,
        onEditItem: widget.onEditItem,
      ),
    );
  }
}
