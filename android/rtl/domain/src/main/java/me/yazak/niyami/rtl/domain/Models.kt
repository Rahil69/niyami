package me.yazak.niyami.rtl.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class Service(val id: String, val ticketUrl: String) {
    @SerialName("bus")
    BUS("bus", "https://rtl.mv/#/busticket"),

    @SerialName("harbour-ferry")
    HARBOUR_FERRY("harbour-ferry", "https://rtl.mv/#/ferryticket"),

    @SerialName("atoll-ferry")
    ATOLL_FERRY("atoll-ferry", "https://rtl.mv/#/ferrytime"),
}

@Serializable
data class LngLat(val lng: Double, val lat: Double)

/** A route. Its stops are always loaded with it. */
@Serializable
data class Line(
    val id: String,
    val service: Service,
    /** What RTL calls it when asked about it. */
    val code: String,
    val number: String,
    val name: String,
    val area: String,
    val color: String,
    val fare: Double? = null,
    val stops: List<LineStop>,
    val zoneCode: String? = null,
)

@Serializable
data class LineStop(
    val id: String,
    val name: String,
    val point: LngLat,
    /** What is left today, as 19:45. */
    val departures: List<String>,
)

/** The road a route follows, or straight lines between its stops when RTL has none. */
data class LinePath(val segments: List<List<LngLat>>, val isApproximate: Boolean)

data class LineDetail(val line: Line, val path: LinePath)

data class Vehicle(val id: String, val point: LngLat)

data class Arrival(val stopId: String, val vehicleId: String, val minutes: Int)

data class LiveLine(val vehicles: List<Vehicle>, val arrivals: List<Arrival>)

data class Stop(
    val id: String,
    val name: String,
    val point: LngLat,
    val service: Service,
    val area: String,
    val lineIds: List<String>,
)

data class StopCall(val line: Line, val departures: List<String>)

data class StopBoard(val stop: Stop, val calls: List<StopCall>)

data class Place(val code: String, val name: String)

data class Fare(val from: String, val to: String, val fare: Double)

data class TicketType(
    val code: String,
    val name: String,
    val fare: Double?,
    /** Only for tickets priced by distance. */
    val places: List<Place>,
    val fares: List<Fare>,
)

data class Tickets(val maxTickets: Int, val types: List<TicketType>)

data class TicketOrder(
    val lineId: String,
    val ticketType: String,
    val count: Int,
    val email: String,
    val from: String? = null,
    val to: String? = null,
)

@Serializable
data class Leg(val from: String, val departs: String, val to: String, val arrives: String)

/** One sailing of an atoll ferry, repeated on each of its days. */
@Serializable
data class FerryTrip(
    /** As RTL writes them: SUN to SAT. */
    val days: List<String>,
    /** As 2026-10-01. */
    val effectiveFrom: String,
    val legs: List<Leg>,
)

data class FerrySchedules(val byLine: Map<String, List<FerryTrip>>, val unavailableAreas: List<String>)

data class SailingStop(
    val code: String?,
    val name: String?,
    val point: LngLat?,
    val arrival: String?,
    val departure: String?,
)

data class LiveFerry(val id: String, val zone: String?, val route: String?, val stops: List<SailingStop>)

data class SailingArrival(val stopCode: String, val eta: String)

data class FerryTracking(val boats: List<Vehicle>, val arrivals: List<SailingArrival>)
