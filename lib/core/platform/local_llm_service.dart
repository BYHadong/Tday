import 'lan_sync_service.dart';
import 'local_llm_service_web.dart'
    if (dart.library.io) 'local_llm_service_io.dart'
    as impl;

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
