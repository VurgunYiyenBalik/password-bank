import 'dart:math' as math;

import '../../unicode/normalization.dart';
import 'zxcvbn.dart';

enum StrengthWarning {
  tooShort,
  common,
  dictionaryWord,
  repeated,
  sequence,
  date,
  containsPersonalInfo,
}

final class StrengthResult {
  const StrengthResult(this.score, this.entropyBits, this.warnings);

  /// 0 (very weak) … 4 (very strong).
  final int score;

  /// Estimated guessing entropy in bits (log2 of the guesses an attacker needs).
  final int entropyBits;
  final List<StrengthWarning> warnings;
}

/// Turkish names, places, teams and words at the top of attackers' word lists (ASCII-folded;
/// passwords are checked both as typed and folded).
const _turkishWords = [
  // first names
  'mehmet', 'mustafa', 'ahmet', 'ali', 'huseyin', 'hasan', 'ibrahim', 'ismail', 'osman', 'yusuf',
  'murat', 'omer', 'ramazan', 'halil', 'suleyman', 'abdullah', 'mahmut', 'recep', 'salih', 'fatih',
  'kadir', 'emre', 'hakan', 'adem', 'kemal', 'yasar', 'bekir', 'musa', 'metin', 'orhan', 'serkan',
  'burak', 'volkan', 'engin', 'can', 'cem', 'deniz', 'baris', 'onur', 'umut', 'tolga', 'selim',
  'furkan', 'enes', 'eren', 'berk', 'kaan', 'arda', 'efe', 'yigit', 'emir', 'mert', 'alper',
  'fatma', 'ayse', 'emine', 'hatice', 'zeynep', 'elif', 'meryem', 'sultan', 'hacer', 'hanife',
  'merve', 'esra', 'ozlem', 'yasemin', 'derya', 'ebru', 'gamze', 'sibel', 'aysel', 'tugba',
  'busra', 'buse', 'ecrin', 'defne', 'asya', 'nisa', 'irem', 'selin', 'melis', 'ceren', 'dilara',
  'ozge',
  // surnames
  'yilmaz', 'kaya', 'demir', 'sahin', 'celik', 'yildiz', 'yildirim', 'ozturk', 'aydin', 'ozdemir',
  'arslan', 'dogan', 'kilic', 'aslan', 'cetin', 'kara', 'koc', 'kurt', 'ozkan', 'simsek',
  // cities and places
  'istanbul', 'ankara', 'izmir', 'bursa', 'antalya', 'adana', 'konya', 'gaziantep', 'sanliurfa',
  'kocaeli', 'mersin', 'diyarbakir', 'hatay', 'manisa', 'kayseri', 'samsun', 'balikesir',
  'eskisehir', 'trabzon', 'erzurum', 'malatya', 'sakarya', 'denizli', 'kahramanmaras', 'van',
  'tekirdag', 'mugla', 'ordu', 'rize', 'sivas', 'bodrum', 'kadikoy', 'besiktas', 'uskudar',
  'turkiye', 'turkey',
  // football and culture
  'galatasaray', 'fenerbahce', 'trabzonspor', 'bursaspor', 'goztepe', 'cimbom', 'kartal',
  'kanarya', 'ataturk', 'mustafakemal',
  // common words and phrases
  'sifre', 'parola', 'sifrem', 'parolam', 'gizli', 'anahtar', 'giris', 'kullanici', 'yonetici',
  'askim', 'canim', 'sevgilim', 'seviyorum', 'seniseviyorum', 'hayat', 'hayatim', 'annem', 'babam',
  'kardesim', 'allah', 'bismillah', 'mashallah', 'insallah', 'merhaba', 'selam', 'gunaydin',
  'bilgisayar', 'telefon', 'internet', 'okul', 'universite', 'ogrenci', 'ogretmen', 'dostum',
  'kanka', 'guzel', 'mutluluk', 'ozgurluk', 'bayrak', 'vatan', 'millet', 'asker', 'polis',
  'doktor', 'kedi', 'kopek', 'gunes', 'ruzgar', 'bahar', 'yaz', 'kis', 'sonbahar', 'ilkbahar',
  'passwordbank', 'sifrebankasi',
];

const _turkishFold = {
  'ı': 'i',
  'İ': 'i',
  'ş': 's',
  'Ş': 's',
  'ğ': 'g',
  'Ğ': 'g',
  'ü': 'u',
  'Ü': 'u',
  'ö': 'o',
  'Ö': 'o',
  'ç': 'c',
  'Ç': 'c',
};

String _foldTurkish(String value) =>
    value.split('').map((char) => _turkishFold[char] ?? char).join();

var _turkishLoaded = false;

StrengthWarning? _warningFor(Match match) => switch (match.pattern) {
  'dictionary' when match.dictionaryName == 'userInputs' => StrengthWarning.containsPersonalInfo,
  'dictionary' when match.dictionaryName == 'passwords' => StrengthWarning.common,
  'dictionary' => StrengthWarning.dictionaryWord,
  'repeat' => StrengthWarning.repeated,
  'sequence' || 'spatial' => StrengthWarning.sequence,
  'date' || 'regex' => StrengthWarning.date,
  _ => null,
};

final _personalSeparators = RegExp(r'[@.\s_+-]+');

List<String> _personalTokens(List<String> inputs) {
  final tokens = <String>{};
  for (final input in inputs) {
    final folded = _foldTurkish(input.toLowerCase());
    tokens
      ..add(folded)
      ..addAll(folded.split(_personalSeparators));
  }
  return tokens.where((token) => token.length >= 3).toList();
}

/// Estimates how many guesses an attacker needs (common passwords, words and names including
/// Turkish ones, keyboard walks, repeats, sequences, dates, l33t, the user's own details).
///
/// zxcvbn's own scale assumes online attacks. A vault file can be attacked offline, so this
/// scale is stricter: score 4 needs about 2^45 guesses.
StrengthResult estimatePasswordStrength(String password, {List<String> personalInputs = const []}) {
  final normalized = nfkc(password);
  final length = normalized.runes.length;
  if (length == 0) return const StrengthResult(0, 0, [StrengthWarning.tooShort]);
  if (!_turkishLoaded) {
    addDictionary('turkish', _turkishWords);
    _turkishLoaded = true;
  }
  final inputs = _personalTokens(personalInputs);
  // The attacker gets to pick the easiest reading.
  final candidates = {normalized, _foldTurkish(normalized)};
  Estimate? weakest;
  for (final candidate in candidates) {
    final estimate = estimateGuesses(
      candidate.length > 256 ? candidate.substring(0, 256) : candidate,
      userInputs: inputs,
    );
    if (weakest == null || estimate.guesses < weakest.guesses) weakest = estimate;
  }
  final entropyBits = (math.log(weakest!.guesses) / math.ln2).round();
  var score = entropyBits < 20
      ? 0
      : entropyBits < 30
      ? 1
      : entropyBits < 38
      ? 2
      : entropyBits < 45
      ? 3
      : 4;
  final warnings = <StrengthWarning>{};
  if (length < 12) {
    warnings.add(StrengthWarning.tooShort);
    score = math.min(score, length < 8 ? 1 : 2);
  }
  if (score < 4) {
    for (final match in weakest.sequence) {
      final warning = _warningFor(match);
      if (warning != null) warnings.add(warning);
    }
  }
  return StrengthResult(score, entropyBits, warnings.toList());
}
