import 'dart:convert';
import 'dart:typed_data';

import 'package:password_bank_core/src/crypto/aead.dart';
import 'package:password_bank_core/src/crypto/kdf.dart';
import 'package:password_bank_core/src/crypto/keys.dart';
import 'package:password_bank_core/src/crypto/random.dart';
import 'package:password_bank_core/src/encoding.dart';
import 'package:password_bank_core/src/errors.dart';
import 'package:test/test.dart';

/// The cheapest settings a vault accepts; keeps the tests fast.
const fastKdf = KdfParams(
  memoryKiB: KdfLimits.minMemoryKiB,
  iterations: KdfLimits.minIterations,
  parallelism: 1,
);

const vaultId = '4f0c2a8e-1b3d-4c5e-9f70-8a9b0c1d2e3f';

Matcher throwsCode(ErrorCode code) =>
    throwsA(isA<PasswordBankException>().having((e) => e.code, 'code', code));

Uint8List hex(String value) => Uint8List.fromList([
  for (var i = 0; i < value.length; i += 2) int.parse(value.substring(i, i + 2), radix: 16),
]);

void main() {
  group('aead', () {
    test('round-trips and uses a fresh nonce every time', () {
      final key = randomBytes(32);
      final a = encryptString(key, 'secret', associatedData: 'ctx');
      final b = encryptString(key, 'secret', associatedData: 'ctx');
      expect(a, isNot(b));
      expect(a, startsWith('v1.'));
      expect(decryptString(key, a, associatedData: 'ctx'), 'secret');
      expect(decryptString(key, encryptString(key, ''), associatedData: null), '');
    });

    test('rejects a wrong key, wrong associated data and tampering', () {
      final key = randomBytes(32);
      final sealed = encryptString(key, 'secret', associatedData: 'item/1');
      expect(
        () => decryptString(randomBytes(32), sealed, associatedData: 'item/1'),
        throwsCode(ErrorCode.decryptionFailed),
      );
      expect(
        () => decryptString(key, sealed, associatedData: 'item/2'),
        throwsCode(ErrorCode.decryptionFailed),
      );
      expect(() => decryptString(key, sealed), throwsCode(ErrorCode.decryptionFailed));
      final last = sealed[sealed.length - 2];
      final tampered =
          '${sealed.substring(0, sealed.length - 2)}${last == 'A' ? 'B' : 'A'}${sealed[sealed.length - 1]}';
      expect(
        () => decryptString(key, tampered, associatedData: 'item/1'),
        throwsCode(ErrorCode.decryptionFailed),
      );
      expect(
        () => decryptString(key, 'v2.abc', associatedData: 'item/1'),
        throwsCode(ErrorCode.decryptionFailed),
      );
      expect(
        () => decryptString(key, 'v1.!!', associatedData: 'item/1'),
        throwsCode(ErrorCode.decryptionFailed),
      );
      expect(() => decryptString(Uint8List(16), sealed), throwsCode(ErrorCode.decryptionFailed));
    });
  });

  group('kdf', () {
    test('passes the Argon2id self-test', () async {
      expect(await selfTestArgon2id(), isTrue);
    });

    test('is deterministic for the same password and salt', () async {
      final salt = randomBytes(16);
      final a = await deriveMasterKey('correct horse', salt, fastKdf);
      final b = await deriveMasterKey('correct horse', salt, fastKdf);
      expect(a, b);
      expect(a, hasLength(32));
      expect(await deriveMasterKey('correct horsf', salt, fastKdf), isNot(a));
    });

    test('normalizes Unicode so composed and decomposed input match', () async {
      final salt = randomBytes(16);
      final composed = await deriveMasterKey('şifre İstanbul', salt, fastKdf);
      final decomposed = await deriveMasterKey('şifre İstanbul', salt, fastKdf);
      expect(composed, decomposed);
    });

    test('uses strong settings for new vaults', () {
      expect(defaultKdfParams, const KdfParams(memoryKiB: 65536, iterations: 3, parallelism: 1));
    });

    test('refuses settings outside the safe bounds (downgrade and freeze protection)', () {
      final defaults = defaultKdfParams.toJson();
      final unsafe = [
        {...defaults, 'memoryKiB': 1024},
        {...defaults, 'iterations': 1},
        {...defaults, 'algorithm': 'pbkdf2'},
        {...defaults, 'memoryKiB': 4 * 1024 * 1024},
        {...defaults, 'iterations': 100},
        {...defaults, 'parallelism': 0},
        {...defaults, 'extra': 1},
        {...defaults, 'memoryKiB': 65536.5},
        null,
      ];
      for (final params in unsafe) {
        expect(() => parseKdfParams(params), throwsCode(ErrorCode.weakKdf));
      }
      expect(parseKdfParams(defaults), defaultKdfParams);
      expect(() => deriveMasterKey('x', randomBytes(8), fastKdf), throwsCode(ErrorCode.weakKdf));
    });
  });

  group('keys', () {
    test('HKDF-SHA256 matches RFC 5869 test case 1', () {
      final okm = hkdfSha256(
        hex('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'),
        salt: hex('000102030405060708090a0b0c'),
        info: hex('f0f1f2f3f4f5f6f7f8f9'),
        length: 42,
      );
      expect(
        toHex(okm),
        '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865',
      );
    });

    test('lets the right password unwrap the vault key and rejects a wrong one', () async {
      final vaultKey = randomBytes(32);
      final salt = toBase64(randomBytes(16));
      final passwordKey = await derivePasswordKey('a very good master password', salt, fastKdf);
      final wrapped = wrapVaultKey(vaultKey, passwordKey, vaultId, KeySlot.password);
      final again = await derivePasswordKey('a very good master password', salt, fastKdf);
      expect(unwrapVaultKey(wrapped, again, vaultId, KeySlot.password), vaultKey);
      final wrong = await derivePasswordKey('wrong password!!', salt, fastKdf);
      expect(
        () => unwrapVaultKey(wrapped, wrong, vaultId, KeySlot.password),
        throwsCode(ErrorCode.invalidPassword),
      );
    });

    test('binds wrapped keys to their vault and slot', () {
      final vaultKey = randomBytes(32);
      final wrappingKey = randomBytes(32);
      final wrapped = wrapVaultKey(vaultKey, wrappingKey, vaultId, KeySlot.password);
      expect(
        () => unwrapVaultKey(wrapped, wrappingKey, randomUuid(), KeySlot.password),
        throwsCode(ErrorCode.invalidPassword),
      );
      expect(
        () => unwrapVaultKey(wrapped, wrappingKey, vaultId, KeySlot.recovery),
        throwsCode(ErrorCode.invalidRecoveryKey),
      );
      expect(
        unwrapVaultKey(wrapped, wrappingKey, vaultId.toUpperCase(), KeySlot.password),
        vaultKey,
      );
    });

    test('recovers the vault key with the recovery key in any reasonable formatting', () {
      final vaultKey = randomBytes(32);
      final recoveryKey = generateRecoveryKey();
      final wrapped = wrapVaultKey(
        vaultKey,
        deriveRecoveryWrappingKey(recoveryKey),
        vaultId,
        KeySlot.recovery,
      );
      final sloppy = recoveryKey.toLowerCase().replaceAll('-', ' ');
      expect(
        unwrapVaultKey(wrapped, deriveRecoveryWrappingKey(sloppy), vaultId, KeySlot.recovery),
        vaultKey,
      );
      final confused = recoveryKey.replaceAll('O', '0').replaceAll('I', '1').replaceAll('B', '8');
      expect(
        unwrapVaultKey(wrapped, deriveRecoveryWrappingKey(confused), vaultId, KeySlot.recovery),
        vaultKey,
      );
    });

    test('formats recovery keys as 8 groups of 4 and validates them', () {
      final recoveryKey = generateRecoveryKey();
      expect(recoveryKey, matches(RegExp(r'^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$')));
      expect(parseRecoveryKey(recoveryKey), hasLength(20));
      expect(() => parseRecoveryKey('ABCD-EFGH'), throwsCode(ErrorCode.invalidRecoveryKey));
      expect(() => parseRecoveryKey('$recoveryKey-AAAA'), throwsCode(ErrorCode.invalidRecoveryKey));
      expect(
        () => parseRecoveryKey(recoveryKey.replaceRange(0, 1, '9')),
        throwsCode(ErrorCode.invalidRecoveryKey),
      );
      expect(formatRecoveryKey(Uint8List(20)), 'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA');
    });
  });

  group('random and encoding', () {
    test('generates RFC 4122 v4 UUIDs', () {
      final ids = {for (var i = 0; i < 200; i++) randomUuid()};
      expect(ids, hasLength(200));
      for (final id in ids) {
        expect(
          id,
          matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
        );
      }
    });

    test('produces integers within range', () {
      final seen = <int>{};
      for (var i = 0; i < 2000; i++) {
        final value = randomInt(7);
        expect(value, inInclusiveRange(0, 6));
        seen.add(value);
      }
      expect(seen, hasLength(7));
    });

    test('base64 and base64url decoding is strict and canonical', () {
      final bytes = utf8.encode('any carnal pleas');
      expect(fromBase64(toBase64(bytes)), bytes);
      expect(fromBase64Url(toBase64Url(bytes)), bytes);
      expect(toBase64Url([0xfb, 0xff]), '-_8');
      expect(() => fromBase64('YW55-'), throwsFormatException);
      expect(() => fromBase64('YW55IGNhcm5hbCBwbGVhcw'), throwsFormatException);
      expect(() => fromBase64('YR=='), throwsFormatException); // non-zero trailing bits
      expect(() => fromBase64Url('YW55+'), throwsFormatException);
      expect(() => fromBase64Url('YW55='), throwsFormatException);
    });

    test('base32 round-trips and tolerates formatting', () {
      final bytes = utf8.encode('12345678901234567890');
      final encoded = toBase32(bytes);
      expect(encoded, 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ');
      expect(fromBase32(encoded.toLowerCase()), bytes);
      expect(fromBase32('GEZD GNBV-GY3T QOJQ GEZDGNBVGY3TQOJQ===='), bytes);
      expect(fromBase32('GEZD1'), isNull);
    });

    test('UTF-8 replaces unpaired surrogates', () {
      expect(utf8Encode('a\uD800b'), [0x61, 0xef, 0xbf, 0xbd, 0x62]);
      expect(utf8Encode('😀'), [0xf0, 0x9f, 0x98, 0x80]);
    });
  });
}
