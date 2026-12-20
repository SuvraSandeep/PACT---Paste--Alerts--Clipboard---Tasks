import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds one A4 PDF with one JPEG picture per page, scaled to fit. The
/// pictures must already be upright JPEG bytes.
Future<Uint8List> buildPhotoPdf(List<Uint8List> jpegPages) async {
  if (jpegPages.isEmpty) {
    throw const FormatException('Choose at least one photo for the PDF.');
  }
  final document = pw.Document(title: 'PACT photos', creator: 'PACT');
  for (final page in jpegPages) {
    final image = pw.MemoryImage(page);
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(18),
        build: (_) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
      ),
    );
  }
  return document.save();
}
