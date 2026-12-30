import '../crypto/random.dart';
import '../vault/settings.dart';

const _charsets = (
  lowercase: 'abcdefghijklmnopqrstuvwxyz',
  uppercase: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
  digits: '0123456789',
  // Deliberately without quotes, backslash and space, which often break forms and shells.
  symbols: '!@#\$%^&*()-_=+[]{};:,.?/~',
);

final _ambiguous = RegExp('[Il1O0o]');

/// A random password with at least one character of every selected class, in random positions.
String generatePassword([GeneratorOptions options = const GeneratorOptions()]) {
  final opts = options.sanitized();
  String set(bool enabled, String chars) =>
      !enabled ? '' : (opts.excludeAmbiguous ? chars.replaceAll(_ambiguous, '') : chars);
  final sets = [
    set(opts.lowercase, _charsets.lowercase),
    set(opts.uppercase, _charsets.uppercase),
    set(opts.digits, _charsets.digits),
    set(opts.symbols, _charsets.symbols),
  ].where((chars) => chars.isNotEmpty).toList();
  final pool = sets.join();
  String pick(String chars) => chars[randomInt(chars.length)];

  final chars = [for (final chars in sets) pick(chars)];
  while (chars.length < opts.length) {
    chars.add(pick(pool));
  }
  // Fisher–Yates shuffle, so the guaranteed characters are not in predictable positions.
  for (var i = chars.length - 1; i > 0; i--) {
    final j = randomInt(i + 1);
    final swap = chars[i];
    chars[i] = chars[j];
    chars[j] = swap;
  }
  return chars.take(opts.length).join();
}
