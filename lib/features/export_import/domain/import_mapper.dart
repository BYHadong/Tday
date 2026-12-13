import 'dart:typed_data';

import '../../../core/domain/domain.dart';
import '../../../core/utils/utils.dart';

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
  const ParsedImportTable({
    required this.headers,
    required this.dataRows,
  });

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

/// Pure-Dart mapper for `.csv` and `.xlsx` rows into [ImportedRow] previews.
abstract final class ImportMapper {
  static ParsedImportTable parseCsvTable(String csvText) {
    final rows = parseCsv(csvText);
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
      if (h.contains('날짜') || h.contains('일자') || h.contains('일시') || h.contains('date') || h.contains('time')) {
        dateCol = i;
      } else if (h.contains('가맹점') || h.contains('내용') || h.contains('내역') || h.contains('상호') || h.contains('merchant') || h.contains('title')) {
        titleCol = i;
      } else if (h.contains('금액') || h.contains('지출') || h.contains('결제') || h.contains('amount') || h.contains('price')) {
        amountCol = i;
      } else if (h.contains('카테고리') || h.contains('분류') || h.contains('category')) {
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
      final rawDate = dateCol >= 0 && dateCol < row.length ? row[dateCol].trim() : '';
      final dateKey = _normalizeDateCell(rawDate);
      final title = titleCol >= 0 && titleCol < row.length && row[titleCol].trim().isNotEmpty
          ? row[titleCol].trim()
          : '가져온 항목';
      final rawAmount = amountCol >= 0 && amountCol < row.length
          ? row[amountCol].replaceAll(RegExp(r'[^0-9-]'), '')
          : '0';
      final amount = int.tryParse(rawAmount) ?? 0;
      final category = categoryCol >= 0 &&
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
}
