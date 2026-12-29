package me.yazak.niyami.rtl.domain

import java.time.DayOfWeek
import java.time.LocalDate
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ScheduleTest {
    private val sunday = LocalDate.of(2026, 12, 27)

    @Test
    fun `departures run past midnight, and those just gone are left out`() {
        val times = listOf("11:50", "12:05", "00:10")
        assertEquals(listOf("12:05" to 5, "00:10" to 730), upcoming(times, Now(720, sunday)).map { it.time to it.wait })
    }

    @Test
    fun `finds the next sailing, today or on a later day`() {
        val trip = FerryTrip(listOf("SUN", "TUE"), "2026-10-01", listOf(Leg("a", "07:00", "b", "12:10"), Leg("b", "12:15", "c", "13:00")))
        val morning = nextSailing(listOf(trip), Now(6 * 60, sunday))
        assertEquals("07:00", morning?.time)
        assertEquals(60, morning?.wait(Now(6 * 60, sunday)))
        assertEquals("12:15", nextSailing(listOf(trip), Now(8 * 60, sunday), from = "b")?.time)
        assertEquals(DayOfWeek.TUESDAY, nextSailing(listOf(trip), Now(13 * 60, sunday))?.date?.dayOfWeek)
        assertEquals(null, nextSailing(listOf(trip.copy(effectiveFrom = "2027-02-01")), Now(0, sunday)))
        assertEquals(listOf(DayOfWeek.SUNDAY, DayOfWeek.TUESDAY), runningDays(listOf(trip)))
        assertEquals(
            listOf(TripStop("a", null, "07:00"), TripStop("b", "12:10", "12:15"), TripStop("c", "13:00", null)),
            tripStops(trip),
        )
        assertEquals(DayOfWeek.SUNDAY, WEEK.first())
        assertEquals(7, WEEK.toSet().size)
    }
}

class PlacesTest {
    @Test
    fun `names are tidied and searched the way people write them`() {
        assertEquals(PlaceName("Finey", "Haa Dhaalu"), stopName(Service.ATOLL_FERRY, "Hdh.Finey"))
        assertEquals(PlaceName("Hulhumalé Cemetery"), stopName(Service.BUS, "Hulhumale' Cemetery"))
        assertEquals("West Park", stopName(Service.BUS, "WEST PARK").name)
        assertEquals("Airport Domestic Terminal (opposite)", stopName(Service.BUS, "VIA Domestic Termial OPP").name)
        assertEquals("West Park to Hulhumalé Phase 1", stopName(Service.BUS, "West Park to HM Phase 1").name)
        assertTrue(Matcher("hulhumale phase").matches("R1", "West Park to HM Phase 1"))
        assertTrue(Matcher("malé").matches("Male' City"))
        assertTrue(!Matcher("addu").matches("R1", "West Park"))
    }
}

class MotionTest {
    /** 5 km east along a road, then back on its other side. */
    private val road = listOf(LngLat(73.0, 4.0), LngLat(73.045, 4.0), LngLat(73.0, 4.0))
    private val track = Track(road)

    private fun east(metres: Double) = LngLat(73.0 + metres / 111_200, 4.0)

    /** Reports a bus at 10 m/s every 10 seconds, from 1 km along. */
    private fun drive(motion: Motion, seconds: IntRange, onFrame: (Double, LngLat) -> Unit = { _, _ -> }) {
        for (tenth in seconds.first * 10..seconds.last * 10) {
            val time = tenth / 10.0
            if (tenth % 100 == 0) motion.update(east(1000 + time * 10), time)
            onFrame(time, motion.at(time))
        }
    }

    @Test
    fun `a bus keeps moving between reports, close to where it is`() {
        val motion = Motion(track, east(1000.0), 0.0)
        var last: LngLat? = null
        drive(motion, 0..100) { time, shown ->
            last?.takeIf { time > 25 }?.let {
                val speed = (shown.lng - it.lng) * 111_200 * 10
                assertTrue("speed $speed at $time", speed in 1.0..20.0)
                assertTrue(metres(shown, east(1000 + time * 10)) < 60)
            }
            last = shown
        }
    }

    @Test
    fun `an old position is ignored, unless it is still sent later`() {
        val motion = Motion(track, east(1000.0), 0.0)
        drive(motion, 0..50)
        val before = motion.at(50.0)
        motion.update(east(700.0), 52.0)
        assertTrue(metres(motion.at(54.0), before) < 60)
        assertTrue(motion.at(54.0).lng >= before.lng)
        // It has really gone back.
        for (time in 56..80 step 2) motion.update(east(700.0), time.toDouble())
        motion.at(60.0)
        assertTrue(metres(motion.at(80.0), east(700.0)) < 5)
    }

