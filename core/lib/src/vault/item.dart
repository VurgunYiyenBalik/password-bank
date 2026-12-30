import '../errors.dart';
import 'vault_file.dart' show isUuid;

abstract final class ItemLimits {
  static const title = 200;
  static const username = 500;
  static const password = 5000;
  static const url = 2000;
  static const notes = 10000;
  static const totp = 1000;

  /// Any other field.
  static const field = 2000;

  /// Fields per entry.
  static const fields = 40;
}

/// Upper bound for entries in one vault (keeps the file, and sealing it, fast on every device).
const maxVaultItems = 10000;

/// Built-in entry types. Unknown types (from a newer app) are kept and shown generically.
abstract final class ItemTypes {
  static const login = 'login';
  static const license = 'license';
  static const card = 'card';
  static const wifi = 'wifi';
  static const note = 'note';

  static const all = [login, license, card, wifi, note];
}

enum FieldKind { text, secret, url, email, totp, date, cardNumber }

final class FieldSpec {
  const FieldSpec(this.key, this.kind, {this.maxLength = ItemLimits.field});
  final String key;
  final FieldKind kind;
  final int maxLength;

  /// Hidden until revealed, never searched, never shown in lists.
  bool get secret => kind == FieldKind.secret || kind == FieldKind.cardNumber;
}

/// The fields of an entry type, in display order.
final class ItemTemplate {
  const ItemTemplate(this.type, this.fields);
  final String type;
  final List<FieldSpec> fields;

  FieldSpec? spec(String key) {
    for (final field in fields) {
      if (field.key == key) return field;
    }
    return null;
  }

  static const login = ItemTemplate(ItemTypes.login, [
    FieldSpec('username', FieldKind.text, maxLength: ItemLimits.username),
    FieldSpec('password', FieldKind.secret, maxLength: ItemLimits.password),
    FieldSpec('url', FieldKind.url, maxLength: ItemLimits.url),
    FieldSpec('totp', FieldKind.totp, maxLength: ItemLimits.totp),
  ]);

  static const license = ItemTemplate(ItemTypes.license, [
    FieldSpec('licenseKey', FieldKind.secret, maxLength: ItemLimits.password),
    FieldSpec('licensedTo', FieldKind.text),
    FieldSpec('email', FieldKind.email),
    FieldSpec('version', FieldKind.text, maxLength: 100),
    FieldSpec('purchaseDate', FieldKind.date, maxLength: 100),
    FieldSpec('expiryDate', FieldKind.date, maxLength: 100),
    FieldSpec('orderNumber', FieldKind.text, maxLength: 200),
    FieldSpec('url', FieldKind.url, maxLength: ItemLimits.url),
  ]);

  static const card = ItemTemplate(ItemTypes.card, [
    FieldSpec('cardholder', FieldKind.text, maxLength: 200),
    FieldSpec('number', FieldKind.cardNumber, maxLength: 40),
    FieldSpec('expiry', FieldKind.text, maxLength: 20),
    FieldSpec('cvv', FieldKind.secret, maxLength: 10),
    FieldSpec('pin', FieldKind.secret, maxLength: 20),
    FieldSpec('bank', FieldKind.text, maxLength: 200),
  ]);

  static const wifi = ItemTemplate(ItemTypes.wifi, [
    FieldSpec('ssid', FieldKind.text, maxLength: 200),
    FieldSpec('password', FieldKind.secret, maxLength: ItemLimits.password),
    FieldSpec('security', FieldKind.text, maxLength: 100),
  ]);

  static const note = ItemTemplate(ItemTypes.note, []);

  static const builtIn = [login, license, card, wifi, note];

  /// The template of [type]; unknown types get a generic one showing whatever fields they have.
  static ItemTemplate of(String type, [Map<String, String> fields = const {}]) {
    for (final template in builtIn) {
      if (template.type == type) return template;
    }
    return ItemTemplate(type, [for (final key in fields.keys) FieldSpec(key, FieldKind.text)]);
  }
}

