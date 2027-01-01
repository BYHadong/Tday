import '../domain/finance_models.dart';
import 'card_statement_models.dart';
import 'card_statement_parser.dart';

/// Spatial bounding-box parser converting Korean card/bank app screenshots
/// into editable [StatementImportCandidate] rows.
abstract final class CardStatementOcrParser {
  static final _yearMonthHeaderRegex = RegExp(
    r'(20\d{2})\s*[년.\-/]\s*(\d{1,2})\s*월?',
  );
  static final _monthOnlyHeaderRegex = RegExp(
    r'^(?:[◀◁<4]\s*)?(\d{1,2})\s*월(?:\s*[▶▷>])?$',
  );
  static final _fullDateHeaderRegex = RegExp(
    r'(\d{4})[.\-/년]\s*(\d{1,2})[.\-/월]\s*(\d{1,2})\s*일?',
  );
  static final _monthDayHeaderRegex = RegExp(
    r'(\d{1,2})\s*월\s*(\d{1,2})\s*일(?:\s*\(?[월화수목금토일]\)?)?',
  );
  static final _dayOnlyHeaderRegex = RegExp(
    r'^(\d{1,2})\s*일\s*(?:[월화수목금토일](?:요일)?|\([월화수목금토일]\))$',
  );
  static final _shortSlashDotDateRegex = RegExp(
    r'^(\d{1,2})[./](\d{1,2})(?:\s*\(?[월화수목금토일]\)?)?$',
  );
  static final _timeRegex = RegExp(r'\b(\d{1,2}):(\d{2})\b');
  static final _foreignParenRegex = RegExp(
    r'\(\s*[+-]?\s*[\d,.]+\s*(?:USD|JPY|EUR|GBP|CNY|HKD|SGD|AUD|CAD|THB|VND|TWD|\$|¥|€)\s*\)',
    caseSensitive: false,
  );
  static final _amountKrwRegex = RegExp(
    r'^([+-]?)\s*(?:₩|￦)?\s*(\d[\d,.\s]*)\s*원$',
  );
  static final _chromeNoiseRegex = RegExp(
    r'^(?:전체|카드|입[•·.]?출금|투자|페이[•·.]?기타|분석|문석|지난달|이번달|오늘의|내역|잔액|가용한도|거래내역)$',
  );
  static final _weekdayRegex = RegExp(r'^[월화수목금토일]$');

  /// Parses one or more consecutive screenshots, deduplicating scroll overlap.
  static List<StatementImportCandidate> parseDocuments(
    List<OcrDocumentResult> documents, {
    required DateTime referenceDateLocal,
    int? overrideYear,
    List<PaymentLog> existingPayments = const [],
  }) {
    final all = <StatementImportCandidate>[];
    for (var docIdx = 0; docIdx < documents.length; docIdx++) {
      final doc = documents[docIdx];
      final parsed = _parseSingleDocument(
        doc,
        docIndex: docIdx,
        referenceDateLocal: referenceDateLocal,
        overrideYear: overrideYear,
      );
      if (docIdx == 0) {
        all.addAll(parsed);
      } else {
        all.addAll(_deduplicateOverlap(all, parsed));
      }
    }

    // Reassign clean unique IDs after overlap dedup.
    final normalized = <StatementImportCandidate>[
      for (var i = 0; i < all.length; i++) all[i].copyWith(id: 'stmt_ocr_$i'),
    ];
    return CardStatementParser.markDuplicates(
      normalized,
      existingPayments: existingPayments,
    );
  }

  static List<StatementImportCandidate> _parseSingleDocument(
    OcrDocumentResult doc, {
    required int docIndex,
    required DateTime referenceDateLocal,
    int? overrideYear,
  }) {
    if (doc.lines.isEmpty || doc.width <= 0 || doc.height <= 0) {
      return const [];
    }

    // Check whether this screenshot looks like a horizontal web/PC table.
    final tableRows = _tryParseTabularScreenshot(
      doc,
      referenceDateLocal: referenceDateLocal,
      overrideYear: overrideYear,
    );
    if (tableRows.length >= 2) {
      return tableRows;
    }

    return _parseMobileFeedScreenshot(
      doc,
      docIndex: docIndex,
      referenceDateLocal: referenceDateLocal,
      overrideYear: overrideYear,
    );
  }

