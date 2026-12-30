// Windows Data Protection API: encrypts data with a key derived from the Windows user account,
// so the device key can only be read back by this user on this computer.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _ProtectNative = Int32 Function(
  Pointer<_DataBlob>,
  Pointer<Utf16>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_DataBlob>,
);
typedef _Protect = int Function(
  Pointer<_DataBlob>,
  Pointer<Utf16>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_DataBlob>,
);
typedef _UnprotectNative = Int32 Function(
  Pointer<_DataBlob>,
  Pointer<Pointer<Utf16>>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_DataBlob>,
);
typedef _Unprotect = int Function(
  Pointer<_DataBlob>,
  Pointer<Pointer<Utf16>>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_DataBlob>,
);

const _uiForbidden = 0x1;

final _crypt32 = DynamicLibrary.open('crypt32.dll');
final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _protect = _crypt32.lookupFunction<_ProtectNative, _Protect>('CryptProtectData');
final _unprotect = _crypt32.lookupFunction<_UnprotectNative, _Unprotect>('CryptUnprotectData');
final _localFree = _kernel32
    .lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>(
      'LocalFree',
    );
final _zeroMemory = _kernel32
    .lookupFunction<Void Function(Pointer<Void>, IntPtr), void Function(Pointer<Void>, int)>(
      'RtlZeroMemory',
    );

/// Extra input that ties the blobs to this app (another program of the same user would have to
/// know it to call CryptUnprotectData successfully).
final _entropy = Uint8List.fromList('password-bank/v2/device-key'.codeUnits);

Uint8List _call(Uint8List input, {required bool protect}) {
  return using((arena) {
    final dataIn = arena<_DataBlob>();
    final entropy = arena<_DataBlob>();
    final dataOut = arena<_DataBlob>();
    final inputPointer = arena<Uint8>(input.length);
    inputPointer.asTypedList(input.length).setAll(0, input);
    final entropyPointer = arena<Uint8>(_entropy.length);
    entropyPointer.asTypedList(_entropy.length).setAll(0, _entropy);
    dataIn
      ..ref.cbData = input.length
      ..ref.pbData = inputPointer;
    entropy
      ..ref.cbData = _entropy.length
      ..ref.pbData = entropyPointer;
    try {
      final ok = protect
          ? _protect(dataIn, nullptr, entropy, nullptr, nullptr, _uiForbidden, dataOut)
          : _unprotect(dataIn, nullptr, entropy, nullptr, nullptr, _uiForbidden, dataOut);
      if (ok == 0) throw StateError('Windows Data Protection failed');
      final out = Uint8List.fromList(dataOut.ref.pbData.asTypedList(dataOut.ref.cbData));
      _zeroMemory(dataOut.ref.pbData.cast(), dataOut.ref.cbData);
      _localFree(dataOut.ref.pbData.cast());
      return out;
    } finally {
      _zeroMemory(inputPointer.cast(), input.length);
    }
  });
}

Uint8List dpapiProtect(Uint8List data) => _call(data, protect: true);
Uint8List dpapiUnprotect(Uint8List blob) => _call(blob, protect: false);
