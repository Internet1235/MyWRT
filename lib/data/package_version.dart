import 'models.dart';

/// Compare the installed manager's version syntax, not SemVer. Invalid or
/// unknown syntax is deliberately unordered (never advertise it as an update).
///
/// APK uses significant leading zeros, prerelease/patch suffixes and -r
/// revisions. OPKG uses epoch, upstream version and last-dash revision, with
/// numerical fields compared as integers and '~' before even the empty field.
int? comparePackageVersions(PackageBackend backend, String left, String right) {
  if (left.isEmpty || right.isEmpty) return null;
  if (left == right) return 0;
  switch (backend) {
    case PackageBackend.apk:
      return _compareApk(left, right);
    case PackageBackend.opkg:
      return _compareOpkg(left, right);
    case PackageBackend.unknown:
      return null;
  }
}

final _apkParts = RegExp(
  r'^(\d+(?:\.\d+)*)([a-z]?)(?:((?:_(?:alpha|beta|pre|rc|cvs|svn|git|hg|p)\d*)+))?(?:~([0-9a-fA-F]+))?(?:-r(\d+))?$',
);
final _apkSuffix = RegExp(r'_(alpha|beta|pre|rc|cvs|svn|git|hg|p)(\d*)');
const _suffixRank = {
  'alpha': 0,
  'beta': 1,
  'pre': 2,
  'rc': 3,
  'cvs': 5,
  'svn': 6,
  'git': 7,
  'hg': 8,
  'p': 9,
};

List<({int kind, String value})>? _apkTokens(String v) {
  final m = _apkParts.firstMatch(v);
  if (m == null || m.end != v.length) return null;
  final digits = m[1]!.split('.');
  return [
    (kind: 0, value: digits.first),
    for (final digit in digits.skip(1)) (kind: 1, value: digit),
    if (m[2]!.isNotEmpty) (kind: 2, value: m[2]!),
    for (final suffix in _apkSuffix.allMatches(m[3] ?? '')) ...[
      (kind: 3, value: suffix[1]!),
      if (suffix[2]!.isNotEmpty) (kind: 4, value: suffix[2]!),
    ],
    if (m[4] != null) (kind: 5, value: m[4]!),
    if (m[5] != null) (kind: 6, value: m[5]!),
    (kind: 7, value: ''),
  ];
}

int _numberCompare(String a, String b) =>
    BigInt.parse(a).compareTo(BigInt.parse(b));

int? _compareApk(String a, String b) {
  final at = _apkTokens(a), bt = _apkTokens(b);
  if (at == null || bt == null) return null;
  for (var i = 0; i < at.length && i < bt.length; i++) {
    final x = at[i], y = bt[i];
    if (x.kind != y.kind) {
      if (x.kind == 3 && _suffixRank[x.value]! < 4) return -1;
      if (y.kind == 3 && _suffixRank[y.value]! < 4) return 1;
      return y.kind.compareTo(x.kind);
    }
    final int cmp;
    switch (x.kind) {
      case 0:
      case 4:
      case 6:
        cmp = _numberCompare(x.value, y.value);
      case 1:
        cmp = x.value.startsWith('0') || y.value.startsWith('0')
            ? x.value.compareTo(y.value)
            : _numberCompare(x.value, y.value);
      case 3:
        cmp = _suffixRank[x.value]!.compareTo(_suffixRank[y.value]!);
      default:
        cmp = x.value.compareTo(y.value);
    }
    if (cmp != 0) return cmp;
  }
  return 0;
}

final _opkgParts = RegExp(r'^(?:(\d+):)?([0-9A-Za-z.+~\-]+)$');
({BigInt epoch, String upstream, String revision})? _opkgVersion(String v) {
  final m = _opkgParts.firstMatch(v);
  if (m == null || m.end != v.length) return null;
  final base = m[2]!;
  final separator = base.lastIndexOf('-');
  return (
    epoch: BigInt.parse(m[1] ?? '0'),
    upstream: separator > 0 ? base.substring(0, separator) : base,
    revision: separator > 0 ? base.substring(separator + 1) : '',
  );
}

bool _digit(int c) => c >= 48 && c <= 57;
bool _letter(int c) => (c >= 65 && c <= 90) || (c >= 97 && c <= 122);
int _opkgOrder(int c) {
  if (c == 126) return -1;
  if (c == 0 || _digit(c)) return 0;
  if (_letter(c)) return c;
  return c + 256;
}

int _opkgComponent(String a, String b) {
  var ai = 0, bi = 0;
  int nextA() => ai < a.length ? a.codeUnitAt(ai) : 0;
  int nextB() => bi < b.length ? b.codeUnitAt(bi) : 0;
  while (ai < a.length || bi < b.length) {
    while ((nextA() != 0 && !_digit(nextA())) ||
        (nextB() != 0 && !_digit(nextB()))) {
      final cmp = _opkgOrder(nextA()).compareTo(_opkgOrder(nextB()));
      if (cmp != 0) return cmp;
      if (ai < a.length) ai++;
      if (bi < b.length) bi++;
    }
    final aStart = ai, bStart = bi;
    while (_digit(nextA())) {
      ai++;
    }
    while (_digit(nextB())) {
      bi++;
    }
    final cmp = _numberCompare(
      ai == aStart ? '0' : a.substring(aStart, ai),
      bi == bStart ? '0' : b.substring(bStart, bi),
    );
    if (cmp != 0) return cmp;
  }
  return 0;
}

int? _compareOpkg(String a, String b) {
  final av = _opkgVersion(a), bv = _opkgVersion(b);
  if (av == null || bv == null) return null;
  final epoch = av.epoch.compareTo(bv.epoch);
  if (epoch != 0) return epoch;
  final upstream = _opkgComponent(av.upstream, bv.upstream);
  return upstream != 0 ? upstream : _opkgComponent(av.revision, bv.revision);
}
