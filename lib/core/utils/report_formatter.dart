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
    String? periodLabel,
    List<Subscription> subscriptions = const [],
    String? statsSummary,
  }) {
    final titleLabel = periodLabel ?? dateKey;
    final totalExpense = payments.fold<int>(
      0,
      (sum, p) => sum + p.effectiveAmount,
    );
    final totalMinutes = activities.fold<int>(
      0,
      (sum, a) => sum + a.durationMinutes,
    );
    final buf = StringBuffer()
      ..writeln('---')
      ..writeln('date: $dateKey')
      ..writeln('period: $titleLabel')
      ..writeln('tags: [tday, lifelog]')
      ..writeln('---')
      ..writeln()
      ..writeln('# $titleLabel 리포트')
      ..writeln()
      ..writeln(
        '- 총 활동 시간: ${formatDurationMinutes(totalMinutes)} (${activities.length}건)',
      )
      ..writeln('- 총 지출: ${formatKrw(totalExpense)} (${payments.length}건)');

    if (statsSummary != null && statsSummary.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 요약')
        ..writeln(statsSummary);
    }

    buf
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

    if (subscriptions.isNotEmpty) {
      buf
        ..writeln()
        ..writeln('## 정기 구독');
      for (final sub in subscriptions) {
        final cat = categoriesById[sub.categoryId]?.name ?? '기타';
        buf.writeln(
          '- ${sub.name} ($cat · ${sub.isYearly ? '연간' : '월간'}): ${formatKrw(sub.amount)} (${sub.billingScheduleLabel})',
        );
      }
    }
    return buf.toString();
  }

  /// Generates RFC-4180 CSV for payments.
  static String toPaymentsCsv({
    required List<PaymentLog> payments,
    required Map<String, Category> categoriesById,
    String? periodLabel,
    List<Subscription> subscriptions = const [],
    String? statsSummary,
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

  /// Generates a self-contained printable A4 HTML summary.
  static String toPrintableHtml({
    required String dateKey,
    required List<ActivityBlock> activities,
    required List<PaymentLog> payments,
    Map<String, Category> categoriesById = const {},
    String? periodLabel,
    List<Subscription> subscriptions = const [],
    String? statsSummary,
  }) {
    final titleLabel = periodLabel ?? dateKey;
    final total = payments.fold<int>(0, (sum, p) => sum + p.effectiveAmount);
    final totalMinutes = activities.fold<int>(
      0,
      (sum, a) => sum + a.durationMinutes,
    );
    final actRows = activities
        .map((a) {
          final cat = _escapeHtml(categoriesById[a.categoryId]?.name ?? '기타');
          final dur = _escapeHtml(formatDurationMinutes(a.durationMinutes));
          return '<tr><td>${_escapeHtml(a.title)}</td><td>$cat</td><td>$dur</td></tr>';
        })
        .join('\n');
    final payRows = payments
        .map((p) {
          final date = formatDateKey(p.timestampUtc.toLocal());
          final cat = _escapeHtml(categoriesById[p.categoryId]?.name ?? '기타');
          return '<tr><td>$date</td><td>${_escapeHtml(p.merchant)}</td><td>$cat</td><td class="num">${_escapeHtml(formatKrw(p.effectiveAmount))}</td></tr>';
        })
        .join('\n');
    final subSection = subscriptions.isEmpty
        ? ''
        : '''
<h2>정기 구독 (${subscriptions.length}건)</h2>
<table>
  <thead><tr><th>항목</th><th>주기</th><th class="num">금액</th></tr></thead>
  <tbody>
    ${subscriptions.map((s) => '<tr><td>${_escapeHtml(s.name)}</td><td>${_escapeHtml(s.isYearly ? '[연간] ${s.billingScheduleLabel}' : s.billingScheduleLabel)}</td><td class="num">${_escapeHtml(formatKrw(s.amount))}</td></tr>').join('\n')}
  </tbody>
</table>
''';

    return '''
<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="utf-8">
<title>Tday ${_escapeHtml(titleLabel)} 리포트</title>
<style>
  @page { size: A4; margin: 16mm; }
  @media print {
    body { margin: 0; background: #fff; color: #111; }
    .card { break-inside: avoid; }
  }
  body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #1f2937; max-width: 820px; margin: 24px auto; padding: 0 16px; line-height: 1.5; }
  h1 { font-size: 22px; margin-bottom: 4px; }
  h2 { font-size: 16px; margin-top: 24px; border-bottom: 1px solid #e5e7eb; padding-bottom: 4px; }
  .meta { color: #6b7280; font-size: 13px; margin-bottom: 16px; }
  .summary { display: flex; gap: 16px; margin-bottom: 20px; }
  .card { flex: 1; border: 1px solid #e5e7eb; border-radius: 8px; padding: 12px; }
  .card-label { font-size: 12px; color: #6b7280; }
  .card-val { font-size: 18px; font-weight: 700; margin-top: 4px; }
  table { width: 100%; border-collapse: collapse; margin-top: 8px; font-size: 13px; }
  th, td { border-bottom: 1px solid #e5e7eb; padding: 8px 6px; text-align: left; }
  th { background: #f9fafb; font-weight: 600; }
  .num { text-align: right; font-variant-numeric: tabular-nums; }
</style>
</head>
<body>
<h1>Tday ${_escapeHtml(titleLabel)} 리포트</h1>
<div class="meta">생성 기준일: ${_escapeHtml(dateKey)}${statsSummary != null && statsSummary.isNotEmpty ? ' · ${_escapeHtml(statsSummary)}' : ''}</div>
<div class="summary">
  <div class="card"><div class="card-label">활동</div><div class="card-val">${activities.length}건 (${_escapeHtml(formatDurationMinutes(totalMinutes))})</div></div>
  <div class="card"><div class="card-label">총 지출</div><div class="card-val">${_escapeHtml(formatKrw(total))} (${payments.length}건)</div></div>
</div>
<h2>활동 타임라인</h2>
<table>
  <thead><tr><th>활동</th><th>카테고리</th><th>시간</th></tr></thead>
  <tbody>$actRows</tbody>
</table>
<h2>지출 내역</h2>
<table>
  <thead><tr><th>날짜</th><th>가맹점</th><th>카테고리</th><th class="num">금액</th></tr></thead>
  <tbody>$payRows</tbody>
</table>
$subSection
</body>
</html>
''';
  }

  static String _escapeHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _csvCell(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
