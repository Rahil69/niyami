package me.yazak.niyami

import android.webkit.WebResourceResponse
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

private val PICTURES = Regex("""\.(png|jpe?g|gif|webp|avif|svg|ico|woff2?|ttf|mp4)$""", RegexOption.IGNORE_CASE)
private val TRACKERS =
    listOf("googletagmanager.com", "google-analytics.com", "analytics.google.com", "doubleclick.net", "fonts.googleapis.com", "fonts.gstatic.com")
private val GOOGLE_ADS = Regex("""^/(ads|pagead|rmkt|ccm|g/collect)\b.*""")

/**
 * The pictures, fonts and trackers of the airline's home page. Nobody sees that page, and they are
 * most of its 7 MB. Its security check only starts after all of them have loaded, which took slow
 * phones most of a minute. The check's own files, and every script of the airline, are left alone.
 */
internal fun isDeadWeight(address: String): Boolean {
    val url = address.toHttpUrlOrNull() ?: return false
    val host = url.host
    return when {
        host == "maldivian.aero" || host == "www.maldivian.aero" -> PICTURES.containsMatchIn(url.encodedPath)
        TRACKERS.any { host == it || host.endsWith(".$it") } -> true
        host.startsWith("www.google.") -> GOOGLE_ADS.matches(url.encodedPath)
        else -> false
    }
}

/** The program and looks of the airline's booking pages, without the flights and their protection. */
internal fun isBookingInterface(address: String): Boolean {
    val url = address.toHttpUrlOrNull() ?: return false
    return url.host == "book.maldivian.aero" && url.encodedPath.startsWith("/plnext/") && "/static/" in url.encodedPath
}

internal fun nothing() = WebResourceResponse("text/plain", "utf-8", 204, "No Content", emptyMap(), "".byteInputStream())
