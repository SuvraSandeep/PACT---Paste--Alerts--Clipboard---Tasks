import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import '../../data/local_item_repository.dart';

class TxtDocument {
  const TxtDocument({required this.name, required this.body});
  final String name;
  final String body;
}

abstract interface class TxtFileService {
  Future<TxtDocument?> open();
  Future<bool> saveAs(String name, String body);
}

class TxtFileCodec {
  static const maxBytes = 80 * 1024;

  static String decode(Uint8List bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException(
        'This .txt file is too large for a PACT note.',
      );
    }
    final text = utf8.decode(bytes, allowMalformed: false);
    final cleaned = text.startsWith('\uFEFF') ? text.substring(1) : text;
    if (cleaned.length > LocalItemRepository.maxBodyLength) {
      throw const FormatException(
        'This .txt file has more than 20,000 characters.',
      );
    }
    return cleaned;
  }

  static Uint8List encode(String body) => Uint8List.fromList(utf8.encode(body));

  static String safeName(String name) {
    final base = name
        .replaceAll(String.fromCharCode(92), '/')
        .split('/')
        .last
        .replaceAll(RegExp(r'[^a-zA-Z0-9 _.-]'), '_')
        .trim();
    final stem = base.toLowerCase().endsWith('.txt')
        ? base.substring(0, base.length - 4)
        : base;
    final clipped = stem.length > 48 ? stem.substring(0, 48) : stem;
    return '${clipped.isEmpty ? 'PACT-note' : clipped}.txt';
  }
}

class NativeTxtFileService implements TxtFileService {
  const NativeTxtFileService();

  @override
  Future<TxtDocument?> open() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'Open a .txt file',
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (file == null) return null;
    final length = file.lengthSync() ?? await file.length();
    if (length != null && length > TxtFileCodec.maxBytes) {
      throw const FormatException(
        'This .txt file is too large for a PACT note.',
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.readAsByteStream()) {
      builder.add(chunk);
      if (builder.length > TxtFileCodec.maxBytes) {
        throw const FormatException(
          'This .txt file is too large for a PACT note.',
        );
      }
    }
    return TxtDocument(
      name: file.name,
      body: TxtFileCodec.decode(builder.takeBytes()),
    );
  }

  @override
  Future<bool> saveAs(String name, String body) async {
    final result = await FilePicker.saveFile(
      dialogTitle: 'Save text file',
      fileName: TxtFileCodec.safeName(name),
      mimeType: 'text/plain',
      bytes: TxtFileCodec.encode(body),
    );
    return result != null;
  }
}

/// Receives Android's ACTION_VIEW text/plain documents without changing the
/// original file. The editor starts with a copy and asks before saving.
abstract interface class IncomingTextFiles {
  void listen(void Function() onAvailable);
  Future<TxtDocument?> takePending();
  void dispose();
}

class AndroidTextIntentService implements IncomingTextFiles {
  AndroidTextIntentService()
    : _channel = const MethodChannel('pact/open_text_file');

  final MethodChannel _channel;
  void Function()? _onAvailable;

  @override
  void listen(void Function() onAvailable) {
    _onAvailable = onAvailable;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'textAvailable') _onAvailable?.call();
    });
  }

  @override
  Future<TxtDocument?> takePending() async {
    final value = await _channel.invokeMethod<Map<Object?, Object?>>(
      'takePending',
    );
    if (value == null) return null;
    final name = value['name'];
    final bytes = value['bytes'];
    if (name is! String || bytes is! Uint8List) {
      throw const FormatException('Could not read this text file.');
    }
    return TxtDocument(
      name: TxtFileCodec.safeName(name),
      body: TxtFileCodec.decode(bytes),
    );
  }

  @override
  void dispose() {
    _onAvailable = null;
    _channel.setMethodCallHandler(null);
  }
}
