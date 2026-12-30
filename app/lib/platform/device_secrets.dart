import 'dart:io';

import 'package:flutter/services.dart';
import 'package:password_bank_core/password_bank_core.dart';

import 'atomic_file.dart';
import 'dpapi.dart';

/// Small secrets that never leave this device: Windows Data Protection, the iOS/macOS Keychain,
/// the Android Keystore, or the Secret Service on Linux.
abstract interface class DeviceSecrets {
  Future<Uint8List?> read(String name);
  Future<void> write(String name, Uint8List value);
  Future<void> delete(String name);
}

DeviceSecrets platformDeviceSecrets(Directory folder) {
  if (Platform.isWindows) return _WindowsSecrets(folder);
  if (Platform.isLinux) return _LinuxSecrets(folder);
  return _ChannelSecrets();
}

/// The desktop keyring when there is one; otherwise a file only this user can read (some
/// minimal desktops have no Secret Service).
final class _LinuxSecrets implements DeviceSecrets {
  _LinuxSecrets(this._folder);
  final Directory _folder;
  final _keyring = _ChannelSecrets();

  File _file(String name) => File('${_folder.path}/$name.secret');

  @override
  Future<Uint8List?> read(String name) async {
    try {
      final value = await _keyring.read(name);
      if (value != null) return value;
    } on PlatformException {
      // No keyring: use the file below.
    }
    final file = _file(name);
    if (!await file.exists()) return null;
    try {
      return fromBase64((await file.readAsString()).trim());
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(String name, Uint8List value) async {
    try {
      await _keyring.write(name, value);
      if (await _file(name).exists()) await _file(name).delete();
      return;
    } on PlatformException {
      // No keyring: fall back to a private file.
    }
    final file = _file(name);
    // The folder first, so the file is never readable by others, not even while being written.
    await Process.run('chmod', ['700', _folder.path]);
    await writeFileAtomically(file, toBase64(value), keepBackup: false);
    await Process.run('chmod', ['600', file.path]);
  }

  @override
  Future<void> delete(String name) async {
    try {
      await _keyring.delete(name);
    } on PlatformException {
      // Nothing in the keyring.
    }
    if (await _file(name).exists()) await _file(name).delete();
  }
}

final class _WindowsSecrets implements DeviceSecrets {
  _WindowsSecrets(this._folder);
  final Directory _folder;

  File _file(String name) => File('${_folder.path}${Platform.pathSeparator}$name.dpapi');

  @override
  Future<Uint8List?> read(String name) async {
    final file = _file(name);
    if (!await file.exists()) return null;
    try {
      return dpapiUnprotect(fromBase64((await file.readAsString()).trim()));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String name, Uint8List value) =>
      writeFileAtomically(_file(name), toBase64(dpapiProtect(value)), keepBackup: false);

  @override
  Future<void> delete(String name) async {
    final file = _file(name);
    if (await file.exists()) await file.delete();
  }
}

/// macOS, iOS, Android and Linux: implemented natively in the app's platform code.
final class _ChannelSecrets implements DeviceSecrets {
  static const _channel = MethodChannel('password_bank/secrets');

  @override
  Future<Uint8List?> read(String name) async {
    final value = await _channel.invokeMethod<String>('read', {'name': name});
    return value == null ? null : fromBase64(value);
  }

  @override
  Future<void> write(String name, Uint8List value) =>
      _channel.invokeMethod<void>('write', {'name': name, 'value': toBase64(value)});

  @override
  Future<void> delete(String name) => _channel.invokeMethod<void>('delete', {'name': name});
}
