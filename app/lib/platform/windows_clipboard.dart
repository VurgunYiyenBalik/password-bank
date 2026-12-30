// Puts text on the Windows clipboard together with the formats that keep it out of the
// clipboard history (Win+V) and cloud clipboard sync, as password managers are expected to.
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

final _user32 = DynamicLibrary.open('user32.dll');
final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _openClipboard = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
  'OpenClipboard',
);
final _closeClipboard = _user32.lookupFunction<Int32 Function(), int Function()>('CloseClipboard');
final _emptyClipboard = _user32.lookupFunction<Int32 Function(), int Function()>('EmptyClipboard');
final _setClipboardData = _user32
    .lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('SetClipboardData');
final _registerFormat = _user32
    .lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>(
      'RegisterClipboardFormatW',
    );
final _globalAlloc = _kernel32
    .lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('GlobalAlloc');
final _globalLock = _kernel32
    .lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('GlobalLock');
final _globalUnlock = _kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
  'GlobalUnlock',
);
final _globalFree = _kernel32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
  'GlobalFree',
);

const _cfUnicodeText = 13;
const _gmemMoveable = 0x0002;

int _allocate(List<int> bytes) {
  final handle = _globalAlloc(_gmemMoveable, bytes.isEmpty ? 1 : bytes.length);
  if (handle == 0) return 0;
  final pointer = _globalLock(handle).cast<Uint8>();
  pointer.asTypedList(bytes.length).setAll(0, bytes);
  _globalUnlock(handle);
  return handle;
}

int _format(String name) => using((arena) => _registerFormat(name.toNativeUtf16(allocator: arena)));

/// Falls back to Flutter's clipboard if the Win32 calls fail.
void windowsCopySensitive(String text) {
  if (_openClipboard(0) == 0) {
    Clipboard.setData(ClipboardData(text: text));
    return;
  }
  try {
    _emptyClipboard();
    final units = [...text.codeUnits, 0];
    final bytes = <int>[
      for (final unit in units) ...[unit & 0xff, unit >> 8],
    ];
    final textHandle = _allocate(bytes);
    if (textHandle == 0 || _setClipboardData(_cfUnicodeText, textHandle) == 0) {
      if (textHandle != 0) _globalFree(textHandle);
      throw StateError('SetClipboardData failed');
    }
    // https://learn.microsoft.com/windows/win32/dataxchg/clipboard-formats#cloud-clipboard-and-clipboard-history-formats
    for (final (name, value) in const [
      ('ExcludeClipboardContentFromMonitorProcessing', <int>[0]),
      ('CanIncludeInClipboardHistory', <int>[0, 0, 0, 0]),
      ('CanUploadToCloudClipboard', <int>[0, 0, 0, 0]),
    ]) {
      final handle = _allocate(value);
      if (handle != 0 && _setClipboardData(_format(name), handle) == 0) _globalFree(handle);
    }
  } catch (_) {
    _closeClipboard();
    Clipboard.setData(ClipboardData(text: text));
    return;
  }
  _closeClipboard();
}
