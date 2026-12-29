package me.yazak.niyami.rtl.data

import java.io.IOException
import java.util.Base64
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.Reason
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.TicketOrder
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.stopsOf
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

private const val MINUTE = 60_000L

private fun stop(code: String, order: Int = 1, times: List<String> = emptyList(), lat: String = "4.1705", lng: String = "73.5092") =
    """{"code":"$code","name":"Stop $code ","order":$order,"latitude":"$lat","longitude":"$lng","timings":[${
        times.withIndex().reversed().joinToString { (index, time) -> """{"order":$index,"timing":"$time"}""" }
    }]}"""

private fun bus(code: String, number: String, vararg stops: String, color: String = "#e9222a") =
    """{"code":"$code","routeNumber":"$number","name":"Route $number","depotName":"Greater Male'",
        "color":"$color","fare":10,"busRouteStopList":[${stops.joinToString()}]}"""

private fun ferry(code: String, name: String, vararg directions: List<String>) =
    """{"code":"$code","name":"$name","description":"$name trip","stops":[${
        directions.flatMapIndexed { number, items ->
            items.mapIndexed { order, item ->
                """{"order":$order,"direction":${number + 1},"stop":${stop(item, lat = "5.0", lng = "73.0")}}"""
            }
        }.reversed().joinToString()
    }]}"""

private fun product(code: String, fare: String, distance: String = "null") =
    """{"code":"$code","label":"Ticket $code","tripCount":1,"fare":$fare,"distanceFareComponent":$distance}"""

/** Stands in for RTL. */
private class FakeRtl {
    val calls = mutableListOf<Pair<String, String?>>()
    val down = mutableSetOf<String>()
    val kept = mutableMapOf<String, Kept.Item>()
    var now = 0L
    var pages = listOf<List<PageText>>()

    /** Timetables to give once each, before the usual one. */
    val readings = ArrayDeque<List<List<PageText>>>()
    val replies = mutableMapOf(
        "bus/routedetails" to """{"routeResponse":[
            ${bus("10", "R10", stop("1"), stop("2", 2), color = "red;}")},
            ${bus("2", "R2", stop("2", 2), stop("1", 1, listOf("19:45:00", "00:10:00")))}],
            "atollRouteResponse":[{"routeResponse":[${bus("30", "LR01", stop("9", lat = "-0.6098", lng = "73.0932"))}]}]}""",
        "vessel/routedetails" to """[{"code":"119","routeNumber":"MVML","name":"Vilimale Ferry","color":"#17bf03",
            "fare":3.25,"stopList":[${stop("1", times = listOf("20:00:00"))},${stop("3", lat = "", lng = "")}]}]""",
        "ferries/backofficeinfo" to """{"ferryZones":[
            {"name":"Zone 1","code":"101","ferryRoutes":[${ferry("7", "Z1R1", listOf("a", "b"), listOf("b", "a"))}]},
            {"name":"Zone 2","code":"102","ferryRoutes":[${ferry("8", "Z2H1Old", listOf("a", "b"))}]}]}""",
        "bus/roadshape" to """{"roadShape":{"features":[{"geometry":
            {"type":"MultiLineString","coordinates":[[[73.50000001,4.1],[73.6,4.2]]]}}]}}""",
        "bus/livedata" to """{"busList":[{"busCode":"C1","latitude":4.2,"longitude":73.5},
            {"busCode":"C2","latitude":null,"longitude":null}],"eta":[]}""",
        "bus/livecoordinates" to """{"busList":[{"busCode":"C3","latitude":4.3,"longitude":73.6}]}""",
        "bus/eta" to """{"eta":[{"eta":"10 Minutes ","busCode":"C1","stopCode":"2"},
            {"eta":"Entering the station","busCode":"C1","stopCode":"1"},{"eta":"N/A","busCode":"C1","stopCode":"1"}]}""",
        "boatTracking/liveSchedules" to """{"zoneList":[]}""",
        "boatTracking/allRoutes" to """{"zoneList":[{"routeList":[{"routeName":"Z1R1","color":"#e84e4e"}]}]}""",
        "bus/productdetails" to
            """{"products":[${product("201", "10")},${product("401", "20")}],"afcConstants":{"maxNoOfPasngrsPerBooking":"10"}}""",
        "vessel/productdetails" to
            """{"products":[${product("124", "3.25")}],"afcConstants":{"maxNoOfPasngrsPerBooking":"5"}}""",
        "bus/bookticket" to """{"bookingId":77}""",
        "vessel/bookticket" to """{"bookingId":78}""",
        "bus/payment" to """{"url":"https://pay.example/session?id=77"}""",
        "vessel/payment" to """{"url":"https://pay.example/session?id=78"}""",
        "allSchedules/101" to """{"content":"${twice("pdf")}"}""",
    )

