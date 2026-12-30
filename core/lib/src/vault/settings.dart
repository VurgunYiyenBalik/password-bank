import '../time.dart';

enum AppTheme { system, light, dark }

enum AppLanguage { system, tr, en }

/// Seconds of inactivity before the vault locks. 0 = as soon as the app is in the background
/// or minimized, -1 = never.
const autoLockOptions = [0, 60, 300, 900, 3600, -1];

/// Seconds before a copied secret is removed from the clipboard. 0 = never.
const clipboardClearOptions = [15, 30, 60, 0];

const defaultAccent = '#0046A0';

const defaultFont = 'varela-round';
final _fontId = RegExp(r'^[a-z][a-z0-9-]{0,39}$');

/// Accent color presets offered by the app (any #RRGGBB color is allowed).
const accentPresets = [
  '#0046A0',
  '#4F46E5',
  '#7C3AED',
  '#0F766E',
  '#15803D',
  '#B45309',
  '#BE123C',
  '#334155',
];

final _hexColor = RegExp(r'^#[0-9A-Fa-f]{6}$');

bool isHexColor(Object? value) => value is String && _hexColor.hasMatch(value);

final class GeneratorOptions {
  const GeneratorOptions({
    this.length = 20,
    this.lowercase = true,
    this.uppercase = true,
    this.digits = true,
    this.symbols = true,
    this.excludeAmbiguous = false,
  });

  static const minLength = 4;
  static const maxLength = 128;

  final int length;
  final bool lowercase;
  final bool uppercase;
  final bool digits;
  final bool symbols;

  /// Leaves out look-alike characters such as I, l, 1, O, o and 0.
  final bool excludeAmbiguous;

  GeneratorOptions copyWith({
    int? length,
    bool? lowercase,
    bool? uppercase,
    bool? digits,
    bool? symbols,
    bool? excludeAmbiguous,
  }) => GeneratorOptions(
    length: length ?? this.length,
    lowercase: lowercase ?? this.lowercase,
    uppercase: uppercase ?? this.uppercase,
    digits: digits ?? this.digits,
    symbols: symbols ?? this.symbols,
    excludeAmbiguous: excludeAmbiguous ?? this.excludeAmbiguous,
  ).sanitized();

  /// Clamps the length and keeps at least one character class.
  GeneratorOptions sanitized() {
    final none = !lowercase && !uppercase && !digits && !symbols;
    return GeneratorOptions(
      length: length.clamp(minLength, maxLength),
      lowercase: lowercase || none,
      uppercase: uppercase,
      digits: digits,
      symbols: symbols,
      excludeAmbiguous: excludeAmbiguous,
    );
  }

  Map<String, Object> toJson() => {
    'length': length,
    'lowercase': lowercase,
    'uppercase': uppercase,
    'digits': digits,
    'symbols': symbols,
    'excludeAmbiguous': excludeAmbiguous,
  };

  static GeneratorOptions fromJson(Object? json) {
    const defaults = GeneratorOptions();
    if (json is! Map) return defaults;
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    final length = json['length'];
    return GeneratorOptions(
      length: length is int ? length : defaults.length,
      lowercase: flag('lowercase', defaults.lowercase),
      uppercase: flag('uppercase', defaults.uppercase),
      digits: flag('digits', defaults.digits),
      symbols: flag('symbols', defaults.symbols),
      excludeAmbiguous: flag('excludeAmbiguous', defaults.excludeAmbiguous),
    ).sanitized();
  }

  @override
  bool operator ==(Object other) =>
      other is GeneratorOptions &&
      other.length == length &&
      other.lowercase == lowercase &&
      other.uppercase == uppercase &&
      other.digits == digits &&
      other.symbols == symbols &&
      other.excludeAmbiguous == excludeAmbiguous;

  @override
  int get hashCode => Object.hash(length, lowercase, uppercase, digits, symbols, excludeAmbiguous);
}

