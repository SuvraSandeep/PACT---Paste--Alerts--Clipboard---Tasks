import 'package:material_ui/material_ui.dart';

/// Pure-Dart ISO/IEC 18004 Byte-mode QR code matrix generator (Versions 1..14,
/// ECC Level L). Avoids native camera/QR plugin bloat while rendering crisp,
/// genuinely scannable QR codes on Android and Windows.
class QrMatrix {
  QrMatrix._(this.size, this.modules);

  final int size;
  final List<List<bool>> modules;

  bool at(int x, int y) => modules[y][x];

  static const _gfExp = <int>[
    1,
    2,
    4,
    8,
    16,
    32,
    64,
    128,
    29,
    58,
    116,
    232,
    205,
    135,
    19,
    38,
    76,
    152,
    45,
    90,
    180,
    117,
    234,
    201,
    143,
    3,
    6,
    12,
    24,
    48,
    96,
    192,
    157,
    39,
    78,
    156,
    37,
    74,
    148,
    53,
    106,
    212,
    181,
    119,
    238,
    193,
    159,
    35,
    70,
    140,
    5,
    10,
    20,
    40,
    80,
    160,
    93,
    186,
    105,
    210,
    185,
    111,
    222,
    161,
    95,
    190,
    97,
    194,
    153,
    47,
    94,
    188,
    101,
    202,
    137,
    15,
    30,
    60,
    120,
    240,
    253,
    231,
    211,
    187,
    107,
    214,
    177,
    127,
    254,
    225,
    223,
    163,
    91,
    182,
    113,
    226,
    217,
    175,
    67,
    134,
    17,
    34,
    68,
    136,
    13,
    26,
    52,
    104,
    208,
    189,
    103,
    206,
    129,
    31,
    62,
    124,
    248,
    237,
    199,
    147,
    59,
    118,
    236,
    197,
    151,
    51,
    102,
    204,
    133,
    23,
    46,
    92,
    184,
    109,
    218,
    169,
    79,
    158,
    33,
    66,
    132,
    21,
    42,
    84,
    168,
    77,
    154,
    41,
    82,
    164,
    85,
    170,
    73,
    146,
    57,
    114,
    228,
    213,
    183,
    115,
    230,
    209,
    191,
    99,
    198,
    145,
    63,
    126,
    252,
    229,
    215,
    179,
    123,
    246,
    241,
    255,
    227,
    219,
    171,
    75,
    150,
    49,
    98,
    196,
    149,
    55,
    110,
    220,
    165,
    87,
    174,
    65,
    130,
    25,
    50,
    100,
    200,
    141,
    7,
    14,
    28,
    56,
    112,
    224,
    221,
    167,
    83,
    166,
    81,
    162,
    89,
    178,
    121,
    242,
    249,
    239,
    195,
    155,
    43,
    86,
    172,
    69,
    138,
    9,
    18,
    36,
    72,
    144,
    61,
    122,
    244,
    245,
    247,
    243,
    251,
    235,
    203,
    139,
    11,
    22,
    44,
    88,
    176,
    125,
    250,
    233,
    207,
    131,
    27,
    54,
    108,
    216,
    173,
    71,
    142,
    1,
    2,
    4,
    8,
    16,
    32,
    64,
    128,
    29,
    58,
    116,
    232,
    205,
    135,
    19,
    38,
    76,
    152,
    45,
    90,
    180,
    117,
    234,
    201,
    143,
    3,
    6,
    12,
    24,
    48,
    96,
    192,
    157,
    39,
    78,
    156,
    37,
    74,
    148,
    53,
    106,
    212,
    181,
    119,
    238,
    193,
    159,
    35,
    70,
    140,
    5,
    10,
    20,
    40,
    80,
    160,
    93,
    186,
    105,
    210,
    185,
    111,
    222,
    161,
    95,
    190,
    97,
    194,
    153,
    47,
    94,
    188,
    101,
    202,
    137,
    15,
    30,
    60,
    120,
    240,
    253,
    231,
    211,
    187,
    107,
    214,
    177,
    127,
    254,
    225,
    223,
    163,
    91,
    182,
    113,
    226,
    217,
    175,
    67,
    134,
    17,
    34,
    68,
    136,
    13,
    26,
    52,
    104,
    208,
    189,
    103,
    206,
    129,
    31,
    62,
    124,
    248,
    237,
    199,
    147,
    59,
    118,
    236,
    197,
    151,
    51,
    102,
    204,
    133,
    23,
    46,
    92,
    184,
    109,
    218,
    169,
    79,
    158,
    33,
    66,
    132,
    21,
    42,
    84,
    168,
    77,
    154,
    41,
    82,
    164,
    85,
    170,
    73,
    146,
    57,
    114,
    228,
    213,
    183,
    115,
    230,
    209,
    191,
    99,
    198,
    145,
    63,
    126,
    252,
    229,
    215,
    179,
    123,
    246,
    241,
    255,
    227,
    219,
    171,
    75,
    150,
    49,
    98,
    196,
    149,
    55,
    110,
    220,
    165,
    87,
    174,
    65,
    130,
    25,
    50,
    100,
    200,
    141,
    7,
    14,
    28,
    56,
    112,
    224,
    221,
    167,
    83,
    166,
    81,
    162,
    89,
    178,
    121,
    242,
    249,
    239,
    195,
    155,
    43,
    86,
    172,
    69,
    138,
    9,
    18,
    36,
    72,
    144,
    61,
    122,
    244,
    245,
    247,
    243,
    251,
    235,
    203,
    139,
    11,
    22,
    44,
    88,
    176,
    125,
    250,
    233,
    207,
    131,
    27,
    54,
    108,
    216,
    173,
    71,
    142,
  ];

