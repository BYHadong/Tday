import '../domain/enums.dart';
import '../domain/finance_models.dart';
import 'platform_models.dart';

/// Supported notification channels for Korean payment collection.
enum PaymentNotificationChannel { financeApp, sms, kakaoAlimtalk }

/// Structured result produced by the 4-stage Korean payment notification engine.
class ParsedPaymentNotification {
  const ParsedPaymentNotification({
    required this.channel,
    required this.amount,
    required this.merchant,
    required this.sourceLabel,
    required this.category,
    required this.isIncome,
    required this.isCancellation,
    required this.needsUserReview,
  });

  final PaymentNotificationChannel channel;
  final int amount;
  final String merchant;
  final String sourceLabel;
  final String category;
  final bool isIncome;
  final bool isCancellation;
  final bool needsUserReview;
}

/// 4-stage Korean payment notification parser and noise filter.
///
/// Stage 1: Channel classification (Finance/Card/Pay apps, SMS, Kakao AlimTalk).
/// Stage 2: Ad/reward/statement noise rejection.
/// Stage 3: Balance/cumulative stripping, true amount/merchant extraction, and
///          expense (`-지출`) vs deposit/refund (`+입금`) classification.
abstract final class PaymentNotificationParser {
  static const _financePackages = <String>{
    'com.samsung.android.spay',
    'com.samsung.android.spayfw',
    'com.samsung.android.spaymini',
    'com.samsung.android.samsungpay.gear',
    'viva.republica.toss',
    'com.kakaopay.app',
    'com.nhn.android.search',
    'com.naverfin.payapp',
    'com.payco.app',
    'com.ssg.serviceapp.android.egiftcertificate',
    'com.lotte.lottemembers.lpoint',
    'com.shcard.smartpay',
    'com.shinhan.sbanking',
    'kr.co.samsungcard.mpocket',
    'com.hyundaicard.appcard',
    'com.kbcard.cxh.appcard',
    'com.kbstar.kbbank',
    'com.wooricard.smartapp',
    'com.wooribank.smart.npib',
    'com.hanaskcard.paycla',
    'com.kebhana.hanapush',
    'com.lcacApp',
    'nh.smart.card',
    'nh.smart.banking',
    'com.bc.card',
    'kvp.jjy.MispAndroid320',
    'com.kakaobank.channel',
    'com.kbankwith.smartbank',
    'com.ibk.android.ionebank',
    'com.epost.psf.sdsi',
    'com.suhyup.psmb',
    'kr.co.kfcc.mobilebank',
    'com.cu.onbank',
  };

  static const _smsPackages = <String>{
    'com.samsung.android.messaging',
    'com.google.android.apps.messaging',
    'com.android.mms',
    'com.skt.prod.dialer',
    'com.kt.olleh.message',
    'com.lguplus.message',
  };

  static const _kakaoPackage = 'com.kakao.talk';

  static const _officialFinancialKeywords = <String>[
    '알림톡',
    '페이',
    '월렛',
    '삼성월렛',
    'wallet',
    '카드',
    '은행',
    '뱅크',
    '토스',
    '신한',
    '국민',
    'kb',
    '현대',
    '삼성',
    '우리',
    '하나',
    '롯데',
    '농협',
    'nh',
    '기업',
    'ibk',
    '카카오페이',
    '카카오뱅크',
    '네이버페이',
    '페이코',
    '비씨',
    'bc',
  ];

  static const _noiseRejectKeywords = <String>[
    '광고',
    '이벤트',
    '혜택',
    '포인트 적립',
    '멤버십 적립',
    '캐시백',
    '할인쿠폰',
    '쿠폰',
    '출석체크',
    '룰렛',
    '당첨',
    '무료',
    '프로모션',
    '마케팅',
    '추천인',
    '명세서 도착',
    '명세서가 도착',
    '청구서 도착',
    '이용대금명세서',
    '한도 상향',
    '대출 한도',
    '신용점수',
    '만보기',
    '행운복권',
    '탑승권',
    '티켓',
    '디지털 키',
    '학생증',
  ];

  static const _financialActionKeywords = <String>[
    '승인',
    '결제',
    '출금',
    '입금',
    '이체',
    '취소',
    '환불',
    '송금',
    '체크',
    '일시불',
    '할부',
    '자동이체',
    '사용',
    '청구',
  ];