final _fieldKey = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,39}$');
final _typeName = RegExp(r'^[a-z][a-z0-9_-]{0,39}$');

/// Plaintext content of a vault entry (only ever exists in memory on the device).
final class VaultItemData {
  /// The login fields can be given directly; they end up in [fields].
  VaultItemData({
    this.type = ItemTypes.login,
    this.title = '',
    String username = '',
    String password = '',
    String url = '',
    String totp = '',
    this.notes = '',
    this.favorite = false,
    this.categoryId,
    Map<String, String> fields = const {},
  }) : fields = Map.unmodifiable({
         ...fields,
         if (username.isNotEmpty) 'username': username,
         if (password.isNotEmpty) 'password': password,
         if (url.isNotEmpty) 'url': url,
         if (totp.isNotEmpty) 'totp': totp,
       });

  final String type;
  final String title;

  /// Type-specific values by key (see [ItemTemplate]); empty values are left out.
  final Map<String, String> fields;
  final String notes;
  final bool favorite;

  /// The user's category, if any.
  final String? categoryId;

  ItemTemplate get template => ItemTemplate.of(type, fields);

  String field(String key) => fields[key] ?? '';
  String get username => field('username');
  String get password => field('password');
  String get url => field('url');

  /// Authenticator setup key or `otpauth://` link.
  String get totp => field('totp');

  VaultItemData copyWith({
    String? type,
    String? title,
    String? username,
    String? password,
    String? url,
    String? totp,
    String? notes,
    bool? favorite,
    String? Function()? categoryId,
    Map<String, String>? fields,
  }) {
    final next = {...(fields ?? this.fields)};
    void put(String key, String? value) {
      if (value != null) next[key] = value;
    }

    put('username', username);
    put('password', password);
    put('url', url);
    put('totp', totp);
    next.removeWhere((_, value) => value.isEmpty);
    return VaultItemData(
      type: type ?? this.type,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      favorite: favorite ?? this.favorite,
      categoryId: categoryId == null ? this.categoryId : categoryId(),
      fields: next,
    );
  }

  /// Trims, drops empty fields and checks the limits. Throws [ErrorCode.validation].
  VaultItemData validated() {
    final issues = <String>{};
    final title = this.title.trim();
    if (title.isEmpty || title.length > ItemLimits.title) issues.add('title');
    if (!_typeName.hasMatch(type)) issues.add('type');
    if (notes.length > ItemLimits.notes) issues.add('notes');
    if (categoryId != null && !isUuid(categoryId)) issues.add('categoryId');
    final template = ItemTemplate.of(type, fields);
    final cleaned = <String, String>{};
    for (final MapEntry(:key, :value) in fields.entries) {
      final spec = template.spec(key);
      final trimmed = switch (spec?.kind) {
        FieldKind.url || FieldKind.totp || FieldKind.email || FieldKind.date => value.trim(),
        _ => value,
      };
      if (trimmed.isEmpty) continue;
      if (!_fieldKey.hasMatch(key)) issues.add(key);
      if (trimmed.length > (spec?.maxLength ?? ItemLimits.field)) issues.add(key);
      cleaned[key] = trimmed;
    }
    if (cleaned.length > ItemLimits.fields) issues.add('fields');
    if (issues.isNotEmpty) {
      throw PasswordBankException(ErrorCode.validation, 'Invalid vault item', issues.toList());
    }
    return VaultItemData(
      type: type,
      title: title,
      notes: notes,
      favorite: favorite,
      categoryId: categoryId?.toLowerCase(),
      fields: cleaned,
    );
  }

  Map<String, Object?> toJson() => {
    'type': type,
    'title': title,
    'fields': {for (final key in fields.keys.toList()..sort()) key: fields[key]},
    'notes': notes,
    'favorite': favorite,
    'categoryId': categoryId,
  };

