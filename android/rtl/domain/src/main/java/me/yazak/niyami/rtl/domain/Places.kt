package me.yazak.niyami.rtl.domain

import java.text.Normalizer

/** RTL puts an atoll code before each island, such as "Hdh.Finey". */
private val ATOLLS = mapOf(
    "HA" to "Haa Alifu", "HDH" to "Haa Dhaalu", "SH" to "Shaviyani", "N" to "Noonu", "R" to "Raa",
    "B" to "Baa", "LH" to "Lhaviyani", "K" to "Kaafu", "AA" to "Alif Alif", "ADH" to "Alif Dhaalu",
    "V" to "Vaavu", "M" to "Meemu", "F" to "Faafu", "DH" to "Dhaalu", "TH" to "Thaa", "L" to "Laamu",
    "GA" to "Gaafu Alifu", "GDH" to "Gaafu Dhaalu", "GN" to "Gnaviyani", "S" to "Addu",
)
private val ISLAND = Regex("""^([A-Za-z]{1,3})\s*\.\s*(.+)$""")
private val LEG = Regex("""\s+-\s+""")
private val SPACES = Regex("""\s+""")

/** RTL's abbreviations and spellings, which a visitor would not know. */
private val SPELLED_OUT = listOf(
    Regex("""\bVill?i(?:male|malé)(?:'|\b)""", RegexOption.IGNORE_CASE) to "Villimalé",
    Regex("""\b(Hulhum|M)ale'""", RegexOption.IGNORE_CASE) to "$1alé",
    Regex("""\bHM\b""") to "Hulhumalé",
    Regex("""\bVIA\b""") to "Airport",
    Regex("""\bTermial\b""") to "Terminal",
    // The stop across the road from the one with the same name.
    Regex("""\s+OPP?$""", RegexOption.IGNORE_CASE) to " (opposite)",
)
private val SAME_ISLAND = Regex("""^(Hulhumalé .+ to) Hulhumalé """)

fun tidy(text: String): String {
    val name = text.replace(SPACES, " ").trim()
    val cased = if (name.any { it in 'a'..'z' } || name.length < 8) {
        name
    } else {
        name.lowercase()
            .replace(Regex("""(^|\s)\S""")) { it.value.uppercase() }
            .replace(Regex("""\bmwsc\b""", RegexOption.IGNORE_CASE), "MWSC")
            .replace("drop-off only", "drop-off only", ignoreCase = true)
    }
    return SPELLED_OUT.fold(cased) { result, (short, full) -> result.replace(short, full) }
}

data class PlaceName(val name: String, val atoll: String? = null)

fun island(name: String): PlaceName {
    val (code, rest) = ISLAND.find(name.trim())?.destructured ?: return PlaceName(tidy(name))
    val atoll = ATOLLS[code.uppercase()] ?: return PlaceName(tidy(name))
    return PlaceName(tidy(rest), atoll)
}

/** Bus stops can start with a letter and a full stop too, so only ferries are split. */
fun stopName(service: Service, name: String) =
    if (service == Service.ATOLL_FERRY) island(name) else PlaceName(tidy(name))

fun Line.title() =
    if (service == Service.ATOLL_FERRY) name.split(LEG).joinToString(" – ") { island(it).name } else tidy(name).replace(SAME_ISLAND, "$1 ")

fun areaName(area: String) = island(area).name

/** The atolls a ferry zone covers, because "Zone 1" means little to a passenger. */
fun atollsOf(lines: List<Line>) = lines
    .filter { it.service == Service.ATOLL_FERRY }
    .flatMap { line -> line.name.split(LEG).mapNotNull { island(it).atoll } }
    .distinct()

private fun simplify(text: String) = Normalizer.normalize(text, Normalizer.Form.NFD)
    .replace(Regex("[\u0300-\u036f'’`]"), "")
    .lowercase()
    .replace(Regex("[^a-z0-9]+"), " ")
    .trim()

/** RTL's abbreviations, so that a search for the full name finds them. */
private val ALIASES = mapOf(
    Regex("""\bhm\b""") to "hulhumale",
    Regex("""\bvia\b""") to "velana international airport",
)

/** Finds texts with every word that was typed. */
class Matcher(search: String) {
    private val words = simplify(search).split(" ").filter { it.isNotEmpty() }

    fun matches(vararg texts: String?): Boolean {
        val text = simplify(texts.filterNotNull().joinToString(" "))
        val full = text + ALIASES.filterKeys { it.containsMatchIn(text) }.values.joinToString("") { " $it" }
        return words.all { it in full }
    }
}
