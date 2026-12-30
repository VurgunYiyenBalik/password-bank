import 'dart:io';

import 'package:password_bank_core/password_bank_core.dart';

/// Writes [content] so that a crash at any moment leaves either the old or the new file
/// complete: write a temporary file next to it, flush it to disk, keep the old one as `.bak`,
/// then rename. Readers try the main file, then the backup.
Future<void> writeFileAtomically(File target, String content, {bool keepBackup = true}) async {
  await target.parent.create(recursive: true);
  final temporary = File('${target.path}.${randomUuid()}.tmp');
  final handle = await temporary.open(mode: FileMode.writeOnly);
  try {
    await handle.writeString(content);
    await handle.flush();
  } finally {
    await handle.close();
  }
  if (keepBackup && await target.exists()) {
    await target.copy('${target.path}.bak');
  }
  await temporary.rename(target.path);
}

/// Temporary files left behind by interrupted writes of [target].
Iterable<File> leftoverTemporaryFiles(File target) {
  final directory = target.parent;
  if (!directory.existsSync()) return const [];
  final prefix = '${target.uri.pathSegments.last}.';
  return directory.listSync().whereType<File>().where((file) {
    final name = file.uri.pathSegments.last;
    return name.startsWith(prefix) && name.endsWith('.tmp');
  });
}