/// Preferences stored inside the encrypted vault file, so restoring the file restores them too
/// (on any device). Device-specific things (biometric unlock, backup folder) are not here.
final class VaultSettings {
  const VaultSettings({
    this.theme = AppTheme.system,
    this.accent = defaultAccent,
    this.language = AppLanguage.system,
    this.autoLockSeconds = 300,
    this.clipboardClearSeconds = 30,
    this.generator = const GeneratorOptions(),
    this.font = defaultFont,
    this.updatedAt,
  });

  final AppTheme theme;

  /// `#RRGGBB`, upper case.
  final String accent;
  final AppLanguage language;
  final int autoLockSeconds;
  final int clipboardClearSeconds;
  final GeneratorOptions generator;

  /// The app's typeface (an id the app knows, e.g. `varela-round`; unknown ids fall back to the
  /// default there).
  final String font;

  /// Last change (null: never changed). The newer settings win when copies are merged.
  final String? updatedAt;

  VaultSettings copyWith({
    AppTheme? theme,
    String? accent,
    AppLanguage? language,
    int? autoLockSeconds,
    int? clipboardClearSeconds,
    GeneratorOptions? generator,
    String? font,
    String? updatedAt,
  }) => VaultSettings(
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    language: language ?? this.language,
    autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
    clipboardClearSeconds: clipboardClearSeconds ?? this.clipboardClearSeconds,
    generator: generator ?? this.generator,
    font: font ?? this.font,
    updatedAt: updatedAt ?? this.updatedAt,
  ).sanitized();

  /// Replaces values the app doesn't offer with defaults.
  VaultSettings sanitized() {
    const defaults = VaultSettings();
    return VaultSettings(
      theme: theme,
      accent: isHexColor(accent) ? accent.toUpperCase() : defaults.accent,
      language: language,
      autoLockSeconds: autoLockOptions.contains(autoLockSeconds)
          ? autoLockSeconds
          : defaults.autoLockSeconds,
      clipboardClearSeconds: clipboardClearOptions.contains(clipboardClearSeconds)
          ? clipboardClearSeconds
          : defaults.clipboardClearSeconds,
      generator: generator.sanitized(),
      font: _fontId.hasMatch(font) ? font : defaults.font,
      updatedAt: isTimestamp(updatedAt) ? updatedAt : null,
    );
  }

  Map<String, Object?> toJson() => {
    'theme': theme.name,
    'accent': accent,
    'language': language.name,
    'autoLockSeconds': autoLockSeconds,
    'clipboardClearSeconds': clipboardClearSeconds,
    'generator': generator.toJson(),
    'font': font,
    'updatedAt': updatedAt,
  };

  /// Lenient: an unknown or damaged value falls back to its default instead of making the vault
  /// unreadable.
  static VaultSettings fromJson(Object? json) {
    const defaults = VaultSettings();
    if (json is! Map) return defaults;
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((value) => value.name == name).firstOrNull ?? fallback;
    final autoLock = json['autoLockSeconds'];
    final clipboard = json['clipboardClearSeconds'];
    final accent = json['accent'];
    final updatedAt = json['updatedAt'];
    final font = json['font'];
    return VaultSettings(
      theme: pick(AppTheme.values, json['theme'], defaults.theme),
      accent: accent is String ? accent : defaults.accent,
      language: pick(AppLanguage.values, json['language'], defaults.language),
      autoLockSeconds: autoLock is int ? autoLock : defaults.autoLockSeconds,
      clipboardClearSeconds: clipboard is int ? clipboard : defaults.clipboardClearSeconds,
      generator: GeneratorOptions.fromJson(json['generator']),
      font: font is String ? font : defaults.font,
      updatedAt: updatedAt is String ? updatedAt : null,
    ).sanitized();
  }

  /// Same values (ignoring [updatedAt]).
  bool sameValues(VaultSettings other) =>
      other.theme == theme &&
      other.accent == accent &&
      other.language == language &&
      other.autoLockSeconds == autoLockSeconds &&
      other.clipboardClearSeconds == clipboardClearSeconds &&
      other.generator == generator &&
      other.font == font;

  @override
  bool operator ==(Object other) =>
      other is VaultSettings && sameValues(other) && other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    theme,
    accent,
    language,
    autoLockSeconds,
    clipboardClearSeconds,
    generator,
    font,
    updatedAt,
  );
}
