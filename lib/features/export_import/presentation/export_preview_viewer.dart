import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import 'export_import_screen.dart';

/// Rich visual preview viewer for PDF (A4 document), CSV (spreadsheet grid),
/// and Obsidian Markdown notes, with an optional raw-source toggle.
class ExportPreviewViewer extends StatefulWidget {
  const ExportPreviewViewer({
    super.key,
    required this.format,
    required this.dateKey,
    required this.periodLabel,
    required this.activities,
    required this.payments,
    required this.subscriptions,
    required this.categoriesById,
    required this.statsSummary,
    required this.rawText,
    this.expandHeight = false,
  });

  final ExportFormat format;
  final String dateKey;
  final String periodLabel;
  final List<ActivityBlock> activities;
  final List<PaymentLog> payments;
  final List<Subscription> subscriptions;
  final Map<String, Category> categoriesById;
  final String? statsSummary;
  final String rawText;
  final bool expandHeight;

  @override
  State<ExportPreviewViewer> createState() => _ExportPreviewViewerState();
}

class _ExportPreviewViewerState extends State<ExportPreviewViewer> {
  bool _showRaw = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final (icon, title) = switch (widget.format) {
      ExportFormat.pdf => (Icons.picture_as_pdf_outlined, 'PDF A4 문서 뷰어'),
      ExportFormat.csv => (Icons.table_chart_outlined, 'CSV 스프레드시트 뷰어'),
      ExportFormat.markdown => (
        Icons.article_outlined,
        'Markdown (Obsidian) 노트 뷰어',
      ),
    };

