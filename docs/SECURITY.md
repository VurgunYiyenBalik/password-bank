# Security model

Password Bank has **no server**. The whole vault is one encrypted file on your devices; you move
copies yourself. All encryption happens on the device in `core/`. The apps never use the network
(Android release builds don't even have the INTERNET permission).

## Key hierarchy

```
master password ──NFKC──Argon2id (random 16-byte salt, 64 MiB, 3 passes)──► master key
master key ──HKDF-SHA256 "password-bank/v2/encryption"──► password key
recovery key (160 random bits, shown once) ──HKDF-SHA256──► recovery wrapping key

random vault key ──XChaCha20-Poly1305(password key)──► password slot   ┐
random vault key ──XChaCha20-Poly1305(recovery key)──► recovery slot   │ file header
vault document ──XChaCha20-Poly1305(vault key, AAD = whole header)──► payload
```

- Argon2id is the reference implementation and XChaCha20-Poly1305 is Monocypher 4.0.3, both
  vendored unmodified in `core/native` (SHA-256 sums listed). The app checks Argon2id against
  known answers at startup and refuses to derive keys if they don't match.
- The payload holds entries, the recycle bin, deletion markers, categories, **settings** and the
  vault keys of earlier generations, padded to 1 KiB blocks, with a fresh 24-byte nonce per save.
- The header (format, version, vault id, generation, KDF settings, salt, both slots) is the
  payload's associated data: any change makes the file fail to open. Slots are bound to the vault
  id and their role.
- Master passwords are NFKC-normalized (tables generated from the Unicode 18 database, checked
  against NormalizationTest.txt), so the same password typed anywhere gives the same key.
- A master password needs 12+ characters and an estimated 2^45 guesses (zxcvbn with Turkish
  words, dates, keyboard walks, l33t…).

## Credential changes

Changing the master password, resetting it with the recovery key or replacing the recovery key
creates a **new vault key** and increments the file's generation; the payload keeps the earlier
keys. An old password or recovery key (with an old copy of the file) can't read or forge later
copies. A copy with a newer generation is adopted only if it lists this vault's current key. A copy
made before the last change can't be merged; only its missing entries can be added, with the
password it had then. The new recovery key is shown once; until the user confirms saving it, the
vault remembers and the app keeps reminding (also after a restart).

## Opening files

Files are validated before any work: size limit (48 MB, also enforced when writing), strict
schema, known format version, KDF settings within bounds (19–256 MiB, 2–8 passes, 1–4 lanes). The
decrypted document is validated again (types, strict timestamps, lengths, unique ids).

## Merging

The most recently changed version of each entry, category and of the settings wins; ties are
broken by content so every device reaches the same result. Permanent deletions are remembered.
Timestamps more than a day in the future are pulled back to the present. A file from another vault
only adds entries.

## On the device

- The stored vault is encrypted once more with a random **device key** kept in Windows Data
  Protection (DPAPI), the Android Keystore, the iOS/macOS Keychain (this device only) or the Linux
  Secret Service (a private file if there is none). Copies of the app's folder or device backups
  can't be attacked offline; only files you exported can. Writes are atomic and keep the previous
  copy.
- Keys exist only in memory while unlocked and are wiped where possible (Dart can't guarantee it).
- Auto-lock on inactivity (warning 30 s before) and when the app goes to the background (if set);
  both a wall clock and a monotonic clock count.
- Biometric unlock keeps the password-derived key behind Windows Hello (a TPM-backed key signs a
  fixed challenge; the signature is the encryption key), Face ID / Touch ID (Keychain item bound
  to the current biometry) or BiometricPrompt (Keystore key requiring biometrics, invalidated on
  re-enrollment). It stops working when the password changes elsewhere.
- Screenshot / screen-recording protection: Windows (excluded from capture), macOS (sharing type
  none), Android (FLAG_SECURE), iOS (app-switcher blur). Linux has no equivalent.
- Clipboard: cleared after the chosen delay if it still holds the copied secret; kept out of
  Windows clipboard history and cloud clipboard; marked sensitive on Android; local-only and
  expiring on iOS.
- Only one app instance at a time on desktop. No Android backups or device transfer.

## Known limitations

- Old exported copies keep their old password: delete copies you don't need.
- Merging trusts device clocks (within a day).
- Unsigned builds: Windows SmartScreen / Smart App Control and macOS Gatekeeper warn; on macOS an
  update with a different ad-hoc signature may ask for the Keychain password once.
- CSV exports are not encrypted (the app warns).
