/*
 * The native half of password_bank_core: Argon2id (reference implementation) and
 * XChaCha20-Poly1305 (Monocypher), compiled for every platform by hook/build.dart.
 *
 * Only these functions are called from Dart (lib/src/native/bindings.dart). They take plain
 * buffers owned by the caller; the caller wipes them.
 */
#include <stddef.h>
#include <stdint.h>

#include "argon2.h"
#include "monocypher.h"

#if defined(_WIN32)
#define PB_EXPORT __declspec(dllexport)
#else
#define PB_EXPORT __attribute__((visibility("default")))
#endif

#define PB_TAG_LENGTH 16

/* Bumped when the exported functions change. */
PB_EXPORT int32_t pb_native_version(void) { return 1; }

/*
 * Argon2id, version 0x13, raw output. Returns ARGON2_OK (0) or a negative Argon2 error code.
 * The reference implementation wipes its working memory before returning.
 */
PB_EXPORT int32_t pb_argon2id(uint32_t iterations, uint32_t memory_kib, uint32_t parallelism,
                              const uint8_t *password, size_t password_length,
                              const uint8_t *salt, size_t salt_length, uint8_t *out,
                              size_t out_length) {
  return argon2id_hash_raw(iterations, memory_kib, parallelism, password, password_length, salt,
                           salt_length, out, out_length);
}

/*
 * XChaCha20-Poly1305 (RFC 8439 construction with a 24-byte nonce, as libsodium's
 * crypto_aead_xchacha20poly1305_ietf). Writes ciphertext || 16-byte tag to `out`, which must hold
 * `length + 16` bytes.
 */
PB_EXPORT void pb_aead_seal(uint8_t *out, const uint8_t key[32], const uint8_t nonce[24],
                            const uint8_t *ad, size_t ad_length, const uint8_t *plaintext,
                            size_t length) {
  crypto_aead_lock(out, out + length, key, nonce, ad, ad_length, plaintext, length);
}

/*
 * Opens ciphertext || tag. Returns 0 and writes `sealed_length - 16` bytes of plaintext to `out`
 * when authentic; returns -1 (and leaves `out` untouched) otherwise.
 */
PB_EXPORT int32_t pb_aead_open(uint8_t *out, const uint8_t key[32], const uint8_t nonce[24],
                               const uint8_t *ad, size_t ad_length, const uint8_t *sealed,
                               size_t sealed_length) {
  if (sealed_length < PB_TAG_LENGTH) return -1;
  size_t length = sealed_length - PB_TAG_LENGTH;
  return crypto_aead_unlock(out, sealed + length, key, nonce, ad, ad_length, sealed, length);
}

/* Overwrites a buffer in a way the compiler can't optimize away. */
PB_EXPORT void pb_wipe(void *buffer, size_t length) { crypto_wipe(buffer, length); }