  static final _amountRegex = RegExp(
    r'(?:([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{2,})\s*원|(?:₩|￦)\s*([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{2,}))',
  );

  static final _balanceStripRegex = RegExp(
    r'(?:잔액|누적|한도|가용한도|출금가능액)\s*[:：]?\s*[0-9,]+\s*원',
  );

  static final _bracketSourceRegex = RegExp(r'\[([^\[\]]{2,20})\]');

  static final _merchantKeyValueRegex = RegExp(
    r'(?:가맹점명|가맹점|이용가맹점|사용처|결제처|상호명)\s*[:：]\s*([^\n\r|/-]+)',
  );

  static const int _maxMerchantLength = 60;

  static const Map<String, List<String>> _subscriptionAliasGroups = {
    'google': [
      '구글페이먼트',
      '구글페이먼츠',
      'googlepayment',
      'googlepayments',
      'googleone',
      '구글원',
      'youtube',
      '유튜브',
      'gemini',
      'google',
      '구글',
    ],
    'naver': ['네이버플러스', 'naverplus', '네이버파이낸셜', '네이버', 'naver'],
    'apple': ['icloud', '아이클라우드', 'applecom', 'apple', '애플'],
    'netflix': ['netflix', '넷플릭스'],
    'spotify': ['spotify', '스포티파이'],
    'coupang': ['coupang', '쿠팡', '와우', 'wow'],
    'openai': ['chatgpt', '챗지피티', 'openai'],
    'anthropic': ['claude', '클로드', 'anthropic'],
    'disney': ['disney', '디즈니'],
    'tving': ['tving', '티빙'],
    'wavve': ['wavve', '웨이브'],
    'melon': ['melon', '멜론'],
    'baemin': ['배민클럽', '우아한형제들', '배달의민족', '배민'],
    'microsoft': ['microsoft', '마이크로소프트', 'onedrive', 'xbox'],
    'adobe': ['adobe', '어도비'],
    'notion': ['notion', '노션'],
    'slack': ['slack', '슬랙'],
  };

  /// Classifies the source channel; returns `null` for personal chats/unknowns.
  static PaymentNotificationChannel? classifyChannel({
    required String packageName,
    required String title,
    required String text,
    NotificationCollectionPrefs prefs = const NotificationCollectionPrefs(),
  }) {
    final pkg = packageName.trim();
    final lowerTitle = title.toLowerCase();
    final lowerCombined = '$title $text'.toLowerCase();

    if (_financePackages.contains(pkg) ||
        pkg.contains('pay') ||
        pkg.contains('card') ||
        pkg.contains('bank')) {
      return prefs.financeAppsEnabled
          ? PaymentNotificationChannel.financeApp
          : null;
    }

    if (_smsPackages.contains(pkg)) {
      if (!prefs.smsEnabled) return null;
      final hasWebSender =
          text.contains('[Web발신]') ||
          title.contains('[Web발신]') ||
          lowerCombined.contains('web발신');
      final hasCardOrBank = _officialFinancialKeywords.any(
        lowerCombined.contains,
      );
      return (hasWebSender || hasCardOrBank)
          ? PaymentNotificationChannel.sms
          : null;
    }

    if (pkg == _kakaoPackage) {
      if (!prefs.kakaoAlimtalkEnabled) return null;
      final isOfficialTitle = _officialFinancialKeywords.any(
        lowerTitle.contains,
      );
      final hasFinancialBody =
          text.contains('[Web발신]') ||
          text.contains('승인') ||
          text.contains('결제') ||
          text.contains('입금') ||
          text.contains('출금') ||
          text.contains('잔액');
      return (isOfficialTitle && hasFinancialBody)
          ? PaymentNotificationChannel.kakaoAlimtalk
          : null;
    }

    return null;
  }