  static final List<int> _gfLog = () {
    final log = List<int>.filled(256, 0);
    for (var i = 0; i < 255; i++) {
      log[_gfExp[i]] = i;
    }
    return log;
  }();

  // (totalCodewords, ecPerBlock, g1Blocks, g1Data, g2Blocks, g2Data) for ECC L v1..v14
  static const List<(int, int, int, int, int, int)> _specs = [
    (26, 7, 1, 19, 0, 0), // v1
    (44, 10, 1, 34, 0, 0), // v2
    (70, 15, 1, 55, 0, 0), // v3
    (100, 20, 1, 80, 0, 0), // v4
    (134, 26, 1, 108, 0, 0), // v5
    (172, 18, 2, 68, 0, 0), // v6
    (196, 20, 2, 78, 0, 0), // v7
    (242, 24, 2, 97, 0, 0), // v8
    (292, 30, 2, 116, 0, 0), // v9
    (346, 18, 2, 68, 2, 69), // v10
    (404, 20, 4, 81, 0, 0), // v11
    (466, 24, 2, 92, 2, 93), // v12
    (532, 26, 4, 107, 0, 0), // v13
    (581, 30, 3, 115, 1, 116), // v14
  ];

  static const List<List<int>> _alignments = [
    [], // v1
    [6, 18],
    [6, 22],
    [6, 26],
    [6, 30],
    [6, 34],
    [6, 22, 38],
    [6, 24, 42],
    [6, 26, 46],
    [6, 28, 50],
    [6, 30, 54],
    [6, 32, 58],
    [6, 34, 62],
    [6, 26, 46, 66],
  ];

