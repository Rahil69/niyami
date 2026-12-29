package me.yazak.niyami.rtl.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TripsTest {
    private fun line(id: String, service: Service, vararg stops: String) = Line(
        id, service, id, id, id, "Area", "#000000",
        stops = stops.map { LineStop(it, it, LngLat(73.5, 4.1), listOf("08:0${stops.indexOf(it)}")) },
    )

    private val loop = line("loop", Service.BUS, "a", "b", "c", "d")
    private val short = line("short", Service.BUS, "d", "a")
    private val ferry = line("ferry", Service.ATOLL_FERRY, "x", "y", "z")
    private val all = listOf(loop, short, ferry)

    @Test fun `a bus goes round and a ferry goes back`() {
        assertEquals(listOf(1), ridesFor(Trip("a", "b"), all).map { it.stops })
        assertEquals(listOf(3), ridesFor(Trip("b", "a"), all).map { it.stops })
        assertEquals(listOf(2), ridesFor(Trip("z", "x"), all).map { it.stops })
    }

    @Test fun `the shortest ride comes first, with the times of where it starts`() {
        val rides = ridesFor(Trip("a", "d"), all)
        assertEquals(listOf("short", "loop"), rides.map { it.line.id })
        assertEquals(listOf("08:01"), rides.first().departures)
    }

    @Test fun `an open or pointless trip has no rides`() {
        assertTrue(ridesFor(Trip("a"), all).isEmpty())
        assertTrue(ridesFor(Trip("a", "a"), all).isEmpty())
        assertTrue(ridesFor(Trip("a", "x"), all).isEmpty())
    }

    @Test fun `only places on the same route can be reached`() {
        assertEquals(setOf("b", "c", "d"), reachableFrom("a", all))
        assertEquals(setOf("x", "z"), reachableFrom("y", all))
    }

    @Test fun `nobody gets on where the bus only lets people off`() {
        val flats = line("r7", Service.BUS, "a", "MWSC FLAT (DROP-OFF ONLY)", "b")
        assertEquals(1, ridesFor(Trip("a", "MWSC FLAT (DROP-OFF ONLY)"), listOf(flats)).size)
        assertTrue(ridesFor(Trip("MWSC FLAT (DROP-OFF ONLY)", "b"), listOf(flats)).isEmpty())
    }

    @Test fun `places get three characters`() {
        assertEquals("HP1", shortCode("Hulhumalé Phase 1"))
        assertEquals("CAR", shortCode("Carnival"))
        assertEquals("TOW", shortCode("Tow Yard"))
        assertEquals("H1", shortCode("H 1"))
    }
}
