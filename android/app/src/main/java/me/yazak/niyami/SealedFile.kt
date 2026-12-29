package me.yazak.niyami

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.spec.GCMParameterSpec

/** A text file only this app can read. Its key stays in Android Keystore, and it is never backed up. */
class SealedFile(context: Context, name: String) {
    private val file = android.util.AtomicFile(context.noBackupFilesDir.resolve(name))
    private val key by lazy {
        val alias = "niyami.passengers"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        store.getKey(alias, null)
            ?: KeyGenerator.getInstance("AES", "AndroidKeyStore")
                .apply {
                    init(
                        KeyGenParameterSpec.Builder(
                                alias,
                                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                            )
                            .setBlockModes("GCM")
                            .setEncryptionPaddings("NoPadding")
                            .build()
                    )
                }
                .generateKey()
    }

    private fun cipher() = Cipher.getInstance("AES/GCM/NoPadding")

    fun read(): String? {
        if (!file.baseFile.exists()) return null
        val bytes = file.readFully()
        val plain =
            cipher().run {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
                doFinal(bytes, 12, bytes.size - 12)
            }
        return String(plain, Charsets.UTF_8)
    }

    fun write(text: String) {
        val bytes =
            cipher().run {
                init(Cipher.ENCRYPT_MODE, key)
                iv + doFinal(text.toByteArray())
            }
        val out = file.startWrite()
        try {
            out.write(bytes)
            file.finishWrite(out)
        } catch (e: Exception) {
            file.failWrite(out)
            throw e
        }
    }
}