  static QrMatrix encode(String text) {
    final bytes = text.codeUnits;
    var version = 1;
    for (; version <= _specs.length; version++) {
      final spec = _specs[version - 1];
      final dataCapacity = spec.$3 * spec.$4 + spec.$5 * spec.$6;
      final headerBits = version >= 10 ? 20 : 12;
      if (bytes.length * 8 + headerBits <= dataCapacity * 8) break;
    }
    if (version > _specs.length) {
      throw ArgumentError('Payload exceeds QR v14 capacity.');
    }

    final spec = _specs[version - 1];
    final dataCodewords = spec.$3 * spec.$4 + spec.$5 * spec.$6;
    final bits = <int>[];

    void addBits(int value, int length) {
      for (var i = length - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    // Mode 0100 = Byte mode
    addBits(0x4, 4);
    addBits(bytes.length, version >= 10 ? 16 : 8);
    for (final b in bytes) {
      addBits(b & 0xFF, 8);
    }

    final capacityBits = dataCodewords * 8;
    final terminator = (capacityBits - bits.length).clamp(0, 4);
    addBits(0, terminator);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    var padIdx = 0;
    while (bits.length < capacityBits) {
      addBits(padIdx.isEven ? 0xEC : 0x11, 8);
      padIdx++;
    }

    final codewords = List<int>.generate(dataCodewords, (i) {
      var v = 0;
      for (var b = 0; b < 8; b++) {
        v = (v << 1) | bits[i * 8 + b];
      }
      return v;
    });

    final ecCount = spec.$2;
    final gen = _rsGenerator(ecCount);
    final dataBlocks = <List<int>>[];
    final ecBlocks = <List<int>>[];
    var cursor = 0;

    void processBlocks(int count, int len) {
      for (var b = 0; b < count; b++) {
        final slice = codewords.sublist(cursor, cursor + len);
        cursor += len;
        dataBlocks.add(slice);
        ecBlocks.add(_rsRemainder(slice, gen, ecCount));
      }
    }

    processBlocks(spec.$3, spec.$4);
    processBlocks(spec.$5, spec.$6);

    final interleaved = <int>[];
    final maxDataLen = dataBlocks.fold<int>(
      0,
      (m, b) => b.length > m ? b.length : m,
    );
    for (var i = 0; i < maxDataLen; i++) {
      for (final b in dataBlocks) {
        if (i < b.length) interleaved.add(b[i]);
      }
    }
    for (var i = 0; i < ecCount; i++) {
      for (final b in ecBlocks) {
        interleaved.add(b[i]);
      }
    }

    final size = version * 4 + 17;
    var bestMask = 0;
    var bestScore = 1 << 30;
    late List<List<bool>> bestGrid;

    for (var mask = 0; mask < 8; mask++) {
      final reserved = List.generate(
        size,
        (_) => List<bool>.filled(size, false),
      );
      final grid = List.generate(size, (_) => List<bool>.filled(size, false));
      _placePatterns(grid, reserved, version, size);
      _placeDataBits(grid, reserved, interleaved, size, mask);
      _placeFormatInfo(grid, size, mask);
      if (version >= 7) {
        _placeVersionInfo(grid, version, size);
      }
      final score = _penaltyScore(grid, size);
      if (score < bestScore) {
        bestScore = score;
        bestMask = mask;
        bestGrid = grid;
      }
    }
    // Unused outside debug check; mask chosen by ISO penalty.
    assert(bestMask >= 0);
    return QrMatrix._(size, bestGrid);
  }

  static int _gfMul(int a, int b) {
    if (a == 0 || b == 0) return 0;
    return _gfExp[(_gfLog[a] + _gfLog[b]) % 255];
  }

  static List<int> _rsGenerator(int degree) {
    var poly = [1];
    for (var i = 0; i < degree; i++) {
      final next = List<int>.filled(poly.length + 1, 0);
      final factor = _gfExp[i];
      for (var j = 0; j < poly.length; j++) {
        next[j] ^= poly[j];
        next[j + 1] ^= _gfMul(poly[j], factor);
      }
      poly = next;
    }
    return poly;
  }

  static List<int> _rsRemainder(List<int> data, List<int> gen, int ecLen) {
    final buf = List<int>.filled(data.length + ecLen, 0);
    buf.setRange(0, data.length, data);
    for (var i = 0; i < data.length; i++) {
      final coef = buf[i];
      if (coef != 0) {
        for (var j = 0; j < gen.length; j++) {
          buf[i + j] ^= _gfMul(gen[j], coef);
        }
      }
    }
    return buf.sublist(data.length);
  }

  static void _placePatterns(
    List<List<bool>> grid,
    List<List<bool>> reserved,
    int version,
    int size,
  ) {
    void finder(int ox, int oy) {
      for (var y = -1; y <= 7; y++) {
        for (var x = -1; x <= 7; x++) {
          final px = ox + x;
          final py = oy + y;
          if (px < 0 || px >= size || py < 0 || py >= size) continue;
          reserved[py][px] = true;
          final inBorder = x == 0 || x == 6 || y == 0 || y == 6;
          final inCore = x >= 2 && x <= 4 && y >= 2 && y <= 4;
          final onFinder = x >= 0 && x <= 6 && y >= 0 && y <= 6;
          grid[py][px] = onFinder && (inBorder || inCore);
        }
      }
    }

    finder(0, 0);
    finder(size - 7, 0);
    finder(0, size - 7);

    // Timing patterns
    for (var i = 8; i < size - 8; i++) {
      reserved[6][i] = true;
      grid[6][i] = i.isEven;
      reserved[i][6] = true;
      grid[i][6] = i.isEven;
    }

    // Dark module
    reserved[4 * version + 9][8] = true;
    grid[4 * version + 9][8] = true;

    // Reserve format strips
    for (var i = 0; i < 9; i++) {
      if (i != 6) {
        reserved[8][i] = true;
        reserved[i][8] = true;
      }
    }
    for (var i = 0; i < 8; i++) {
      reserved[8][size - 1 - i] = true;
      reserved[size - 1 - i][8] = true;
    }

    // Reserve version blocks for v7+
    if (version >= 7) {
      for (var i = 0; i < 6; i++) {
        for (var j = 0; j < 3; j++) {
          reserved[i][size - 11 + j] = true;
          reserved[size - 11 + j][i] = true;
        }
      }
    }

    // Alignment patterns
    final coords = _alignments[version - 1];
    for (final cy in coords) {
      for (final cx in coords) {
        if ((cx < 9 && cy < 9) ||
            (cx > size - 9 && cy < 9) ||
            (cx < 9 && cy > size - 9)) {
          continue;
        }
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final px = cx + dx;
            final py = cy + dy;
            reserved[py][px] = true;
            grid[py][px] =
                dx.abs() == 2 || dy.abs() == 2 || (dx == 0 && dy == 0);
          }
        }
      }
    }
  }

