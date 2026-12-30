// Unicode normalization forms (UAX #15) for master passwords and search. Dart has no built-in
// normalizer; the tables come from the Unicode Character Database (normalization_data.g.dart)
// and the implementation is checked against Unicode's NormalizationTest.txt.
import 'normalization_data.g.dart';

String nfc(String input) => _normalize(input, compat: false, compose: true);
String nfd(String input) => _normalize(input, compat: false, compose: false);
String nfkc(String input) => _normalize(input, compat: true, compose: true);
String nfkd(String input) => _normalize(input, compat: true, compose: false);

// Hangul syllables are decomposed and composed algorithmically.
const _sBase = 0xAC00, _lBase = 0x1100, _vBase = 0x1161, _tBase = 0x11A7;
const _lCount = 19, _vCount = 21, _tCount = 28;
const _nCount = _vCount * _tCount, _sCount = _lCount * _nCount;

final class _Tables {
  _Tables() {
    for (final entry in combiningClassData.split(';')) {
      if (entry.isEmpty) continue;
      final [start, length, value] = entry.split(',').map((p) => int.parse(p, radix: 36)).toList();
      for (var i = 0; i < length; i++) {
        combiningClass[start + i] = value;
      }
    }
    for (final entry in compositionExclusionData.split(';')) {
      if (entry.isEmpty) continue;
      final [start, length] = entry.split(',').map((p) => int.parse(p, radix: 36)).toList();
      for (var i = 0; i < length; i++) {
        excluded.add(start + i);
      }
    }
    for (final entry in decompositionData.split(';')) {
      if (entry.isEmpty) continue;
      final colon = entry.indexOf(':');
      final codePoint = int.parse(entry.substring(0, colon), radix: 36);
      var mapping = entry.substring(colon + 1);
      final compat = mapping.startsWith('!');
      if (compat) mapping = mapping.substring(1);
      final targets = mapping.split(' ').map((p) => int.parse(p, radix: 36)).toList();
      if (compat) {
        compatibility[codePoint] = targets;
      } else {
        canonical[codePoint] = targets;
        if (targets.length == 2 && !excluded.contains(codePoint)) {
          compositions[_pair(targets[0], targets[1])] = codePoint;
        }
      }
    }
  }

  final combiningClass = <int, int>{};
  final excluded = <int>{};
  final canonical = <int, List<int>>{};
  final compatibility = <int, List<int>>{};
  final compositions = <int, int>{};

  static int _pair(int a, int b) => a * 0x110000 + b;
}

_Tables? _cachedTables;
_Tables get _tables => _cachedTables ??= _Tables();

int _ccc(int codePoint) => _tables.combiningClass[codePoint] ?? 0;

void _decompose(int codePoint, bool compat, List<int> out) {
  final s = codePoint - _sBase;
  if (s >= 0 && s < _sCount) {
    out.add(_lBase + s ~/ _nCount);
    out.add(_vBase + (s % _nCount) ~/ _tCount);
    final t = s % _tCount;
    if (t != 0) out.add(_tBase + t);
    return;
  }
  final mapping =
      _tables.canonical[codePoint] ?? (compat ? _tables.compatibility[codePoint] : null);
  if (mapping == null) {
    out.add(codePoint);
    return;
  }
  for (final target in mapping) {
    _decompose(target, compat, out);
  }
}

int? _compose(int first, int second) {
  // Hangul LV and LV + T.
  final l = first - _lBase;
  if (l >= 0 && l < _lCount) {
    final v = second - _vBase;
    if (v >= 0 && v < _vCount) return _sBase + (l * _vCount + v) * _tCount;
  }
  final s = first - _sBase;
  if (s >= 0 && s < _sCount && s % _tCount == 0) {
    final t = second - _tBase;
    if (t > 0 && t < _tCount) return first + t;
  }
  return _tables.compositions[_Tables._pair(first, second)];
}

String _normalize(String input, {required bool compat, required bool compose}) {
  // Fast path: ASCII is invariant under every normalization form.
  if (input.codeUnits.every((unit) => unit < 0x80)) return input;

  final decomposed = <int>[];
  for (final rune in input.runes) {
    _decompose(rune, compat, decomposed);
  }

  // Canonical ordering: stable sort of every run of non-starters by combining class.
  for (var i = 0; i < decomposed.length; i++) {
    if (_ccc(decomposed[i]) == 0) continue;
    var end = i;
    while (end + 1 < decomposed.length && _ccc(decomposed[end + 1]) != 0) {
      end++;
    }
    if (end > i) {
      final run = decomposed.sublist(i, end + 1);
      _stableSortByClass(run);
      decomposed.setRange(i, end + 1, run);
    }
    i = end;
  }

  if (!compose) return String.fromCharCodes(decomposed);

  // Canonical composition.
  final result = <int>[];
  var starterIndex = -1;
  var lastClass = -1;
  for (final codePoint in decomposed) {
    final cc = _ccc(codePoint);
    if (starterIndex >= 0) {
      final blocked = lastClass != -1 && (lastClass == 0 || lastClass >= cc);
      // A character directly after the starter is never blocked.
      final adjacent = result.length - 1 == starterIndex;
      if (adjacent || !blocked) {
        final composite = _compose(result[starterIndex], codePoint);
        if (composite != null && (adjacent || lastClass < cc)) {
          result[starterIndex] = composite;
          continue;
        }
      }
    }
    if (cc == 0) {
      starterIndex = result.length;
      lastClass = -1;
    } else {
      lastClass = cc;
    }
    result.add(codePoint);
  }
  return String.fromCharCodes(result);
}

void _stableSortByClass(List<int> run) {
  // Insertion sort: runs are short and it is stable.
  for (var i = 1; i < run.length; i++) {
    final value = run[i];
    final cc = _ccc(value);
    var j = i - 1;
    while (j >= 0 && _ccc(run[j]) > cc) {
      run[j + 1] = run[j];
      j--;
    }
    run[j + 1] = value;
  }
}
