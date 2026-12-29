package me.yazak.niyami.rtl.domain

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

/** Close enough to the equator that a degree is the same length in every direction. */
const val METRES_PER_DEGREE = 111_200.0

/** A little longer than the time between reports, so that a late one doesn't stop the vehicle. */
private const val STEP = 12.0

/** The usual seconds between reports. */
private const val USUAL = 10.0

/** How much of the estimated distance to cover. Less than all, as buses often slow down or stop. */
private const val CAUTION = 0.85

/** Seconds without a report after which the vehicle returns to where it was last reported. */
private const val QUIET = 18.0

/** In metres per second. No bus is this fast, so RTL has sent an old position. */
private const val TOO_FAST = 30.0

/** Seconds until a position that looked wrong is accepted, as it is still being sent. */
private const val CONFIRM = 6.0

/** How far a position can be from the route and still be on it, in metres. */
private const val ON_ROUTE = 40.0

/** Metres of path on each side of a vehicle that decide which way it faces. */
private const val FACING = 12.0

/** Seconds in one place after which a vehicle counts as stopped. Reports can be 20 seconds apart. */
private const val STOPPED = 25.0

/** How far a standing vehicle's reported position can wander, in metres. */
private const val WANDER = 15.0

fun metres(a: LngLat, b: LngLat) = hypot(a.lng - b.lng, a.lat - b.lat) * METRES_PER_DEGREE

private fun between(a: LngLat, b: LngLat, part: Double) =
    LngLat(a.lng + (b.lng - a.lng) * part, a.lat + (b.lat - a.lat) * part)

/** Clockwise from north, in degrees. */
private fun bearing(a: LngLat, b: LngLat) = Math.toDegrees(atan2(b.lng - a.lng, b.lat - a.lat))

/** The shortest turn from one direction to another, from -180 to 180 degrees. */
fun turn(from: Double, to: Double) = (to - from + 180).mod(360.0) - 180

/** A route's path, measured in metres from its start. */
class Track(private val points: List<LngLat>) {
    private val starts = DoubleArray(points.size).also {
        for (i in 1 until points.size) it[i] = it[i - 1] + metres(points[i - 1], points[i])
    }
    val length = starts.last()

    /** True when the path ends where it starts, so vehicles go round again. */
    val loops = metres(points.first(), points.last()) < 2 * ON_ROUTE

    private class Near(var at: Double, var off: Double, var end: Double)

    /** The distances along the path that are close to a point. A road used both ways gives two. */
    fun near(point: LngLat): List<Double> {
        val found = mutableListOf<Near>()
        for (i in 1 until points.size) {
            val a = points[i - 1]
            val b = points[i]
            val dx = b.lng - a.lng
            val dy = b.lat - a.lat
            val size = dx * dx + dy * dy
            val along = if (size > 0) ((point.lng - a.lng) * dx + (point.lat - a.lat) * dy) / size else 0.0
            val part = along.coerceIn(0.0, 1.0)
            val off = metres(point, between(a, b, part))
            if (off > ON_ROUTE) continue
            val at = starts[i - 1] + part * (starts[i] - starts[i - 1])
            val last = found.lastOrNull()
            if (last == null || at - last.end > 2 * ON_ROUTE) {
                found += Near(at, off, at)
            } else {
                last.end = at
                if (off < last.off) {
                    last.at = at
                    last.off = off
                }
            }
        }
        return found.map { it.at }
    }

    fun at(distance: Double): LngLat {
        val wanted = if (loops) distance.mod(length) else distance.coerceIn(0.0, length)
        val found = starts.binarySearch(wanted)
        val next = (if (found >= 0) found else -found - 1).coerceIn(1, points.size - 1)
        val size = starts[next] - starts[next - 1]
        return between(points[next - 1], points[next], if (size > 0) (wanted - starts[next - 1]) / size else 0.0)
    }

    /** The direction the path runs in at a distance along it. */
    fun course(distance: Double): Double {
        val a = at(distance - FACING)
        val b = at(distance + FACING)
        // Where the path turns back on itself, only what is ahead counts.
        return if (metres(a, b) < FACING) bearing(at(distance), at(distance + 2)) else bearing(a, b)
    }
}

/**
 * Keeps one vehicle moving between position reports. Times are in seconds.
 *
 * RTL's buses report about every 10 seconds. Between reports the vehicle is moved along its
 * route at the speed of its last few reports, so what is shown is an estimate that each
 * report corrects.
 */
class Motion(private val track: Track?, point: LngLat, time: Double) {
    private class Report(val point: LngLat, val time: Double)

    /** [along] is the distance along the track at the start and end, when following it. */
    private class Move(
        val began: Double,
        val seconds: Double,
        val along: ClosedFloatingPointRange<Double>? = null,
        val place: (Double) -> LngLat,
    )

    private class Step(val from: Double, val to: Double, val ahead: Double)

    private var report = Report(point, time)

    /** Where it was when it last really moved. */
    private var place = report

    /** Where the last report can be on the track. */
    private var spots = track?.near(point).orEmpty()
    private var speed = 0.0
    private var move = Move(time, 0.0) { point }
    private var doubted: Report? = null
    private var settled = false
    private var facing: Double? = null

