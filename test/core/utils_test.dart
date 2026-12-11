import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/utils/utils.dart';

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
}
