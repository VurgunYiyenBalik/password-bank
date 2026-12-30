import 'dart:convert';
import 'dart:typed_data';

import '../crypto/aead.dart';
import '../crypto/kdf.dart';
import '../crypto/keys.dart';
import '../encoding.dart';
import '../errors.dart';
import '../time.dart';
import 'item.dart';
import 'settings.dart';

/*
 * Vault file (`*.pbvault`), a small JSON document:
 *
 *   {
 *     "format": "password-bank-vault", "version": 2, "vaultId": "<uuid>", "generation": 3,
 *     "kdf": { Argon2id settings }, "salt": "<base64>",
 *     "keys": { "password": "<wrapped vault key>", "recovery": "<wrapped vault key>" },
 *     "payload": "v1.<XChaCha20-Poly1305(vault key, padded JSON document)>"
 *   }
 *
 * Everything except `payload` is the header, and the whole header is the payload's associated
 * data: changing any of it (weakening the KDF settings, swapping a key slot) makes the file fail
 * to open instead of silently doing something else.
 *
 * The payload holds the entries, the recycle bin, deletion markers, the settings and the vault
 * keys of all earlier generations. Every credential change (password, recovery key) creates a new
 * random vault key and increments `generation`; a copy whose key history contains our current
 * key descends from our vault, and an old password or recovery key can't read or forge newer
 * copies.
 */

const vaultFileFormat = 'password-bank-vault';
const vaultFileVersion = 2;
const vaultFileExtension = 'pbvault';

/// Vault files longer than this (characters) are refused, when reading and when writing.
const maxVaultFileLength = 48 * 1024 * 1024;

/// Permanently deleted ids remembered for merging; the oldest are forgotten beyond this.
const maxTombstones = 20000;

/// Earlier vault keys kept in a vault (one per credential change).
const maxKeyHistory = 1000;
const _maxGeneration = 1000000;
const _payloadVersion = 2;

/// Plaintext is padded to a multiple of this many bytes, so the file size leaks little.
const _paddingBlock = 1024;
const _headerLabel = 'password-bank/v2/vault-file\u0000';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);
final _base64Key = RegExp(r'^[A-Za-z0-9+/]{43}=$');

bool isUuid(Object? value) => value is String && _uuid.hasMatch(value);

final class VaultHeader {
  const VaultHeader({
    required this.vaultId,
    required this.generation,
    required this.kdf,
    required this.salt,
    required this.passwordSlot,
    required this.recoverySlot,
  });

  final String vaultId;

  /// Incremented (with a new vault key) on every password or recovery key change.
  final int generation;
  final KdfParams kdf;
  final String salt;
  final String passwordSlot;
  final String recoverySlot;

  VaultHeader copyWith({
    int? generation,
    KdfParams? kdf,
    String? salt,
    String? passwordSlot,
    String? recoverySlot,
  }) => VaultHeader(
    vaultId: vaultId,
    generation: generation ?? this.generation,
    kdf: kdf ?? this.kdf,
    salt: salt ?? this.salt,
    passwordSlot: passwordSlot ?? this.passwordSlot,
    recoverySlot: recoverySlot ?? this.recoverySlot,
  );

  /// True when both derive the password key identically (same salt and KDF settings).
  bool samePasswordDerivation(VaultHeader other) => other.salt == salt && other.kdf == kdf;
}

final class Tombstone {
  const Tombstone(this.id, this.purgedAt);
  final String id;
  final String purgedAt;

  Map<String, Object> toJson() => {'id': id, 'purgedAt': purgedAt};
}

/// The vault key of an earlier generation (base64).
final class PreviousKey {
  const PreviousKey(this.generation, this.key);
  final int generation;
  final String key;

  Map<String, Object> toJson() => {'generation': generation, 'key': key};
}

