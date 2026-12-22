import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/cloud_backup/cloud_backup_providers.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../theme/tday_theme.dart';
import '../data/integration_settings.dart';
import 'brand_service_icons.dart';

/// Selectable Google integration services shown in the multi-select dropdown.
enum GoogleServiceOption {
  calendar(
    label: 'Google 캘린더',
    shortLabel: '캘린더',
    description: '일정 양방향 동기화',
    icon: Icons.event_available_outlined,
    requestScopes: OAuthScopes.googleCalendar,
    requiredCheckScopes: OAuthScopes.googleCalendarEvents,
  ),
  tasks(
    label: 'Google Tasks',
    shortLabel: 'Tasks',
    description: '할 일 양방향 동기화',
    icon: Icons.task_alt_outlined,
    requestScopes: OAuthScopes.googleTasks,
    requiredCheckScopes: OAuthScopes.googleTasks,
  ),
  driveBackup(
    label: 'Google Drive 백업',
    shortLabel: 'Drive 백업',
    description: '암호화 백업(.tdayenc) 저장',
    icon: Icons.cloud_upload_outlined,
    requestScopes: OAuthScopes.googleDrive,
    requiredCheckScopes: OAuthScopes.googleDrive,
  ),
  gmailSuggestions(
    label: 'Gmail 일정 추천',
    shortLabel: 'Gmail 추천',
    description: '최근 메일 일정 후보 추출 (읽기 전용)',
    icon: Icons.mark_email_read_outlined,
    requestScopes: OAuthScopes.gmailReadonly,
    requiredCheckScopes: OAuthScopes.gmailReadonly,
  );

  const GoogleServiceOption({
    required this.label,
    required this.shortLabel,
    required this.description,
    required this.icon,
    required this.requestScopes,
    required this.requiredCheckScopes,
  });

  final String label;
  final String shortLabel;
  final String description;
  final IconData icon;
  final Set<String> requestScopes;
  final Set<String> requiredCheckScopes;

  static const Set<GoogleServiceOption> defaultInitialSelection = {
    GoogleServiceOption.calendar,
    GoogleServiceOption.tasks,
  };

  static Set<GoogleServiceOption> fromSettings(
    IntegrationSettings settings, {
    bool? driveEnabledOverride,
  }) {
    final driveOn = driveEnabledOverride ?? settings.googleDriveBackupEnabled;
    return {
      if (settings.googleCalendarEnabled) GoogleServiceOption.calendar,
      if (settings.googleTasksEnabled) GoogleServiceOption.tasks,
      if (driveOn) GoogleServiceOption.driveBackup,
      if (settings.gmailSuggestionsEnabled)
        GoogleServiceOption.gmailSuggestions,
    };
  }

  static Set<String> requestScopesFor(Set<GoogleServiceOption> selected) {
    return {
      ...OAuthScopes.googleBase,
      for (final option in selected) ...option.requestScopes,
    };
  }

  bool isGrantedIn(OAuthAccount? account) {
    if (account == null) return false;
    return OAuthScopes.hasAllScopes(account.grantedScopes, requiredCheckScopes);
  }

  static String summaryText(Set<GoogleServiceOption> selected) {
    if (selected.isEmpty) {
      return '연동 서비스 미선택 (기본 계정만 연결)';
    }
    if (selected.length == GoogleServiceOption.values.length) {
      return '전체 선택됨 (캘린더 · Tasks · Drive 백업 · Gmail 추천)';
    }
    final ordered = [
      for (final option in GoogleServiceOption.values)
        if (selected.contains(option)) option.shortLabel,
    ];
    return '${ordered.join(' · ')} (${selected.length}개 선택)';
  }
}