    @Test
    fun `a bus that goes quiet returns to its last report`() {
        val motion = Motion(track, east(1000.0), 0.0)
        drive(motion, 0..50)
        for (tenth in 500..800) motion.at(tenth / 10.0)
        assertTrue(metres(motion.at(80.0), east(1500.0)) < 1)
    }

    @Test
    fun `a road used both ways is told apart by direction`() {
        val motion = Motion(track, east(3000.0), 0.0)
        motion.update(east(2900.0), 10.0)
        val shown = listOf(12.0, 16.0, 20.0).map { motion.at(it).lng }
        assertEquals(shown.sortedDescending(), shown)
        assertTrue(abs(track.length - 2 * 0.045 * 111_200) < 1)
        assertTrue(track.loops)
    }
}

class PaymentPageTest {
    @Test
    fun `a payment ends only on RTL's own site`() {
        assertEquals(true, paymentResult("https://rtl.mv/#/payment/success"))
        assertEquals(true, paymentResult("https://www.rtl.mv/payment/success?id=1"))
        assertEquals(false, paymentResult("https://rtl.mv/#/payment/failure"))
        listOf(
            "https://rtl.mv/",
            "https://pay.example/payment/success",
            "https://pay.example/?next=https://rtl.mv/#/payment/success",
            "https://rtl.mv.example/payment/success",
            "https://bo.rtl.mv:4455/maldives/api/booking/v2/bus/payment/success",
            "http://rtl.mv/payment/success",
            "about:blank",
            "not an address",
        ).forEach { assertEquals(it, null, paymentResult(it)) }
    }
}

class DirectionTest {
    /** East for 5 km. */
    private val road = listOf(LngLat(73.0, 4.0), LngLat(73.045, 4.0))

    @Test
    fun `a bus faces the way it moves`() {
        val there = Motion(Track(road), LngLat(73.0, 4.0), 0.0)
        assertEquals(90.0, there.course(0.0)!!, 1.0)
        val thereAndBack = Motion(Track(road + LngLat(73.0, 4.0)), LngLat(73.02, 4.0), 0.0)
        assertEquals("both ways are possible", null, thereAndBack.course(0.0))
        thereAndBack.update(LngLat(73.0192, 4.0), 10.0)
        assertEquals(-90.0, thereAndBack.course(10.0)!!, 1.0)
    }

    @Test
    fun `a bus counts as stopped until it really moves`() {
        val bus = Motion(null, LngLat(73.0, 4.0), 0.0)
        assertTrue(!bus.isStopped(20.0))
        // A standing bus can report a slightly different position.
        bus.update(LngLat(73.00004, 4.0), 20.0)
        assertTrue(bus.isStopped(30.0))
        bus.update(LngLat(73.0008, 4.0), 31.0)
        assertTrue(!bus.isStopped(31.0))
    }
}

class LineProgressTest {
    private fun detail(path: List<LngLat>, vararg stops: LngLat) = LineDetail(
        Line(
            "bus-1", Service.BUS, "1", "R1", "", "", "#ff0000",
            stops = stops.mapIndexed { index, point -> LineStop("bus-$index", "$index", point, emptyList()) },
        ),
        LinePath(listOf(path), isApproximate = false),
    )

    // Out along a road and back, with the second and fourth stop at the same place.
    private val a = LngLat(73.0, 4.0)
    private val b = LngLat(73.02, 4.0)
    private val c = LngLat(73.04, 4.0)
    private val bus = Vehicle("C1", LngLat(73.01, 4.0))

    @Test
    fun `arrivals tell the two directions of a road apart, until the bus moves`() {
        val route = detail(listOf(a, c, a), a, b, c, b, a)
        fun place(vararg arrivals: Arrival) = LineProgress(route).places(listOf(bus), arrivals.toList(), 0.0).singleOrNull()?.at
        assertEquals(null, place())
        assertEquals(0.5, place(Arrival("bus-1", "C1", 1))!!, 0.05)
        assertEquals(3.5, place(Arrival("bus-4", "C1", 1))!!, 0.05)

        val progress = LineProgress(route)
        progress.places(listOf(bus), emptyList(), 0.0)
        val moved = bus.copy(point = LngLat(73.0092, 4.0))
        assertEquals(3.5, progress.places(listOf(moved), emptyList(), 10.0).single().at, 0.1)
    }

    @Test
    fun `a round trip can be listed from any place on it`() {
        val north = LngLat(73.02, 4.02)
        // The road is drawn from the second stop.
        val route = detail(listOf(c, north, a, c), a, c, north)
        val place = LineProgress(route).places(listOf(bus), emptyList(), 0.0).single()
        assertEquals(0.25, place.at, 0.05)
    }
}
