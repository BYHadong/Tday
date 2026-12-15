import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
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

  void _openCategoryDialog({Category? existing, String? parentId}) {
    final initialType =
        existing?.type ??
        (parentId != null
            ? (_store.categoryById(parentId)?.type ?? _selectedType)
            : _selectedType);
    showDialog<void>(
      context: context,
      builder: (ctx) => _CategoryEditDialog(
        initialName: existing?.name ?? '',
        initialType: initialType,
        initialTone: existing?.tone ?? TdayTone.sky,
        initialIcon: existing?.iconName ?? 'label',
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
    return Scaffold(
      appBar: AppBar(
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

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(TdaySpace.s16),
                  child: SegmentedButton<CategoryType>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: CategoryType.time,
                        label: Text('시간', maxLines: 1, softWrap: false),
                      ),
                      ButtonSegment(
                        value: CategoryType.expense,
                        label: Text('지출', maxLines: 1, softWrap: false),
                      ),
                      ButtonSegment(
                        value: CategoryType.both,
                        label: Text('공통', maxLines: 1, softWrap: false),
                      ),
                    ],
                    selected: {_selectedType},
                    onSelectionChanged: (s) =>
                        setState(() => _selectedType = s.first),
                  ),
                ),
                Expanded(
                  child: parents.isEmpty
                      ? const Center(child: Text('등록된 카테고리가 없습니다.'))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                            TdaySpace.s16,
                            0,
                            TdaySpace.s16,
                            TdaySpace.listBottom,
                          ),
                          itemCount: parents.length,
                          itemBuilder: (context, idx) {
                            final parent = parents[idx];
                            final children = _store.categories
                                .where((c) => c.parentCategoryId == parent.id)
                                .toList();
                            return _CategoryParentCard(
                              parent: parent,
                              children: children,
                              onEdit: (c) => _openCategoryDialog(existing: c),
                              onAddChild: () =>
                                  _openCategoryDialog(parentId: parent.id),
                              onDelete: (id) => _store.deleteCategory(id),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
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
                CircleAvatar(
                  radius: 14,
                  backgroundColor: colors?.pastel(
                    theme.TdayTone.values[parent.tone.index],
                  ),
                  child: Icon(
                    Icons.folder_outlined,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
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
    required this.onSave,
  });

  final String initialName;
  final CategoryType initialType;
  final TdayTone initialTone;
  final String initialIcon;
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

  static const _icons = ['label', 'restaurant', 'work', 'fitness', 'coffee'];

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<TdayColors>();
    return AlertDialog(
      title: Text(widget.initialName.isEmpty ? '카테고리 추가' : '카테고리 수정'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: '카테고리 이름',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
          const Text('유형'),
          const SizedBox(height: TdaySpace.s8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<CategoryType>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: CategoryType.time, label: Text('시간')),
                ButtonSegment(value: CategoryType.expense, label: Text('지출')),
                ButtonSegment(value: CategoryType.both, label: Text('공통')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
          const Text('파스텔 색상 (7종)'),
          const SizedBox(height: TdaySpace.s8),
          Wrap(
            spacing: TdaySpace.s8,
            children: TdayTone.values
                .map(
                  (t) => ChoiceChip(
                    label: Text(t.name),
                    selected: _tone == t,
                    selectedColor: colors?.pastel(
                      theme.TdayTone.values[t.index],
                    ),
                    onSelected: (_) => setState(() => _tone = t),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: TdaySpace.s12),
          const Text('아이콘'),
          const SizedBox(height: TdaySpace.s8),
          Wrap(
            spacing: TdaySpace.s8,
            children: _icons
                .map(
                  (ic) => ChoiceChip(
                    label: Text(ic),
                    selected: _icon == ic,
                    onSelected: (_) => setState(() => _icon = ic),
                  ),
                )
                .toList(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            if (name.isEmpty) return;
            widget.onSave(name, _type, _tone, _icon);
            Navigator.of(context).pop();
          },
          child: const Text('저장'),
        ),
      ],
    );
  }
}
