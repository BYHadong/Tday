import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/utils/utils.dart';

import 'package:tday/features/export_import/domain/import_mapper.dart';

void main() {
  test('formatKrw formats positive, negative, and zero amounts', () {
    expect(formatKrw(12500), '12,500원');
    expect(formatKrw(-4800), '-4,800원');
    expect(formatKrw(0), '0원');
    expect(formatKrw(3000, showPlus: true), '+3,000원');
  });

  test('splitActivityByDay splits overnight block across 00:00', () {
    final block = ActivityBlock(
      id: 'overnight',
      title: '야간 작업',
      startUtc: DateTime.utc(2026, 12, 11, 22, 30),
      endUtc: DateTime.utc(2026, 12, 12, 1, 15),
      categoryId: 'cat_work',
      updatedAtUtc: DateTime.utc(2026, 12, 12, 1, 15),
    );
    final split = splitActivityByDay(block);
    expect(split[DateTime.utc(2026, 12, 11)], 90);
    expect(split[DateTime.utc(2026, 12, 12)], 75);
  });

  test('parseCsv handles quoted cells and commas', () {
    final rows = parseCsv('날짜,가맹점,금액\n2026-12-11,"스타벅스, 성수",4800');
    expect(rows.length, 2);
    expect(rows[1], ['2026-12-11', '스타벅스, 성수', '4800']);
  });

  test('HybridSearchEngine ranks matching Korean chunks', () {
    const engine = HybridSearchEngine();
    final chunks = [
      const RagChunk(
        id: '1',
        sourceType: 'payment',
        sourceId: 'p1',
        dateKey: '2026-12-11',
        text: '성수 김치찌개 점심 식비 12500원',
      ),
      const RagChunk(
        id: '2',
        sourceType: 'payment',
        sourceId: 'p2',
        dateKey: '2026-12-11',
        text: '스타벅스 아메리카노 4800원',
      ),
    ];
    final hits = engine.search(query: '김치찌개', chunks: chunks);
    expect(hits, isNotEmpty);
    expect(hits.first.chunk.id, '1');
  });

  test('HybridSearchEngine ranks 성수동 카페 #1 for 스타벅스 성수역점 [카페/정상]', () {
    const engine = HybridSearchEngine();
    final chunks = [
      const RagChunk(
        id: '1',
        sourceType: 'payment',
        sourceId: 'p1',
        dateKey: '2026-12-11',
        text: '성수 김치찌개 12,500원 [식비/정상]',
      ),
      const RagChunk(
        id: '2',
        sourceType: 'payment',
        sourceId: 'p2',
        dateKey: '2026-12-11',
        text: '스타벅스 성수역점 4,800원 [카페/정상]',
      ),
    ];
    final hits = engine.search(query: '성수동 카페', chunks: chunks);
    expect(hits, isNotEmpty);
    expect(hits.first.chunk.id, '2');
  });

  test('ReportFormatter.toPrintableHtml generates full A4 print HTML', () {
    final html = ReportFormatter.toPrintableHtml(
      dateKey: '2026-12-13',
      activities: const [],
      payments: const [],
      periodLabel: '이번 주',
    );
    expect(html.length, greaterThan(200));
    expect(html, contains('@media print'));
    expect(html, contains('A4'));
  });

  test('ImportMapper.detectColumns and mapTable handle Excel serial dates', () {
    const table = ParsedImportTable(
      headers: ['결제일', '가맹점명', '결제금액', '분류'],
      dataRows: [
        ['45300', '테스트 카페', '4500', '식비'],
      ],
    );
    final mapping = ImportMapper.detectColumns(table.headers);
    expect(mapping.dateCol, 0);
    expect(mapping.titleCol, 1);
    expect(mapping.amountCol, 2);
    expect(mapping.categoryCol, 3);

    final rows = ImportMapper.mapTable(
      table,
      existingPayments: const [],
      dateCol: mapping.dateCol,
      titleCol: mapping.titleCol,
      amountCol: mapping.amountCol,
      categoryCol: mapping.categoryCol,
    );
    expect(rows.length, 1);
    expect(rows.first.dateKey, '2024-01-09');
    expect(rows.first.title, '테스트 카페');
    expect(rows.first.amountKrw, 4500);
  });
}
