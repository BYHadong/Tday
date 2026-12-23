import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import 'calendar_profile_palette.dart';
import 'calendar_schedule_grouping.dart';

/// Profile summary entry passed to [ScheduleFilterDialog].
typedef ScheduleFilterProfileOption = ({
  String key,
  String label,
  Color accent,
  bool isPrimary,
  int count,
});

/// Opens the detailed filter & sort dialog for the Calendar `예정` tab.
Future<ScheduleFilterConfig?> showScheduleFilterDialog(
  BuildContext context, {
  required ScheduleFilterConfig initialConfig,
  required List<ScheduleFilterProfileOption> availableProfiles,
  required Map<ScheduleDetailCategory, int> categoryCounts,
  required List<ScheduleSeriesGroup> allGroups,
  required List<Reservation> upcomingReservations,
  required Map<String, CalendarProfileColorStyle> profileColors,
  String? primaryCalendarId,
}) {
  return showTdayAuthoringModal<ScheduleFilterConfig>(
    context: context,
    builder: (_) => ScheduleFilterDialog(
      initialConfig: initialConfig,
      availableProfiles: availableProfiles,
      categoryCounts: categoryCounts,
      allGroups: allGroups,
      upcomingReservations: upcomingReservations,
      profileColors: profileColors,
      primaryCalendarId: primaryCalendarId,
    ),
  );
}

/// Detailed filter & sort modal for the Calendar `예정` tab.
class ScheduleFilterDialog extends StatefulWidget {
  const ScheduleFilterDialog({
    super.key,
    required this.initialConfig,
    required this.availableProfiles,
    required this.categoryCounts,
    required this.allGroups,
    required this.upcomingReservations,
    required this.profileColors,
    this.primaryCalendarId,
  });

  final ScheduleFilterConfig initialConfig;
  final List<ScheduleFilterProfileOption> availableProfiles;
  final Map<ScheduleDetailCategory, int> categoryCounts;
  final List<ScheduleSeriesGroup> allGroups;
  final List<Reservation> upcomingReservations;
  final Map<String, CalendarProfileColorStyle> profileColors;
  final String? primaryCalendarId;

  @override
  State<ScheduleFilterDialog> createState() => _ScheduleFilterDialogState();
}

class _ScheduleFilterDialogState extends State<ScheduleFilterDialog> {
  late ScheduleSortOrder _sortOrder;
  late Set<String> _selectedProfiles;
  late Set<ScheduleDetailCategory> _selectedCategories;

  @override
  void initState() {
    super.initState();
    _sortOrder = widget.initialConfig.sortOrder;
    _selectedProfiles = Set<String>.from(
      widget.initialConfig.selectedProfileKeys,
    );
    _selectedCategories = Set<ScheduleDetailCategory>.from(
      widget.initialConfig.selectedCategories,
    );
  }

  ScheduleFilterConfig _buildConfig() {
    final allKeys = widget.availableProfiles.map((p) => p.key).toSet();
    final normalizedProfiles =
        _selectedProfiles.isEmpty ||
            (allKeys.isNotEmpty && _selectedProfiles.containsAll(allKeys))
        ? const <String>{}
        : Set<String>.from(_selectedProfiles);
    return ScheduleFilterConfig(
      sortOrder: _sortOrder,
      selectedProfileKeys: normalizedProfiles,
      selectedCategories: Set<ScheduleDetailCategory>.from(_selectedCategories),
    );
  }

  int _previewMatchingCount() {
    final sections = buildProfileScheduleSections(
      allGroups: widget.allGroups,
      upcomingReservations: widget.upcomingReservations,
      profileColors: widget.profileColors,
      filterConfig: _buildConfig(),
      primaryCalendarId: widget.primaryCalendarId,
    );
    return sections.fold<int>(0, (sum, s) => sum + s.totalCount);
  }

  void _resetAll() {
    setState(() {
      _sortOrder = ScheduleSortOrder.nearestDate;
      _selectedProfiles.clear();
      _selectedCategories.clear();
    });
  }