  /// Parses a captured notification through Stages 1–3. Returns `null` if filtered.
  static ParsedPaymentNotification? parse({
    required String packageName,
    required String title,
    required String text,
    NotificationCollectionPrefs prefs = const NotificationCollectionPrefs(),
  }) {
    final channel = classifyChannel(
      packageName: packageName,
      title: title,
      text: text,
      prefs: prefs,
    );
    if (channel == null) return null;

    final combined = '$title\n$text'.trim();
    final lowerCombined = combined.toLowerCase();

    if (_noiseRejectKeywords.any(lowerCombined.contains)) {
      return null;
    }
    final isDedicatedFinanceApp =
        channel == PaymentNotificationChannel.financeApp &&
        packageName.trim() != 'com.nhn.android.search';
    if (!isDedicatedFinanceApp &&
        !_financialActionKeywords.any(combined.contains)) {
      return null;
    }

    // Stage 3A: strip balance/cumulative/limit figures before picking main amount.
    final stripped = combined.replaceAll(_balanceStripRegex, ' ');
    final amountMatch = _amountRegex.firstMatch(stripped);
    if (amountMatch == null) return null;

    final rawDigits = amountMatch.group(1) ?? amountMatch.group(2) ?? '';
    final amount = int.tryParse(rawDigits.replaceAll(',', '')) ?? 0;
    if (amount <= 0) return null;

    final isCancellation = combined.contains('취소') || combined.contains('결제취소');
    final isIncome =
        !isCancellation &&
        (combined.contains('입금') ||
            combined.contains('환불') ||
            combined.contains('받기') ||
            combined.contains('급여') ||
            combined.contains('배당'));

    final sourceLabel = _extractSourceLabel(
      packageName: packageName,
      title: title,
      text: text,
    );
    final merchant = _extractMerchant(
      title: title,
      text: text,
      strippedText: stripped,
      amountToken: amountMatch.group(0)!,
      sourceLabel: sourceLabel,
      isIncome: isIncome,
      isCancellation: isCancellation,
    );

    final category = isIncome ? '입금' : _inferCategory('$title $merchant $text');
    final needsUserReview = merchant == '알 수 없는 가맹점' || merchant.length < 2;

    return ParsedPaymentNotification(
      channel: channel,
      amount: amount,
      merchant: merchant,
      sourceLabel: sourceLabel,
      category: category,
      isIncome: isIncome,
      isCancellation: isCancellation,
      needsUserReview: needsUserReview,
    );
  }

  /// Matches a parsed payment notification against active [subscriptions].
  ///
  /// Returns the matched [Subscription] only when a **unique** high-confidence
  /// candidate clears the threshold based on:
  /// 1. Exact KRW amount or ±3% tolerance (FX/rounding).
  /// 2. Local billing day within ±3 days of `sub.billingDay` (with month-end
  ///    wraparound such as 30/31 ↔ 1/2, and `billingMonth` check for yearly).
  /// 3. Normalized merchant/subscription name substring or alias group boost.
  static Subscription? matchSubscription({
    required String merchant,
    required int amount,
    required DateTime timestampUtc,
    required Iterable<Subscription> subscriptions,
  }) {
    if (amount <= 0) return null;
    final normMerchant = _normalizeMatchToken(merchant);
    final localPayDate = timestampUtc.toLocal();
    final payDay = DateTime(
      localPayDate.year,
      localPayDate.month,
      localPayDate.day,
    );

    Subscription? best;
    var bestScore = 0;
    var isTie = false;

    for (final sub in subscriptions) {
      if (!sub.isActive || sub.amount <= 0) continue;

      // 1. Amount score (required: exact or within ±3%).
      final diffRatio = (amount - sub.amount).abs() / sub.amount;
      final int amountScore;
      if (amount == sub.amount) {
        amountScore = 45;
      } else if (diffRatio <= 0.03) {
        amountScore = 30;
      } else {
        continue;
      }

      // 2. Billing day/month window (±3 calendar days with wraparound).
      final dayDistance = _minBillingDayDistance(payDay, sub);
      final int dateScore;
      if (dayDistance == 0) {
        dateScore = 30;
      } else if (dayDistance <= 3) {
        dateScore = 20;
      } else {
        continue;
      }

      // 3. Normalized name / alias boost.
      final nameScore = _subscriptionNameScore(normMerchant, sub.name);
      final totalScore = amountScore + dateScore + nameScore;
      if (totalScore < 65) continue;

      if (totalScore > bestScore) {
        bestScore = totalScore;
        best = sub;
        isTie = false;
      } else if (totalScore == bestScore) {
        isTie = true;
      }
    }

    if (isTie) return null;
    return best;
  }

