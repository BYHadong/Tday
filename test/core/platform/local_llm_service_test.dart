import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/platform.dart';

void main() {
  group('ByokConsentGuard', () {
    test('allows local Ollama loopback endpoint without BYOK consent', () {
      expect(
        () => ByokConsentGuard.assertEndpointAllowed(
          kDefaultOllamaEndpoint,
          byokConsentAccepted: false,
        ),
        returnsNormally,
      );
    });

    test('blocks external endpoint when BYOK consent is not accepted', () {
      expect(
        () => ByokConsentGuard.assertEndpointAllowed(
          Uri.parse('https://api.openai.com/v1'),
          byokConsentAccepted: false,
        ),
        throwsA(isA<LocalLlmException>()),
      );
    });

    test('allows HTTPS external endpoint when BYOK consent is accepted', () {
      expect(
        () => ByokConsentGuard.assertEndpointAllowed(
          Uri.parse('https://api.openai.com/v1'),
          byokConsentAccepted: true,
        ),
        returnsNormally,
      );
    });
  });

  group('LlmExtractionResult', () {
    test('marks low-confidence extraction as needsUserReview', () {
      final result = LlmExtractionResult.fromJsonSafe({
        'merchant': '성수 카페',
        'amountMinor': 14500,
        'currencyCode': 'KRW',
        'category': '식비',
        'isCancellation': false,
        'confidence': 0.45,
      });
      expect(result.needsUserReview, isTrue);
    });

    test('accepts valid high-confidence extraction without user review', () {
      final result = LlmExtractionResult.fromJsonSafe({
        'merchant': '성수 카페',
        'amountMinor': 14500,
        'currencyCode': 'KRW',
        'category': '식비',
        'isCancellation': false,
        'confidence': 0.92,
      });
      expect(result.needsUserReview, isFalse);
      expect(result.amountMinor, 14500);
    });
  });

  group('HardwareTier recommendations', () {
    test('recommends Apache-2.0 models for all tiers', () {
      final service = createLocalLlmService();
      for (final tier in HardwareTier.values) {
        final rec = service.recommendModelForTier(tier);
        expect(rec.license, 'Apache-2.0');
        expect(rec.textModel, isNotEmpty);
        expect(rec.visionModel, isNotEmpty);
      }
    });
  });
}
