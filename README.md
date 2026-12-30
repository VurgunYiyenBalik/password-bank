# Password Bank

An end-to-end encrypted password manager for **Windows, macOS, Linux, Android and iOS**.

There is **no server, no account and no cloud**. Your vault is one encrypted file, protected by
your master password. Export it whenever you like (for example into a OneDrive folder) and open
it on any other device: entries, recycle bin, categories and **all settings** come back from that
one file. Copies changed on different devices merge entry by entry.

## Features

- Entry templates: account, license key, payment card, Wi-Fi, secure note
- Your own categories (with colors); categories and entry types are tabs on the main page
- Fast Turkish-aware search, favorites, recycle bin
- Password generator and strength meter (zxcvbn, with Turkish words)
- Built-in authenticator (TOTP) from setup keys or `otpauth://` links
- Vault file export/import with merging; optional automatic daily backup into a folder (desktop)
- Master password recovery with a recovery key (the app keeps reminding until it was saved)
- Windows Hello, Face ID / Touch ID and fingerprint unlock
- Auto-lock (with a warning before it locks), clipboard auto-clear, screenshot protection
- CSV import (Bitwarden, Chrome/Edge/Firefox, the old Windows app) and export
- Light/dark theme, any accent color (hex or RGB), a choice of typefaces, Turkish and English

## Layout

```
core/    Dart package: vault file format, encryption, merging, generator, TOTP, CSV, strength.
         Native code (Argon2 reference implementation + Monocypher) in core/native, compiled
         for every platform by core/hook/build.dart.
app/     Flutter app for all five platforms; platform code in app/{windows,android,ios,macos,linux}.
tools/   Icon generator, Android upload key script, export script for the old Windows app.
docs/    Security model.
```

## Building

Requirements: [Flutter](https://flutter.dev) 3.47 (Dart 3.13) and the toolchain of the target
platform (Visual Studio with C++ for Windows, Xcode for macOS/iOS, Android SDK + NDK for Android,
`clang cmake ninja-build pkg-config libgtk-3-dev libsecret-1-dev` for Linux).

```bash
cd core && dart test                 # vault engine tests (builds the native library)
cd app && flutter test               # app tests
cd app && flutter build windows      # or: macos, linux, apk, ios --no-codesign
```

Windows: Developer Mode must be on (Flutter needs symlinks). Unsigned local builds may be blocked
by Smart App Control.

GitHub Actions (`.github/workflows/build.yml`) runs the tests on every push and, for tags `v*`,
builds Windows, macOS, Linux and iOS and attaches them to a GitHub release. Android is currently left
out of releases: it needs the upload key secrets created by
`tools/android-keystore/New-UploadKeystore.ps1`, then its line enabled in the workflow's build matrix.

## Documentation

- [Security model](docs/SECURITY.md)
- [Moving from the old Windows app](tools/legacy-export/README.md)
