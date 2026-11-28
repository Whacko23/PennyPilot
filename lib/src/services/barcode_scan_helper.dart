import 'package:flutter/material.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pennypilot/src/services/barcode_product_service.dart';

/// Prompts the user to take a photo or choose an image of a product's physical
/// barcode and decodes the UPC/EAN digits completely on-device via ML Kit.
class BarcodeScanHelper {
  static Future<String?> pickAndScanBarcode(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Scan Physical Product Barcode',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text('Point at the UPC/EAN barcode on the item package'),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Use Camera'),
              onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return null;

    final picker = ImagePicker();
    final photo = await picker.pickImage(source: source);
    if (photo == null) return null;

    return scanFromImagePath(photo.path);
  }

  static Future<String?> scanFromImagePath(String imagePath) async {
    final scanner = BarcodeScanner(formats: const [
      BarcodeFormat.upca,
      BarcodeFormat.upce,
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.itf,
    ]);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final barcodes = await scanner.processImage(inputImage);
      for (final bc in barcodes) {
        final raw = bc.rawValue ?? bc.displayValue;
        final normalized = BarcodeProductService.normalizeBarcode(raw);
        if (normalized != null) {
          return normalized;
        }
      }
      return null;
    } finally {
      await scanner.close();
    }
  }
}