  static void _placeDataBits(
    List<List<bool>> grid,
    List<List<bool>> reserved,
    List<int> codewords,
    int size,
    int mask,
  ) {
    var bitIdx = 0;
    final totalBits = codewords.length * 8;
    var up = true;
    var col = size - 1;
    while (col > 0) {
      if (col == 6) col--;
      for (var i = 0; i < size; i++) {
        final y = up ? (size - 1 - i) : i;
        for (var dx = 0; dx < 2; dx++) {
          final x = col - dx;
          if (reserved[y][x]) continue;
          var bit = false;
          if (bitIdx < totalBits) {
            final byte = codewords[bitIdx >> 3];
            bit = ((byte >> (7 - (bitIdx & 7))) & 1) == 1;
            bitIdx++;
          }
          final invert = switch (mask) {
            0 => (y + x) % 2 == 0,
            1 => y % 2 == 0,
            2 => x % 3 == 0,
            3 => (y + x) % 3 == 0,
            4 => ((y ~/ 2) + (x ~/ 3)) % 2 == 0,
            5 => ((y * x) % 2) + ((y * x) % 3) == 0,
            6 => (((y * x) % 2) + ((y * x) % 3)) % 2 == 0,
            _ => (((y + x) % 2) + ((y * x) % 3)) % 2 == 0,
          };
          grid[y][x] = invert ? !bit : bit;
        }
      }
      col -= 2;
      up = !up;
    }
  }

  static void _placeFormatInfo(List<List<bool>> grid, int size, int mask) {
    // ECC Level L = 01
    final data = (1 << 3) | (mask & 0x7);
    var rem = data << 10;
    for (var i = 4; i >= 0; i--) {
      if ((rem & (1 << (i + 10))) != 0) {
        rem ^= 0x537 << i;
      }
    }
    final bits = ((data << 10) | rem) ^ 0x5412;

    for (var i = 0; i < 6; i++) {
      final b = ((bits >> i) & 1) == 1;
      grid[8][size - 1 - i] = b;
      grid[i][8] = b;
    }
    grid[8][size - 7] = ((bits >> 6) & 1) == 1;
    grid[7][8] = ((bits >> 6) & 1) == 1;
    grid[8][size - 8] = ((bits >> 7) & 1) == 1;
    grid[8][8] = ((bits >> 7) & 1) == 1;
    grid[8][7] = ((bits >> 8) & 1) == 1;

    for (var i = 9; i < 15; i++) {
      final b = ((bits >> i) & 1) == 1;
      grid[8][14 - i] = b;
      grid[size - 15 + i][8] = b;
    }
  }

  static void _placeVersionInfo(List<List<bool>> grid, int version, int size) {
    var rem = version << 12;
    for (var i = 5; i >= 0; i--) {
      if ((rem & (1 << (i + 12))) != 0) {
        rem ^= 0x1F25 << i;
      }
    }
    final bits = (version << 12) | rem;
    for (var i = 0; i < 18; i++) {
      final b = ((bits >> i) & 1) == 1;
      final a = i ~/ 3;
      final c = i % 3;
      grid[a][size - 11 + c] = b;
      grid[size - 11 + c][a] = b;
    }
  }

  static int _penaltyScore(List<List<bool>> g, int n) {
    var score = 0;
    for (var y = 0; y < n; y++) {
      var run = 1;
      for (var x = 1; x < n; x++) {
        if (g[y][x] == g[y][x - 1]) {
          run++;
        } else {
          if (run >= 5) score += run - 2;
          run = 1;
        }
      }
      if (run >= 5) score += run - 2;
    }
    for (var x = 0; x < n; x++) {
      var run = 1;
      for (var y = 1; y < n; y++) {
        if (g[y][x] == g[y - 1][x]) {
          run++;
        } else {
          if (run >= 5) score += run - 2;
          run = 1;
        }
      }
      if (run >= 5) score += run - 2;
    }
    return score;
  }
}

/// High-contrast QR renderer with quiet zone for pairing invitations.
class QrCodeView extends StatelessWidget {
  const QrCodeView({super.key, required this.data, this.size = 196});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final matrix = QrMatrix.encode(data);
    return Semantics(
      label: 'Pairing QR code',
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.black12),
        ),
        child: CustomPaint(painter: _QrPainter(matrix)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.matrix);
  final QrMatrix matrix;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / matrix.size;
    final paint = Paint()..color = const Color(0xFF0A0F1A);
    for (var y = 0; y < matrix.size; y++) {
      for (var x = 0; x < matrix.size; x++) {
        if (matrix.at(x, y)) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell + 0.25, cell + 0.25),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.matrix.size != matrix.size;
}