    fun client() = RtlClient(
        http = { url, body, _ ->
            val name = url.split("/").takeLast(2).joinToString("/")
            synchronized(calls) { calls += name to body }
            if (name in down) throw IOException("Status 500")
            replies.getValue(name)
        },
        kept = object : Kept {
            override fun read(key: String) = kept[key]

            override fun write(key: String, item: Kept.Item) {
                kept[key] = item
            }
        },
        pdf = { readings.removeFirstOrNull() ?: pages },
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
        now = { now },
    )

    fun count(name: String) = calls.count { it.first == name }

    fun orders() = calls.filter { "bookticket" in it.first || "payment" in it.first }

    private fun twice(text: String): String {
        val once = Base64.getEncoder().encodeToString(text.toByteArray())
        return Base64.getEncoder().encodeToString(once.toByteArray())
    }
}

class RtlClientTest {
    private val rtl = FakeRtl()
    private val client = rtl.client()

    private fun fails(action: suspend () -> Unit): Reason =
        assertThrows(TransportError::class.java) { runBlocking { action() } }.reason

    // --- Routes ----------------------------------------------------------------------

    @Test
    fun `routes are sorted, without retired ones`() = runBlocking {
        val lines = client.lines()
        assertEquals(
            listOf("bus-2", "bus-10", "bus-30", "harbour-ferry-119", "atoll-ferry-7", "atoll-ferry-7-2"),
            lines.map { it.id },
        )
        assertEquals("#0b57d0", lines[1].color)
        assertEquals("#e84e4e", lines[4].color)
    }

    @Test
    fun `a route has ordered stops, departures and a road path`() = runBlocking {
        val (line, path) = client.line("bus-2")
        assertEquals(listOf("Stop 1", "Stop 2"), line.stops.map { it.name })
        assertEquals(listOf("19:45", "00:10"), line.stops[0].departures)
        assertEquals(listOf(listOf(LngLat(73.5, 4.1), LngLat(73.6, 4.2))), path.segments)
    }

    @Test
    fun `stops are joined when there is no road path`() = runBlocking {
        rtl.down += "bus/roadshape"
        val path = client.line("bus-2").path
        assertTrue(path.isApproximate)
        assertEquals(2, path.segments.single().size)
        // A stop without coordinates can't be mapped, so it is left out.
        assertEquals(1, client.line("harbour-ferry-119").line.stops.size)
    }

    @Test
    fun `an outage keeps routes but not old departures`() = runBlocking {
        client.lines()
        rtl.down += "bus/routedetails"
        rtl.now = 13 * MINUTE
        assertEquals(emptyList<String>(), client.line("bus-2").line.stops[0].departures)
        rtl.down.clear()
        rtl.now += 12 * MINUTE
        assertEquals(2, client.line("bus-2").line.stops[0].departures.size)
    }

    @Test
    fun `routes open from the phone without a connection`() = runBlocking {
        client.line("bus-2")
        rtl.down += rtl.replies.keys
        rtl.now = 24 * 60 * MINUTE + 1
        val reopened = rtl.client()
        assertEquals(6, reopened.lines().size)
        val (line, path) = reopened.line("bus-2")
        assertTrue(!path.isApproximate)
        assertEquals(emptyList<String>(), line.stops[0].departures)
    }

