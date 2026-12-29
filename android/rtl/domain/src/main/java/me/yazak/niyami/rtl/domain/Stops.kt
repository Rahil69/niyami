package me.yazak.niyami.rtl.domain

/** How far a stop can be for the visitor to be in an area that RTL serves, in metres. */
private const val NEAR = 5_000.0

private val EMAIL = Regex("""[^@\s]+@[^@\s]+\.[^@\s]+""")

fun isEmail(text: String) = text.length <= 254 && EMAIL.matches(text)

fun isServed(point: LngLat, stops: List<Stop>) = stops.any { metres(point, it.point) < NEAR }

/** Every stop, with the routes that call there. */
fun stopsOf(lines: List<Line>): List<Stop> =
    lines.flatMap { line -> line.stops.map { line to it } }
        .groupBy { (_, stop) -> stop.id }
        .map { (id, calls) ->
            val (line, stop) = calls.first()
            Stop(id, stop.name, stop.point, line.service, line.area, calls.map { it.first.id }.distinct())
        }
        .sortedBy { it.name.lowercase() }
