import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Longest side kept after enhancing. Larger photos are scaled down so that
/// the work finishes quickly on a phone and the result stays under the
/// 25 MB photo limit.
const int enhancedMaxSide = 3200;

/// Improves clarity of a JPEG, PNG or WebP photo without sending it anywhere.
///
/// Steps: apply the camera rotation, stretch the tonal range (ignoring the
/// darkest and brightest 1% so single specks do not limit it), nudge very
/// dark or very bright pictures toward the middle, and sharpen lightly.
/// Returns JPEG bytes, or null when the bytes cannot be decoded.
Future<Uint8List?> enhancePhotoBytes(Uint8List bytes) =>
    compute(_enhanceSync, bytes);

Uint8List? _enhanceSync(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  if (image.hasPalette || image.format != img.Format.uint8) {
    image = image.convert(format: img.Format.uint8, numChannels: 3);
  }
  final longest = math.max(image.width, image.height);
  if (longest > enhancedMaxSide) {
    image = image.width >= image.height
        ? img.copyResize(
            image,
            width: enhancedMaxSide,
            interpolation: img.Interpolation.linear,
          )
        : img.copyResize(
            image,
            height: enhancedMaxSide,
            interpolation: img.Interpolation.linear,
          );
  }

  final histogram = List<int>.filled(256, 0);
  var total = 0;
  var sum = 0;
  for (final pixel in image) {
    final luma = _byte(0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b);
    histogram[luma]++;
    sum += luma;
    total++;
  }
  if (total == 0) return null;
  final mean = sum / total;

  var low = 0;
  var high = 255;
  var seen = 0;
  final clip = (total * 0.01).round();
  for (var i = 0; i < 256; i++) {
    seen += histogram[i];
    if (seen > clip) {
      low = i;
      break;
    }
  }
  seen = 0;
  for (var i = 255; i >= 0; i--) {
    seen += histogram[i];
    if (seen > clip) {
      high = i;
      break;
    }
  }
  if (high - low < 24) {
    // Nearly flat picture: stretching would only amplify noise.
    low = 0;
    high = 255;
  }
  final gamma = mean < 100 ? 0.8 : (mean > 180 ? 1.15 : 1.0);
  final lut = List<int>.generate(256, (value) {
    final scaled = (value - low) / (high - low);
    final normalized = scaled < 0 ? 0.0 : (scaled > 1 ? 1.0 : scaled);
    return _byte(255 * math.pow(normalized, gamma));
  });
  int mapped(num channel) => lut[_byte(channel)];
  for (final pixel in image) {
    pixel
      ..r = mapped(pixel.r)
      ..g = mapped(pixel.g)
      ..b = mapped(pixel.b);
  }
  image = img.convolution(
    image,
    filter: const [0, -1, 0, -1, 5, -1, 0, -1, 0],
    amount: 0.6,
  );
  return Uint8List.fromList(img.encodeJpg(image, quality: 92));
}

int _byte(num value) {
  final rounded = value.round();
  return rounded < 0 ? 0 : (rounded > 255 ? 255 : rounded);
}

/// Rotates by quarter turns (clockwise) and then crops to the given fractions
/// of the rotated picture. Returns JPEG bytes, or null when the bytes cannot
/// be decoded or the crop would leave fewer than 8 pixels.
Future<Uint8List?> transformPhotoBytes(
  Uint8List bytes, {
  int quarterTurns = 0,
  double left = 0,
  double top = 0,
  double right = 1,
  double bottom = 1,
}) => compute(
  _transformSync,
  _TransformRequest(bytes, quarterTurns, left, top, right, bottom),
);

class _TransformRequest {
  const _TransformRequest(
    this.bytes,
    this.quarterTurns,
    this.left,
    this.top,
    this.right,
    this.bottom,
  );

  final Uint8List bytes;
  final int quarterTurns;
  final double left;
  final double top;
  final double right;
  final double bottom;
}

