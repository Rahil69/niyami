package me.yazak.niyami.rtl.domain

import java.time.LocalDate
import kotlinx.coroutines.flow.Flow

// What the app needs from outside. The data layer provides it, and the screens only know these.

/** What can go wrong. The screens put it into words. */
enum class Reason {
    OFFLINE, UNEXPECTED, NO_ROUTE, NO_STOP, NOT_SOLD, TICKET_COUNT, EMAIL, JOURNEY, TIMETABLE, PASSENGERS, SEATS_TAKEN,

    /** This phone has nothing to show the payment page with. */
    NO_WEB_PAGE,
}

/** A problem to show. [most] is how many tickets can be bought, for [Reason.TICKET_COUNT]. */
open class TransportError(val reason: Reason, cause: Throwable? = null, val most: Int? = null) : Exception(reason.name, cause)

/** Routes, stops, live positions and simple tickets. Everything throws a [TransportError] when it fails. */
interface Transport {
    /**
     * All routes. [anyAge] is for uses without departures, which can start from what was
     * kept on the phone.
     */
    suspend fun lines(anyAge: Boolean = true): List<Line>

    suspend fun line(id: String): LineDetail

    /** Live buses and arrivals for one bus route. */
    suspend fun live(id: String): LiveLine

    /** Live buses on several routes. A route that can't be read is left out. */
    suspend fun buses(ids: Collection<String>): Map<String, List<Vehicle>>

    /** One stop, with the departures left today on each route that calls there. */
    suspend fun stop(id: String): StopBoard

    /** Ticket types sold for a line. Empty when RTL only sells them on its site. */
    suspend fun tickets(id: String): Tickets

    /**
     * Orders tickets and returns where they are paid.
     *
     * This makes a real order with RTL, so it is never retried. Nothing is charged
     * until the passenger pays on that page.
     */
    suspend fun buy(order: TicketOrder): PlacedOrder

    /** Weekly timetables for atoll ferries. A zone that can't be read is reported instead of guessed at. */
    suspend fun ferrySchedules(): FerrySchedules

    /** Atoll ferries that are tracked now. */
    suspend fun liveFerries(): List<LiveFerry>

    suspend fun track(ferry: LiveFerry): FerryTracking
}

/** Booking atoll ferries: find a sailing, hold seats, check who is travelling, and get the payment page. */
interface FerryBooking {
    suspend fun rules(): BookingRules

    /** The sailings on a day, for the number of passengers of each type, by its code. */
    suspend fun journeys(from: String, to: String, date: LocalDate, counts: Map<String, Int>): List<FerryJourney>

    /** Holds the seats, and returns RTL's number for the booking. */
    suspend fun hold(order: FerryOrder): Long

    /** Gives the seats back. When it fails, RTL does it by itself after a while. */
    fun release(bookingId: Long)

    suspend fun check(bookingId: Long, order: FerryOrder): PassengerCheck

    /** Starts the payment, and returns the address of RTL's payment page. Nothing is charged before that. */
    suspend fun pay(bookingId: Long, order: FerryOrder, discounts: List<Discount>, verified: Boolean): String
}

/** What the visitor chose, kept between visits. */
interface Choices {
    /** Where the visitor was the last time. */
    var place: LngLat?

    /** The IDs of favourite routes. */
    var saved: List<String>

    /** Where tickets are sent. */
    var email: String
}

/** A position from the phone. [accuracy] is in metres, and [nanos] counts from when the phone started. */
data class Reading(val point: LngLat, val accuracy: Float?, val nanos: Long)

/** The phone's own location. It never leaves the phone. */
interface Locations {
    /** Every reading from the phone, for as long as it is collected. Needs permission first. */
    fun readings(): Flow<Reading>
}
