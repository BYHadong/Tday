import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/domain/domain.dart';
import '../../../core/platform/platform.dart';
import '../../../core/services/card_statement_parser.dart';
import '../../../core/utils/utils.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart' hide TdayTone;
import '../../ledger/presentation/card_statement_import_modal.dart';
import '../domain/import_mapper.dart';
import 'export_preview_viewer.dart';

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
class ExportImportScreen extends ConsumerStatefulWidget {
  const ExportImportScreen({
    super.key,
    this.clock = defaultClock,
    this.onPickImportBytes,
    this.fileService,
  });
  final Clock clock;
  final Future<Uint8List?> Function()? onPickImportBytes;
  final PlatformFileService? fileService;

  @override
  ConsumerState<ExportImportScreen> createState() => _ExportImportScreenState();
}

class _ExportImportScreenState extends ConsumerState<ExportImportScreen> {
  TdayStore get _store => ref.read(tdayStoreProvider);

  ExportPeriod _period = ExportPeriod.weekly;
  ExportFormat _format = ExportFormat.pdf;
  int _activeTabIndex = 0;
  bool _includeActivities = true;
  bool _includePayments = true;
  bool _includeSubscriptions = false;
  bool _includeStats = true;
  bool _skipDuplicates = true;
  int _dateCol = 0;
  int _titleCol = 1;
  int _amountCol = 2;
  int _categoryCol = 3;
  final _pasteController = TextEditingController();
  ParsedImportTable _importTable = ParsedImportTable.empty;
  ImportDatasetKind _datasetKind = ImportDatasetKind.expense;
  List<ImportedRow> _previewRows = const [];
  List<ImportedActivityRow> _previewActivities = const [];
  List<ImportedDailyPlanRow> _previewDailyPlans = const [];
  List<ImportedSubscriptionRow> _previewSubscriptions = const [];
  late final PlatformFileService _fileService =
      widget.fileService ?? createPlatformFileService();

  @override
  void dispose() {
    _pasteController.dispose();
    super.dispose();
  }

  bool _inPeriod(DateTime utcTime) {
    final nowLocal = widget.clock().toLocal();
    final local = utcTime.toLocal();
    return switch (_period) {
      ExportPeriod.weekly => !local.isBefore(
        DateTime(
          nowLocal.year,
          nowLocal.month,
          nowLocal.day,
        ).subtract(const Duration(days: 6)),
      ),
      ExportPeriod.monthly =>
        local.year == nowLocal.year && local.month == nowLocal.month,
      ExportPeriod.all => true,
    };
  }

  String _buildPreview() {
    final dateKey = formatDateKey(widget.clock().toLocal());
    final activities = _includeActivities
        ? _store.activities.where((a) => _inPeriod(a.startUtc)).toList()
        : const <ActivityBlock>[];
    final payments = _includePayments
        ? _store.payments.where((p) => _inPeriod(p.timestampUtc)).toList()
        : const <PaymentLog>[];
    final subscriptions = _includeSubscriptions
        ? _store.subscriptions
        : const <Subscription>[];
    final statsSummary = _includeStats
        ? '활동 ${activities.length}건 · 지출 ${payments.length}건'
        : null;

    return switch (_format) {
      ExportFormat.markdown => ReportFormatter.toObsidianMarkdown(
        dateKey: dateKey,
        activities: activities,
        payments: payments,
        categoriesById: _store.categoriesById,
        periodLabel: _period.label,
        subscriptions: subscriptions,
        statsSummary: statsSummary,
      ),
      ExportFormat.csv => ReportFormatter.toPaymentsCsv(
        payments: payments,
        categoriesById: _store.categoriesById,
        periodLabel: _period.label,
        subscriptions: subscriptions,
        statsSummary: statsSummary,
      ),
      ExportFormat.pdf => ReportFormatter.toPrintableHtml(
        dateKey: dateKey,
        activities: activities,
        payments: payments,
        categoriesById: _store.categoriesById,
        periodLabel: _period.label,
        subscriptions: subscriptions,
        statsSummary: statsSummary,
      ),
    };
  }

