import '../data/tday_store.dart';
import '../domain/domain.dart';
import '../widgets/tday_category_icon.dart';

/// One parsed activity/expense slot extracted from natural-language input.
class ParsedQuickCaptureSlot {
  const ParsedQuickCaptureSlot({
    required this.title,
    required this.startLocal,
    required this.endLocal,
    required this.crossesMidnight,
    required this.categoryKey,
    required this.categoryLabel,
    this.amount,
  });

  final String title;
  final DateTime startLocal;
  final DateTime endLocal;
  final bool crossesMidnight;
  final String categoryKey;
  final String categoryLabel;
  final int? amount;
}

/// Result of [QuickCaptureParser.parse].
class QuickCaptureParseResult {
  const QuickCaptureParseResult({required this.slots, this.fallbackAmount});

  final List<ParsedQuickCaptureSlot> slots;
  final int? fallbackAmount;
}

/// Multi-slot Korean natural language parser for `AI 3초 빠른 기록`.
abstract final class QuickCaptureParser {
  static const _unnamedTimePointPattern =
      r'(?:익일\s*오전|익일\s*오후|익일|다음\s*날\s*오전|다음\s*날\s*오후|다음\s*날|오전|오후|새벽|밤|저녁|낮)?\s*'
      r'(?:\d{1,2}\s*:\s*\d{2}|\d{1,2}\s*시(?:\s*반|\s*\d{1,2}\s*분)?)';

  static final _namedPointRegex = RegExp(
    r'^(?<period>익일\s*오전|익일\s*오후|익일|다음\s*날\s*오전|다음\s*날\s*오후|다음\s*날|오전|오후|새벽|밤|저녁|낮)?\s*'
    r'(?:(?<hour>\d{1,2})\s*:\s*(?<minute>\d{2})|(?<khour>\d{1,2})\s*시(?:\s*(?<khalf>반)|\s*(?<kmin>\d{1,2})\s*분)?)$',
  );

  static final _rangeRegex = RegExp(
    '(?<start>$_unnamedTimePointPattern)\\s*(?:부터|~|-|–)\\s*'
    '(?<end>$_unnamedTimePointPattern)\\s*(?:까지(?:는|도)?|동안)?',
  );

  static final _amountRegex = RegExp(r'([0-9,]+)\s*원');

  static QuickCaptureParseResult parse(
    String rawText, {
    required DateTime targetDate,
    int? explicitAmountOverride,
  }) {
    final text = rawText.trim();
    if (text.isEmpty) {
      return QuickCaptureParseResult(
        slots: const [],
        fallbackAmount: explicitAmountOverride,
      );
    }

    final dayBase = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final matches = _rangeRegex.allMatches(text).toList();
    if (matches.isEmpty) {
      return QuickCaptureParseResult(
        slots: const [],
        fallbackAmount: explicitAmountOverride ?? _extractAmount(text),
      );
    }

    final slots = <ParsedQuickCaptureSlot>[];
    var lastEndMinutes = 0;

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final startRaw = _parseNamedPoint(m, isStart: true);
      final endRaw = _parseNamedPoint(m, isStart: false);
      if (startRaw == null || endRaw == null) continue;

      final resolved = _resolveRange(
        dayBase: dayBase,
        start: startRaw,
        end: endRaw,
        lastEndMinutes: lastEndMinutes,
      );
      lastEndMinutes = resolved.endTotalMinutes;

      final segStart = m.end;
      final segEnd = i + 1 < matches.length
          ? matches[i + 1].start
          : text.length;
      final rawActivity = text.substring(segStart, segEnd);
      final amount = _extractAmount(rawActivity);
      final title = _cleanActivityTitle(rawActivity);
      final cat = _inferCategory(title.isEmpty ? rawActivity : title);

      slots.add(
        ParsedQuickCaptureSlot(
          title: title.isEmpty ? cat.label : title,
          startLocal: resolved.startLocal,
          endLocal: resolved.endLocal,
          crossesMidnight: resolved.crossesMidnight,
          categoryKey: cat.key,
          categoryLabel: cat.label,
          amount: amount,
        ),
      );
    }

