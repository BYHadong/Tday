import 'dart:typed_data';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';

/// Supported dataset kinds for CSV/XLSX import.
enum ImportDatasetKind {
  expense('지출'),
  activity('일과'),
  dailyPlan('일일계획'),
  subscription('구독');

  const ImportDatasetKind(this.label);
  final String label;
}

/// Preview row parsed from CSV or XLSX before committing to [TdayStore].
class ImportedRow {
  const ImportedRow({
    required this.dateKey,
    required this.title,
    required this.amountKrw,
    required this.categoryName,
    required this.isDuplicate,
  });

  final String dateKey;
  final String title;
  final int amountKrw;
  final String categoryName;
  final bool isDuplicate;
}

/// Parsed tabular data with header row and data rows.
class ParsedImportTable {
  const ParsedImportTable({required this.headers, required this.dataRows});

  final List<String> headers;
  final List<List<String>> dataRows;

  static const empty = ParsedImportTable(headers: [], dataRows: []);
}

/// Detected or user-selected column indices for import mapping.
class ImportColumnMapping {
  const ImportColumnMapping({
    required this.dateCol,
    required this.titleCol,
    required this.amountCol,
    required this.categoryCol,
  });

  final int dateCol;
  final int titleCol;
  final int amountCol;
  final int categoryCol;
}

/// Preview row for an imported [ActivityBlock].
class ImportedActivityRow {
  const ImportedActivityRow({
    required this.dateKey,
    required this.title,
    required this.startUtc,
    required this.endUtc,
    required this.categoryName,
    required this.isNextDayEnd,
    required this.isDuplicate,
  });

  final String dateKey;
  final String title;
  final DateTime startUtc;
  final DateTime endUtc;
  final String categoryName;
  final bool isNextDayEnd;
  final bool isDuplicate;
}

/// Preview row for an imported [TodoSchedule].
class ImportedDailyPlanRow {
  const ImportedDailyPlanRow({
    required this.dateKey,
    required this.title,
    required this.todoType,
    required this.typeLabel,
    required this.isDuplicate,
  });

  final String dateKey;
  final String title;
  final TodoType todoType;
  final String typeLabel;
  final bool isDuplicate;
}

/// Preview row for an imported [Subscription].
class ImportedSubscriptionRow {
  const ImportedSubscriptionRow({
    required this.name,
    required this.amountKrw,
    required this.categoryName,
    required this.billingDay,
    required this.isDuplicate,
    this.billingCycle = SubscriptionBillingCycle.monthly,
    this.billingMonth,
  });

  final String name;
  final int amountKrw;
  final String categoryName;
  final int billingDay;
  final bool isDuplicate;
  final SubscriptionBillingCycle billingCycle;
  final int? billingMonth;
}

/// Pure-Dart mapper for `.csv` and `.xlsx` rows into [ImportedRow] previews.
abstract final class ImportMapper {
  static ParsedImportTable parseCsvTable(String csvText) {
    final cleanText = csvText.startsWith('\uFEFF')
        ? csvText.substring(1)
        : csvText;
    final rows = parseCsv(cleanText);
    return _rowsToTable(rows);
  }

  static ParsedImportTable parseXlsxTable(Uint8List bytes) {
    final workbook = parseXlsxBytes(bytes);
    if (workbook.sheets.isEmpty) return ParsedImportTable.empty;
    return _rowsToTable(workbook.sheets.values.first);
  }

  static ParsedImportTable _rowsToTable(List<List<String>> rows) {
    if (rows.isEmpty) return ParsedImportTable.empty;
    final headers = rows.first.map((h) => h.trim()).toList();
    final dataRows = rows.length > 1 ? rows.sublist(1) : const <List<String>>[];
    return ParsedImportTable(headers: headers, dataRows: dataRows);
  }

  static ImportColumnMapping detectColumns(List<String> headers) {
    var dateCol = 0;
    var titleCol = headers.length > 1 ? 1 : 0;
    var amountCol = headers.length > 2 ? 2 : 0;
    var categoryCol = headers.length > 3 ? 3 : -1;

    for (var i = 0; i < headers.length; i++) {
      final h = headers[i].toLowerCase();
      if (h.contains('날짜') ||
          h.contains('일자') ||
          h.contains('일시') ||
          h.contains('date') ||
          h.contains('time')) {
        dateCol = i;
      } else if (h.contains('가맹점') ||
          h.contains('내용') ||
          h.contains('내역') ||
          h.contains('상호') ||
          h.contains('merchant') ||
          h.contains('title')) {
        titleCol = i;
      } else if (h.contains('금액') ||
          h.contains('지출') ||
          h.contains('결제') ||
          h.contains('amount') ||
          h.contains('price')) {
        amountCol = i;
      } else if (h.contains('카테고리') ||
          h.contains('분류') ||
          h.contains('category')) {
        categoryCol = i;
      }
    }
    return ImportColumnMapping(
      dateCol: dateCol,
      titleCol: titleCol,
      amountCol: amountCol,
      categoryCol: categoryCol,
    );
  }

