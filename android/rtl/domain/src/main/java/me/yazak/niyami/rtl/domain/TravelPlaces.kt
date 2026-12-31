package me.yazak.niyami.rtl.domain

import java.text.Normalizer
import kotlin.random.Random

/** Malé itself, where trips start from when there is no location. */
val MALE_CITY = LngLat(73.5093, 4.1755)

/**
 * Somewhere a trip can start or end: an island, or a single stop where the buses never leave the
 * island. Its [code] only helps the eye, and is never sent to RTL.
 */
data class TravelPlace(
    val id: String,
    val code: String,
    val name: String,
    val stops: List<Stop>,
    /** What tells it from others of the same name. */
    val detail: String? = null,
    /** The island it is, or is part of. Null for a single stop. */
    val island: String? = null,
) {
    private val ids = stops.map { it.id }.toSet()

    fun isServed(line: Line) = line.stops.any { it.id in ids }

    fun distance(here: LngLat) = stops.minOfOrNull { metres(it.point, here) } ?: Double.MAX_VALUE

    /**
     * Where to get on [line] here: the closest of its stops, leaving out those on the wrong side
     * of the road, where the bus comes back through here before it gets to [destination].
     */
    fun boarding(line: Line, here: LngLat, destination: TravelPlace?): LineStop? {
        val theirs = destination?.takeIf { it != this }?.ids.orEmpty()
        val route = line.stops.map { it.id }
        fun goesStraight(start: Int, pastTheEnd: Boolean): Boolean {
            var left = false
            for (step in 1 until route.size) {
                if (!pastTheEnd && start + step >= route.size) return false
                val id = route[(start + step) % route.size]
                if (id in theirs) return true
                if (id !in ids) left = true else if (left) return false
            }
            return false
        }
        val mine = line.stops.indices.filter { route[it] in ids && !isDropOffOnly(line.stops[it].name) }
        // A ferry sails both ways. Buses go round, but staying on through the end is a last resort.
        val straight = if (line.service != Service.BUS) mine
        else mine.filter { goesStraight(it, false) }.ifEmpty { mine.filter { goesStraight(it, true) } }
        return straight.ifEmpty { mine }.map { line.stops[it] }.minByOrNull { metres(it.point, here) }
    }
}

/**
 * The islands RTL's routes run between. RTL prices some trips by island but never says which
 * island a stop is on, so that is worked out from where the stop is.
 */
class Island private constructor(
    val code: String,
    val name: String,
    /** Shared by the parts of an island that is listed in parts. */
    val island: String = name,
    private val contains: (LngLat) -> Boolean,
) {
    companion object {
        fun at(point: LngLat, area: String) = allIn(area).firstOrNull { it.contains(point) }

        /** In travel order. The first that has a point wins, so each only needs the edge it shares with the next. */
        fun allIn(area: String) = when {
            area.startsWith("Greater Mal") -> greaterMale
            area == "Addu City" -> addu
            area == "Laamu" -> laamu
            else -> emptyList()
        }

        private val greaterMale = listOf(
            Island("THL", "Thilafushi") { it.lng < 73.453 },
            Island("GUL", "Gulhifalhu") { it.lng < 73.470 },
            Island("VML", "Villimalé") { it.lng < 73.495 },
            Island("MLE", "Malé") { it.lat < 4.1805 && it.lng < 73.5205 },
            Island("VIA", "Hulhulé (Airport)") { it.lat < 4.2065 },
            // Different routes at different fares. No stop is within 100 m of the line.
            Island("HM1", "Hulhumalé Phase 1", "Hulhumalé") { it.lat < 4.2222 },
            Island("HM2", "Hulhumalé Phase 2", "Hulhumalé") { true },
        )

        // One road joins these five from east to west. Hulhumeedhoo is across the lagoon.
        private val addu = listOf(
            Island("GAN", "Gan") { it.lng > 73.1435 && it.lng < 73.18 },
            Island("FEY", "Feydhoo") { it.lng > 73.1325 && it.lng < 73.18 },
            Island("MFE", "M-Feydhoo") { it.lng > 73.1240 && it.lng < 73.18 },
            Island("MAR", "Maradhoo") { it.lng > 73.1000 && it.lng < 73.18 },
            Island("HIT", "Hithadhoo") { it.lng <= 73.1000 },
        )

        // Likewise from north to south. Isdhoo and Kalaidhoo, further north, are apart.
        private val laamu = listOf(
            Island("GAN", "Gan") { it.lat > 1.89 && it.lat < 2.0 },
            Island("MND", "Maandhoo") { it.lat > 1.867 && it.lat < 2.0 },
            Island("KDO", "Kadhdhoo (Airport)") { it.lat > 1.850 && it.lat < 2.0 },
            Island("FON", "Fonadhoo") { it.lat <= 1.850 },
        )
    }
}

/** "S.Maradhoofeydhoo" and "M-Feydhoo" are the same place. */
fun islandKey(name: String): String {
    val dot = name.indexOf('.')
    val bare = (if (dot in 0..2) name.substring(dot + 1) else name).substringBefore("(")
    return Normalizer.normalize(bare, Normalizer.Form.NFD).filter { it in 'a'..'z' || it in 'A'..'Z' }.lowercase().let { if (it == "mfeydhoo") "maradhoofeydhoo" else it }
}

