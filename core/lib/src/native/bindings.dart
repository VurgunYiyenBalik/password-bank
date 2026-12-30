// Bindings to native/pb_native.c, which hook/build.dart compiles for the target platform.
import 'dart:ffi';

@Native<Int32 Function()>(symbol: 'pb_native_version')
external int pbNativeVersion();

@Native<
  Int32 Function(
    Uint32,
    Uint32,
    Uint32,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'pb_argon2id')
external int pbArgon2id(
  int iterations,
  int memoryKiB,
  int parallelism,
  Pointer<Uint8> password,
  int passwordLength,
  Pointer<Uint8> salt,
  int saltLength,
  Pointer<Uint8> out,
  int outLength,
);

@Native<
  Void Function(
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'pb_aead_seal', isLeaf: true)
external void pbAeadSeal(
  Pointer<Uint8> out,
  Pointer<Uint8> key,
  Pointer<Uint8> nonce,
  Pointer<Uint8> ad,
  int adLength,
  Pointer<Uint8> plaintext,
  int length,
);

@Native<
  Int32 Function(
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Pointer<Uint8>,
    Size,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'pb_aead_open', isLeaf: true)
external int pbAeadOpen(
  Pointer<Uint8> out,
  Pointer<Uint8> key,
  Pointer<Uint8> nonce,
  Pointer<Uint8> ad,
  int adLength,
  Pointer<Uint8> sealed,
  int sealedLength,
);

@Native<Void Function(Pointer<Void>, Size)>(symbol: 'pb_wipe', isLeaf: true)
external void pbWipe(Pointer<Void> buffer, int length);
