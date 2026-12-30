import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Compiles the vendored C code (Argon2 reference implementation + Monocypher) into one library
/// for whatever platform is being built (Windows, macOS, Linux, Android, iOS, or the host for
/// `dart test`). See native/README.md for where the sources come from.
void main(List<String> args) async {
  await build(args, (input, output) async {
    await CBuilder.library(
      name: 'pb_native',
      assetName: 'src/native/bindings.dart',
      sources: const [
        'native/pb_native.c',
        'native/monocypher/monocypher.c',
        'native/argon2/src/argon2.c',
        'native/argon2/src/core.c',
        'native/argon2/src/encoding.c',
        'native/argon2/src/ref.c',
        'native/argon2/src/blake2/blake2b.c',
      ],
      includes: const ['native/argon2/include', 'native/argon2/src', 'native/monocypher'],
      // Lanes are computed one after another; parallelism stays part of the parameters.
      defines: const {'ARGON2_NO_THREADS': null},
    ).run(input: input, output: output);
  });
}
