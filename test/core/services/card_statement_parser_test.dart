import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/domain/domain.dart';
import 'package:tday/core/services/card_statement_models.dart';
import 'package:tday/core/services/card_statement_parser.dart';
import 'package:tday/core/utils/spreadsheet_parser.dart';
import 'package:tday/features/export_import/domain/import_mapper.dart';

void main() {
  List<List<String>> userCardStatementRows() => [
    [
      '거래일',
      '카드구분',
      '이용카드',
      '가맹점명',
      '업종',
      '승인번호',
      '금액',
      '매입구분',
      '이용구분',
      '거래통화',
      '최초결제일자',
      '해외이용금액',
      '취소상태',
    ],
    [
      '2027.01.01 13:24',
      '신용',
      '본인249*',
      '플렉스피씨(FLEX PC) 오류점',
      '',
      '44836130',
      '50,000',
      '승인',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.31 23:43',
      '체크',
      '본인188*',
      'TOYOTA RENT A CAR FUKU',
      '',
      '477768',
      '389,172',
      '승인',
      '해외일시불',
      'JPY',
      '',
      '47,410',
      '',
    ],
    [
      '2026.12.27 12:17',
      '신용',
      '본인249*',
      '구글페이먼트코리아 유한회사',
      '',
      '27351870',
      '4,990',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.27 01:19',
      '신용',
      '본인249*',
      '메가런PC방',
      '',
      '24554986',
      '5,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.26 08:53',
      '신용',
      '본인249*',
      '주식회사 카카오',
      '',
      '13602492',
      '11,900',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.26 04:04',
      '신용',
      '본인249*',
      '구글페이먼트코리아 유한회사',
      '',
      '12998433',
      '4,990',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.25 21:19',
      '신용',
      '본인249*',
      '구글페이먼트코리아 유한회사',
      '',
      '10792164',
      '12,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.25 19:01',
      '신용',
      '본인249*',
      '유어크루 PC',
      '',
      '09155924',
      '15,300',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.25 19:00',
      '신용',
      '본인249*',
      '유어크루 PC',
      '',
      '09141286',
      '50,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.25 16:01',
      '신용',
      '본인249*',
      '유어크루 PC',
      '',
      '06606518',
      '4,500',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.24 21:10',
      '신용',
      '본인249*',
      '구글페이먼트코리아 유한회사',
      '',
      '47855780',
      '4,500',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.19 11:21',
      '신용',
      '본인249*',
      '주식회사 카카오',
      '',
      '19089470',
      '-150,000',
      '승인취소',
      '할부(3개월)',
      '',
      '',
      '',
      '취소',
    ],
    [
      '2026.12.17 19:13',
      '신용',
      '본인249*',
      '천왕역무인카페24',
      '',
      '48403760',
      '16,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.17 09:52',
      '신용',
      '본인249*',
      '(사)한국물리학회',
      '',
      '40710867',
      '50,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.17 09:34',
      '신용',
      '본인249*',
      '쿠팡(쿠페이)',
      '',
      '40504010',
      '7,890',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.16 14:56',
      '신용',
      '본인249*',
      '우정사업본부(우체국)',
      '',
      '32356639',
      '4,500',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.15 09:33',
      '신용',
      '본인234*',
      '배민클럽_우아한형제들',
      '',
      '13952094',
      '13,990',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.14 19:22',
      '신용',
      '본인249*',
      '성남시청',
      '',
      '08953445',
      '800',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.14 18:43',
      '신용',
      '본인249*',
      '청담닭칼국수',
      '',
      '08442553',
      '2,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.14 18:43',
      '신용',
      '본인249*',
      '청담닭칼국수',
      '',
      '08428579',
      '10,900',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.13 18:29',
      '신용',
      '본인249*',
      '씨유(CU)E예산예당호휴게소점',
      '',
      '45324124',
      '1,100',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.13 16:23',
      '신용',
      '본인249*',
      '(주)삼건사  정읍(상)휴게소',
      '',
      '43699397',
      '1,500',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.13 10:17',
      '신용',
      '본인249*',
      '씨유(CU)목포우인점',
      '',
      '39253869',
      '1,400',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.11 23:21',
      '신용',
      '본인249*',
      '유어크루 PC',
      '',
      '23250455',
      '4,500',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.11 18:06',
      '신용',
      '본인249*',
      '주식회사 리스퐁',
      '',
      '19650463',
      '21,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.11 07:26',
      '신용',
      '본인234*',
      'KT통신요금 자동납부',
      '',
      '10426827',
      '41,490',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.10 14:47',
      '신용',
      '본인249*',
      '주식회사 카카오',
      '',
      '01286702',
      '16,600',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.10 12:12',
      '신용',
      '본인249*',
      '하이도조(가천대점)',
      '',
      '48182653',
      '12,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.08 20:20',
      '신용',
      '본인249*',
      '아차차 아이스크림할인점',
      '',
      '28626535',
      '2,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.08 07:43',
      '신용',
      '본인249*',
      '(주)이유에프에스 가천대학교비',
      '',
      '17826677',
      '1,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.07 20:17',
      '신용',
      '본인249*',
      '이마트24 R가천대3기숙사점',
      '',
      '14855414',
      '9,600',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.07 19:24',
      '신용',
      '본인249*',
      '구글페이먼트코리아 유한회사',
      '',
      '14303272',
      '2,200',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.05 17:29',
      '신용',
      '본인249*',
      '구글페이먼트코리아 유한회사',
      '',
      '39078480',
      '119,000',
      '결제확정',
      '일시불',
      '',
      '',
      '',
      '',
    ],
    [
      '2026.12.04 17:39',
      '체크',
      '본인188*',
      'ZAIKO  E-TICKET',
      '',
      '675575',
      '195,672',
      '결제확정',
      '해외일시불',
      'JPY',
      '',
      '23,760',
      '',
    ],
    ['', '', '', '총 34건', '', '', '1,087,494', '', '', '', '', '', ''],
    [
      '* 표시된 총 합계 금액은 승인 취소 거래가 반영된 금액으로, 거래 내역을 재 계산하실 경우 취소 금액이 중복 차감되지 않도록 유의해주세요.',
    ],
  ];

  test(
    'parses 37-row Korean card statement accurately and skips summary/footer',
    () {
      final rows = userCardStatementRows();
      final mapping = CardStatementParser.detectColumns(rows);

      expect(mapping.dateCol, 0);
      expect(mapping.merchantCol, 3);
      expect(mapping.amountCol, 6);
      expect(mapping.foreignAmountCol, 11);
      expect(mapping.cancelStatusCol, 12);
      expect(mapping.approvalNoCol, 5);

      final candidates = CardStatementParser.parseTableRows(
        rows,
        mapping: mapping,
        referenceDateLocal: DateTime(2027, 1, 1),
      );
      expect(candidates, hasLength(34));
      expect(
        candidates.where((c) => c.kind == StatementRowKind.expense),
        hasLength(33),
      );
      expect(
        candidates.where((c) => c.kind == StatementRowKind.cancelled),
        hasLength(1),
      );

      final toyota = candidates.firstWhere(
        (c) => c.merchant.contains('TOYOTA RENT A CAR'),
      );
      expect(toyota.amountKrw, 389172);
      expect(toyota.memo, contains('JPY 47,410'));
      expect(toyota.memo, contains('승인 477768'));
      expect(toyota.categoryName, '교통');

      final zaiko = candidates.firstWhere((c) => c.merchant.contains('ZAIKO'));
      expect(zaiko.merchant, 'ZAIKO E-TICKET');
      expect(zaiko.categoryName, '문화·여가');

      final cancelled = candidates.firstWhere(
        (c) => c.kind == StatementRowKind.cancelled,
      );
      expect(cancelled.amountKrw, 150000);
      expect(cancelled.memo, contains('할부(3개월)'));
      expect(cancelled.memo, contains('승인취소'));

      final flexPc = candidates.firstWhere((c) => c.merchant.contains('플렉스피씨'));
      expect(flexPc.categoryName, '문화·여가');

      final megaRun = candidates.firstWhere(
        (c) => c.merchant.contains('메가런PC방'),
      );
      expect(megaRun.categoryName, '문화·여가');

      final cafe = candidates.firstWhere((c) => c.merchant.contains('무인카페'));
      expect(cafe.categoryName, '카페');

      // Commit into TdayStore and confirm zero duplicate flags.
      final store = TdayStore(seed: false);
      final payments = [
        for (var i = 0; i < candidates.length; i++)
          PaymentLog(
            id: 'p_$i',
            timestampUtc: candidates[i].timestampLocal.toUtc(),
            amount: candidates[i].amountKrw,
            merchant: candidates[i].merchant,
            categoryId: 'cat_etc',
            isCancelled: candidates[i].kind == StatementRowKind.cancelled,
            memo: candidates[i].memo,
            sourceVersion: SourceVersion.imported,
          ),
      ];
      store.importPaymentsBatch(payments);
      expect(store.payments, hasLength(34));
      expect(store.findDuplicatePayments(), isEmpty);
      expect(
        store.payments.fold<int>(0, (sum, p) => sum + p.effectiveAmount),
        1087494,
      );

      // Verify ImportMapper.mapTable also skips summary & disclaimer rows.
      final mappedCols = ImportMapper.detectColumns(rows.first);
      final mappedRows = ImportMapper.mapTable(
        ParsedImportTable(headers: rows.first, dataRows: rows.sublist(1)),
        existingPayments: const [],
        dateCol: mappedCols.dateCol,
        titleCol: mappedCols.titleCol,
        amountCol: mappedCols.amountCol,
        categoryCol: mappedCols.categoryCol,
      );
      expect(mappedRows, hasLength(34));
    },
  );

  test(
    'detects distinct approval numbers as non-duplicates even on same minute',
    () {
      final store = TdayStore(seed: false);
      final ts = DateTime.utc(2026, 12, 14, 9, 43);
      store.importPaymentsBatch([
        PaymentLog(
          id: 'k1',
          timestampUtc: ts,
          amount: 5000,
          merchant: '청담닭칼국수',
          categoryId: 'cat_food',
          memo: '신용(본인249*) · 승인 08442553',
        ),
        PaymentLog(
          id: 'k2',
          timestampUtc: ts,
          amount: 5000,
          merchant: '청담닭칼국수',
          categoryId: 'cat_food',
          memo: '신용(본인249*) · 승인 08428579',
        ),
      ]);
      expect(store.findDuplicatePayments(), isEmpty);
    },
  );

  test('parses HTML table .xls and SpreadsheetML XML .xls exports', () {
    const html = '''
<html><body>
  <table>
    <tr><th colspan="4">카드 이용내역</th></tr>
    <tr><th>거래일</th><th>가맹점명</th><th>금액</th><th>카테고리</th></tr>
    <tr><td>2026.12.20 12:10</td><td>스타벅스&nbsp;강남점</td><td>5,500</td><td>카페</td></tr>
  </table>
</body></html>
''';
    final htmlWb = parseSpreadsheetAuto(
      Uint8List.fromList(utf8.encode(html)),
      decodedText: html,
    );
    final htmlCandidates = CardStatementParser.parseTableRows(
      htmlWb.sheets.values.first,
    );
    expect(htmlCandidates, hasLength(1));
    expect(htmlCandidates.first.merchant, '스타벅스 강남점');
    expect(htmlCandidates.first.amountKrw, 5500);

    const xml = '''
<?xml version="1.0"?>
<Workbook xmlns:ss="urn:schemas-microsoft-com:office:spreadsheet">
  <Worksheet ss:Name="이용내역">
    <Table>
      <Row><Cell><Data>거래일</Data></Cell><Cell><Data>가맹점명</Data></Cell><Cell><Data>금액</Data></Cell></Row>
      <Row><Cell><Data>2026.12.21</Data></Cell><Cell><Data>티머니 버스</Data></Cell><Cell><Data>1500</Data></Cell></Row>
    </Table>
  </Worksheet>
</Workbook>
''';
    final xmlWb = parseSpreadsheetAuto(
      Uint8List.fromList(utf8.encode(xml)),
      decodedText: xml,
    );
    final xmlCandidates = CardStatementParser.parseTableRows(
      xmlWb.sheets.values.first,
    );
    expect(xmlCandidates, hasLength(1));
    expect(xmlCandidates.first.merchant, '티머니 버스');
    expect(xmlCandidates.first.categoryName, '교통');
  });

  test('throws UnsupportedBinaryXlsException on OLE2 BIFF8 header', () {
    final ole2Bytes = Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0x00, 0x00]);
    expect(
      () => parseSpreadsheetAuto(ole2Bytes),
      throwsA(isA<UnsupportedBinaryXlsException>()),
    );
  });

  test('parses pasted SMS approval messages', () {
    const sms = '''
[Web발신]
신한카드(1234) 승인 배민클럽 13,990원 일시불 12/15 09:33
[Web발신]
KB국민카드 승인 취소 50,000원 스타벅스 12/16 10:00
''';
    final parsed = CardStatementParser.parsePastedStatementOrMessages(
      sms,
      referenceDateLocal: DateTime(2027, 1, 1),
    );
    expect(parsed, hasLength(2));
    expect(parsed.first.amountKrw, 13990);
    expect(parsed.first.timestampLocal.year, 2026);
    expect(parsed.last.kind, StatementRowKind.cancelled);
    expect(parsed.last.amountKrw, 50000);
  });
}
