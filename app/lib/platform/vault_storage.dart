import 'dart:io';
import 'dart:typed_data';

import 'package:password_bank_core/password_bank_core.dart';

import 'atomic_file.dart';
import 'device_secrets.dart';

enum StorageNotice {
  /// The device key is gone (e.g. the app data was restored onto another computer), so the
  /// vault stored here can never be read again. Open an exported copy.
  deviceKeyLost,

  /// The stored vault file is damaged.
  unreadable,
}

/// Storage for the local vault: one file per key in the app's private folder. The vault file is
/// encrypted once more with a random device key that never leaves this device, so a backup or
/// a copy of the app's folder can't be attacked offline — only a vault file the user exported
/// on purpose can. Every write is atomic and keeps the previous copy.
final class VaultFileStorage implements KeyValueStorage {
  VaultFileStorage(this._folder, this._secrets);

  final Directory _folder;
  final DeviceSecrets _secrets;
  Uint8List? _deviceKey;
  StorageNotice? _notice;

  static const _deviceKeyName = 'device-key-v2';
  static const _encrypted = {VaultStorageKeys.file, VaultStorageKeys.corrupt};

  /// Why a vault stored on this device could not be opened (reported once).
  StorageNotice? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  File _main(String key) => File('${_folder.path}${Platform.pathSeparator}$key');

  List<File> _candidates(String key) {
    final main = _main(key);
    final temporary = leftoverTemporaryFiles(main).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    return [
      main,
      File('${main.path}.bak'),
      ...temporary,
    ].where((file) => file.existsSync()).toList();
  }

  void _setAside(List<File> files) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    for (final file in files) {
      try {
        file.renameSync('${file.path}.unreadable-$stamp');
      } catch (_) {
        // It is never read again once a newer vault is written.
      }
    }
  }

  Future<Uint8List> _key() async {
    final cached = _deviceKey;
    if (cached != null) return cached;
    final stored = await _secrets.read(_deviceKeyName);
    if (stored != null && stored.length == keyLength) return _deviceKey = stored;
    final orphaned = [for (final key in _encrypted) ..._candidates(key)];
    if (orphaned.isNotEmpty) {
      _setAside(orphaned);
      _notice = StorageNotice.deviceKeyLost;
    }
    final created = randomBytes(keyLength);
    await _secrets.write(_deviceKeyName, created);
    final check = await _secrets.read(_deviceKeyName);
    if (check == null || !bytesEqual(check, created)) {
      throw PasswordBankException(ErrorCode.storage, 'The device key could not be stored');
    }
    return _deviceKey = created;
  }

  String _associatedData(String key) => 'password-bank/v2/device-storage/$key';

  @override
  Future<String?> getItem(String key) async {
    final candidates = _candidates(key);
    if (!_encrypted.contains(key)) {
      for (final file in candidates) {
        try {
          return await file.readAsString();
        } catch (_) {
          continue;
        }
      }
      return null;
    }
    final deviceKey = await _key();
    final readable = _candidates(key);
    for (final file in readable) {
      try {
        final value = decryptString(
          deviceKey,
          await file.readAsString(),
          associatedData: _associatedData(key),
        );
        if (file.path != _main(key).path) await file.copy(_main(key).path);
        return value;
      } catch (_) {
        continue; // Interrupted write or damaged copy: try the next one.
      }
    }
    if (readable.isNotEmpty) {
      _setAside(readable);
      _notice ??= StorageNotice.unreadable;
    }
    return null;
  }

  @override
  Future<void> setItem(String key, String value) async {
    final content = _encrypted.contains(key)
        ? encryptString(await _key(), value, associatedData: _associatedData(key))
        : value;
    await writeFileAtomically(_main(key), content);
    for (final leftover in leftoverTemporaryFiles(_main(key))) {
      try {
        leftover.deleteSync();
      } catch (_) {}
    }
  }

  @override
  Future<void> removeItem(String key) async {
    for (final file in [
      _main(key),
      File('${_main(key).path}.bak'),
      ...leftoverTemporaryFiles(_main(key)),
    ]) {
      if (await file.exists()) await file.delete();
    }
  }
}