  /// Auto-detects [ImportDatasetKind] from header column names.
  static ImportDatasetKind detectDatasetKind(List<String> headers) {
    final normalized = headers.map((h) => h.trim().toLowerCase()).toList();
    bool hasAny(String token) => normalized.any((h) => h.contains(token));

    if (hasAny('시작') && hasAny('종료')) {
      return ImportDatasetKind.activity;
    }
    if (hasAny('결제일')) {
      return ImportDatasetKind.subscription;
    }
    if (hasAny('구분') && (hasAny('내용') || hasAny('제목')) && !hasAny('금액')) {
      return ImportDatasetKind.dailyPlan;
    }
    return ImportDatasetKind.expense;
  }

  static List<ImportedRow> fromCsv(
    String csvText, {
    required List<PaymentLog> existingPayments,
  }) {
    final table = parseCsvTable(csvText);
    return mapTable(table, existingPayments: existingPayments);
  }

  static List<ImportedRow> fromXlsxBytes(
    Uint8List bytes, {
    required List<PaymentLog> existingPayments,
  }) {
    final table = parseXlsxTable(bytes);
    return mapTable(table, existingPayments: existingPayments);
  }

  static List<ImportedRow> mapTable(
    ParsedImportTable table, {
    required List<PaymentLog> existingPayments,
    int dateCol = 0,
    int titleCol = 1,
    int amountCol = 2,
    int categoryCol = 3,
  }) {
    if (table.dataRows.isEmpty) return const [];
    final existingKeys = existingPayments
        .map(
          (p) =>
              '${formatDateKey(p.timestampUtc.toLocal())}|${p.merchant}|${p.amount}',
        )
        .toSet();

    final result = <ImportedRow>[];
    for (final row in table.dataRows) {
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;
      final rawDate = dateCol >= 0 && dateCol < row.length
          ? row[dateCol].trim()
          : '';
      final dateKey = _normalizeDateCell(rawDate);
      final title =
          titleCol >= 0 &&
              titleCol < row.length &&
              row[titleCol].trim().isNotEmpty
          ? row[titleCol].trim()
          : '가져온 항목';
      final rawAmount = amountCol >= 0 && amountCol < row.length
          ? row[amountCol].replaceAll(RegExp(r'[^0-9-]'), '')
          : '0';
      final amount = int.tryParse(rawAmount) ?? 0;
      final category =
          categoryCol >= 0 &&
              categoryCol < row.length &&
              row[categoryCol].trim().isNotEmpty
          ? row[categoryCol].trim()
          : '기타';
      final key = '$dateKey|$title|$amount';
      result.add(
        ImportedRow(
          dateKey: dateKey,
          title: title,
          amountKrw: amount,
          categoryName: category,
          isDuplicate: existingKeys.contains(key),
        ),
      );
    }
    return result;
  }

