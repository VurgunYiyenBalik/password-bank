import 'dart:math';
import 'dart:typed_data';

/// The operating system's cryptographically secure random number generator.
final Random _secure = Random.secure();

Uint8List randomBytes(int length) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = _secure.nextInt(256);
  }
  return out;
}

/// Uniform integer in [0, maxExclusive) (Random.secure uses rejection sampling).
int randomInt(int maxExclusive) {
  if (maxExclusive <= 0 || maxExclusive > 1 << 32) {
    throw RangeError.range(maxExclusive, 1, 1 << 32, 'maxExclusive');
  }
  return _secure.nextInt(maxExclusive);
}

/// RFC 4122 version 4 UUID, lower case.
String randomUuid() {
  final bytes = randomBytes(16);
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