  void _recomputePreview() {
    switch (_datasetKind) {
      case ImportDatasetKind.expense:
        _previewRows = ImportMapper.mapTable(
          _importTable,
          existingPayments: _store.payments,
          dateCol: _dateCol,
          titleCol: _titleCol,
          amountCol: _amountCol,
          categoryCol: _categoryCol,
        );
      case ImportDatasetKind.activity:
        _previewActivities = ImportMapper.mapActivityTable(
          _importTable,
          existingActivities: _store.activities,
        );
      case ImportDatasetKind.dailyPlan:
        _previewDailyPlans = ImportMapper.mapDailyPlanTable(
          _importTable,
          existingTodos: _store.todos,
        );
      case ImportDatasetKind.subscription:
        _previewSubscriptions = ImportMapper.mapSubscriptionTable(
          _importTable,
          existingSubscriptions: _store.subscriptions,
        );
    }
  }

  void _applyTable(ParsedImportTable table) {
    final kind = ImportMapper.detectDatasetKind(table.headers);
    final mapping = ImportMapper.detectColumns(table.headers);
    setState(() {
      _importTable = table;
      _datasetKind = kind;
      _dateCol = mapping.dateCol;
      _titleCol = mapping.titleCol;
      _amountCol = mapping.amountCol;
      _categoryCol = mapping.categoryCol;
      _recomputePreview();
    });
  }

  void _loadFromCsvText(String csvText) {
    final normalized = csvText.replaceAll('\t', ',');
    _applyTable(ImportMapper.parseCsvTable(normalized));
  }

  void _loadSampleCsv() {
    const sampleCsv =
        '날짜,가맹점,금액,카테고리\n'
        '2026-12-10,성수동 카페,6500,식비\n'
        '2026-12-11,교보문고,18000,학습\n';
    _loadFromCsvText(sampleCsv);
  }

  Future<void> _pickFile() async {
    Uint8List? bytes;
    if (widget.onPickImportBytes != null) {
      bytes = await widget.onPickImportBytes!();
    } else {
      final picked = await _fileService.pickFile(
        allowedExtensions: const ['csv', 'xlsx', 'xls', 'tsv'],
      );
      bytes = picked?.bytes;
    }
    if (bytes == null || !mounted) return;
    final isZip = bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B;
    try {
      if (isZip) {
        _applyTable(ImportMapper.parseXlsxTable(bytes));
      } else {
        String decoded;
        try {
          decoded = utf8.decode(bytes);
        } on FormatException {
          decoded = await ref
              .read(statementOcrServiceProvider)
              .decodeTextBytes(bytes);
        }
        final workbook = parseSpreadsheetAuto(bytes, decodedText: decoded);
        if (workbook.sheets.isEmpty) {
          _applyTable(ParsedImportTable.empty);
          return;
        }
        final firstSheet = workbook.sheets.values.first;
        final headerIdx = CardStatementParser.findHeaderRowIndex(firstSheet);
        final headers = firstSheet[headerIdx].map((h) => h.trim()).toList();
        final dataRows = headerIdx + 1 < firstSheet.length
            ? firstSheet.sublist(headerIdx + 1)
            : const <List<String>>[];
        _applyTable(ParsedImportTable(headers: headers, dataRows: dataRows));
      }
    } on UnsupportedBinaryXlsException catch (e) {
      if (!mounted) return;
      showTdaySnackBar(context, message: e.message);
    }
  }

