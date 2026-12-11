import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../domain/import_mapper.dart';

enum ExportPeriod {
  weekly('이번 주'),
  monthly('이번 달'),
  all('전체');

  const ExportPeriod(this.label);
  final String label;
}

enum ExportFormat {
  pdf('PDF 리포트'),
  csv('Excel·CSV 원본'),
  markdown('Markdown (Obsidian)');

  const ExportFormat(this.label);
  final String label;
}

/// SCR-009: 리포트 내보내기 & 데이터 가져오기 화면.
class ExportImportScreen extends StatefulWidget {
  const ExportImportScreen({
    super.key,
    required this.store,
    this.clock = defaultClock,
    this.onPickImportBytes,
  });

  final TdayStore store;
  final Clock clock;
  final Future<Uint8List?> Function()? onPickImportBytes;

  @override
  State<ExportImportScreen> createState() => _ExportImportScreenState();
}

class _ExportImportScreenState extends State<ExportImportScreen> {
  ExportPeriod _period = ExportPeriod.weekly;
  ExportFormat _format = ExportFormat.pdf;
  bool _includeActivities = true;
  bool _includePayments = true;
  bool _includeSubscriptions = false;
  bool _includeStats = true;
  List<ImportedRow> _previewRows = const [];

  String _buildPreview() {
    final dateKey = formatDateKey(widget.clock().toLocal());
    final activities = _includeActivities
        ? widget.store.activities
        : const <ActivityBlock>[];
    final payments = _includePayments
        ? widget.store.payments
        : const <PaymentLog>[];

    return switch (_format) {
      ExportFormat.markdown => ReportFormatter.toObsidianMarkdown(
        dateKey: dateKey,
        activities: activities,
        payments: payments,
        categoriesById: widget.store.categoriesById,
      ),
      ExportFormat.csv => ReportFormatter.toPaymentsCsv(
        payments: payments,
        categoriesById: widget.store.categoriesById,
      ),
      ExportFormat.pdf => ReportFormatter.toPrintableHtml(
        dateKey: dateKey,
        activities: activities,
        payments: payments,
      ),
    };
  }

  void _loadSampleCsv() {
    const sampleCsv =
        '날짜,가맹점,금액,카테고리\n'
        '2026-12-10,성수동 카페,6500,식비\n'
        '2026-12-11,교보문고,18000,학습\n';
    setState(() {
      _previewRows = ImportMapper.fromCsv(
        sampleCsv,
        existingPayments: widget.store.payments,
      );
    });
  }

  Future<void> _pickFile() async {
    final picker = widget.onPickImportBytes;
    if (picker == null) {
      _loadSampleCsv();
      return;
    }
    final bytes = await picker();
    if (bytes == null || !mounted) return;
    setState(() {
      _previewRows = ImportMapper.fromXlsxBytes(
        bytes,
        existingPayments: widget.store.payments,
      );
    });
  }