/// Decrypted content of a vault file.
final class VaultDocument {
  const VaultDocument({
    required this.items,
    required this.tombstones,
    required this.keyHistory,
    required this.settings,
    required this.recoveryKeyConfirmed,
    required this.savedAt,
    this.categories = const [],
  });

  final List<VaultItem> items;
  final List<Tombstone> tombstones;

  /// Vault keys of all earlier generations, oldest first.
  final List<PreviousKey> keyHistory;
  final VaultSettings settings;

  /// The user's categories, including deleted ones (markers for merging).
  final List<VaultCategory> categories;

  /// The user confirmed they saved the recovery key of this generation. Until then the app
  /// keeps reminding them (the key is shown only once, and the previous one no longer works).
  final bool recoveryKeyConfirmed;
  final String savedAt;

  VaultDocument copyWith({
    List<VaultItem>? items,
    List<Tombstone>? tombstones,
    List<PreviousKey>? keyHistory,
    VaultSettings? settings,
    bool? recoveryKeyConfirmed,
    String? savedAt,
    List<VaultCategory>? categories,
  }) => VaultDocument(
    items: items ?? this.items,
    tombstones: tombstones ?? this.tombstones,
    keyHistory: keyHistory ?? this.keyHistory,
    settings: settings ?? this.settings,
    recoveryKeyConfirmed: recoveryKeyConfirmed ?? this.recoveryKeyConfirmed,
    savedAt: savedAt ?? this.savedAt,
    categories: categories ?? this.categories,
  );
}

final class ParsedVaultFile {
  const ParsedVaultFile(this.header, this.payload);
  final VaultHeader header;
  final String payload;
}

PasswordBankException _invalid(String message) =>
    PasswordBankException(ErrorCode.invalidVaultFile, message);

bool _isBoundedString(Object? value, int max) =>
    value is String && value.isNotEmpty && value.length <= max;

/// Reads the header of a vault file without decrypting anything.
ParsedVaultFile parseVaultFile(String text) {
  if (text.length > maxVaultFileLength) {
    throw PasswordBankException(ErrorCode.vaultFileTooLarge, 'The vault file is too large');
  }
  final Object? raw;
  try {
    raw = jsonDecode(text);
  } on FormatException {
    throw _invalid('Not a Password Bank vault file');
  }
  if (raw is! Map || raw['format'] != vaultFileFormat) {
    throw _invalid('Not a Password Bank vault file');
  }
  final version = raw['version'];
  if (version is int && version > vaultFileVersion) {
    throw PasswordBankException(
      ErrorCode.unsupportedVaultVersion,
      'Created by a newer app version',
    );
  }
  final keys = raw['keys'];
  final generation = raw['generation'];
  final vaultId = raw['vaultId'];
  final salt = raw['salt'];
  final payload = raw['payload'];
  final valid =
      version == vaultFileVersion &&
      raw.length == 8 &&
      isUuid(vaultId) &&
      generation is int &&
      generation >= 1 &&
      generation <= _maxGeneration &&
      _isBoundedString(salt, 128) &&
      keys is Map &&
      keys.length == 2 &&
      _isBoundedString(keys['password'], 256) &&
      _isBoundedString(keys['recovery'], 256) &&
      payload is String &&
      payload.isNotEmpty;
  if (!valid) throw _invalid('The vault file is damaged');
  final kdf = parseKdfParams(raw['kdf']);
  if (saltFromBase64(salt as String).length < saltLength) {
    throw PasswordBankException(ErrorCode.weakKdf, 'Salt is too short');
  }
  return ParsedVaultFile(
    VaultHeader(
      vaultId: (vaultId as String).toLowerCase(),
      generation: generation,
      kdf: kdf,
      salt: salt,
      passwordSlot: keys['password'] as String,
      recoverySlot: keys['recovery'] as String,
    ),
    payload,
  );
}

bool isVaultFile(String text) {
  try {
    parseVaultFile(text);
    return true;
  } on PasswordBankException {
    return false;
  }
}