  String _resolveOrCreateCategoryId(
    String categoryName,
    CategoryType requiredType,
  ) {
    final trimmed = categoryName.trim();
    if (trimmed.isNotEmpty) {
      final match = _store.categories
          .where((c) => c.name == trimmed)
          .firstOrNull;
      if (match != null) {
        if (match.type != CategoryType.both && match.type != requiredType) {
          _store.upsertCategory(match.copyWith(type: CategoryType.both));
        }
        return match.id;
      }
      final newId =
          'cat_imp_${widget.clock().millisecondsSinceEpoch}_${_store.categories.length}';
      _store.upsertCategory(
        Category(
          id: newId,
          name: trimmed,
          type: requiredType,
          tone: TdayTone.values.first,
        ),
      );
      return newId;
    }
    if (_store.categories.any((c) => c.id == 'cat_etc')) {
      return 'cat_etc';
    }
    return 'cat_food';
  }

  void _commitImport() {
    final stamp = widget.clock().millisecondsSinceEpoch;
    var importedCount = 0;
    switch (_datasetKind) {
      case ImportDatasetKind.expense:
        final toImport = _skipDuplicates
            ? _previewRows.where((r) => !r.isDuplicate).toList()
            : _previewRows;
        for (var i = 0; i < toImport.length; i++) {
          final row = toImport[i];
          final parsedDate =
              CardStatementParser.parseDateTimeLocal(row.dateKey)?.dateTime ??
              widget.clock();
          final isCancelled = row.amountKrw < 0;
          _store.upsertPayment(
            PaymentLog(
              id: 'imp_${stamp}_$i',
              timestampUtc: parsedDate.toUtc(),
              amount: row.amountKrw.abs(),
              merchant: row.title,
              categoryId: _resolveOrCreateCategoryId(
                row.categoryName,
                CategoryType.expense,
              ),
              isCancelled: isCancelled,
              sourceVersion: SourceVersion.imported,
            ),
          );
        }
        importedCount = toImport.length;
      case ImportDatasetKind.activity:
        final toImport = _skipDuplicates
            ? _previewActivities.where((r) => !r.isDuplicate).toList()
            : _previewActivities;
        for (var i = 0; i < toImport.length; i++) {
          final row = toImport[i];
          _store.upsertActivity(
            ActivityBlock(
              id: 'imp_act_${stamp}_$i',
              title: row.title,
              startUtc: row.startUtc,
              endUtc: row.endUtc,
              categoryId: _resolveOrCreateCategoryId(
                row.categoryName,
                CategoryType.time,
              ),
              sourceVersion: SourceVersion.imported,
              updatedAtUtc: widget.clock().toUtc(),
            ),
          );
        }
        importedCount = toImport.length;
      case ImportDatasetKind.dailyPlan:
        final toImport = _skipDuplicates
            ? _previewDailyPlans.where((r) => !r.isDuplicate).toList()
            : _previewDailyPlans;
        for (var i = 0; i < toImport.length; i++) {
          final row = toImport[i];
          _store.upsertTodo(
            TodoSchedule(
              id: 'imp_todo_${stamp}_$i',
              title: row.title,
              type: row.todoType,
              dueAtUtc: DateTime.tryParse(row.dateKey)?.toUtc(),
            ),
          );
        }
        importedCount = toImport.length;
      case ImportDatasetKind.subscription:
        final toImport = _skipDuplicates
            ? _previewSubscriptions.where((r) => !r.isDuplicate).toList()
            : _previewSubscriptions;
        final nowUtc = widget.clock().toUtc();
        for (var i = 0; i < toImport.length; i++) {
          final row = toImport[i];
          final nextDate = Subscription.computeNextBillingDateUtc(
            nowUtc: nowUtc,
            billingCycle: row.billingCycle,
            billingDay: row.billingDay,
            billingMonth: row.billingMonth,
          );
          _store.upsertSubscription(
            Subscription(
              id: 'imp_sub_${stamp}_$i',
              name: row.name,
              amount: row.amountKrw,
              billingDay: row.billingDay,
              categoryId: _resolveOrCreateCategoryId(
                row.categoryName,
                CategoryType.expense,
              ),
              nextBillingDateUtc: nextDate,
              billingCycle: row.billingCycle,
              billingMonth: row.billingMonth,
            ),
          );
        }
        importedCount = toImport.length;
    }
    setState(() {
      _importTable = ParsedImportTable.empty;
      _previewRows = const [];
      _previewActivities = const [];
      _previewDailyPlans = const [];
      _previewSubscriptions = const [];
    });
    showTdaySnackBar(context, message: '$importedCount건 가져오기가 완료되었습니다.');
  }