Uint8List? _transformSync(_TransformRequest request) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(request.bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  final turns = ((request.quarterTurns % 4) + 4) % 4;
  if (turns != 0) image = img.copyRotate(image, angle: 90.0 * turns);
  final x = (image.width * request.left).round();
  final y = (image.height * request.top).round();
  final w = (image.width * request.right).round() - x;
  final h = (image.height * request.bottom).round() - y;
  if (x != 0 || y != 0 || w != image.width || h != image.height) {
    if (x < 0 || y < 0 || w < 8 || h < 8) return null;
    if (x + w > image.width || y + h > image.height) return null;
    image = img.copyCrop(image, x: x, y: y, width: w, height: h);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 92));
}

/// A guess at the four corners of a page, as fractions (0 to 1) of the
/// upright picture, in the order top-left, top-right, bottom-right,
/// bottom-left. [found] is false when PACT could not see a page and the
/// corners are only a starting frame for the person to drag.
class PageGuess {
  const PageGuess(this.corners, {required this.found, this.hint});

  final List<(double, double)> corners;
  final bool found;
  final String? hint;

  static const frame = PageGuess(
    [(0.06, 0.06), (0.94, 0.06), (0.94, 0.94), (0.06, 0.94)],
    found: false,
    hint: 'No page edge found. Drag the corners to the page.',
  );
}

/// Looks for a page three ways: a light page on a darker surface, a dark page
/// on a lighter surface, and the strongest straight-ish edges. The first
/// guess with a sensible size wins. The person can always adjust the corners.
Future<PageGuess> detectPageCorners(Uint8List bytes) =>
    compute(_detectSync, bytes);

/// Straightens the area inside [corners] (fractions, same order as
/// [PageGuess]) into a rectangle. Returns JPEG bytes, or null when the
/// picture cannot be read or the area is too small.
Future<Uint8List?> rectifyPageBytes(
  Uint8List bytes,
  List<(double, double)> corners,
) => compute(_rectifySync, _RectifyRequest(bytes, corners));

class _RectifyRequest {
  const _RectifyRequest(this.bytes, this.corners);

  final Uint8List bytes;
  final List<(double, double)> corners;
}

img.Image? _uprightRgb(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  if (image.hasPalette || image.format != img.Format.uint8) {
    image = image.convert(format: img.Format.uint8, numChannels: 3);
  }
  return image;
}

double _quadShare(List<(double, double)> q) {
  var area = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = q[i];
    final b = q[(i + 1) % 4];
    area += a.$1 * b.$2 - b.$1 * a.$2;
  }
  return (area / 2).abs();
}

bool _sensible(List<(double, double)> q) {
  final share = _quadShare(q);
  if (share < 0.12 || share > 0.97) return false;
  // Top corners must sit above bottom corners, left of right ones.
  return q[0].$1 < q[1].$1 &&
      q[3].$1 < q[2].$1 &&
      q[0].$2 < q[3].$2 &&
      q[1].$2 < q[2].$2;
}

PageGuess _detectSync(Uint8List bytes) {
  final image = _uprightRgb(bytes);
  if (image == null) {
    return const PageGuess(
      [(0.06, 0.06), (0.94, 0.06), (0.94, 0.94), (0.06, 0.94)],
      found: false,
      hint: 'This photo could not be read.',
    );
  }
  const probe = 480;
  final longest = math.max(image.width, image.height);
  final small = longest > probe
      ? (image.width >= image.height
            ? img.copyResize(
                image,
                width: probe,
                interpolation: img.Interpolation.linear,
              )
            : img.copyResize(
                image,
                height: probe,
                interpolation: img.Interpolation.linear,
              ))
      : image;
  final w = small.width;
  final h = small.height;
  if (w < 16 || h < 16) return PageGuess.frame;
  final gray = Uint8List(w * h);
  for (final pixel in small) {
    gray[pixel.y * w + pixel.x] = _byte(
      0.299 * pixel.r + 0.587 * pixel.g + 0.114 * pixel.b,
    );
  }
  final blurred = _blur(gray, w, h);
  final threshold = _otsu(blurred);
  final light = _largestRegion(blurred, w, h, (v) => v > threshold);
  if (light != null && _sensible(light)) {
    return PageGuess(light, found: true);
  }
  final dark = _largestRegion(blurred, w, h, (v) => v <= threshold);
  if (dark != null && _sensible(dark)) {
    return PageGuess(dark, found: true);
  }
  final edges = _edgeCorners(blurred, w, h);
  if (edges != null && _sensible(edges)) {
    return PageGuess(
      edges,
      found: true,
      hint: 'Edges found on a busy background. Check the corners.',
    );
  }
  return PageGuess.frame;
}

