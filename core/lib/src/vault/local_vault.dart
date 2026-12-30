import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../crypto/aead.dart';
import '../crypto/kdf.dart';
import '../crypto/keys.dart';
import '../crypto/random.dart';
import '../encoding.dart';
import '../errors.dart';
import '../storage.dart';
import '../time.dart';
import '../validation.dart';
import 'item.dart';
import 'merge.dart';
import 'settings.dart';
import 'vault_file.dart';

enum VaultStatus { initializing, empty, locked, unlocked }

final class VaultState {
  const VaultState({
    this.status = VaultStatus.initializing,
    this.vaultId,
    this.items = const [],
    this.categories = const [],
    this.settings = const VaultSettings(),
    this.recoveryKeyConfirmed = true,
    this.modifiedAt,
    this.lastExportedAt,
  });

  /// `empty`: no vault on this device yet (create one or open a vault file).
  final VaultStatus status;
  final String? vaultId;

  /// Decrypted entries including the recycle bin. Empty unless unlocked.
  final List<VaultItem> items;

  /// The user's categories (not deleted). Empty unless unlocked.
  final List<VaultCategory> categories;

  /// The vault's settings while unlocked; the last known copy otherwise (for the lock screen).
  final VaultSettings settings;

  /// False while the user hasn't confirmed saving the current recovery key.
  final bool recoveryKeyConfirmed;

  /// Last change on this device.
  final String? modifiedAt;

  /// Last time the vault file was exported (or backed up) from this device.
  final String? lastExportedAt;

  VaultState copyWith({
    VaultStatus? status,
    String? Function()? vaultId,
    List<VaultItem>? items,
    List<VaultCategory>? categories,
    VaultSettings? settings,
    bool? recoveryKeyConfirmed,
    String? Function()? modifiedAt,
    String? Function()? lastExportedAt,
  }) => VaultState(
    status: status ?? this.status,
    vaultId: vaultId == null ? this.vaultId : vaultId(),
    items: items ?? this.items,
    categories: categories ?? this.categories,
    settings: settings ?? this.settings,
    recoveryKeyConfirmed: recoveryKeyConfirmed ?? this.recoveryKeyConfirmed,
    modifiedAt: modifiedAt == null ? this.modifiedAt : modifiedAt(),
    lastExportedAt: lastExportedAt == null ? this.lastExportedAt : lastExportedAt(),
  );
}

enum ExportReminder { none, neverExported, unexportedChanges }

/// Whether to remind the user to export: other devices (and a restore after losing this one)
/// only get changes through the file.
ExportReminder exportReminder(VaultState state) {
  final exported = state.lastExportedAt == null ? null : parseTimestamp(state.lastExportedAt);
  if (exported == null) {
    return state.items.isNotEmpty ? ExportReminder.neverExported : ExportReminder.none;
  }
  final modified = state.modifiedAt == null ? null : parseTimestamp(state.modifiedAt);
  return modified != null && modified > exported
      ? ExportReminder.unexportedChanges
      : ExportReminder.none;
}

final class VaultFileInfo {
  const VaultFileInfo({
    required this.vaultId,
    required this.sameVault,
    required this.needsPassword,
    required this.outdated,
  });

  final String vaultId;

  /// The file is a copy of the vault on this device (older, newer or the same).
  final bool sameVault;

  /// Ask for the file's password (or recovery key) before importing.
  final bool needsPassword;

  /// Made before this vault's password or recovery key last changed. Only its missing entries can
  /// be added (`addOnlyIfOutdated`), with the password it had back then.
  final bool outdated;
}

final class ImportVaultFileResult {
  const ImportVaultFileResult({
    required this.stats,
    required this.sameVault,
    required this.keysReplaced,
    required this.addedOnly,
  });

  final MergeStats stats;
  final bool sameVault;

  /// The file had newer credentials (changed on another device), which now protect this copy
  /// too. Biometric unlock must be set up again.
  final bool keysReplaced;

  /// Only missing entries were added (another vault, or an old copy of this one).
  final bool addedOnly;
}

final class ImportItemsResult {
  const ImportItemsResult(this.added, this.duplicates);
  final int added;

  /// Skipped because an identical entry already exists.
  final int duplicates;
}

abstract final class VaultStorageKeys {
  static const file = 'vault-file.v2';
  static const meta = 'vault-meta.v2';

  /// An unreadable local vault is moved here instead of being overwritten.
  static const corrupt = 'vault-file.corrupt.v2';
}

final class _Unlocked {
  _Unlocked(this.header, this.vaultKey, this.document);
  final VaultHeader header;
  final Uint8List vaultKey;
  final VaultDocument document;
}

final class _Change<T> {
  _Change(this.document, this.result, {this.header, this.vaultKey});
  final VaultDocument document;
  final VaultHeader? header;

  /// A new vault key (new generation); [header] must match it.
  final Uint8List? vaultKey;
  final T result;
}

final class _Credentials {
  _Credentials(this.passwordKey, this.salt, this.kdf, this.recoveryKey);
  final Uint8List passwordKey;
  final String salt;
  final KdfParams kdf;
  final String recoveryKey;
}

enum _Relation { same, newer, fork, foreign, outdated }

void _assertStrongPassword(String password) {
  if (!isAcceptableMasterPassword(password)) {
    throw PasswordBankException(ErrorCode.weakPassword);
  }
}

