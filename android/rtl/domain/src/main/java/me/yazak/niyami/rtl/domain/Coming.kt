package me.yazak.niyami.rtl.domain

/** When the next one comes to a stop. */
sealed interface Coming {
    /** As RTL expects it now. */
    data class Live(val minutes: Int) : Coming

    /** By the timetable, [minutes] from now. */
    data class Timetabled(val time: String, val minutes: Int) : Coming
}

/** The next one of [line] at a stop: what RTL expects if it says, and otherwise the timetable. */
fun comingTo(line: Line, stopId: String?, live: LiveLine?, now: Now): Coming? {
    if (stopId == null) return null
    live?.arrivals?.filter { it.stopId == stopId }?.minOfOrNull { it.minutes }?.let { return Coming.Live(it) }
    return line.stops.filter { it.id == stopId }.flatMap { it.departures }
        .map { it to minutesOf(it) - now.minutes }.filter { it.second >= 0 }.minByOrNull { it.second }
        ?.let { (time, minutes) -> Coming.Timetabled(time, minutes) }
}

val Coming?.wait get() = when (this) {
    is Coming.Live -> minutes
    is Coming.Timetabled -> minutes
    null -> Int.MAX_VALUE
}
