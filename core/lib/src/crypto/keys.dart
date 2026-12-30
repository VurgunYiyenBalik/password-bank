import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../encoding.dart';
import '../errors.dart';
import 'aead.dart';
import 'kdf.dart';
import 'random.dart';

/*
 * Key hierarchy (see docs/SECURITY.md):
 *
 *   master password ──Argon2id(salt)──► master key ──HKDF("encryption")──► password key
 *   recovery key (random, shown once) ──HKDF("recovery-encryption")──► recovery wrapping key
 *
 *   random vault key ──XChaCha20-Poly1305(password key)──► password slot
 *   random vault key ──XChaCha20-Poly1305(recovery wrapping key)──► recovery slot
 *   vault key ──XChaCha20-Poly1305(associated data = file header)──► vault contents
 */

final _passwordInfo = utf8Encode('password-bank/v2/encryption');
final _recoveryInfo = utf8Encode('password-bank/v2/recovery-encryption');

const recoveryKeyBytes = 20;

enum KeySlot { password, recovery }

/// HKDF-SHA256 (RFC 5869).
Uint8List hkdfSha256(
  List<int> inputKey, {
  List<int>? salt,
  required List<int> info,
  int length = 32,
}) {
  final prk = Hmac(sha256, salt ?? Uint8List(32)).convert(inputKey).bytes;
  final out = BytesBuilder(copy: false);
  var previous = <int>[];
  for (var counter = 1; out.length < length; counter++) {
    previous = Hmac(sha256, prk).convert([...previous, ...info, counter]).bytes;
    out.add(previous);
  }
  return Uint8List.sublistView(out.takeBytes(), 0, length);
}

String _slotAssociatedData(String vaultId, KeySlot slot) =>
    'password-bank/v2/vault-key/${vaultId.toLowerCase()}/${slot.name}';

Uint8List saltFromBase64(String value) {
  try {
    return fromBase64(value);
  } on FormatException {
    throw PasswordBankException(ErrorCode.weakKdf, 'Invalid salt encoding');
  }
}

/// The key that wraps the vault key, from the master password (slow: Argon2id).
Future<Uint8List> derivePasswordKey(String password, String saltBase64, KdfParams kdf) async {
  final masterKey = await deriveMasterKey(password, saltFromBase64(saltBase64), kdf);
  try {
    return hkdfSha256(masterKey, info: _passwordInfo);
  } finally {
    wipe(masterKey);
  }
}

/// The key that wraps the vault key, from a recovery key (fast: it is already random).
Uint8List deriveRecoveryWrappingKey(String recoveryKey) {
  final raw = parseRecoveryKey(recoveryKey);
  try {
    return hkdfSha256(raw, info: _recoveryInfo);
  } finally {
    wipe(raw);
  }
}

/// Wraps the vault key. The vault id and slot are associated data, so a wrapped key can't be
/// moved to another vault or slot.
String wrapVaultKey(Uint8List vaultKey, Uint8List wrappingKey, String vaultId, KeySlot slot) =>
    encryptBytes(wrappingKey, vaultKey, associatedData: _slotAssociatedData(vaultId, slot));

/// Throws [ErrorCode.invalidPassword] / [ErrorCode.invalidRecoveryKey] for a wrong key.
Uint8List unwrapVaultKey(String wrapped, Uint8List wrappingKey, String vaultId, KeySlot slot) {
  final Uint8List vaultKey;
  try {
    vaultKey = decryptBytes(
      wrappingKey,
      wrapped,
      associatedData: _slotAssociatedData(vaultId, slot),
    );
  } on PasswordBankException catch (error) {
    if (error.code != ErrorCode.decryptionFailed) rethrow;
    throw PasswordBankException(
      slot == KeySlot.password ? ErrorCode.invalidPassword : ErrorCode.invalidRecoveryKey,
    );
  }
  if (vaultKey.length != keyLength) {
    wipe(vaultKey);
    throw PasswordBankException(ErrorCode.invalidVaultFile, 'Invalid vault key');
  }
  return vaultKey;
}

/// Eight groups of four base32 characters.
String formatRecoveryKey(List<int> bytes) {
  final encoded = toBase32(bytes);
  return [
    for (var i = 0; i < encoded.length; i += 4)
      encoded.substring(i, (i + 4).clamp(0, encoded.length)),
  ].join('-');
}

/// A new recovery key (160 random bits). Show it to the user, it is never stored.
String generateRecoveryKey() {
  final bytes = randomBytes(recoveryKeyBytes);
  try {
    return formatRecoveryKey(bytes);
  } finally {
    wipe(bytes);
  }
}

final _recoverySeparators = RegExp(r'[\s-]');

/// Accepts any casing, spacing or dashes; fixes common 0/O, 1/I and 8/B mix-ups.
Uint8List parseRecoveryKey(String input) {
  final normalized = input
      .toUpperCase()
      .replaceAll(_recoverySeparators, '')
      .replaceAll('0', 'O')
      .replaceAll('1', 'I')
      .replaceAll('8', 'B');
  final bytes = fromBase32(normalized);
  if (bytes == null || bytes.length != recoveryKeyBytes || normalized.length != 32) {
    throw PasswordBankException(ErrorCode.invalidRecoveryKey, 'Recovery key format is invalid');
  }
  return bytes;
}
