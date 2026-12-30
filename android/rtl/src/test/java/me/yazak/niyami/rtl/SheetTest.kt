package me.yazak.niyami.rtl

import org.junit.Assert.assertEquals
import org.junit.Test

class SheetTest {
    private val stops = mapOf(Rise.PEEK to 1900f, Rise.FULL to 300f)

    private fun next(from: Rise, at: Float, speed: Float) = nextStop(stops, from, at, speed, far = 150f)

    @Test
    fun `a quick swipe goes on to the other stop`() {
        assertEquals(Rise.PEEK, next(Rise.FULL, at = 350f, speed = 3000f))
        assertEquals(Rise.FULL, next(Rise.PEEK, at = 1850f, speed = -3000f))
    }

    @Test
    fun `a slow swipe goes on once it is far enough`() {
        assertEquals(Rise.PEEK, next(Rise.FULL, at = 500f, speed = 0f))
        assertEquals(Rise.FULL, next(Rise.FULL, at = 400f, speed = 0f))
        assertEquals(Rise.FULL, next(Rise.PEEK, at = 1700f, speed = 0f))
        assertEquals(Rise.PEEK, next(Rise.PEEK, at = 1800f, speed = 0f))
    }

    @Test
    fun `a swipe past the last stop stays there`() {
        assertEquals(Rise.FULL, next(Rise.FULL, at = 300f, speed = -3000f))
        assertEquals(Rise.PEEK, next(Rise.PEEK, at = 1900f, speed = 3000f))
    }
}