/// The vault on this device. There is no server: the encrypted vault file is kept in local
/// storage, and copies move between devices as exported files, which merge entry by entry.
///
/// - The master password, the derived keys and the vault key never leave memory.
/// - Every change re-encrypts and stores the whole file, so storage only ever holds ciphertext.
/// - Every credential change creates a new vault key (a new generation), so an old password or
///   recovery key can't open or forge copies made afterwards.
final class LocalVault {
  LocalVault({
    required KeyValueStorage storage,
    KdfParams kdf = defaultKdfParams,
    DateTime Function()? now,
  }) : _storage = storage, // ignore: prefer_initializing_formals
       _kdf = kdf, // ignore: prefer_initializing_formals
       _now = now ?? DateTime.now;

  final KeyValueStorage _storage;
  final KdfParams _kdf;
  final DateTime Function() _now;
  final _listeners = <void Function()>{};

  VaultState _state = const VaultState();
  VaultHeader? _header;

  /// The stored file text we last read or wrote; anything else in storage came from elsewhere.
  String? _storedText;
  _Unlocked? _unlocked;

  /// Password-derived key, kept for biometric unlock. Null if unknown (see keysReplaced).
  Uint8List? _passwordKey;
  Future<void> _queue = Future.value();

  /// Incremented by lock() and removal; slow operations compare it before touching state.
  int _epoch = 0;

  // ---- observable state ----------------------------------------------------------------

  VaultState get state => _state;

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _setState(VaultState next) {
    _state = next;
    for (final listener in [..._listeners]) {
      listener();
    }
  }

  // ---- lifecycle -----------------------------------------------------------------------

  /// Loads the vault's state from storage. Also ends a session (the vault ends up locked).
  Future<void> init() async {
    _epoch++;
    _forgetKeys();
    await _load();
  }

  Future<void> _load() async {
    final text = await _storage.getItem(VaultStorageKeys.file);
    final meta = await _readMeta();
    VaultHeader? header;
    if (text != null) {
      try {
        header = parseVaultFile(text).header;
      } on PasswordBankException {
        // Unreadable: keep it aside rather than letting a new vault overwrite it.
        await _storage.setItem(VaultStorageKeys.corrupt, text);
        await _storage.removeItem(VaultStorageKeys.file);
      }
    }
    _header = header;
    _storedText = header == null ? null : text;
    _setState(
      VaultState(
        status: header == null ? VaultStatus.empty : VaultStatus.locked,
        vaultId: header?.vaultId,
        settings: meta.settings,
        modifiedAt: header == null ? null : meta.modifiedAt,
        lastExportedAt: header == null ? null : meta.lastExportedAt,
      ),
    );
  }

  /// Creates a new, empty vault on this device. Show the returned recovery key exactly once.
  Future<String> createVault(String password) async {
    _requireNoVault();
    _assertStrongPassword(password);
    final vaultId = randomUuid();
    final vaultKey = randomBytes(keyLength);
    final salt = toBase64(randomBytes(saltLength));
    final passwordKey = await derivePasswordKey(password, salt, _kdf);
    final recoveryKey = generateRecoveryKey();
    final header = VaultHeader(
      vaultId: vaultId,
      generation: 1,
      kdf: _kdf,
      salt: salt,
      passwordSlot: wrapVaultKey(vaultKey, passwordKey, vaultId, KeySlot.password),
      recoverySlot: wrapVaultKey(
        vaultKey,
        deriveRecoveryWrappingKey(recoveryKey),
        vaultId,
        KeySlot.recovery,
      ),
    );
    final document = VaultDocument(
      items: const [],
      tombstones: const [],
      keyHistory: const [],
      // Choices made before the vault existed (language, theme) carry over.
      settings: _state.settings,
      recoveryKeyConfirmed: false,
      savedAt: _nowIso(),
    );
    await _adoptAsLocalVault(header, vaultKey, document, passwordKey);
    return recoveryKey;
  }

  /// Uses a vault file (exported on this or another device) as this device's vault: entries,
  /// recycle bin and settings come back exactly as they were.
  Future<void> openVaultFile(String text, String password) async {
    _requireNoVault();
    final file = parseVaultFile(text);
    final passwordKey = await derivePasswordKey(password, file.header.salt, file.header.kdf);
    final Uint8List vaultKey;
    final VaultDocument document;
    try {
      vaultKey = unwrapVaultKey(
        file.header.passwordSlot,
        passwordKey,
        file.header.vaultId,
        KeySlot.password,
      );
      document = openVaultPayload(file, vaultKey);
    } catch (_) {
      wipe(passwordKey);
      rethrow;
    }
    await _adoptAsLocalVault(
      file.header,
      vaultKey,
      clampFutureTimestamps(document, _now()),
      passwordKey,
    );
  }

  /// Unlocks the vault with the master password (Argon2id, deliberately slow).
  Future<void> unlock(String password) async {
    final epoch = _epoch;
    final header = await _currentHeader();
    final passwordKey = await derivePasswordKey(password, header.salt, header.kdf);
    await _completeUnlock(passwordKey, epoch);
  }

