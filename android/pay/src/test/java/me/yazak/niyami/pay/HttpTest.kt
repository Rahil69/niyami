package me.yazak.niyami.pay

import me.yazak.niyami.engine.*
import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.*
import org.junit.Test

class HttpTest {
    @Test fun formEncodingKeepsSignedValuesIntact() {
        assertEquals("a%2Bb%2F%3D%3D%20%C3%A9~", formEncode("a+b/== é~"))
        assertEquals("<é>", decodeBody(byteArrayOf('<'.code.toByte(), 0xE9.toByte(), '>'.code.toByte()), "text/html"))
        assertEquals("&lt;", htmlUnescape("&amp;lt;"))
    }

    @Test fun seededCookiesStayOnTheirHostAndAreReplaced() {
        val jar = MemoryCookieJar(listOf(SeedCookie("book.maldivian.aero", "s", "old"), SeedCookie("maldivian.aero", "t", "1")))
        val book = "https://book.maldivian.aero/plnext/".toHttpUrl()
        assertEquals(listOf("old"), jar.loadForRequest(book).map { it.value })
        jar.saveFromResponse(book, listOf(Cookie.Builder().name("s").value("new").domain("maldivian.aero").build()))
        assertEquals(listOf("new"), jar.loadForRequest(book).map { it.value })
        assertTrue(jar.loadForRequest("https://example.com/".toHttpUrl()).isEmpty())
    }
}
