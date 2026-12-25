import 'lan_sync_service.dart';
import 'llm_runtime_models.dart';
import 'local_llm_service_web.dart'
    if (dart.library.io) 'local_llm_service_io.dart'
    as impl;
import 'payment_notification_parser.dart';

export 'llm_runtime_models.dart';

/// Default local Ollama endpoint.
final Uri kDefaultOllamaEndpoint = Uri.parse('http://127.0.0.1:11434');

/// Hardware tier for selecting default Apache-2.0 local LLM models.
enum HardwareTier { lightCpu, midGpu, highGpu }

/// Recommended local text & VLM models for a [HardwareTier].
class LlmModelRecommendation {
  const LlmModelRecommendation({
    required this.tier,
    required this.textModel,
    required this.visionModel,
    required this.license,
  });

  final HardwareTier tier;
  final String textModel;
  final String visionModel;
  final String license;
}

/// Structured notification extraction result from the local LLM.
class LlmExtractionResult {
  const LlmExtractionResult({
    required this.merchant,
    required this.amountMinor,
    required this.currencyCode,
    required this.category,
    required this.isCancellation,
    required this.confidence,
    required this.needsUserReview,
  });

  final String merchant;
  final int amountMinor;
  final String currencyCode;
  final String category;
  final bool isCancellation;
  final double confidence;
  final bool needsUserReview;

  static const double minConfidenceThreshold = 0.7;

  /// Parses and validates LLM JSON output; marks [needsUserReview] true on
  /// missing/invalid fields or low confidence.
  factory LlmExtractionResult.fromJsonSafe(Map<String, Object?> json) {
    final merchant = json['merchant'];
    final amount = json['amountMinor'];
    final currency = json['currencyCode'];
    final category = json['category'];
    final isCancel = json['isCancellation'];
    final conf = json['confidence'];

    final parsedConfidence = conf is num ? conf.toDouble() : 0.0;
    final valid =
        merchant is String &&
        merchant.isNotEmpty &&
        amount is int &&
        amount >= 0 &&
        currency is String &&
        currency.isNotEmpty &&
        category is String &&
        category.isNotEmpty;

    return LlmExtractionResult(
      merchant: merchant is String ? merchant : '',
      amountMinor: amount is int ? amount : 0,
      currencyCode: currency is String && currency.isNotEmpty
          ? currency
          : 'KRW',
      category: category is String && category.isNotEmpty
          ? category
          : 'UNCLASSIFIED',
      isCancellation: isCancel is bool ? isCancel : false,
      confidence: parsedConfidence,
      needsUserReview: !valid || parsedConfidence < minConfidenceThreshold,
    );
  }