  static int _minBillingDayDistance(DateTime payLocalDay, Subscription sub) {
    final targetDay = sub.billingDay.clamp(1, 31);
    if (sub.billingCycle == SubscriptionBillingCycle.yearly) {
      final targetMonth = sub.effectiveBillingMonth;
      var best = 9999;
      for (var y = payLocalDay.year - 1; y <= payLocalDay.year + 1; y++) {
        final maxDay = DateTime(y, targetMonth + 1, 0).day;
        final candidate = DateTime(y, targetMonth, targetDay.clamp(1, maxDay));
        final dist = payLocalDay.difference(candidate).inDays.abs();
        if (dist < best) best = dist;
      }
      return best;
    }

    var best = 9999;
    for (var offset = -1; offset <= 1; offset++) {
      final monthDate = DateTime(payLocalDay.year, payLocalDay.month + offset);
      final maxDay = DateTime(monthDate.year, monthDate.month + 1, 0).day;
      final candidate = DateTime(
        monthDate.year,
        monthDate.month,
        targetDay.clamp(1, maxDay),
      );
      final dist = payLocalDay.difference(candidate).inDays.abs();
      if (dist < best) best = dist;
    }
    return best;
  }

  static int _subscriptionNameScore(String normMerchant, String subName) {
    if (normMerchant.isEmpty) return 0;
    final normSub = _normalizeMatchToken(subName);
    if (normSub.isEmpty) return 0;
    if (normMerchant.contains(normSub) || normSub.contains(normMerchant)) {
      return 35;
    }
    for (final group in _subscriptionAliasGroups.values) {
      final merchantHit = group.any(normMerchant.contains);
      final subHit = group.any(normSub.contains);
      if (merchantHit && subHit) {
        return 30;
      }
    }
    return 0;
  }

  static String _normalizeMatchToken(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9가-힣]'), '');

  static bool _isFinancialSourceToken(String token) {
    final lower = token.toLowerCase();
    return _officialFinancialKeywords.any(lower.contains) ||
        token.contains('체크') ||
        token.contains('신용') ||
        token.contains('법인');
  }

  static String _extractSourceLabel({
    required String packageName,
    required String title,
    required String text,
  }) {
    final matches = _bracketSourceRegex.allMatches('$title $text');
    for (final m in matches) {
      final token = m.group(1)?.trim() ?? '';
      if (token.isNotEmpty &&
          token != 'Web발신' &&
          !token.contains('일시불') &&
          !token.contains('할부') &&
          _isFinancialSourceToken(token)) {
        return token;
      }
    }
    if (packageName.contains('spay')) {
      return title.contains('삼성페이') ? '삼성페이' : '삼성월렛';
    }
    final cleanTitle = title.replaceAll('알림톡', '').trim();
    if (cleanTitle.isNotEmpty &&
        _officialFinancialKeywords.any(cleanTitle.toLowerCase().contains)) {
      return cleanTitle;
    }
    if (packageName.contains('toss')) return '토스';
    if (packageName.contains('kakaopay')) return '카카오페이';
    if (packageName.contains('kakaobank')) return '카카오뱅크';
    if (packageName.contains('shcard') || packageName.contains('shinhan')) {
      return '신한';
    }
    return '금융알림';
  }

