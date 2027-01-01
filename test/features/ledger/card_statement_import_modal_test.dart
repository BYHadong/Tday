import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tday/core/data/data.dart';
import 'package:tday/core/platform/platform.dart';
import 'package:tday/core/services/card_statement_models.dart';
import 'package:tday/features/ledger/presentation/card_statement_import_modal.dart';
import 'package:tday/theme/tday_theme.dart';

import '../../helpers/tday_test_app.dart';

class _FakeOcrService implements StatementOcrService {
  _FakeOcrService(this.doc);
  final OcrDocumentResult doc;

  @override
  Future<String> decodeTextBytes(Uint8List rawBytes) async =>
      utf8.decode(rawBytes, allowMalformed: true);

  @override
  Future<OcrDocumentResult> recognizeImage(Uint8List imageBytes) async => doc;
}

void main() {
  // 1x1 transparent PNG
  final tinyPng = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1F,
    0x15,
    0xC4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0A,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9C,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0D,
    0x0A,
    0x2D,
    0xB4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  testWidgets(
    'CardStatementImportModal imports spreadsheet CSV and commits atomically',
    (tester) async {
      final store = TdayStore(
        seed: false,
        clock: () => DateTime.utc(2027, 1, 1),
      );
      const csv =
          '거래일,가맹점명,금액,승인번호,취소상태\n'
          '2026.12.25 19:00,유어크루 PC,50000,09141286,\n'
          '2026.12.19 11:21,주식회사 카카오,-150000,19089470,취소\n';
      final csvBytes = Uint8List.fromList(utf8.encode(csv));

      StatementImportCommitResult? result;
      await tester.pumpTday(
        store: store,
        MaterialApp(
          theme: TdayTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showCardStatementImportModal(
                      context,
                      clock: () => DateTime(2027, 1, 1),
                      ocrService: _FakeOcrService(OcrDocumentResult.empty),
                      onPickSpreadsheetFile: () async =>
                          PickedPlatformFile(name: 'card.csv', bytes: csvBytes),
                    );
                  },
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('stmt_pick_spreadsheet_btn')));
      await tester.pumpAndSettle();

      expect(find.text('유어크루 PC'), findsOneWidget);
      expect(find.text('주식회사 카카오'), findsOneWidget);
      expect(find.text('2건 가져오기'), findsOneWidget);

      await tester.tap(find.text('2건 가져오기'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.importedCount, 2);
      expect(result!.primaryMonthLocal, DateTime(2026, 12, 1));
      expect(store.payments, hasLength(2));
      expect(
        store.payments.any((p) => p.isCancelled && p.amount == 150000),
        isTrue,
      );
    },
  );

  testWidgets(
    'CardStatementImportModal renders Screenshot OCR tab cleanly across narrow/dark/desktop viewports',
    (tester) async {
      const fakeDoc = OcrDocumentResult(
        width: 800,
        height: 1200,
        lines: [
          OcrLineBox(
            text: '12월 23일 (수)',
            left: 40,
            top: 200,
            width: 200,
            height: 32,
          ),
          OcrLineBox(
            text: '컴포즈커피',
            left: 160,
            top: 320,
            width: 160,
            height: 34,
          ),
          OcrLineBox(
            text: '-3,000원',
            left: 600,
            top: 320,
            width: 160,
            height: 34,
          ),
        ],
      );

      for (final size in const [
        Size(360, 840),
        Size(390, 844),
        Size(1440, 900),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final store = TdayStore(seed: false);
        await tester.pumpTday(
          store: store,
          MaterialApp(
            theme: size.width == 390 ? TdayTheme.dark : TdayTheme.light,
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: size.width == 360
                    ? const TextScaler.linear(1.3)
                    : TextScaler.noScaling,
              ),
              child: Scaffold(
                body: CardStatementImportModal(
                  key: ValueKey('modal_$size'),
                  initialMode: StatementImportSourceMode.screenshotOcr,
                  clock: () => DateTime(2027, 1, 1),
                  ocrService: _FakeOcrService(fakeDoc),
                  onPickOcrImages: () async => [tinyPng],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('stmt_ocr_pick_images_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('컴포즈커피'), findsOneWidget);
        expect(find.text('-3,000원'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
