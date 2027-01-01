/// Kind of financial row extracted from a card statement or screenshot.
enum StatementRowKind {
  expense('지출'),
  cancelled('취소'),
  income('입금');

  const StatementRowKind(this.label);
  final String label;
}

/// Input channel that produced a [StatementImportCandidate].
enum StatementImportOrigin {
  spreadsheet('엑셀·CSV'),
  screenshotOcr('스크린샷 OCR'),
  pastedText('텍스트 붙여넣기');

  const StatementImportOrigin(this.label);
  final String label;
}

/// Word bounding box returned by an on-device OCR engine.
class OcrWordBox {
  const OcrWordBox({
    required this.text,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final String text;
  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;
  double get centerY => top + height * 0.5;
}

/// Line bounding box returned by an on-device OCR engine.
class OcrLineBox {
  const OcrLineBox({
    required this.text,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.words = const [],
  });

  final String text;
  final double left;
  final double top;
  final double width;
  final double height;
  final List<OcrWordBox> words;

  double get right => left + width;
  double get bottom => top + height;
  double get centerY => top + height * 0.5;
}

/// Structured OCR output for a single image/screenshot.
class OcrDocumentResult {
  const OcrDocumentResult({
    required this.width,
    required this.height,
    required this.lines,
  });

  final int width;
  final int height;
  final List<OcrLineBox> lines;

  static const empty = OcrDocumentResult(width: 0, height: 0, lines: []);

  factory OcrDocumentResult.fromPlatformMap(Map<Object?, Object?> map) {
    final width = (map['width'] as num?)?.toInt() ?? 0;
    final height = (map['height'] as num?)?.toInt() ?? 0;
    final rawLines = map['lines'];
    final lines = <OcrLineBox>[];
    if (rawLines is List) {
      for (final rawLine in rawLines) {
        if (rawLine is! Map) continue;
        final text = (rawLine['text'] as String? ?? '').trim();
        if (text.isEmpty) continue;
        final words = <OcrWordBox>[];
        final rawWords = rawLine['words'];
        if (rawWords is List) {
          for (final rw in rawWords) {
            if (rw is! Map) continue;
            final wt = (rw['text'] as String? ?? '').trim();
            if (wt.isEmpty) continue;
            words.add(
              OcrWordBox(
                text: wt,
                left: (rw['left'] as num?)?.toDouble() ?? 0,
                top: (rw['top'] as num?)?.toDouble() ?? 0,
                width: (rw['width'] as num?)?.toDouble() ?? 0,
                height: (rw['height'] as num?)?.toDouble() ?? 0,
              ),
            );
          }
        }
        lines.add(
          OcrLineBox(
            text: text,
            left: (rawLine['left'] as num?)?.toDouble() ?? 0,
            top: (rawLine['top'] as num?)?.toDouble() ?? 0,
            width: (rawLine['width'] as num?)?.toDouble() ?? 0,
            height: (rawLine['height'] as num?)?.toDouble() ?? 0,
            words: words,
          ),
        );
      }
    }
    return OcrDocumentResult(width: width, height: height, lines: lines);
  }
}

/// Detected or overridden column mapping for card/bank spreadsheets.
class StatementColumnMapping {
  const StatementColumnMapping({
    required this.headerRowIndex,
    required this.dateCol,
    this.timeCol = -1,
    required this.merchantCol,
    required this.amountCol,
    this.depositCol = -1,
    this.cardTypeCol = -1,
    this.cardNameCol = -1,
    this.industryCol = -1,
    this.categoryCol = -1,
    this.approvalNoCol = -1,
    this.purchaseStatusCol = -1,
    this.installmentCol = -1,
    this.currencyCol = -1,
    this.foreignAmountCol = -1,
    this.cancelStatusCol = -1,
  });

  final int headerRowIndex;
  final int dateCol;
  final int timeCol;
  final int merchantCol;
  final int amountCol;
  final int depositCol;
  final int cardTypeCol;
  final int cardNameCol;
  final int industryCol;
  final int categoryCol;
  final int approvalNoCol;
  final int purchaseStatusCol;
  final int installmentCol;
  final int currencyCol;
  final int foreignAmountCol;
  final int cancelStatusCol;

  StatementColumnMapping copyWith({
    int? headerRowIndex,
    int? dateCol,
    int? timeCol,
    int? merchantCol,
    int? amountCol,
    int? depositCol,
    int? cardTypeCol,
    int? cardNameCol,
    int? industryCol,
    int? categoryCol,
    int? approvalNoCol,
    int? purchaseStatusCol,
    int? installmentCol,
    int? currencyCol,
    int? foreignAmountCol,
    int? cancelStatusCol,
  }) {
    return StatementColumnMapping(
      headerRowIndex: headerRowIndex ?? this.headerRowIndex,
      dateCol: dateCol ?? this.dateCol,
      timeCol: timeCol ?? this.timeCol,
      merchantCol: merchantCol ?? this.merchantCol,
      amountCol: amountCol ?? this.amountCol,
      depositCol: depositCol ?? this.depositCol,
      cardTypeCol: cardTypeCol ?? this.cardTypeCol,
      cardNameCol: cardNameCol ?? this.cardNameCol,
      industryCol: industryCol ?? this.industryCol,
      categoryCol: categoryCol ?? this.categoryCol,
      approvalNoCol: approvalNoCol ?? this.approvalNoCol,
      purchaseStatusCol: purchaseStatusCol ?? this.purchaseStatusCol,
      installmentCol: installmentCol ?? this.installmentCol,
      currencyCol: currencyCol ?? this.currencyCol,
      foreignAmountCol: foreignAmountCol ?? this.foreignAmountCol,
      cancelStatusCol: cancelStatusCol ?? this.cancelStatusCol,
    );
  }
}

/// Editable preview candidate produced by spreadsheet, OCR, or pasted-text import.
class StatementImportCandidate {
  const StatementImportCandidate({
    required this.id,
    required this.timestampLocal,
    required this.hasExplicitTime,
    required this.merchant,
    required this.amountKrw,
    required this.kind,
    required this.categoryName,
    this.memo = '',
    this.approvalNumber = '',
    this.cardLabel = '',
    this.foreignCurrencyNote = '',
    this.isDuplicate = false,
    this.needsReview = false,
    this.selected = true,
    this.origin = StatementImportOrigin.spreadsheet,
    this.categoryIsExplicit = false,
  });

  final String id;
  final DateTime timestampLocal;
  final bool hasExplicitTime;
  final String merchant;

  /// Always a non-negative KRW integer minor unit.
  final int amountKrw;
  final StatementRowKind kind;
  final String categoryName;
  final String memo;
  final String approvalNumber;
  final String cardLabel;
  final String foreignCurrencyNote;
  final bool isDuplicate;
  final bool needsReview;
  final bool selected;
  final StatementImportOrigin origin;
  final bool categoryIsExplicit;

  String get dateKey {
    final y = timestampLocal.year.toString().padLeft(4, '0');
    final m = timestampLocal.month.toString().padLeft(2, '0');
    final d = timestampLocal.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  StatementImportCandidate copyWith({
    String? id,
    DateTime? timestampLocal,
    bool? hasExplicitTime,
    String? merchant,
    int? amountKrw,
    StatementRowKind? kind,
    String? categoryName,
    String? memo,
    String? approvalNumber,
    String? cardLabel,
    String? foreignCurrencyNote,
    bool? isDuplicate,
    bool? needsReview,
    bool? selected,
    StatementImportOrigin? origin,
    bool? categoryIsExplicit,
  }) {
    return StatementImportCandidate(
      id: id ?? this.id,
      timestampLocal: timestampLocal ?? this.timestampLocal,
      hasExplicitTime: hasExplicitTime ?? this.hasExplicitTime,
      merchant: merchant ?? this.merchant,
      amountKrw: amountKrw ?? this.amountKrw,
      kind: kind ?? this.kind,
      categoryName: categoryName ?? this.categoryName,
      memo: memo ?? this.memo,
      approvalNumber: approvalNumber ?? this.approvalNumber,
      cardLabel: cardLabel ?? this.cardLabel,
      foreignCurrencyNote: foreignCurrencyNote ?? this.foreignCurrencyNote,
      isDuplicate: isDuplicate ?? this.isDuplicate,
      needsReview: needsReview ?? this.needsReview,
      selected: selected ?? this.selected,
      origin: origin ?? this.origin,
      categoryIsExplicit: categoryIsExplicit ?? this.categoryIsExplicit,
    );
  }
}
