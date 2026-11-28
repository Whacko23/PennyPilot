import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Reconstructs spatially aligned horizontal rows from ML Kit [RecognizedText] blocks.
class OcrLayoutHelper {
  const OcrLayoutHelper._();

  /// Combines left/right text columns whose vertical centers align into single lines.
  static String reconstructRows(RecognizedText recognized) {
    final lines = <TextLine>[
      for (final block in recognized.blocks) ...block.lines,
    ];
    if (lines.isEmpty) return recognized.text;

    lines.sort(
      (a, b) => a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy),
    );

    final rows = <List<TextLine>>[];
    for (final line in lines) {
      final centerY = line.boundingBox.center.dy;
      final tolerance = (line.boundingBox.height * 0.65).clamp(8.0, 28.0);
      if (rows.isEmpty ||
          (centerY - rows.last.first.boundingBox.center.dy).abs() > tolerance) {
        rows.add([line]);
      } else {
        rows.last.add(line);
      }
    }

    final buffer = StringBuffer();
    for (final row in rows) {
      row.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
      final joined = row
          .map((l) => l.text.trim())
          .where((t) => t.isNotEmpty)
          .join('  ');
      if (joined.isNotEmpty) {
        buffer.writeln(joined);
      }
    }
    return buffer.toString();
  }
}
