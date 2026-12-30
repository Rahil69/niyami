package me.yazak.niyami.rtl.domain

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ComingTest {
    private val now = Now(8 * 60, LocalDate.of(2027, 1, 4))
    private val line = Line(
        "bus-1", Service.BUS, "1", "1", "1", "X", "#000000",
        stops = listOf(LineStop("a", "a", LngLat(73.0, 4.0), listOf("07:50", "08:20", "09:00")), LineStop("b", "b", LngLat(73.0, 4.0), emptyList())),
    )

    @Test fun `what RTL expects now comes before the timetable`() {
        val live = LiveLine(emptyList(), listOf(Arrival("a", "bus", 7), Arrival("a", "other", 3), Arrival("b", "bus", 1)))
        assertEquals(Coming.Live(3), comingTo(line, "a", live, now))
        assertEquals(Coming.Timetabled("08:20", 20), comingTo(line, "a", LiveLine(emptyList(), emptyList()), now))
        assertEquals(20, comingTo(line, "a", null, now).wait)
    }

    @Test fun `nothing more comes`() {
        assertNull(comingTo(line, "b", null, now))
        assertNull(comingTo(line, "a", null, now.copy(minutes = 1_300)))
        assertNull(comingTo(line, null, null, now))
        assertEquals(Int.MAX_VALUE, null.wait)
    }
}
