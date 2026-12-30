import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:password_bank_core/password_bank_core.dart';

import 'device_secrets.dart';

/// The user dismissed the biometric prompt.
final class BiometricCancelled implements Exception {
  const BiometricCancelled();
}

/// Unlocking without typing the master password: the vault's password-derived key is kept
/// behind the device's biometrics (Windows Hello, Face ID / Touch ID, fingerprint / face).
abstract interface class Biometrics {
  Future<bool> isAvailable();

  /// Stores [secret] behind biometrics (the user confirms). False when cancelled.
  Future<bool> enable(String secret, {required String prompt});

  /// The stored secret after the user confirms. Null when it is gone or no longer valid (for
  /// example, biometrics were re-enrolled). Throws [BiometricCancelled].
  Future<String?> unlock({required String prompt});

  Future<void> disable();
}

Biometrics? platformBiometrics(DeviceSecrets secrets) {
  if (Platform.isWindows) return _WindowsHello(secrets);
  if (Platform.isAndroid || Platform.isIOS) return _NativeBiometrics();
  return null;
}

/// Windows Hello signs a fixed challenge with a key only this app uses; the signature becomes
/// the key that encrypts the secret, which is stored with Windows Data Protection.
final class _WindowsHello implements Biometrics {
  _WindowsHello(this._secrets);

  final DeviceSecrets _secrets;
  static const _channel = MethodChannel('password_bank/windows_hello');
  static const _storeName = 'biometric-secret-v2';
  static const _associatedData = 'password-bank/v2/windows-hello-secret';

  Uint8List _keyFrom(Uint8List signature) =>
      hkdfSha256(signature, info: utf8.encode('password-bank/v2/windows-hello-key'));

  Future<Uint8List?> _sign({required bool create}) async {
    try {
      final signature = await _channel.invokeMethod<Uint8List>('sign', {'create': create});
      // Platform messages arrive in read-only memory: copy it, so it can be wiped after use.
      return signature == null ? null : Uint8List.fromList(signature);
    } on PlatformException catch (error) {
      if (error.code == 'cancelled' || error.code == 'prefers_password') {
        throw const BiometricCancelled();
      }
      rethrow;
    }
  }

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> enable(String secret, {required String prompt}) async {
    final Uint8List? signature;
    try {
      signature = await _sign(create: true);
    } on BiometricCancelled {
      return false;
    }
    if (signature == null || signature.isEmpty) return false;
    final key = _keyFrom(signature);
    try {
      final sealed = encryptString(key, secret, associatedData: _associatedData);
      await _secrets.write(_storeName, Uint8List.fromList(utf8.encode(sealed)));
      return true;
    } finally {
      wipe(key);
      wipe(signature);
    }
  }

  @override
  Future<String?> unlock({required String prompt}) async {
    final stored = await _secrets.read(_storeName);
    if (stored == null) return null;
    final signature = await _sign(create: false);
    if (signature == null) return null;
    final key = _keyFrom(signature);
    try {
      return decryptString(key, utf8.decode(stored), associatedData: _associatedData);
    } on PasswordBankException {
      return null; // A different Hello key (e.g. Hello was set up again).
    } on FormatException {
      return null;
    } finally {
      wipe(key);
      wipe(signature);
    }
  }

  @override
  Future<void> disable() async {
    await _secrets.delete(_storeName);
    try {
      await _channel.invokeMethod<void>('delete');
    } catch (_) {}
  }
}

/// Android (BiometricPrompt + Keystore key that requires authentication) and iOS (Keychain item
/// that requires Face ID / Touch ID), implemented in the platform code.
final class _NativeBiometrics implements Biometrics {
  static const _channel = MethodChannel('password_bank/biometrics');

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> enable(String secret, {required String prompt}) async {
    try {
      return await _channel.invokeMethod<bool>('enable', {'secret': secret, 'prompt': prompt}) ??
          false;
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') return false;
      rethrow;
    }
  }

  @override
  Future<String?> unlock({required String prompt}) async {
    try {
      return await _channel.invokeMethod<String>('unlock', {'prompt': prompt});
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') throw const BiometricCancelled();
      if (error.code == 'invalidated') return null;
      rethrow;
    }
  }

  @override
  Future<void> disable() async {
    try {
      await _channel.invokeMethod<void>('disable');
    } catch (_) {}
  }
}
