package me.yazak.niyami.rtl.data

import java.net.URI
import kotlin.math.roundToLong
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import me.yazak.niyami.rtl.domain.Arrival
import me.yazak.niyami.rtl.domain.Fare
import me.yazak.niyami.rtl.domain.FerryTracking
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.LineStop
import me.yazak.niyami.rtl.domain.LiveFerry
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.Place
import me.yazak.niyami.rtl.domain.SailingArrival
import me.yazak.niyami.rtl.domain.SailingStop
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.TicketType
import me.yazak.niyami.rtl.domain.Tickets
import me.yazak.niyami.rtl.domain.Vehicle

// Reads RTL's replies. Anything required that is missing throws, and is reported as an unexpected reply.

/** RTL keeps replaced routes in its data, such as "Z2H1Old", and a placeholder named "ERROR". */
private val RETIRED_ROUTE = Regex("(old|^error)$", RegexOption.IGNORE_CASE)
private val HEX_COLOR = Regex("#[0-9a-fA-F]{6}")
private const val DEFAULT_COLOR = "#0b57d0"

private fun JsonElement.child(key: String): JsonElement? = jsonObject[key]?.takeUnless { it is JsonNull }

private fun JsonElement.text(key: String): String = requireNotNull(child(key)).jsonPrimitive.content

private fun JsonElement.textOrNull(key: String): String? = child(key)?.jsonPrimitive?.content

private fun JsonElement.number(key: String): Double = text(key).toDouble()

/** Null for anything that isn't a number, including an empty string. */
private fun JsonElement.numberOrNull(key: String): Double? = textOrNull(key)?.trim()?.toDoubleOrNull()

private fun JsonElement.list(key: String): JsonArray = requireNotNull(child(key)).jsonArray

private fun JsonElement.listOrEmpty(key: String): List<JsonElement> = child(key)?.jsonArray.orEmpty()

private fun JsonElement.point(): LngLat? {
    val latitude = numberOrNull("latitude") ?: return null
    val longitude = numberOrNull("longitude") ?: return null
    return LngLat(longitude, latitude)
}

/** Sorts R2 before R10. Numbers come before letters. */
internal val NATURAL_ORDER = Comparator<String> { a, b ->
    val (left, right) = listOf(a, b).map { text -> Regex("\\d+|\\D+").findAll(text).map { it.value }.toList() }
    left.zip(right).forEach { (x, y) ->
        val (xNumber, yNumber) = x.toLongOrNull() to y.toLongOrNull()
        val order = when {
            xNumber != null && yNumber != null -> xNumber.compareTo(yNumber)
            xNumber != null -> -1
            yNumber != null -> 1
            else -> x.lowercase().compareTo(y.lowercase())
        }
        if (order != 0) return@Comparator order
    }
    left.size - right.size
}

private fun lineStop(service: Service, stop: JsonElement): LineStop? {
    // A stop without coordinates can't be mapped.
    val point = stop.point() ?: return null
    return LineStop(
        id = "${service.id}-${stop.text("code")}",
        name = stop.text("name").trim(),
        point = point,
        departures = stop.listOrEmpty("timings")
            .sortedBy { it.number("order") }
            .mapNotNull { it.textOrNull("timing")?.take(5)?.ifEmpty { null } },
    )
}

private fun makeLine(
    service: Service,
    route: JsonElement,
    number: String,
    name: String,
    area: String,
    stops: List<JsonElement>,
    suffix: String = "",
    zoneCode: String? = null,
) = Line(
    id = "${service.id}-${route.text("code")}$suffix",
    service = service,
    code = route.text("code"),
    number = number.trim(),
    name = name.trim(),
    area = area.trim(),
    color = route.textOrNull("color")?.takeIf(HEX_COLOR::matches) ?: DEFAULT_COLOR,
    fare = route.numberOrNull("fare"),
    stops = stops.mapNotNull { lineStop(service, it) },
    zoneCode = zoneCode,
)

private fun sortLines(lines: List<Line>) =
    lines.filter { it.stops.isNotEmpty() }.sortedWith(compareBy(NATURAL_ORDER) { it.number })

internal fun readBuses(data: JsonElement): List<Line> {
    val groups = listOf(data.list("routeResponse")) +
        data.list("atollRouteResponse").map { it.list("routeResponse") }
    return groups.flatMap { group ->
        sortLines(
            group.map { route ->
                makeLine(
                    Service.BUS,
                    route,
                    number = route.text("routeNumber"),
                    name = route.text("name"),
                    area = route.text("depotName"),
                    stops = route.list("busRouteStopList").sortedBy { it.number("order") },
                )
            },
        )
    }
}

internal fun readHarbourFerries(data: JsonElement): List<Line> = sortLines(
    data.jsonArray.map { route ->
        makeLine(
            Service.HARBOUR_FERRY,
            route,
            number = route.text("routeNumber"),
            name = route.text("name"),
            area = "Greater Male'",
            stops = route.list("stopList"),
        )
    },
)

