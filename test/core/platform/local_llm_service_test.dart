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

    test('fallbackFromNotification extracts KRW amount, cancellation, and category', () {
      final result = LlmExtractionResult.fallbackFromNotification(
        '스타벅스 성수역점 4,800원 승인',
      );
      expect(result.amountMinor, 4800);
      expect(result.isCancellation, isFalse);
      expect(result.category, '카페');
      expect(result.confidence, 0.55);
      expect(result.needsUserReview, isTrue);

      final cancel = LlmExtractionResult.fallbackFromNotification(
        '성수 김치찌개 12,500원 결제 취소',
      );
      expect(cancel.amountMinor, 12500);
      expect(cancel.isCancellation, isTrue);
      expect(cancel.category, '식비');
    });

    test(
      'IoLocalLlmService falls back on unreachable loopback endpoint',
      () async {
        final service = createLocalLlmService();
        final result = await service.extractNotificationJson(
          notificationText: '스타벅스 4,800원 승인',
          endpoint: Uri.parse('http://127.0.0.1:59999'),
        );
        expect(result.amountMinor, 4800);
        expect(result.needsUserReview, isTrue);
      },
    );
  });
}
