import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/services/card_statement_models.dart';
import 'package:tday/core/services/card_statement_ocr_parser.dart';

void main() {
  test(
    'parses 2-column Korean bank/card app screenshot and infers prior year',
    () {
      // Mirrors real Windows Media OCR output where right-column amounts come
      // after left-column merchant lines.
      const doc = OcrDocumentResult(
        width: 844,
        height: 4000,
        lines: [
          OcrLineBox(
            text: '10:46 12월 23일 (수)',
            left: 26,
            top: 32,
            width: 320,
            height: 34,
          ),
          OcrLineBox(text: '12월', left: 389, top: 138, width: 80, height: 32),
          OcrLineBox(text: '전체', left: 92, top: 248, width: 58, height: 34),
          OcrLineBox(
            text: '-1,142,692원',
            left: 57,
            top: 365,
            width: 260,
            height: 46,
          ),
          OcrLineBox(
            text: '지난달보다 7만원 더 쓰는 중',
            left: 58,
            top: 426,
            width: 290,
            height: 28,
          ),
          OcrLineBox(text: '+1원', left: 400, top: 788, width: 50, height: 20),
          OcrLineBox(
            text: '-44,040원',
            left: 379,
            top: 820,
            width: 84,
            height: 20,
          ),
          OcrLineBox(
            text: '23일 수요일',
            left: 58,
            top: 1012,
            width: 146,
            height: 28,
          ),
          OcrLineBox(text: '0', left: 56, top: 1254, width: 20, height: 32),
          OcrLineBox(text: '김경돈', left: 171, top: 1254, width: 100, height: 34),
          OcrLineBox(
            text: '내 신한 계좌',
            left: 171,
            top: 1307,
            width: 160,
            height: 30,
          ),
          OcrLineBox(
            text: '아이디 광고비',
            left: 170,
            top: 1354,
            width: 180,
            height: 30,
          ),
          OcrLineBox(
            text: '19일 토요일',
            left: 58,
            top: 1627,
            width: 142,
            height: 28,
          ),
          OcrLineBox(text: '정찬영', left: 170, top: 1710, width: 100, height: 34),
          OcrLineBox(
            text: '내 신한은행 계좌',
            left: 171,
            top: 1764,
            width: 200,
            height: 30,
          ),
          OcrLineBox(
            text: '18일 금요일',
            left: 58,
            top: 2668,
            width: 142,
            height: 28,
          ),
          OcrLineBox(
            text: '배달의민족',
            left: 170,
            top: 2750,
            width: 170,
            height: 36,
          ),
          OcrLineBox(
            text: 'LG전자 우리카드',
            left: 171,
            top: 2804,
            width: 220,
            height: 30,
          ),
          OcrLineBox(
            text: '아마노코리아',
            left: 170,
            top: 2908,
            width: 200,
            height: 34,
          ),
          OcrLineBox(
            text: 'LG전자 우리카드',
            left: 171,
            top: 2962,
            width: 220,
            height: 30,
          ),
          OcrLineBox(
            text: '15일 화요일',
            left: 58,
            top: 3643,
            width: 140,
            height: 28,
          ),
          OcrLineBox(
            text: '해외배당금',
            left: 169,
            top: 3884,
            width: 170,
            height: 34,
          ),
          OcrLineBox(
            text: '내 신한투자증권 계좌',
            left: 171,
            top: 3938,
            width: 260,
            height: 30,
          ),
          // Right-column amounts at end of OCR output:
          OcrLineBox(
            text: '-35,090원',
            left: 606,
            top: 1254,
            width: 180,
            height: 38,
          ),
          OcrLineBox(
            text: '+13.560원',
            left: 604,
            top: 1710,
            width: 182,
            height: 38,
          ),
          OcrLineBox(
            text: '-67,800원',
            left: 607,
            top: 2750,
            width: 178,
            height: 38,
          ),
          OcrLineBox(
            text: '-2 000원',
            left: 628,
            top: 2908,
            width: 158,
            height: 38,
          ),
          OcrLineBox(
            text: '+6,123원',
            left: 633,
            top: 3885,
            width: 154,
            height: 38,
          ),
          OcrLineBox(
            text: '(+4.62 USD)',
            left: 604,
            top: 3938,
            width: 184,
            height: 30,
          ),
        ],
      );

      final parsed = CardStatementOcrParser.parseDocuments([
        doc,
      ], referenceDateLocal: DateTime(2027, 1, 1));
      expect(parsed, hasLength(5));

      expect(parsed[0].merchant, '김경돈');
      expect(parsed[0].amountKrw, 35090);
      expect(parsed[0].kind, StatementRowKind.expense);
      expect(parsed[0].dateKey, '2026-12-23');
      expect(parsed[0].memo, contains('아이디 광고비'));

      expect(parsed[1].merchant, '정찬영');
      expect(parsed[1].amountKrw, 13560);
      expect(parsed[1].kind, StatementRowKind.income);
      expect(parsed[1].dateKey, '2026-12-19');

      expect(parsed[2].merchant, '배달의민족');
      expect(parsed[2].amountKrw, 67800);
      expect(parsed[2].categoryName, '식비');

      expect(parsed[3].merchant, '아마노코리아');
      expect(parsed[3].amountKrw, 2000);
      expect(parsed[3].categoryName, '교통');

      expect(parsed[4].merchant, '해외배당금');
      expect(parsed[4].amountKrw, 6123);
      expect(parsed[4].kind, StatementRowKind.income);
      expect(parsed[4].foreignCurrencyNote, '(+4.62 USD)');
    },
  );

  test(
    'deduplicates overlapping tail/head rows across multiple screenshots',
    () {
      const doc1 = OcrDocumentResult(
        width: 800,
        height: 1600,
        lines: [
          OcrLineBox(
            text: '12월 20일',
            left: 40,
            top: 200,
            width: 160,
            height: 32,
          ),
          OcrLineBox(text: '스타벅스', left: 160, top: 320, width: 140, height: 34),
          OcrLineBox(
            text: '-5,500원',
            left: 600,
            top: 320,
            width: 160,
            height: 34,
          ),
          OcrLineBox(text: '교보문고', left: 160, top: 460, width: 140, height: 34),
          OcrLineBox(
            text: '-18,000원',
            left: 580,
            top: 460,
            width: 180,
            height: 34,
          ),
        ],
      );
      const doc2 = OcrDocumentResult(
        width: 800,
        height: 1600,
        lines: [
          OcrLineBox(
            text: '12월 20일',
            left: 40,
            top: 200,
            width: 160,
            height: 32,
          ),
          OcrLineBox(text: '교보문고', left: 160, top: 320, width: 140, height: 34),
          OcrLineBox(
            text: '-18,000원',
            left: 580,
            top: 320,
            width: 180,
            height: 34,
          ),
          OcrLineBox(
            text: '티머니 버스',
            left: 160,
            top: 460,
            width: 160,
            height: 34,
          ),
          OcrLineBox(
            text: '-1,500원',
            left: 600,
            top: 460,
            width: 160,
            height: 34,
          ),
        ],
      );

      final parsed = CardStatementOcrParser.parseDocuments([
        doc1,
        doc2,
      ], referenceDateLocal: DateTime(2027, 1, 1));
      expect(parsed.map((c) => c.merchant), ['스타벅스', '교보문고', '티머니 버스']);
    },
  );

  test('parses horizontal tabular web/PC screenshot OCR layout', () {
    const doc = OcrDocumentResult(
      width: 1400,
      height: 800,
      lines: [
        OcrLineBox(text: '거래일', left: 80, top: 100, width: 80, height: 28),
        OcrLineBox(text: '가맹점명', left: 320, top: 100, width: 120, height: 28),
        OcrLineBox(text: '금액', left: 900, top: 100, width: 60, height: 28),
        OcrLineBox(
          text: '2026.12.28 14:15',
          left: 80,
          top: 180,
          width: 200,
          height: 28,
        ),
        OcrLineBox(text: '컴포즈커피', left: 320, top: 180, width: 150, height: 28),
        OcrLineBox(text: '3,000원', left: 880, top: 180, width: 100, height: 28),
        OcrLineBox(
          text: '2026.12.29 09:00',
          left: 80,
          top: 240,
          width: 200,
          height: 28,
        ),
        OcrLineBox(
          text: '유어크루 PC',
          left: 320,
          top: 240,
          width: 150,
          height: 28,
        ),
        OcrLineBox(text: '5,000원', left: 880, top: 240, width: 100, height: 28),
      ],
    );

    final parsed = CardStatementOcrParser.parseDocuments([
      doc,
    ], referenceDateLocal: DateTime(2027, 1, 1));
    expect(parsed, hasLength(2));
    expect(parsed.first.merchant, '컴포즈커피');
    expect(parsed.first.amountKrw, 3000);
    expect(parsed.last.merchant, '유어크루 PC');
    expect(parsed.last.categoryName, '문화·여가');
  });
}
