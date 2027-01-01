import '../domain/finance_models.dart';
import '../platform/payment_notification_parser.dart';
import '../utils/spreadsheet_parser.dart';
import 'card_statement_models.dart';

/// Pure-Dart parser for Korean card/bank statements (Excel, CSV, TSV, SMS/text).
abstract final class CardStatementParser {
  static final _approvalRegex = RegExp(r'승인\s*(\d{5,12})');
  static final _disclaimerPrefixRegex = RegExp(r'^[*※#]+');
  static final _summaryKeywordRegex = RegExp(
    r'^(?:총\s*\d+\s*건|합계|총계|소계|누계|total\b|sum\b)',
    caseSensitive: false,
  );
  static final _whitespaceRegex = RegExp(r'\s+');

  /// Extracts an approval number stored inside a [PaymentLog.memo], if present.
  static String? extractApprovalNumberFromMemo(String memo) {
    final match = _approvalRegex.firstMatch(memo);
    return match?.group(1);
  }

  /// Finds the true header row inside the first 25 non-empty rows of [rows].
  static int findHeaderRowIndex(List<List<String>> rows) {
    var bestIdx = 0;
    var bestScore = -1;
    final limit = rows.length < 25 ? rows.length : 25;
    for (var i = 0; i < limit; i++) {
      final row = rows[i];
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;
      final score = _scoreHeaderRow(row);
      if (score > bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }
    return bestScore >= 4 ? bestIdx : 0;
  }

  static int _scoreHeaderRow(List<String> row) {
    var score = 0;
    var nonEmpty = 0;
    for (final raw in row) {
      final h = _normHeader(raw);
      if (h.isEmpty) continue;
      nonEmpty++;
      if (_dateHeaderScore(h) >= 70) score += 3;
      if (_merchantHeaderScore(h) >= 70) score += 3;
      if (_amountHeaderScore(h) >= 70) score += 3;
      if (h.contains('승인번호') || h.contains('이용카드') || h.contains('카드구분')) {
        score += 2;
      }
      if (h.contains('매입구분') || h.contains('이용구분') || h.contains('취소상태')) {
        score += 2;
      }
      if (h.contains('카테고리') || h.contains('분류') || h.contains('업종')) {
        score += 1;
      }
    }
    if (nonEmpty <= 1) return 0;
    return score;
  }

  /// Detects column mapping with priority scoring so `최초결제일자` and
  /// `해외이용금액` never override `거래일` and `금액`.
  static StatementColumnMapping detectColumns(
    List<List<String>> allRows, {
    int? forcedHeaderRowIndex,
  }) {
    if (allRows.isEmpty) {
      return const StatementColumnMapping(
        headerRowIndex: 0,
        dateCol: 0,
        merchantCol: 0,
        amountCol: 0,
      );
    }
    final headerIdx = forcedHeaderRowIndex ?? findHeaderRowIndex(allRows);
    final headers = allRows[headerIdx];

    final dateCol = _bestColumn(headers, _dateHeaderScore, fallback: 0);
    final timeCol = _bestColumn(
      headers,
      (h) => _timeHeaderScore(h),
      exclude: {dateCol},
    );
    final merchantCol = _bestColumn(
      headers,
      _merchantHeaderScore,
      exclude: {dateCol},
      fallback: headers.length > 1 ? 1 : 0,
    );
    final amountCol = _bestColumn(
      headers,
      _amountHeaderScore,
      exclude: {dateCol, merchantCol},
      fallback: headers.length > 2 ? 2 : 0,
    );

    final depositCol = _bestColumn(
      headers,
      (h) => (h.contains('입금액') || h.contains('입금금액')) ? 90 : 0,
      exclude: {dateCol, merchantCol, amountCol},
    );
    final cardTypeCol = _bestColumn(
      headers,
      (h) => h.contains('카드구분') ? 90 : 0,
    );
    final cardNameCol = _bestColumn(
      headers,
      (h) => (h.contains('이용카드') || h.contains('카드명') || h.contains('카드번호'))
          ? 90
          : 0,
    );
    final industryCol = _bestColumn(
      headers,
      (h) => (h == '업종' || h.contains('업종명') || h.contains('mcc')) ? 90 : 0,
    );
    final categoryCol = _bestColumn(
      headers,
      (h) => (h.contains('카테고리') || h.contains('분류') || h.contains('category'))
          ? 95
          : 0,
    );
    final approvalNoCol = _bestColumn(
      headers,
      (h) => (h.contains('승인번호') || h.contains('approval')) ? 95 : 0,
    );
    final purchaseStatusCol = _bestColumn(
      headers,
      (h) => (h.contains('매입구분') || h.contains('승인상태') || h.contains('거래구분'))
          ? 90
          : 0,
    );
    final installmentCol = _bestColumn(
      headers,
      (h) => (h.contains('이용구분') || h.contains('할부구분') || h == '할부') ? 90 : 0,
    );
    final currencyCol = _bestColumn(
      headers,
      (h) =>
          (h.contains('거래통화') || h == '통화' || h.contains('currency')) ? 90 : 0,
    );
    final foreignAmountCol = _bestColumn(
      headers,
      (h) => (h.contains('해외이용금액') || h.contains('외화금액') || h.contains('현지금액'))
          ? 95
          : 0,
    );
    final cancelStatusCol = _bestColumn(
      headers,
      (h) => (h.contains('취소상태') || h.contains('취소여부') || h.contains('취소구분'))
          ? 95
          : 0,
    );

    return StatementColumnMapping(
      headerRowIndex: headerIdx,
      dateCol: dateCol,
      timeCol: timeCol,
      merchantCol: merchantCol,
      amountCol: amountCol,
      depositCol: depositCol,
      cardTypeCol: cardTypeCol,
      cardNameCol: cardNameCol,
      industryCol: industryCol,
      categoryCol: categoryCol,
      approvalNoCol: approvalNoCol,
      purchaseStatusCol: purchaseStatusCol,
      installmentCol: installmentCol,
      currencyCol: currencyCol,
      foreignAmountCol: foreignAmountCol,
      cancelStatusCol: cancelStatusCol,
    );
  }

  static String _normHeader(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');

  static int _bestColumn(
    List<String> headers,
    int Function(String normHeader) scorer, {
    Set<int> exclude = const {},
    int fallback = -1,
  }) {
    var bestIdx = -1;
    var bestScore = 0;
    for (var i = 0; i < headers.length; i++) {
      if (exclude.contains(i)) continue;
      final score = scorer(_normHeader(headers[i]));
      if (score > bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }
    return bestIdx >= 0 ? bestIdx : fallback;
  }

  static int _dateHeaderScore(String h) {
    if (h.isEmpty) return 0;
    if (h.contains('최초결제') ||
        h.contains('결제예정') ||
        h.contains('청구일') ||
        h.contains('매입일') ||
        h.contains('취소일')) {
      return 0;
    }
    if (h == '거래일시' || h == '이용일시' || h == '승인일시') return 100;
    if (h == '거래일자' || h == '이용일자' || h == '승인일자') return 95;
    if (h == '거래일' || h == '이용일' || h == '승인일') return 90;
    if (h == '결제일시' || h == '결제일자' || h == '결제일') return 82;
    if (h == '날짜' || h == '일자' || h == '일시') return 80;
    if (h == 'date' || h == 'datetime' || h == 'transactiondate') return 85;
    if (h.contains('거래일') || h.contains('이용일') || h.contains('승인일')) return 72;
    if (h.contains('날짜') || h.contains('date')) return 60;
    return 0;
  }

  static int _timeHeaderScore(String h) {
    if (h == '거래시간' || h == '승인시간' || h == '이용시간' || h == '시간') return 90;
    if (h == 'time') return 85;
    return 0;
  }

  static int _merchantHeaderScore(String h) {
    if (h.isEmpty) return 0;
    if (h.contains('금액') || h.contains('번호') || h.contains('일자')) return 0;
    if (h == '가맹점명' || h == '이용가맹점' || h == '상호명') return 100;
    if (h == '가맹점' || h == '상호' || h == '사용처' || h == '결제처') return 94;
    if (h == '거래내용' || h == '적요' || h == '내역' || h == '내용') return 82;
    if (h == 'merchant' || h == 'title' || h == 'description') return 88;
    if (h.contains('가맹점') || h.contains('상호') || h.contains('merchant')) {
      return 74;
    }
    if (h.contains('내용') || h.contains('내역') || h.contains('적요')) return 62;
    return 0;
  }

  static int _amountHeaderScore(String h) {
    if (h.isEmpty) return 0;
    if (h.contains('해외') ||
        h.contains('외화') ||
        h.contains('현지') ||
        h.contains('할인') ||
        h.contains('포인트') ||
        h.contains('혜택') ||
        h.contains('수수료') ||
        h.contains('잔액') ||
        h.contains('한도')) {
      return 0;
    }
    if (h == '금액' || h == '원화금액' || h == '국내이용금액') return 100;
    if (h == '이용금액' || h == '승인금액' || h == '결제금액' || h == '거래금액') return 96;
    if (h == '출금액' || h == '출금금액' || h == '지출금액' || h == 'amount') return 92;
    if (h.contains('이용금액') || h.contains('승인금액') || h.contains('결제금액')) {
      return 84;
    }
    if (h.contains('금액') || h.contains('amount') || h.contains('price')) {
      return 70;
    }
    return 0;
  }

  /// Parses spreadsheet rows into [StatementImportCandidate] items.
  static List<StatementImportCandidate> parseTableRows(
    List<List<String>> allRows, {
    StatementColumnMapping? mapping,
    List<PaymentLog> existingPayments = const [],
    DateTime? referenceDateLocal,
    StatementImportOrigin origin = StatementImportOrigin.spreadsheet,
  }) {
    if (allRows.isEmpty) return const [];
    final map = mapping ?? detectColumns(allRows);
    final dataRows = map.headerRowIndex + 1 < allRows.length
        ? allRows.sublist(map.headerRowIndex + 1)
        : const <List<String>>[];

    final candidates = <StatementImportCandidate>[];
    for (var i = 0; i < dataRows.length; i++) {
      final row = dataRows[i];
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;

      final firstNonEmpty = row
          .firstWhere((c) => c.trim().isNotEmpty, orElse: () => '')
          .trim();
      if (_disclaimerPrefixRegex.hasMatch(firstNonEmpty)) continue;

      final rawDate = _cell(row, map.dateCol);
      final rawTime = _cell(row, map.timeCol);
      final rawMerchant = normalizeWhitespace(_cell(row, map.merchantCol));

      if (_summaryKeywordRegex.hasMatch(rawMerchant) ||
          _summaryKeywordRegex.hasMatch(firstNonEmpty)) {
        continue;
      }

      final parsedDt = parseDateTimeLocal(
        rawDate,
        separateTime: rawTime,
        referenceDateLocal: referenceDateLocal,
      );
      if (parsedDt == null) continue;

      final rawAmountStr = _cell(row, map.amountCol);
      final rawDepositStr = _cell(row, map.depositCol);
      final signedAmount = parseSignedKrwAmount(rawAmountStr);
      final signedDeposit = parseSignedKrwAmount(rawDepositStr);

      final purchaseStatus = _cell(row, map.purchaseStatusCol);
      final cancelStatus = _cell(row, map.cancelStatusCol);
      final installment = _cell(row, map.installmentCol);
      final currency = _cell(row, map.currencyCol).toUpperCase();
      final foreignRaw = _cell(row, map.foreignAmountCol);
      final cardType = _cell(row, map.cardTypeCol);
      final cardName = _cell(row, map.cardNameCol);
      final approvalNo = _cell(row, map.approvalNoCol).trim();
      final industry = _cell(row, map.industryCol);
      final explicitCategory = _cell(row, map.categoryCol);

      final statusBlob = '$purchaseStatus $cancelStatus';
      final isCancelled =
          statusBlob.contains('취소') ||
          (signedAmount != null &&
              signedAmount < 0 &&
              !statusBlob.contains('입금'));
      final isIncome =
          !isCancelled &&
          ((signedDeposit != null &&
                  signedDeposit > 0 &&
                  (signedAmount == null || signedAmount == 0)) ||
              statusBlob.contains('입금') ||
              statusBlob.contains('배당') ||
              statusBlob.contains('이자'));

      final effectiveSigned =
          isIncome && signedDeposit != null && signedDeposit > 0
          ? signedDeposit
          : signedAmount;
      if (effectiveSigned == null || effectiveSigned == 0) continue;

      final amountKrw = effectiveSigned.abs();
      final kind = isCancelled
          ? StatementRowKind.cancelled
          : (isIncome ? StatementRowKind.income : StatementRowKind.expense);

      final merchant = rawMerchant.isEmpty ? '가져온 항목' : rawMerchant;
      final cardLabel = _buildCardLabel(cardType, cardName);
      final foreignNote = _buildForeignNote(currency, foreignRaw);
      final memo = _buildMemo(
        cardLabel: cardLabel,
        installment: installment,
        foreignNote: foreignNote,
        isCancelled: isCancelled,
        approvalNo: approvalNo,
      );

      final hasExplicitCategory = explicitCategory.isNotEmpty;
      final categoryName = hasExplicitCategory
          ? explicitCategory
          : (isIncome
                ? '기타'
                : inferExpenseCategoryName(merchant, industry: industry));

      candidates.add(
        StatementImportCandidate(
          id: 'stmt_${origin.name}_$i',
          timestampLocal: parsedDt.dateTime,
          hasExplicitTime: parsedDt.hasExplicitTime,
          merchant: merchant,
          amountKrw: amountKrw,
          kind: kind,
          categoryName: categoryName,
          memo: memo,
          approvalNumber: approvalNo,
          cardLabel: cardLabel,
          foreignCurrencyNote: foreignNote,
          origin: origin,
          categoryIsExplicit: hasExplicitCategory,
        ),
      );
    }

    return markDuplicates(candidates, existingPayments: existingPayments);
  }

  /// Parses pasted text as TSV/CSV table OR multi-line Korean card/SMS messages.
  static List<StatementImportCandidate> parsePastedStatementOrMessages(
    String text, {
    List<PaymentLog> existingPayments = const [],
    DateTime? referenceDateLocal,
  }) {
    final clean = text.startsWith('\uFEFF') ? text.substring(1) : text;
    if (clean.trim().isEmpty) return const [];

    final nonEmptyLines = clean
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (nonEmptyLines.isEmpty) return const [];

    final hasTabs = nonEmptyLines.take(5).any((l) => l.contains('\t'));
    final hasCsvCommas =
        nonEmptyLines.length >= 2 &&
        nonEmptyLines.take(5).every((l) => l.contains(','));
    if (hasTabs || hasCsvCommas) {
      final table = parseDelimitedText(clean);
      if (table.length >= 2) {
        final headerIdx = findHeaderRowIndex(table);
        if (_scoreHeaderRow(table[headerIdx]) >= 4) {
          return parseTableRows(
            table,
            existingPayments: existingPayments,
            referenceDateLocal: referenceDateLocal,
            origin: StatementImportOrigin.pastedText,
          );
        }
      }
    }

    // Fallback: parse individual SMS / KakaoTalk / card approval lines.
    final ref = referenceDateLocal ?? DateTime.now();
    final candidates = <StatementImportCandidate>[];
    final chunks = _splitMessageChunks(nonEmptyLines);

    for (var i = 0; i < chunks.length; i++) {
      final chunk = chunks[i];
      final parsedNotif = PaymentNotificationParser.parse(
        packageName: 'com.samsung.android.messaging',
        title: '[Web발신]',
        text: chunk.contains('[Web발신]') ? chunk : '[Web발신] $chunk',
      );

      final parsedDt =
          _extractDateFromFreeText(chunk, ref) ??
          (
            dateTime: DateTime(ref.year, ref.month, ref.day, 12, 0),
            hasExplicitTime: false,
          );

      if (parsedNotif != null) {
        final kind = parsedNotif.isCancellation
            ? StatementRowKind.cancelled
            : (parsedNotif.isIncome
                  ? StatementRowKind.income
                  : StatementRowKind.expense);
        candidates.add(
          StatementImportCandidate(
            id: 'stmt_txt_$i',
            timestampLocal: parsedDt.dateTime,
            hasExplicitTime: parsedDt.hasExplicitTime,
            merchant: normalizeWhitespace(parsedNotif.merchant),
            amountKrw: parsedNotif.amount,
            kind: kind,
            categoryName: parsedNotif.isIncome
                ? '기타'
                : inferExpenseCategoryName(parsedNotif.merchant),
            memo: parsedNotif.sourceLabel,
            cardLabel: parsedNotif.sourceLabel,
            needsReview: parsedNotif.needsUserReview,
            origin: StatementImportOrigin.pastedText,
          ),
        );
        continue;
      }

      // Simple free-form line fallback: "<date?> <merchant> <amount>원"
      final amtMatch = RegExp(
        r'([+-]?)\s*(?:₩|￦)?\s*([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{2,})\s*원',
      ).firstMatch(chunk);
      if (amtMatch == null) continue;
      final sign = amtMatch.group(1) ?? '';
      final rawAmt = int.tryParse(amtMatch.group(2)!.replaceAll(',', '')) ?? 0;
      if (rawAmt <= 0) continue;

      final stripped = normalizeWhitespace(
        chunk
            .replaceFirst(amtMatch.group(0)!, ' ')
            .replaceAll(
              RegExp(r'\d{2,4}[./\-]\d{1,2}[./\-]\d{1,2}(?:\s+\d{1,2}:\d{2})?'),
              ' ',
            )
            .replaceAll(RegExp(r'\d{1,2}/\d{1,2}(?:\s+\d{1,2}:\d{2})?'), ' '),
      );
      final isCancelled = chunk.contains('취소');
      final isIncome = !isCancelled && (sign == '+' || chunk.contains('입금'));
      final kind = isCancelled
          ? StatementRowKind.cancelled
          : (isIncome ? StatementRowKind.income : StatementRowKind.expense);
      final merchant = stripped.isEmpty ? '미확인 가맹점' : stripped;
      candidates.add(
        StatementImportCandidate(
          id: 'stmt_txt_$i',
          timestampLocal: parsedDt.dateTime,
          hasExplicitTime: parsedDt.hasExplicitTime,
          merchant: merchant,
          amountKrw: rawAmt,
          kind: kind,
          categoryName: isIncome ? '기타' : inferExpenseCategoryName(merchant),
          needsReview: stripped.isEmpty,
          origin: StatementImportOrigin.pastedText,
        ),
      );
    }

    return markDuplicates(candidates, existingPayments: existingPayments);
  }

  static List<String> _splitMessageChunks(List<String> lines) {
    final hasWebMarker = lines.any(
      (l) => l.contains('[Web발신]') || RegExp(r'^\[[^\]]+\]').hasMatch(l),
    );
    if (!hasWebMarker) return lines;

    final chunks = <String>[];
    final buf = StringBuffer();
    for (final line in lines) {
      final isStart =
          line.contains('[Web발신]') ||
          RegExp(
            r'^\[(?:신한|국민|KB|현대|삼성|우리|하나|롯데|농협|NH|BC|카카오|토스)',
            caseSensitive: false,
          ).hasMatch(line);
      if (isStart && buf.isNotEmpty) {
        chunks.add(buf.toString().trim());
        buf.clear();
      }
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(line.trim());
    }
    if (buf.isNotEmpty) chunks.add(buf.toString().trim());
    return chunks;
  }

  static ({DateTime dateTime, bool hasExplicitTime})? _extractDateFromFreeText(
    String text,
    DateTime ref,
  ) {
    final full = RegExp(
      r'(\d{4})[./\-](\d{1,2})[./\-](\d{1,2})(?:\s+(\d{1,2}):(\d{2}))?',
    ).firstMatch(text);
    if (full != null) {
      final y = int.parse(full.group(1)!);
      final m = int.parse(full.group(2)!);
      final d = int.parse(full.group(3)!);
      final h = int.tryParse(full.group(4) ?? '');
      final min = int.tryParse(full.group(5) ?? '');
      if (_isValidYmd(y, m, d)) {
        return (
          dateTime: DateTime(y, m, d, h ?? 12, min ?? 0),
          hasExplicitTime: h != null && min != null,
        );
      }
    }
    final shortMd = RegExp(r'(\d{1,2})/(\d{1,2})(?:\s+(\d{1,2}):(\d{2}))?')
        .firstMatch(text);
    if (shortMd != null) {
      final m = int.parse(shortMd.group(1)!);
      final d = int.parse(shortMd.group(2)!);
      final h = int.tryParse(shortMd.group(3) ?? '');
      final min = int.tryParse(shortMd.group(4) ?? '');
      final y = m > ref.month ? ref.year - 1 : ref.year;
      if (_isValidYmd(y, m, d)) {
        return (
          dateTime: DateTime(y, m, d, h ?? 12, min ?? 0),
          hasExplicitTime: h != null && min != null,
        );
      }
    }
    return null;
  }

  /// Marks duplicates 1-to-1 against [existingPayments] without conflating
  /// rows that carry distinct non-empty approval numbers.
  static List<StatementImportCandidate> markDuplicates(
    List<StatementImportCandidate> candidates, {
    required List<PaymentLog> existingPayments,
  }) {
    final activeExisting = existingPayments.where((p) => !p.isDeleted).toList();
    final matchedExistingIds = <String>{};
    final result = <StatementImportCandidate>[];

    for (final c in candidates) {
      PaymentLog? matched;
      if (c.approvalNumber.isNotEmpty) {
        matched = activeExisting.where((p) {
          if (matchedExistingIds.contains(p.id)) return false;
          final existingApproval = extractApprovalNumberFromMemo(p.memo);
          return existingApproval == c.approvalNumber &&
              _kindMatchesPayment(c.kind, p);
        }).firstOrNull;
      }

      if (matched == null) {
        final normCand = _normalizeMerchantKey(c.merchant);
        matched = activeExisting.where((p) {
          if (matchedExistingIds.contains(p.id)) return false;
          if (!_kindMatchesPayment(c.kind, p)) return false;
          if (p.amount != c.amountKrw) return false;
          final localTs = p.timestampUtc.toLocal();
          final pDateKey =
              '${localTs.year.toString().padLeft(4, '0')}-${localTs.month.toString().padLeft(2, '0')}-${localTs.day.toString().padLeft(2, '0')}';
          if (pDateKey != c.dateKey) {
            return false;
          }
          final existingApproval = extractApprovalNumberFromMemo(p.memo);
          if (c.approvalNumber.isNotEmpty &&
              existingApproval != null &&
              existingApproval != c.approvalNumber) {
            return false;
          }
          final normExisting = _normalizeMerchantKey(p.merchant);
          return normCand.isNotEmpty &&
              normExisting.isNotEmpty &&
              (normCand == normExisting ||
                  normCand.contains(normExisting) ||
                  normExisting.contains(normCand));
        }).firstOrNull;
      }

      if (matched != null) {
        matchedExistingIds.add(matched.id);
        result.add(c.copyWith(isDuplicate: true, selected: false));
      } else {
        result.add(c.copyWith(isDuplicate: false));
      }
    }
    return result;
  }

  static bool _kindMatchesPayment(StatementRowKind kind, PaymentLog p) =>
      switch (kind) {
        StatementRowKind.cancelled => p.isCancelled,
        StatementRowKind.income => p.isIncome && !p.isCancelled,
        StatementRowKind.expense => !p.isCancelled && !p.isIncome,
      };

  static String _normalizeMerchantKey(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'\(주\)|주식회사|유한회사|\(사\)'), '')
      .replaceAll(RegExp(r'[^a-z0-9가-힣]'), '');

  /// Infers a clean Tday expense category name from Korean merchant and MCC [industry].
  static String inferExpenseCategoryName(
    String merchant, {
    String industry = '',
  }) {
    final text = '${merchant.toLowerCase()} ${industry.toLowerCase()}';

    if (_containsAny(text, const [
      '스타벅스',
      '커피',
      '카페',
      'cafe',
      '이디야',
      '투썸',
      '컴포즈',
      '메가mgc',
      '메가커피',
      '빽다방',
      '할리스',
      '폴바셋',
    ])) {
      return '카페';
    }
    if (_containsAny(text, const [
      '구글페이먼트',
      '구글페이먼츠',
      'googlepayment',
      '배민클럽',
      '유튜브',
      'youtube',
      '넷플릭스',
      'netflix',
      '스포티파이',
      'spotify',
      '디즈니',
      '티빙',
      '웨이브',
      '쿠팡와우',
      '네이버플러스',
      '통신요금',
      'kt통신',
      'sk텔레콤',
      'lgu+',
      '자동납부',
      '구독',
      'icloud',
      'openai',
      'chatgpt',
      'claude',
    ])) {
      return '구독';
    }
    if (_containsAny(text, const [
      'rent a car',
      '렌터카',
      '렌트카',
      '아마노코리아',
      '주차',
      '티머니',
      '택시',
      '지하철',
      '버스',
      '코레일',
      'srt',
      'ktx',
      '카카오t',
      '주유',
      '하이패스',
      '고속도로',
      '우버',
      '항공',
    ])) {
      return '교통';
    }
    if (_containsAny(text, const [
      'pc방',
      '피씨',
      'flex pc',
      '유어크루 pc',
      'zaiko',
      'e-ticket',
      'ticket',
      '티켓',
      '인터파크',
      '예스24',
      'cgv',
      '롯데시네마',
      '메가박스',
      '영화',
      '노래방',
      '볼링',
      '스팀',
      'steam',
      '닌텐도',
      '플레이스테이션',
      '게임',
      '전시',
      '공연',
    ])) {
      return '문화·여가';
    }
    if (_containsAny(text, const [
      '병원',
      '의원',
      '약국',
      '치과',
      '한의원',
      '내과',
      '안과',
      '피부과',
      '건강검진',
      '의료',
    ])) {
      return '의료·건강';
    }
    if (_containsAny(text, const [
      '칼국수',
      '김치찌개',
      '식당',
      '배달의민족',
      '배달',
      '쿠팡이츠',
      '요기요',
      '하이도조',
      '아이스크림',
      '휴게소',
      '베이커리',
      '빵집',
      '치킨',
      '피자',
      '버거',
      '맥도날드',
      '분식',
      '라멘',
      '초밥',
      '국밥',
      '음식',
    ])) {
      return '식비';
    }
    if (_containsAny(text, const [
      '쿠팡',
      'coupang',
      '씨유(cu)',
      'cu',
      'gs25',
      '이마트24',
      '세븐일레븐',
      '올리브영',
      '다이소',
      '무신사',
      '네이버페이',
      '편의점',
      '마트',
      '백화점',
      '쇼핑',
    ])) {
      return '쇼핑';
    }
    return '기타';
  }

  static bool _containsAny(String haystack, List<String> needles) =>
      needles.any(haystack.contains);

  /// Parses Korean/ISO/Excel-serial dates (optionally combining [separateTime]).
  static ({DateTime dateTime, bool hasExplicitTime})? parseDateTimeLocal(
    String rawDate, {
    String separateTime = '',
    DateTime? referenceDateLocal,
  }) {
    final trimmed = rawDate.trim();
    if (trimmed.isEmpty) return null;

    // Excel serial number (may include fractional time component).
    final serial = double.tryParse(trimmed);
    if (serial != null && serial > 20000 && serial < 100000) {
      final wholeDays = serial.floor();
      final frac = serial - wholeDays;
      final base = DateTime(1899, 12, 30).add(Duration(days: wholeDays));
      final totalSeconds = (frac * 86400).round();
      if (totalSeconds > 0) {
        final h = (totalSeconds ~/ 3600).clamp(0, 23);
        final m = ((totalSeconds % 3600) ~/ 60).clamp(0, 59);
        return (
          dateTime: DateTime(base.year, base.month, base.day, h, m),
          hasExplicitTime: true,
        );
      }
      final sepTime = _parseTimeOnly(separateTime);
      return (
        dateTime: DateTime(
          base.year,
          base.month,
          base.day,
          sepTime?.hour ?? 12,
          sepTime?.minute ?? 0,
        ),
        hasExplicitTime: sepTime != null,
      );
    }

    final normalized = trimmed
        .replaceAll('년', '-')
        .replaceAll('월', '-')
        .replaceAll('일', ' ')
        .replaceAll('시', ':')
        .replaceAll('분', '')
        .replaceAll('.', '-')
        .replaceAll('/', '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final match = RegExp(
      r'^(\d{2,4})-(\d{1,2})-(\d{1,2})(?:\s*(?:(오전|오후)\s*)?(\d{1,2}):(\d{2})(?::(\d{2}))?)?',
    ).firstMatch(normalized);
    if (match != null) {
      var year = int.parse(match.group(1)!);
      if (year < 100) year += 2000;
      final month = int.parse(match.group(2)!);
      final day = int.parse(match.group(3)!);
      if (!_isValidYmd(year, month, day)) return null;

      final amPm = match.group(4);
      final hourRaw = int.tryParse(match.group(5) ?? '');
      final minRaw = int.tryParse(match.group(6) ?? '');
      if (hourRaw != null && minRaw != null) {
        var hour = hourRaw;
        if (amPm == '오후' && hour < 12) hour += 12;
        if (amPm == '오전' && hour == 12) hour = 0;
        if (hour < 0 || hour > 23 || minRaw < 0 || minRaw > 59) return null;
        return (
          dateTime: DateTime(year, month, day, hour, minRaw),
          hasExplicitTime: true,
        );
      }

      final sepTime = _parseTimeOnly(separateTime);
      return (
        dateTime: DateTime(
          year,
          month,
          day,
          sepTime?.hour ?? 12,
          sepTime?.minute ?? 0,
        ),
        hasExplicitTime: sepTime != null,
      );
    }

    // Fallback: MM-DD using reference year.
    final ref = referenceDateLocal ?? DateTime.now();
    final mdMatch = RegExp(r'^(\d{1,2})-(\d{1,2})$').firstMatch(normalized);
    if (mdMatch != null) {
      final month = int.parse(mdMatch.group(1)!);
      final day = int.parse(mdMatch.group(2)!);
      final year = month > ref.month ? ref.year - 1 : ref.year;
      if (!_isValidYmd(year, month, day)) return null;
      final sepTime = _parseTimeOnly(separateTime);
      return (
        dateTime: DateTime(
          year,
          month,
          day,
          sepTime?.hour ?? 12,
          sepTime?.minute ?? 0,
        ),
        hasExplicitTime: sepTime != null,
      );
    }

    return null;
  }

  static ({int hour, int minute})? _parseTimeOnly(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final m = RegExp(r'^(?:(오전|오후)\s*)?(\d{1,2}):(\d{2})').firstMatch(trimmed);
    if (m == null) return null;
    var h = int.tryParse(m.group(2)!) ?? -1;
    final min = int.tryParse(m.group(3)!) ?? -1;
    if (m.group(1) == '오후' && h < 12) h += 12;
    if (m.group(1) == '오전' && h == 12) h = 0;
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return (hour: h, minute: min);
  }

  /// Parses signed KRW integer strings such as `-150,000`, `50,000원`, `(5,000)`.
  static int? parseSignedKrwAmount(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    final parenNeg = s.startsWith('(') && s.endsWith(')');
    if (parenNeg) s = s.substring(1, s.length - 1).trim();
    s = s
        .replaceAll('원', '')
        .replaceAll('₩', '')
        .replaceAll('￦', '')
        .replaceAll('KRW', '')
        .replaceAll(',', '')
        .replaceAll(' ', '')
        .trim();
    if (s.isEmpty) return null;
    // Strip trailing `.00` exported by some accounting sheets.
    final dotIdx = s.indexOf('.');
    if (dotIdx > 0 && RegExp(r'^\.\d+$').hasMatch(s.substring(dotIdx))) {
      s = s.substring(0, dotIdx);
    }
    final parsed = int.tryParse(s);
    if (parsed == null) return null;
    return parenNeg ? -parsed.abs() : parsed;
  }

  /// Collapses repeated internal whitespace in merchant names.
  static String normalizeWhitespace(String raw) =>
      raw.replaceAll(_whitespaceRegex, ' ').trim();

  static String _buildCardLabel(String cardType, String cardName) {
    final t = cardType.trim();
    final n = cardName.trim();
    if (t.isNotEmpty && n.isNotEmpty) return '$t($n)';
    return t.isNotEmpty ? t : n;
  }

  static String _buildForeignNote(String currency, String foreignRaw) {
    final amt = foreignRaw.trim();
    final cur = currency.trim();
    if (amt.isEmpty && cur.isEmpty) return '';
    if (cur.isNotEmpty && amt.isNotEmpty) return '$cur $amt';
    return cur.isNotEmpty ? cur : amt;
  }

  static String _buildMemo({
    required String cardLabel,
    required String installment,
    required String foreignNote,
    required bool isCancelled,
    required String approvalNo,
  }) {
    final parts = <String>[];
    if (cardLabel.isNotEmpty) parts.add(cardLabel);
    final inst = installment.trim();
    if (inst.isNotEmpty && foreignNote.isNotEmpty) {
      parts.add('$inst ($foreignNote)');
    } else if (inst.isNotEmpty) {
      parts.add(inst);
    } else if (foreignNote.isNotEmpty) {
      parts.add(foreignNote);
    }
    if (isCancelled) parts.add('승인취소');
    if (approvalNo.isNotEmpty) parts.add('승인 $approvalNo');
    return parts.join(' · ');
  }

  static bool _isValidYmd(int year, int month, int day) {
    if (year < 1990 || year > 2100) return false;
    if (month < 1 || month > 12) return false;
    if (day < 1 || day > 31) return false;
    return day <= DateTime(year, month + 1, 0).day;
  }

  static String _cell(List<String> row, int col) {
    if (col < 0 || col >= row.length) return '';
    return row[col].trim();
  }
}
