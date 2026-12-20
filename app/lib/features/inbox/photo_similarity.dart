import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// A small fingerprint of how a picture looks (difference hash). Similar
/// pictures have fingerprints that differ in only a few of 64 bits. Returns
/// two 8-digit hex halves joined by a colon, or null when the file cannot be
/// decoded.
Future<String?> photoFingerprint(File file) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    final bytes = await file.readAsBytes();
    // The engine shrinks while decoding, which is much faster than decoding
    // the full picture and resizing it in Dart.
    codec = await ui.instantiateImageCodec(
      Uint8List.fromList(bytes),
      targetWidth: 9,
      targetHeight: 8,
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null || image.width != 9 || image.height != 8) return null;
    double luma(int x, int y) {
      final offset = (y * 9 + x) * 4;
      return 0.299 * data.getUint8(offset) +
          0.587 * data.getUint8(offset + 1) +
          0.114 * data.getUint8(offset + 2);
    }

    var high = 0;
    var low = 0;
    var bit = 0;
    for (var y = 0; y < 8; y++) {
      for (var x = 0; x < 8; x++) {
        final on = luma(x, y) > luma(x + 1, y) ? 1 : 0;
        if (bit < 32) {
          high = (high << 1) | on;
        } else {
          low = (low << 1) | on;
        }
        bit++;
      }
    }
    String hex(int value) =>
        (value & 0xffffffff).toRadixString(16).padLeft(8, '0');
    return '${hex(high)}:${hex(low)}';
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}
