package me.yazak.niyami.rtl.data

import me.yazak.niyami.rtl.domain.FerryTrip
import me.yazak.niyami.rtl.domain.Leg
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class TimetableTest {
    @Test
    fun `reads wrapped names and trips that continue on the next page`() {
        val wrapped = listOf(
            PageText(78.0, 460.0, "b"),
            PageText(242.0, 460.0, "12:15 PM"),
            PageText(479.0, 467.0, "01:00 PM"),
            PageText(315.0, 467.0, "Ga."),
            PageText(315.0, 453.0, "Kandu"),
        )
        val first = listOf(timetableHeader) + timetableLeg(500.0, "a", "07:00 AM", "b", "12:10 PM") + wrapped
        val legs = listOf(Leg("a", "07:00", "b", "12:10"), Leg("b", "12:15", "Ga.Kandu", "13:00"))
        assertEquals(
            mapOf("Z1R1" to listOf(FerryTrip(listOf("SUN", "TUE"), "2026-10-01", legs))),
            readTimetable(listOf(first, timetableFooter)),
        )
    }

    @Test
    fun `refuses a page with anything missing`() {
        val page = timetablePage("07:00 AM").single()
        for (index in page.indices) {
            assertThrows("without ${page[index].text}", IllegalStateException::class.java) {
                readTimetable(listOf(page.filterIndexed { at, _ -> at != index }))
            }
        }
    }
}