    final viewerBody = _showRaw
        ? Container(
            width: double.infinity,
            padding: const EdgeInsets.all(TdaySpace.s16),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(TdayRadius.md),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: SelectableText(
              widget.rawText,
              style: tt.bodySmall?.tabular.copyWith(fontFamily: 'monospace'),
            ),
          )
        : switch (widget.format) {
            ExportFormat.pdf => _PdfA4DocumentViewer(
              dateKey: widget.dateKey,
              periodLabel: widget.periodLabel,
              activities: widget.activities,
              payments: widget.payments,
              subscriptions: widget.subscriptions,
              categoriesById: widget.categoriesById,
              statsSummary: widget.statsSummary,
            ),
            ExportFormat.csv => _CsvSpreadsheetViewer(
              rawCsv: widget.rawText,
              subscriptions: widget.subscriptions,
              categoriesById: widget.categoriesById,
            ),
            ExportFormat.markdown => _MarkdownObsidianViewer(
              dateKey: widget.dateKey,
              periodLabel: widget.periodLabel,
              activities: widget.activities,
              payments: widget.payments,
              subscriptions: widget.subscriptions,
              categoriesById: widget.categoriesById,
              statsSummary: widget.statsSummary,
            ),
          };

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: cs.primary),
                const SizedBox(width: TdaySpace.s8),
                Expanded(
                  child: Text(
                    title,
                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('export_raw_toggle_btn'),
                  onPressed: () => setState(() => _showRaw = !_showRaw),
                  icon: Icon(
                    _showRaw ? Icons.visibility_outlined : Icons.code_rounded,
                    size: 16,
                  ),
                  label: Text(_showRaw ? '뷰어 보기' : '원본 코드'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(TdayRadius.full),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s12),
            if (widget.expandHeight)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(TdaySpace.s16),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainer,
                    borderRadius: BorderRadius.circular(TdayRadius.md),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Scrollbar(
                    child: SingleChildScrollView(child: viewerBody),
                  ),
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(maxHeight: 520),
                padding: const EdgeInsets.all(TdaySpace.s12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainer,
                  borderRadius: BorderRadius.circular(TdayRadius.md),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Scrollbar(
                  child: SingleChildScrollView(child: viewerBody),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PdfA4DocumentViewer extends StatelessWidget {
  const _PdfA4DocumentViewer({
    required this.dateKey,
    required this.periodLabel,
    required this.activities,
    required this.payments,
    required this.subscriptions,
    required this.categoriesById,
    required this.statsSummary,
  });

  final String dateKey;
  final String periodLabel;
  final List<ActivityBlock> activities;
  final List<PaymentLog> payments;
  final List<Subscription> subscriptions;
  final Map<String, Category> categoriesById;
  final String? statsSummary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final totalExpense = payments.fold<int>(
      0,
      (sum, p) => sum + p.effectiveAmount,
    );
    final totalMinutes = activities.fold<int>(
      0,
      (sum, a) => sum + a.durationMinutes,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Container(
          padding: const EdgeInsets.all(TdaySpace.s24),
          decoration: BoxDecoration(
            color: cs.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(TdayRadius.sm),
            border: Border.all(color: cs.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: cs.shadow.withValues(alpha: 0.08),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tday $periodLabel 리포트',
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: TdaySpace.s4),
              Text(
                '생성 기준일: $dateKey${statsSummary != null && statsSummary!.isNotEmpty ? ' · $statsSummary' : ''}',
                style: tt.bodySmall?.tabular.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const Divider(height: TdaySpace.s24),
              Row(
                children: [
                  Expanded(
                    child: _PdfSummaryBox(
                      label: '활동',
                      value:
                          '${activities.length}건 (${formatDurationMinutes(totalMinutes)})',
                    ),
                  ),
                  const SizedBox(width: TdaySpace.s12),
                  Expanded(
                    child: _PdfSummaryBox(
                      label: '총 지출',
                      value: '${formatKrw(totalExpense)} (${payments.length}건)',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: TdaySpace.s24),
              _PdfSectionTitle(title: '활동 타임라인 (${activities.length}건)'),
              const SizedBox(height: TdaySpace.s8),
              _PdfTable(
                headers: const ['활동', '카테고리', '시간'],
                numericLastCol: true,
                rows: [
                  for (final a in activities)
                    [
                      a.title,
                      categoriesById[a.categoryId]?.name ?? '기타',
                      formatDurationMinutes(a.durationMinutes),
                    ],
                ],
                emptyMessage: '포함된 활동이 없습니다.',
              ),
              const SizedBox(height: TdaySpace.s24),
              _PdfSectionTitle(title: '지출 내역 (${payments.length}건)'),
              const SizedBox(height: TdaySpace.s8),
              _PdfTable(
                headers: const ['날짜', '가맹점', '카테고리', '금액'],
                numericLastCol: true,
                rows: [
                  for (final p in payments)
                    [
                      formatDateKey(p.timestampUtc.toLocal()),
                      p.merchant,
                      categoriesById[p.categoryId]?.name ?? '기타',
                      formatKrw(p.effectiveAmount),
                    ],
                ],
                emptyMessage: '포함된 지출이 없습니다.',
              ),
              if (subscriptions.isNotEmpty) ...[
                const SizedBox(height: TdaySpace.s24),
                _PdfSectionTitle(title: '정기 구독 (${subscriptions.length}건)'),
                const SizedBox(height: TdaySpace.s8),
                _PdfTable(
                  headers: const ['항목', '주기', '금액'],
                  numericLastCol: true,
                  rows: [
                    for (final s in subscriptions)
                      [
                        s.name,
                        s.isYearly
                            ? '[연간] ${s.billingScheduleLabel}'
                            : s.billingScheduleLabel,
                        formatKrw(s.amount),
                      ],
                  ],
                  emptyMessage: '등록된 구독이 없습니다.',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PdfSummaryBox extends StatelessWidget {
  const _PdfSummaryBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(TdaySpace.s12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: tt.titleMedium?.tabular.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _PdfSectionTitle extends StatelessWidget {
  const _PdfSectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Text(
        title,
        style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _PdfTable extends StatelessWidget {
  const _PdfTable({
    required this.headers,
    required this.rows,
    required this.emptyMessage,
    this.numericLastCol = false,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final String emptyMessage;
  final bool numericLastCol;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: TdaySpace.s12),
        child: Text(
          emptyMessage,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }

    return Table(
      border: TableBorder(
        horizontalInside: BorderSide(
          color: cs.outlineVariant.withValues(alpha: 0.6),
        ),
        bottom: BorderSide(color: cs.outlineVariant),
      ),
      children: [
        TableRow(
          decoration: BoxDecoration(color: cs.surfaceContainerLow),
          children: [
            for (var i = 0; i < headers.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s8,
                  vertical: TdaySpace.s8,
                ),
                child: Text(
                  headers[i],
                  textAlign: numericLastCol && i == headers.length - 1
                      ? TextAlign.right
                      : TextAlign.left,
                  style: tt.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        for (final row in rows)
          TableRow(
            children: [
              for (var i = 0; i < row.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s8,
                    vertical: TdaySpace.s8,
                  ),
                  child: Text(
                    row[i],
                    textAlign: numericLastCol && i == row.length - 1
                        ? TextAlign.right
                        : TextAlign.left,
                    style: tt.bodySmall?.tabular,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _CsvSpreadsheetViewer extends StatelessWidget {
  const _CsvSpreadsheetViewer({
    required this.rawCsv,
    required this.subscriptions,
    required this.categoriesById,
  });

  final String rawCsv;
  final List<Subscription> subscriptions;
  final Map<String, Category> categoriesById;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sheet = parseCsv(rawCsv);
    final headers = sheet.isEmpty ? const <String>[] : sheet.first;
    final rows = sheet.length <= 1 ? const <List<String>>[] : sheet.sublist(1);

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: TdaySpace.s12,
              vertical: TdaySpace.s8,
            ),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(TdayRadius.md),
              ),
              border: Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Text(
                  '시트 1: 지출 내역 (${rows.length}행)',
                  style: tt.labelLarge?.tabular.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (headers.isEmpty)
            const Padding(
              padding: EdgeInsets.all(TdaySpace.s24),
              child: Center(child: Text('표시할 CSV 데이터가 없습니다.')),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: TdaySpace.s24,
                headingRowColor: WidgetStatePropertyAll(cs.surfaceContainerLow),
                columns: [
                  const DataColumn(label: Text('#')),
                  for (final h in headers) DataColumn(label: Text(h)),
                ],
                rows: [
                  for (var r = 0; r < rows.length; r++)
                    DataRow(
                      color: r.isOdd
                          ? WidgetStatePropertyAll(
                              cs.surfaceContainerLow.withValues(alpha: 0.45),
                            )
                          : null,
                      cells: [
                        DataCell(
                          Text(
                            '${r + 1}',
                            style: tt.bodySmall?.tabular.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        for (var c = 0; c < headers.length; c++)
                          DataCell(
                            Text(
                              c < rows[r].length ? rows[r][c] : '',
                              style: tt.bodySmall?.tabular,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MarkdownObsidianViewer extends StatelessWidget {
  const _MarkdownObsidianViewer({
    required this.dateKey,
    required this.periodLabel,
    required this.activities,
    required this.payments,
    required this.subscriptions,
    required this.categoriesById,
    required this.statsSummary,
  });

  final String dateKey;
  final String periodLabel;
  final List<ActivityBlock> activities;
  final List<PaymentLog> payments;
  final List<Subscription> subscriptions;
  final Map<String, Category> categoriesById;
  final String? statsSummary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tday = context.tdayColors;
    final totalExpense = payments.fold<int>(
      0,
      (sum, p) => sum + p.effectiveAmount,
    );
    final totalMinutes = activities.fold<int>(
      0,
      (sum, a) => sum + a.durationMinutes,
    );

    return Container(
      padding: const EdgeInsets.all(TdaySpace.s24),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(TdayRadius.md),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(TdaySpace.s12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(TdayRadius.md),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '속성 (Properties)',
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                Wrap(
                  spacing: TdaySpace.s12,
                  runSpacing: TdaySpace.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'date: $dateKey',
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      'period: $periodLabel',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tday.lavender,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                      ),
                      child: Text(
                        '#tday',
                        style: tt.labelSmall?.copyWith(
                          color: tday.onPastel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tday.sky,
                        borderRadius: BorderRadius.circular(TdayRadius.full),
                      ),
                      child: Text(
                        '#lifelog',
                        style: tt.labelSmall?.copyWith(
                          color: tday.onPastel,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: TdaySpace.s16),
          Text(
            '$periodLabel 리포트',
            style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: TdaySpace.s8),
          Container(
            padding: const EdgeInsets.all(TdaySpace.s12),
            decoration: BoxDecoration(
              color: tday.sky.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(TdayRadius.md),
              border: Border(left: BorderSide(color: cs.primary, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '총 활동 시간: ${formatDurationMinutes(totalMinutes)} (${activities.length}건)',
                  style: tt.bodyMedium?.tabular.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '총 지출: ${formatKrw(totalExpense)} (${payments.length}건)',
                  style: tt.bodyMedium?.tabular.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (statsSummary != null && statsSummary!.isNotEmpty)
                  Text(
                    '요약: $statsSummary',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(height: TdaySpace.s16),
          _PdfSectionTitle(title: '활동 타임라인'),
          const SizedBox(height: TdaySpace.s8),
          if (activities.isEmpty)
            Text(
              '포함된 활동이 없습니다.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            )
          else
            for (final act in activities)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Text('• ', style: tt.bodyMedium),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              act.title,
                              style: tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          if (categoriesById[act.categoryId] != null)
                            TdayCategoryChip(
                              category: categoriesById[act.categoryId]!,
                            ),
                        ],
                      ),
                    ),
                    Text(
                      formatDurationMinutes(act.durationMinutes),
                      style: tt.bodySmall?.tabular.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          const SizedBox(height: TdaySpace.s16),
          _PdfSectionTitle(title: '지출 내역'),
          const SizedBox(height: TdaySpace.s8),
          if (payments.isEmpty)
            Text(
              '포함된 지출이 없습니다.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            )
          else
            for (final pay in payments)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Text('• ', style: tt.bodyMedium),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              pay.merchant,
                              style: tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          if (categoriesById[pay.categoryId] != null)
                            TdayCategoryChip(
                              category: categoriesById[pay.categoryId]!,
                            ),
                        ],
                      ),
                    ),
                    Text(
                      formatKrw(pay.effectiveAmount),
                      style: tt.bodyMedium?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          if (subscriptions.isNotEmpty) ...[
            const SizedBox(height: TdaySpace.s16),
            _PdfSectionTitle(title: '정기 구독'),
            const SizedBox(height: TdaySpace.s8),
            for (final sub in subscriptions)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Text('• ', style: tt.bodyMedium),
                    Expanded(
                      child: Text(
                        '${sub.name} (${sub.isYearly ? '연간' : '월간'} · ${sub.billingScheduleLabel})',
                        style: tt.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      formatKrw(sub.amount),
                      style: tt.bodyMedium?.tabular.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
