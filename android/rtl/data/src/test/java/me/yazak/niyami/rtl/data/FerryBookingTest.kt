package me.yazak.niyami.rtl.data

import java.io.IOException
import java.time.LocalDate
import java.time.LocalDateTime
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import me.yazak.niyami.rtl.domain.Boat
import me.yazak.niyami.rtl.domain.BookingRules
import me.yazak.niyami.rtl.domain.Discount
import me.yazak.niyami.rtl.domain.FerryJourney
import me.yazak.niyami.rtl.domain.FerryOrder
import me.yazak.niyami.rtl.domain.IdType
import me.yazak.niyami.rtl.domain.Passenger
import me.yazak.niyami.rtl.domain.PassengerError
import me.yazak.niyami.rtl.domain.PassengerProblem
import me.yazak.niyami.rtl.domain.PassengerType
import me.yazak.niyami.rtl.domain.SeatsTaken
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.phoneNumber
import me.yazak.niyami.rtl.domain.problemsWith
import me.yazak.niyami.rtl.domain.suggestSeats
import me.yazak.niyami.rtl.domain.withoutDetours
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class FerryBookingTest {
    private val regular = PassengerType("101", "Regular", hasSeat = true, maxAge = null)
    private val infant = PassengerType("105", "Infant", hasSeat = false, maxAge = 3)
    private val today = LocalDate.of(2026, 12, 29)

    private fun boat(id: Long, leaves: String = "08:00", minutes: Long = 20, free: Int = 20): Boat {
        val start = LocalDateTime.parse("2026-12-31T$leaves:00")
        return Boat(id, "143", "a", "145", "b", start, start.plusMinutes(minutes), "1", 50, (1..free).toList())
    }

    private val people = listOf(
        Passenger(regular, "Ann Ali", 2, "A111111"),
        Passenger(regular, "Bob Ali", 2, "A222222"),
        Passenger(infant, "Cee Ali", 3, "AB12345", LocalDate.of(2025, 6, 30), with = 1),
    )
    private val order = FerryOrder(
        "143", "146", FerryJourney(130.0, listOf(boat(11), boat(12))), listOf(listOf(1, 2), listOf(5, 6)),
        people, "a@example.com", "+9607771234",
    )

    /** What was asked, and a booker that gets [reply] to everything. */
    private val asked = mutableListOf<String>()

    private fun <T> asking(reply: String?, run: suspend FerryBooker.() -> T): T = runBlocking {
        val http = Http { url, body, _ ->
            asked += "$url $body"
            reply ?: throw IOException()
        }
        FerryBooker(http, CoroutineScope(Dispatchers.Unconfined)).run()
    }

    @Test
    fun `the payment is asked for exactly as RTL's own website does`() {
        // Made by RTL's own code for the same booking.
        val theirs = """{"isConcessional":0,"isDnrVerified":0,"inbound":[{"selectedSeats":[
            {"isPrimary":1,"isAccompanied":0,"customerCategoryId":2,"customerId":"A111111","customerName":"Ann Ali","productCode":"101","seatNumber":1,"deckCode":"1","passengerCount":0},
            {"isPrimary":0,"isAccompanied":0,"customerCategoryId":2,"customerId":"A222222","customerName":"Bob Ali","productCode":"101","seatNumber":2,"deckCode":"1","passengerCount":1},
            {"isPrimary":0,"isAccompanied":1,"customerCategoryId":3,"customerId":"AB12345","customerName":"Cee Ali","dob":"30-06-2025","productCode":"105","seatNumber":2,"deckCode":"1","passengerCount":2}],"scheduleId":11},{"selectedSeats":[
            {"isPrimary":1,"isAccompanied":0,"customerCategoryId":2,"customerId":"A111111","customerName":"Ann Ali","productCode":"101","seatNumber":5,"deckCode":"1","passengerCount":0},
            {"isPrimary":0,"isAccompanied":0,"customerCategoryId":2,"customerId":"A222222","customerName":"Bob Ali","productCode":"101","seatNumber":6,"deckCode":"1","passengerCount":1},
            {"isPrimary":0,"isAccompanied":1,"customerCategoryId":3,"customerId":"AB12345","customerName":"Cee Ali","dob":"30-06-2025","productCode":"105","seatNumber":6,"deckCode":"1","passengerCount":2}],"scheduleId":12}],
            "outbound":[],"bookingId":77,"rrn":"","qrType":1,"totalPrice":130,"deviceType":1,"vehicleType":3,"paymentType":1,"customerName":"Ann Ali","customerEmail":"a@example.com","customerPhone":"+9607771234","tokenize":0,"cardId":null}"""
        assertEquals(Json.parseToJsonElement(theirs).jsonObject, paymentRequest(77, order, emptyList(), false))
    }

    @Test
    fun `a lower fare changes the ticket and the price`() {
        val senior = Discount("A111111", "Ann Ali", "Senior", "110", 32.5)
        val text = paymentRequest(77, order, listOf(senior), true).toString()
        assertEquals(true, "\"totalPrice\":97.5" in text && "\"isConcessional\":1" in text)
        assertEquals(2, Regex("\"productCode\":\"110\"").findAll(text).count())
    }

    @Test
    fun `seats are held, or someone else has them`() {
        assertEquals(77, asking("""{"resultType":1,"bookingId":77}""") { hold(order) })
        assertThrows(SeatsTaken::class.java) { asking("""{"resultType":2}""") { hold(order) } }
        assertThrows(TransportError::class.java) { asking(null) { hold(order) } }
        assertEquals("never tried again", 3, asked.size)
    }

    @Test
    fun `what RTL does not accept is shown for each passenger`() {
        val wrong = """{"bookingStatus":1,"passengers":[{"customerId":"A222222","dnrStatus":0,"statusCodes":["101"]}]}"""
        val error = assertThrows(PassengerError::class.java) { asking(wrong) { check(77, order) } }
        assertEquals(mapOf(1 to PassengerProblem(PassengerProblem.Kind.NAME_NOT_ON_ID)), error.problems)
        val refused = """{"dnrStatus":0,"dnrResponseList":[{"passengerCount":2,"statusCodes":["102"]}]}"""
        val second = assertThrows(PassengerError::class.java) { asking(refused) { pay(77, order, emptyList(), false) } }
        assertEquals(setOf(2), second.problems.keys)
    }

    @Test
    fun `only a secure payment page is opened`() {
        assertEquals("https://pay.example/1", asking("""{"dnrStatus":1,"url":"https://pay.example/1"}""") { pay(77, order, emptyList(), true) })
        for (url in listOf("null", "\"http://pay.example\"", "\"javascript:alert(1)\"")) {
            assertThrows(TransportError::class.java) { asking("""{"dnrStatus":1,"url":$url}""") { pay(77, order, emptyList(), true) } }
        }
    }

    @Test
    fun `reads who can travel`() {
        val reply = """{"products":[{"code":"105","label":"Infant","isSeatRequired":0,"maxAge":3.0},
            {"code":"101","label":"Regular","isSeatRequired":1,"maxAge":null}],
            "customerIdTypes":[{"id":2,"name":"National ID","validation":"^[A|a][0-9]{6}$"}],
            "afcConstants":{"maxNoOfPasngrsPerBooking":"10","timeToInitateBooking":"12"}}"""
        val rules = asking(reply) { rules() }
        assertEquals(listOf(regular, infant), rules.types)
        assertEquals(listOf(true, false), listOf("a123456", "|123456").map(rules.idTypes[0].pattern::matches))
        assertEquals(listOf(10, 12, 5), listOf(rules.maxPassengers, rules.holdMinutes, rules.closesMinutes))
    }

    @Test
    fun `reads sailings with a change of boat`() {
        fun leg(id: Int, start: String, end: String, route: String = "null") = """{"scheduleId":$id,"routeName":$route,"startStationCode":"1","startStationName":"Lh.A",
            "endStationCode":"2","endStationName":"Lh.B","startTime":"20261231$start","endTime":"20261231$end",
            "deck":{"code":"1","seatCount":50,"seats":[{"code":2,"status":1},{"code":1,"status":1},{"code":3,"status":2}]}}"""
        val reply = """{"schedules":{"journey":[{"totalFare":65,"instances":[${leg(1, "080000", "081000")},${leg(2, "155000", "165500")}]}]}}"""
        val journey = asking(reply) { journeys("1", "2", today, mapOf("101" to 2, "105" to 0)) }.single()
        assertEquals(listOf(10, 65), journey.boats.map { it.minutes })
        assertEquals(listOf(1, 2), journey.boats[0].free)
        assertEquals("R1", journey.routes(otherwise = "R1"))
        assertEquals(true, "\"products\":[{\"productCode\":\"101\",\"passengerCount\":2}],\"scheduleId\":null" in asked.single())
        val changing = """{"schedules":{"journey":[{"totalFare":65,"instances":[${leg(1, "080000", "081000", "\"R1C4\"")},${leg(2, "155000", "165500", "\"R1C9\"")}]}]}}"""
        assertEquals("R1C4 + R1C9", asking(changing) { journeys("1", "2", today, mapOf("101" to 1)) }.single().routes(otherwise = "R1"))
    }

    @Test
    fun `leaves out journeys that another one beats`() {
        val direct = FerryJourney(35.0, listOf(boat(1)))
        val detour = FerryJourney(35.0, listOf(boat(2, minutes = 10), boat(3, "15:50", 5)))
        val later = FerryJourney(35.0, listOf(boat(4, "11:40")))
        assertEquals(listOf(direct, later), withoutDetours(listOf(direct, detour, later), 2))
        val full = FerryJourney(35.0, listOf(boat(1, free = 1)))
        assertEquals(listOf(full, detour), withoutDetours(listOf(full, detour), 2))
    }

    @Test
    fun `checks what was typed`() {
        val rules = BookingRules(
            listOf(regular, infant),
            listOf(IdType(2, "National ID", Regex("^[Aa][0-9]{6}$")), IdType(3, "Passport", Regex("^[A-Za-z0-9]{6,10}$"))),
            10, 10, 5,
        )
        assertEquals(emptyMap<Int, PassengerProblem>(), problemsWith(people, rules, today))
        val wrong = listOf(
            people[0].copy(name = "އަލީ"),
            people[1].copy(idNumber = "111"),
            people[1].copy(idNumber = "A111111"),
            people[2].copy(born = null),
            people[2].copy(idNumber = "AB99999", born = LocalDate.of(2023, 12, 28)),
        )
        assertEquals(setOf(0, 1, 2, 3, 4), problemsWith(wrong, rules, today).keys)
        assertEquals(
            listOf("+9607771234", "+9607771234", "+447700900123", null, null),
            listOf("777 1234", "9607771234", "0044 7700 900123", "123", "abc").map(::phoneNumber),
        )
        assertEquals(listOf(3, 4, 5), suggestSeats(listOf(1, 3, 4, 5, 9), 3))
        assertEquals(listOf(1, 3), suggestSeats(listOf(1, 3, 5), 2))
    }
}
