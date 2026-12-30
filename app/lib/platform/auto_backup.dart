import 'dart:async';
import 'dart:io';

import 'package:password_bank_core/password_bank_core.dart';

import 'atomic_file.dart';

final _backupName = RegExp(r'^password-bank-backup-(\d{4}-\d{2}-\d{2})\.pbvault$');

/// Writes the encrypted vault file into a folder the user chose (for example inside OneDrive)
/// after changes: one file per day, the newest [keep] days are kept. It is the same file a manual
/// export produces, protected by the master password.
final class AutoBackup {
  Timer? _debounce;
  Future<void>? _running;

  /// Schedules a backup shortly after a change (several quick changes make one backup).
  void schedule(Future<void> Function() backup) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 3), () {
      _running = (_running ?? Future.value()).then((_) => backup()).catchError((_) {});
    });
  }

  void cancel() => _debounce?.cancel();

  /// Writes today's backup into [folder] and removes the oldest beyond [keep]. Returns the file.
  static Future<File> write({
    required String folder,
    required String text,
    required int keep,
    DateTime? now,
  }) async {
    final day = vaultFileName(now).replaceFirst('password-bank-', 'password-bank-backup-');
    final target = File('$folder${Platform.pathSeparator}$day');
    await writeFileAtomically(target, text, keepBackup: false);
    final backups =
        Directory(folder)
            .listSync()
            .whereType<File>()
            .where((file) => _backupName.hasMatch(file.uri.pathSegments.last))
            .toList()
          ..sort((a, b) => b.uri.pathSegments.last.compareTo(a.uri.pathSegments.last));
    for (final old in backups.skip(keep)) {
      try {
        old.deleteSync();
      } catch (_) {}
    }
    return target;
  }
}
