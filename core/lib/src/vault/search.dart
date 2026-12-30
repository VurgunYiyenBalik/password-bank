import '../unicode/normalization.dart';
import 'item.dart';

final _whitespace = RegExp(r'\s+');

bool _isCombiningMark(int codePoint) =>
    (codePoint >= 0x0300 && codePoint <= 0x036F) ||
    (codePoint >= 0x1AB0 && codePoint <= 0x1AFF) ||
    (codePoint >= 0x1DC0 && codePoint <= 0x1DFF) ||
    (codePoint >= 0x20D0 && codePoint <= 0x20FF) ||
    (codePoint >= 0xFE20 && codePoint <= 0xFE2F);

/// Case- and accent-insensitive form that treats Turkish İ/I/ı and ş/ğ/ü/ö/ç as their ASCII
/// counterparts, so "sifre" finds "Şifre" and "istanbul" finds "İSTANBUL".
String normalizeForSearch(String value) {
  final lowered = value
      .replaceAll('İ', 'i')
      .replaceAll('I', 'i')
      .toLowerCase()
      .replaceAll('ı', 'i');
  return String.fromCharCodes(nfkd(lowered).runes.where((rune) => !_isCombiningMark(rune)));
}

bool itemMatchesQuery(VaultItem item, String query) {
  final terms = normalizeForSearch(query).split(_whitespace).where((term) => term.isNotEmpty);
  if (terms.isEmpty) return true;
  final haystack = normalizeForSearch(item.data.searchableText);
  return terms.every(haystack.contains);
}

List<VaultItem> searchItems(Iterable<VaultItem> items, String query) =>
    items.where((item) => itemMatchesQuery(item, query)).toList();

// Turkish alphabet order: a b c ç d e f g ğ h ı i j k l m n o ö p r s ş t u ü v y z.
const _turkishAfter = {'ç': 'c', 'ğ': 'g', 'ı': 'h', 'ö': 'o', 'ş': 's', 'ü': 'u'};

/// A sort key for titles: case-insensitive; in Turkish ç/ğ/ı/ö/ş/ü come right after c/g/h/o/s/u
/// (ı before i), elsewhere accented letters sort with their base letter.
String collationKey(String value, String languageCode) {
  final turkish = languageCode == 'tr';
  final lowered = turkish
      ? value.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase()
      : value.toLowerCase();
  final out = StringBuffer();
  for (final rune in nfc(lowered).runes) {
    final char = String.fromCharCode(rune);
    final base = turkish ? _turkishAfter[char] : null;
    if (base != null) {
      // Sorts after every word continuing with the base letter: "c\u{10FFFF}" > "cz".
      out
        ..write(base)
        ..writeCharCode(0xFFFF);
      continue;
    }
    for (final part in nfkd(char).runes) {
      if (!_isCombiningMark(part)) out.writeCharCode(part);
    }
  }
  return out.toString();
}

/// Favorites first, then alphabetical by title.
List<VaultItem> sortItems(Iterable<VaultItem> items, String languageCode) {
  final keyed = [for (final item in items) (collationKey(item.data.title, languageCode), item)];
  keyed.sort((a, b) {
    if (a.$2.data.favorite != b.$2.data.favorite) return a.$2.data.favorite ? -1 : 1;
    final byKey = a.$1.compareTo(b.$1);
    return byKey != 0 ? byKey : a.$2.data.title.compareTo(b.$2.data.title);
  });
  return [for (final (_, item) in keyed) item];
}

List<VaultItem> activeItems(Iterable<VaultItem> items) =>
    items.where((item) => !item.isTrashed).toList();

/// Recycle bin, most recently deleted first.
List<VaultItem> trashedItems(Iterable<VaultItem> items) =>
    items.where((item) => item.isTrashed).toList()
      ..sort((a, b) => b.deletedAt!.compareTo(a.deletedAt!));
