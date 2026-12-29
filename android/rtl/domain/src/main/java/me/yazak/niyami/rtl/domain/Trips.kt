package me.yazak.niyami.rtl.domain

/** Where a trip starts and ends, as the IDs of stops. Either can still be open. */
data class Trip(val from: String? = null, val to: String? = null) {
    val turned get() = Trip(to, from)
}

/** A route that goes the whole way, the number of stops it takes, and when it leaves today. */
data class Ride(val line: Line, val stops: Int, val departures: List<String>)

/**
 * The routes that call at both ends, the shortest ride first. A bus goes round, so it reaches
 * every stop on its route, and a ferry sails both ways.
 */
fun ridesFor(trip: Trip, lines: List<Line>): List<Ride> {
    if (trip.from == null || trip.to == null || trip.from == trip.to) return emptyList()
    return lines.mapNotNull { line ->
        val starts = line.stops.indices.filter { line.stops[it].id == trip.from && !isDropOffOnly(line.stops[it].name) }
        val ends = line.stops.indices.filter { line.stops[it].id == trip.to }
        starts.flatMap { start -> ends.map { end -> start to line.between(start, end) } }
            .minByOrNull { it.second }
            ?.let { (start, stops) -> Ride(line, stops, line.stops[start].departures) }
    }.sortedBy { it.stops }
}

private fun Line.between(start: Int, end: Int) =
    if (service == Service.BUS) (end - start).mod(stops.size) else kotlin.math.abs(end - start)

/** Buses let people off at some stops, but nobody on. */
fun isDropOffOnly(stopName: String) = stopName.contains("drop-off only", ignoreCase = true)

/** The IDs of the stops that one ride from [stopId] can reach. */
fun reachableFrom(stopId: String, lines: List<Line>): Set<String> =
    lines.filter { line -> line.stops.any { it.id == stopId } }.flatMap { line -> line.stops.map { it.id } }.toSet() - stopId

/** Three characters that stand for a place. They only help the eye: RTL's stops have no codes. */
fun shortCode(name: String): String {
    val words = name.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
    val code = if (words.size >= 3) words.take(3).joinToString("") { it.take(1) } else words.joinToString("").take(3)
    return code.uppercase()
}
