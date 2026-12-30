// Password guess estimation after zxcvbn (Dan Wheeler / Dropbox, and zxcvbn-ts; MIT, see
// LICENSE-zxcvbn-ts.txt): find every pattern an attacker would try (dictionary words, also
// reversed and in l33t, keyboard walks, repeats, sequences, years, dates), then pick the
// sequence of patterns that is cheapest to guess.
import 'dart:convert';
import 'dart:math' as math;

import 'data.g.dart';

const _bruteforceCardinality = 10.0;
const _minGuessesBeforeGrowingSequence = 10000.0;
const _minSubmatchGuessesSingleChar = 10.0;
const _minSubmatchGuessesMultiChar = 50.0;
const _minYearSpace = 20;
const _dateMinYear = 1000;
const _dateMaxYear = 2050;
const _maxSequenceDelta = 5;
const _maxL33tSubstitutions = 64;

final int _referenceYear = DateTime.now().year;

final class Match {
  Match(this.pattern, this.i, this.j, this.token);

  final String pattern;
  final int i;
  final int j;
  final String token;
  double? guesses;

  // dictionary
  String matchedWord = '';
  int rank = 0;
  String dictionaryName = '';
  bool reversed = false;
  bool l33t = false;
  Map<String, String> substitutions = const {};

  // spatial
  String graph = '';
  int turns = 0;
  int shiftedCount = 0;

  // repeat
  String baseToken = '';
  double baseGuesses = 0;
  int repeatCount = 0;

  // sequence
  bool ascending = true;

  // date / regex
  int year = 0;
  bool hasSeparator = false;
}

final class Estimate {
  const Estimate(this.guesses, this.sequence);
  final double guesses;
  final List<Match> sequence;
  double get guessesLog10 => math.log(guesses) / math.ln10;
}

// ---- data ---------------------------------------------------------------------------------

final class _Graph {
  _Graph(this.name, Map<String, Object?> raw)
    : keypad = name.startsWith('keypad'),
      neighbours = {
        for (final entry in raw.entries)
          entry.key: [for (final value in entry.value as List) value as String?],
      } {
    var total = 0;
    for (final list in neighbours.values) {
      total += list.where((value) => value != null).length;
    }
    averageDegree = total / neighbours.length;
    for (final list in neighbours.values) {
      for (final value in list) {
        if (value != null && value.length > 1) shifted.add(value[1]);
      }
    }
  }

  final String name;
  final bool keypad;
  final Map<String, List<String?>> neighbours;
  final shifted = <String>{};
  late final double averageDegree;
}

final class _Data {
  _Data() {
    final graphs = jsonDecode(adjacencyGraphsJson) as Map<String, Object?>;
    this.graphs = [
      for (final entry in graphs.entries) _Graph(entry.key, entry.value as Map<String, Object?>),
    ];
    dictionaries['passwords'] = _ranked(passwordsCommon.split('\n'));
    dictionaries['diceware'] = _ranked(dicewareCommon.split('\n'));
  }

  late final List<_Graph> graphs;
  final dictionaries = <String, Map<String, int>>{};

  static Map<String, int> _ranked(Iterable<String> words) {
    final out = <String, int>{};
    var rank = 1;
    for (final word in words) {
      out.putIfAbsent(word.toLowerCase(), () => rank);
      rank++;
    }
    return out;
  }
}

_Data? _cached;
_Data get _data => _cached ??= _Data();

/// Adds a dictionary (most common first), e.g. regional names and words.
void addDictionary(String name, Iterable<String> words) =>
    _data.dictionaries[name] = _Data._ranked(words);

const _l33tTable = {
  'a': ['4', '@'],
  'b': ['8'],
  'c': ['(', '{', '[', '<'],
  'e': ['3'],
  'g': ['6', '9'],
  'i': ['1', '!', '|'],
  'l': ['1', '|', '7'],
  'o': ['0'],
  's': [r'$', '5'],
  't': ['+', '7'],
  'x': ['%'],
  'z': ['2'],
};

// ---- matching -------------------------------------------------------------------------------

List<Match> omnimatch(String password, Map<String, Map<String, int>> dictionaries) {
  final matches = <Match>[
    ..._dictionaryMatch(password, dictionaries),
    ..._reverseDictionaryMatch(password, dictionaries),
    ..._l33tMatch(password, dictionaries),
    ..._spatialMatch(password),
    ..._repeatMatch(password, dictionaries),
    ..._sequenceMatch(password),
    ..._regexMatch(password),
    ..._dateMatch(password),
  ];
  matches.sort((a, b) => a.i != b.i ? a.i - b.i : a.j - b.j);
  return matches;
}

