import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:receipt_recognition/receipt_recognition.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'receipt_scanner.g.dart';

@Riverpod(keepAlive: true)
class ReceiptScanner extends _$ReceiptScanner {
  late ReceiptOptions _options;

  @override
  void build() {
    _options = ReceiptOptions.fromLayeredJson({
      'extend': {
        'storeNames': {
          'REWE CITY': 'Rewe',
          'LIDL': 'Lidl',
          'ALDI SÜD': 'Aldi',
        }
      },
      'tuning': {
        'optimizerConfidenceThreshold': 80,
      }
    });
  }

  /// Processes a single receipt image immediately without waiting for multi-frame confirmation.
  Future<RecognizedReceipt?> scanReceipt(String imagePath) async {
    final recognizer = ReceiptRecognizer(
      singleScan: true,
      options: _options,
    );

    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final receipt = await recognizer.processImage(inputImage);
      return receipt;
    } catch (e) {
      return null;
    } finally {
      await recognizer.close();
    }
  }
}