  Future<void> _exportReport() async {
    final content = _buildPreview();
    final dateKey = formatDateKey(widget.clock().toLocal());
    final (ext, mime) = switch (_format) {
      ExportFormat.csv => ('csv', 'text/csv'),
      ExportFormat.markdown => ('md', 'text/markdown'),
      ExportFormat.pdf => ('html', 'text/html'),
    };
    final utf8Bytes = utf8.encode(content);
    final bytes = _format == ExportFormat.csv
        ? Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8Bytes])
        : Uint8List.fromList(utf8Bytes);
    final saved = await _fileService.saveFile(
      suggestedName: 'tday_report_$dateKey.$ext',
      bytes: bytes,
      mimeType: mime,
    );
    if (!mounted) return;
    showTdaySnackBar(
      context,
      message: saved != null
          ? '${_format.label} 파일이 저장되었습니다.'
          : '${_format.label} 내보내기가 취소되었습니다.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(tdayStoreProvider);
        return Scaffold(
          appBar: AppBar(title: const Text('리포트 내보내기 & 데이터 가져오기')),
          body: TdayStateView(
            mode: ref.watch(uiStateModeProvider),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TdaySpace.s16,
                    TdaySpace.s12,
                    TdaySpace.s16,
                    TdaySpace.s4,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: TdayPillTabBar<int>(
                        items: const [
                          TdayPillTabItem(value: 0, label: '내보내기 (Export)'),
                          TdayPillTabItem(value: 1, label: '가져오기 (Import)'),
                        ],
                        selected: _activeTabIndex,
                        onChanged: (idx) =>
                            setState(() => _activeTabIndex = idx),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _activeTabIndex == 0
                      ? Builder(
                          builder: (context) {
                            final dateKey = formatDateKey(
                              widget.clock().toLocal(),
                            );
                            final activities = _includeActivities
                                ? _store.activities
                                      .where((a) => _inPeriod(a.startUtc))
                                      .toList()
                                : const <ActivityBlock>[];
                            final payments = _includePayments
                                ? _store.payments
                                      .where((p) => _inPeriod(p.timestampUtc))
                                      .toList()
                                : const <PaymentLog>[];
                            final subscriptions = _includeSubscriptions
                                ? _store.subscriptions
                                : const <Subscription>[];
                            final statsSummary = _includeStats
                                ? '활동 ${activities.length}건 · 지출 ${payments.length}건'
                                : null;
                            return _ExportTab(
                              period: _period,
                              format: _format,
                              includeActivities: _includeActivities,
                              includePayments: _includePayments,
                              includeSubscriptions: _includeSubscriptions,
                              includeStats: _includeStats,
                              dateKey: dateKey,
                              activities: activities,
                              payments: payments,
                              subscriptions: subscriptions,
                              categoriesById: _store.categoriesById,
                              statsSummary: statsSummary,
                              previewText: _buildPreview(),
                              onPeriodChanged: (p) =>
                                  setState(() => _period = p),
                              onFormatChanged: (f) =>
                                  setState(() => _format = f),
                              onToggleActivities: (v) =>
                                  setState(() => _includeActivities = v),
                              onTogglePayments: (v) =>
                                  setState(() => _includePayments = v),
                              onToggleSubscriptions: (v) =>
                                  setState(() => _includeSubscriptions = v),
                              onToggleStats: (v) =>
                                  setState(() => _includeStats = v),
                              onExport: _exportReport,
                            );
                          },
                        )
                      : _ImportTab(
                          datasetKind: _datasetKind,
                          rows: _previewRows,
                          activities: _previewActivities,
                          dailyPlans: _previewDailyPlans,
                          subscriptions: _previewSubscriptions,
                          headers: _importTable.headers,
                          skipDuplicates: _skipDuplicates,
                          dateCol: _dateCol,
                          titleCol: _titleCol,
                          amountCol: _amountCol,
                          categoryCol: _categoryCol,
                          pasteController: _pasteController,
                          onDatasetKindChanged: (kind) => setState(() {
                            _datasetKind = kind;
                            _recomputePreview();
                          }),
                          onToggleSkipDuplicates: (v) =>
                              setState(() => _skipDuplicates = v),
                          onDateColChanged: (v) => setState(() {
                            _dateCol = v;
                            _recomputePreview();
                          }),
                          onTitleColChanged: (v) => setState(() {
                            _titleCol = v;
                            _recomputePreview();
                          }),
                          onAmountColChanged: (v) => setState(() {
                            _amountCol = v;
                            _recomputePreview();
                          }),
                          onCategoryColChanged: (v) => setState(() {
                            _categoryCol = v;
                            _recomputePreview();
                          }),
                          onParsePasted: () =>
                              _loadFromCsvText(_pasteController.text),
                          onLoadSample: _loadSampleCsv,
                          onPickFile: _pickFile,
                          onCommit: _commitImport,
                        ),
                ),
              ],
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
    required this.dateKey,
    required this.activities,
    required this.payments,
    required this.subscriptions,
    required this.categoriesById,
    required this.statsSummary,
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
  final String dateKey;
  final List<ActivityBlock> activities;
  final List<PaymentLog> payments;
  final List<Subscription> subscriptions;
  final Map<String, Category> categoriesById;
  final String? statsSummary;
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
            TdayPillTabBar<ExportPeriod>(
              compact: true,
              items: [
                for (final p in ExportPeriod.values)
                  TdayPillTabItem(value: p, label: p.label),
              ],
              selected: period,
              onChanged: onPeriodChanged,
            ),
            const SizedBox(height: TdaySpace.s16),
            Text('포맷 선택', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: TdaySpace.s8),
            TdayPillTabBar<ExportFormat>(
              compact: true,
              items: [
                for (final f in ExportFormat.values)
                  TdayPillTabItem(value: f, label: f.label),
              ],
              selected: format,
              onChanged: onFormatChanged,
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 1024;
        final canFillHeight =
            constraints.maxHeight.isFinite && constraints.maxHeight >= 500;
        final viewer = ExportPreviewViewer(
          format: format,
          dateKey: dateKey,
          periodLabel: period.label,
          activities: activities,
          payments: payments,
          subscriptions: subscriptions,
          categoriesById: categoriesById,
          statsSummary: statsSummary,
          rawText: previewText,
          expandHeight: isWide && canFillHeight,
        );
        if (isWide && canFillHeight) {
          return Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 2, child: SingleChildScrollView(child: options)),
                const SizedBox(width: TdaySpace.s16),
                Expanded(flex: 3, child: viewer),
              ],
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.s16,
            TdaySpace.listBottom,
          ),
          children: [
            options,
            const SizedBox(height: TdaySpace.s16),
            viewer,
          ],
        );
      },
    );
  }
}

