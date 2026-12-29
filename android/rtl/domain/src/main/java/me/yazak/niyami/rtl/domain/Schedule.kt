package me.yazak.niyami.rtl.domain

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

private const val DAY_MINUTES = 24 * 60

/** The Maldives is five hours ahead of UTC all year. */
private val MALDIVES = ZoneOffset.ofHours(5)

/** The time in the Maldives. */
data class Now(val minutes: Int, val date: LocalDate) {
    companion object {
        fun get(): Now {
            val local = Instant.now().atOffset(MALDIVES)
            return Now(local.hour * 60 + local.minute, local.toLocalDate())
        }
    }
}

/** From Sunday, as the week starts in the Maldives. */
val WEEK = listOf(DayOfWeek.SUNDAY) + DayOfWeek.entries.dropLast(1)

/** RTL's name for a day. */
private val DayOfWeek.code get() = name.take(3)

fun FerryTrip.runsOn(day: DayOfWeek) = day.code in days

private fun FerryTrip.runsOn(date: LocalDate) = !startDate().isAfter(date) && runsOn(date.dayOfWeek)

fun FerryTrip.startDate(): LocalDate = LocalDate.parse(effectiveFrom)

fun minutesOf(time: String): Int = time.substringBefore(":").toInt() * 60 + time.substringAfter(":").toInt()

data class Departure(val time: String, val wait: Int)

/**
 * Departures still to come. RTL's list can run past midnight and be a few minutes old,
 * so a time just before now has gone, and any other earlier time is after midnight.
 */
fun upcoming(times: List<String>, now: Now): List<Departure> {
    val gone = if (now.minutes < 60) 5 else 60
    return times
        .map { Departure(it, (minutesOf(it) - now.minutes).mod(DAY_MINUTES)) }
        .filter { it.wait < DAY_MINUTES - gone }
        .sortedBy { it.wait }
}

data class Sailing(val date: LocalDate, val daysAhead: Int, val time: String, val trip: FerryTrip) {
    fun wait(now: Now) = daysAhead * DAY_MINUTES + minutesOf(time) - now.minutes
}

/** The next time a ferry leaves an island, or its first stop when none is given. */
fun nextSailing(trips: List<FerryTrip>, now: Now, from: String? = null): Sailing? {
    for (daysAhead in 0..7) {
        val date = now.date.plusDays(daysAhead.toLong())
        trips.filter { it.runsOn(date) }
            .flatMap { trip ->
                val legs = if (from == null) trip.legs.take(1) else trip.legs.filter { it.from == from }
                legs.map { Sailing(date, daysAhead, it.departs, trip) }
            }
            .filter { daysAhead > 0 || minutesOf(it.time) >= now.minutes }
            .minByOrNull { it.time }
            ?.let { return it }
    }
    return null
}

fun runsToday(trips: List<FerryTrip>, now: Now) = trips.any { it.runsOn(now.date) }

/** The days of the week with a sailing, from Sunday. */
fun runningDays(trips: List<FerryTrip>) = WEEK.filter { day -> trips.any { it.runsOn(day) } }

data class TripStop(val name: String, val arrives: String?, val departs: String?)

/** A trip's stops in order, each with the times the ferry arrives and leaves. */
fun tripStops(trip: FerryTrip): List<TripStop> {
    val stops = mutableListOf<TripStop>()
    for (leg in trip.legs) {
        val last = stops.lastOrNull()
        if (last?.name == leg.from) {
            stops[stops.lastIndex] = last.copy(departs = leg.departs)
        } else {
            stops += TripStop(leg.from, null, leg.departs)
        }
        stops += TripStop(leg.to, leg.arrives, null)
    }
    return stops
}

/** How long a trip takes, in minutes. It can end after midnight. */
fun FerryTrip.length() = (minutesOf(legs.last().arrives) - minutesOf(legs.first().departs)).mod(DAY_MINUTES)
