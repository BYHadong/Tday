import '../domain/activity_models.dart';
import '../domain/finance_models.dart';
import 'money_formatter.dart';
import 'time_split.dart';

/// Formats daily lifelog records into Obsidian Markdown, CSV, or printable HTML.
abstract final class ReportFormatter {
  /// Generates Obsidian-compatible Markdown with YAML frontmatter.
  static String toObsidianMarkdown({
    required String dateKey,
    required List<ActivityBlock> activities,
    required List<PaymentLog> payments,
    required Map<String, Category> categoriesById,
  }) {
    final buf = StringBuffer()
      ..writeln('---')
      ..writeln('date: $dateKey')
      ..writeln('tags: [tday, lifelog]')
      ..writeln('---')
      ..writeln()
      ..writeln('# $dateKey 일간 리포트')
      ..writeln()
      ..writeln('## 활동 타임라인');

    for (final act in activities) {
      final cat = categoriesById[act.categoryId]?.name ?? '기타';
      final dur = formatDurationMinutes(act.durationMinutes);
      buf.writeln('- **${act.title}** ($cat · $dur)');
    }

    buf
      ..writeln()
      ..writeln('## 지출 내역');
    for (final pay in payments) {
      final cat = categoriesById[pay.categoryId]?.name ?? '기타';
      buf.writeln(
        '- ${pay.merchant} ($cat): ${formatKrw(pay.effectiveAmount)}',
      );
    }
    return buf.toString();
  }

  /// Generates RFC-4180 CSV for payments.
  static String toPaymentsCsv({
    required List<PaymentLog> payments,
    required Map<String, Category> categoriesById,
  }) {
    final buf = StringBuffer('날짜,가맹점,카테고리,금액,상태\n');
    for (final pay in payments) {
      final date = formatDateKey(pay.timestampUtc.toLocal());
      final cat = categoriesById[pay.categoryId]?.name ?? '기타';
      final status = pay.isCancelled
          ? '취소'
          : pay.isRefund
          ? '환불'
          : '정상';
      buf.writeln(
        '${_csvCell(date)},${_csvCell(pay.merchant)},${_csvCell(cat)},'
        '${pay.effectiveAmount},${_csvCell(status)}',
      );
    }
    return buf.toString();
  }

  /// Generates a self-contained printable HTML summary.
  static String toPrintableHtml({
    required String dateKey,
    required List<ActivityBlock> activities,
    required List<PaymentLog> payments,
  }) {
    final total = payments.fold<int>(0, (sum, p) => sum + p.effectiveAmount);
    return '''
<!DOCTYPE html>
<html lang="ko">
<head><meta charset="utf-8"><title>Tday $dateKey</title></head>
<body>
<h1>Tday $dateKey 리포트</h1>
<p>활동 ${activities.length}건 · 총 지출 ${formatKrw(total)}</p>
</body>
</html>
''';
  }

  static String _csvCell(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