class _ImportTab extends StatelessWidget {
  const _ImportTab({
    required this.datasetKind,
    required this.rows,
    required this.activities,
    required this.dailyPlans,
    required this.subscriptions,
    required this.headers,
    required this.skipDuplicates,
    required this.dateCol,
    required this.titleCol,
    required this.amountCol,
    required this.categoryCol,
    required this.pasteController,
    required this.onDatasetKindChanged,
    required this.onToggleSkipDuplicates,
    required this.onDateColChanged,
    required this.onTitleColChanged,
    required this.onAmountColChanged,
    required this.onCategoryColChanged,
    required this.onParsePasted,
    required this.onLoadSample,
    required this.onPickFile,
    required this.onCommit,
  });

  final ImportDatasetKind datasetKind;
  final List<ImportedRow> rows;
  final List<ImportedActivityRow> activities;
  final List<ImportedDailyPlanRow> dailyPlans;
  final List<ImportedSubscriptionRow> subscriptions;
  final List<String> headers;
  final bool skipDuplicates;
  final int dateCol;
  final int titleCol;
  final int amountCol;
  final int categoryCol;
  final TextEditingController pasteController;
  final ValueChanged<ImportDatasetKind> onDatasetKindChanged;
  final ValueChanged<bool> onToggleSkipDuplicates;
  final ValueChanged<int> onDateColChanged;
  final ValueChanged<int> onTitleColChanged;
  final ValueChanged<int> onAmountColChanged;
  final ValueChanged<int> onCategoryColChanged;
  final VoidCallback onParsePasted;
  final VoidCallback onLoadSample;
  final VoidCallback onPickFile;
  final VoidCallback onCommit;