    /** Gives the position in the latest answer, which is often the same as before. */
    fun update(point: LngLat, time: Double) {
        val moved = metres(point, report.point)
        if (moved < 1) {
            doubted = null
            return
        }
        if (moved > 60 + TOO_FAST * (time - report.time) || isBackwards(point)) {
            if (doubted?.let { metres(point, it.point) > 1 } != false) doubted = Report(point, time)
            return
        }
        accept(point, time)
    }

    fun at(time: Double): LngLat {
        doubted?.let { if (time - it.time > CONFIRM) accept(it.point, time) }
        if (!settled && time - report.time > QUIET) {
            settled = true
            speed = 0.0
            if (metres(shownAt(time), report.point) > 5) glide(report.point, time, 4.0)
        }
        return shownAt(time)
    }

    /**
     * The direction it is going in, in degrees clockwise from north. Null until that is known:
     * on a road that the route uses both ways, a vehicle has to move first.
     */
    fun course(time: Double): Double? {
        val along = move.along
        if (track != null && along != null) {
            facing = track.course(along.at(partAt(time)))
        } else if (track != null && facing == null && spots.isNotEmpty()) {
            // Only a first guess. How it has moved says more than how the path is drawn.
            val ways = spots.map(track::course)
            if (ways.all { abs(turn(ways[0], it)) < 45 }) facing = ways[0]
        }
        return facing
    }

    /** Whether it is standing still, as far as its reports say. */
    fun isStopped(time: Double) = time - place.time > STOPPED

    /** How far along the track it is, in metres. Null until it has moved along it. */
    fun along(time: Double): Double? {
        // This also accepts late reports, and stops a vehicle that has gone quiet.
        at(time)
        if (track == null) return null
        val distance = move.along?.at(partAt(time)) ?: return spots.singleOrNull()
        return if (track.loops) distance.mod(track.length) else distance.coerceAtMost(track.length)
    }

    private fun ClosedFloatingPointRange<Double>.at(part: Double) = start + (endInclusive - start) * part

    /** Vehicles don't reverse along their route, so this is usually an old position too. */
    private fun isBackwards(point: LngLat): Boolean {
        val next = track?.near(point).orEmpty()
        return spots.isNotEmpty() && next.isNotEmpty() && steps(point, next).isEmpty()
    }

    /** The ways to have gone forwards along the track since the last report, likeliest first. */
    private fun steps(point: LngLat, next: List<Double>): List<Step> {
        if (track == null) return emptyList()
        val moved = metres(point, report.point)
        return spots
            .flatMap { from ->
                next.map { to ->
                    val again = track.loops && to < from - track.length / 2
                    Step(from, to, to - from + if (again) track.length else 0.0)
                }
            }
            .filter { it.ahead > -10 && it.ahead < moved * 2 + 40 }
            .sortedBy { abs(it.ahead - moved) }
    }

    private fun partAt(time: Double) =
        if (move.seconds > 0) ((time - move.began) / move.seconds).coerceIn(0.0, 1.0) else 1.0

    private fun shownAt(time: Double) = move.place(partAt(time))

    private fun glide(to: LngLat, time: Double, seconds: Double) {
        val from = shownAt(time)
        move = Move(time, seconds) { between(from, to, it) }
    }

    private fun accept(point: LngLat, time: Double) {
        val next = track?.near(point).orEmpty()
        // Vehicles follow the path forwards, which tells the two sides of a road apart.
        val steps = steps(point, next)
        val waited = time - report.time
        // Standing still, a reported position can wander by a few metres.
        if (metres(report.point, point) > 10) facing = bearing(report.point, point)
        report = Report(point, time)
        if (metres(place.point, point) > WANDER) place = report
        doubted = null
        settled = false

        val shown = shownAt(time)
        val far = metres(shown, point) > TOO_FAST * STEP
        val step = steps.firstOrNull()
        if (track == null || step == null || waited > 60 || far) {
            // Off the route, turned round, or too far behind to catch up: go straight there.
            spots = next
            speed = 0.0
            glide(point, time, if (far) 0.0 else STEP)
            return
        }
        spots = steps.map { it.to }.distinct()

        // A bus that was standing still, or that was only just opened, has moved for one report.
        val latest = step.ahead.coerceAtLeast(0.0) / waited.coerceIn(USUAL, STEP)
        speed = if (speed > 0) (speed + latest) / 2 else latest
        val goal = step.to + speed * STEP * CAUTION

        var start = move.along?.at(partAt(time)) ?: step.from
        // Going round again starts the distance from zero.
        if (track.loops && start - step.to > track.length / 2) start -= track.length
        // It may have been following the other side of the road until now.
        val onTrack = abs(start - step.to) < TOO_FAST * STEP && metres(track.at(start), shown) < ON_ROUTE
        if (!onTrack) start = step.from
        // Ahead of the bus, so wait for it instead of reversing.
        val end = maxOf(goal, start)
        val base = track.at(start)
        move = Move(time, STEP, start..end) { part ->
            val on = track.at(start + (end - start) * part)
            // Any distance from the path is closed on the way.
            val left = (1 - part * 3).coerceAtLeast(0.0)
            LngLat(on.lng + (shown.lng - base.lng) * left, on.lat + (shown.lat - base.lat) * left)
        }
    }
}