  static List<StatementImportCandidate> _tryParseTabularScreenshot(
    OcrDocumentResult doc, {
    required DateTime referenceDateLocal,
    int? overrideYear,
  }) {
    final hasHeaderWords = doc.lines.any((l) {
      final t = l.text.replaceAll(' ', '');
      return t.contains('거래일') ||
          t.contains('가맹점') ||
          t.contains('이용금액') ||
          t.contains('승인금액');
    });
    if (!hasHeaderWords) return const [];

    final medianH = _medianHeight(doc.lines);
    final yTol = medianH * 0.7;
    final sorted = [...doc.lines]..sort((a, b) => a.top.compareTo(b.top));

    final bands = <List<OcrLineBox>>[];
    for (final line in sorted) {
      if (bands.isNotEmpty &&
          (line.centerY - _bandCenterY(bands.last)).abs() <= yTol) {
        bands.last.add(line);
      } else {
        bands.add([line]);
      }
    }

    final candidates = <StatementImportCandidate>[];
    for (var i = 0; i < bands.length; i++) {
      final band = bands[i]..sort((a, b) => a.left.compareTo(b.left));
      final joined = band.map((l) => l.text).join(' ');
      final dateMatch = _fullDateHeaderRegex.firstMatch(joined);
      if (dateMatch == null) continue;

      final year = overrideYear ?? int.parse(dateMatch.group(1)!);
      final month = int.parse(dateMatch.group(2)!);
      final day = int.parse(dateMatch.group(3)!);
      if (!_isValidDate(year, month, day)) continue;

      final timeMatch = _timeRegex.firstMatch(joined);
      final hour = timeMatch != null ? int.parse(timeMatch.group(1)!) : 12;
      final minute = timeMatch != null ? int.parse(timeMatch.group(2)!) : 0;

      // Pick rightmost KRW amount in the band.
      final amtToken = band.reversed
          .map((l) => _parseKrwAmountToken(l.text))
          .whereType<({int signedAmount, bool hasExplicitPlus})>()
          .firstOrNull;
      if (amtToken == null || amtToken.signedAmount == 0) continue;

      final isCancelled = joined.contains('취소');
      final isIncome = !isCancelled && amtToken.hasExplicitPlus;
      final kind = isCancelled
          ? StatementRowKind.cancelled
          : (isIncome ? StatementRowKind.income : StatementRowKind.expense);

      final merchantParts = band
          .where(
            (l) =>
                !_fullDateHeaderRegex.hasMatch(l.text) &&
                _parseKrwAmountToken(l.text) == null &&
                !l.text.contains('취소') &&
                !l.text.contains('승인') &&
                !l.text.contains('일시불'),
          )
          .map((l) => l.text.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      final merchant = CardStatementParser.normalizeWhitespace(
        merchantParts.join(' '),
      );

      candidates.add(
        StatementImportCandidate(
          id: 'stmt_tbl_$i',
          timestampLocal: DateTime(year, month, day, hour, minute),
          hasExplicitTime: timeMatch != null,
          merchant: merchant.isEmpty ? '미확인 가맹점' : merchant,
          amountKrw: amtToken.signedAmount.abs(),
          kind: kind,
          categoryName: isIncome
              ? '기타'
              : CardStatementParser.inferExpenseCategoryName(merchant),
          needsReview: merchant.isEmpty,
          origin: StatementImportOrigin.screenshotOcr,
        ),
      );
    }
    return candidates;
  }

  static List<StatementImportCandidate> _parseMobileFeedScreenshot(
    OcrDocumentResult doc, {
    required int docIndex,
    required DateTime referenceDateLocal,
    int? overrideYear,
  }) {
    final w = doc.width.toDouble();
    final h = doc.height.toDouble();
    final medianH = _medianHeight(doc.lines);
    final singleScreenH = h > w * 2.4 ? w * 2.15 : h;

    // 1. Infer active month & year from top header lines.
    var activeMonth = referenceDateLocal.month;
    var activeYear = overrideYear ?? referenceDateLocal.year;
    for (final line in doc.lines) {
      if (line.top > singleScreenH * 0.25) continue;
      final ym = _yearMonthHeaderRegex.firstMatch(line.text.trim());
      if (ym != null) {
        final y = int.parse(ym.group(1)!);
        final m = int.parse(ym.group(2)!);
        if (m >= 1 && m <= 12) {
          activeYear = overrideYear ?? y;
          activeMonth = m;
          break;
        }
      }
      final mo = _monthOnlyHeaderRegex.firstMatch(line.text.trim());
      if (mo != null) {
        final m = int.parse(mo.group(1)!);
        if (m >= 1 && m <= 12) {
          activeMonth = m;
          if (overrideYear == null && m > referenceDateLocal.month) {
            activeYear = referenceDateLocal.year - 1;
          }
          break;
        }
      }
    }

    // 2. Collect date section headers across the image.
    final dateHeaders = <({double top, double centerY, DateTime date})>[];
    for (final line in doc.lines) {
      if (line.left > w * 0.45) continue;
      final parsedDate = _parseDateHeader(
        line.text,
        activeYear: activeYear,
        activeMonth: activeMonth,
        referenceDateLocal: referenceDateLocal,
        overrideYear: overrideYear,
      );
      if (parsedDate != null) {
        dateHeaders.add((
          top: line.top,
          centerY: line.centerY,
          date: parsedDate,
        ));
      }
    }
    dateHeaders.sort((a, b) => a.top.compareTo(b.top));

    final firstSectionTop = dateHeaders.isNotEmpty
        ? dateHeaders.first.top - medianH * 0.5
        : singleScreenH * 0.14;

    // 3. Identify right-column KRW amount anchors below the first date section.
    final amountAnchors =
        <
          ({
            OcrLineBox line,
            int signedAmount,
            bool hasExplicitPlus,
            bool isCancelledHint,
          })
        >[];
    for (final line in doc.lines) {
      if (line.top < firstSectionTop) continue;
      if (line.right < w * 0.65) continue;
      if (_foreignParenRegex.hasMatch(line.text)) continue;

      final parsedAmt = _parseKrwAmountToken(line.text);
      if (parsedAmt == null || parsedAmt.signedAmount == 0) continue;
      amountAnchors.add((
        line: line,
        signedAmount: parsedAmt.signedAmount,
        hasExplicitPlus: parsedAmt.hasExplicitPlus,
        isCancelledHint: line.text.contains('취소'),
      ));
    }
    amountAnchors.sort((a, b) => a.line.top.compareTo(b.line.top));

    // Filter non-anchor left-column content lines (skip icon glyphs & chrome).
    final amountSet = amountAnchors.map((a) => a.line).toSet();
    final contentLines = doc.lines.where((line) {
      if (amountSet.contains(line)) return false;
      if (line.top < singleScreenH * 0.045) return false;
      final trimmed = line.text.trim();
      if (trimmed.isEmpty) return false;
      if (_chromeNoiseRegex.hasMatch(trimmed)) return false;
      if (_weekdayRegex.hasMatch(trimmed)) return false;
      if (_parseDateHeader(
            trimmed,
            activeYear: activeYear,
            activeMonth: activeMonth,
            referenceDateLocal: referenceDateLocal,
            overrideYear: overrideYear,
          ) !=
          null) {
        return false;
      }
      // Reject far-left circular brand-icon OCR noise (e.g. "0", "W", tiny text).
      if (line.left < w * 0.14 &&
          (trimmed.length <= 2 || line.height < medianH * 0.65)) {
        return false;
      }
      if (trimmed.contains('잔액') || trimmed.contains('가용한도')) return false;
      return true;
    }).toList();

    final usedLines = <OcrLineBox>{};
    final candidates = <StatementImportCandidate>[];

    for (var i = 0; i < amountAnchors.length; i++) {
      final anchor = amountAnchors[i];
      final amtLine = anchor.line;

      // Active date section header immediately above this anchor.
      var txDate = DateTime(activeYear, activeMonth, referenceDateLocal.day);
      for (final dh in dateHeaders) {
        if (dh.top <= amtLine.centerY) {
          txDate = dh.date;
        } else {
          break;
        }
      }

      // Upper Y boundary for sub-lines: next anchor or next date header.
      final nextAnchorTop = i + 1 < amountAnchors.length
          ? amountAnchors[i + 1].line.top - medianH * 0.35
          : h;
      final nextHeaderTop = dateHeaders
          .where((dh) => dh.top > amtLine.bottom)
          .map((dh) => dh.top - medianH * 0.25)
          .firstOrNull;
      final lowerBound =
          (nextHeaderTop != null && nextHeaderTop < nextAnchorTop)
          ? nextHeaderTop
          : nextAnchorTop;

      // Pair with closest Y-aligned left-column merchant line.
      OcrLineBox? merchantLine;
      var bestDist = double.infinity;
      for (final line in contentLines) {
        if (usedLines.contains(line)) continue;
        if (line.left > w * 0.62) continue;
        final dist = (line.centerY - amtLine.centerY).abs();
        if (dist <= medianH * 1.25 && dist < bestDist) {
          bestDist = dist;
          merchantLine = line;
        }
      }

      if (merchantLine != null) {
        usedLines.add(merchantLine);
      }

      // Collect sub-lines immediately beneath this row for memo/time/FX/cancel.
      final subLines = contentLines.where((line) {
        if (usedLines.contains(line)) return false;
        final deltaY = line.top - amtLine.top;
        if (deltaY <= medianH * 0.35) return false;
        if (deltaY > medianH * 3.4) return false;
        if (line.centerY >= lowerBound) return false;
        // Skip far-left garbled icon OCR rows sitting next to the card subtitle.
        if (line.left < w * 0.14 && line.right < w * 0.25) return false;
        return true;
      }).toList()..sort((a, b) => a.top.compareTo(b.top));

      for (final s in subLines) {
        usedLines.add(s);
      }

      var hour = 12;
      var minute = 0;
      var hasTime = false;
      var isCancelled = anchor.isCancelledHint;
      final memoParts = <String>[];
      var fxNote = '';

      for (final sub in subLines) {
        final txt = _stripIconLeadNoise(sub.text.trim());
        if (txt.isEmpty) continue;
        if (txt.contains('취소')) isCancelled = true;

        final tm = _timeRegex.firstMatch(txt);
        if (tm != null && !hasTime) {
          final parsedH = int.tryParse(tm.group(1)!);
          final parsedM = int.tryParse(tm.group(2)!);
          if (parsedH != null &&
              parsedM != null &&
              parsedH >= 0 &&
              parsedH <= 23 &&
              parsedM >= 0 &&
              parsedM <= 59) {
            hour = parsedH;
            minute = parsedM;
            hasTime = true;
          }
        }
        final fxMatch = _foreignParenRegex.firstMatch(txt);
        if (fxMatch != null) {
          fxNote = fxMatch.group(0)!.trim();
        }
        memoParts.add(txt);
      }

      final merchantText = merchantLine != null
          ? CardStatementParser.normalizeWhitespace(
              _stripLeadingIconDigit(merchantLine.text),
            )
          : '';
      final isIncome =
          !isCancelled &&
          (anchor.hasExplicitPlus ||
              merchantText.contains('입금') ||
              merchantText.contains('배당') ||
              merchantText.contains('돈 받기'));

      final kind = isCancelled
          ? StatementRowKind.cancelled
          : (isIncome ? StatementRowKind.income : StatementRowKind.expense);
      final finalMerchant = merchantText.isEmpty ? '미확인 가맹점' : merchantText;

      candidates.add(
        StatementImportCandidate(
          id: 'stmt_ocr_${docIndex}_$i',
          timestampLocal: DateTime(
            txDate.year,
            txDate.month,
            txDate.day,
            hour,
            minute,
          ),
          hasExplicitTime: hasTime,
          merchant: finalMerchant,
          amountKrw: anchor.signedAmount.abs(),
          kind: kind,
          categoryName: isIncome
              ? '기타'
              : CardStatementParser.inferExpenseCategoryName(finalMerchant),
          memo: memoParts.join(' · '),
          foreignCurrencyNote: fxNote,
          needsReview: merchantText.isEmpty,
          origin: StatementImportOrigin.screenshotOcr,
        ),
      );
    }

    return candidates;
  }

  static List<StatementImportCandidate> _deduplicateOverlap(
    List<StatementImportCandidate> existing,
    List<StatementImportCandidate> incoming,
  ) {
    final maxOverlap = existing.length < incoming.length
        ? existing.length
        : incoming.length;
    for (var k = maxOverlap; k >= 1; k--) {
      var matches = true;
      for (var i = 0; i < k; i++) {
        final a = existing[existing.length - k + i];
        final b = incoming[i];
        if (a.dateKey != b.dateKey ||
            a.amountKrw != b.amountKrw ||
            a.kind != b.kind ||
            a.merchant != b.merchant) {
          matches = false;
          break;
        }
      }
      if (matches) {
        return incoming.sublist(k);
      }
    }
    return incoming;
  }

  static DateTime? _parseDateHeader(
    String raw, {
    required int activeYear,
    required int activeMonth,
    required DateTime referenceDateLocal,
    int? overrideYear,
  }) {
    final trimmed = raw.trim();
    if (trimmed == '오늘') {
      return DateTime(
        referenceDateLocal.year,
        referenceDateLocal.month,
        referenceDateLocal.day,
      );
    }
    if (trimmed == '어제') {
      final y = referenceDateLocal.subtract(const Duration(days: 1));
      return DateTime(y.year, y.month, y.day);
    }
    final full = _fullDateHeaderRegex.firstMatch(trimmed);
    if (full != null) {
      final y = overrideYear ?? int.parse(full.group(1)!);
      final m = int.parse(full.group(2)!);
      final d = int.parse(full.group(3)!);
      if (_isValidDate(y, m, d)) return DateTime(y, m, d);
    }
    final md = _monthDayHeaderRegex.firstMatch(trimmed);
    if (md != null) {
      final m = int.parse(md.group(1)!);
      final d = int.parse(md.group(2)!);
      final y =
          overrideYear ??
          (m > referenceDateLocal.month
              ? referenceDateLocal.year - 1
              : activeYear);
      if (_isValidDate(y, m, d)) return DateTime(y, m, d);
    }
    final dayOnly = _dayOnlyHeaderRegex.firstMatch(trimmed);
    if (dayOnly != null) {
      final d = int.parse(dayOnly.group(1)!);
      if (_isValidDate(activeYear, activeMonth, d)) {
        return DateTime(activeYear, activeMonth, d);
      }
    }
    final sd = _shortSlashDotDateRegex.firstMatch(trimmed);
    if (sd != null) {
      final m = int.parse(sd.group(1)!);
      final d = int.parse(sd.group(2)!);
      final y =
          overrideYear ??
          (m > referenceDateLocal.month
              ? referenceDateLocal.year - 1
              : activeYear);
      if (_isValidDate(y, m, d)) return DateTime(y, m, d);
    }
    return null;
  }

  /// Parses OCR KRW tokens handling common Korean OCR separator quirks
  /// (e.g. `-2 000원` → `-2000`, `+13.560원` → `+13560`).
  static ({int signedAmount, bool hasExplicitPlus})? _parseKrwAmountToken(
    String raw,
  ) {
    final trimmed = raw.trim();
    final match = _amountKrwRegex.firstMatch(trimmed);
    if (match == null) return null;
    final sign = match.group(1) ?? '';
    final digitsRaw = match.group(2) ?? '';

    // Only treat `.` or space as thousands separator when followed by 3-digit groups.
    final normalizedDigits = digitsRaw
        .replaceAll(',', '')
        .replaceAll(RegExp(r'[.\s]+(?=\d{3}(?:[.\s]|$))'), '')
        .replaceAll(' ', '');
    final value = int.tryParse(normalizedDigits);
    if (value == null || value <= 0) return null;
    return (
      signedAmount: sign == '-' ? -value : value,
      hasExplicitPlus: sign == '+',
    );
  }

  static String _stripLeadingIconDigit(String text) =>
      text.replaceFirst(RegExp(r'^[0O]\s+(?=[가-힣A-Za-z])'), '').trim();

  static String _stripIconLeadNoise(String text) =>
      text.replaceFirst(RegExp(r'^[_)\]}|뇨」]+\s*'), '').trim();

  static double _medianHeight(List<OcrLineBox> lines) {
    final heights = lines.map((l) => l.height).where((h) => h > 4).toList()
      ..sort();
    if (heights.isEmpty) return 24.0;
    return heights[heights.length ~/ 2];
  }

  static double _bandCenterY(List<OcrLineBox> band) =>
      band.map((l) => l.centerY).reduce((a, b) => a + b) / band.length;

  static bool _isValidDate(int year, int month, int day) {
    if (year < 1990 || year > 2100 || month < 1 || month > 12 || day < 1) {
      return false;
    }
    return day <= DateTime(year, month + 1, 0).day;
  }
}
