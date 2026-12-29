package me.yazak.niyami.rtl.data

import java.time.DateTimeException
import java.time.LocalDate
import java.time.Month
import me.yazak.niyami.rtl.domain.FerryTrip
import me.yazak.niyami.rtl.domain.Leg

/** A piece of text on a page, with its place in points from the bottom left. */
data class PageText(val x: Double, val y: Double, val text: String)

/** Where RTL's timetable PDF puts each column, in points from the left. */
private enum class Column(val from: Int, val until: Int) {
    FROM(0, 200),
    DEPARTS(200, 310),
    TO(310, 470),
    ARRIVES(470, 600),
}

/**
 * A long island name wraps, which shifts the cells of its row by up to this much
 * above and below the departure time.
 */
private const val ROW_ABOVE = 8
private const val ROW_BELOW = 15

private val ROUTE = Regex("""\(\s*Route (.+?)\s*\)""")
private val TIME = Regex("""(\d\d):([0-5]\d) ([AP])M""")
private val DATE = Regex("""(\d{1,2}) ([A-Za-z]+) (\d{4})""")
private const val DAYS_LABEL = "OPERATING DAYS:"
private const val START_LABEL = "EFFECTIVE FROM:"
internal val DAYS = listOf("SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT")

/**
 * Reads a zone's timetable into trips by route number.
 *
 * Each route starts with a "( Route X )" line. Each trip is a list of legs, closed by its
 * operating days and start date, and can continue on the next page. Anything that doesn't
 * fit is an error, because a wrong time is worse than none.
 */
internal fun readTimetable(pages: List<List<PageText>>): Map<String, List<FerryTrip>> {
    val routes = linkedMapOf<String, MutableList<FerryTrip>>()
    var trips: MutableList<FerryTrip>? = null
    var legs = mutableListOf<Leg>()
    var days: List<String>? = null
    for (row in pages.flatMap(::rows)) {
        val text = when (row) {
            is Row.Sailing -> {
                legs += row.leg
                continue
            }
            is Row.Words -> row.text
        }
        val route = ROUTE.matchEntire(text)
        when {
            route != null -> {
                check(legs.isEmpty() && days == null) { "A trip has no operating days or start date." }
                trips = routes.getOrPut(route.groupValues[1]) { mutableListOf() }
            }
            text.startsWith(DAYS_LABEL) -> {
                days = text.removePrefix(DAYS_LABEL).trim().split(",")
                check(legs.isNotEmpty() && DAYS.containsAll(days)) { "Unexpected operating days." }
            }
            text.startsWith(START_LABEL) -> {
                val start = isoDate(text.removePrefix(START_LABEL).trim())
                val trip = FerryTrip(checkNotNull(days), start, legs)
                checkNotNull(trips).let { if (trip !in it) it += trip }
                legs = mutableListOf()
                days = null
            }
        }
    }
    check(legs.isEmpty() && days == null && routes.isNotEmpty()) { "The timetable is incomplete." }
    return routes.mapValues { (_, items) -> items.sortedWith(compareBy({ it.legs[0].departs }, { it.toString() })) }
}

private sealed interface Row {
    data class Sailing(val leg: Leg) : Row

    data class Words(val text: String) : Row
}

/** A page's legs and other text, from top to bottom. */
private fun rows(page: List<PageText>): List<Row> {
    val texts = page.map { it.copy(text = it.text.trim()) }.filter { it.text.isNotEmpty() }.sortedByDescending { it.y }

    fun cell(column: Column, row: Double) = texts
        .filter { it.x >= column.from && it.x < column.until && it.y >= row - ROW_BELOW && it.y <= row + ROW_ABOVE }
        .joinToString("") { it.text }

    return texts.mapNotNull { (x, y, text) ->
        when {
            !TIME.matches(text) -> Row.Words(text)
            // Read together with the time it departs.
            x >= Column.TO.from -> null
            else -> {
                val leg = Leg(
                    from = cell(Column.FROM, y),
                    departs = clockTime(text),
                    to = cell(Column.TO, y),
                    arrives = clockTime(cell(Column.ARRIVES, y)),
                )
                check(leg.from.isNotEmpty() && leg.to.isNotEmpty()) { "A leg has no island name." }
                Row.Sailing(leg)
            }
        }
    }
}

/** "01:30 PM" as "13:30". */
private fun clockTime(text: String): String {
    val (hour, minute, half) = checkNotNull(TIME.matchEntire(text)) { "Unexpected time." }.destructured
    check(hour.toInt() in 1..12) { "Unexpected time." }
    return "%02d:%s".format(java.util.Locale.ROOT, hour.toInt() % 12 + if (half == "P") 12 else 0, minute)
}

/** "01 October 2026" as "2026-10-01". */
private fun isoDate(text: String): String {
    val (day, name, year) = checkNotNull(DATE.matchEntire(text)) { "Unexpected date." }.destructured
    val month = checkNotNull(Month.entries.find { it.name.equals(name, ignoreCase = true) }) { "Unexpected date." }
    return try {
        LocalDate.of(year.toInt(), month, day.toInt()).toString()
    } catch (error: DateTimeException) {
        throw IllegalStateException("Unexpected date.", error)
    }
}
