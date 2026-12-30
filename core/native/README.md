# Native code

`hook/build.dart` compiles these sources into one library (`pb_native`) for every target
(Windows, macOS, Linux, Android, iOS, and the host for `dart test`). Dart calls it through
`lib/src/native/bindings.dart`.

| Folder        | What                                                          | Source                                                                                                    | Licence          |
| ------------- | ------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- | ---------------- |
| `argon2/`     | Argon2 reference implementation (portable variant)            | [P-H-C/phc-winner-argon2](https://github.com/P-H-C/phc-winner-argon2) tag `20190702`, unmodified          | CC0 / Apache-2.0 |
| `monocypher/` | Monocypher 4.0.3 (`monocypher.c/.h`): XChaCha20-Poly1305, wipe | [monocypher.org](https://monocypher.org/download/), SHA-512 checked against the site and the GitHub copy | BSD-2 / CC0      |
| `pb_native.c` | The few functions Dart calls                                   | this project                                                                                              |                  |

Both libraries are unmodified; `SHA256SUMS` in each folder lists the files. After updating one,
check the hashes and run `dart test` (it verifies Argon2id against known answers and
XChaCha20-Poly1305 against the published test vector).

The app also refuses to derive keys unless `selfTestArgon2id()` reproduces the known answers,
so a miscompiled build can never produce keys other devices can't reproduce.
