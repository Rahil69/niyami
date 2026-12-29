package me.yazak.niyami

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.compose.runtime.*
import java.security.KeyStore
import java.time.LocalDate
import java.util.UUID
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec
import org.json.*

class Passenger(
    val id: String = UUID.randomUUID().toString(),
    val type: String = "ADT",
    val label: String = "Adult",
) {
    val fields =
        mutableStateMapOf(
            "email" to "",
            "dial" to "960",
            "mobile" to "",
            "TITLE" to "MR",
            "FIRST_NAME" to "",
            "LAST_NAME" to "",
            "NATIONALITY" to "MV",
            "DATE_OF_BIRTH" to LocalDate.now().minusYears(30).toString(),
            "TYPE" to "P",
            "NUMBER" to "",
            "GENDER" to "M",
            "ISSUING_COUNTRY" to "MV",
            "EXPIRY_DATE" to LocalDate.now().plusYears(5).toString(),
        )

    operator fun get(key: String) = fields.getValue(key)

    val name
        get() = this["FIRST_NAME"] + " " + this["LAST_NAME"]

    val canSave
        get() = this["FIRST_NAME"].isNotBlank() || this["LAST_NAME"].isNotBlank()

    fun applySaved(saved: Passenger, contact: Passenger) {
        fields.putAll(saved.fields)
        if (saved["email"].isNotBlank()) contact.fields["email"] = saved["email"]
        if (saved["mobile"].isNotBlank()) {
            contact.fields["dial"] = saved["dial"]
            contact.fields["mobile"] = saved["mobile"]
        }
    }

    fun valid(key: String) =
        when (key) {
            "FIRST_NAME",
            "LAST_NAME" -> this[key].trim().matches(Regex("[a-zA-Z '-]{2,}"))
            "NATIONALITY",
            "ISSUING_COUNTRY" -> this[key].matches(Regex("[A-Z]{2}"))
            "NUMBER" -> this[key].matches(Regex("[a-zA-Z0-9]{4,}"))
            else -> true
        }

    val valid
        get() = fields.keys.all(::valid)

    fun appendTo(names: MutableMap<String, String>, docs: MutableMap<String, String>) {
        names["TRAVELLER_TYPE_$id"] = type
        names["APIS_PR_TDOC_${id}_GLOBAL_DEFAULT_1"] = "PSPT_BK_GLOBAL_DEFAULT_1"
        fields.forEach { (key, raw) ->
            if (key.first().isLowerCase()) return@forEach
            val value =
                if (key == "DATE_OF_BIRTH" || key == "EXPIRY_DATE") raw.replace("-", "") + "0000"
                else raw.trim()
            if (
                key in listOf("TITLE", "FIRST_NAME", "LAST_NAME", "NATIONALITY") ||
                    (key == "DATE_OF_BIRTH" && type != "ADT")
            )
                names["${key}_$id"] = value
            if (key != "TITLE")
                docs["IDENTITY_DOCUMENT_${key}_${id}_PSPT_BK_GLOBAL_DEFAULT_1"] = value
        }
    }
}

// An edit keeps its position. Saving the same traveller from another booking
// keeps the profile ID, independently of the booking engine's traveller ID.
internal fun List<Passenger>.withProfile(person: Passenger): List<Passenger> {
    val index =
        indexOfFirst { it.id == person.id }.takeIf { it >= 0 }
            ?: indexOfFirst { saved ->
                listOf("FIRST_NAME", "LAST_NAME", "NUMBER").all {
                    saved[it].trim().equals(person[it].trim(), ignoreCase = true)
                }
            }
    if (index < 0) return this + person
    return toMutableList().apply {
        this[index] = Passenger(this[index].id).apply { fields.putAll(person.fields) }
    }
}

// Only passenger profiles are persisted. Keep the encryption key in Android Keystore.
class PassengerStore(context: Context, fileName: String = "passengers") {
    val people = mutableStateListOf<Passenger>()
    private val file = android.util.AtomicFile(context.noBackupFilesDir.resolve(fileName))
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

    fun load() {
        if (!file.baseFile.exists()) return
        val bytes = file.readFully()
        val plain =
            cipher().run {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, bytes, 0, 12))
                doFinal(bytes, 12, bytes.size - 12)
            }
        people.addAll(
            JSONArray(String(plain, Charsets.UTF_8)).objects().map { data ->
                Passenger(data.getString("id")).apply {
                    fields.keys.toList().forEach { fields[it] = data.getString(it) }
                }
            }
        )
    }

    fun update(person: Passenger, delete: Boolean = false) {
        val next =
            if (delete) people.filterNot { it.id == person.id } else people.withProfile(person)
        val json = JSONArray(next.map { JSONObject(it.fields.toMap()).put("id", it.id) })
        val bytes =
            cipher().run {
                init(Cipher.ENCRYPT_MODE, key)
                iv + doFinal(json.toString().toByteArray())
            }
        val out = file.startWrite()
        try {
            out.write(bytes)
            file.finishWrite(out)
        } catch (e: Exception) {
            file.failWrite(out)
            throw e
        }
        people.clear()
        people.addAll(next)
    }
}