List<Match> _dictionaryMatch(String password, Map<String, Map<String, int>> dictionaries) {
  final lower = password.toLowerCase();
  final matches = <Match>[];
  final n = password.length;
  for (final MapEntry(key: name, value: words) in dictionaries.entries) {
    for (var i = 0; i < n; i++) {
      for (var j = i; j < n && j - i < 40; j++) {
        final word = lower.substring(i, j + 1);
        final rank = words[word];
        if (rank == null) continue;
        matches.add(
          Match('dictionary', i, j, password.substring(i, j + 1))
            ..matchedWord = word
            ..rank = rank
            ..dictionaryName = name,
        );
      }
    }
  }
  return matches;
}

List<Match> _reverseDictionaryMatch(String password, Map<String, Map<String, int>> dictionaries) {
  final reversed = String.fromCharCodes(password.codeUnits.reversed);
  final n = password.length;
  return [
    for (final match in _dictionaryMatch(reversed, dictionaries))
      Match(
          'dictionary',
          n - 1 - match.j,
          n - 1 - match.i,
          String.fromCharCodes(match.token.codeUnits.reversed),
        )
        ..matchedWord = match.matchedWord
        ..rank = match.rank
        ..dictionaryName = match.dictionaryName
        ..reversed = true,
  ];
}

/// Every way to read the l33t characters in [password] as letters (capped).
List<Map<String, String>> _l33tSubstitutions(String password) {
  final present = password.split('').toSet();
  // l33t character → letters it may stand for.
  final candidates = <String, List<String>>{};
  for (final MapEntry(key: letter, value: subs) in _l33tTable.entries) {
    for (final sub in subs) {
      if (present.contains(sub)) (candidates[sub] ??= []).add(letter);
    }
  }
  var results = <Map<String, String>>[{}];
  for (final MapEntry(key: sub, value: letters) in candidates.entries) {
    final next = <Map<String, String>>[];
    for (final partial in results) {
      for (final letter in letters) {
        next.add({...partial, sub: letter});
        if (next.length >= _maxL33tSubstitutions) break;
      }
      if (next.length >= _maxL33tSubstitutions) break;
    }
    results = next;
  }
  return results.where((sub) => sub.isNotEmpty).toList();
}

List<Match> _l33tMatch(String password, Map<String, Map<String, int>> dictionaries) {
  final matches = <Match>[];
  final seen = <String>{};
  for (final sub in _l33tSubstitutions(password)) {
    final translated = password.split('').map((char) => sub[char] ?? char).join();
    for (final match in _dictionaryMatch(translated, dictionaries)) {
      final token = password.substring(match.i, match.j + 1);
      // Only interesting if a substituted character takes part; single characters are noise.
      if (token.toLowerCase() == match.matchedWord || token.length <= 1) continue;
      final used = {
        for (final MapEntry(:key, :value) in sub.entries)
          if (token.contains(key)) key: value,
      };
      if (used.isEmpty ||
          !seen.add('${match.i}:${match.j}:${match.dictionaryName}:${match.matchedWord}')) {
        continue;
      }
      matches.add(
        Match('dictionary', match.i, match.j, token)
          ..matchedWord = match.matchedWord
          ..rank = match.rank
          ..dictionaryName = match.dictionaryName
          ..l33t = true
          ..substitutions = used,
      );
    }
  }
  return matches;
}

List<Match> _spatialMatch(String password) {
  final matches = <Match>[];
  for (final graph in _data.graphs) {
    var i = 0;
    while (i < password.length - 1) {
      var j = i + 1;
      int? lastDirection;
      var turns = 0;
      var shiftedCount = !graph.keypad && graph.shifted.contains(password[i]) ? 1 : 0;
      while (true) {
        final previous = password[j - 1];
        final adjacents = graph.neighbours[previous] ?? const <String?>[];
        var found = false;
        if (j < password.length) {
          final current = password[j];
          for (var direction = 0; direction < adjacents.length; direction++) {
            final adjacent = adjacents[direction];
            if (adjacent == null || !adjacent.contains(current)) continue;
            found = true;
            if (adjacent.indexOf(current) == 1) shiftedCount++;
            if (lastDirection != direction) {
              turns++;
              lastDirection = direction;
            }
            break;
          }
        }
        if (found) {
          j++;
          continue;
        }
        if (j - i > 2) {
          matches.add(
            Match('spatial', i, j - 1, password.substring(i, j))
              ..graph = graph.name
              ..turns = turns
              ..shiftedCount = shiftedCount,
          );
        }
        i = j;
        break;
      }
    }
  }
  return matches;
}

