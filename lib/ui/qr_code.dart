import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Pure-Dart ISO/IEC 18004 QR Code encoder (Byte mode / UTF-8, ECC Level M,
/// Versions 1–10 supporting up to 213 UTF-8 bytes) with zero external packages.
class QrMatrix {
  const QrMatrix({
    required this.version,
    required this.size,
    required this.modules,
  });

  final int version;
  final int size;

  /// Row-major `size * size` boolean grid (`true` = dark module).
  final List<bool> modules;

  bool isDark(int row, int col) => modules[row * size + col];

  /// Encodes [text] as UTF-8 bytes into an ISO/IEC 18004 QR Code (ECC Level M).
  static QrMatrix encode(String text) {
    final payload = utf8.encode(text);
    final spec = _selectSpec(payload.length);
    final dataCodewords = _buildDataCodewords(payload, spec);
    final finalCodewords = _interleaveAndAddEcc(dataCodewords, spec);

    final size = spec.version * 4 + 17;
    final grid = List<int>.filled(size * size, -1); // -1 = unset, 0 = light, 1 = dark
    final isFunc = List<bool>.filled(size * size, false);

    void setFunc(int r, int c, bool dark) {
      final idx = r * size + c;
      grid[idx] = dark ? 1 : 0;
      isFunc[idx] = true;
    }

    // 1. Finder patterns + 1-module white separators
    void drawFinder(int top, int left) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || r >= size || c < 0 || c >= size) continue;
          final inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
          final onOuterBorder = dr == 0 || dr == 6 || dc == 0 || dc == 6;
          final inCenter = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
          setFunc(r, c, inOuter && (onOuterBorder || inCenter));
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, size - 7);
    drawFinder(size - 7, 0);

    // 2. Timing patterns
    for (var i = 8; i < size - 8; i++) {
      final dark = i.isEven;
      setFunc(6, i, dark);
      setFunc(i, 6, dark);
    }

    // 3. Alignment patterns (Versions 2–10)
    final centers = _alignmentCenters[spec.version] ?? const <int>[];
    for (final cr in centers) {
      for (final cc in centers) {
        if ((cr <= 8 && cc <= 8) ||
            (cr <= 8 && cc >= size - 9) ||
            (cr >= size - 9 && cc <= 8)) {
          continue;
        }
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final dist = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
            setFunc(cr + dr, cc + dc, dist != 1);
          }
        }
      }
    }

    // 4. Reserve format information areas + dark module
    for (var i = 0; i <= 8; i++) {
      if (i != 6) {
        setFunc(8, i, false);
        setFunc(i, 8, false);
      }
    }
    for (var i = 0; i < 8; i++) {
      setFunc(8, size - 1 - i, false);
    }
    for (var i = 0; i < 7; i++) {
      setFunc(size - 1 - i, 8, false);
    }
    setFunc(4 * spec.version + 9, 8, true); // Mandatory dark module

    // 5. Version information (Versions 7–10)
    if (spec.version >= 7) {
      final vBits = _computeVersionBits(spec.version);
      for (var i = 0; i < 18; i++) {
        final bit = ((vBits >> i) & 1) == 1;
        final a = size - 11 + (i % 3);
        final b = i ~/ 3;
        setFunc(b, a, bit);
        setFunc(a, b, bit);
      }
    }

    // 6. Place data & ECC bits in standard 2-column upward/downward zigzag
    var bitIndex = 0;
    final totalBits = finalCodewords.length * 8;
    var upward = true;
    for (var col = size - 1; col >= 1; col -= 2) {
      if (col == 6) col = 5; // Skip vertical timing column
      for (var i = 0; i < size; i++) {
        final row = upward ? size - 1 - i : i;
        for (var dc = 0; dc < 2; dc++) {
          final c = col - dc;
          final idx = row * size + c;
          if (isFunc[idx]) continue;
          var dark = false;
          if (bitIndex < totalBits) {
            final byte = finalCodewords[bitIndex >> 3];
            dark = ((byte >> (7 - (bitIndex & 7))) & 1) == 1;
            bitIndex++;
          }
          grid[idx] = dark ? 1 : 0;
        }
      }
      upward = !upward;
    }

    // 7. Evaluate all 8 masks and choose the lowest penalty score
    var bestMask = 0;
    var bestPenalty = 1 << 30;
    List<bool>? bestModules;

    for (var mask = 0; mask < 8; mask++) {
      final candidate = List<bool>.generate(size * size, (idx) {
        final r = idx ~/ size;
        final c = idx % size;
        var dark = grid[idx] == 1;
        if (!isFunc[idx] && _maskCondition(mask, r, c)) {
          dark = !dark;
        }
        return dark;
      });
      _applyFormatBits(candidate, size, mask);
      final penalty = _evaluatePenalty(candidate, size);
      if (penalty < bestPenalty) {
        bestPenalty = penalty;
        bestMask = mask;
        bestModules = candidate;
      }
    }

    assert(bestMask >= 0 && bestModules != null);
    return QrMatrix(
      version: spec.version,
      size: size,
      modules: bestModules!,
    );
  }

  static bool _maskCondition(int mask, int r, int c) => switch (mask) {
    0 => (r + c) % 2 == 0,
    1 => r % 2 == 0,
    2 => c % 3 == 0,
    3 => (r + c) % 3 == 0,
    4 => ((r ~/ 2) + (c ~/ 3)) % 2 == 0,
    5 => ((r * c) % 2) + ((r * c) % 3) == 0,
    6 => (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
    _ => (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
  };

  /// Format info for ECC Level M (`00`) + 3-bit [mask], BCH(15,5) + XOR `0x5412`.
  static void _applyFormatBits(List<bool> modules, int size, int mask) {
    final data = (0 << 3) | (mask & 7); // Level M = 00
    var rem = data;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ (((rem >> 9) & 1) * 0x537);
    }
    final bits = ((data << 10) | rem) ^ 0x5412;

    bool bitAt(int i) => ((bits >> i) & 1) == 1;

    // Around top-left finder
    for (var i = 0; i <= 5; i++) {
      modules[8 * size + i] = bitAt(14 - i);
    }
    modules[8 * size + 7] = bitAt(8);
    modules[8 * size + 8] = bitAt(7);
    modules[7 * size + 8] = bitAt(6);
    for (var i = 0; i <= 5; i++) {
      modules[(5 - i) * size + 8] = bitAt(5 - i);
    }

    // Bottom-left & top-right copies
    for (var i = 0; i < 7; i++) {
      modules[(size - 1 - i) * size + 8] = bitAt(14 - i);
    }
    for (var i = 0; i < 8; i++) {
      modules[8 * size + (size - 8 + i)] = bitAt(7 - i);
    }
  }

  /// Version info BCH(18,6) for versions 7..40.
  static int _computeVersionBits(int version) {
    var rem = version;
    for (var i = 0; i < 12; i++) {
      rem = (rem << 1) ^ (((rem >> 11) & 1) * 0x1F25);
    }
    return (version << 12) | rem;
  }

  static int _evaluatePenalty(List<bool> m, int size) {
    var penalty = 0;

    // Rule 1: 5+ consecutive same-color modules in rows and columns
    for (var r = 0; r < size; r++) {
      var runColor = m[r * size];
      var runLen = 1;
      for (var c = 1; c < size; c++) {
        final cur = m[r * size + c];
        if (cur == runColor) {
          runLen++;
        } else {
          if (runLen >= 5) penalty += 3 + (runLen - 5);
          runColor = cur;
          runLen = 1;
        }
      }
      if (runLen >= 5) penalty += 3 + (runLen - 5);
    }
    for (var c = 0; c < size; c++) {
      var runColor = m[c];
      var runLen = 1;
      for (var r = 1; r < size; r++) {
        final cur = m[r * size + c];
        if (cur == runColor) {
          runLen++;
        } else {
          if (runLen >= 5) penalty += 3 + (runLen - 5);
          runColor = cur;
          runLen = 1;
        }
      }
      if (runLen >= 5) penalty += 3 + (runLen - 5);
    }

    // Rule 2: 2x2 same-color blocks
    for (var r = 0; r < size - 1; r++) {
      for (var c = 0; c < size - 1; c++) {
        final v = m[r * size + c];
        if (v == m[r * size + c + 1] &&
            v == m[(r + 1) * size + c] &&
            v == m[(r + 1) * size + c + 1]) {
          penalty += 3;
        }
      }
    }

    // Rule 3: Finder-like 1:1:3:1:1 patterns with 4 light modules on either side
    bool matchFinderPattern(List<bool> line, int start) {
      // 10111010000 or 00001011101
      const p1 = [true, false, true, true, true, false, true, false, false, false, false];
      const p2 = [false, false, false, false, true, false, true, true, true, false, true];
      var ok1 = true;
      var ok2 = true;
      for (var k = 0; k < 11; k++) {
        if (line[start + k] != p1[k]) ok1 = false;
        if (line[start + k] != p2[k]) ok2 = false;
        if (!ok1 && !ok2) return false;
      }
      return true;
    }

    final rowBuf = List<bool>.filled(size, false);
    final colBuf = List<bool>.filled(size, false);
    for (var i = 0; i < size; i++) {
      for (var j = 0; j < size; j++) {
        rowBuf[j] = m[i * size + j];
        colBuf[j] = m[j * size + i];
      }
      for (var j = 0; j <= size - 11; j++) {
        if (matchFinderPattern(rowBuf, j)) penalty += 40;
        if (matchFinderPattern(colBuf, j)) penalty += 40;
      }
    }

    // Rule 4: Dark/light ratio balance
    var darkCount = 0;
    for (final v in m) {
      if (v) darkCount++;
    }
    final total = size * size;
    final k = ((darkCount * 20 - total * 10).abs() + total - 1) ~/ total - 1;
    if (k > 0) penalty += k * 10;

    return penalty;
  }

  static _QrVersionSpec _selectSpec(int byteLen) {
    for (final spec in _versionSpecsM) {
      final countBits = spec.version <= 9 ? 8 : 16;
      final capacityBits = spec.totalDataCodewords * 8;
      final neededBits = 4 + countBits + byteLen * 8;
      if (neededBits <= capacityBits) return spec;
    }
    throw ArgumentError('QR payload too large ($byteLen bytes, max 213 bytes)');
  }

  static Uint8List _buildDataCodewords(List<int> payload, _QrVersionSpec spec) {
    final bits = <int>[];

    void appendBits(int value, int length) {
      for (var i = length - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    // Byte mode indicator (0100) + character count
    appendBits(0x4, 4);
    appendBits(payload.length, spec.version <= 9 ? 8 : 16);
    for (final b in payload) {
      appendBits(b, 8);
    }

    final capacityBits = spec.totalDataCodewords * 8;
    final terminatorLen = (capacityBits - bits.length).clamp(0, 4);
    appendBits(0, terminatorLen);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }

    final bytes = Uint8List(spec.totalDataCodewords);
    var outIdx = 0;
    for (var i = 0; i < bits.length; i += 8) {
      var b = 0;
      for (var j = 0; j < 8; j++) {
        b = (b << 1) | bits[i + j];
      }
      bytes[outIdx++] = b;
    }
    const padBytes = [0xEC, 0x11];
    var padToggle = 0;
    while (outIdx < bytes.length) {
      bytes[outIdx++] = padBytes[padToggle];
      padToggle ^= 1;
    }
    return bytes;
  }

  static Uint8List _interleaveAndAddEcc(
    Uint8List data,
    _QrVersionSpec spec,
  ) {
    final dataBlocks = <Uint8List>[];
    final eccBlocks = <Uint8List>[];
    final gen = _rsGeneratorPoly(spec.eccPerBlock);

    var offset = 0;
    for (var i = 0; i < spec.group1Blocks; i++) {
      final block = Uint8List.sublistView(
        data,
        offset,
        offset + spec.group1DataCodewords,
      );
      offset += spec.group1DataCodewords;
      dataBlocks.add(block);
      eccBlocks.add(_rsRemainder(block, gen));
    }
    for (var i = 0; i < spec.group2Blocks; i++) {
      final block = Uint8List.sublistView(
        data,
        offset,
        offset + spec.group2DataCodewords,
      );
      offset += spec.group2DataCodewords;
      dataBlocks.add(block);
      eccBlocks.add(_rsRemainder(block, gen));
    }

    final maxDataLen = spec.group2Blocks > 0
        ? spec.group2DataCodewords
        : spec.group1DataCodewords;
    final totalBlocks = spec.group1Blocks + spec.group2Blocks;
    final out = Uint8List(
      spec.totalDataCodewords + totalBlocks * spec.eccPerBlock,
    );
    var pos = 0;
    for (var i = 0; i < maxDataLen; i++) {
      for (final block in dataBlocks) {
        if (i < block.length) {
          out[pos++] = block[i];
        }
      }
    }
    for (var i = 0; i < spec.eccPerBlock; i++) {
      for (final ecc in eccBlocks) {
        out[pos++] = ecc[i];
      }
    }
    return out;
  }

  // GF(256) with primitive polynomial 0x11D (x^8 + x^4 + x^3 + x^2 + 1)
  static int _gfMul(int x, int y) {
    var z = 0;
    for (var i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      if (((y >> i) & 1) == 1) {
        z ^= x;
      }
    }
    return z;
  }

  static Uint8List _rsGeneratorPoly(int degree) {
    final poly = Uint8List(degree);
    poly[degree - 1] = 1;
    var root = 1;
    for (var i = 0; i < degree; i++) {
      for (var j = 0; j < degree; j++) {
        poly[j] = _gfMul(poly[j], root);
        if (j + 1 < degree) {
          poly[j] ^= poly[j + 1];
        }
      }
      root = _gfMul(root, 0x02);
    }
    return poly;
  }

  static Uint8List _rsRemainder(Uint8List data, Uint8List gen) {
    final rem = Uint8List(gen.length);
    for (final b in data) {
      final factor = b ^ rem[0];
      for (var i = 0; i < rem.length - 1; i++) {
        rem[i] = rem[i + 1];
      }
      rem[rem.length - 1] = 0;
      for (var i = 0; i < gen.length; i++) {
        rem[i] ^= _gfMul(gen[i], factor);
      }
    }
    return rem;
  }

  static const _alignmentCenters = <int, List<int>>{
    1: [],
    2: [6, 18],
    3: [6, 22],
    4: [6, 26],
    5: [6, 30],
    6: [6, 34],
    7: [6, 22, 38],
    8: [6, 24, 42],
    9: [6, 26, 46],
    10: [6, 28, 50],
  };

  /// ISO/IEC 18004 Table 9 — ECC Level M for Versions 1–10.
  static const _versionSpecsM = <_QrVersionSpec>[
    _QrVersionSpec(version: 1, totalDataCodewords: 16, eccPerBlock: 10, group1Blocks: 1, group1DataCodewords: 16),
    _QrVersionSpec(version: 2, totalDataCodewords: 28, eccPerBlock: 16, group1Blocks: 1, group1DataCodewords: 28),
    _QrVersionSpec(version: 3, totalDataCodewords: 44, eccPerBlock: 26, group1Blocks: 1, group1DataCodewords: 44),
    _QrVersionSpec(version: 4, totalDataCodewords: 64, eccPerBlock: 18, group1Blocks: 2, group1DataCodewords: 32),
    _QrVersionSpec(version: 5, totalDataCodewords: 86, eccPerBlock: 24, group1Blocks: 2, group1DataCodewords: 43),
    _QrVersionSpec(version: 6, totalDataCodewords: 108, eccPerBlock: 16, group1Blocks: 4, group1DataCodewords: 27),
    _QrVersionSpec(version: 7, totalDataCodewords: 124, eccPerBlock: 18, group1Blocks: 4, group1DataCodewords: 31),
    _QrVersionSpec(version: 8, totalDataCodewords: 154, eccPerBlock: 22, group1Blocks: 2, group1DataCodewords: 38, group2Blocks: 2, group2DataCodewords: 39),
    _QrVersionSpec(version: 9, totalDataCodewords: 182, eccPerBlock: 22, group1Blocks: 3, group1DataCodewords: 36, group2Blocks: 2, group2DataCodewords: 37),
    _QrVersionSpec(version: 10, totalDataCodewords: 216, eccPerBlock: 26, group1Blocks: 4, group1DataCodewords: 43, group2Blocks: 1, group2DataCodewords: 44),
  ];
}

class _QrVersionSpec {
  const _QrVersionSpec({
    required this.version,
    required this.totalDataCodewords,
    required this.eccPerBlock,
    required this.group1Blocks,
    required this.group1DataCodewords,
    this.group2Blocks = 0,
    this.group2DataCodewords = 0,
  });

  final int version;
  final int totalDataCodewords;
  final int eccPerBlock;
  final int group1Blocks;
  final int group1DataCodewords;
  final int group2Blocks;
  final int group2DataCodewords;
}

/// Formats standard Android/iOS Wi-Fi QR payloads (`WIFI:T:...;S:...;P:...;;`).
abstract final class WifiQrFormatter {
  static String escape(String raw) {
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (ch == r'\' || ch == ';' || ch == ',' || ch == ':' || ch == '"') {
        buf.write(r'\');
      }
      buf.write(ch);
    }
    return buf.toString();
  }

  static String authTypeFor(String encryption, {required String password}) {
    final lower = encryption.trim().toLowerCase();
    if (lower.isEmpty || lower == 'none' || lower == 'open' || password.isEmpty) {
      return 'nopass';
    }
    if (lower.contains('wep')) return 'WEP';
    // Universal WPA token works on Android & iOS for WPA / WPA2 / WPA3-SAE.
    return 'WPA';
  }

  static String buildPayload({
    required String ssid,
    required String password,
    required String encryption,
    bool hidden = false,
  }) {
    final auth = authTypeFor(encryption, password: password);
    final escapedSsid = escape(ssid);
    final buf = StringBuffer('WIFI:T:$auth;S:$escapedSsid;');
    if (auth != 'nopass') {
      buf.write('P:${escape(password)};');
    }
    if (hidden) {
      buf.write('H:true;');
    }
    buf.write(';');
    return buf.toString();
  }
}

/// Crisp high-contrast QR code renderer with 4-module quiet zone for instant scanning.
class QrCodeView extends StatelessWidget {
  const QrCodeView({
    super.key,
    required this.data,
    this.size = 216,
    this.foregroundColor = const Color(0xFF0F172A),
    this.backgroundColor = const Color(0xFFFFFFFF),
    this.quietZoneModules = 4,
  });

  final String data;
  final double size;
  final Color foregroundColor;
  final Color backgroundColor;
  final int quietZoneModules;

  _QrCodePainter _painter() => _QrCodePainter(
    matrix: QrMatrix.encode(data),
    foregroundColor: foregroundColor,
    backgroundColor: backgroundColor,
    quietZoneModules: quietZoneModules,
  );

  /// Use whole pixels per module and preserve the quiet zone in the shared image.
  Future<Uint8List> toPng() async {
    final painter = _painter();
    final side = (painter.matrix.size + 2 * quietZoneModules) * 16;
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), Size.square(side.toDouble()));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(side, side);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw Exception('Unable to encode QR image');
        return Uint8List.sublistView(data);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(size: Size.square(size), painter: _painter()),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  const _QrCodePainter({
    required this.matrix,
    required this.foregroundColor,
    required this.backgroundColor,
    required this.quietZoneModules,
  });

  final QrMatrix matrix;
  final Color foregroundColor;
  final Color backgroundColor;
  final int quietZoneModules;

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = backgroundColor;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final totalModules = matrix.size + quietZoneModules * 2;
    final modulePx = size.shortestSide / totalModules;
    final offsetX = (size.width - modulePx * totalModules) / 2;
    final offsetY = (size.height - modulePx * totalModules) / 2;

    final fgPaint = Paint()
      ..color = foregroundColor
      ..isAntiAlias = false;

    for (var r = 0; r < matrix.size; r++) {
      for (var c = 0; c < matrix.size; c++) {
        if (!matrix.isDark(r, c)) continue;
        final left = offsetX + (c + quietZoneModules) * modulePx;
        final top = offsetY + (r + quietZoneModules) * modulePx;
        // Slight +0.25px overlap prevents sub-pixel hairline gaps on HiDPI screens.
        canvas.drawRect(
          Rect.fromLTWH(left, top, modulePx + 0.25, modulePx + 0.25),
          fgPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrCodePainter oldDelegate) =>
      oldDelegate.matrix.version != matrix.version ||
      oldDelegate.matrix.size != matrix.size ||
      oldDelegate.foregroundColor != foregroundColor ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.quietZoneModules != quietZoneModules ||
      !_listEq(oldDelegate.matrix.modules, matrix.modules);

  static bool _listEq(List<bool> a, List<bool> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
