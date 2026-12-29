package me.yazak.niyami.rtl

import android.os.SystemClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.Transport
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.Vehicle

/** Buses report about every 10 seconds, so asking more often would show little. */
private const val INTERVAL = 5_000L

/** Used when most of the country is in view, and streets are too small to see anyway. */
private const val FAR_INTERVAL = 10_000L
private const val MANY = 18

/** Routes without buses are asked about less. Many are only driven at some hours. */
private const val EMPTY_INTERVAL = 30_000L

/** How long to keep showing the last positions when refreshing fails. */
private const val KEEP = 25_000L

/** How far a route can be outside the view and still count, in degrees. About 500 metres. */
private const val MARGIN = 0.005

/** A part of the world, in degrees. */
data class Bounds(val west: Double, val south: Double, val east: Double, val north: Double) {
    fun touches(other: Bounds) = west < other.east + MARGIN && east > other.west - MARGIN &&
        south < other.north + MARGIN && north > other.south - MARGIN
}

internal fun boundsOf(points: List<LngLat>) =
    Bounds(points.minOf { it.lng }, points.minOf { it.lat }, points.maxOf { it.lng }, points.maxOf { it.lat })

/** A vehicle on the map, with what it needs to be drawn. */
data class MapVehicle(
    val vehicle: Vehicle,
    val color: String,
    /** The road it follows, when that is known. */
    val road: List<LngLat>? = null,
    /** Its route, when buses of several routes are shown. */
    val line: Line? = null,
)

/**
 * The buses of every route that is in view, for when no route is open.
 *
 * RTL only answers for one route at a time, so this leaves out what can't be seen, and
 * does nothing while [on] is false, the map is [covered] or the app is in the background.
 */
@Composable
fun rememberAllBuses(rtl: Transport, lines: List<Line>?, view: () -> Bounds?, on: Boolean, covered: Boolean): List<MapVehicle> {
    class Known(val asked: Long, val answered: Long?, val vehicles: List<Vehicle>)

    val areas = remember(lines) {
        lines.orEmpty().filter { it.service == Service.BUS && it.stops.isNotEmpty() }
            .associate { line -> line.id to boundsOf(line.stops.map { it.point }) }
    }
    val latestView by rememberUpdatedState(view)
    // Changes with the routes in view, and not with every movement of the map.
    val inView by remember(areas) {
        derivedStateOf { latestView()?.let { seen -> areas.filterValues { it.touches(seen) }.keys.toSet() }.orEmpty() }
    }
    val known = remember { mutableMapOf<String, Known>() }
    var shown by remember { mutableStateOf(emptyMap<String, List<Vehicle>>()) }
    // They hardly ever change, so each is loaded once.
    val roads = remember { mutableStateMapOf<String, List<LngLat>>() }

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(on, covered, inView, lifecycle) {
        if (!on || covered || inView.isEmpty()) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val now = SystemClock.elapsedRealtime()
                val due = inView.filter { id ->
                    val last = known[id] ?: return@filter true
                    val isEmpty = last.answered == last.asked && last.vehicles.isEmpty()
                    // A little less than the interval, as timers are not exact.
                    now - last.asked > (if (isEmpty) EMPTY_INTERVAL else INTERVAL) - 1_000
                }
                val answers = try {
                    if (due.isEmpty()) emptyMap() else rtl.buses(due)
                } catch (_: TransportError) {
                    emptyMap()
                }
                for (id in due) {
                    val old = known[id]
                    known[id] = answers[id]?.let { Known(now, now, it) } ?: Known(now, old?.answered, old?.vehicles.orEmpty())
                }
                shown = known.filterKeys { it in inView }
                    .filterValues { it.vehicles.isNotEmpty() && it.answered != null && now - it.answered <= KEEP }
                    .mapValues { it.value.vehicles }
                for (id in shown.keys - roads.keys) {
                    launch {
                        try {
                            val path = rtl.line(id).path
                            // So that buses follow it between reports.
                            if (!path.isApproximate) path.segments.singleOrNull()?.let { roads[id] = it }
                        } catch (_: TransportError) {
                            // Tried again with the next refresh.
                        }
                    }
                }
                delay(if (inView.size > MANY) FAR_INTERVAL else INTERVAL)
            }
        }
    }
    if (!on) return emptyList()
    return remember(shown, lines, roads.toMap()) {
        val byId = lines.orEmpty().associateBy { it.id }
        shown.flatMap { (id, buses) ->
            val line = byId[id] ?: return@flatMap emptyList()
            buses.map { MapVehicle(it, line.color, roads[id], line) }
        }.distinctBy { it.vehicle.id }
    }
}