    @Test
    fun `routes are only asked for once at a time`() = runBlocking {
        List(5) { async(Dispatchers.Default) { client.lines() } }.awaitAll()
        assertEquals(1, rtl.count("bus/routedetails"))
    }

    @Test
    fun `a first load that fails is reported`() {
        rtl.down += "bus/routedetails"
        assertEquals(Reason.OFFLINE, fails { client.lines() })
    }

    @Test
    fun `stops list their routes and departures`() = runBlocking {
        val stops = stopsOf(client.lines())
        assertEquals(listOf("bus-2", "bus-10"), stops.find { it.id == "bus-1" }?.lineIds)
        val calls = client.stop("bus-1").calls.map { it.line.id to it.departures }
        assertEquals(listOf("bus-2" to listOf("19:45", "00:10"), "bus-10" to emptyList()), calls)
        assertEquals(Reason.NO_STOP, fails { client.stop("bus-99") })
    }

    // --- Live ------------------------------------------------------------------------

    @Test
    fun `live buses have positions and arrivals, shared for a moment`() = runBlocking {
        val live = client.live("bus-2")
        assertEquals(listOf("C1"), live.vehicles.map { it.id })
        assertEquals(listOf("bus-1" to 0, "bus-2" to 10), live.arrivals.map { it.stopId to it.minutes })
        client.live("bus-2")
        assertEquals(1, rtl.count("bus/livedata"))
    }

    @Test
    fun `live buses fall back to the website's endpoint, but never to old positions`() = runBlocking {
        rtl.down += "bus/livedata"
        assertEquals(listOf("C3"), client.live("bus-2").vehicles.map { it.id })
        rtl.down += "bus/livecoordinates"
        rtl.now = 1500
        fails { client.live("bus-2") }
        Unit
    }

    @Test
    fun `live buses are shown without arrivals`() = runBlocking {
        rtl.down += "bus/eta"
        val live = client.live("bus-2")
        assertEquals(1, live.vehicles.size)
        assertTrue(live.arrivals.isEmpty())
    }

    @Test
    fun `live ferries can have missing fields`() = runBlocking {
        rtl.replies["boatTracking/liveSchedules"] = """{"zoneList":[{"zoneName":"Zone 1","scheduleList":[
            {"scheduleId":9,"routeName":"Z1R1","ferryTripStopTimings":[
                {"stopName":"a","departureTime":"12/28/2026 10:05:00","latitude":"5.0","longitude":""}]},
            {"scheduleId":null}]},{}]}"""
        rtl.replies["speedboat/byschedule"] = """{"boatList":null,"eta":[{"stopCode":"a","eta":"5 Minutes"},{}]}"""
        val ferry = client.liveFerries().single()
        assertEquals("9", ferry.id)
        assertEquals(null, ferry.stops.single().point)
        assertEquals("10:05", ferry.stops.single().departure)
        val tracking = client.track(ferry)
        assertTrue(tracking.boats.isEmpty())
        assertEquals("5 min", tracking.arrivals.single().eta)
    }

    // --- Tickets ---------------------------------------------------------------------

    private val order = TicketOrder("bus-2", "201", 2, "student@example.com")

    @Test
    fun `an order is sent once and leads to the payment page`() = runBlocking {
        val placed = client.buy(order)
        assertEquals("https://pay.example/session?id=77", placed.url)
        assertEquals("77", placed.id)
        assertEquals("R2 2 × Ticket 201 MVR 20.00", placed.ticket.run { "$number $detail $price" })
        assertEquals(
            listOf(
                "bus/bookticket" to
                    """{"routeCode":"2","productCode":"201","ticketCount":2,"email":"student@example.com","deviceType":1}""",
                "bus/payment" to """{"bookingId":77,"tokenize":0,"cardId":null,"paymentType":1}""",
            ),
            rtl.orders(),
        )
    }

