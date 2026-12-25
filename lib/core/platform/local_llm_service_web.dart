import 'local_llm_service.dart';

LocalLlmService createLocalLlmServiceImpl() => WebLocalLlmService();

/// Web-safe stub for [LocalLlmService].
class WebLocalLlmService implements LocalLlmService {
  @override
  LlmModelRecommendation recommendModelForTier(HardwareTier tier) {
    return recommendLlmModelForTier(tier);
  }

  static const LocalLlmException _unsupported = LocalLlmException(
    'Local LLM client is not supported on Web.',
  );

  @override
  Future<List<String>> listInstalledModels({Uri? endpoint}) async {
    throw _unsupported;
  }

  @override
  Stream<LlmPullProgress> pullModel(String tag, {Uri? endpoint}) =>
      Stream.error(_unsupported);

  @override
  Future<HardwareProfile?> detectHardware() async => null;

  @override
  Future<LlmExtractionResult> extractNotificationJson({
    required String notificationText,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    throw const LocalLlmException('Local LLM client is not supported on Web.');
  }

  @override
  Future<String> generateThreeAxisSummary({
    required List<String> contextItems,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    throw const LocalLlmException('Local LLM client is not supported on Web.');
  }

  @override
  Future<String> generateRagAnswer({
    required String query,
    required List<String> retrievedChunks,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    throw const LocalLlmException('Local LLM client is not supported on Web.');
  }

  @override
  Future<String> generateStructuredText({
    required String systemPrompt,
    required String userPrompt,
    Uri? endpoint,
    bool byokConsentAccepted = false,
    String? model,
    bool formatJson = false,
    double temperature = 0.3,
    void Function(int charCount)? onTokenProgress,
  }) async {
    final base = endpoint ?? kDefaultOllamaEndpoint;
    ByokConsentGuard.assertEndpointAllowed(
      base,
      byokConsentAccepted: byokConsentAccepted,
    );
    throw const LocalLlmException('Local LLM client is not supported on Web.');
  }
}