final _greedyRepeat = RegExp(r'(.+)\1+');
final _lazyRepeat = RegExp(r'(.+?)\1+');
final _lazyAnchored = RegExp(r'^(.+?)\1+$');

List<Match> _repeatMatch(String password, Map<String, Map<String, int>> dictionaries) {
  final matches = <Match>[];
  var last = 0;
  while (last < password.length) {
    final greedy = _greedyRepeat.firstMatch(password.substring(last));
    final lazy = _lazyRepeat.firstMatch(password.substring(last));
    if (greedy == null || lazy == null) break;
    final RegExpMatch chosen;
    final String base;
    if (greedy.group(0)!.length > lazy.group(0)!.length) {
      chosen = greedy;
      base = _lazyAnchored.firstMatch(greedy.group(0)!)!.group(1)!;
    } else {
      chosen = lazy;
      base = lazy.group(1)!;
    }
    final i = last + chosen.start;
    final j = last + chosen.end - 1;
    final baseEstimate = mostGuessableMatchSequence(base, omnimatch(base, dictionaries));
    matches.add(
      Match('repeat', i, j, chosen.group(0)!)
        ..baseToken = base
        ..baseGuesses = baseEstimate.guesses
        ..repeatCount = chosen.group(0)!.length ~/ base.length,
    );
    last = j + 1;
  }
  return matches;
}

List<Match> _sequenceMatch(String password) {
  if (password.length <= 1) return const [];
  final matches = <Match>[];
  void update(int i, int j, int delta) {
    if (j - i > 1 || delta.abs() == 1) {
      if (delta.abs() > 0 && delta.abs() <= _maxSequenceDelta) {
        matches.add(Match('sequence', i, j, password.substring(i, j + 1))..ascending = delta > 0);
      }
    }
  }

  var i = 0;
  int? lastDelta;
  for (var k = 1; k < password.length; k++) {
    final delta = password.codeUnitAt(k) - password.codeUnitAt(k - 1);
    lastDelta ??= delta;
    if (delta == lastDelta) continue;
    final j = k - 1;
    update(i, j, lastDelta);
    i = j;
    lastDelta = delta;
  }
  update(i, password.length - 1, lastDelta!);
  return matches;
}

final _recentYear = RegExp(r'19\d\d|20[0-4]\d');

List<Match> _regexMatch(String password) => [
  for (final match in _recentYear.allMatches(password))
    Match('regex', match.start, match.end - 1, match.group(0)!)..year = int.parse(match.group(0)!),
];

const _dateSplits = {
  4: [
    [1, 2],
    [2, 3],
  ],
  5: [
    [1, 3],
    [2, 3],
  ],
  6: [
    [1, 2],
    [2, 4],
    [4, 5],
  ],
  7: [
    [1, 3],
    [2, 3],
    [4, 5],
    [4, 6],
  ],
  8: [
    [2, 4],
    [4, 6],
  ],
};

final _digitsOnly = RegExp(r'^\d{4,8}$');
final _withSeparator = RegExp(r'^(\d{1,4})([\s/\\_.-])(\d{1,2})\2(\d{1,4})$');

int? _yearOf(List<int> ints) {
  if (ints[1] > 31 || ints[1] <= 0) return null;
  var over12 = 0, over31 = 0, under1 = 0;
  for (final value in ints) {
    if ((value > 99 && value < _dateMinYear) || value > _dateMaxYear) return null;
    if (value > 31) over31++;
    if (value > 12) over12++;
    if (value <= 0) under1++;
  }
  if (over31 >= 2 || over12 == 3 || under1 >= 2) return null;
  bool dayMonth(int a, int b) =>
      (a >= 1 && a <= 31 && b >= 1 && b <= 12) || (b >= 1 && b <= 31 && a >= 1 && a <= 12);
  final splits = [(ints[2], ints[0], ints[1]), (ints[0], ints[1], ints[2])];
  for (final (year, a, b) in splits) {
    if (year >= _dateMinYear && year <= _dateMaxYear) return dayMonth(a, b) ? year : null;
  }
  for (final (year, a, b) in splits) {
    if (dayMonth(a, b)) return year > 99 ? year : (year > 50 ? year + 1900 : year + 2000);
  }
  return null;
}