  static String _normalizeDateCell(String raw) {
    if (raw.isEmpty) return '';
    final serial = double.tryParse(raw);
    if (serial != null && serial > 20000 && serial < 100000) {
      final dt = DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor()));
      return formatDateKey(dt);
    }
    return raw;
  }

  /// Maps `일과` rows (`날짜,시작,종료,익일종료,내용`) into [ImportedActivityRow]s.
  static List<ImportedActivityRow> mapActivityTable(
    ParsedImportTable table, {
    required List<ActivityBlock> existingActivities,
  }) {
    if (table.dataRows.isEmpty) return const [];
    final dateCol = _findHeaderIndex(table.headers, ['날짜', '일자', 'date'], 0);
    final startCol = _findHeaderIndex(table.headers, ['시작', 'start'], 1);
    final endCol = _findHeaderIndex(table.headers, ['종료', 'end'], 2);
    final nextDayCol = _findHeaderIndex(table.headers, [
      '익일종료',
      '익일',
      'next',
    ], -1);
    final titleCol = _findHeaderIndex(table.headers, [
      '내용',
      '제목',
      '활동',
      'title',
    ], nextDayCol >= 0 ? 4 : 3);
    final categoryCol = _findHeaderIndex(table.headers, [
      '카테고리',
      '분류',
      'category',
    ], -1);

    final existingKeys = existingActivities
        .where((a) => !a.isDeleted)
        .map(
          (a) =>
              '${a.startUtc.millisecondsSinceEpoch}|${a.endUtc.millisecondsSinceEpoch}|${a.title}',
        )
        .toSet();

    final result = <ImportedActivityRow>[];
    for (final row in table.dataRows) {
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;
      final dateKey = _normalizeDateCell(_cell(row, dateCol));
      final baseDate = DateTime.tryParse(dateKey);
      if (baseDate == null) continue;

      final startMin = _parseTimeMinutes(_cell(row, startCol));
      final endMin = _parseTimeMinutes(_cell(row, endCol));
      if (startMin == null || endMin == null) continue;

      final nextDayRaw = _cell(row, nextDayCol).toLowerCase();
      final explicitNextDay =
          nextDayRaw == 'y' || nextDayRaw == 'true' || nextDayRaw == '1';
      final isNextDay = explicitNextDay || endMin <= startMin;

      final startLocal = DateTime(
        baseDate.year,
        baseDate.month,
        baseDate.day,
        startMin ~/ 60,
        startMin % 60,
      );
      final endDay = isNextDay
          ? DateTime(
              baseDate.year,
              baseDate.month,
              baseDate.day,
            ).add(const Duration(days: 1))
          : DateTime(baseDate.year, baseDate.month, baseDate.day);
      final endLocal = DateTime(
        endDay.year,
        endDay.month,
        endDay.day,
        endMin ~/ 60,
        endMin % 60,
      );

      final title = _cell(row, titleCol).isNotEmpty
          ? _cell(row, titleCol)
          : '가져온 일과';
      final explicitCategory = _cell(row, categoryCol);
      final categoryName = explicitCategory.isNotEmpty
          ? explicitCategory
          : _inferActivityCategory(title);
      final startUtc = startLocal.toUtc();
      final endUtc = endLocal.toUtc();
      final key =
          '${startUtc.millisecondsSinceEpoch}|${endUtc.millisecondsSinceEpoch}|$title';

      result.add(
        ImportedActivityRow(
          dateKey: dateKey,
          title: title,
          startUtc: startUtc,
          endUtc: endUtc,
          categoryName: categoryName,
          isNextDayEnd: isNextDay,
          isDuplicate: existingKeys.contains(key),
        ),
      );
    }
    return result;
  }

  /// Maps `일일계획` rows (`날짜,구분,내용`) into [ImportedDailyPlanRow]s.
  static List<ImportedDailyPlanRow> mapDailyPlanTable(
    ParsedImportTable table, {
    required List<TodoSchedule> existingTodos,
  }) {
    if (table.dataRows.isEmpty) return const [];
    final dateCol = _findHeaderIndex(table.headers, ['날짜', '일자', 'date'], 0);
    final typeCol = _findHeaderIndex(table.headers, ['구분', '유형', 'type'], 1);
    final titleCol = _findHeaderIndex(table.headers, [
      '내용',
      '제목',
      '할일',
      'title',
    ], 2);

    final existingKeys = existingTodos
        .where((t) => !t.isDeleted)
        .map(
          (t) =>
              '${t.dueAtUtc != null ? formatDateKey(t.dueAtUtc!.toLocal()) : ''}|${t.type.name}|${t.title}',
        )
        .toSet();

    final result = <ImportedDailyPlanRow>[];
    for (final row in table.dataRows) {
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;
      final dateKey = _normalizeDateCell(_cell(row, dateCol));
      final typeLabel = _cell(row, typeCol).isNotEmpty
          ? _cell(row, typeCol)
          : '할일';
      final todoType = _parseTodoType(typeLabel);
      final title = _cell(row, titleCol).isNotEmpty
          ? _cell(row, titleCol)
          : '가져온 계획';
      final key = '$dateKey|${todoType.name}|$title';

      result.add(
        ImportedDailyPlanRow(
          dateKey: dateKey,
          title: title,
          todoType: todoType,
          typeLabel: typeLabel,
          isDuplicate: existingKeys.contains(key),
        ),
      );
    }
    return result;
  }

  /// Maps `구독` rows (`이름,금액,카테고리,결제일`) into [ImportedSubscriptionRow]s.
  static List<ImportedSubscriptionRow> mapSubscriptionTable(
    ParsedImportTable table, {
    required List<Subscription> existingSubscriptions,
  }) {
    if (table.dataRows.isEmpty) return const [];
    final nameCol = _findHeaderIndex(table.headers, [
      '이름',
      '서비스',
      '구독',
      'name',
    ], 0);
    final amountCol = _findHeaderIndex(table.headers, [
      '금액',
      '요금',
      'amount',
    ], 1);
    final categoryCol = _findHeaderIndex(table.headers, [
      '카테고리',
      '분류',
      'category',
    ], 2);
    final billingDayCol = _findHeaderIndex(table.headers, [
      '결제일',
      '청구일',
      'day',
    ], 3);
    final cycleCol = _findHeaderIndex(table.headers, ['주기', '구분', 'cycle'], -1);

    final existingKeys = existingSubscriptions
        .map((s) => '${s.name}|${s.amount}|${s.billingDay}')
        .toSet();

    final result = <ImportedSubscriptionRow>[];
    for (final row in table.dataRows) {
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;
      final name = _cell(row, nameCol);
      final amount =
          int.tryParse(
            _cell(row, amountCol).replaceAll(RegExp(r'[^0-9-]'), ''),
          ) ??
          0;
      final billingDay =
          int.tryParse(
            _cell(row, billingDayCol).replaceAll(RegExp(r'[^0-9]'), ''),
          ) ??
          0;
      if (name.isEmpty ||
          name == '총' ||
          name == '합계' ||
          amount <= 0 ||
          billingDay <= 0) {
        continue;
      }
      final categoryName = _cell(row, categoryCol).isNotEmpty
          ? _cell(row, categoryCol)
          : '구독';
      final cycleText = cycleCol >= 0 ? _cell(row, cycleCol).toLowerCase() : '';
      final billingCycle =
          (cycleText.contains('연간') ||
              cycleText.contains('년') ||
              cycleText.contains('yearly') ||
              cycleText.contains('annual'))
          ? SubscriptionBillingCycle.yearly
          : SubscriptionBillingCycle.monthly;
      final key = '$name|$amount|$billingDay';
      result.add(
        ImportedSubscriptionRow(
          name: name,
          amountKrw: amount,
          categoryName: categoryName,
          billingDay: billingDay.clamp(1, 31),
          isDuplicate: existingKeys.contains(key),
          billingCycle: billingCycle,
        ),
      );
    }
    return result;
  }

  static int _findHeaderIndex(
    List<String> headers,
    List<String> keywords,
    int fallback,
  ) {
    for (var i = 0; i < headers.length; i++) {
      final h = headers[i].trim().toLowerCase();
      if (keywords.any(h.contains)) return i;
    }
    return fallback;
  }

  static String _cell(List<String> row, int col) {
    if (col < 0 || col >= row.length) return '';
    return row[col].trim();
  }

  static int? _parseTimeMinutes(String raw) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (match == null) return null;
    final h = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return h * 60 + m;
  }

  static String _inferActivityCategory(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('잠') || lower.contains('수면')) return '수면';
    if (lower.contains('헬스') ||
        lower.contains('운동') ||
        lower.contains('피티') ||
        lower.contains('pt') ||
        lower.contains('러닝') ||
        lower.contains('산책')) {
      return '운동';
    }
    if (lower.contains('출근') ||
        lower.contains('개발') ||
        lower.contains('업무') ||
        lower.contains('회의')) {
      return '업무';
    }
    if (lower.contains('공부') || lower.contains('학습') || lower.contains('독서')) {
      return '학습';
    }
    if (lower.contains('식사') ||
        lower.contains('밥') ||
        lower.contains('점심') ||
        lower.contains('저녁') ||
        lower.contains('한식')) {
      return '식비';
    }
    if (lower.contains('커피') || lower.contains('카페')) return '카페';
    if (lower.contains('교통') || lower.contains('출발') || lower.contains('이동')) {
      return '교통';
    }
    return '기타';
  }

  static TodoType _parseTodoType(String label) {
    if (label.contains('공부') || label.contains('습관') || label.contains('루틴')) {
      return TodoType.habit;
    }
    if (label.contains('예정') || label.contains('일정') || label.contains('약속')) {
      return TodoType.schedule;
    }
    return TodoType.todo;
  }
}