Uint8List _blur(Uint8List gray, int w, int h) {
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0;
      var count = 0;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= w) continue;
          sum += gray[yy * w + xx];
          count++;
        }
      }
      out[y * w + x] = sum ~/ count;
    }
  }
  return out;
}

/// Otsu threshold: the split with the largest gap between dark and bright.
int _otsu(Uint8List values) {
  final histogram = List<int>.filled(256, 0);
  for (final value in values) {
    histogram[value]++;
  }
  final total = values.length;
  var sumAll = 0;
  for (var i = 0; i < 256; i++) {
    sumAll += i * histogram[i];
  }
  var weightBack = 0;
  var sumBack = 0;
  var best = 0.0;
  var threshold = 127;
  for (var i = 0; i < 256; i++) {
    weightBack += histogram[i];
    if (weightBack == 0) continue;
    final weightFront = total - weightBack;
    if (weightFront == 0) break;
    sumBack += i * histogram[i];
    final meanBack = sumBack / weightBack;
    final meanFront = (sumAll - sumBack) / weightFront;
    final between =
        weightBack.toDouble() *
        weightFront *
        (meanBack - meanFront) *
        (meanBack - meanFront);
    if (between > best) {
      best = between;
      threshold = i;
    }
  }
  return threshold;
}

/// Corners of the largest connected area where [inside] holds.
List<(double, double)>? _largestRegion(
  Uint8List values,
  int w,
  int h,
  bool Function(int value) inside,
) {
  final mask = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    mask[i] = inside(values[i]) ? 1 : 0;
  }
  final seen = Uint8List(w * h);
  final queue = Int32List(w * h);
  var bestSize = 0;
  var corners = <int>[0, 0, 0, 0];
  for (var start = 0; start < w * h; start++) {
    if (mask[start] == 0 || seen[start] == 1) continue;
    var head = 0;
    var tail = 0;
    queue[tail++] = start;
    seen[start] = 1;
    var size = 0;
    var minSum = 1 << 30;
    var maxSum = -1;
    var minDiff = 1 << 30;
    var maxDiff = -(1 << 30);
    final found = <int>[start, start, start, start];
    while (head < tail) {
      final index = queue[head++];
      size++;
      final x = index % w;
      final y = index ~/ w;
      final sum = x + y;
      final diff = x - y;
      if (sum < minSum) {
        minSum = sum;
        found[0] = index;
      }
      if (diff > maxDiff) {
        maxDiff = diff;
        found[1] = index;
      }
      if (sum > maxSum) {
        maxSum = sum;
        found[2] = index;
      }
      if (diff < minDiff) {
        minDiff = diff;
        found[3] = index;
      }
      for (final next in [
        if (x > 0) index - 1,
        if (x < w - 1) index + 1,
        if (y > 0) index - w,
        if (y < h - 1) index + w,
      ]) {
        if (mask[next] == 1 && seen[next] == 0) {
          seen[next] = 1;
          queue[tail++] = next;
        }
      }
    }
    if (size > bestSize) {
      bestSize = size;
      corners = found;
    }
  }
  if (bestSize == 0) return null;
  return [
    for (final index in corners)
      ((index % w) / (w - 1), (index ~/ w) / (h - 1)),
  ];
}