    @Test
    fun `harbour ferries use the vessel checkout`() = runBlocking {
        client.buy(order.copy(lineId = "harbour-ferry-119", ticketType = "124"))
        assertEquals(listOf("vessel/bookticket", "vessel/payment"), rtl.orders().map { it.first })
    }

    @Test
    fun `distance fares need a journey that is sold`() = runBlocking {
        val distance = """{"islandList":[{"code":"220","label":"S.Gan"}],
            "distanceFareMapping":[{"sourceCode":"220","destinationCode":"221","fare":10}]}"""
        rtl.replies["bus/productdetails"] =
            """{"products":[${product("201", "null", distance)}],"afcConstants":{"maxNoOfPasngrsPerBooking":"10"}}"""
        val atoll = order.copy(lineId = "bus-30")
        assertEquals(Reason.JOURNEY, fails { client.buy(atoll) })
        assertTrue(rtl.orders().isEmpty())
        client.buy(atoll.copy(from = "220", to = "221"))
        assertTrue(""""sourceCode":"220","destinationCode":"221"""" in rtl.orders().first().second.orEmpty())
    }

    @Test
    fun `an invalid order never reaches RTL`() {
        val invalid = listOf(
            order.copy(count = 0),
            order.copy(count = 11),
            order.copy(ticketType = "999"),
            order.copy(email = "nobody"),
            order.copy(lineId = "atoll-ferry-7"),
        )
        for (item in invalid) fails { client.buy(item) }
        assertTrue(rtl.orders().isEmpty())
    }

    @Test
    fun `an unsafe payment address is rejected`() {
        for (url in listOf("null", "\"\"", "\"http://pay.example/1\"", "\"javascript:alert(1)\"")) {
            rtl.replies["bus/payment"] = """{"url":$url}"""
            fails { client.buy(order) }
        }
    }

    @Test
    fun `a failed order is not retried or paid`() {
        rtl.down += "bus/bookticket"
        fails { client.buy(order) }
        assertEquals(listOf("bus/bookticket"), rtl.orders().map { it.first })
    }

    // --- Ferry timetables ------------------------------------------------------------

    @Test
    fun `a wrong time in one download is outvoted`() = runBlocking {
        rtl.readings += timetablePage(departs = "02:00 PM")
        rtl.pages = timetablePage(departs = "07:00 AM")
        val schedules = client.ferrySchedules()
        assertEquals(3, rtl.count("allSchedules/101"))
        assertEquals("07:00", schedules.byLine.getValue("atoll-ferry-7").single().legs.first().departs)
        // The other zone only has a retired route, so nothing is missing.
        assertTrue(schedules.unavailableAreas.isEmpty())
    }

    @Test
    fun `an unreadable timetable is reported, not guessed`() = runBlocking {
        rtl.pages = listOf(timetablePage("07:00 AM").single().dropLast(1))
        val schedules = client.ferrySchedules()
        assertTrue(schedules.byLine.isEmpty())
        assertEquals(listOf("Zone 1"), schedules.unavailableAreas)
        assertEquals(Service.ATOLL_FERRY, client.lines().last().service)
    }
}

internal fun timetableLeg(y: Double, from: String, departs: String, to: String, arrives: String) = listOf(
    PageText(78.0, y, from),
    PageText(242.0, y, departs),
    PageText(315.0, y, to),
    PageText(479.0, y, arrives),
)

internal val timetableHeader = PageText(243.0, 600.0, "( Route Z1R1 )")
internal val timetableFooter = listOf(
    PageText(127.0, 300.0, "OPERATING DAYS: SUN,TUE"),
    PageText(202.0, 285.0, "EFFECTIVE FROM: 01 October 2026"),
)

internal fun timetablePage(departs: String) =
    listOf(listOf(timetableHeader) + timetableLeg(500.0, "a", departs, "b", "12:10 PM") + timetableFooter)
