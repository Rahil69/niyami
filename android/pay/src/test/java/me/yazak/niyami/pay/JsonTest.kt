package me.yazak.niyami.pay

import me.yazak.niyami.engine.*
import org.junit.Assert.*
import org.junit.Test

class JsonTest {
    private val json = parseJson("""{"a":{"b":[1, 2.0, 2.5, "3", true, null]},"big":12345678901234567890}""")

    @Test fun walksAndCoerces() {
        assertEquals(listOf("1", "2", "2.5", "3", "true", null), (0..5).map { json["a"]["b"][it].text })
        assertEquals("12345678901234567890", json["big"].text)
        assertNull(json["a"]["b"][0].string)
        assertNull(json["a"]["b"][3].number)
        assertEquals(true, json["a"]["b"][4].bool)
    }

    @Test fun missingStepsAreNull() {
        assertNull(json["x"]["y"][9].text)
        assertTrue(json["a"]["b"][5].isNull)
        assertTrue(json["a"]["b"][99].isNull)
        assertNull(parseJson("<html><body>x</body></html>").obj)
        assertNull(parseJson("").obj)
    }
}
