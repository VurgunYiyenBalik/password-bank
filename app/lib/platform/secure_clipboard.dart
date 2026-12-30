import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'windows_clipboard.dart';

/// Copies secrets and removes them again after a delay (and when the vault locks), but only if
/// the clipboard still holds what we put there: something the user copied meanwhile stays.
///
/// - Windows: kept out of clipboard history (Win+V) and cloud clipboard sync.
/// - Android: marked sensitive (hidden from previews and keyboard histories); a native timer
///   clears it, also while the app is in the background.
/// - iOS: local to the device (no Universal Clipboard) with an expiration date set by iOS.
final class SecureClipboard {
  static const _native = MethodChannel('password_bank/clipboard');
  static bool get _useNative => Platform.isAndroid || Platform.isIOS;

  Timer? _timer;
  String? _copied;

  Future<void> copy(String text, {required int clearAfterSeconds}) async {
    _timer?.cancel();
    if (_useNative) {
      await _native.invokeMethod<void>('copy', {
        'text': text,
        'clearAfterSeconds': clearAfterSeconds,
      });
      return;
    }
    if (Platform.isWindows) {
      windowsCopySensitive(text);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
    }
    _copied = text;
    if (clearAfterSeconds > 0) {
      _timer = Timer(Duration(seconds: clearAfterSeconds), () => unawaited(clear()));
    }
  }

  /// Removes the copied secret if it is still on the clipboard.
  Future<void> clear() async {
    _timer?.cancel();
    _timer = null;
    if (_useNative) {
      try {
        await _native.invokeMethod<void>('clear');
      } catch (_) {}
      return;
    }
    final copied = _copied;
    if (copied == null) return;
    _copied = null;
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == copied) await Clipboard.setData(const ClipboardData(text: ''));
    } catch (_) {
      // The clipboard is busy; nothing else to do.
    }
  }
}
