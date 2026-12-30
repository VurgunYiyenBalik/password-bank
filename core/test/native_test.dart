import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:password_bank_core/src/native/bindings.dart';
import 'package:test/test.dart';

Uint8List hex(String value) => Uint8List.fromList([
  for (var i = 0; i < value.length; i += 2) int.parse(value.substring(i, i + 2), radix: 16),
]);

String toHex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Pointer<Uint8> copy(Arena arena, List<int> bytes) {
  final pointer = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
  pointer.asTypedList(bytes.isEmpty ? 1 : bytes.length).setAll(0, bytes);
  return pointer;
}

void main() {
  test('library loads', () {
    expect(pbNativeVersion(), 1);
  });

  test('Argon2id known answers (cross-checked against OpenSSL)', () {
    const cases = [
      (256, 2, 1, '5fba2190c4e232fe6e0200320ff339ac1e865cd373b67a98e27db54f5c58a49c'),
      (512, 3, 2, 'f4f5d54281bbc168dd04287aee3ee3e1ee1019d410168a720377701118d784f8'),
      (19456, 2, 1, 'fa540dc1d5328382c150b3cb609a518867bda1a0b8d8612af25e88672046458e'),
    ];
    for (final (memory, iterations, lanes, expected) in cases) {
      using((arena) {
        final password = utf8.encode('password-bank self-test');
        final salt = utf8.encode('0123456789abcdef');
        final out = arena<Uint8>(32);
        final result = pbArgon2id(
          iterations,
          memory,
          lanes,
          copy(arena, password),
          password.length,
          copy(arena, salt),
          salt.length,
          out,
          32,
        );
        expect(result, 0);
        expect(toHex(out.asTypedList(32)), expected);
      });
    }
  });

  test('XChaCha20-Poly1305 test vector (draft-irtf-cfrg-xchacha-03, A.3.1)', () {
    final plaintext = utf8.encode(
      "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the "
      'future, sunscreen would be it.',
    );
    final ad = hex('50515253c0c1c2c3c4c5c6c7');
    final key = hex('808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f');
    final nonce = hex('404142434445464748494a4b4c4d4e4f5051525354555657');
    const ciphertext =
        'bd6d179d3e83d43b9576579493c0e939572a1700252bfaccbed2902c21396cbb731c7f1b0b4aa6440bf3a82f'
        '4eda7e39ae64c6708c54c216cb96b72e1213b4522f8c9ba40db5d945b11b69b982c1bb9e3f3fac2bc369488f'
        '76b2383565d3fff921f9664c97637da9768812f615c68b13b52e';
    const tag = 'c0875924c1c7987947deafd8780acf49';

    using((arena) {
      final out = arena<Uint8>(plaintext.length + 16);
      pbAeadSeal(
        out,
        copy(arena, key),
        copy(arena, nonce),
        copy(arena, ad),
        ad.length,
        copy(arena, plaintext),
        plaintext.length,
      );
      final sealed = out.asTypedList(plaintext.length + 16);
      expect(toHex(sealed), ciphertext + tag);

      final opened = arena<Uint8>(plaintext.length);
      expect(
        pbAeadOpen(
          opened,
          copy(arena, key),
          copy(arena, nonce),
          copy(arena, ad),
          ad.length,
          copy(arena, sealed),
          sealed.length,
        ),
        0,
      );
      expect(opened.asTypedList(plaintext.length), plaintext);

      final tampered = Uint8List.fromList(sealed)..[0] ^= 1;
      expect(
        pbAeadOpen(
          opened,
          copy(arena, key),
          copy(arena, nonce),
          copy(arena, ad),
          ad.length,
          copy(arena, tampered),
          tampered.length,
        ),
        -1,
      );
    });
  });
}
