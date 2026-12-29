package me.yazak.niyami.rtl.domain

import kotlin.math.abs

/** A bus in a route's list of stops: 2 is at the third stop, and 2.5 halfway to the fourth. */
data class ListPlace(val id: String, val at: Double, val stopped: Boolean)

/**
 * Where buses are in a route's list of stops.
 *
 * Many routes go back along the same road. How a bus moves tells the two directions apart,
 * and until it has moved, RTL's list of arrivals does.
 */
class LineProgress(detail: LineDetail) {
    private val stopIds = detail.line.stops.map { it.id }
    private val track = detail.path.segments.singleOrNull()?.takeIf { it.size > 1 }?.let(::Track)

    /** Where the first stop is. A round trip can be listed from any place on it. */
    private val origin =
        if (track?.loops == true) detail.line.stops.firstOrNull()?.let { track.near(it.point).minOrNull() } ?: 0.0 else 0.0

    /** How far along the road each stop is, in metres. */
    private val marks = track?.let { marksOf(it, detail.line.stops, origin) }.orEmpty()
    private val motions = mutableMapOf<String, Motion>()

    /** The place of each bus, for as far as it is known. Time is in seconds. */
    fun places(buses: List<Vehicle>, arrivals: List<Arrival>, time: Double): List<ListPlace> {
        motions.keys.retainAll(buses.map { it.id }.toSet())
        return buses.mapNotNull { bus ->
            place(bus, arrivals, time)?.let { ListPlace(bus.id, it, motions[bus.id]?.isStopped(time) == true) }
        }
    }

    private fun place(bus: Vehicle, arrivals: List<Arrival>, time: Double): Double? {
        val soonest = arrivals.filter { it.vehicleId == bus.id }.minByOrNull { it.minutes }
        val next = soonest?.let { stopIds.indexOf(it.stopId) }?.takeIf { it >= 0 }
        if (track != null && marks.size > 1) {
            val motion = motions.getOrPut(bus.id) { Motion(track, bus.point, time) }
            motion.update(bus.point, time)
            motion.along(time)?.let { return toList(it) }
            val options = track.near(bus.point).map(::toList).distinct()
            if (options.isNotEmpty()) {
                if (next != null) return options.minBy { abs(it - (next - 0.5)) }
                if (options.max() - options.min() < 1) return options.first()
                // At the terminal, the start and end of the route are the same place.
                return 0.0.takeIf { it in options && marks.lastIndex.toDouble() in options }
            }
        }
        // Not on the road that RTL draws, but on its way to a stop.
        return next?.let { (it - 0.5).coerceAtLeast(0.0) }
    }

    private fun toList(distance: Double): Double {
        val along = if (track?.loops == true) (distance - origin).mod(track.length) else distance
        if (along <= marks[0]) return 0.0
        for (i in 1..marks.lastIndex) {
            if (along < marks[i]) return i - 1 + (along - marks[i - 1]) / (marks[i] - marks[i - 1])
        }
        return marks.lastIndex.toDouble()
    }
}

/** Finds each stop along the road, in order. A stop beside a road used both ways fits in two places. */
internal fun marksOf(track: Track, stops: List<LineStop>, origin: Double): List<Double> {
    val options = stops.mapIndexed { index, stop ->
        val spots = track.near(stop.point)
        if (!track.loops) return@mapIndexed spots
        val from = spots.map { (it - origin).mod(track.length) }
        // The stop where the round trip starts can also be where it ends.
        if (index > 0) from.flatMap { if (it < 1) listOf(it, it + track.length) else listOf(it) } else from
    }
    // From the end, because a stop has to leave room for the ones after it.
    val latest = DoubleArray(stops.size)
    var limit = track.length + 1
    for (i in stops.indices.reversed()) {
        options[i].filter { it < limit }.maxOrNull()?.let { limit = it }
        latest[i] = limit
    }
    val marks = arrayOfNulls<Double>(stops.size)
    var last = -1.0
    for (i in stops.indices) {
        options[i].filter { it > last && it <= latest[i] }.minOrNull()?.let {
            marks[i] = it
            last = it
        }
    }
    // Stops away from the road are spread between their neighbours.
    val found = mutableListOf<Double>()
    for (i in stops.indices) {
        val after = (i..stops.lastIndex).firstOrNull { marks[it] != null }
        val from = found.lastOrNull() ?: 0.0
        found += marks[i] ?: if (after != null) {
            from + (marks[after]!! - from) / (after - i + 1)
        } else {
            from + (track.length - from) / (stops.size - i)
        }
    }
    return found
}