  void _toggleProfile(String key) {
    final allKeys = widget.availableProfiles.map((p) => p.key).toSet();
    setState(() {
      if (_selectedProfiles.isEmpty) {
        // Switching from "all" to all-except-tapped, or selecting one?
        // When user taps a profile from "all selected", isolate or toggle cleanly:
        _selectedProfiles = {key};
      } else if (_selectedProfiles.contains(key)) {
        _selectedProfiles.remove(key);
        if (_selectedProfiles.isEmpty) {
          // Keep empty => represents all profiles again.
          _selectedProfiles = {};
        }
      } else {
        _selectedProfiles.add(key);
        if (allKeys.isNotEmpty && _selectedProfiles.containsAll(allKeys)) {
          _selectedProfiles.clear();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final matchCount = _previewMatchingCount();
    final allProfilesSelected = _selectedProfiles.isEmpty;

    return TdayAuthoringShell(
      heroIcon: Icons.tune_rounded,
      title: '예정 상세 필터 · 정렬',
      subtitle: '정렬 기준, 캘린더 프로필, 세부 카테고리를 조합해 예정을 정리합니다',
      leadingFooterAction: TextButton.icon(
        key: const ValueKey('schedule_filter_reset_btn'),
        onPressed: _resetAll,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: TdaySpace.s8),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.restart_alt_rounded, size: 16),
        label: const Text('초기화'),
      ),
      submitLabel: '적용 ($matchCount건)',
      onSubmit: () => Navigator.of(context).pop(_buildConfig()),
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.sort_rounded,
          title: '정렬 기준',
          child: Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              for (final order in ScheduleSortOrder.values)
                ChoiceChip(
                  key: ValueKey('schedule_filter_sort_${order.name}'),
                  label: Text(order.label),
                  selected: _sortOrder == order,
                  onSelected: (_) => setState(() => _sortOrder = order),
                ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.account_circle_outlined,
          title: '캘린더 프로필',
          badgeText: allProfilesSelected
              ? '전체 ${widget.availableProfiles.length}개'
              : '${_selectedProfiles.length}/${widget.availableProfiles.length}개',
          trailing: TextButton(
            key: const ValueKey('schedule_filter_profile_all_btn'),
            onPressed: () => setState(() => _selectedProfiles.clear()),
            child: const Text('전체 보기'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.availableProfiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: TdaySpace.s8),
                  child: Text(
                    '표시할 프로필이 없습니다.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                )
              else
                for (var i = 0; i < widget.availableProfiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: TdaySpace.s4),
                  _FilterProfileRow(
                    key: ValueKey(
                      'schedule_filter_profile_${widget.availableProfiles[i].key}',
                    ),
                    option: widget.availableProfiles[i],
                    selected:
                        allProfilesSelected ||
                        _selectedProfiles.contains(
                          widget.availableProfiles[i].key,
                        ),
                    onTap: () =>
                        _toggleProfile(widget.availableProfiles[i].key),
                  ),
                ],
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.category_outlined,
          title: '카테고리 · 유형',
          badgeText: _selectedCategories.isEmpty
              ? '전체'
              : '${_selectedCategories.length}개 선택',
          child: Wrap(
            spacing: TdaySpace.s8,
            runSpacing: TdaySpace.s8,
            children: [
              FilterChip(
                key: const ValueKey('schedule_filter_cat_all'),
                label: const Text('전체'),
                selected: _selectedCategories.isEmpty,
                onSelected: (_) => setState(() => _selectedCategories.clear()),
              ),
              for (final cat in ScheduleDetailCategory.values)
                FilterChip(
                  key: ValueKey('schedule_filter_cat_${cat.name}'),
                  avatar: Icon(cat.icon, size: 15),
                  label: Text(
                    '${cat.label} (${widget.categoryCounts[cat] ?? 0})',
                  ),
                  selected: _selectedCategories.contains(cat),
                  onSelected: (checked) {
                    setState(() {
                      if (checked) {
                        _selectedCategories.add(cat);
                      } else {
                        _selectedCategories.remove(cat);
                      }
                    });
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterProfileRow extends StatelessWidget {
  const _FilterProfileRow({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ScheduleFilterProfileOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected
          ? cs.primaryContainer.withValues(alpha: 0.28)
          : cs.surface,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: TdaySpace.s12,
            vertical: TdaySpace.s8,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TdayRadius.md),
            border: Border.all(
              color: selected ? cs.primary : cs.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 20,
                color: selected ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: TdaySpace.s8),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: option.accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: TdaySpace.s8),
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (option.isPrimary) ...[
                const SizedBox(width: TdaySpace.s4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer,
                    borderRadius: BorderRadius.circular(TdayRadius.xs),
                  ),
                  child: Text(
                    '기본',
                    style: tt.labelSmall?.copyWith(
                      color: cs.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: TdaySpace.s8),
              Text(
                '${option.count}건',
                style: tt.labelMedium?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
