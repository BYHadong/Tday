import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/services/custom_icon_processor.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import '../../../theme/tday_theme.dart' as theme show TdayTone;

/// SCR-011: Hierarchical category management with TIME/EXPENSE/BOTH tabs,
/// reorder, and 7-pastel TdayTone + icon picker.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  CategoryType _selectedType = CategoryType.time;
  String? _selectedCategoryId;
  bool _isCreatingNew = false;
  String? _creatingParentId;
  final Set<String> _expandedParentIds = {'cat_food'};

  final TextEditingController _editorNameCtrl = TextEditingController();
  CategoryType _editorType = CategoryType.time;
  TdayTone _editorTone = TdayTone.sky;
  String _editorIcon = 'label';

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) _syncSelectionForCurrentType();
    });
  }

  @override
  void dispose() {
    _editorNameCtrl.dispose();
    super.dispose();
  }

  void _syncSelectionForCurrentType() {
    final filtered = _store.categories
        .where((c) => c.type == _selectedType)
        .toList();
    if (filtered.isEmpty) {
      setState(() {
        _selectedCategoryId = null;
        _isCreatingNew = true;
        _creatingParentId = null;
        _editorNameCtrl.text = '';
        _editorType = _selectedType;
        _editorTone = TdayTone.sky;
        _editorIcon = 'label';
      });
      return;
    }
    final parents = filtered.where((c) => c.parentCategoryId == null).toList();
    for (final p in parents) {
      if (filtered.any((c) => c.parentCategoryId == p.id)) {
        _expandedParentIds.add(p.id);
      }
    }
    Category initial = parents.isNotEmpty ? parents.first : filtered.first;
    final firstChildren = filtered
        .where((c) => c.parentCategoryId == initial.id)
        .toList();
    if (firstChildren.isNotEmpty) {
      initial = firstChildren.first;
    }
    _selectCategory(initial);
  }

  void _selectCategory(Category category) {
    setState(() {
      _isCreatingNew = false;
      _creatingParentId = null;
      _selectedCategoryId = category.id;
      _editorNameCtrl.text = category.name;
      _editorType = category.type;
      _editorTone = category.tone;
      _editorIcon = category.iconName;
    });
  }

  void _startCreateCategory({String? parentId}) {
    final parent = parentId == null ? null : _store.categoryById(parentId);
    setState(() {
      _isCreatingNew = true;
      _creatingParentId = parentId;
      _selectedCategoryId = null;
      _editorNameCtrl.text = '';
      _editorType = parent?.type ?? _selectedType;
      _editorTone = parent?.tone ?? TdayTone.sky;
      _editorIcon = parent?.iconName ?? 'label';
    });
  }

  void _saveDesktopEditor() {
    final name = _editorNameCtrl.text.trim();
    if (name.isEmpty) return;
    final existing = _isCreatingNew || _selectedCategoryId == null
        ? null
        : _store.categoryById(_selectedCategoryId!);
    final id = existing?.id ?? 'cat_${DateTime.now().microsecondsSinceEpoch}';
    final saved = Category(
      id: id,
      name: name,
      type: _editorType,
      tone: _editorTone,
      iconName: _editorIcon,
      parentCategoryId: existing?.parentCategoryId ?? _creatingParentId,
      isDefault: existing?.isDefault ?? false,
    );
    _store.upsertCategory(saved);
    setState(() {
      _selectedType = _editorType;
      if (saved.parentCategoryId != null) {
        _expandedParentIds.add(saved.parentCategoryId!);
      }
    });
    _selectCategory(saved);
  }

  void _deleteDesktopSelected() {
    if (_isCreatingNew || _selectedCategoryId == null) return;
    final targetId = _selectedCategoryId!;
    _store.deleteCategory(targetId);
    _syncSelectionForCurrentType();
  }

  void _openCategoryDialog({Category? existing, String? parentId}) {
    final initialType =
        existing?.type ??
        (parentId != null
            ? (_store.categoryById(parentId)?.type ?? _selectedType)
            : _selectedType);
    showTdayAuthoringModal<void>(
      context: context,
      builder: (ctx) => _CategoryEditDialog(
        initialName: existing?.name ?? '',
        initialType: initialType,
        initialTone: existing?.tone ?? TdayTone.sky,
        initialIcon: existing?.iconName ?? 'label',
        onDelete: existing == null
            ? null
            : () => _store.deleteCategory(existing.id),
        onSave: (name, selectedType, tone, iconName) {
          final id =
              existing?.id ?? 'cat_${DateTime.now().microsecondsSinceEpoch}';
          _store.upsertCategory(
            Category(
              id: id,
              name: name,
              type: selectedType,
              tone: tone,
              iconName: iconName,
              parentCategoryId: existing?.parentCategoryId ?? parentId,
            ),
          );
          if (mounted) {
            setState(() => _selectedType = selectedType);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.sizeOf(context).width >= 1024;
    final hideAppBar = TdayDesktopShellScope.isActive(context) && isDesktop;
    return Scaffold(
      appBar: hideAppBar
          ? null
          : AppBar(
              title: const Text('카테고리 관리'),
              actions: [
                IconButton(
                  tooltip: '카테고리 추가',
                  icon: const Icon(Icons.add),
                  onPressed: () => _openCategoryDialog(),
                ),
              ],
            ),
      body: TdayStateView(
        mode: ref.watch(uiStateModeProvider),
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(tdayStoreProvider);
            final filtered = _store.categories
                .where((c) => c.type == _selectedType)
                .toList();
            final parents = filtered
                .where((c) => c.parentCategoryId == null)
                .toList();

            if (isDesktop &&
                !_isCreatingNew &&
                (_selectedCategoryId == null ||
                    !filtered.any((c) => c.id == _selectedCategoryId))) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _syncSelectionForCurrentType();
              });
            }

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isDesktop ? 1120 : double.infinity,
                ),
                child: isDesktop
                    ? Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              TdaySpace.s24,
                              TdaySpace.s24,
                              TdaySpace.s24,
                              TdaySpace.s16,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 300,
                                  child: _CategoryTypePillBar(
                                    selected: _selectedType,
                                    onChanged: (next) {
                                      setState(() => _selectedType = next);
                                      _syncSelectionForCurrentType();
                                    },
                                  ),
                                ),
                                const Spacer(),
                                FilledButton.icon(
                                  onPressed: () => _startCreateCategory(),
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text('카테고리 추가'),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: _buildDesktopMasterDetail(
                              context,
                              parents: parents,
                              filtered: filtered,
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(
                          TdaySpace.s16,
                          TdaySpace.s16,
                          TdaySpace.s16,
                          TdaySpace.listBottom,
                        ),
                        children: [
                          _CategoryTypePillBar(
                            selected: _selectedType,
                            onChanged: (next) {
                              setState(() => _selectedType = next);
                            },
                          ),
                          const SizedBox(height: TdaySpace.s16),
                          TdaySwipeTabView(
                            selectedIndex: _selectedType.index,
                            tabCount: CategoryType.values.length,
                            onSelectIndex: (idx) => setState(
                              () => _selectedType = CategoryType.values[idx],
                            ),
                            child: KeyedSubtree(
                              key: ValueKey('cat_mobile_${_selectedType.name}'),
                              child: _buildMobileList(
                                context,
                                parents: parents,
                                filtered: filtered,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDesktopMasterDetail(
    BuildContext context, {
    required List<Category> parents,
    required List<Category> filtered,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final activeCategory = _isCreatingNew || _selectedCategoryId == null
        ? null
        : _store.categoryById(_selectedCategoryId!);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s24,
        0,
        TdaySpace.s24,
        TdaySpace.s24,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 6,
            child: Card(
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.xl),
                side: BorderSide(color: cs.outlineVariant),
              ),
              child: parents.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(TdaySpace.s32),
                      child: Center(
                        child: Text(
                          '등록된 카테고리가 없습니다.',
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.symmetric(
                        vertical: TdaySpace.s8,
                      ),
                      itemCount: parents.length,
                      onReorderItem: (oldIndex, newIndex) {
                        final ids = parents.map((e) => e.id).toList();
                        final moved = ids.removeAt(oldIndex);
                        ids.insert(newIndex, moved);
                        _store.reorderCategories(ids);
                      },
                      itemBuilder: (context, idx) {
                        final parent = parents[idx];
                        final children = filtered
                            .where((c) => c.parentCategoryId == parent.id)
                            .toList();
                        final isExpanded = _expandedParentIds.contains(
                          parent.id,
                        );
                        final isParentSelected =
                            !_isCreatingNew && _selectedCategoryId == parent.id;

                        return Column(
                          key: ValueKey('parent_group_${parent.id}'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (idx > 0)
                              Divider(
                                height: 1,
                                indent: TdaySpace.s16,
                                endIndent: TdaySpace.s16,
                                color: cs.outlineVariant.withValues(alpha: 0.7),
                              ),
                            InkWell(
                              onTap: () => _selectCategory(parent),
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: TdaySpace.s8,
                                  vertical: 2,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: TdaySpace.s12,
                                  vertical: TdaySpace.s12,
                                ),
                                decoration: BoxDecoration(
                                  color: isParentSelected
                                      ? cs.primaryContainer.withValues(
                                          alpha: 0.45,
                                        )
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(
                                    TdayRadius.md,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ReorderableDragStartListener(
                                      index: idx,
                                      child: Icon(
                                        Icons.drag_indicator_rounded,
                                        size: 18,
                                        color: cs.outline,
                                      ),
                                    ),
                                    const SizedBox(width: TdaySpace.s8),
                                    TdayCategoryBadgeAvatar(
                                      tone: parent.tone,
                                      iconName: parent.iconName,
                                      categoryName: parent.name,
                                      size: 36,
                                    ),
                                    const SizedBox(width: TdaySpace.s12),
                                    Expanded(
                                      child: Text(
                                        parent.name,
                                        style: tt.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (children.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: TdaySpace.s8,
                                        ),
                                        child: Text(
                                          '${children.length}',
                                          style: tt.bodyMedium?.tabular
                                              .copyWith(
                                                color: cs.onSurfaceVariant,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: '소분류 추가',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        Icons.add_circle_outline,
                                        size: 18,
                                        color: cs.onSurfaceVariant,
                                      ),
                                      onPressed: () => _startCreateCategory(
                                        parentId: parent.id,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: isExpanded ? '접기' : '펼치기',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        isExpanded
                                            ? Icons.keyboard_arrow_up_rounded
                                            : Icons.keyboard_arrow_down_rounded,
                                        size: 20,
                                        color: cs.onSurfaceVariant,
                                      ),
                                      onPressed: () => setState(() {
                                        if (isExpanded) {
                                          _expandedParentIds.remove(parent.id);
                                        } else {
                                          _expandedParentIds.add(parent.id);
                                        }
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            AnimatedSize(
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              child: isExpanded && children.isNotEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.only(
                                        left: 28,
                                        right: TdaySpace.s12,
                                        bottom: TdaySpace.s8,
                                      ),
                                      child: Column(
                                        children: [
                                          for (final child in children)
                                            _DesktopChildCategoryRow(
                                              child: child,
                                              isSelected:
                                                  !_isCreatingNew &&
                                                  _selectedCategoryId ==
                                                      child.id,
                                              onTap: () =>
                                                  _selectCategory(child),
                                              onDelete: () {
                                                _store.deleteCategory(child.id);
                                                if (_selectedCategoryId ==
                                                    child.id) {
                                                  _syncSelectionForCurrentType();
                                                }
                                              },
                                            ),
                                        ],
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(width: TdaySpace.s24),
          Expanded(
            flex: 4,
            child: SingleChildScrollView(
              child: Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(TdayRadius.xl),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(TdaySpace.s24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _isCreatingNew
                            ? (_creatingParentId == null
                                  ? '새 카테고리 추가'
                                  : '새 소분류 추가')
                            : '‘${activeCategory?.name ?? _editorNameCtrl.text}’ 카테고리 편집',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s16),
                      Text(
                        '카테고리 이름',
                        style: tt.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      TextField(
                        key: const ValueKey('category_editor_name_field'),
                        controller: _editorNameCtrl,
                        maxLength: 24,
                        maxLengthEnforcement: MaxLengthEnforcement.enforced,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '카테고리 이름 입력',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: TdaySpace.s12,
                            vertical: TdaySpace.s12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(TdayRadius.md),
                          ),
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s16),
                      Text(
                        '유형 구분',
                        style: tt.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      _CategoryTypePillBar(
                        selected: _editorType,
                        showSelectedCheck: false,
                        onChanged: (next) => setState(() => _editorType = next),
                      ),
                      const SizedBox(height: TdaySpace.s16),
                      Text(
                        '색상 (7가지 파스텔)',
                        style: tt.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      _PastelSwatchRow(
                        selectedTone: _editorTone,
                        onSelect: (t) => setState(() => _editorTone = t),
                      ),
                      const SizedBox(height: TdaySpace.s16),
                      Text(
                        '아이콘 선택',
                        style: tt.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: TdaySpace.s8),
                      _IconGridPicker(
                        selectedIcon: _editorIcon,
                        onSelect: (key) => setState(() => _editorIcon = key),
                      ),
                      const SizedBox(height: TdaySpace.s24),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: _isCreatingNew
                                ? null
                                : _deleteDesktopSelected,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(88, 44),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  TdayRadius.md,
                                ),
                              ),
                            ),
                            child: const Text('삭제'),
                          ),
                          const SizedBox(width: TdaySpace.s12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _saveDesktopEditor,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    TdayRadius.md,
                                  ),
                                ),
                              ),
                              child: const Text('변경사항 저장'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileList(
    BuildContext context, {
    required List<Category> parents,
    required List<Category> filtered,
  }) {
    if (parents.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: TdaySpace.s32),
        child: Center(child: Text('등록된 카테고리가 없습니다.')),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final parent in parents)
          _CategoryParentCard(
            parent: parent,
            children: filtered
                .where((c) => c.parentCategoryId == parent.id)
                .toList(),
            onEdit: (c) => _openCategoryDialog(existing: c),
            onAddChild: () => _openCategoryDialog(parentId: parent.id),
            onDelete: (id) => _store.deleteCategory(id),
          ),
      ],
    );
  }
}

class _CategoryTypePillBar extends StatelessWidget {
  const _CategoryTypePillBar({
    required this.selected,
    required this.onChanged,
    this.showSelectedCheck = true,
  });

  final CategoryType selected;
  final ValueChanged<CategoryType> onChanged;
  final bool showSelectedCheck;

  @override
  Widget build(BuildContext context) {
    return TdayPillTabBar<CategoryType>(
      items: const [
        TdayPillTabItem(value: CategoryType.time, label: '시간'),
        TdayPillTabItem(value: CategoryType.expense, label: '지출'),
        TdayPillTabItem(value: CategoryType.both, label: '공통'),
      ],
      selected: selected,
      onChanged: onChanged,
    );
  }
}

class _DesktopChildCategoryRow extends StatelessWidget {
  const _DesktopChildCategoryRow({
    required this.child,
    required this.isSelected,
    required this.onTap,
    required this.onDelete,
  });

  final Category child;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TdayRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TdaySpace.s12,
          vertical: TdaySpace.s8,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? cs.primaryContainer.withValues(alpha: 0.7)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(TdayRadius.md),
        ),
        child: Row(
          children: [
            Icon(Icons.drag_indicator_rounded, size: 16, color: cs.outline),
            const SizedBox(width: TdaySpace.s12),
            TdayCategoryIcon(
              iconName: child.iconName,
              categoryName: child.name,
              size: 18,
              color: isSelected ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: TdaySpace.s12),
            Expanded(
              child: Text(
                child.name,
                style: tt.bodyMedium?.copyWith(
                  color: isSelected ? cs.onPrimaryContainer : cs.onSurface,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '소분류 메뉴',
              onSelected: (v) {
                if (v == 'edit') onTap();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('편집')),
                PopupMenuItem(value: 'delete', child: Text('삭제')),
              ],
              icon: Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PastelSwatchRow extends StatelessWidget {
  const _PastelSwatchRow({required this.selectedTone, required this.onSelect});

  final TdayTone selectedTone;
  final ValueChanged<TdayTone> onSelect;

  @override
  Widget build(BuildContext context) {
    final tday = context.tdayColors;
    final cs = Theme.of(context).colorScheme;

    return Wrap(
      spacing: TdaySpace.s8,
      runSpacing: TdaySpace.s8,
      children: [
        for (final t in TdayTone.values)
          InkWell(
            key: ValueKey('category_swatch_${t.name}'),
            onTap: () => onSelect(t),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: tday.pastel(theme.TdayTone.values[t.index]),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selectedTone == t
                      ? cs.primary
                      : cs.outlineVariant.withValues(alpha: 0.4),
                  width: selectedTone == t ? 2 : 1,
                ),
              ),
              child: selectedTone == t
                  ? Icon(Icons.check_rounded, size: 18, color: tday.onPastel)
                  : null,
            ),
          ),
      ],
    );
  }
}

class _IconGridPicker extends StatelessWidget {
  const _IconGridPicker({required this.selectedIcon, required this.onSelect});

  final String selectedIcon;
  final ValueChanged<String> onSelect;

  Future<void> _pickAndAddCustomIcon(BuildContext context) async {
    try {
      Uint8List? bytes;
      final isDesktop =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.macOS ||
              defaultTargetPlatform == TargetPlatform.linux);
      if (isDesktop) {
        final files = await FilePicker.pickFiles(type: FileType.image);
        final path = files.firstOrNull?.path;
        if (path != null && path.isNotEmpty) {
          bytes = await File(path).readAsBytes();
        }
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        if (picked != null) {
          bytes = await picked.readAsBytes();
        }
      }
      if (bytes == null || bytes.isEmpty) return;
      final customKey = await CustomCategoryIconProcessor.saveCustomIconBytes(
        bytes,
      );
      onSelect(customKey);
    } catch (_) {
      if (!context.mounted) return;
      showTdaySnackBar(context, message: '커스텀 아이콘 이미지를 처리하지 못했습니다.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final specs = TdayCategoryIconCatalog.all;
    final customKeys = <String>{
      ...CustomCategoryIconRegistry.listCustomIconKeys(),
      if (selectedIcon.startsWith('custom:')) selectedIcon,
    }.toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = ((constraints.maxWidth - (TdaySpace.s8 * 3)) / 4)
            .clamp(48.0, 88.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 152),
              child: SingleChildScrollView(
                primary: false,
                child: Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  children: [
                    for (final spec in specs)
                      InkWell(
                        key: ValueKey('category_icon_${spec.key}'),
                        onTap: () => onSelect(spec.key),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: tileWidth,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selectedIcon == spec.key
                                ? cs.primaryContainer.withValues(alpha: 0.7)
                                : cs.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selectedIcon == spec.key
                                  ? cs.primary
                                  : cs.outlineVariant,
                              width: selectedIcon == spec.key ? 1.5 : 1,
                            ),
                          ),
                          child: TdayCategoryIcon(
                            iconName: spec.key,
                            size: 20,
                            color: selectedIcon == spec.key
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    for (final cKey in customKeys)
                      InkWell(
                        key: ValueKey('category_icon_$cKey'),
                        onTap: () => onSelect(cKey),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: tileWidth,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selectedIcon == cKey
                                ? cs.primaryContainer.withValues(alpha: 0.7)
                                : cs.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selectedIcon == cKey
                                  ? cs.primary
                                  : cs.outlineVariant,
                              width: selectedIcon == cKey ? 1.5 : 1,
                            ),
                          ),
                          child: TdayCategoryIcon(iconName: cKey, size: 22),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            OutlinedButton.icon(
              key: const ValueKey('add_custom_category_icon_btn'),
              onPressed: () => _pickAndAddCustomIcon(context),
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('+ 이미지 아이콘 추가 (24dp 비율 유지)'),
            ),
          ],
        );
      },
    );
  }
}

class _CategoryParentCard extends StatelessWidget {
  const _CategoryParentCard({
    required this.parent,
    required this.children,
    required this.onEdit,
    required this.onAddChild,
    required this.onDelete,
  });

  final Category parent;
  final List<Category> children;
  final ValueChanged<Category> onEdit;
  final VoidCallback onAddChild;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TdayColors>();
    return Card(
      margin: const EdgeInsets.only(bottom: TdaySpace.s12),
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TdayCategoryBadgeAvatar(
                  tone: parent.tone,
                  iconName: parent.iconName,
                  categoryName: parent.name,
                  size: 32,
                ),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    parent.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: '소분류 추가',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: onAddChild,
                ),
                IconButton(
                  tooltip: '수정',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => onEdit(parent),
                ),
                IconButton(
                  tooltip: '삭제',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => onDelete(parent.id),
                ),
              ],
            ),
            if (children.isNotEmpty) ...[
              const SizedBox(height: TdaySpace.s8),
              Wrap(
                spacing: TdaySpace.s8,
                runSpacing: TdaySpace.s8,
                children: children
                    .map(
                      (c) => InputChip(
                        avatar: TdayCategoryIcon(
                          iconName: c.iconName,
                          categoryName: c.name,
                          size: 16,
                          color: colors?.onPastel,
                        ),
                        label: Text(c.name),
                        backgroundColor: colors?.pastel(
                          theme.TdayTone.values[c.tone.index],
                        ),
                        onPressed: () => onEdit(c),
                        onDeleted: () => onDelete(c.id),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryEditDialog extends StatefulWidget {
  const _CategoryEditDialog({
    required this.initialName,
    required this.initialType,
    required this.initialTone,
    required this.initialIcon,
    this.onDelete,
    required this.onSave,
  });

  final String initialName;
  final CategoryType initialType;
  final TdayTone initialTone;
  final String initialIcon;
  final VoidCallback? onDelete;
  final void Function(
    String name,
    CategoryType type,
    TdayTone tone,
    String icon,
  )
  onSave;

  @override
  State<_CategoryEditDialog> createState() => _CategoryEditDialogState();
}

class _CategoryEditDialogState extends State<_CategoryEditDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initialName,
  );
  late CategoryType _type = widget.initialType;
  late TdayTone _tone = widget.initialTone;
  late String _icon = widget.initialIcon;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    widget.onSave(name, _type, _tone, _icon);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return TdayAuthoringShell(
      heroIcon: Icons.category_outlined,
      title: widget.initialName.isEmpty ? '카테고리 추가' : '카테고리 수정',
      subtitle: '이름·유형·파스텔 톤과 아이콘을 설정하세요',
      headerTrailing: TdayCategoryBadgeAvatar(
        tone: _tone,
        iconName: _icon,
        categoryName: _nameController.text,
        size: 38,
      ),
      leadingFooterAction: widget.onDelete == null
          ? null
          : TdayAuthoringDestructiveButton(
              label: '카테고리 삭제',
              tooltip: '카테고리 삭제',
              onPressed: () {
                widget.onDelete!();
                Navigator.of(context).pop();
              },
            ),
      submitLabel: '저장',
      onSubmit: _submit,
      children: [
        TdayAuthoringSectionCard(
          icon: Icons.label_outline,
          title: '이름 및 유형',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                maxLength: 24,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                buildCounter: (
                  _, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
                onChanged: (_) => setState(() {}),
                decoration: TdayAuthoringInputDecoration.of(
                  context,
                  hintText: '카테고리 이름',
                  prefixIcon: Icons.edit_outlined,
                ),
              ),
              const SizedBox(height: TdaySpace.s12),
              _CategoryTypePillBar(
                selected: _type,
                showSelectedCheck: false,
                onChanged: (next) => setState(() => _type = next),
              ),
            ],
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.palette_outlined,
          title: '파스텔 색상',
          badgeText: '7종',
          child: _PastelSwatchRow(
            selectedTone: _tone,
            onSelect: (t) => setState(() => _tone = t),
          ),
        ),
        TdayAuthoringSectionCard(
          icon: Icons.interests_outlined,
          title: '아이콘',
          badgeText: '${TdayCategoryIconCatalog.all.length}종',
          child: _IconGridPicker(
            selectedIcon: _icon,
            onSelect: (key) => setState(() => _icon = key),
          ),
        ),
      ],
    );
  }
}