/** Places that buses or ferries go between, directly or by changing. */
class Network(val area: String, val lines: List<Line>, val places: List<TravelPlace>) {
    /** The routes that call at both. Within one island, those that never leave it, as they cost less. */
    fun routes(from: TravelPlace, to: TravelPlace): List<Line> {
        if (from == to) return emptyList()
        val both = lines.filter { from.isServed(it) && to.isServed(it) }
        if (from.island == null || from.island != to.island) return both
        return both.filter { line -> line.stops.all { Island.at(it.point, area)?.island == from.island } }.ifEmpty { both }
    }

    /** Its routes, starting with the one that stops closest to the visitor. */
    fun linesFrom(here: LngLat): List<Line> = lines.sortedBy { line -> line.stops.minOf { metres(here, it.point) } }

    /** The place the visitor is in, and one that some route goes to from there. */
    fun suggest(here: LngLat, random: Random = Random): Pair<TravelPlace, TravelPlace>? {
        val from = places.minByOrNull { it.distance(here) } ?: return null
        val reachable = places.filter { it != from && routes(from, it).isNotEmpty() }
        // Not just the stop across the road, when there is a choice.
        val further = reachable.filter { it.distance(from.stops.first().point) > 300 }
        return (further.ifEmpty { reachable }.randomOrNull(random) ?: return null).let { from to it }
    }
}

/** Every group of routes that share places. */
fun networksOf(lines: List<Line>): List<Network> =
    lines.filter { it.stops.isNotEmpty() }.groupBy { it.area to it.service }.flatMap { (key, local) ->
        val area = key.first
        fun nodes(line: Line) = line.stops.map { Island.at(it.point, area)?.code ?: it.id }.toSet()
        val left = local.map { it to nodes(it) }.toMutableList()
        buildList {
            while (left.isNotEmpty()) {
                val reached = left.first().second.toMutableSet()
                val group = mutableListOf<Line>()
                do {
                    val joined = left.filter { (_, nodes) -> nodes.any { it in reached } }
                    joined.forEach { (line, nodes) ->
                        group += line
                        reached += nodes
                    }
                    left.removeAll(joined)
                } while (joined.isNotEmpty())
                add(Network(area, group, placesOf(area, group, reached)))
            }
        }
    }

private fun placesOf(area: String, lines: List<Line>, reached: Set<String>): List<TravelPlace> {
    val stops = stopsOf(lines)
    val islands = Island.allIn(area).filter { it.code in reached }
    if (islands.size > 1 && islands.size == reached.size) {
        return islands.map { island ->
            TravelPlace("$area-${island.code}", island.code, island.name, stops.filter { Island.at(it.point, area) === island }, island = island.island)
        }
    }
    val codes = stopCodes(stops)
    return stops.map { stop ->
        val name = stopName(stop.service, stop.name)
        TravelPlace(stop.id, codes.getValue(stop.id), name.name, listOf(stop), name.atoll)
    }.sortedBy { it.name.lowercase() }
}

/** The one with the closest stop. */
fun List<Network>.near(here: LngLat) = minByOrNull { network -> network.places.minOf { it.distance(here) } }

/** Words that say nothing about which stop it is. */
private val FILLER = setOf("BUS", "STOP", "OPP", "OP", "OPPOSITE", "NO", "THE")

/** Three letters for each stop by its ID, read out of its name and used only once. */
fun stopCodes(stops: List<Stop>): Map<String, String> {
    val taken = mutableSetOf<String>()
    // In RTL's own numbering, so that a new stop doesn't change the codes of the rest.
    return stops.sortedWith(compareBy({ it.id.substringBeforeLast('-') }, { it.id.substringAfterLast('-').toIntOrNull() ?: Int.MAX_VALUE }, { it.id }))
        .associate { it.id to codeFor(stopName(it.service, it.name).name, taken).also(taken::add) }
}

private fun codeFor(name: String, taken: Set<String>): String {
    val all = Normalizer.normalize(name, Normalizer.Form.NFD).uppercase()
        .filterNot { it == '\'' || it == '’' || it.category == CharCategory.NON_SPACING_MARK }
        .split(Regex("[^A-Z]+")).filter { it.isNotEmpty() }
    val words = all.filterNot { it in FILLER }.takeIf { it.sumOf(String::length) >= 3 } ?: all
    val letters = words.joinToString("")
    val natural = listOfNotNull(
        words.take(3).joinToString("") { it.take(1) }.takeIf { words.size >= 3 },
        (words.firstOrNull().orEmpty().take(1) + words.getOrNull(1).orEmpty().take(2)).takeIf { words.size == 2 && it.length == 3 },
        letters.take(3).takeIf { it.length == 3 },
    )
    natural.firstOrNull { it !in taken }?.let { return it }
    // The first letter, then any two later ones in the order they are written.
    for (i in 1 until letters.length - 1) for (j in i + 1 until letters.length) {
        "${letters[0]}${letters[i]}${letters[j]}".let { if (it !in taken) return it }
    }
    for (first in listOf(letters.firstOrNull() ?: 'X') + ('A'..'Z')) for (second in 'A'..'Z') for (third in 'A'..'Z') {
        "$first$second$third".let { if (it !in taken) return it }
    }
    return "XXX"
}
