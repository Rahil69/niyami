package me.yazak.niyami.engine

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

const val HTML_ACCEPT = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"

/** Run [block], turning any failure into null, but never swallowing a cancellation. */
inline fun <T> attempt(block: () -> T): T? = try {
    block()
} catch (e: CancellationException) {
    throw e
} catch (_: Exception) {
    null
}

class HttpReply(
    val status: Int,
    val contentType: String,
    val bytes: ByteArray,
    val url: HttpUrl,
    val location: String?,
) {
    val isSuccessful get() = status in 200..299
    val body: String by lazy { decodeBody(bytes, contentType) }
}

/** Send a request and read the whole reply off the main thread. Cancelling stops the call. */
suspend fun OkHttpClient.send(request: Request): HttpReply = suspendCancellableCoroutine { cont ->
    val call = newCall(request)
    cont.invokeOnCancellation { call.cancel() }
    call.enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) {
            if (cont.isActive) cont.resumeWithException(e)
        }

        override fun onResponse(call: Call, response: Response) {
            val reply = try {
                response.use {
                    HttpReply(
                        status = it.code,
                        contentType = it.header("Content-Type").orEmpty(),
                        bytes = it.body.bytes(),
                        url = it.request.url,
                        location = it.header("Location"),
                    )
                }
            } catch (e: IOException) {
                if (cont.isActive) cont.resumeWithException(e)
                return
            }
            if (cont.isActive) cont.resume(reply)
        }
    })
}

/**
 * Decode with the reply's charset. The engine serves `iso-8859-1`, whose high bytes
 * aren't valid UTF-8; Latin-1 maps every byte, so it is also the fallback.
 */
fun decodeBody(bytes: ByteArray, contentType: String): String {
    val type = contentType.lowercase()
    if ("iso-8859-1" in type || "latin1" in type || "windows-1252" in type) {
        return String(bytes, Charsets.ISO_8859_1)
    }
    return try {
        Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
    } catch (_: CharacterCodingException) {
        String(bytes, Charsets.ISO_8859_1)
    }
}

/** Percent-encode everything but unreserved characters, so `+` in signed values survives. */
fun formEncode(value: String): String = buildString {
    for (byte in value.toByteArray()) {
        val char = (byte.toInt() and 0xFF).toChar()
        if (char in 'a'..'z' || char in 'A'..'Z' || char in '0'..'9' || char in "-._~") {
            append(char)
        } else {
            append('%').append("%02X".format(byte.toInt() and 0xFF))
        }
    }
}

fun formBody(fields: Map<String, String>): RequestBody = fields.entries
    .joinToString("&") { "${formEncode(it.key)}=${formEncode(it.value)}" }
    .toByteArray()
    // Bytes, not a String: OkHttp would add a charset to the content type.
    .toRequestBody("application/x-www-form-urlencoded".toMediaType())

fun htmlUnescape(value: String): String = value
    .replace("&quot;", "\"")
    .replace("&#34;", "\"")
    .replace("&#39;", "'")
    .replace("&lt;", "<")
    .replace("&gt;", ">")
    .replace("&amp;", "&")

/** A cookie copied from the WebView, which only reveals its name and value. */
data class SeedCookie(val host: String, val name: String, val value: String)

/** Cookies for one exchange, held in memory only. */
class MemoryCookieJar(seeds: List<SeedCookie> = emptyList()) : CookieJar {
    private class Entry(val cookie: Cookie, val seeded: Boolean)

    private val entries = mutableListOf<Entry>()

    init {
        for (seed in seeds) {
            val cookie = Cookie.Builder()
                .name(seed.name).value(seed.value)
                .hostOnlyDomain(seed.host).path("/").secure()
                .build()
            entries += Entry(cookie, seeded = true)
        }
    }

    fun put(cookie: Cookie) = synchronized(entries) {
        entries.removeAll { it.isReplacedBy(cookie) }
        if (cookie.expiresAt > System.currentTimeMillis()) entries += Entry(cookie, seeded = false)
    }

    fun all(): List<Cookie> = synchronized(entries) { entries.map { it.cookie } }

    fun value(name: String): String? = synchronized(entries) {
        entries.firstOrNull { it.cookie.name == name }?.cookie?.value
    }

    override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) = cookies.forEach(::put)

    override fun loadForRequest(url: HttpUrl): List<Cookie> = synchronized(entries) {
        entries.map { it.cookie }.filter { it.matches(url) }
    }

    private fun Entry.isReplacedBy(new: Cookie): Boolean {
        if (cookie.name != new.name) return false
        if (cookie.domain == new.domain && cookie.path == new.path) return true
        // A seed's real domain and path are unknown, so any newer value that
        // covers its host is taken as its replacement.
        return seeded && (cookie.domain == new.domain || cookie.domain.endsWith(".${new.domain}"))
    }
}
