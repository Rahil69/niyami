package me.yazak.niyami.rtl.domain

import org.junit.Assert.assertEquals
import org.junit.Test

class TripsTest {
    @Test fun `places get three characters`() {
        assertEquals("HP1", shortCode("Hulhumalé Phase 1"))
        assertEquals("CAR", shortCode("Carnival"))
        assertEquals("TOW", shortCode("Tow Yard"))
        assertEquals("H1", shortCode("H 1"))
    }
}