  /// Secret to keep behind biometrics: the password-derived key. It stops working by itself
  /// when the password changes.
  String getBiometricUnlockSecret() {
    _requireUnlocked();
    final key = _passwordKey;
    if (key == null) {
      throw PasswordBankException(ErrorCode.vaultLocked, 'Unlock with the master password first');
    }
    return toBase64(key);
  }

  /// Throws [ErrorCode.invalidPassword] when the secret is stale (e.g. the password changed).
  Future<void> unlockWithBiometricSecret(String secret) async {
    final epoch = _epoch;
    await _currentHeader();
    final Uint8List passwordKey;
    try {
      passwordKey = fromBase64(secret);
    } on FormatException {
      throw PasswordBankException(ErrorCode.invalidPassword);
    }
    if (passwordKey.length != keyLength) throw PasswordBankException(ErrorCode.invalidPassword);
    await _completeUnlock(passwordKey, epoch);
  }

  void lock() {
    _epoch++;
    _forgetKeys();
    if (_header != null) {
      _setState(
        _state.copyWith(
          status: VaultStatus.locked,
          items: const [],
          categories: const [],
          recoveryKeyConfirmed: true,
        ),
      );
    }
  }

  /// Sets a new master password with the recovery key, for the vault on this device or (when the
  /// device has none) for a vault file. The vault gets a new key and a new recovery key, which
  /// must be shown to the user.
  Future<String> recover({
    required String recoveryKey,
    required String newPassword,
    String? fileText,
  }) async {
    _assertStrongPassword(newPassword);
    final String source;
    if (fileText != null) {
      _requireNoVault();
      source = fileText;
    } else {
      await _currentHeader();
      source = _storedText!;
    }
    final file = parseVaultFile(source);
    final oldKey = unwrapVaultKey(
      file.header.recoverySlot,
      deriveRecoveryWrappingKey(recoveryKey),
      file.header.vaultId,
      KeySlot.recovery,
    );
    final VaultDocument document;
    final _Credentials credentials;
    try {
      document = clampFutureTimestamps(openVaultPayload(file, oldKey), _now());
      credentials = await _newCredentials(newPassword);
    } catch (_) {
      wipe(oldKey);
      rethrow;
    }
    final next = _nextGeneration(file.header, document, oldKey, credentials);
    wipe(oldKey);

    if (fileText != null) {
      await _adoptAsLocalVault(next.header, next.vaultKey, next.document, credentials.passwordKey);
      return credentials.recoveryKey;
    }

    final epoch = ++_epoch;
    final VaultDocument saved;
    try {
      saved = await _exclusive(() async {
        final latest = await _storage.getItem(VaultStorageKeys.file);
        if (latest != source) {
          await _load();
          throw PasswordBankException(ErrorCode.vaultLocked, 'The vault changed during recovery');
        }
        return _writeFile(next.header, next.vaultKey, next.document);
      });
    } catch (_) {
      wipe(next.vaultKey);
      wipe(credentials.passwordKey);
      rethrow;
    }
    if (epoch != _epoch) {
      // Locked meanwhile: the new credentials are stored, but the session stays locked.
      wipe(next.vaultKey);
      wipe(credentials.passwordKey);
    } else {
      _forgetKeys();
      _unlocked = _Unlocked(next.header, next.vaultKey, saved);
      _passwordKey = credentials.passwordKey;
      _setUnlockedState(saved, next.header);
    }
    return credentials.recoveryKey;
  }

  /// Deletes the vault from this device. Anything not exported first is gone for good.
  Future<void> removeLocalVault() async {
    _epoch++;
    await _exclusive(() async {
      for (final key in [VaultStorageKeys.file, VaultStorageKeys.corrupt]) {
        await _storage.removeItem(key);
      }
      final meta = await _readMeta();
      await _writeMeta(_Meta(settings: meta.settings));
    });
    _forgetKeys();
    _header = null;
    _storedText = null;
    _setState(VaultState(status: VaultStatus.empty, settings: _state.settings));
  }

  // ---- credentials (vault must be unlocked) ----------------------------------------------