  /// Reads stored data; null when it doesn't satisfy the schema.
  static VaultItemData? fromJson(Object? json) {
    if (json is! Map) return null;
    final type = json['type'] ?? ItemTypes.login;
    final title = json['title'];
    final notes = json['notes'] ?? '';
    final favorite = json['favorite'] ?? false;
    final categoryId = json['categoryId'];
    final rawFields = json['fields'] ?? const <String, Object?>{};
    if (type is! String ||
        title is! String ||
        notes is! String ||
        favorite is! bool ||
        (categoryId != null && categoryId is! String) ||
        rawFields is! Map) {
      return null;
    }
    final fields = <String, String>{};
    for (final MapEntry(:key, :value) in rawFields.entries) {
      if (key is! String || value is! String) return null;
      fields[key] = value;
    }
    // Test builds before entry templates stored the login fields at the top level.
    if (!json.containsKey('fields')) {
      for (final key in const ['username', 'password', 'url', 'totp']) {
        final value = json[key];
        if (value is String && value.isNotEmpty) fields[key] = value;
      }
    }
    try {
      return VaultItemData(
        type: type,
        title: title,
        notes: notes,
        favorite: favorite,
        categoryId: categoryId as String?,
        fields: fields,
      ).validated();
    } on PasswordBankException {
      return null;
    }
  }

  /// Text the search looks at: title, notes and every non-secret field.
  String get searchableText {
    final template = this.template;
    return [
      title,
      notes,
      for (final MapEntry(:key, :value) in fields.entries)
        if (!(template.spec(key)?.secret ?? false)) value,
    ].join('\n');
  }

  @override
  bool operator ==(Object other) {
    if (other is! VaultItemData ||
        other.type != type ||
        other.title != title ||
        other.notes != notes ||
        other.favorite != favorite ||
        other.categoryId != categoryId ||
        other.fields.length != fields.length) {
      return false;
    }
    for (final MapEntry(:key, :value) in fields.entries) {
      if (other.fields[key] != value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    type,
    title,
    notes,
    favorite,
    categoryId,
    Object.hashAllUnordered(fields.entries.map((e) => Object.hash(e.key, e.value))),
  );
}

final class VaultItem {
  const VaultItem({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    required this.data,
  });

  final String id;
  final String createdAt;

  /// Last change of any kind (edit, favorite, trash, restore); the newer copy wins when merging.
  final String updatedAt;

  /// When the entry was moved to the recycle bin, otherwise null.
  final String? deletedAt;
  final VaultItemData data;

  bool get isTrashed => deletedAt != null;

  VaultItem copyWith({
    String? createdAt,
    String? updatedAt,
    String? Function()? deletedAt,
    VaultItemData? data,
  }) => VaultItem(
    id: id,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt == null ? this.deletedAt : deletedAt(),
    data: data ?? this.data,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'deletedAt': deletedAt,
    'data': data.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is VaultItem &&
      other.id == id &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt &&
      other.data == data;

  @override
  int get hashCode => Object.hash(id, createdAt, updatedAt, deletedAt, data);
}

/// A user-defined category ("Social", "Work", …). Deleted categories stay as markers so the
/// deletion reaches other devices when copies are merged.
final class VaultCategory {
  const VaultCategory({
    required this.id,
    required this.name,
    this.color,
    required this.updatedAt,
    this.deletedAt,
  });

  static const maxName = 60;
  static const maxCategories = 200;

  final String id;
  final String name;

  /// `#RRGGBB` or null (default color).
  final String? color;
  final String updatedAt;
  final String? deletedAt;

  bool get isDeleted => deletedAt != null;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'updatedAt': updatedAt,
    'deletedAt': deletedAt,
  };

  VaultCategory copyWith({
    String? name,
    String? Function()? color,
    String? updatedAt,
    String? Function()? deletedAt,
  }) => VaultCategory(
    id: id,
    name: name ?? this.name,
    color: color == null ? this.color : color(),
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt == null ? this.deletedAt : deletedAt(),
  );

  @override
  bool operator ==(Object other) =>
      other is VaultCategory &&
      other.id == id &&
      other.name == name &&
      other.color == color &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt;

  @override
  int get hashCode => Object.hash(id, name, color, updatedAt, deletedAt);
}
