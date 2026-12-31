package me.yazak.niyami.rtl.domain

import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TravelPlacesTest {
    private val male = LngLat(73.509, 4.175)
    private val phase1 = LngLat(73.540, 4.212)
    private val phase2 = LngLat(73.545, 4.230)

    private fun line(id: String, area: String, vararg stops: Pair<String, LngLat>, service: Service = Service.BUS) = Line(
        id, service, id, id, id, area, "#000000", stops = stops.map { (name, at) -> LineStop("${service.id}-$name", name, at, emptyList()) },
    )

    @Test fun `stops belong to islands`() {
        fun code(lng: Double, lat: Double, area: String) = Island.at(LngLat(lng, lat), area)?.code
        assertEquals("MLE", code(73.509, 4.175, "Greater Male'"))
        assertEquals("VIA", code(73.529, 4.191, "Greater Male'"))
        assertEquals("HM1", code(73.540, 4.212, "Greater Male'"))
        assertEquals("HM2", code(73.545, 4.230, "Greater Male'"))
        assertEquals("VML", code(73.485, 4.173, "Greater Male'"))
        assertEquals("HIT", code(73.090, -0.6, "Addu City"))
        assertNull(code(73.230, -0.58, "Addu City"))
        assertNull(code(73.5, 5.0, "Haa Alif"))
    }

    @Test fun `routes that change islands are planned by island`() {
        val lines = listOf(
            line("A", "Greater Male'", "m1" to male, "h1" to phase1, "h2" to phase2),
            line("B", "Greater Male'", "h1" to phase1, "h2" to phase2),
        )
        val network = networksOf(lines).single()
        assertEquals(listOf("MLE", "HM1", "HM2"), network.places.map { it.code })
        val (malePlace, one, two) = network.places
        assertEquals(listOf("A"), network.routes(malePlace, two).map { it.id })
        // Within Hulhumalé, the one that never leaves it costs less.
        assertEquals(listOf("B"), network.routes(one, two).map { it.id })
        assertTrue(network.routes(one, one).isEmpty())
    }

    @Test fun `routes on one island are planned by stop`() {
        val a = LngLat(73.100, 6.60)
        val b = LngLat(73.110, 6.61)
        val network = networksOf(listOf(line("1", "Kulhudhuffushi", "Harbour" to a, "Old Hospital" to b))).single()
        assertEquals(listOf("HAR", "OHO"), network.places.map { it.code })
        val (from, to) = checkNotNull(network.suggest(b, Random(1)))
        assertEquals("OHO", from.code)
        assertEquals("HAR", to.code)
    }

    @Test fun `the closest route comes first`() {
        val lines = listOf(
            line("A", "Greater Male'", "m1" to male, "h1" to phase1),
            line("B", "Greater Male'", "h1" to phase1, "h2" to phase2),
        )
        val network = networksOf(lines).single()
        assertEquals(listOf("A", "B"), network.linesFrom(male).map { it.id })
        assertEquals(listOf("B", "A"), network.linesFrom(phase2).map { it.id })
    }

    @Test fun `places far apart are not one network`() {
        val lines = listOf(
            line("1", "X", "a" to LngLat(73.0, 1.0), "b" to LngLat(73.01, 1.0)),
            line("2", "X", "c" to LngLat(73.5, 1.0), "d" to LngLat(73.51, 1.0)),
            line("3", "X", "b" to LngLat(73.01, 1.0), "e" to LngLat(73.02, 1.0)),
        )
        val networks = networksOf(lines)
        assertEquals(listOf(3, 2), networks.map { it.places.size })
        assertEquals(2, checkNotNull(networks.near(LngLat(73.5, 1.0))).places.size)
        assertNull(emptyList<Network>().near(male))
    }

    @Test fun `you get on at the side of the road that goes there`() {
        // Past h1, on to the end, and back over the other side before Malé.
        val line = line(
            "A", "Greater Male'",
            "m1" to male, "h1 out" to LngLat(73.5400, 4.212), "h2" to phase2, "h1 back" to LngLat(73.5402, 4.212),
        )
        val network = networksOf(listOf(line)).single()
        val (malePlace, one, two) = network.places
        val near = LngLat(73.5400, 4.212)
        assertEquals("h1 back", one.boarding(line, near, malePlace)?.name)
        assertEquals("h1 out", one.boarding(line, LngLat(73.5402, 4.212), two)?.name)
        assertNotNull(two.boarding(line, near, malePlace))
    }

    @Test fun `nobody gets on where the bus only lets people off`() {
        val line = line("7", "X", "FLAT (DROP-OFF ONLY)" to LngLat(73.0, 1.0), "b" to LngLat(73.01, 1.0))
        val place = networksOf(listOf(line)).single().places.first { "FLAT" in it.name.uppercase() }
        assertNull(place.boarding(line, male, null))
    }

    @Test fun `every stop has a code of its own`() {
        val stops = (1..60).map { Stop("bus-$it", listOf("BUS STOP $it", "OPP BUS STOP", "Carnival", "Sosun Magu")[it % 4], male, Service.BUS, "X", emptyList()) }
        val codes = stopCodes(stops)
        assertEquals(60, codes.values.toSet().size)
        assertTrue(codes.values.all { it.length == 3 && it.all { letter -> letter in 'A'..'Z' } })
        assertEquals(codes, stopCodes(stops.shuffled(Random(2))))
    }

    @Test fun `RTL's names of islands are the same places`() {
        assertEquals(islandKey("M-Feydhoo"), islandKey("S.Maradhoofeydhoo"))
        assertEquals(islandKey("Malé"), islandKey("Male'"))
        assertEquals(islandKey("Hulhulé (Airport)"), islandKey("K. Hulhule"))
        assertTrue(islandKey("Hulhumalé Phase 1") != islandKey("Malé"))
    }
}
