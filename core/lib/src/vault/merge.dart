import 'dart:convert';

import '../errors.dart';
import '../time.dart';
import 'item.dart';
import 'settings.dart';
import 'vault_file.dart';

final class MergeStats {
  const MergeStats({
    this.added = 0,
    this.updated = 0,
    this.removed = 0,
    this.settingsChanged = false,
  });

  /// Entries that exist now but did not exist in the local copy.
  final int added;

  /// Local entries replaced by a newer version from the other copy.
  final int updated;

  /// Local entries removed because the other copy deleted them permanently.
  final int removed;

  /// The other copy had newer settings.
  final bool settingsChanged;

  bool get nothingChanged => added == 0 && updated == 0 && removed == 0 && !settingsChanged;
}

final class MergeResult {
  const MergeResult(this.items, this.tombstones, this.settings, this.stats, this.categories);
  final List<VaultItem> items;
  final List<Tombstone> tombstones;
  final VaultSettings settings;
  final MergeStats stats;
  final List<VaultCategory> categories;
}

VaultCategory _newerCategory(VaultCategory a, VaultCategory b) {
  final diff = timeOf(a.updatedAt) - timeOf(b.updatedAt);
  if (diff != 0) return diff > 0 ? a : b;
  return jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson())) >= 0 ? a : b;
}

List<VaultCategory> _mergeCategories(
  List<VaultCategory> local,
  List<VaultCategory> incoming,
  bool addOnly,
) {
  final byId = {for (final category in local) category.id: category};
  for (final category in incoming) {
    final mine = byId[category.id];
    if (mine == null) {
      if (!addOnly || !category.isDeleted) byId[category.id] = category;
    } else if (!addOnly) {
      byId[category.id] = _newerCategory(mine, category);
    }
  }
  final merged = byId.values.toList();
  if (merged.length > VaultCategory.maxCategories) {
    // Forget the oldest deletion markers first.
    merged.sort((a, b) {
      if (a.isDeleted != b.isDeleted) return a.isDeleted ? 1 : -1;
      return timeOf(b.updatedAt).compareTo(timeOf(a.updatedAt));
    });
    return merged.take(VaultCategory.maxCategories).toList();
  }
  return merged;
}

/// Timestamps further ahead than this are treated as a wrong clock (or a crafted file).
const maxClockSkew = Duration(days: 1);

String _fingerprint(VaultItem item) =>
    jsonEncode([item.createdAt, item.updatedAt, item.deletedAt, item.data.toJson()]);

/// The newer version of an entry. Ties are broken by content, so every device that merges the
/// same two copies reaches the same result regardless of which copy is "local".
VaultItem _newer(VaultItem a, VaultItem b) {
  final diff = timeOf(a.updatedAt) - timeOf(b.updatedAt);
  if (diff != 0) return diff > 0 ? a : b;
  return _fingerprint(a).compareTo(_fingerprint(b)) >= 0 ? a : b;
}

VaultSettings _newerSettings(VaultSettings a, VaultSettings b) {
  final diff = timeOf(a.updatedAt ?? '') - timeOf(b.updatedAt ?? '');
  if (diff != 0) return diff > 0 ? a : b;
  return jsonEncode(a.toJson()).compareTo(jsonEncode(b.toJson())) >= 0 ? a : b;
}

/// Pulls timestamps from the future back to [now]. A copy from a device whose clock runs ahead
/// would otherwise win every later merge (and its deletions would beat every later edit).
VaultDocument clampFutureTimestamps(VaultDocument document, DateTime now) {
  final limit = now.millisecondsSinceEpoch + maxClockSkew.inMilliseconds;
  final nowIso = isoTimestamp(now);
  String clamp(String timestamp) => timeOf(timestamp) > limit ? nowIso : timestamp;
  final settingsTime = document.settings.updatedAt;
  return document.copyWith(
    items: [
      for (final item in document.items)
        item.copyWith(
          createdAt: clamp(item.createdAt),
          updatedAt: clamp(item.updatedAt),
          deletedAt: () => item.deletedAt == null ? null : clamp(item.deletedAt!),
        ),
    ],
    tombstones: [for (final t in document.tombstones) Tombstone(t.id, clamp(t.purgedAt))],
    settings: settingsTime == null
        ? null
        : document.settings.copyWith(updatedAt: clamp(settingsTime)),
    categories: [
      for (final category in document.categories)
        category.copyWith(
          updatedAt: clamp(category.updatedAt),
          deletedAt: () => category.deletedAt == null ? null : clamp(category.deletedAt!),
        ),
    ],
  );
}

/// Merges another copy of the vault into the local one, entry by entry:
/// - the most recently changed version of each entry wins (edits, favorites, trash and restore
///   all count as changes), and the more recently changed settings win;
/// - a permanent deletion wins over every version changed before it, so an old copy can't bring
///   deleted entries back.
///
/// With [addOnly] (a different vault, or an old copy of this one) the other copy can only add
/// entries this vault doesn't know: it never replaces or deletes anything, settings included.
MergeResult mergeVaults(VaultDocument local, VaultDocument incoming, {bool addOnly = false}) {
  final localById = {for (final item in local.items) item.id: item};

  if (addOnly) {
    final known = {...localById.keys, ...local.tombstones.map((t) => t.id)};
    final additions = incoming.items.where((item) => !known.contains(item.id)).toList();
    final items = [...local.items, ...additions];
    if (items.length > maxVaultItems) {
      throw PasswordBankException(
        ErrorCode.vaultFull,
        'The merged vault would have too many entries',
      );
    }
    return MergeResult(
      items,
      [...local.tombstones],
      local.settings,
      MergeStats(added: additions.length),
      _mergeCategories(local.categories, incoming.categories, true),
    );
  }

  final tombstones = <String, String>{};
  for (final tombstone in [...local.tombstones, ...incoming.tombstones]) {
    final known = tombstones[tombstone.id];
    if (known == null || timeOf(tombstone.purgedAt) > timeOf(known)) {
      tombstones[tombstone.id] = tombstone.purgedAt;
    }
  }

  final incomingById = {for (final item in incoming.items) item.id: item};
  final ids = {...localById.keys, ...incomingById.keys};
  final items = <VaultItem>[];
  var added = 0, updated = 0, removed = 0;
  for (final id in ids) {
    final mine = localById[id];
    final theirs = incomingById[id];
    final winner = mine != null && theirs != null ? _newer(mine, theirs) : (mine ?? theirs)!;
    final purgedAt = tombstones[id];
    if (purgedAt != null && timeOf(purgedAt) >= timeOf(winner.updatedAt)) {
      if (mine != null) removed++;
      continue;
    }
    if (mine == null) {
      added++;
    } else if (_fingerprint(winner) != _fingerprint(mine)) {
      updated++;
    }
    items.add(winner);
  }
  if (items.length > maxVaultItems) {
    throw PasswordBankException(
      ErrorCode.vaultFull,
      'The merged vault would have too many entries',
    );
  }

  final keptTombstones = [for (final entry in tombstones.entries) Tombstone(entry.key, entry.value)]
    ..sort((a, b) => timeOf(b.purgedAt).compareTo(timeOf(a.purgedAt)));
  final settings = _newerSettings(local.settings, incoming.settings);
  return MergeResult(
    items,
    keptTombstones.take(maxTombstones).toList(),
    settings,
    MergeStats(
      added: added,
      updated: updated,
      removed: removed,
      settingsChanged: !settings.sameValues(local.settings),
    ),
    _mergeCategories(local.categories, incoming.categories, false),
  );
}
