import 'dart:io';

/// Only one copy of the app may use the vault at a time (two would overwrite each other's
/// changes). Held until the process exits.
RandomAccessFile? _held;

bool acquireInstanceLock(Directory folder) {
  try {
    final file = File('${folder.path}${Platform.pathSeparator}instance.lock')
      ..createSync(recursive: true);
    final handle = file.openSync(mode: FileMode.write);
    try {
      handle.lockSync(FileLock.exclusive);
    } on FileSystemException {
      handle.closeSync();
      return false;
    }
    _held = handle;
    return true;
  } on FileSystemException {
    return false;
  }
}

bool get holdsInstanceLock => _held != null;
