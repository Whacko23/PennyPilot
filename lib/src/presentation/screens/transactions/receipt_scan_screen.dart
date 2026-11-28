import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/scanner/receipt_review_sheet.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/ocr_layout_helper.dart';
import 'package:pennypilot/src/services/receipt_extraction_service.dart';

class ReceiptScanScreen extends ConsumerStatefulWidget {
  const ReceiptScanScreen({super.key});

  @override
  ConsumerState<ReceiptScanScreen> createState() => _ReceiptScanScreenState();
}

class _ReceiptScanScreenState extends ConsumerState<ReceiptScanScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextRecognizer _textRecognizer = TextRecognizer();

  bool _isProcessing = false;
  ExtractionResult? _result;
  String? _errorMessage;
  File? _image;

  @override
  void dispose() {
    _textRecognizer.close();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    final XFile? photo = await _picker.pickImage(source: source);
    if (photo == null) return;

    setState(() {
      _image = File(photo.path);
      _isProcessing = true;
      _result = null;
      _errorMessage = null;
    });

    try {
      final inputImage = InputImage.fromFilePath(photo.path);
      final recognizedText = await _textRecognizer.processImage(inputImage);

      if (recognizedText.text.trim().isEmpty) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
            _errorMessage =
                'No readable text detected in this image. Try a clearer receipt photo.';
          });
        }
        return;
      }

      final structuredOcr = OcrLayoutHelper.reconstructRows(recognizedText);
      final extractionService = ref.read(receiptExtractionServiceProvider);
      final result =
          await extractionService.extractReceiptFromOCRText(structuredOcr);

      if (mounted) {
        setState(() {
          _result = result;
          _isProcessing = false;
        });
      }
    } catch (e) {
      debugPrint('Receipt scan error: $e');
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = 'Failed to analyze receipt: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: const AdaptiveAppBar(
        title: 'Scan Receipt',
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceLg + bottomSafe,
        ),
        child: Column(
          children: [
            if (_image != null)
              Container(
                height: 200,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(tokens.radiusCard),
                  image: DecorationImage(
                    image: FileImage(_image!),
                    fit: BoxFit.cover,
                  ),
                ),
              )
            else
              SurfaceCard(
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                padding: EdgeInsets.zero,
                child: SizedBox(
                  height: 200,
                  width: double.infinity,
                  child: Icon(
                    Icons.receipt_long,
                    size: 56,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            SizedBox(height: tokens.spaceLg),
            Row(
              children: [
                Expanded(
                  child: AdaptiveButton(
                    label: 'Camera',
                    icon: Icons.camera_alt_outlined,
                    expanded: true,
                    onPressed: _isProcessing
                        ? null
                        : () => _pickImage(ImageSource.camera),
                  ),
                ),
                SizedBox(width: tokens.spaceSm),
                Expanded(
                  child: AdaptiveButton(
                    label: 'Gallery',
                    icon: Icons.photo_library_outlined,
                    variant: AdaptiveButtonVariant.tonal,
                    expanded: true,
                    onPressed: _isProcessing
                        ? null
                        : () => _pickImage(ImageSource.gallery),
                  ),
                ),
              ],
            ),
            SizedBox(height: tokens.spaceLg),
            if (_isProcessing)
              Column(
                children: [
                  const CircularProgressIndicator.adaptive(),
                  SizedBox(height: tokens.spaceMd),
                  const Text('Analyzing receipt locally...'),
                ],
              )
            else if (_errorMessage != null)
              SurfaceCard(
                backgroundColor: theme.colorScheme.errorContainer,
                borderColor: theme.colorScheme.error.withValues(alpha: 0.3),
                padding: EdgeInsets.all(tokens.spaceMd),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    SizedBox(width: tokens.spaceSm),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (_result != null)
              ReceiptReviewCard(
                result: _result!,
                imageFile: _image,
                onSaved: () => Navigator.of(context).pop(),
              ),
          ],
        ),
      ),
    );
  }
}