List<Match> _dateMatch(String password) {
  final matches = <Match>[];
  final n = password.length;
  for (var i = 0; i <= n - 4; i++) {
    for (var j = i + 3; j <= i + 7 && j < n; j++) {
      final token = password.substring(i, j + 1);
      if (!_digitsOnly.hasMatch(token)) continue;
      int? best;
      for (final split in _dateSplits[token.length]!) {
        final ints = [
          int.parse(token.substring(0, split[0])),
          int.parse(token.substring(split[0], split[1])),
          int.parse(token.substring(split[1])),
        ];
        final year = _yearOf(ints);
        if (year != null &&
            (best == null || (year - _referenceYear).abs() < (best - _referenceYear).abs())) {
          best = year;
        }
      }
      if (best != null) matches.add(Match('date', i, j, token)..year = best);
    }
  }
  for (var i = 0; i <= n - 6; i++) {
    for (var j = i + 5; j <= i + 9 && j < n; j++) {
      final token = password.substring(i, j + 1);
      final match = _withSeparator.firstMatch(token);
      if (match == null) continue;
      final year = _yearOf([
        int.parse(match.group(1)!),
        int.parse(match.group(3)!),
        int.parse(match.group(4)!),
      ]);
      if (year != null) {
        matches.add(
          Match('date', i, j, token)
            ..year = year
            ..hasSeparator = true,
        );
      }
    }
  }
  // Drop dates contained in other dates (e.g. "1/1/91" inside "1/1/1991").
  return [
    for (final match in matches)
      if (!matches.any(
        (other) => !identical(other, match) && other.i <= match.i && other.j >= match.j,
      ))
        match,
  ];
}

// ---- scoring ---------------------------------------------------------------------------------

double _nCk(int n, int k) {
  if (k > n) return 0;
  if (k == 0) return 1;
  var result = 1.0;
  for (var d = 1; d <= k; d++) {
    result = result * (n - d + 1) / d;
  }
  return result;
}

double _factorial(int n) {
  var result = 1.0;
  for (var i = 2; i <= n; i++) {
    result *= i;
  }
  return result;
}

final _startUpper = RegExp(r'^[A-Z][^A-Z]+$');
final _endUpper = RegExp(r'^[^A-Z]+[A-Z]$');
final _allUpper = RegExp(r'^[^a-z]+$');
final _upperChar = RegExp('[A-Z]');
final _lowerChar = RegExp('[a-z]');

double _uppercaseVariations(String word) {
  if (word.toLowerCase() == word) return 1;
  if (_startUpper.hasMatch(word) || _endUpper.hasMatch(word) || _allUpper.hasMatch(word)) return 2;
  final upper = _upperChar.allMatches(word).length;
  final lower = _lowerChar.allMatches(word).length;
  var variations = 0.0;
  for (var i = 1; i <= math.min(upper, lower); i++) {
    variations += _nCk(upper + lower, i);
  }
  return variations;
}

double _l33tVariations(Match match) {
  if (!match.l33t) return 1;
  var variations = 1.0;
  final token = match.token.toLowerCase();
  for (final MapEntry(key: subbed, value: unsubbed) in match.substitutions.entries) {
    final s = subbed.allMatches(token).length;
    final u = unsubbed.allMatches(token).length;
    if (s == 0 || u == 0) {
      variations *= 2;
    } else {
      var possibilities = 0.0;
      for (var i = 1; i <= math.min(u, s); i++) {
        possibilities += _nCk(u + s, i);
      }
      variations *= possibilities;
    }
  }
  return variations;
}

double _spatialGuesses(Match match) {
  final graph = _data.graphs.firstWhere((g) => g.name == match.graph);
  final starts = graph.neighbours.length.toDouble();
  final degree = graph.averageDegree;
  final length = match.token.length;
  var guesses = 0.0;
  for (var i = 2; i <= length; i++) {
    final possibleTurns = math.min(match.turns, i - 1);
    for (var j = 1; j <= possibleTurns; j++) {
      guesses += _nCk(i - 1, j - 1) * starts * math.pow(degree, j);
    }
  }
  if (match.shiftedCount > 0) {
    final shifted = match.shiftedCount;
    final unshifted = length - shifted;
    if (unshifted == 0) {
      guesses *= 2;
    } else {
      var variations = 0.0;
      for (var i = 1; i <= math.min(shifted, unshifted); i++) {
        variations += _nCk(shifted + unshifted, i);
      }
      guesses *= variations;
    }
  }
  return guesses;
}