  void _commitImport() {
    final toImport = _previewRows.where((r) => !r.isDuplicate).toList();
    final catId = widget.store.categories.isNotEmpty
        ? widget.store.categories.first.id
        : 'cat_food';
    for (var i = 0; i < toImport.length; i++) {
      final row = toImport[i];
      final parsedDate = DateTime.tryParse(row.dateKey) ?? widget.clock();
      widget.store.upsertPayment(
        PaymentLog(
          id: 'imp_${widget.clock().millisecondsSinceEpoch}_$i',
          timestampUtc: parsedDate.toUtc(),
          amount: row.amountKrw,
          merchant: row.title,
          categoryId: catId,
          sourceVersion: SourceVersion.imported,
        ),
      );
    }
    setState(() => _previewRows = const []);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${toImport.length}건 가져오기가 완료되었습니다.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('리포트 내보내기 & 데이터 가져오기'),
              bottom: const TabBar(
                tabs: [
                  Tab(text: '내보내기 (Export)'),
                  Tab(text: '가져오기 (Import)'),
                ],
              ),
            ),
            body: TdayStateView(
              mode: widget.store.uiStateMode,
              child: TabBarView(
                children: [
                  _ExportTab(
                    period: _period,
                    format: _format,
                    includeActivities: _includeActivities,
                    includePayments: _includePayments,
                    includeSubscriptions: _includeSubscriptions,
                    includeStats: _includeStats,
                    previewText: _buildPreview(),
                    onPeriodChanged: (p) => setState(() => _period = p),
                    onFormatChanged: (f) => setState(() => _format = f),
                    onToggleActivities: (v) =>
                        setState(() => _includeActivities = v),
                    onTogglePayments: (v) =>
                        setState(() => _includePayments = v),
                    onToggleSubscriptions: (v) =>
                        setState(() => _includeSubscriptions = v),
                    onToggleStats: (v) => setState(() => _includeStats = v),
                    onExport: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('${_format.label} 내보내기가 준비되었습니다.'),
                        ),
                      );
                    },
                  ),
                  _ImportTab(
                    rows: _previewRows,
                    onLoadSample: _loadSampleCsv,
                    onPickFile: _pickFile,
                    onCommit: _commitImport,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ExportTab extends StatelessWidget {
  const _ExportTab({
    required this.period,
    required this.format,
    required this.includeActivities,
    required this.includePayments,
    required this.includeSubscriptions,
    required this.includeStats,
    required this.previewText,
    required this.onPeriodChanged,
    required this.onFormatChanged,
    required this.onToggleActivities,
    required this.onTogglePayments,
    required this.onToggleSubscriptions,
    required this.onToggleStats,
    required this.onExport,
  });

  final ExportPeriod period;
  final ExportFormat format;
  final bool includeActivities;
  final bool includePayments;
  final bool includeSubscriptions;
  final bool includeStats;
  final String previewText;
  final ValueChanged<ExportPeriod> onPeriodChanged;
  final ValueChanged<ExportFormat> onFormatChanged;
  final ValueChanged<bool> onToggleActivities;
  final ValueChanged<bool> onTogglePayments;
  final ValueChanged<bool> onToggleSubscriptions;
  final ValueChanged<bool> onToggleStats;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final options = Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('기간 선택', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: TdaySpace.s8),
            SegmentedButton<ExportPeriod>(
              segments: ExportPeriod.values
                  .map((p) => ButtonSegment(value: p, label: Text(p.label)))
                  .toList(),
              selected: {period},
              onSelectionChanged: (s) => onPeriodChanged(s.first),
            ),
            const SizedBox(height: TdaySpace.s16),
            Text('포맷 선택', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: TdaySpace.s8),
            SegmentedButton<ExportFormat>(
              segments: ExportFormat.values
                  .map((f) => ButtonSegment(value: f, label: Text(f.label)))
                  .toList(),
              selected: {format},
              onSelectionChanged: (s) => onFormatChanged(s.first),
            ),
            const SizedBox(height: TdaySpace.s16),
            Text('포함 항목', style: Theme.of(context).textTheme.titleSmall),
            CheckboxListTile(
              value: includeActivities,
              onChanged: (v) => onToggleActivities(v ?? false),
              title: const Text('일과 타임라인'),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
            CheckboxListTile(
              value: includePayments,
              onChanged: (v) => onTogglePayments(v ?? false),
              title: const Text('가계부 지출'),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
            CheckboxListTile(
              value: includeSubscriptions,
              onChanged: (v) => onToggleSubscriptions(v ?? false),
              title: const Text('정기 구독'),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
            CheckboxListTile(
              value: includeStats,
              onChanged: (v) => onToggleStats(v ?? false),
              title: const Text('3축 통계 요약'),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: TdaySpace.s12),
            FilledButton.icon(
              onPressed: onExport,
              icon: const Icon(Icons.download),
              label: const Text('다운로드 / 공유'),
            ),
          ],
        ),
      ),
    );

    final preview = Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('A4 리포트 실시간 미리보기', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: TdaySpace.s12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(TdaySpace.s16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(TdayRadius.md),
              ),
              child: SelectableText(
                previewText,
                style: Theme.of(context).textTheme.bodySmall?.tabular,
              ),
            ),
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1024) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: options),
                const SizedBox(width: TdaySpace.s16),
                Expanded(flex: 3, child: preview),
              ],
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(TdaySpace.s16),
          children: [
            options,
            const SizedBox(height: TdaySpace.s16),
            preview,
          ],
        );
      },
    );
  }
}

class _ImportTab extends StatelessWidget {
  const _ImportTab({
    required this.rows,
    required this.onLoadSample,
    required this.onPickFile,
    required this.onCommit,
  });

  final List<ImportedRow> rows;
  final VoidCallback onLoadSample;
  final VoidCallback onPickFile;
  final VoidCallback onCommit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final newCount = rows.where((r) => !r.isDuplicate).length;

    return ListView(
      padding: const EdgeInsets.all(TdaySpace.s16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('엑셀(.xlsx) / CSV 파일 가져오기', style: text.titleMedium),
                const SizedBox(height: TdaySpace.s8),
                Text(
                  '컬럼을 자동으로 매핑하고 기존 데이터와 중복 여부를 검사합니다.',
                  style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: TdaySpace.s12),
                Wrap(
                  spacing: TdaySpace.s8,
                  runSpacing: TdaySpace.s8,
                  children: [
                    FilledButton.icon(
                      onPressed: onPickFile,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('파일 선택 (.xlsx / .csv)'),
                    ),
                    OutlinedButton(
                      onPressed: onLoadSample,
                      child: const Text('샘플 CSV 미리보기'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: TdaySpace.s16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(TdaySpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '매핑 미리보기 (${rows.length}건 · 신규 $newCount건)',
                        style: text.titleSmall?.tabular,
                      ),
                      FilledButton(
                        onPressed: newCount > 0 ? onCommit : null,
                        child: const Text('일괄 가져오기'),
                      ),
                    ],
                  ),
                  const SizedBox(height: TdaySpace.s12),
                  for (final row in rows)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(row.title),
                      subtitle: Text(
                        '${row.dateKey} · ${row.categoryName}',
                        style: text.bodySmall?.tabular,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatKrw(row.amountKrw),
                            style: text.labelLarge?.tabular,
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          Chip(
                            label: Text(row.isDuplicate ? '중복' : '신규'),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