String _associatedData(VaultHeader header) =>
    _headerLabel +
    jsonEncode([
      vaultFileFormat,
      vaultFileVersion,
      header.vaultId.toLowerCase(),
      header.generation,
      KdfParams.algorithm,
      header.kdf.memoryKiB,
      header.kdf.iterations,
      header.kdf.parallelism,
      header.salt,
      header.passwordSlot,
      header.recoverySlot,
    ]);

/// Encrypts the document under the vault key and serializes the complete file. Throws
/// [ErrorCode.vaultFileTooLarge] instead of producing a file that could not be opened again.
String sealVaultFile(VaultHeader header, Uint8List vaultKey, VaultDocument document) {
  final json = jsonEncode({
    'v': _payloadVersion,
    'items': [for (final item in document.items) item.toJson()],
    'tombstones': [for (final tombstone in document.tombstones) tombstone.toJson()],
    'keyHistory': [for (final previous in document.keyHistory) previous.toJson()],
    'settings': document.settings.toJson(),
    'categories': [for (final category in document.categories) category.toJson()],
    'recoveryKeyConfirmed': document.recoveryKeyConfirmed,
    'savedAt': document.savedAt,
  });
  final length = utf8Encode(json).length;
  // Base64url of the padded plaintext must fit; checked before doing the work.
  final padded = json + ' ' * ((_paddingBlock - length % _paddingBlock) % _paddingBlock);
  if ((length + _paddingBlock) * 4 ~/ 3 + 4096 > maxVaultFileLength) {
    throw PasswordBankException(ErrorCode.vaultFileTooLarge, 'The vault would be too large');
  }
  final payload = encryptString(vaultKey, padded, associatedData: _associatedData(header));
  final text = const JsonEncoder.withIndent('  ').convert({
    'format': vaultFileFormat,
    'version': vaultFileVersion,
    'vaultId': header.vaultId,
    'generation': header.generation,
    'kdf': header.kdf.toJson(),
    'salt': header.salt,
    'keys': {'password': header.passwordSlot, 'recovery': header.recoverySlot},
    'payload': payload,
  });
  if (text.length > maxVaultFileLength) {
    throw PasswordBankException(ErrorCode.vaultFileTooLarge, 'The vault would be too large');
  }
  return text;
}

