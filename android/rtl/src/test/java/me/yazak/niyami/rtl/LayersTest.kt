package me.yazak.niyami.rtl

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The build already stops the domain and data layers from using the ones above them.
 * `RtlServices` needs the data layer to put everything together, so here a test keeps the screens out of it.
 */
class LayersTest {
    @Test
    fun `screens only know the domain`() {
        val screens = File("src/main/java/me/yazak/niyami/rtl").walk().filter { it.extension == "kt" && it.name != "RtlServices.kt" }.toList()
        assertTrue("no screens were found", screens.isNotEmpty())
        val wrong = screens.filter { "me.yazak.niyami.rtl.data" in it.readText() }.map { it.name }
        assertEquals(emptyList<String>(), wrong)
    }
}
