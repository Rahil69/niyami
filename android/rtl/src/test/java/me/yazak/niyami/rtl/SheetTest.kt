package me.yazak.niyami.rtl

import org.junit.Assert.assertEquals
import org.junit.Test

class SheetTest {
    private val stops = mapOf(Rise.PEEK to 1900f, Rise.HALF to 1400f, Rise.FULL to 80f)

    private fun next(from: Rise, at: Float, speed: Float) = nextStop(stops, from, at, speed, far = 150f)

    @Test
    fun `a quick swipe goes on to the next stop`() {
        assertEquals(Rise.FULL, next(Rise.HALF, at = 1300f, speed = -3000f))
        assertEquals(Rise.PEEK, next(Rise.HALF, at = 1450f, speed = 3000f))
        assertEquals(Rise.HALF, next(Rise.PEEK, at = 1850f, speed = -3000f))
        assertEquals(Rise.HALF, next(Rise.FULL, at = 200f, speed = 3000f))
    }

    @Test
    fun `a slow swipe goes on once it is far enough`() {
        assertEquals(Rise.FULL, next(Rise.HALF, at = 1200f, speed = 0f))
        assertEquals(Rise.HALF, next(Rise.HALF, at = 1300f, speed = 0f))
        assertEquals(Rise.HALF, next(Rise.PEEK, at = 1700f, speed = 0f))
        assertEquals(Rise.FULL, next(Rise.PEEK, at = 300f, speed = 0f))
        assertEquals(Rise.HALF, next(Rise.FULL, at = 400f, speed = 0f))
    }

    @Test
    fun `a swipe past the last stop stays there`() {
        assertEquals(Rise.FULL, next(Rise.HALF, at = 80f, speed = -3000f))
        assertEquals(Rise.PEEK, next(Rise.PEEK, at = 1900f, speed = 3000f))
    }
}