  /// Sets a new master password. The vault gets a new key and a new recovery key (the old one
  /// could only open the old key), which must be shown to the user.
  Future<String> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final epoch = _epoch;
    _requireUnlocked();
    _assertStrongPassword(newPassword);
    wipe(await _checkPassword(currentPassword));
    final credentials = await _newCredentials(newPassword);
    if (epoch != _epoch) {
      wipe(credentials.passwordKey);
      throw PasswordBankException(ErrorCode.vaultLocked);
    }
    try {
      await _rotate(credentials);
    } catch (_) {
      wipe(credentials.passwordKey);
      rethrow;
    }
    _adoptPasswordKey(credentials.passwordKey, epoch);
    return credentials.recoveryKey;
  }

  /// Replaces the recovery key; the previous one stops working (also for copies made from now
  /// on). Show the new one once.
  Future<String> rotateRecoveryKey(String currentPassword) async {
    final epoch = _epoch;
    final header = _requireUnlocked().header;
    final passwordKey = await _checkPassword(currentPassword);
    final credentials = _Credentials(passwordKey, header.salt, header.kdf, generateRecoveryKey());
    try {
      await _rotate(credentials);
    } catch (_) {
      wipe(passwordKey);
      rethrow;
    }
    _adoptPasswordKey(passwordKey, epoch);
    return credentials.recoveryKey;
  }

  /// The user saved the recovery key shown after the last credential change.
  Future<void> confirmRecoveryKey() =>
      _commit((document, _, _) => _Change(document.copyWith(recoveryKeyConfirmed: true), null));

  /// Throws [ErrorCode.invalidPassword] unless [password] is the current master password.
  Future<void> verifyPassword(String password) async => wipe(await _checkPassword(password));

  // ---- vault file exchange ---------------------------------------------------------------

  /// The encrypted vault file, ready to be saved. Call [markExported] once it was written.
  Future<({String text, String fileName})> exportVaultFile() async {
    _requireUnlocked();
    final text = await _exclusive(() async {
      await _checkStored();
      return _storedText!;
    });
    return (text: text, fileName: vaultFileName(_now()));
  }

  /// Records a successful export or backup (clears the "not exported" reminder).
  Future<void> markExported() async {
    final at = _nowIso();
    await _exclusive(() async {
      final meta = await _readMeta();
      await _writeMeta(meta.copyWith(lastExportedAt: () => at));
    });
    _setState(_state.copyWith(lastExportedAt: () => at));
  }

  /// Looks at a vault file before importing it (no decryption).
  VaultFileInfo inspectVaultFile(String text) {
    final header = parseVaultFile(text).header;
    final current = _header;
    final sameVault = current?.vaultId == header.vaultId;
    final outdated = sameVault && header.generation < current!.generation;
    final sameGeneration = sameVault && header.generation == current!.generation;
    final reusablePassword =
        sameVault && _passwordKey != null && header.samePasswordDerivation(current!);
    return VaultFileInfo(
      vaultId: header.vaultId,
      sameVault: sameVault,
      needsPassword: outdated || (!sameGeneration && !reusablePassword),
      outdated: outdated,
    );
  }

  /// Merges a vault file into this device's vault:
  /// - another copy of the same vault is merged entry by entry (settings: the newer win);
  /// - a copy with newer credentials is adopted only if it descends from this vault (it lists
  ///   this vault's current key), which only someone able to open this vault could produce;
  /// - a copy made before this vault's credentials changed is refused ([ErrorCode.outdatedVaultFile])
  ///   unless [addOnlyIfOutdated]: then only its missing entries are added;
  /// - a different vault only adds entries this vault doesn't have.
  /// [ErrorCode.invalidPassword] without [password]/[recoveryKey] means: ask for the file's.
  Future<ImportVaultFileResult> importVaultFile(
    String text, {
    String? password,
    String? recoveryKey,
    bool addOnlyIfOutdated = false,
  }) async {
    final epoch = _epoch;
    final unlocked = _requireUnlocked();
    final current = unlocked.header;
    final vaultKey = unlocked.vaultKey;
    final file = parseVaultFile(text);
    final sameVault = file.header.vaultId == current.vaultId;
    final outdated = sameVault && file.header.generation < current.generation;
    if (outdated && !addOnlyIfOutdated) throw PasswordBankException(ErrorCode.outdatedVaultFile);
    final secretGiven = password != null || recoveryKey != null;

    late _Relation relation;
    late VaultDocument incoming;
    Uint8List? fileKey;
    Uint8List? filePasswordKey;
    void discardFileSecrets() {
      wipe(fileKey);
      if (filePasswordKey != null && !identical(filePasswordKey, _passwordKey)) {
        wipe(filePasswordKey);
      }
    }

    if (sameVault && file.header.generation == current.generation && !secretGiven) {
      try {
        incoming = openVaultPayload(file, vaultKey);
      } on PasswordBankException catch (error) {
        // Same generation, other key: credentials were changed separately on two devices.
        if (error.code == ErrorCode.invalidVaultFile) {
          throw PasswordBankException(ErrorCode.invalidPassword);
        }
        rethrow;
      }
      relation = _Relation.same;
    } else {
      if (outdated && !secretGiven) throw PasswordBankException(ErrorCode.invalidPassword);
      try {
        if (recoveryKey != null) {
          fileKey = unwrapVaultKey(
            file.header.recoverySlot,
            deriveRecoveryWrappingKey(recoveryKey),
            file.header.vaultId,
            KeySlot.recovery,
          );
        } else {
          if (password != null) {
            filePasswordKey = await derivePasswordKey(password, file.header.salt, file.header.kdf);
          } else if (sameVault &&
              _passwordKey != null &&
              file.header.samePasswordDerivation(current)) {
            filePasswordKey = _passwordKey;
          } else {
            throw PasswordBankException(ErrorCode.invalidPassword);
          }
          fileKey = unwrapVaultKey(
            file.header.passwordSlot,
            filePasswordKey!,
            file.header.vaultId,
            KeySlot.password,
          );
        }
        incoming = openVaultPayload(file, fileKey);
      } catch (_) {
        discardFileSecrets();
        rethrow;
      }
      if (!sameVault) {
        relation = _Relation.foreign;
      } else if (outdated) {
        relation = _Relation.outdated;
      } else if (file.header.generation == current.generation) {
        relation = bytesEqual(fileKey, vaultKey) ? _Relation.same : _Relation.fork;
      } else {
        final ours = previousKey(incoming, current.generation);
        relation = ours != null && bytesEqual(ours, vaultKey) ? _Relation.newer : _Relation.fork;
        wipe(ours);
      }
    }
    incoming = clampFutureTimestamps(incoming, _now());
    if (epoch != _epoch) {
      discardFileSecrets();
      throw PasswordBankException(ErrorCode.vaultLocked);
    }

    final addOnly = relation == _Relation.foreign || relation == _Relation.outdated;
    final adopt = relation == _Relation.newer;
    final ImportVaultFileResult result;
    try {
      result = await _commit<ImportVaultFileResult>((document, header, _) {
        if (header.generation != current.generation) {
          throw PasswordBankException(ErrorCode.vaultLocked);
        }
        final merged = mergeVaults(document, incoming, addOnly: addOnly);
        final confirmed = switch (relation) {
          _Relation.newer => incoming.recoveryKeyConfirmed,
          _Relation.same => document.recoveryKeyConfirmed || incoming.recoveryKeyConfirmed,
          _ => document.recoveryKeyConfirmed,
        };
        return _Change(
          document.copyWith(
            items: merged.items,
            tombstones: merged.tombstones,
            settings: merged.settings,
            categories: merged.categories,
            keyHistory: adopt ? incoming.keyHistory : null,
            recoveryKeyConfirmed: confirmed,
          ),
          ImportVaultFileResult(
            stats: merged.stats,
            sameVault: relation != _Relation.foreign,
            keysReplaced: adopt,
            addedOnly: addOnly,
          ),
          header: adopt ? file.header : null,
          vaultKey: adopt ? fileKey : null,
        );
      });
    } catch (_) {
      discardFileSecrets();
      rethrow;
    }

    if (result.keysReplaced) {
      // The file's key now protects this vault (commit keeps it, or wipes it if locked meanwhile).
      if (!identical(filePasswordKey, _passwordKey)) {
        if (epoch == _epoch) {
          wipe(_passwordKey);
          // Null if opened with the recovery key: biometrics then need a password unlock first.
          _passwordKey = filePasswordKey;
        } else {
          wipe(filePasswordKey);
        }
      }
    } else {
      discardFileSecrets();
    }
    return result;
  }

  // ---- entries ---------------------------------------------------------------------------

  VaultItem? getItem(String id) {
    for (final item in _state.items) {
      if (item.id == id) return item;
    }
    return null;
  }

  Future<VaultItem> createItem(VaultItemData input) async {
    final data = input.validated();
    return _commit((document, _, _) {
      if (document.items.length >= maxVaultItems) throw PasswordBankException(ErrorCode.vaultFull);
      final now = _nowIso();
      final item = VaultItem(
        id: randomUuid(),
        createdAt: now,
        updatedAt: now,
        deletedAt: null,
        data: data,
      );
      return _Change(document.copyWith(items: [...document.items, item]), item);
    });
  }

  Future<VaultItem> updateItem(String id, VaultItemData input) async {
    final data = input.validated();
    return _changeItem(id, (item) => item.copyWith(data: data));
  }

  Future<VaultItem> setFavorite(String id, bool favorite) =>
      _changeItem(id, (item) => item.copyWith(data: item.data.copyWith(favorite: favorite)));

  /// Moves an entry to the recycle bin.
  Future<VaultItem> trashItem(String id) =>
      _changeItem(id, (item) => item.copyWith(deletedAt: _nowIso));

  Future<VaultItem> restoreItem(String id) =>
      _changeItem(id, (item) => item.copyWith(deletedAt: () => null));

  /// Deletes an entry permanently.
  Future<void> purgeItem(String id) => _commit((document, _, _) {
    if (!document.items.any((item) => item.id == id)) {
      throw PasswordBankException(ErrorCode.notFound);
    }
    return _Change(
      document.copyWith(
        items: document.items.where((item) => item.id != id).toList(),
        tombstones: [...document.tombstones, Tombstone(id, _nowIso())],
      ),
      null,
    );
  });

  /// Permanently deletes everything in the recycle bin; returns how many entries.
  Future<int> emptyTrash() => _commit((document, _, _) {
    final purgedAt = _nowIso();
    final trashed = document.items.where((item) => item.isTrashed).toList();
    return _Change(
      document.copyWith(
        items: document.items.where((item) => !item.isTrashed).toList(),
        tombstones: [
          ...document.tombstones,
          for (final item in trashed) Tombstone(item.id, purgedAt),
        ],
      ),
      trashed.length,
    );
  });

  /// Adds many entries at once (CSV import). Entries identical to one already in the vault (or
  /// earlier in the same import) are skipped, so importing the same file twice adds nothing.
  Future<ImportItemsResult> importItems(Iterable<VaultItemData> inputs) async {
    final data = [for (final input in inputs) input.validated()];
    String key(VaultItemData d) => jsonEncode([d.type, d.title, d.toJson()['fields'], d.notes]);
    return _commit((document, _, _) {
      final seen = {
        for (final item in document.items)
          if (!item.isTrashed) key(item.data),
      };
      final fresh = [
        for (final entry in data)
          if (seen.add(key(entry))) entry,
      ];
      if (document.items.length + fresh.length > maxVaultItems) {
        throw PasswordBankException(ErrorCode.vaultFull);
      }
      final now = _nowIso();
      final added = [
        for (final entry in fresh)
          VaultItem(id: randomUuid(), createdAt: now, updatedAt: now, deletedAt: null, data: entry),
      ];
      return _Change(
        document.copyWith(items: [...document.items, ...added]),
        ImportItemsResult(added.length, data.length - fresh.length),
      );
    });
  }

  // ---- categories ------------------------------------------------------------------------

  /// Creates a category; [color] is `#RRGGBB` or null.
  Future<VaultCategory> createCategory(String name, {String? color}) async {
    final trimmed = _checkCategory(name, color);
    return _commit((document, _, _) {
      if (document.categories.length >= VaultCategory.maxCategories) {
        throw PasswordBankException(ErrorCode.vaultFull);
      }
      final category = VaultCategory(
        id: randomUuid(),
        name: trimmed,
        color: color?.toUpperCase(),
        updatedAt: _nowIso(),
      );
      return _Change(document.copyWith(categories: [...document.categories, category]), category);
    });
  }

  Future<VaultCategory> updateCategory(String id, {required String name, String? color}) async {
    final trimmed = _checkCategory(name, color);
    return _changeCategory(
      id,
      (category) => category.copyWith(name: trimmed, color: () => color?.toUpperCase()),
    );
  }

  /// Deletes a category. Its entries stay, without a category.
  Future<void> deleteCategory(String id) =>
      _changeCategory(id, (category) => category.copyWith(deletedAt: _nowIso));

  String _checkCategory(String name, String? color) {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed.length > VaultCategory.maxName ||
        (color != null && !isHexColor(color))) {
      throw PasswordBankException(ErrorCode.validation, 'Invalid category');
    }
    return trimmed;
  }

  Future<VaultCategory> _changeCategory(String id, VaultCategory Function(VaultCategory) change) =>
      _commit((document, _, _) {
        VaultCategory? existing;
        for (final category in document.categories) {
          if (category.id == id && !category.isDeleted) existing = category;
        }
        if (existing == null) throw PasswordBankException(ErrorCode.notFound);
        final updated = change(existing).copyWith(updatedAt: _nextTimestamp(existing.updatedAt));
        return _Change(
          document.copyWith(
            categories: [for (final c in document.categories) c.id == id ? updated : c],
          ),
          updated,
        );
      });

  /// Plaintext data of all entries outside the recycle bin, for CSV export.
  List<VaultItemData> getExportableItems() {
    _requireUnlocked();
    return [
      for (final item in _state.items)
        if (!item.isTrashed) item.data,
    ];
  }

  // ---- settings ------------------------------------------------------------------------------

  /// Changes the settings: inside the vault while unlocked; before a vault exists (welcome
  /// screen) only on this device, and the new vault starts with them.
  Future<void> updateSettings(VaultSettings Function(VaultSettings current) change) async {
    if (_state.status == VaultStatus.empty) {
      final settings = change(_state.settings).sanitized();
      await _exclusive(() async {
        final meta = await _readMeta();
        await _writeMeta(meta.copyWith(settings: settings));
      });
      _setState(_state.copyWith(settings: settings));
      return;
    }
    await _commit((document, _, _) {
      final changed = change(document.settings);
      final settings = changed.copyWith(updatedAt: _nextTimestamp(document.settings.updatedAt));
      return _Change(document.copyWith(settings: settings), null);
    });
  }

  // ---- internals -----------------------------------------------------------------------------

  String _nowIso() => isoTimestamp(_now());

  /// A strictly newer timestamp than [previous], even if the clock went backwards.
  String _nextTimestamp(String? previous) {
    final now = _now().toUtc().millisecondsSinceEpoch;
    final after = previous == null ? 0 : timeOf(previous) + 1;
    return isoTimestamp(
      DateTime.fromMillisecondsSinceEpoch(now > after ? now : after, isUtc: true),
    );
  }

  Future<VaultItem> _changeItem(String id, VaultItem Function(VaultItem item) change) => _commit((
    document,
    _,
    _,
  ) {
    VaultItem? existing;
    for (final item in document.items) {
      if (item.id == id) existing = item;
    }
    if (existing == null) throw PasswordBankException(ErrorCode.notFound);
    final updated = change(existing).copyWith(updatedAt: _nextTimestamp(existing.updatedAt));
    return _Change(
      document.copyWith(items: [for (final item in document.items) item.id == id ? updated : item]),
      updated,
    );
  });

  /// Runs tasks one at a time.
  Future<T> _exclusive<T>(Future<T> Function() task) async {
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    try {
      await previous;
    } catch (_) {
      // The previous task's failure belongs to its caller.
    }
    try {
      return await task();
    } finally {
      done.complete();
    }
  }

  /// Applies a change to the current document and writes the re-encrypted file.
  Future<T> _commit<T>(
    _Change<T> Function(VaultDocument document, VaultHeader header, Uint8List vaultKey) change,
  ) {
    final epoch = _epoch;
    return _exclusive(() async {
      if (epoch != _epoch) throw PasswordBankException(ErrorCode.vaultLocked);
      _requireUnlocked();
      await _checkStored();
      if (epoch != _epoch) throw PasswordBankException(ErrorCode.vaultLocked);
      final current = _requireUnlocked();
      final next = change(current.document, current.header, current.vaultKey);
      final header = next.header ?? current.header;
      final key = next.vaultKey ?? current.vaultKey;
      final rotated = next.vaultKey != null && !identical(next.vaultKey, current.vaultKey);
      final VaultDocument saved;
      try {
        saved = await _writeFile(header, key, next.document);
      } catch (_) {
        if (rotated) wipe(next.vaultKey);
        rethrow;
      }
      // Locked while saving: the file is stored, but don't bring the keys back.
      if (epoch != _epoch) {
        if (rotated) wipe(next.vaultKey);
        return next.result;
      }
      if (rotated) wipe(current.vaultKey);
      _unlocked = _Unlocked(header, key, saved);
      _setUnlockedState(saved, header);
      return next.result;
    });
  }

  void _setUnlockedState(VaultDocument document, VaultHeader header) {
    _setState(
      _state.copyWith(
        status: VaultStatus.unlocked,
        vaultId: () => header.vaultId,
        items: List.unmodifiable(document.items),
        categories: List.unmodifiable(
          document.categories.where((category) => !category.isDeleted).toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
        ),
        settings: document.settings,
        recoveryKeyConfirmed: document.recoveryKeyConfirmed,
      ),
    );
  }

  /// Moves the vault to a new generation with a new vault key and the given credentials.
  Future<void> _rotate(_Credentials credentials) => _commit((document, header, vaultKey) {
    final next = _nextGeneration(header, document, vaultKey, credentials);
    return _Change(next.document, null, header: next.header, vaultKey: next.vaultKey);
  });

  ({VaultHeader header, Uint8List vaultKey, VaultDocument document}) _nextGeneration(
    VaultHeader header,
    VaultDocument document,
    Uint8List oldKey,
    _Credentials credentials,
  ) {
    final vaultKey = randomBytes(keyLength);
    final history = [
      ...document.keyHistory.where((previous) => previous.generation != header.generation),
      PreviousKey(header.generation, toBase64(oldKey)),
    ];
    final keyHistory = history.length > maxKeyHistory
        ? history.sublist(history.length - maxKeyHistory)
        : history;
    return (
      vaultKey: vaultKey,
      header: header.copyWith(
        generation: header.generation + 1,
        kdf: credentials.kdf,
        salt: credentials.salt,
        passwordSlot: wrapVaultKey(
          vaultKey,
          credentials.passwordKey,
          header.vaultId,
          KeySlot.password,
        ),
        recoverySlot: wrapVaultKey(
          vaultKey,
          deriveRecoveryWrappingKey(credentials.recoveryKey),
          header.vaultId,
          KeySlot.recovery,
        ),
      ),
      document: document.copyWith(keyHistory: keyHistory, recoveryKeyConfirmed: false),
    );
  }

  /// Keeps a password key for biometrics, unless the vault was locked meanwhile.
  void _adoptPasswordKey(Uint8List passwordKey, int epoch) {
    if (epoch != _epoch || _unlocked == null) {
      wipe(passwordKey);
      return;
    }
    if (!identical(_passwordKey, passwordKey)) wipe(_passwordKey);
    _passwordKey = passwordKey;
  }

  Future<VaultDocument> _writeFile(
    VaultHeader header,
    Uint8List vaultKey,
    VaultDocument document,
  ) async {
    final saved = document.copyWith(savedAt: _nowIso());
    final text = sealVaultFile(header, vaultKey, saved);
    try {
      await _storage.setItem(VaultStorageKeys.file, text);
    } catch (error) {
      throw PasswordBankException(
        ErrorCode.storage,
        'Could not save the vault',
        error.runtimeType.toString(),
      );
    }
    _storedText = text;
    _header = header;
    final meta = await _readMeta();
    await _writeMeta(meta.copyWith(modifiedAt: () => saved.savedAt, settings: saved.settings));
    _setState(_state.copyWith(vaultId: () => header.vaultId, modifiedAt: () => saved.savedAt));
    return saved;
  }

  /// The stored file must be the one this session wrote last; this app is the only writer, so
  /// anything else means storage was changed behind our back: never write over it.
  Future<void> _checkStored() async {
    final text = await _storage.getItem(VaultStorageKeys.file);
    if (text == _storedText) return;
    lock();
    await _load();
    throw PasswordBankException(
      text == null ? ErrorCode.noVault : ErrorCode.vaultLocked,
      'The stored vault changed',
    );
  }

  Future<void> _completeUnlock(Uint8List passwordKey, int epoch) => _exclusive(() async {
    final text = await _storage.getItem(VaultStorageKeys.file);
    if (text == null) {
      wipe(passwordKey);
      await init();
      throw PasswordBankException(ErrorCode.noVault);
    }
    final ParsedVaultFile file;
    final Uint8List vaultKey;
    final VaultDocument document;
    try {
      file = parseVaultFile(text);
      vaultKey = unwrapVaultKey(
        file.header.passwordSlot,
        passwordKey,
        file.header.vaultId,
        KeySlot.password,
      );
      document = openVaultPayload(file, vaultKey);
    } catch (_) {
      wipe(passwordKey);
      rethrow;
    }
    // Locked or removed while the key was being derived: don't resurrect the session.
    if (epoch != _epoch) {
      wipe(passwordKey);
      wipe(vaultKey);
      return;
    }
    _forgetKeys();
    _header = file.header;
    _storedText = text;
    _unlocked = _Unlocked(file.header, vaultKey, document);
    _passwordKey = passwordKey;
    final meta = await _readMeta();
    if (!meta.settings.sameValues(document.settings)) {
      await _writeMeta(meta.copyWith(settings: document.settings));
    }
    if (epoch != _epoch) return;
    _setUnlockedState(document, file.header);
  });

  Future<void> _adoptAsLocalVault(
    VaultHeader header,
    Uint8List vaultKey,
    VaultDocument document,
    Uint8List passwordKey,
  ) async {
    final epoch = ++_epoch;
    final VaultDocument saved;
    try {
      saved = await _exclusive(() async {
        if (await _storage.getItem(VaultStorageKeys.file) != null) {
          throw PasswordBankException(ErrorCode.vaultExists);
        }
        final meta = await _readMeta();
        await _writeMeta(meta.copyWith(lastExportedAt: () => null));
        return _writeFile(header, vaultKey, document);
      });
    } catch (_) {
      wipe(vaultKey);
      wipe(passwordKey);
      rethrow;
    }
    if (epoch != _epoch) {
      // Locked or removed meanwhile: the vault is stored, but stays locked.
      wipe(vaultKey);
      wipe(passwordKey);
      await _load();
      return;
    }
    _forgetKeys();
    _unlocked = _Unlocked(header, vaultKey, saved);
    _passwordKey = passwordKey;
    _setState(_state.copyWith(lastExportedAt: () => null));
    _setUnlockedState(saved, header);
  }

  Future<_Credentials> _newCredentials(String newPassword) async {
    final salt = toBase64(randomBytes(saltLength));
    return _Credentials(
      await derivePasswordKey(newPassword, salt, _kdf),
      salt,
      _kdf,
      generateRecoveryKey(),
    );
  }

  /// The key derived from [password]; throws invalidPassword unless it opens this vault.
  Future<Uint8List> _checkPassword(String password) async {
    final epoch = _epoch;
    final header = _requireUnlocked().header;
    final key = await derivePasswordKey(password, header.salt, header.kdf);
    if (epoch != _epoch) {
      wipe(key);
      throw PasswordBankException(ErrorCode.vaultLocked);
    }
    final unlocked = _requireUnlocked();
    Uint8List? unwrapped;
    try {
      unwrapped = unwrapVaultKey(header.passwordSlot, key, header.vaultId, KeySlot.password);
      if (!bytesEqual(unwrapped, unlocked.vaultKey)) {
        throw PasswordBankException(ErrorCode.invalidPassword);
      }
      return key;
    } catch (_) {
      wipe(key);
      rethrow;
    } finally {
      wipe(unwrapped);
    }
  }

  Future<VaultHeader> _currentHeader() async {
    final text = await _storage.getItem(VaultStorageKeys.file);
    if (text != _storedText) await _load();
    final header = _header;
    if (header == null) throw PasswordBankException(ErrorCode.noVault);
    return header;
  }

  void _forgetKeys() {
    wipe(_unlocked?.vaultKey);
    wipe(_passwordKey);
    _unlocked = null;
    _passwordKey = null;
  }

  void _requireNoVault() {
    if (_header != null ||
        _state.status == VaultStatus.locked ||
        _state.status == VaultStatus.unlocked) {
      throw PasswordBankException(ErrorCode.vaultExists);
    }
  }

  _Unlocked _requireUnlocked() {
    final unlocked = _unlocked;
    if (unlocked == null) {
      throw PasswordBankException(_header == null ? ErrorCode.noVault : ErrorCode.vaultLocked);
    }
    return unlocked;
  }

  Future<_Meta> _readMeta() async {
    final raw = await _storage.getItem(VaultStorageKeys.meta);
    if (raw == null) return const _Meta();
    try {
      return _Meta.fromJson(jsonDecode(raw));
    } on FormatException {
      return const _Meta();
    }
  }

  Future<void> _writeMeta(_Meta meta) =>
      _storage.setItem(VaultStorageKeys.meta, jsonEncode(meta.toJson()));
}