/// Signs in / requests missing scopes for [selected] and applies all 4 flags
/// in a single flow, then triggers Calendar/Tasks sync if enabled.
Future<OAuthAccount?> applyGoogleServiceSelection({
  required WidgetRef ref,
  required Set<GoogleServiceOption> selected,
  bool forceReauth = false,
}) async {
  final session = ref.read(googleOAuthSessionProvider);
  final currentAcc = await session.currentAccount();
  final missingSelected = selected
      .where((option) => !option.isGrantedIn(currentAcc))
      .toSet();
  final shouldSignIn =
      forceReauth || currentAcc == null || missingSelected.isNotEmpty;

  OAuthAccount? signedIn = currentAcc;
  if (shouldSignIn) {
    final scopesToRequest = (currentAcc == null || forceReauth)
        ? GoogleServiceOption.requestScopesFor(selected)
        : <String>{
            for (final option in missingSelected) ...option.requestScopes,
          };
    signedIn = await session.signIn(scopes: scopesToRequest);
  }

  final notifier = ref.read(integrationSettingsProvider.notifier);
  final previous = await notifier.ensureLoaded();
  final wantCal = selected.contains(GoogleServiceOption.calendar);
  final wantTasks = selected.contains(GoogleServiceOption.tasks);
  final wantDrive = selected.contains(GoogleServiceOption.driveBackup);
  final wantGmail = selected.contains(GoogleServiceOption.gmailSuggestions);

  await ref
      .read(cloudBackupSchedulerProvider.notifier)
      .setTargetEnabled(
        CloudBackupTargetId.googleDrive,
        wantDrive,
        syncSettings: true,
      );
  if (previous.googleCalendarEnabled != wantCal) {
    await notifier.setGoogleCalendarEnabled(wantCal);
  }
  if (previous.googleTasksEnabled != wantTasks) {
    await notifier.setGoogleTasksEnabled(wantTasks);
  }
  if (previous.gmailSuggestionsEnabled != wantGmail) {
    await notifier.setGmailSuggestionsEnabled(wantGmail);
  }

  ref.read(googleSyncControllerProvider.notifier).clearError();
  if (wantCal || wantTasks) {
    unawaited(
      ref
          .read(googleSyncControllerProvider.notifier)
          .syncAll(calendarEnabled: wantCal, tasksEnabled: wantTasks),
    );
  }
  return signedIn;
}

/// Inline downward checklist of all 4 Google integration options.
class GoogleInlineServiceChecklist extends StatelessWidget {
  const GoogleInlineServiceChecklist({
    super.key,
    required this.selected,
    required this.activeSet,
    required this.account,
    required this.busy,
    required this.onChanged,
    this.itemKeyPrefix = 'google_dropdown_item',
    this.onCollapse,
    this.collapseButtonKey,
    this.collapseLabel = '접기',
    this.onApply,
    this.applyButtonKey,
    this.applyLabel,
  });

