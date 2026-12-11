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

/// Pure-Dart mapper for `.csv` and `.xlsx` rows into [ImportedRow] previews.
abstract final class ImportMapper {
  static List<ImportedRow> fromCsv(
    String csvText, {
    required List<PaymentLog> existingPayments,
  }) {
    final rows = parseCsv(csvText);
    return _mapRows(rows, existingPayments: existingPayments);
  }

  static List<ImportedRow> fromXlsxBytes(
    Uint8List bytes, {
    required List<PaymentLog> existingPayments,
  }) {
    final workbook = parseXlsxBytes(bytes);
    if (workbook.sheets.isEmpty) return const [];
    final firstSheet = workbook.sheets.values.first;
    return _mapRows(firstSheet, existingPayments: existingPayments);
  }

  static List<ImportedRow> _mapRows(
    List<List<String>> rows, {
    required List<PaymentLog> existingPayments,
  }) {
    if (rows.length <= 1) return const [];
    final existingKeys = existingPayments
        .map(
          (p) =>
              '${formatDateKey(p.timestampUtc.toLocal())}|${p.merchant}|${p.amount}',
        )
        .toSet();

    final result = <ImportedRow>[];
    for (var i = 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;
      final dateKey = row.isNotEmpty ? row[0].trim() : '';
      final title = row.length > 1 ? row[1].trim() : '가져온 항목';
      final rawAmount = row.length > 2 ? row[2].replaceAll(RegExp(r'[^0-9-]'), '') : '0';
      final amount = int.tryParse(rawAmount) ?? 0;
      final category = row.length > 3 && row[3].trim().isNotEmpty
          ? row[3].trim()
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
}
