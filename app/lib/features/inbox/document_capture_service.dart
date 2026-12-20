import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../settings/appearance_settings.dart';
import 'photo_enhancer.dart';

/// Text recognition failed. [code] is the platform error code (never photo
/// content or a path) so the person and the change log can tell causes apart.
class TextScanException implements Exception {
  const TextScanException(this.code, this.userMessage);

  final String code;
  final String userMessage;

  factory TextScanException.from(Object error) {
    if (error is TextScanException) return error;
    if (error is PlatformException) {
      final code = error.code;
      final detail = (error.message ?? '').toLowerCase();
      if (code.contains('InputImageConverter') || detail.contains('decode')) {
        return TextScanException(
          code,
          'This photo could not be read for text. Try Enhance or take it again.',
        );
      }
      if (detail.contains('download') || detail.contains('unavailable')) {
        return TextScanException(
          code,
          'Text reading is still getting ready on this phone. Try again in a minute.',
        );
      }
      return TextScanException(
        code,
        'Text reading failed on this phone (code $code). Your photo is unchanged.',
      );
    }
    if (error is FileSystemException) {
      return const TextScanException(
        'file',
        'This photo file could not be opened. Your photo is unchanged.',
      );
    }
    return TextScanException(
      error.runtimeType.toString(),
      'Text reading failed. Your photo is unchanged.',
    );
  }

  @override
  String toString() => 'TextScanException($code)';
}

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

  /// Reads text from [photo]. The picture is first copied as an upright,
  /// size-limited JPEG in the app's temporary folder, because PACT stores
  /// photos as `.image` files and big camera pictures can fail to decode.
  /// When another script fails, Latin is tried before giving up. Throws
  /// [TextScanException].
  Future<String> readText(
    File photo, {
    PactOcrScript script = PactOcrScript.latin,
  }) async {
    File? copy;
    try {
      copy = await _uprightCopy(photo);
      final path = (copy ?? photo).path;
      try {
        return await _recognize(path, script);
      } catch (error) {
        if (script == PactOcrScript.latin) rethrow;
        try {
          return await _recognize(path, PactOcrScript.latin);
        } catch (_) {
          throw TextScanException.from(error);
        }
      }
    } catch (error) {
      final failure = TextScanException.from(error);
      debugPrint('PACT text scan failed: ${failure.code}');
      throw failure;
    } finally {
      if (copy != null) {
        try {
          await copy.parent.delete(recursive: true);
        } catch (_) {
          // The system clears the temporary folder later.
        }
      }
    }
  }

  /// Returns null when a copy cannot be made; the original file is used.
  static Future<File?> _uprightCopy(File photo) async {
    try {
      final prepared = await prepareForTextScan(await photo.readAsBytes());
      if (prepared == null) return null;
      final base = await getTemporaryDirectory();
      final folder = await base.createTemp('pact-text-');
      final file = File('${folder.path}${Platform.pathSeparator}scan.jpg');
      await file.writeAsBytes(prepared, flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<String> _recognize(String path, PactOcrScript script) async {
    final recognizer = TextRecognizer(script: _script(script));
    try {
      final result = await recognizer.processImage(
        InputImage.fromFilePath(path),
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
      await recognizer.close();
    }
  }
}
