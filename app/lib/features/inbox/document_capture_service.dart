import 'dart:io';

import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

/// Camera and OCR stay on Android. The caller decides whether anything is saved.
class DocumentCaptureService {
  const DocumentCaptureService();

  Future<File?> takePhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.camera);
    return picked == null ? null : File(picked.path);
  }

  Future<File?> scanDocument() async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        documentFormats: const {DocumentFormat.jpeg},
        mode: ScannerMode.full,
        pageLimit: 1,
        isGalleryImport: true,
      ),
    );
    try {
      final result = await scanner.scanDocument();
      final images = result.images;
      return images == null || images.isEmpty ? null : File(images.first);
    } finally {
      scanner.close();
    }
  }

  Future<String> readText(File photo) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await recognizer.processImage(
        InputImage.fromFilePath(photo.path),
      );
      // Blocks usually represent paragraphs or columns. Keep their separation
      // and the line breaks supplied by the recognizer for an editable draft.
      return result.blocks
          .map(
            (block) => block.lines.map((line) => line.text).join('\n').trim(),
          )
          .where((block) => block.isNotEmpty)
          .join('\n\n');
    } finally {
      recognizer.close();
    }
  }
}
