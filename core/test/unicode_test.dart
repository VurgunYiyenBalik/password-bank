import 'dart:convert';
import 'dart:io';

import 'package:password_bank_core/src/unicode/normalization.dart';
import 'package:password_bank_core/src/unicode/normalization_data.g.dart';
import 'package:test/test.dart';

String _decode(String field) => String.fromCharCodes(
  field.trim().split(' ').where((p) => p.isNotEmpty).map((p) => int.parse(p, radix: 16)),
);

void main() {
  test('passes Unicode $unicodeVersion NormalizationTest.txt', () {
    final bytes = File('test/data/NormalizationTest-$unicodeVersion.txt.gz').readAsBytesSync();
    final lines = const LineSplitter().convert(utf8.decode(gzip.decode(bytes)));
    final listed = <int>{};
    var part = '';
    var checked = 0;
    final failures = <String>[];
    for (final line in lines) {
      if (line.startsWith('@')) {
        part = line.split(' ').first;
        continue;
      }
      final content = line.split('#').first;
      if (content.trim().isEmpty) continue;
      final c = content.split(';').take(5).map(_decode).toList();
      if (part == '@Part1') listed.add(c[0].runes.single);
      void expectEqual(String actual, String expected, String what) {
        if (actual != expected && failures.length < 20) failures.add('$what: $line');
      }

      for (final i in [0, 1, 2]) {
        expectEqual(nfc(c[i]), c[1], 'NFC(c${i + 1})');
        expectEqual(nfd(c[i]), c[2], 'NFD(c${i + 1})');
      }
      for (final i in [3, 4]) {
        expectEqual(nfc(c[i]), c[3], 'NFC(c${i + 1})');
        expectEqual(nfd(c[i]), c[4], 'NFD(c${i + 1})');
      }
      for (final i in [0, 1, 2, 3, 4]) {
        expectEqual(nfkc(c[i]), c[3], 'NFKC(c${i + 1})');
        expectEqual(nfkd(c[i]), c[4], 'NFKD(c${i + 1})');
      }
      checked++;
    }
    expect(failures, isEmpty);
    expect(checked, greaterThan(15000));

    // Part 1 lists every character that changes; all others are left alone by every form.
    final others = <String>[];
    for (var cp = 0; cp <= 0x10FFFF; cp++) {
      if (listed.contains(cp) || (cp >= 0xD800 && cp <= 0xDFFF)) continue;
      final s = String.fromCharCode(cp);
      if (nfc(s) != s || nfd(s) != s || nfkc(s) != s || nfkd(s) != s) {
        others.add(cp.toRadixString(16));
        if (others.length > 20) break;
      }
    }
    expect(others, isEmpty);
  });

  test('normalizes typical Turkish input', () {
    // "ş" typed as s + combining cedilla, "İ" as I + combining dot above.
    expect(nfkc('şifre'), 'şifre');
    expect(nfkc('İstanbul'), 'İstanbul');
    expect(nfkc('ﬁ'), 'fi');
    expect(nfd('ğ'), 'ğ');
    expect(nfkc('plain ascii'), 'plain ascii');
  });
}
