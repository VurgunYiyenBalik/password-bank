import 'dart:convert';
import 'dart:typed_data';

/// UTF-8 encoding; unpaired surrogates become U+FFFD, so every string has exactly one encoding.
Uint8List utf8Encode(String value) {
  final buffer = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      final next = i + 1 < value.length ? value.codeUnitAt(i + 1) : 0;
      if (next >= 0xdc00 && next <= 0xdfff) {
        buffer.writeCharCode(unit);
        buffer.writeCharCode(next);
        i++;
      } else {
        buffer.writeCharCode(0xfffd);
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      buffer.writeCharCode(0xfffd);
    } else {
      buffer.writeCharCode(unit);
    }
  }
  return Uint8List.fromList(utf8.encode(buffer.toString()));
}

/// Strict UTF-8 decoding: malformed input throws [FormatException].
String utf8Decode(List<int> bytes) => utf8.decode(bytes);

final _base64Pattern = RegExp(r'^[A-Za-z0-9+/]*={0,2}$');
final _base64UrlPattern = RegExp(r'^[A-Za-z0-9_-]*$');

String toBase64(List<int> bytes) => base64.encode(bytes);

/// Strict, canonical base64 with padding (throws [FormatException] otherwise).
Uint8List fromBase64(String value) {
  if (value.length % 4 != 0 || !_base64Pattern.hasMatch(value)) {
    throw const FormatException('Invalid base64');
  }
  final bytes = base64.decode(value);
  if (base64.encode(bytes) != value) throw const FormatException('Non-canonical base64');
  return bytes;
}

/// base64url without padding.
String toBase64Url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Strict, canonical base64url without padding (throws [FormatException] otherwise).
Uint8List fromBase64Url(String value) {
  if (value.length % 4 == 1 || !_base64UrlPattern.hasMatch(value)) {
    throw const FormatException('Invalid base64url');
  }
  final padded = value + '=' * ((4 - value.length % 4) % 4);
  final bytes = base64Url.decode(padded);
  if (toBase64Url(bytes) != value) throw const FormatException('Non-canonical base64url');
  return bytes;
}

const _base32Alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

String toBase32(List<int> bytes) {
  var bits = 0;
  var value = 0;
  final out = StringBuffer();
  for (final byte in bytes) {
    value = ((value << 8) | byte) & 0xffff;
    bits += 8;
    while (bits >= 5) {
      out.write(_base32Alphabet[(value >> (bits - 5)) & 31]);
      bits -= 5;
    }
  }
  if (bits > 0) out.write(_base32Alphabet[(value << (5 - bits)) & 31]);
  return out.toString();
}

final _base32Ignored = RegExp(r'[\s=-]');

/// Lenient RFC 4648 base32: ignores case, whitespace, dashes and padding and drops trailing
/// partial bits (authenticator apps are inconsistent about them). Null for other characters.
Uint8List? fromBase32(String input) {
  final cleaned = input.toUpperCase().replaceAll(_base32Ignored, '');
  var bits = 0;
  var value = 0;
  final out = <int>[];
  for (final unit in cleaned.codeUnits) {
    final index = _base32Alphabet.indexOf(String.fromCharCode(unit));
    if (index == -1) return null;
    value = ((value << 5) | index) & 0xffff;
    bits += 5;
    if (bits >= 8) {
      out.add((value >> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Uint8List.fromList(out);
}

Uint8List concatBytes(List<List<int>> parts) {
  final out = Uint8List(parts.fold(0, (sum, part) => sum + part.length));
  var offset = 0;
  for (final part in parts) {
    out.setAll(offset, part);
    offset += part.length;
  }
  return out;
}

/// Constant-time comparison (for equal lengths).
bool bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// Overwrites a buffer that held secret material.
void wipe(Uint8List? bytes) => bytes?.fillRange(0, bytes.length, 0);

String toHex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