/// Extreme points of the strongest edges, ignoring a thin border where lens
/// shading and the picture frame create false edges.
List<(double, double)>? _edgeCorners(Uint8List values, int w, int h) {
  final magnitude = Int32List(w * h);
  final strengths = <int>[];
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      int at(int dx, int dy) => values[(y + dy) * w + (x + dx)];
      final gx =
          -at(-1, -1) -
          2 * at(-1, 0) -
          at(-1, 1) +
          at(1, -1) +
          2 * at(1, 0) +
          at(1, 1);
      final gy =
          -at(-1, -1) -
          2 * at(0, -1) -
          at(1, -1) +
          at(-1, 1) +
          2 * at(0, 1) +
          at(1, 1);
      final m = gx.abs() + gy.abs();
      magnitude[y * w + x] = m;
      strengths.add(m);
    }
  }
  if (strengths.isEmpty) return null;
  strengths.sort();
  final cut = strengths[(strengths.length * 0.9).floor()];
  if (cut < 40) return null;
  final marginX = (w * 0.03).ceil();
  final marginY = (h * 0.03).ceil();
  var minSum = 1 << 30;
  var maxSum = -1;
  var minDiff = 1 << 30;
  var maxDiff = -(1 << 30);
  final found = <int>[-1, -1, -1, -1];
  for (var y = marginY; y < h - marginY; y++) {
    for (var x = marginX; x < w - marginX; x++) {
      final index = y * w + x;
      if (magnitude[index] < cut) continue;
      final sum = x + y;
      final diff = x - y;
      if (sum < minSum) {
        minSum = sum;
        found[0] = index;
      }
      if (diff > maxDiff) {
        maxDiff = diff;
        found[1] = index;
      }
      if (sum > maxSum) {
        maxSum = sum;
        found[2] = index;
      }
      if (diff < minDiff) {
        minDiff = diff;
        found[3] = index;
      }
    }
  }
  if (found.contains(-1)) return null;
  return [
    for (final index in found) ((index % w) / (w - 1), (index ~/ w) / (h - 1)),
  ];
}

Uint8List? _rectifySync(_RectifyRequest request) {
  final image = _uprightRgb(request.bytes);
  if (image == null || request.corners.length != 4) return null;
  img.Point corner(int i) => img.Point(
    request.corners[i].$1.clamp(0.0, 1.0) * (image.width - 1),
    request.corners[i].$2.clamp(0.0, 1.0) * (image.height - 1),
  );
  final tl = corner(0);
  final tr = corner(1);
  final br = corner(2);
  final bl = corner(3);
  double distance(img.Point a, img.Point b) {
    final dx = (a.x - b.x).toDouble();
    final dy = (a.y - b.y).toDouble();
    return math.sqrt(dx * dx + dy * dy);
  }

  var outW = ((distance(tl, tr) + distance(bl, br)) / 2).round();
  var outH = ((distance(tl, bl) + distance(tr, br)) / 2).round();
  if (outW < 64 || outH < 64) return null;
  final outLongest = math.max(outW, outH);
  if (outLongest > enhancedMaxSide) {
    final factor = enhancedMaxSide / outLongest;
    outW = (outW * factor).round();
    outH = (outH * factor).round();
  }
  final straightened = img.copyRectify(
    image,
    topLeft: tl,
    topRight: tr,
    bottomLeft: bl,
    bottomRight: br,
    interpolation: img.Interpolation.linear,
    toImage: img.Image(width: outW, height: outH, numChannels: 3),
  );
  return Uint8List.fromList(img.encodeJpg(straightened, quality: 92));
}

/// Longest side handed to text recognition. Larger pictures are scaled down;
/// text stays readable and the phone does not run out of memory.
const int textScanMaxSide = 2560;

/// Makes an upright JPEG copy for text recognition: applies the camera
/// rotation and scales very large photos down. Returns null when the bytes
/// cannot be decoded.
Future<Uint8List?> prepareForTextScan(Uint8List bytes) =>
    compute(_prepareForTextScanSync, bytes);

Uint8List? _prepareForTextScanSync(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  final longest = math.max(image.width, image.height);
  if (longest > textScanMaxSide) {
    image = image.width >= image.height
        ? img.copyResize(image, width: textScanMaxSide)
        : img.copyResize(image, height: textScanMaxSide);
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}