  final Set<GoogleServiceOption> selected;
  final Set<GoogleServiceOption> activeSet;
  final OAuthAccount? account;
  final bool busy;
  final ValueChanged<Set<GoogleServiceOption>> onChanged;
  final String itemKeyPrefix;
  final VoidCallback? onCollapse;
  final Key? collapseButtonKey;
  final String collapseLabel;
  final VoidCallback? onApply;
  final Key? applyButtonKey;
  final String? applyLabel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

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
                    '연동할 Google 항목 (4개)',
                    style: text.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => onChanged(GoogleServiceOption.values.toSet()),
                  child: const Text('전체 선택'),
                ),
                TextButton(
                  onPressed: busy ? null : () => onChanged({}),
                  child: const Text('초기화'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final option in GoogleServiceOption.values)
            _DropdownCheckItem(
              key: ValueKey('${itemKeyPrefix}_${option.name}'),
              width: double.infinity,
              value: selected.contains(option),
              enabled: !busy,
              brandKind: _brandKindFor(option),
              title: option.label,
              subtitle: option.description,
              trailing: _OptionStatusBadge(
                option: option,
                selected: selected.contains(option),
                activeInSettings: activeSet.contains(option),
                account: account,
              ),
              onChanged: (checked) {
                final next = Set<GoogleServiceOption>.from(selected);
                if (checked) {
                  next.add(option);
                } else {
                  next.remove(option);
                }
                onChanged(next);
              },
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
                    '${selected.length}개 선택됨',
                    style: text.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                if (onCollapse != null)
                  TextButton(
                    key: collapseButtonKey,
                    onPressed: onCollapse,
                    child: Text(collapseLabel),
                  ),
                if (onApply != null && applyLabel != null) ...[
                  const SizedBox(width: TdaySpace.s8),
                  FilledButton.tonal(
                    key: applyButtonKey,
                    onPressed: busy ? null : onApply,
                    child: Text(applyLabel!),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-width inline expandable multi-select box for choosing Google integrations.
class GoogleServiceDropdownBox extends StatefulWidget {
  const GoogleServiceDropdownBox({
    super.key,
    required this.selected,
    required this.activeSettings,
    required this.account,
    required this.busy,
    required this.onChanged,
    this.onQuickApply,
    this.quickApplyLabel,
  });

  final Set<GoogleServiceOption> selected;
  final IntegrationSettings activeSettings;
  final OAuthAccount? account;
  final bool busy;
  final ValueChanged<Set<GoogleServiceOption>> onChanged;
  final VoidCallback? onQuickApply;
  final String? quickApplyLabel;

  @override
  State<GoogleServiceDropdownBox> createState() =>
      _GoogleServiceDropdownBoxState();
}

class _GoogleServiceDropdownBoxState extends State<GoogleServiceDropdownBox> {
  bool _isOpen = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final activeSet = GoogleServiceOption.fromSettings(widget.activeSettings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: const Key('google_service_dropdown_trigger'),
          borderRadius: BorderRadius.circular(TdayRadius.md),
          onTap: widget.busy ? null : () => setState(() => _isOpen = !_isOpen),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s12,
              vertical: TdaySpace.s12,
            ),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(TdayRadius.md),
              border: Border.all(color: _isOpen ? cs.primary : cs.outline),
            ),
            child: Row(
              children: [
                Icon(Icons.checklist_rtl_rounded, size: 20, color: cs.primary),
                const SizedBox(width: TdaySpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '연동할 Google 항목 (복수 선택)',
                        style: text.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        GoogleServiceOption.summaryText(widget.selected),
                        style: text.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TdaySpace.s8),
                Icon(
                  _isOpen
                      ? Icons.arrow_drop_up_rounded
                      : Icons.arrow_drop_down_rounded,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: _isOpen
              ? Padding(
                  padding: const EdgeInsets.only(top: TdaySpace.s8),
                  child: GoogleInlineServiceChecklist(
                    selected: widget.selected,
                    activeSet: activeSet,
                    account: widget.account,
                    busy: widget.busy,
                    onChanged: widget.onChanged,
                    itemKeyPrefix: 'google_dropdown_item',
                    collapseButtonKey: const Key('google_dropdown_done_button'),
                    collapseLabel: '선택 완료',
                    onCollapse: () => setState(() => _isOpen = false),
                    onApply: widget.onQuickApply == null
                        ? null
                        : () {
                            setState(() => _isOpen = false);
                            widget.onQuickApply!();
                          },
                    applyLabel: widget.quickApplyLabel,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        if (!_isOpen && widget.selected.isNotEmpty) ...[
          const SizedBox(height: TdaySpace.s8),
          Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s4,
            children: [
              for (final option in GoogleServiceOption.values)
                if (widget.selected.contains(option))
                  InputChip(
                    avatar: TdayBrandServiceBadge(
                      kind: _brandKindFor(option),
                      size: 20,
                    ),
                    label: Text(option.shortLabel),
                    onDeleted: widget.busy
                        ? null
                        : () {
                            final next = Set<GoogleServiceOption>.from(
                              widget.selected,
                            )..remove(option);
                            widget.onChanged(next);
                          },
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

class _OptionStatusBadge extends StatelessWidget {
  const _OptionStatusBadge({
    required this.option,
    required this.selected,
    required this.activeInSettings,
    required this.account,
  });

  final GoogleServiceOption option;
  final bool selected;
  final bool activeInSettings;
  final OAuthAccount? account;

  @override
  Widget build(BuildContext context) {
    if (account == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final granted = option.isGrantedIn(account);

    if (activeInSettings && granted) {
      return Text('연동됨', style: text.labelSmall?.copyWith(color: cs.primary));
    }
    if (selected && !granted) {
      return Text('권한 필요', style: text.labelSmall?.copyWith(color: cs.error));
    }
    return const SizedBox.shrink();
  }
}

class _DropdownCheckItem extends StatelessWidget {
  const _DropdownCheckItem({
    super.key,
    required this.value,
    required this.enabled,
    required this.brandKind,
    required this.title,
    required this.subtitle,
    required this.onChanged,
    this.width,
    this.trailing,
  });

  final bool value;
  final bool enabled;
  final BrandServiceKind brandKind;
  final String title;
  final String subtitle;
  final ValueChanged<bool> onChanged;
  final double? width;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: TdaySpace.s8,
        vertical: TdaySpace.s4,
      ),
      child: Row(
        mainAxisSize: width != null ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Checkbox(
            value: value,
            onChanged: enabled ? (v) => onChanged(v ?? false) : null,
          ),
          TdayBrandServiceBadge(kind: brandKind, size: 28),
          const SizedBox(width: TdaySpace.s8),
          if (width != null)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: text.bodyMedium),
                  Text(
                    subtitle,
                    style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 210),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: text.bodyMedium),
                  Text(
                    subtitle,
                    style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          if (trailing != null) ...[
            const SizedBox(width: TdaySpace.s8),
            trailing!,
          ],
        ],
      ),
    );

    return InkWell(
      onTap: enabled ? () => onChanged(!value) : null,
      child: width != null ? SizedBox(width: width, child: content) : content,
    );
  }
}

BrandServiceKind _brandKindFor(GoogleServiceOption option) => switch (option) {
  GoogleServiceOption.calendar => BrandServiceKind.googleCalendar,
  GoogleServiceOption.tasks => BrandServiceKind.googleTasks,
  GoogleServiceOption.driveBackup => BrandServiceKind.googleDrive,
  GoogleServiceOption.gmailSuggestions => BrandServiceKind.gmail,
};