  /// Pure-Dart heuristic fallback when local LLM is offline or unreachable.
  factory LlmExtractionResult.fallbackFromNotification(
    String notificationText,
  ) {
    final parsed = PaymentNotificationParser.parse(
      packageName: 'com.samsung.android.spay',
      title: '',
      text: notificationText,
    );
    if (parsed != null) {
      return LlmExtractionResult(
        merchant: parsed.merchant,
        amountMinor: parsed.amount,
        currencyCode: 'KRW',
        category: parsed.category,
        isCancellation: parsed.isCancellation,
        confidence: 0.55,
        needsUserReview: true,
      );
    }

    final amountMatch = RegExp(r'(\d{1,3}(?:,\d{3})+|\d+)\s*원')
        .firstMatch(notificationText);
    final amountMinor = amountMatch != null
        ? int.tryParse(amountMatch.group(1)!.replaceAll(',', '')) ?? 0
        : 0;
    final isCancellation =
        notificationText.contains('취소') || notificationText.contains('환불');

    var merchant = notificationText;
    if (amountMatch != null) {
      merchant = merchant.replaceFirst(amountMatch.group(0)!, '');
    }
    merchant = merchant
        .replaceAll(RegExp(r'\b(승인|일시불|취소|환불|결제)\b'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (merchant.isEmpty) {
      merchant = '알 수 없는 가맹점';
    }

    final category = _inferCategory(notificationText);
    return LlmExtractionResult(
      merchant: merchant,
      amountMinor: amountMinor,
      currencyCode: 'KRW',
      category: category,
      isCancellation: isCancellation,
      confidence: 0.55,
      needsUserReview: true,
    );
  }

  static String _inferCategory(String text) {
    if (text.contains('스타벅스') ||
        text.contains('커피') ||
        text.contains('카페') ||
        text.contains('이디야') ||
        text.contains('투썸')) {
      return '카페';
    }
    if (text.contains('김치찌개') ||
        text.contains('식당') ||
        text.contains('배달') ||
        text.contains('음식') ||
        text.contains('치킨')) {
      return '식비';
    }
    if (text.contains('택시') ||
        text.contains('지하철') ||
        text.contains('버스') ||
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
    return '기타';
  }
}

class LocalLlmException implements Exception {
  const LocalLlmException(this.message);
  final String message;

  @override
  String toString() => 'LocalLlmException: $message';
}

/// Enforces that external (non-loopback) LLM endpoints are blocked unless
/// the user explicitly accepted BYOK consent.
class ByokConsentGuard {
  const ByokConsentGuard._();

  static void assertEndpointAllowed(
    Uri endpoint, {
    required bool byokConsentAccepted,
  }) {
    final host = endpoint.host.trim().toLowerCase();
    final isLoopback =
        host == '127.0.0.1' || host == 'localhost' || host == '::1';
    if (isLoopback) return;

    if (!byokConsentAccepted) {
      throw LocalLlmException(
        'External LLM endpoint blocked without BYOK consent: ${endpoint.host}',
      );
    }
    if (!LanHostGuard.isAllowedLanHost(host) && endpoint.scheme != 'https') {
      throw const LocalLlmException('External BYOK endpoint must use HTTPS.');
    }
  }
}

/// Local LLM & optional BYOK client interface.
abstract interface class LocalLlmService {
  LlmModelRecommendation recommendModelForTier(HardwareTier tier);

  /// Names of the models installed in the local Ollama runtime.
  ///
  /// Throws [LocalLlmException] when Ollama is not running or unreachable.
  Future<List<String>> listInstalledModels({Uri? endpoint});

  /// Downloads [tag] through the local Ollama runtime, reporting progress.
  /// Ollama itself fetches the weights from its model registry.
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint});

  /// GPU/VRAM/RAM of this machine, or `null` where it cannot be detected.
  Future<HardwareProfile?> detectHardware();

  Future<LlmExtractionResult> extractNotificationJson({
    required String notificationText,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  });

  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  });

  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  });

  /// Streams structured/plain generation from local Ollama, reporting accumulated
  /// character count via [onTokenProgress] when NDJSON chunks arrive.
  Future<String> generateStructuredText({
    required String systemPrompt,
    required String userPrompt,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
    bool formatJson = false,
    double temperature = 0.3,
    void Function(int charCount)? onTokenProgress,
  });
}

/// Shared pure-Dart model tier recommendation helper.
LlmModelRecommendation recommendLlmModelForTier(HardwareTier tier) {
  return switch (tier) {
    HardwareTier.lightCpu => const LlmModelRecommendation(
      tier: HardwareTier.lightCpu,
      textModel: 'qwen3.5:4b',
      visionModel: 'gemma4:e2b',
      license: 'Apache-2.0',
    ),
    HardwareTier.midGpu => const LlmModelRecommendation(
      tier: HardwareTier.midGpu,
      textModel: 'qwen3.5:9b',
      visionModel: 'gemma4:e4b',
      license: 'Apache-2.0',
    ),
    HardwareTier.highGpu => const LlmModelRecommendation(
      tier: HardwareTier.highGpu,
      textModel: 'qwen3.8:27b',
      visionModel: 'gemma4:26b',
      license: 'Apache-2.0',
    ),
  };
}

LocalLlmService createLocalLlmService() => impl.createLocalLlmServiceImpl();
