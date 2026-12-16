import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Pure-Dart RFC 6234 SHA-256 digest (hex lowercase) with zero extra package
/// dependencies, used for TOFU HTTPS certificate and SSH host-key pinning.
String sha256Hex(List<int> input) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  int h0 = 0x6a09e667;
  int h1 = 0xbb67ae85;
  int h2 = 0x3c6ef372;
  int h3 = 0xa54ff53a;
  int h4 = 0x510e527f;
  int h5 = 0x9b05688c;
  int h6 = 0x1f83d9ab;
  int h7 = 0x5be0cd19;

  int rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  final bitLen = input.length * 8;
  final padZeroLen = (55 - (input.length % 64) + 64) % 64;
  final totalLen = input.length + 1 + padZeroLen + 8;
  final data = Uint8List(totalLen);
  data.setRange(0, input.length, input);
  data[input.length] = 0x80;
  final bd = ByteData.sublistView(data);
  bd.setUint32(totalLen - 8, (bitLen ~/ 0x100000000) & 0xffffffff, Endian.big);
  bd.setUint32(totalLen - 4, bitLen & 0xffffffff, Endian.big);

  final w = Uint32List(64);
  for (int offset = 0; offset < totalLen; offset += 64) {
    for (int i = 0; i < 16; i++) {
      w[i] = bd.getUint32(offset + i * 4, Endian.big);
    }
    for (int i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }

    int a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (int i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }

  final words = [h0, h1, h2, h3, h4, h5, h6, h7];
  final sb = StringBuffer();
  for (final word in words) {
    sb.write(word.toRadixString(16).padLeft(8, '0'));
  }
  return sb.toString();
}

String certSha256Hex(X509Certificate cert) => sha256Hex(cert.der);

String sshHostKeyFingerprintHex(String type, Uint8List fingerprintBytes) {
  final typeBytes = utf8.encode(type);
  final combined = Uint8List(typeBytes.length + 1 + fingerprintBytes.length);
  combined.setRange(0, typeBytes.length, typeBytes);
  combined[typeBytes.length] = 0x3a; // ':'
  combined.setRange(typeBytes.length + 1, combined.length, fingerprintBytes);
  return sha256Hex(combined);
}

/// Trust-On-First-Use (TOFU) verifier for self-signed router TLS certificates.
/// - If a pinned SHA-256 fingerprint exists, only an exact match is accepted.
/// - On first connection (empty pin) for an explicit expected host, pins and
///   accepts the certificate so self-signed OpenWrt routers work securely while
///   subsequent MITM / certificate swaps are rejected.
class TofuTlsPolicy {
  TofuTlsPolicy({
    String pinnedSha256 = '',
    this.expectedHost,
    this.onPinFingerprint,
  }) : _pinnedSha256 = pinnedSha256.trim().toLowerCase();

  String _pinnedSha256;
  final String? expectedHost;
  final void Function(String sha256)? onPinFingerprint;
  String? lastMismatchSha256;

  String get pinnedSha256 => _pinnedSha256;

  void updatePin(String sha256) {
    _pinnedSha256 = sha256.trim().toLowerCase();
    lastMismatchSha256 = null;
  }

  bool verifyFingerprint(String fp, {String? host}) {
    final normalized = fp.trim().toLowerCase();
    if (host != null &&
        expectedHost != null &&
        expectedHost!.isNotEmpty &&
        host.toLowerCase() != expectedHost!.toLowerCase()) {
      lastMismatchSha256 = normalized;
      return false;
    }
    if (_pinnedSha256.isNotEmpty) {
      if (normalized == _pinnedSha256) {
        lastMismatchSha256 = null;
        return true;
      }
      lastMismatchSha256 = normalized;
      return false;
    }
    _pinnedSha256 = normalized;
    lastMismatchSha256 = null;
    onPinFingerprint?.call(normalized);
    return true;
  }

  bool verifyBadCertificate(X509Certificate cert, String host, int port) =>
      verifyFingerprint(certSha256Hex(cert), host: host);
}

/// Non-cryptographic RFC 1321 MD5 hex digest (lowercase), zero dependencies.
/// Used strictly to match `immortalwrt/homeproxy`'s subscription `grouphash`
/// (`md5(url)` without fragment) for grouping subscription nodes.
String md5Hex(List<int> input) {
  const s = <int>[
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];
  const k = <int>[
    0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
    0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
    0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
    0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
    0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
    0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
    0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
    0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
    0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
    0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
    0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
    0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
    0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
    0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
    0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
    0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
  ];

  int rotl(int x, int n) =>
      ((x << n) & 0xffffffff) | ((x & 0xffffffff) >>> (32 - n));

  int a0 = 0x67452301;
  int b0 = 0xefcdab89;
  int c0 = 0x98badcfe;
  int d0 = 0x10325476;

  final bitLen = input.length * 8;
  final padZeroLen = (55 - (input.length % 64) + 64) % 64;
  final totalLen = input.length + 1 + padZeroLen + 8;
  final data = Uint8List(totalLen);
  data.setRange(0, input.length, input);
  data[input.length] = 0x80;
  final bd = ByteData.sublistView(data);
  bd.setUint32(totalLen - 8, bitLen & 0xffffffff, Endian.little);
  bd.setUint32(totalLen - 4, (bitLen ~/ 0x100000000) & 0xffffffff, Endian.little);

  final m = Uint32List(16);
  for (int offset = 0; offset < totalLen; offset += 64) {
    for (int i = 0; i < 16; i++) {
      m[i] = bd.getUint32(offset + i * 4, Endian.little);
    }
    int a = a0, b = b0, c = c0, d = d0;
    for (int i = 0; i < 64; i++) {
      int f;
      int g;
      if (i < 16) {
        f = (b & c) | ((~b & 0xffffffff) & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | ((~d & 0xffffffff) & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | (~d & 0xffffffff));
        g = (7 * i) % 16;
      }
      f = (f + a + k[i] + m[g]) & 0xffffffff;
      a = d;
      d = c;
      c = b;
      b = (b + rotl(f, s[i])) & 0xffffffff;
    }
    a0 = (a0 + a) & 0xffffffff;
    b0 = (b0 + b) & 0xffffffff;
    c0 = (c0 + c) & 0xffffffff;
    d0 = (d0 + d) & 0xffffffff;
  }

  final out = Uint8List(16);
  final outBd = ByteData.sublistView(out);
  outBd
    ..setUint32(0, a0, Endian.little)
    ..setUint32(4, b0, Endian.little)
    ..setUint32(8, c0, Endian.little)
    ..setUint32(12, d0, Endian.little);
  final sb = StringBuffer();
  for (final byte in out) {
    sb.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}
