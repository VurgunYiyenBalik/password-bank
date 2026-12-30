import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../encoding.dart';
import '../errors.dart';
import '../native/bindings.dart';
import 'random.dart';

/// Authenticated encryption: XChaCha20-Poly1305 with a random 24-byte nonce, serialized as
/// `v1.<base64url(nonce || ciphertext || tag)>`. The associated data binds a ciphertext to its
/// context (a vault file header, a key slot), so it can't be moved somewhere else unnoticed.
const encryptedPrefix = 'v1.';
const keyLength = 32;
const _nonceLength = 24;
const _tagLength = 16;

void _assertKey(Uint8List key) {
  if (key.length != keyLength) {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Invalid key length');
  }
}

/// Copies [bytes] into native memory owned by [arena] (at least one byte, never null).
Pointer<Uint8> _native(Arena arena, List<int> bytes) {
  final pointer = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
  if (bytes.isNotEmpty) pointer.asTypedList(bytes.length).setAll(0, bytes);
  return pointer;
}

/// Runs [body] with native buffers that are wiped before they are freed.
T _withSecrets<T>(T Function(Pointer<Uint8> Function(List<int>) copy, Arena arena) body) {
  final wiped = <(Pointer<Uint8>, int)>[];
  return using((arena) {
    Pointer<Uint8> copy(List<int> bytes) {
      final pointer = _native(arena, bytes);
      wiped.add((pointer, bytes.isEmpty ? 1 : bytes.length));
      return pointer;
    }

    try {
      return body(copy, arena);
    } finally {
      for (final (pointer, length) in wiped) {
        pbWipe(pointer.cast(), length);
      }
    }
  });
}

String encryptBytes(Uint8List key, List<int> plaintext, {String? associatedData}) {
  _assertKey(key);
  final nonce = randomBytes(_nonceLength);
  final ad = associatedData == null ? const <int>[] : utf8Encode(associatedData);
  final sealed = _withSecrets((copy, arena) {
    final out = arena<Uint8>(plaintext.length + _tagLength);
    pbAeadSeal(out, copy(key), copy(nonce), copy(ad), ad.length, copy(plaintext), plaintext.length);
    return Uint8List.fromList(out.asTypedList(plaintext.length + _tagLength));
  });
  return encryptedPrefix + toBase64Url(concatBytes([nonce, sealed]));
}

/// Throws [ErrorCode.decryptionFailed] for a wrong key, wrong associated data or any change.
Uint8List decryptBytes(Uint8List key, String encrypted, {String? associatedData}) {
  _assertKey(key);
  if (!encrypted.startsWith(encryptedPrefix)) {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Unsupported ciphertext version');
  }
  final Uint8List raw;
  try {
    raw = fromBase64Url(encrypted.substring(encryptedPrefix.length));
  } on FormatException {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Malformed ciphertext');
  }
  if (raw.length < _nonceLength + _tagLength) {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Ciphertext too short');
  }
  final nonce = Uint8List.sublistView(raw, 0, _nonceLength);
  final sealed = Uint8List.sublistView(raw, _nonceLength);
  final ad = associatedData == null ? const <int>[] : utf8Encode(associatedData);
  final length = sealed.length - _tagLength;
  final plaintext = _withSecrets((copy, arena) {
    final out = arena<Uint8>(length == 0 ? 1 : length);
    final ok = pbAeadOpen(
      out,
      copy(key),
      copy(nonce),
      copy(ad),
      ad.length,
      copy(sealed),
      sealed.length,
    );
    try {
      if (ok != 0) return null;
      return Uint8List.fromList(out.asTypedList(length));
    } finally {
      pbWipe(out.cast(), length == 0 ? 1 : length);
    }
  });
  if (plaintext == null) {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Authentication failed');
  }
  return plaintext;
}

String encryptString(Uint8List key, String plaintext, {String? associatedData}) {
  final bytes = utf8Encode(plaintext);
  try {
    return encryptBytes(key, bytes, associatedData: associatedData);
  } finally {
    wipe(bytes);
  }
}

String decryptString(Uint8List key, String encrypted, {String? associatedData}) {
  final bytes = decryptBytes(key, encrypted, associatedData: associatedData);
  try {
    return utf8Decode(bytes);
  } on FormatException {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Decrypted text is not UTF-8');
  } finally {
    wipe(bytes);
  }
}

Object? decryptJson(Uint8List key, String encrypted, {String? associatedData}) {
  final text = decryptString(key, encrypted, associatedData: associatedData);
  try {
    return jsonDecode(text);
  } on FormatException {
    throw PasswordBankException(ErrorCode.decryptionFailed, 'Decrypted payload is not JSON');
  }
}
