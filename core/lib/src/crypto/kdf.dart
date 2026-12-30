import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../encoding.dart';
import '../errors.dart';
import '../native/bindings.dart';
import '../unicode/normalization.dart';

const saltLength = 16;
const derivedKeyLength = 32;

/// Bounds for KDF settings read from a vault file. The lower bounds stop a tampered file from
/// weakening key derivation; the upper bounds stop a crafted file from freezing the app.
abstract final class KdfLimits {
  static const minMemoryKiB = 19456;
  static const maxMemoryKiB = 262144;
  static const minIterations = 2;
  static const maxIterations = 8;
  static const minParallelism = 1;
  static const maxParallelism = 4;
}

/// Argon2id settings.
final class KdfParams {
  const KdfParams({required this.memoryKiB, required this.iterations, required this.parallelism});

  static const algorithm = 'argon2id';

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  Map<String, Object> toJson() => {
    'algorithm': algorithm,
    'memoryKiB': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
  };

  @override
  bool operator ==(Object other) =>
      other is KdfParams &&
      other.memoryKiB == memoryKiB &&
      other.iterations == iterations &&
      other.parallelism == parallelism;

  @override
  int get hashCode => Object.hash(memoryKiB, iterations, parallelism);
}

/// Settings for new vaults: well above the OWASP minimum (19 MiB, 2 passes), because a vault
/// file can be copied and attacked offline for as long as an attacker likes.
const defaultKdfParams = KdfParams(memoryKiB: 65536, iterations: 3, parallelism: 1);

/// Validates KDF settings from an untrusted source; throws [ErrorCode.weakKdf].
KdfParams parseKdfParams(Object? json) {
  int? bounded(Object? value, int min, int max) =>
      value is int && value >= min && value <= max ? value : null;
  if (json is Map && json['algorithm'] == KdfParams.algorithm && json.length == 4) {
    final memory = bounded(json['memoryKiB'], KdfLimits.minMemoryKiB, KdfLimits.maxMemoryKiB);
    final iterations = bounded(
      json['iterations'],
      KdfLimits.minIterations,
      KdfLimits.maxIterations,
    );
    final lanes = bounded(json['parallelism'], KdfLimits.minParallelism, KdfLimits.maxParallelism);
    if (memory != null && iterations != null && lanes != null) {
      return KdfParams(memoryKiB: memory, iterations: iterations, parallelism: lanes);
    }
  }
  throw PasswordBankException(ErrorCode.weakKdf, 'Key derivation settings are outside safe bounds');
}

void _assertSafe(KdfParams params) => parseKdfParams(params.toJson());

/// Master passwords are NFKC-normalized, so the same password typed on different keyboards and
/// systems (composed or decomposed characters, compatibility forms) derives the same key.
String normalizePassword(String password) => nfkc(password);

/// Raw Argon2id (version 0x13) through the native library. Blocks the calling isolate.
Uint8List argon2idSync({
  required List<int> password,
  required List<int> salt,
  required int memoryKiB,
  required int iterations,
  required int parallelism,
  int length = derivedKeyLength,
}) {
  return using((arena) {
    final passwordPointer = arena<Uint8>(password.length + 1);
    final saltPointer = arena<Uint8>(salt.length + 1);
    final out = arena<Uint8>(length);
    try {
      passwordPointer.asTypedList(password.length).setAll(0, password);
      saltPointer.asTypedList(salt.length).setAll(0, salt);
      final result = pbArgon2id(
        iterations,
        memoryKiB,
        parallelism,
        passwordPointer,
        password.length,
        saltPointer,
        salt.length,
        out,
        length,
      );
      if (result != 0) {
        throw PasswordBankException(ErrorCode.weakKdf, 'Argon2id failed ($result)');
      }
      return Uint8List.fromList(out.asTypedList(length));
    } finally {
      pbWipe(passwordPointer.cast(), password.length + 1);
      pbWipe(out.cast(), length);
    }
  });
}

/// Known answers, cross-checked against OpenSSL's Argon2id. The last one uses a realistic
/// memory size, which catches an implementation that silently caps memory.
const _selfTests = [
  (256, 2, 1, '5fba2190c4e232fe6e0200320ff339ac1e865cd373b67a98e27db54f5c58a49c'),
  (512, 3, 2, 'f4f5d54281bbc168dd04287aee3ee3e1ee1019d410168a720377701118d784f8'),
  (19456, 2, 1, 'fa540dc1d5328382c150b3cb609a518867bda1a0b8d8612af25e88672046458e'),
];

/// Checks the native Argon2id against known answers. The app refuses to derive keys otherwise,
/// so a broken build can never produce keys that other devices can't reproduce.
Future<bool> selfTestArgon2id() => Isolate.run(() {
  try {
    for (final (memory, iterations, lanes, expected) in _selfTests) {
      final hash = argon2idSync(
        password: utf8Encode('password-bank self-test'),
        salt: utf8Encode('0123456789abcdef'),
        memoryKiB: memory,
        iterations: iterations,
        parallelism: lanes,
      );
      if (toHex(hash) != expected) return false;
    }
    return true;
  } catch (_) {
    return false;
  }
});

/// Derives the master key (slow on purpose: Argon2id). Runs on a background isolate so the UI
/// stays responsive.
Future<Uint8List> deriveMasterKey(String password, Uint8List salt, KdfParams params) async {
  _assertSafe(params);
  if (salt.length < saltLength) {
    throw PasswordBankException(ErrorCode.weakKdf, 'Salt is too short');
  }
  final passwordBytes = utf8Encode(normalizePassword(password));
  try {
    final saltCopy = Uint8List.fromList(salt);
    final key = await Isolate.run(() {
      try {
        return argon2idSync(
          password: passwordBytes,
          salt: saltCopy,
          memoryKiB: params.memoryKiB,
          iterations: params.iterations,
          parallelism: params.parallelism,
        );
      } finally {
        wipe(passwordBytes);
      }
    });
    if (key.length != derivedKeyLength) {
      throw PasswordBankException(ErrorCode.weakKdf, 'Invalid key length');
    }
    return key;
  } finally {
    wipe(passwordBytes);
  }
}