  static const int _previewCap = 50;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final (totalCount, newCount) = switch (datasetKind) {
      ImportDatasetKind.expense => (
        rows.length,
        skipDuplicates ? rows.where((r) => !r.isDuplicate).length : rows.length,
      ),
      ImportDatasetKind.activity => (
        activities.length,
        skipDuplicates
            ? activities.where((r) => !r.isDuplicate).length
            : activities.length,
      ),
      ImportDatasetKind.dailyPlan => (
        dailyPlans.length,
        skipDuplicates
            ? dailyPlans.where((r) => !r.isDuplicate).length
            : dailyPlans.length,
      ),
      ImportDatasetKind.subscription => (
        subscriptions.length,
        skipDuplicates
            ? subscriptions.where((r) => !r.isDuplicate).length
            : subscriptions.length,
      ),
    };
    final visibleCount = totalCount > _previewCap ? _previewCap : totalCount;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.s16,
        TdaySpace.listBottom,
      ),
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
                TdayPillTabBar<ImportDatasetKind>(
                  compact: true,
                  items: [
                    for (final kind in ImportDatasetKind.values)
                      TdayPillTabItem(value: kind, label: kind.label),
                  ],
                  selected: datasetKind,
                  onChanged: onDatasetKindChanged,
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
                const SizedBox(height: TdaySpace.s12),
                TextField(
                  controller: pasteController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'CSV / TSV 텍스트를 직접 붙여넣기...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: TdaySpace.s8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onParsePasted,
                    child: const Text('붙여넣은 데이터 미리보기'),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (totalCount > 0) ...[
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
                        '매핑 미리보기 ($totalCount건 · 대상 $newCount건)',
                        style: text.titleSmall?.tabular,
                      ),
                      FilledButton(
                        onPressed: newCount > 0 ? onCommit : null,
                        child: const Text('일괄 가져오기'),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    value: skipDuplicates,
                    onChanged: onToggleSkipDuplicates,
                    title: const Text('중복 항목 제외'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (datasetKind == ImportDatasetKind.expense) ...[
                    const SizedBox(height: TdaySpace.s8),
                    Wrap(
                      spacing: TdaySpace.s12,
                      runSpacing: TdaySpace.s8,
                      children: [
                        _ColDropdown(
                          label: '날짜',
                          value: dateCol,
                          headers: headers,
                          onChanged: onDateColChanged,
                        ),
                        _ColDropdown(
                          label: '내용',
                          value: titleCol,
                          headers: headers,
                          onChanged: onTitleColChanged,
                        ),
                        _ColDropdown(
                          label: '금액',
                          value: amountCol,
                          headers: headers,
                          onChanged: onAmountColChanged,
                        ),
                        _ColDropdown(
                          label: '카테고리',
                          value: categoryCol,
                          headers: headers,
                          onChanged: onCategoryColChanged,
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: TdaySpace.s12),
                  for (var i = 0; i < visibleCount; i++)
                    _buildPreviewTile(context, i),
                  if (totalCount > _previewCap)
                    Padding(
                      padding: const EdgeInsets.only(top: TdaySpace.s8),
                      child: Text(
                        '외 ${totalCount - _previewCap}건 생략됨 (일괄 가져오기 시 전체 반영)',
                        style: text.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: TdaySpace.s12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(TdaySpace.s16),
            child: Wrap(
              spacing: TdaySpace.s12,
              runSpacing: TdaySpace.s8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('카드사 엑셀 · 앱 스크린샷(OCR) 가져오기', style: text.titleSmall),
                FilledButton.tonalIcon(
                  key: const ValueKey('export_import_open_card_ocr_btn'),
                  onPressed: () async {
                    final result = await showCardStatementImportModal(context);
                    if (result != null &&
                        result.importedCount > 0 &&
                        context.mounted) {
                      showTdaySnackBar(
                        context,
                        message: '카드·금액 내역 ${result.importedCount}건을 가져왔습니다.',
                      );
                    }
                  },
                  icon: const Icon(Icons.document_scanner_outlined, size: 18),
                  label: const Text('카드·스크린샷 열기'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewTile(BuildContext context, int index) {
    final text = Theme.of(context).textTheme;
    return switch (datasetKind) {
      ImportDatasetKind.expense => _previewTile(
        title: rows[index].title,
        subtitle: '${rows[index].dateKey} · ${rows[index].categoryName}',
        trailingText: formatKrw(rows[index].amountKrw),
        isDuplicate: rows[index].isDuplicate,
        text: text,
      ),
      ImportDatasetKind.activity => _previewTile(
        title: activities[index].title,
        subtitle:
            '${activities[index].dateKey} · ${activities[index].categoryName}'
            '${activities[index].isNextDayEnd ? ' · 익일종료' : ''}',
        trailingText:
            '${_formatHm(activities[index].startUtc.toLocal())}–'
            '${_formatHm(activities[index].endUtc.toLocal())}',
        isDuplicate: activities[index].isDuplicate,
        text: text,
      ),
      ImportDatasetKind.dailyPlan => _previewTile(
        title: dailyPlans[index].title,
        subtitle:
            '${dailyPlans[index].dateKey} · ${dailyPlans[index].typeLabel}',
        trailingText: dailyPlans[index].todoType.name,
        isDuplicate: dailyPlans[index].isDuplicate,
        text: text,
      ),
      ImportDatasetKind.subscription => _previewTile(
        title: subscriptions[index].name,
        subtitle:
            '매월 ${subscriptions[index].billingDay}일 · ${subscriptions[index].categoryName}',
        trailingText: formatKrw(subscriptions[index].amountKrw),
        isDuplicate: subscriptions[index].isDuplicate,
        text: text,
      ),
    };
  }

  String _formatHm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  Widget _previewTile({
    required String title,
    required String subtitle,
    required String trailingText,
    required bool isDuplicate,
    required TextTheme text,
  }) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(subtitle, style: text.bodySmall?.tabular),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(trailingText, style: text.labelLarge?.tabular),
          const SizedBox(width: TdaySpace.s8),
          Chip(
            label: Text(isDuplicate ? '중복' : '신규'),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _ColDropdown extends StatelessWidget {
  const _ColDropdown({
    required this.label,
    required this.value,
    required this.headers,
    required this.onChanged,
  });

  final String label;
  final int value;
  final List<String> headers;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final count = headers.isNotEmpty ? headers.length : 4;
    final items = List.generate(
      count,
      (i) => DropdownMenuItem(
        value: i,
        child: Text(
          headers.isNotEmpty && headers[i].isNotEmpty
              ? '${i + 1}: ${headers[i]}'
              : '열 ${i + 1}',
        ),
      ),
    );
    final safeValue = value >= 0 && value < count ? value : 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: Theme.of(context).textTheme.labelMedium),
        DropdownButton<int>(
          value: safeValue,
          isDense: true,
          items: items,
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}