  static String _extractMerchant({
    required String title,
    required String text,
    required String strippedText,
    required String amountToken,
    required String sourceLabel,
    required bool isIncome,
    required bool isCancellation,
  }) {
    // Priority structured key-value extraction (e.g. "가맹점명: 구글페이먼트").
    final kvMatch = _merchantKeyValueRegex.firstMatch(strippedText);
    if (kvMatch != null) {
      final extracted = _cleanMerchantText(kvMatch.group(1) ?? '');
      if (extracted.isNotEmpty) {
        return extracted.length > _maxMerchantLength
            ? extracted.substring(0, _maxMerchantLength).trim()
            : extracted;
      }
    }

    var candidate = strippedText
        .replaceFirst(amountToken, ' ')
        .replaceAll('[Web발신]', ' ')
        .replaceAllMapped(_bracketSourceRegex, (m) {
          final inner = m.group(1)?.trim() ?? '';
          if (inner == 'Web발신' || _isFinancialSourceToken(inner)) {
            return ' ';
          }
          return ' $inner ';
        })
        .replaceAll(
          RegExp(
            r'삼성\s*월렛|삼성\s*페이|Samsung\s*Wallet|Samsung\s*Pay',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(r'(?:결제|승인|취소|환불|출금|입금|이체|사용)\s*(?:되었습니다|완료되었습니다|완료|요청)[.!]?'),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:^|[\s·/\-|()])(?:일시불|할부|승인|결제|출금|입금|이체|취소|환불|체크|사용|완료)(?=[\s·/\-|().!]|$)',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\d{2}/\d{2}\s*\d{2}:\d{2}'), ' ')
        .replaceAll(RegExp(r'\d{2}:\d{2}'), ' ')
        .replaceAll(RegExp(r'[가-힣A-Za-z0-9]+\(\d{3,4}\)'), ' ')
        .replaceAll(RegExp(r'[\r\n]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (sourceLabel.isNotEmpty && candidate.startsWith(sourceLabel)) {
      candidate = candidate.substring(sourceLabel.length).trim();
    }

    // Clean leftover Korean particles/punctuation around removed amount/action.
    candidate = candidate
        .replaceAll(RegExp(r'^(계좌|카드|통장)\s*'), '')
        .replaceAll(RegExp(r'(?:^|\s)[이가](?=\s|$)'), ' ')
        .replaceAll(RegExp(r'(?:에서|으로|로)(?=\s|$)'), '')
        .replaceAll(RegExp(r'^[\s·:\-.()]+|[\s·:\-.()]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (candidate.isEmpty) {
      if (isIncome) return '$sourceLabel 입금';
      if (isCancellation) return '$sourceLabel 취소';
      return '알 수 없는 가맹점';
    }
    return candidate.length > _maxMerchantLength
        ? candidate.substring(0, _maxMerchantLength).trim()
        : candidate;
  }

  static String _cleanMerchantText(String raw) {
    var cleaned = raw
        .replaceAll(RegExp(r'(?:승인일시|결제일시|승인금액|결제금액|잔액|누적).*$'), ' ')
        .replaceAll(
          RegExp(r'\s*(?:일시불|할부|승인|결제\s*완료|이용\s*완료|완료되었습니다|되었습니다)\s*$'),
          '',
        )
        .replaceAll(RegExp(r'^[\s·:\-.]+|[\s·:\-.]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // Strip only unmatched outer brackets/parentheses so names like "네이버파이낸셜(주)" stay intact.
    while (cleaned.startsWith(')') || cleaned.startsWith(']')) {
      cleaned = cleaned.substring(1).trim();
    }
    while (cleaned.endsWith('(') || cleaned.endsWith('[')) {
      cleaned = cleaned.substring(0, cleaned.length - 1).trim();
    }
    if (cleaned.startsWith('(') && !cleaned.contains(')')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (cleaned.endsWith(')') && !cleaned.contains('(')) {
      cleaned = cleaned.substring(0, cleaned.length - 1).trim();
    }
    if (cleaned.startsWith('[') && !cleaned.contains(']')) {
      cleaned = cleaned.substring(1).trim();
    }
    if (cleaned.endsWith(']') && !cleaned.contains('[')) {
      cleaned = cleaned.substring(0, cleaned.length - 1).trim();
    }
    return cleaned.replaceAll(RegExp(r'^[\s·:\-.]+|[\s·:\-.]+$'), '').trim();
  }

  static String _inferCategory(String text) {
    if (text.contains('스타벅스') ||
        text.contains('커피') ||
        text.contains('카페') ||
        text.contains('이디야') ||
        text.contains('투썸') ||
        text.contains('컴포즈') ||
        text.contains('메가MGC')) {
      return '카페';
    }
    if (text.contains('김치찌개') ||
        text.contains('식당') ||
        text.contains('배달') ||
        text.contains('배달의민족') ||
        text.contains('쿠팡이츠') ||
        text.contains('요기요') ||
        text.contains('음식') ||
        text.contains('치킨')) {
      return '식비';
    }
    if (text.contains('택시') ||
        text.contains('지하철') ||
        text.contains('버스') ||
        text.contains('티머니') ||
        text.contains('카카오T') ||
        text.contains('코레일')) {
      return '교통';
    }
    if (text.contains('구독') ||
        text.contains('넷플릭스') ||
        text.contains('유튜브') ||
        text.contains('스포티파이')) {
      return '구독';
    }
    if (text.contains('쿠팡') ||
        text.contains('네이버') ||
        text.contains('올리브영') ||
        text.contains('편의점') ||
        text.contains('GS25') ||
        text.contains('CU')) {
      return '쇼핑';
    }
    return '기타';
  }
}
