import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../../settings/appearance_settings.dart';

/// Camera capture and on-device text recognition. Both stay on Android; the
/// caller decides whether anything is saved.
class DocumentCaptureService {
  const DocumentCaptureService();

  /// Text recognition uses Google ML Kit, which PACT bundles for Android only.
  static bool get supportsTextScan =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Returns null when the person closes the camera without taking a picture.
  Future<File?> takePhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.camera);
    return picked == null ? null : File(picked.path);
  }

  /// Android can close PACT while the camera app is open. When that happens
  /// the finished picture is held by the system; this returns it once so the
  /// caller can save it. Returns null when nothing is waiting.
  Future<File?> recoverLostPhoto() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      // The response type differs between plugin versions, so read it loosely.
      final dynamic response = await ImagePicker().retrieveLostData();
      if (response.isEmpty == true) return null;
      dynamic picked;
      try {
        final files = response.files;
        if (files is List && files.isNotEmpty) picked = files.first;
      } catch (_) {
        picked = null;
      }
      if (picked == null) {
        try {
          picked = response.file;
        } catch (_) {
          picked = null;
        }
      }
      final path = picked?.path;
      if (path is! String || path.isEmpty) return null;
      final file = File(path);
      return await file.exists() ? file : null;
    } catch (_) {
      return null;
    }
  }

  static TextRecognitionScript _script(PactOcrScript script) =>
      switch (script) {
        PactOcrScript.latin => TextRecognitionScript.latin,
        PactOcrScript.devanagari => TextRecognitionScript.devanagiri,
        PactOcrScript.chinese => TextRecognitionScript.chinese,
        PactOcrScript.japanese => TextRecognitionScript.japanese,
        PactOcrScript.korean => TextRecognitionScript.korean,
      };

  Future<String> readText(
    File photo, {
    PactOcrScript script = PactOcrScript.latin,
  }) async {
    final recognizer = TextRecognizer(script: _script(script));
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
