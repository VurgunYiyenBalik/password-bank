package app.passwordbank.vault

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Platform side of Password Bank on Android:
 * - FLAG_SECURE: no screenshots, screen recordings or previews in the app switcher;
 * - "password_bank/secrets": small secrets encrypted with a non-exportable Keystore key;
 * - "password_bank/biometrics": the vault's unlock secret behind BiometricPrompt, encrypted with
 *   a Keystore key that requires biometric authentication and is invalidated when biometrics
 *   are re-enrolled;
 * - "password_bank/files": saving a file where the user chooses (Storage Access Framework);
 * - "password_bank/clipboard": copies marked sensitive and cleared by a native timer.
 */
class MainActivity : FlutterFragmentActivity() {
    private val keyStore: KeyStore by lazy { KeyStore.getInstance(KEYSTORE).apply { load(null) } }
    private val prefs by lazy { getSharedPreferences("password_bank_secure", Context.MODE_PRIVATE) }
    private val handler = Handler(Looper.getMainLooper())
    private var copiedText: String? = null
    private val clearTask = Runnable { clearClipboard(onlyIfOurs = true) }
    private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "password_bank/secrets").setMethodCallHandler { call, result ->
            val name = call.argument<String>("name") ?: return@setMethodCallHandler result.error("args", null, null)
            try {
                when (call.method) {
                    "read" -> result.success(readSecret(name))
                    "write" -> {
                        writeSecret(name, call.argument<String>("value")!!)
                        result.success(null)
                    }
                    "delete" -> {
                        prefs.edit().remove("secret_$name").commit()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("failed", error.javaClass.simpleName, null)
            }
        }

        MethodChannel(messenger, "password_bank/biometrics").setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(
                    BiometricManager.from(this).canAuthenticate(BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS,
                )
                "enable" -> enableBiometrics(call.argument<String>("secret")!!, call.argument<String>("prompt") ?: "", result)
                "unlock" -> unlockWithBiometrics(call.argument<String>("prompt") ?: "", result)
                "disable" -> {
                    deleteKey(BIOMETRIC_KEY)
                    prefs.edit().remove("biometric_secret").commit()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "password_bank/files").setMethodCallHandler { call, result ->
            if (call.method != "save") return@setMethodCallHandler result.notImplemented()
            pendingSave?.second?.success(false)
            pendingSave = call.argument<String>("content")!!.toByteArray(Charsets.UTF_8) to result
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = call.argument<String>("mimeType") ?: "application/octet-stream"
                putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, SAVE_REQUEST)
        }

        MethodChannel(messenger, "password_bank/clipboard").setMethodCallHandler { call, result ->
            when (call.method) {
                "copy" -> {
                    copySensitive(call.argument<String>("text")!!, call.argument<Int>("clearAfterSeconds") ?: 0)
                    result.success(null)
                }
                "clear" -> {
                    handler.removeCallbacks(clearTask)
                    clearClipboard(onlyIfOurs = true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---- secrets ------------------------------------------------------------------------------

    private fun deviceKey(): SecretKey =
        (keyStore.getKey(SECRETS_KEY, null) as SecretKey?) ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).run {
            init(
                KeyGenParameterSpec.Builder(SECRETS_KEY, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generateKey()
        }

    private fun writeSecret(name: String, valueBase64: String) {
        val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, deviceKey()) }
        val sealed = cipher.doFinal(Base64.decode(valueBase64, Base64.NO_WRAP))
        check(prefs.edit().putString("secret_$name", encode(cipher.iv, sealed)).commit()) { "not saved" }
    }

    private fun readSecret(name: String): String? {
        val stored = prefs.getString("secret_$name", null) ?: return null
        val key = keyStore.getKey(SECRETS_KEY, null) as SecretKey? ?: return null
        return try {
            val (iv, sealed) = decode(stored)
            val cipher = Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv)) }
            Base64.encodeToString(cipher.doFinal(sealed), Base64.NO_WRAP)
        } catch (error: Exception) {
            null
        }
    }

    // ---- biometrics ---------------------------------------------------------------------------

    private fun createBiometricKey(): SecretKey {
        deleteKey(BIOMETRIC_KEY)
        val builder = KeyGenParameterSpec.Builder(BIOMETRIC_KEY, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(-1)
        }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE).run {
            init(builder.build())
            generateKey()
        }
    }

    private fun enableBiometrics(secret: String, prompt: String, result: MethodChannel.Result) {
        val cipher = try {
            Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.ENCRYPT_MODE, createBiometricKey()) }
        } catch (error: Exception) {
            return result.error("failed", error.javaClass.simpleName, null)
        }
        authenticate(prompt, cipher, result) { authenticated ->
            val sealed = authenticated.doFinal(secret.toByteArray(Charsets.UTF_8))
            prefs.edit().putString("biometric_secret", encode(authenticated.iv, sealed)).commit()
            result.success(true)
        }
    }

    private fun unlockWithBiometrics(prompt: String, result: MethodChannel.Result) {
        val stored = prefs.getString("biometric_secret", null)
        val key = keyStore.getKey(BIOMETRIC_KEY, null) as SecretKey?
        if (stored == null || key == null) return result.error("invalidated", null, null)
        val (iv, sealed) = decode(stored)
        val cipher = try {
            Cipher.getInstance(TRANSFORMATION).apply { init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv)) }
        } catch (error: KeyPermanentlyInvalidatedException) {
            // Biometrics changed since the key was made: it can never be used again.
            deleteKey(BIOMETRIC_KEY)
            prefs.edit().remove("biometric_secret").commit()
            return result.error("invalidated", null, null)
        } catch (error: Exception) {
            return result.error("failed", error.javaClass.simpleName, null)
        }
        authenticate(prompt, cipher, result) { authenticated ->
            result.success(String(authenticated.doFinal(sealed), Charsets.UTF_8))
        }
    }

    private fun authenticate(prompt: String, cipher: Cipher, result: MethodChannel.Result, onSuccess: (Cipher) -> Unit) {
        var answered = false
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                if (answered) return
                answered = true
                val authenticated = authResult.cryptoObject?.cipher ?: return result.error("failed", null, null)
                try {
                    onSuccess(authenticated)
                } catch (error: Exception) {
                    result.error("failed", error.javaClass.simpleName, null)
                }
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                if (answered) return
                answered = true
                val cancelled = errorCode == BiometricPrompt.ERROR_USER_CANCELED ||
                    errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON ||
                    errorCode == BiometricPrompt.ERROR_CANCELED
                result.error(if (cancelled) "cancelled" else "failed", errString.toString(), null)
            }
        }
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(prompt)
            .setNegativeButtonText(getString(android.R.string.cancel))
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        BiometricPrompt(this, ContextCompat.getMainExecutor(this), callback).authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    private fun deleteKey(alias: String) {
        try {
            keyStore.deleteEntry(alias)
        } catch (_: Exception) {
        }
    }

    // ---- files ----------------------------------------------------------------------------------

    @Deprecated("Uses the platform result API for a single request.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE_REQUEST) return
        val (content, result) = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) return result.success(false)
        try {
            contentResolver.openOutputStream(uri, "wt")!!.use { it.write(content) }
            result.success(true)
        } catch (error: Exception) {
            result.error("failed", error.javaClass.simpleName, null)
        }
    }

    // ---- clipboard ------------------------------------------------------------------------------

    private val clipboard get() = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    private fun copySensitive(text: String, clearAfterSeconds: Int) {
        val clip = ClipData.newPlainText(CLIP_LABEL, text)
        clip.description.extras = PersistableBundle().apply {
            // Hidden in the clipboard preview and kept out of keyboards' clipboard history.
            putBoolean(if (Build.VERSION.SDK_INT >= 33) ClipDescription.EXTRA_IS_SENSITIVE else "android.content.extra.IS_SENSITIVE", true)
        }
        clipboard.setPrimaryClip(clip)
        copiedText = text
        handler.removeCallbacks(clearTask)
        if (clearAfterSeconds > 0) handler.postDelayed(clearTask, clearAfterSeconds * 1000L)
    }

    /**
     * Clears our copied secret. Something the user copied since is left alone when we can tell;
     * apps in the background can't read the clipboard, so then it is cleared regardless.
     */
    private fun clearClipboard(onlyIfOurs: Boolean) {
        val ours = copiedText ?: return
        copiedText = null
        try {
            val manager = clipboard
            if (onlyIfOurs) {
                val current = manager.primaryClip
                if (current != null && current.itemCount > 0 && current.getItemAt(0).text?.toString() != ours) return
            }
            if (Build.VERSION.SDK_INT >= 28) manager.clearPrimaryClip() else manager.setPrimaryClip(ClipData.newPlainText("", ""))
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        handler.removeCallbacks(clearTask)
        super.onDestroy()
    }

    private fun encode(iv: ByteArray, sealed: ByteArray) =
        Base64.encodeToString(iv, Base64.NO_WRAP) + ":" + Base64.encodeToString(sealed, Base64.NO_WRAP)

    private fun decode(stored: String): Pair<ByteArray, ByteArray> {
        val (iv, sealed) = stored.split(":", limit = 2)
        return Base64.decode(iv, Base64.NO_WRAP) to Base64.decode(sealed, Base64.NO_WRAP)
    }

    companion object {
        private const val KEYSTORE = "AndroidKeyStore"
        private const val SECRETS_KEY = "password_bank_device_secrets"
        private const val BIOMETRIC_KEY = "password_bank_biometric_unlock"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val CLIP_LABEL = "Password Bank"
        private const val SAVE_REQUEST = 4711
    }
}
