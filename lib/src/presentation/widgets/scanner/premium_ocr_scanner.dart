import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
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

      final tokens = AppTokens.of(context);
      await AdaptiveSheet.show<void>(
        context: context,
        builder: (sheetContext) => Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.spaceSm,
            tokens.spaceSm,
            tokens.spaceSm,
            MediaQuery.of(sheetContext).viewInsets.bottom + tokens.spaceMd,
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
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return AnimatedSwitcher(
      duration: AppMotion.duration(context, AppMotion.standard),
      child: _isProcessing
          ? Padding(
              key: const ValueKey('processing'),
              padding: EdgeInsets.symmetric(vertical: tokens.spaceLg),
              child: Column(
                children: [
                  const SizedBox(
                    width: 40,
                    height: 40,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 3),
                  ),
                  SizedBox(height: tokens.spaceMd),
                  Text(
                    _status ?? 'Analyzing...',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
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
                SizedBox(width: tokens.spaceSm),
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
                SizedBox(width: tokens.spaceSm),
                Expanded(
                  child: _buildActionButton(
                    icon: Icons.description_outlined,
                    label: 'Statement',
                    onTap: () {
                      Navigator.push(
                        context,
                        AdaptiveScaffold.pageRoute(
                          context,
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
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final radius = BorderRadius.circular(tokens.radiusControl);

    return Material(
      color: fin.surfaceCard,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: EdgeInsets.symmetric(
            vertical: tokens.spaceMd,
            horizontal: tokens.spaceSm,
          ),
          decoration: BoxDecoration(
            border: Border.all(color: fin.hairlineBorder),
            borderRadius: radius,
          ),
          child: Column(
            children: [
              Icon(icon, size: 26, color: theme.colorScheme.primary),
              SizedBox(height: tokens.spaceSm),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