double _estimateGuesses(Match match, String password) {
  final existing = match.guesses;
  if (existing != null) return existing;
  var minGuesses = 1.0;
  if (match.token.length < password.length) {
    minGuesses = match.token.length == 1
        ? _minSubmatchGuessesSingleChar
        : _minSubmatchGuessesMultiChar;
  }
  final double guesses;
  switch (match.pattern) {
    case 'bruteforce':
      var value = math.pow(_bruteforceCardinality, match.token.length).toDouble();
      if (value.isInfinite) value = double.maxFinite;
      final floor = match.token.length == 1
          ? _minSubmatchGuessesSingleChar + 1
          : _minSubmatchGuessesMultiChar + 1;
      guesses = math.max(value, floor);
    case 'dictionary':
      guesses =
          match.rank *
          _uppercaseVariations(match.token) *
          _l33tVariations(match) *
          (match.reversed ? 2 : 1);
    case 'spatial':
      guesses = _spatialGuesses(match);
    case 'repeat':
      guesses = match.baseGuesses * match.repeatCount;
    case 'sequence':
      final first = match.token[0];
      var base = const ['a', 'A', 'z', 'Z', '0', '1', '9'].contains(first)
          ? 4.0
          : (RegExp(r'\d').hasMatch(first) ? 10.0 : 26.0);
      if (!match.ascending) base *= 2;
      guesses = base * match.token.length;
    case 'regex':
      guesses = math.max((match.year - _referenceYear).abs(), _minYearSpace).toDouble();
    case 'date':
      final yearSpace = math.max((match.year - _referenceYear).abs(), _minYearSpace);
      guesses = yearSpace * 365.0 * (match.hasSeparator ? 4 : 1);
    default:
      guesses = 1;
  }
  return match.guesses = math.max(guesses, minGuesses);
}

/// The non-overlapping sequence of matches (gaps filled by brute force) with the fewest guesses:
///   sequenceLength! * Product(guesses) + 10000^(sequenceLength - 1).
Estimate mostGuessableMatchSequence(String password, List<Match> matches) {
  final n = password.length;
  if (n == 0) return const Estimate(1, []);
  final byEnd = List.generate(n, (_) => <Match>[]);
  for (final match in matches) {
    byEnd[match.j].add(match);
  }
  for (final list in byEnd) {
    list.sort((a, b) => a.i - b.i);
  }
  final best = List.generate(n, (_) => <int, Match>{});
  final products = List.generate(n, (_) => <int, double>{});
  final totals = List.generate(n, (_) => <int, double>{});

  void update(Match match, int length) {
    final k = match.j;
    var product = _estimateGuesses(match, password);
    if (length > 1) product *= products[match.i - 1][length - 1]!;
    final total =
        _factorial(length) * product + math.pow(_minGuessesBeforeGrowingSequence, length - 1);
    for (final MapEntry(key: competingLength, value: competing) in totals[k].entries) {
      if (competingLength <= length && competing <= total) return;
    }
    totals[k][length] = total;
    best[k][length] = match;
    products[k][length] = product;
  }

  Match bruteforce(int i, int j) => Match('bruteforce', i, j, password.substring(i, j + 1));

  for (var k = 0; k < n; k++) {
    for (final match in byEnd[k]) {
      if (match.i > 0) {
        for (final length in [...best[match.i - 1].keys]) {
          update(match, length + 1);
        }
      } else {
        update(match, 1);
      }
    }
    update(bruteforce(0, k), 1);
    for (var i = 1; i <= k; i++) {
      final candidate = bruteforce(i, k);
      final List<MapEntry<int, Match>> previous = best[i - 1].entries.toList();
      for (final entry in previous) {
        // Two adjacent brute-force matches are never better than one spanning both.
        if (entry.value.pattern != 'bruteforce') update(candidate, entry.key + 1);
      }
    }
  }

  var length = 0;
  var guesses = double.infinity;
  for (final MapEntry(key: candidate, value: total) in totals[n - 1].entries) {
    if (total < guesses) {
      length = candidate;
      guesses = total;
    }
  }
  final sequence = <Match>[];
  var k = n - 1;
  while (k >= 0) {
    final match = best[k][length]!;
    sequence.insert(0, match);
    k = match.i - 1;
    length--;
  }
  return Estimate(guesses, sequence);
}

/// Estimates [password] against the built-in dictionaries plus [userInputs] (lower case).
Estimate estimateGuesses(String password, {List<String> userInputs = const []}) {
  final dictionaries = {
    ..._data.dictionaries,
    if (userInputs.isNotEmpty) 'userInputs': _Data._ranked(userInputs),
  };
  return mostGuessableMatchSequence(password, omnimatch(password, dictionaries));
}