/// Non-secret, device-local information about the vault.
final class _Meta {
  const _Meta({this.modifiedAt, this.lastExportedAt, this.settings = const VaultSettings()});

  final String? modifiedAt;
  final String? lastExportedAt;

  /// Copy of the vault's settings for the lock screen (theme, language).
  final VaultSettings settings;

  _Meta copyWith({
    String? Function()? modifiedAt,
    String? Function()? lastExportedAt,
    VaultSettings? settings,
  }) => _Meta(
    modifiedAt: modifiedAt == null ? this.modifiedAt : modifiedAt(),
    lastExportedAt: lastExportedAt == null ? this.lastExportedAt : lastExportedAt(),
    settings: settings ?? this.settings,
  );

  Map<String, Object?> toJson() => {
    'modifiedAt': modifiedAt,
    'lastExportedAt': lastExportedAt,
    'settings': settings.toJson(),
  };

  static _Meta fromJson(Object? json) {
    if (json is! Map) return const _Meta();
    String? timestamp(Object? value) => isTimestamp(value) ? value as String : null;
    return _Meta(
      modifiedAt: timestamp(json['modifiedAt']),
      lastExportedAt: timestamp(json['lastExportedAt']),
      settings: VaultSettings.fromJson(json['settings']),
    );
  }
}
