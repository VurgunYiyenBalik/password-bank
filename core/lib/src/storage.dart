/// Where a platform keeps the (encrypted) vault file and a little non-secret metadata.
abstract interface class KeyValueStorage {
  Future<String?> getItem(String key);

  /// Must not complete before the value is durably stored; throws when it can't be.
  Future<void> setItem(String key, String value);
  Future<void> removeItem(String key);
}

/// In-memory storage (tests).
final class MemoryStorage implements KeyValueStorage {
  final values = <String, String>{};

  @override
  Future<String?> getItem(String key) async => values[key];

  @override
  Future<void> setItem(String key, String value) async => values[key] = value;

  @override
  Future<void> removeItem(String key) async => values.remove(key);
}