    return QuickCaptureParseResult(
      slots: slots,
      fallbackAmount: explicitAmountOverride ?? _extractAmount(text),
    );
  }

  /// Persists parsed slots as [ActivityBlock]s (and [PaymentLog]s) or falls
  /// back to [TdayStore.addQuickNote] when no time range is detected.
  static int commitToStore(
    TdayStore store, {
    required String rawText,
    required DateTime targetDate,
    int? explicitAmount,
    String? receiptPath,
    List<String> linkedPaymentIds = const [],
  }) {
    final text = rawText.trim();
    if (text.isEmpty) return 0;

    final parsed = parse(
      text,
      targetDate: targetDate,
      explicitAmountOverride: explicitAmount,
    );
    if (parsed.slots.isEmpty) {
      store.addQuickNote(
        text,
        amount: parsed.fallbackAmount,
        receiptPath: receiptPath,
      );
      return 1;
    }

    final nowUtc = DateTime.now().toUtc();
    final baseTs = nowUtc.microsecondsSinceEpoch;
    String? firstBlockId;
    for (var i = 0; i < parsed.slots.length; i++) {
      final slot = parsed.slots[i];
      final blockId = 'act_qc_${baseTs}_$i';
      firstBlockId ??= blockId;
      final timeCatId = _matchStoreCategoryId(
        store.categories,
        key: slot.categoryKey,
        preferExpense: false,
      );
      store.upsertActivity(
        ActivityBlock(
          id: blockId,
          title: slot.title,
          startUtc: slot.startLocal.toUtc(),
          endUtc: slot.endLocal.toUtc(),
          categoryId: timeCatId,
          photoPaths: receiptPath != null && i == 0 ? [receiptPath] : const [],
          sourceVersion: SourceVersion.aiDraft,
          updatedAtUtc: nowUtc,
        ),
      );

      final slotAmount =
          slot.amount ?? (i == parsed.slots.length - 1 ? explicitAmount : null);
      if (slotAmount != null && slotAmount > 0 && linkedPaymentIds.isEmpty) {
        final expCatId = _matchStoreCategoryId(
          store.categories,
          key: slot.categoryKey,
          preferExpense: true,
        );
        store.upsertPayment(
          PaymentLog(
            id: 'pay_qc_${baseTs}_$i',
            timestampUtc: slot.startLocal.toUtc(),
            amount: slotAmount,
            merchant: slot.title,
            categoryId: expCatId,
            activityBlockId: blockId,
            sourceVersion: SourceVersion.aiDraft,
          ),
        );
      }
    }

    if (firstBlockId != null && linkedPaymentIds.isNotEmpty) {
      for (final pid in linkedPaymentIds) {
        final p = store.payments.where((e) => e.id == pid).firstOrNull;
        if (p != null && !p.isDeleted) {
          store.upsertPayment(p.copyWith(activityBlockId: firstBlockId));
        }
      }
    }
    return parsed.slots.length;
  }

  static _RawTimePoint? _parseNamedPoint(
    RegExpMatch m, {
    required bool isStart,
  }) {
    final rawSlice = isStart ? m.namedGroup('start') : m.namedGroup('end');
    if (rawSlice == null) return null;

    final pointMatch = _namedPointRegex.firstMatch(rawSlice.trim());
    if (pointMatch == null) return null;

    final period = (pointMatch.namedGroup('period') ?? '').trim();
    final hourStr =
        pointMatch.namedGroup('hour') ?? pointMatch.namedGroup('khour');
    if (hourStr == null) return null;
    final hour = int.tryParse(hourStr);
    if (hour == null || hour < 0 || hour > 24) return null;

    var minute = 0;
    if (pointMatch.namedGroup('minute') != null) {
      minute = int.tryParse(pointMatch.namedGroup('minute')!) ?? 0;
    } else if (pointMatch.namedGroup('khalf') != null) {
      minute = 30;
    } else if (pointMatch.namedGroup('kmin') != null) {
      minute = int.tryParse(pointMatch.namedGroup('kmin')!) ?? 0;
    }

    return _RawTimePoint(
      hour: hour,
      minute: minute.clamp(0, 59),
      period: period,
    );
  }

  static ({
    DateTime startLocal,
    DateTime endLocal,
    bool crossesMidnight,
    int endTotalMinutes,
  })
  _resolveRange({
    required DateTime dayBase,
    required _RawTimePoint start,
    required _RawTimePoint end,
    required int lastEndMinutes,
  }) {
    var startMin = _applyPeriod(start.hour, start.minute, start.period);
    if (!start.hasExplicitPeriod && start.hour >= 1 && start.hour <= 11) {
      if (startMin < lastEndMinutes && startMin + 720 >= lastEndMinutes) {
        startMin += 720;
      }
    } else if (!start.hasExplicitPeriod &&
        start.hour == 12 &&
        lastEndMinutes >= 720) {
      startMin = 720 + start.minute;
    }
    if (start.isNextDay && startMin < 1440) {
      startMin += 1440;
    }

    var endMin = _applyPeriod(end.hour, end.minute, end.period);
    if (end.isNextDay) {
      if (end.hour == 0 || end.hour == 24) {
        endMin = 1440 + end.minute;
      } else if (endMin < 1440) {
        endMin += 1440;
      }
    } else {
      if (!end.hasExplicitPeriod && end.hour >= 1 && end.hour <= 11) {
        if (endMin <= startMin && endMin + 720 > startMin) {
          endMin += 720;
        }
      }
      if (endMin <= startMin) {
        endMin += 1440;
      }
    }

    final startLocal = dayBase.add(Duration(minutes: startMin));
    final endLocal = dayBase.add(Duration(minutes: endMin));
    final crossesMidnight =
        endLocal.year != startLocal.year ||
        endLocal.month != startLocal.month ||
        endLocal.day != startLocal.day;

    return (
      startLocal: startLocal,
      endLocal: endLocal,
      crossesMidnight: crossesMidnight,
      endTotalMinutes: endMin,
    );
  }

  static int _applyPeriod(int hour, int minute, String period) {
    if (hour == 24) return 1440 + minute;
    final p = period.replaceAll(' ', '');
    if (p.contains('오후') || p.contains('저녁') || p.contains('밤')) {
      if (hour < 12) return (hour + 12) * 60 + minute;
      return hour * 60 + minute;
    }
    if (p.contains('오전') || p.contains('새벽')) {
      if (hour == 12) return minute;
      return hour * 60 + minute;
    }
    return hour * 60 + minute;
  }

  static int? _extractAmount(String text) {
    final m = _amountRegex.firstMatch(text);
    if (m == null) return null;
    final v = int.tryParse(m.group(1)!.replaceAll(',', ''));
    return (v != null && v > 0) ? v : null;
  }

  static String _cleanActivityTitle(String raw) {
    var s = raw
        .replaceAll(_amountRegex, ' ')
        .replaceAll(
          RegExp(
            r'^(?:은|는|이|가|에|의|을|를)?\s*(?:그\s*다음에|그다음에|그리고\s*다시|그리고|또|그\s*후에|이후에|그\s*)?\s*',
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'(?:했어|했어요|했다|함|한\s*다음에|하고\s*난\s*뒤에|하고|하면서|놀고|잤어|잤어요|잤다|자고|먹었어|먹고)\s*(?:[.,!]\s*)?$',
          ),
          '',
        )
        .replaceAll(RegExp(r'(?:그\s*다음에|그다음에|그리고\s*다시|그리고|또)\s*$'), '')
        .replaceAll(RegExp(r'^[\s,.\-·]+|[\s,.\-·]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > 36) {
      s = s.substring(0, 36).trim();
    }
    return s;
  }

  static ({String key, String label}) _inferCategory(String text) {
    if (text.contains('잠') || text.contains('수면') || text.contains('취침')) {
      return (key: 'bedtime', label: '수면');
    }
    if (text.contains('개발') ||
        text.contains('코딩') ||
        text.contains('작업') ||
        text.contains('업무') ||
        text.contains('회의') ||
        text.contains('발표')) {
      return (key: 'work', label: '업무');
    }
    if (text.contains('게임') ||
        text.contains('놀') ||
        text.contains('유튜브') ||
        text.contains('애니') ||
        text.contains('영화')) {
      return (key: 'leisure', label: '여가');
    }
    if (text.contains('점심') ||
        text.contains('저녁') ||
        text.contains('아침') ||
        text.contains('밥') ||
        text.contains('식사')) {
      return (key: 'restaurant', label: '식사');
    }
    if (text.contains('커피') || text.contains('카페')) {
      return (key: 'local_cafe', label: '카페');
    }
    if (text.contains('공부') || text.contains('학습') || text.contains('독서')) {
      return (key: 'menu_book', label: '학습');
    }
    if (text.contains('운동') || text.contains('헬스') || text.contains('산책')) {
      return (key: 'fitness_center', label: '운동');
    }
    if (text.contains('지하철') ||
        text.contains('버스') ||
        text.contains('택시') ||
        text.contains('이동')) {
      return (key: 'directions_transit', label: '교통');
    }
    return (key: 'label', label: '기타');
  }

  static String _matchStoreCategoryId(
    List<Category> categories, {
    required String key,
    required bool preferExpense,
  }) {
    final filtered = categories
        .where(
          (c) => preferExpense
              ? c.type != CategoryType.time
              : c.type != CategoryType.expense,
        )
        .toList();
    final pool = filtered.isNotEmpty ? filtered : categories;
    for (final c in pool) {
      if (TdayCategoryIconCatalog.resolveKey(
            c.iconName,
            categoryName: c.name,
          ) ==
          key) {
        return c.id;
      }
    }
    return pool.first.id;
  }
}

class _RawTimePoint {
  const _RawTimePoint({
    required this.hour,
    required this.minute,
    required this.period,
  });

  final int hour;
  final int minute;
  final String period;

  bool get isNextDay => period.contains('익일') || period.contains('다음');

  bool get hasExplicitPeriod {
    final p = period.replaceAll('익일', '').replaceAll('다음 날', '').trim();
    return p.isNotEmpty;
  }
}
