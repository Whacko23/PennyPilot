import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/receipt_review_sheet.dart';
import 'package:pennypilot/src/services/ocr_layout_helper.dart';

class PremiumOCRScanner extends ConsumerStatefulWidget {
  const PremiumOCRScanner({super.key});

  @override
  ConsumerState<PremiumOCRScanner> createState() => _PremiumOCRScannerState();
}

class _PremiumOCRScannerState extends ConsumerState<PremiumOCRScanner> {
  final TextRecognizer _textRecognizer = TextRecognizer();
  bool _isProcessing = false;
  String? _status;

  @override
  void dispose() {
    _textRecognizer.close();
    super.dispose();
  }

  Future<void> _processImage(XFile image) async {
    setState(() {
      _isProcessing = true;
      _status = 'Reading receipt text (ML Kit)...';
    });

    try {
      final inputImage = InputImage.fromFilePath(image.path);
      final recognizedText = await _textRecognizer.processImage(inputImage);

      if (recognizedText.text.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No readable text detected in this image. Try a clearer receipt photo.',
              ),
            ),
          );
        }
        return;
      }

      if (mounted) {
        setState(() => _status = 'Analyzing receipt...');
      }

      final structuredOcr = OcrLayoutHelper.reconstructRows(recognizedText);
      final extractionService = ref.read(receiptExtractionServiceProvider);
      final result =
          await extractionService.extractReceiptFromOCRText(structuredOcr);

      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _status = null;
      });

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (sheetContext) => Padding(
          padding: EdgeInsets.only(
            left: 12,
            right: 12,
            top: 12,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: ReceiptReviewCard(
              result: result,
              imageFile: File(image.path),
              isModalSheet: true,
              onSaved: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Receipt analysis failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error analyzing receipt: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _status = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _isProcessing
          ? Padding(
              key: const ValueKey('processing'),
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Column(
                children: [
                  const SizedBox(
                    width: 40,
                    height: 40,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _status ?? 'Analyzing...',
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            )
          : Row(
              key: const ValueKey('actions'),
              children: [
                Expanded(
                  child: _buildActionButton(
                    icon: Icons.camera_alt_outlined,
                    label: 'Scan Receipt',
                    onTap: () async {
                      final picker = ImagePicker();
                      final image = await picker.pickImage(
                        source: ImageSource.camera,
                      );
                      if (image != null) _processImage(image);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildActionButton(
                    icon: Icons.photo_library_outlined,
                    label: 'From Gallery',
                    onTap: () async {
                      final picker = ImagePicker();
                      final image = await picker.pickImage(
                        source: ImageSource.gallery,
                      );
                      if (image != null) _processImage(image);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildActionButton(
                    icon: Icons.account_balance_outlined,
                    label: 'Statement',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const BankStatementImportScreen(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(
          border: Border.all(
            color: isDark ? const Color(0xFF27272A) : const Color(0xFFE4E4E7),
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Icon(icon, size: 28),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}
