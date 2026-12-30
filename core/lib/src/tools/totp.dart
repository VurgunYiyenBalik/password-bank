import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../encoding.dart';
import '../errors.dart';

enum TotpAlgorithm { sha1, sha256, sha512 }

final class TotpConfig {
  const TotpConfig({
    required this.secret,
    this.algorithm = TotpAlgorithm.sha1,
    this.digits = 6,
    this.period = 30,
    this.issuer,
    this.account,
  });

  final Uint8List secret;
  final TotpAlgorithm algorithm;
  final int digits;
  final int period;
  final String? issuer;
  final String? account;
}

final class TotpCode {
  const TotpCode(this.code, this.remainingSeconds, this.period);
  final String code;

  /// Seconds until the code changes.
  final int remainingSeconds;
  final int period;
}

PasswordBankException _invalid(String message) =>
    PasswordBankException(ErrorCode.invalidTotp, message);

String _decodeComponent(String value) {
  try {
    return Uri.decodeComponent(value.replaceAll('+', ' '));
  } on ArgumentError {
    return value;
  }
}

final _otpauth = RegExp(r'^otpauth://([^/?#]+)/([^?#]*)(?:\?([^#]*))?', caseSensitive: false);

/// Accepts an `otpauth://totp/...` link or a bare base32 setup key.
TotpConfig parseTotp(String input) {
  final value = input.trim();
  if (value.isEmpty) throw _invalid('Empty TOTP secret');

  if (!value.toLowerCase().startsWith('otpauth://')) {
    final secret = fromBase32(value);
    if (secret == null || secret.length < 10) throw _invalid('Invalid base32 secret');
    return TotpConfig(secret: secret);
  }

  final match = _otpauth.firstMatch(value);
  if (match == null || match.group(1)!.toLowerCase() != 'totp') {
    throw _invalid('Only otpauth://totp links are supported');
  }
  final label = _decodeComponent(match.group(2) ?? '');
  final params = <String, String>{};
  for (final pair in (match.group(3) ?? '').split('&')) {
    if (pair.isEmpty) continue;
    final index = pair.indexOf('=');
    final key = index == -1 ? pair : pair.substring(0, index);
    final raw = index == -1 ? '' : pair.substring(index + 1);
    params[_decodeComponent(key).toLowerCase()] = _decodeComponent(raw);
  }

  final secret = fromBase32(params['secret'] ?? '');
  if (secret == null || secret.length < 10) throw _invalid('Invalid base32 secret');

  final algorithm = switch ((params['algorithm'] ?? 'SHA1').toUpperCase()) {
    'SHA1' => TotpAlgorithm.sha1,
    'SHA256' => TotpAlgorithm.sha256,
    'SHA512' => TotpAlgorithm.sha512,
    _ => throw _invalid('Unsupported algorithm'),
  };
  final digits = int.tryParse(params['digits'] ?? '6');
  final period = int.tryParse(params['period'] ?? '30');
  if (digits == null || digits < 6 || digits > 8) throw _invalid('Unsupported digit count');
  if (period == null || period < 1 || period > 300) throw _invalid('Unsupported period');

  final colon = label.indexOf(':');
  final labelIssuer = colon == -1 ? null : label.substring(0, colon);
  final account = (colon == -1 ? label : label.substring(colon + 1)).trim();
  final issuer = (params['issuer'] ?? labelIssuer)?.trim();
  return TotpConfig(
    secret: secret,
    algorithm: algorithm,
    digits: digits,
    period: period,
    issuer: issuer == null || issuer.isEmpty ? null : issuer,
    account: account.isEmpty ? null : account,
  );
}

bool isValidTotp(String input) {
  try {
    parseTotp(input);
    return true;
  } on PasswordBankException {
    return false;
  }
}

Hash _hash(TotpAlgorithm algorithm) => switch (algorithm) {
  TotpAlgorithm.sha1 => sha1,
  TotpAlgorithm.sha256 => sha256,
  TotpAlgorithm.sha512 => sha512,
};

/// RFC 4226.
String generateHotp(
  List<int> secret,
  int counter, {
  TotpAlgorithm algorithm = TotpAlgorithm.sha1,
  int digits = 6,
}) {
  final message = Uint8List(8);
  var value = counter;
  for (var i = 7; i >= 0; i--) {
    message[i] = value & 0xff;
    value >>= 8;
  }
  final digest = Hmac(_hash(algorithm), secret).convert(message).bytes;
  final offset = digest.last & 0x0f;
  final binary =
      ((digest[offset] & 0x7f) << 24) |
      (digest[offset + 1] << 16) |
      (digest[offset + 2] << 8) |
      digest[offset + 3];
  var modulus = 1;
  for (var i = 0; i < digits; i++) {
    modulus *= 10;
  }
  return (binary % modulus).toString().padLeft(digits, '0');
}

/// RFC 6238.
TotpCode generateTotp(TotpConfig config, [DateTime? at]) {
  final seconds = (at ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final counter = seconds ~/ config.period;
  return TotpCode(
    generateHotp(config.secret, counter, algorithm: config.algorithm, digits: config.digits),
    config.period - seconds % config.period,
    config.period,
  );
}

/// Groups a code for display: "123 456".
String formatTotpCode(String code) {
  final middle = (code.length + 1) ~/ 2;
  return '${code.substring(0, middle)} ${code.substring(middle)}';
}
