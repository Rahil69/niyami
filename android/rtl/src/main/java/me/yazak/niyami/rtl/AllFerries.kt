package me.yazak.niyami.rtl

import android.os.SystemClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.LiveFerry
import me.yazak.niyami.rtl.domain.Transport
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.Vehicle

private const val FERRY_INTERVAL = 10_000L

/** How long to keep showing the last positions when refreshing fails. */
private const val KEEP_FERRY = 30_000L

/**
 * The boats of every sailing that is under way in view, for when no sailing is open.
 *
 * Like the buses, they are only asked for while [on], in view, and not [covered].
 */
@Composable
fun rememberAllFerries(
    rtl: Transport,
    ferries: List<LiveFerry>,
    lines: List<Line>,
    view: () -> Bounds?,
    on: Boolean,
    covered: Boolean,
): List<MapVehicle> {
    class Known(val answered: Long, val boats: List<Vehicle>)

    val latestView by rememberUpdatedState(view)
    val inView by remember(ferries) {
        derivedStateOf {
            val seen = latestView() ?: return@derivedStateOf emptyList()
            ferries.filter { ferry ->
            val points = ferry.stops.mapNotNull { it.point }
            points.isEmpty() || boundsOf(points).touches(seen)
            }
        }
    }
    val known = remember { mutableMapOf<String, Known>() }
    var shown by remember { mutableStateOf(emptyMap<String, List<Vehicle>>()) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(on, covered, inView, lifecycle) {
        if (!on || covered) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                coroutineScope {
                    inView.map { ferry ->
                        async {
                            try {
                                known[ferry.id] = Known(SystemClock.elapsedRealtime(), rtl.track(ferry).boats)
                            } catch (_: TransportError) {
                                // Its last position still shows for a while.
                            }
                        }
                    }.awaitAll()
                }
                val now = SystemClock.elapsedRealtime()
                val ids = inView.map { it.id }.toSet()
                shown = known.filter { (id, it) -> id in ids && now - it.answered <= KEEP_FERRY }.mapValues { it.value.boats }
                delay(FERRY_INTERVAL)
            }
        }
    }
    if (!on) return emptyList()
    return remember(shown, inView, lines) {
        inView.flatMap { ferry ->
            val color = ferry.color(lines)
            shown[ferry.id].orEmpty().map { MapVehicle(it, color) }
        }.distinctBy { it.vehicle.id }
    }
}