internal fun readAtollFerries(data: JsonElement): List<Line> {
    val lines = data.list("ferryZones").flatMap { zone ->
        zone.list("ferryRoutes")
            .filterNot { RETIRED_ROUTE.containsMatchIn(it.text("name").trim()) }
            .flatMap { route ->
                val directions = route.list("stops").groupBy { it.number("direction").toInt() }.toSortedMap()
                directions.entries.mapIndexed { index, (direction, stops) ->
                    makeLine(
                        Service.ATOLL_FERRY,
                        route,
                        number = route.text("name"),
                        name = route.text("description"),
                        area = zone.text("name"),
                        stops = stops.sortedBy { it.number("order") }.map { requireNotNull(it.child("stop")) },
                        suffix = if (index > 0) "-$direction" else "",
                        zoneCode = zone.text("code"),
                    )
                }
            }
    }
    return sortLines(lines).sortedWith(compareBy(NATURAL_ORDER) { it.area })
}

internal fun readFerryColors(data: JsonElement): Map<String, String> =
    data.list("zoneList").flatMap { it.list("routeList") }
        .mapNotNull { route ->
            val color = route.textOrNull("color")?.takeIf(HEX_COLOR::matches) ?: return@mapNotNull null
            route.text("routeName").trim() to color
        }
        .toMap()

internal fun readShape(data: JsonElement): List<List<LngLat>> {
    fun round(value: JsonElement) = (value.jsonPrimitive.content.toDouble() * 1e6).roundToLong() / 1e6
    fun part(points: JsonElement) = points.jsonArray.map { LngLat(round(it.jsonArray[0]), round(it.jsonArray[1])) }
    return data.child("roadShape")?.listOrEmpty("features").orEmpty().flatMap { feature ->
        val geometry = requireNotNull(feature.child("geometry"))
        when (geometry.text("type")) {
            "LineString" -> listOf(part(geometry.list("coordinates")))
            "MultiLineString" -> geometry.list("coordinates").map(::part)
            else -> emptyList()
        }
    }
}

internal fun readVehicles(data: JsonElement): List<Vehicle> =
    data.list("busList").mapNotNull { bus -> bus.point()?.let { Vehicle(bus.text("busCode"), it) } }

internal fun readArrivals(data: JsonElement): List<Arrival> = data.list("eta").mapNotNull { item ->
    val eta = item.text("eta").trim()
    val minutes = Regex("^(\\d+)\\s*min", RegexOption.IGNORE_CASE).find(eta)?.groupValues?.get(1)?.toInt()
        ?: if (eta.startsWith("entering", ignoreCase = true)) 0 else return@mapNotNull null
    Arrival("${Service.BUS.id}-${item.text("stopCode")}", item.text("busCode"), minutes)
}.sortedBy { it.minutes }

internal fun readTickets(data: JsonElement): Tickets {
    val types = data.list("products").mapNotNull { product ->
        val byDistance = product.child("distanceFareComponent") ?: JsonObject(emptyMap())
        val fares = byDistance.listOrEmpty("distanceFareMapping")
            .map { Fare(it.text("sourceCode"), it.text("destinationCode"), it.number("fare")) }
        val fare = product.numberOrNull("fare")
        if (fare == null && fares.isEmpty()) return@mapNotNull null
        TicketType(
            code = product.text("code"),
            name = product.text("label").trim(),
            fare = fare,
            places = byDistance.listOrEmpty("islandList").map { Place(it.text("code"), it.text("label").trim()) },
            fares = fares,
        )
    }
    val most = requireNotNull(data.child("afcConstants")).number("maxNoOfPasngrsPerBooking").toInt()
    return Tickets(most, types)
}

internal fun readBookingId(data: JsonElement): JsonPrimitive = requireNotNull(data.child("bookingId")).jsonPrimitive

internal fun readPaymentUrl(data: JsonElement): String {
    val url = data.text("url")
    val parsed = URI(url)
    require(parsed.scheme == "https" && !parsed.host.isNullOrEmpty()) { "The payment address is not secure." }
    return url
}

/** RTL writes "12/28/2026 13:00:00" here. */
private fun JsonElement.clockOrNull(key: String) = textOrNull(key)?.let { Regex("""\d\d:\d\d""").find(it)?.value }

internal fun readLiveFerries(data: JsonElement): List<LiveFerry> = data.list("zoneList").flatMap { zone ->
    zone.listOrEmpty("scheduleList").mapNotNull { trip ->
        LiveFerry(
            id = trip.textOrNull("scheduleId") ?: return@mapNotNull null,
            zone = zone.textOrNull("zoneName"),
            route = trip.textOrNull("routeName"),
            stops = trip.listOrEmpty("ferryTripStopTimings").map { stop ->
                SailingStop(
                    code = stop.textOrNull("stopCode"),
                    name = stop.textOrNull("stopName"),
                    point = stop.point(),
                    arrival = stop.clockOrNull("arrivalTime"),
                    departure = stop.clockOrNull("departureTime"),
                )
            },
        )
    }
}

internal fun readFerryTracking(data: JsonElement) = FerryTracking(
    boats = data.listOrEmpty("boatList").mapNotNull { boat -> boat.point()?.let { Vehicle(boat.text("boatCode"), it) } },
    arrivals = data.listOrEmpty("eta").mapNotNull { item ->
        val eta = item.textOrNull("eta")?.ifEmpty { null } ?: return@mapNotNull null
        SailingArrival(item.text("stopCode"), eta.trim().replace(Regex(" Minutes?$"), " min"))
    },
)
