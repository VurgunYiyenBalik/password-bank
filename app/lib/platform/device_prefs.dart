import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';

/// Settings that belong to this device only (they are not in the vault file).
final class DevicePrefs {
  const DevicePrefs({
    this.biometricUnlock = false,
    this.backupFolder,
    this.backupKeep = 10,
    this.exportReminders = true,
    this.reminderHiddenFor,
  });

  final bool biometricUnlock;

  /// Folder for automatic backups (e.g. inside OneDrive); null = off.
  final String? backupFolder;

  /// How many daily backup files to keep.
  final int backupKeep;

  /// Show the "not exported" notice at all.
  final bool exportReminders;

  /// The notice was hidden while the vault was at this change (`modifiedAt`); it comes back
  /// with the next change.
  final String? reminderHiddenFor;

  static const backupKeepOptions = [5, 10, 30, 90];

  DevicePrefs copyWith({
    bool? biometricUnlock,
    String? Function()? backupFolder,
    int? backupKeep,
    bool? exportReminders,
    String? Function()? reminderHiddenFor,
  }) => DevicePrefs(
    biometricUnlock: biometricUnlock ?? this.biometricUnlock,
    backupFolder: backupFolder == null ? this.backupFolder : backupFolder(),
    backupKeep: backupKeep ?? this.backupKeep,
    exportReminders: exportReminders ?? this.exportReminders,
    reminderHiddenFor: reminderHiddenFor == null ? this.reminderHiddenFor : reminderHiddenFor(),
  );

  Map<String, Object?> toJson() => {
    'biometricUnlock': biometricUnlock,
    'backupFolder': backupFolder,
    'backupKeep': backupKeep,
    'exportReminders': exportReminders,
    'reminderHiddenFor': reminderHiddenFor,
  };

  static DevicePrefs fromJson(Object? json) {
    if (json is! Map) return const DevicePrefs();
    final keep = json['backupKeep'];
    final folder = json['backupFolder'];
    return DevicePrefs(
      biometricUnlock: json['biometricUnlock'] == true,
      backupFolder: folder is String && folder.isNotEmpty ? folder : null,
      backupKeep: keep is int && backupKeepOptions.contains(keep) ? keep : 10,
      exportReminders: json['exportReminders'] != false,
      reminderHiddenFor: json['reminderHiddenFor'] is String
          ? json['reminderHiddenFor'] as String
          : null,
    );
  }
}

final class DevicePrefsStore {
  DevicePrefsStore(Directory folder)
    : _file = File('${folder.path}${Platform.pathSeparator}device-prefs.json');

  final File _file;

  Future<DevicePrefs> load() async {
    try {
      return DevicePrefs.fromJson(jsonDecode(await _file.readAsString()));
    } catch (_) {
      return const DevicePrefs();
    }
  }

  Future<void> save(DevicePrefs prefs) =>
      writeFileAtomically(_file, jsonEncode(prefs.toJson()), keepBackup: false);
}
