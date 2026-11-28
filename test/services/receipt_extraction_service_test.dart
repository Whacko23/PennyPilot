import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';
import 'package:pennypilot/src/services/merchant_normalization_service.dart';
import 'package:pennypilot/src/services/receipt_extraction_service.dart';

class MockMerchantNormalizationService extends Mock
    implements MerchantNormalizationService {}

class MockLLMExtractionService extends Mock implements LLMExtractionService {}

void main() {
  late MockMerchantNormalizationService mockMerchantService;
  late MockLLMExtractionService mockLlmService;
  late ReceiptExtractionService service;

  setUp(() {
    mockMerchantService = MockMerchantNormalizationService();
    mockLlmService = MockLLMExtractionService();

    when(() => mockMerchantService.normalizeMerchantName(any()))
        .thenAnswer((invocation) async {
      return invocation.positionalArguments.first as String;
    });
    when(() => mockLlmService.isInitialized).thenReturn(false);
    when(() => mockLlmService.isEnabled).thenReturn(true);
    when(() => mockLlmService.decodeCrypticItems(
          merchant: any(named: 'merchant'),
          rawDescriptions: any(named: 'rawDescriptions'),
        )).thenAnswer((_) async => const {});

    service = ReceiptExtractionService(mockMerchantService, mockLlmService);
  });

  group('ReceiptExtractionService OCR extraction', () {
    test('parses US receipt date MM/DD/YYYY (day > 12) and labeled Total',
        () async {
      const ocrText = '''
RECEIPT
TRADER JOE'S
Date: 11/25/2026
Organic Bananas   \$1.99
Sourdough Bread   \$4.49
Almond Milk       \$3.99
Greek Yogurt      \$6.50
Subtotal          \$16.97
Tax               \$1.36
Total             \$18.33
Cash              \$20.00
Change            \$1.67
''';

      final result = await service.extractReceiptFromOCRText(ocrText);

      expect(result.rawMerchantName, "TRADER JOE'S");
      expect(result.merchantName, "TRADER JOE'S");
      expect(result.date, DateTime(2026, 11, 25));
      expect(result.subtotalAmount, 16.97);
      expect(result.taxAmount, 1.36);
      expect(result.totalAmount, 18.33);
      expect(result.usedLlm, isFalse);
      expect(result.extractionEngine, 'ML Kit OCR + Smart Parser');
    });

    test('parses European DD.MM.YYYY date and decimal comma total', () async {
      const ocrText = '''
REWE Markt GmbH
25.11.2026
Brot              2,99
Milch             1,51
Summe EUR        24,50
''';

      final result = await service.extractReceiptFromOCRText(ocrText);

      expect(result.rawMerchantName, 'REWE Markt GmbH');
      expect(result.date, DateTime(2026, 11, 25));
      expect(result.totalAmount, 24.50);
    });

    test('uses on-device LLM extraction when loaded and initialized',
        () async {
      when(() => mockLlmService.isInitialized).thenReturn(true);
      when(() => mockLlmService.activeModelName)
          .thenReturn('SmolLM2 360M Instruct');
      when(() => mockLlmService.extractFromText(any())).thenAnswer(
        (_) async => LLMExtractionResult(
          merchant: 'Trader Joes',
          amount: 18.33,
          date: DateTime(2026, 11, 25),
          tax: 1.36,
          items: [
            {'description': 'Organic Bananas', 'price': 1.99},
          ],
        ),
      );

      const ocrText = '11/25/2026\nTotal \$18.33';
      final result = await service.extractReceiptFromOCRText(ocrText);

      expect(result.usedLlm, isTrue);
      expect(
        result.extractionEngine,
        'ML Kit OCR + SmolLM2 360M Instruct',
      );
      expect(result.merchantName, 'Trader Joes');
      expect(result.totalAmount, 18.33);
      expect(result.taxAmount, 1.36);
      expect(result.hasLineItems, isTrue);
      expect(result.lineItems.first.description, 'Organic Bananas');
    });
  });

  group('LLMExtractionService mobile presets', () {
    test('defines valid HuggingFace GGUF presets for mobile download', () {
      expect(LLMExtractionService.mobilePresets, isNotEmpty);
      for (final preset in LLMExtractionService.mobilePresets) {
        expect(preset.downloadUrl, startsWith('https://'));
        expect(preset.filename.toLowerCase(), endsWith('.gguf'));
        expect(preset.approxSizeMb, greaterThan(0));
      }
    });

    test('extractFromText returns null gracefully when no model is loaded',
        () async {
      final offlineLlm = LLMExtractionService();
      expect(offlineLlm.isInitialized, isFalse);
      final parsed = await offlineLlm.extractFromText('Total \$12.34');
      expect(parsed, isNull);
    });
  });
}