/// Decrypts and validates the document. A wrong key or any modification → invalidVaultFile.
VaultDocument openVaultPayload(ParsedVaultFile file, Uint8List vaultKey) {
  final Object? raw;
  try {
    raw = decryptJson(vaultKey, file.payload, associatedData: _associatedData(file.header));
  } on PasswordBankException catch (error) {
    if (error.code == ErrorCode.decryptionFailed) {
      throw _invalid('The vault file is damaged or has been modified');
    }
    rethrow;
  }
  if (raw is! Map) throw _invalid('The vault contents are invalid');
  final version = raw['v'];
  if (version is int && version > _payloadVersion) {
    throw PasswordBankException(
      ErrorCode.unsupportedVaultVersion,
      'Created by a newer app version',
    );
  }
  final items = raw['items'];
  final tombstones = raw['tombstones'];
  final keyHistory = raw['keyHistory'];
  final confirmed = raw['recoveryKeyConfirmed'];
  final savedAt = raw['savedAt'];
  if (version != _payloadVersion ||
      items is! List ||
      items.length > maxVaultItems ||
      tombstones is! List ||
      tombstones.length > maxTombstones ||
      keyHistory is! List ||
      keyHistory.length > maxKeyHistory ||
      confirmed is! bool ||
      !isTimestamp(savedAt)) {
    throw _invalid('The vault contents are invalid');
  }

  final ids = <String>{};
  final parsedItems = <VaultItem>[];
  for (final item in items) {
    final data = item is Map ? VaultItemData.fromJson(item['data']) : null;
    if (item is! Map ||
        data == null ||
        !isUuid(item['id']) ||
        !isTimestamp(item['createdAt']) ||
        !isTimestamp(item['updatedAt']) ||
        !(item['deletedAt'] == null || isTimestamp(item['deletedAt']))) {
      throw _invalid('The vault contents are invalid');
    }
    final id = (item['id'] as String).toLowerCase();
    if (!ids.add(id)) throw _invalid('The vault contains duplicate entries');
    parsedItems.add(
      VaultItem(
        id: id,
        createdAt: item['createdAt'] as String,
        updatedAt: item['updatedAt'] as String,
        deletedAt: item['deletedAt'] as String?,
        data: data,
      ),
    );
  }

  final parsedTombstones = <Tombstone>[];
  for (final tombstone in tombstones) {
    if (tombstone is! Map || !isUuid(tombstone['id']) || !isTimestamp(tombstone['purgedAt'])) {
      throw _invalid('The vault contents are invalid');
    }
    parsedTombstones.add(
      Tombstone((tombstone['id'] as String).toLowerCase(), tombstone['purgedAt'] as String),
    );
  }

  final generations = <int>{};
  final parsedHistory = <PreviousKey>[];
  for (final previous in keyHistory) {
    final generation = previous is Map ? previous['generation'] : null;
    final key = previous is Map ? previous['key'] : null;
    if (generation is! int ||
        generation < 1 ||
        generation >= file.header.generation ||
        key is! String ||
        !_base64Key.hasMatch(key) ||
        !generations.add(generation)) {
      throw _invalid('The vault key history is invalid');
    }
    parsedHistory.add(PreviousKey(generation, key));
  }
  parsedHistory.sort((a, b) => a.generation.compareTo(b.generation));

  final rawCategories = raw['categories'] ?? const <Object?>[];
  if (rawCategories is! List || rawCategories.length > VaultCategory.maxCategories) {
    throw _invalid('The vault contents are invalid');
  }
  final categoryIds = <String>{};
  final categories = <VaultCategory>[];
  for (final category in rawCategories) {
    final name = category is Map ? category['name'] : null;
    final color = category is Map ? category['color'] : null;
    if (category is! Map ||
        !isUuid(category['id']) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > VaultCategory.maxName ||
        !(color == null || isHexColor(color)) ||
        !isTimestamp(category['updatedAt']) ||
        !(category['deletedAt'] == null || isTimestamp(category['deletedAt'])) ||
        !categoryIds.add((category['id'] as String).toLowerCase())) {
      throw _invalid('The vault categories are invalid');
    }
    categories.add(
      VaultCategory(
        id: (category['id'] as String).toLowerCase(),
        name: name.trim(),
        color: (color as String?)?.toUpperCase(),
        updatedAt: category['updatedAt'] as String,
        deletedAt: category['deletedAt'] as String?,
      ),
    );
  }

  return VaultDocument(
    items: parsedItems,
    tombstones: parsedTombstones,
    keyHistory: parsedHistory,
    settings: VaultSettings.fromJson(raw['settings']),
    recoveryKeyConfirmed: confirmed,
    savedAt: savedAt as String,
    categories: categories,
  );
}

/// The vault key of [generation] recorded in a document, if any.
Uint8List? previousKey(VaultDocument document, int generation) {
  for (final previous in document.keyHistory) {
    if (previous.generation == generation) return fromBase64(previous.key);
  }
  return null;
}

/// `password-bank-2026-11-15.pbvault` in local time.
String vaultFileName([DateTime? date]) {
  final day = date ?? DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return 'password-bank-${day.year}-${two(day.month)}-${two(day.day)}.$vaultFileExtension';
}

/// A short readable timestamp for file names, e.g. `2026-11-15_14-30-05`.
String fileTimestamp([DateTime? date]) {
  final t = date ?? DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}_${two(t.hour)}-${two(t.minute)}-${two(t.second)}';
}

String nowIso([DateTime? now]) => isoTimestamp(now ?? DateTime.now());
