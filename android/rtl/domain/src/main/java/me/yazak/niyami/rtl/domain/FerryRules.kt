package me.yazak.niyami.rtl.domain

import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime

/** Passports are checked by age where the National ID already says it. */
private const val PASSPORT = 3

/** Someone without a seat, such as an infant, travels with someone who has one. */
data class PassengerType(val code: String, val name: String, val hasSeat: Boolean, val maxAge: Int?)

data class IdType(val id: Int, val name: String, val pattern: Regex)

data class BookingRules(
    /** Those with a seat come first. */
    val types: List<PassengerType>,
    val idTypes: List<IdType>,
    val maxPassengers: Int,
    /** How long seats are held, and how long before leaving a sailing can be booked. */
    val holdMinutes: Int,
    val closesMinutes: Int,
)

data class Boat(
    val scheduleId: Long,
    val fromCode: String,
    val from: String,
    val toCode: String,
    val to: String,
    val leaves: LocalDateTime,
    val arrives: LocalDateTime,
    val deck: String,
    val seats: Int,
    val free: List<Int>,
    /** The number of the route it sails, which can be another than the one that was opened. */
    val route: String? = null,
) {
    val minutes get() = Duration.between(leaves, arrives).toMinutes().toInt()
}

/** One way to get there, which can need a change of boat. */
data class FerryJourney(val fare: Double, val boats: List<Boat>) {
    val leaves get() = boats.first().leaves
    val arrives get() = boats.last().arrives

    /** The routes it takes, or [otherwise] when RTL doesn't say. */
    fun routes(otherwise: String) = boats.mapNotNull { it.route }.distinct().joinToString(" + ").ifEmpty { otherwise }

    /** The seats left on the fullest boat. */
    val left get() = boats.minOf { it.free.size }
}

data class Passenger(
    val type: PassengerType,
    val name: String = "",
    val idType: Int,
    val idNumber: String = "",
    /** Only for passports of passengers with an age limit. */
    val born: LocalDate? = null,
    /** For someone without a seat: which passenger with a seat they travel with. */
    val with: Int = -1,
) {
    val needsBirthDate get() = idType == PASSPORT && type.maxAge != null
}

data class FerryOrder(
    val from: String,
    val to: String,
    val journey: FerryJourney,
    /** The chosen seats on each boat. */
    val seats: List<List<Int>>,
    /** Those with a seat come first. */
    val passengers: List<Passenger>,
    val email: String,
    val phone: String,
)

/** A lower fare that RTL offers a passenger, such as for their age. RTL can leave out its [name]. */
data class Discount(val idNumber: String, val passenger: String, val name: String?, val code: String, val saves: Double)

/** Whether RTL knows these people, and any lower fares they can have. */
data class PassengerCheck(val discounts: List<Discount>, val verified: Boolean)

/** What is wrong with a passenger's details. [detail] is what it is about, such as a kind of ID. */
data class PassengerProblem(val kind: Kind, val detail: String? = null) {
    enum class Kind {
        // What RTL answers.
        ID_NOT_VALID, NAME_NOT_ON_ID, WRONG_BIRTH_DATE, ADDRESS, OTHER_AGE, REFUSED,

        // What the app sees before asking.
        NAME_LETTERS, ID_FORMAT, SAME_ID, NO_BIRTH_DATE, TOO_OLD,
    }
}

/** What RTL would not accept, for each passenger by their place in the list. */
class PassengerError(val problems: Map<Int, PassengerProblem>) : TransportError(Reason.PASSENGERS)

class SeatsTaken : TransportError(Reason.SEATS_TAKEN)

fun priceOf(journey: FerryJourney, discounts: List<Discount>) = journey.fare - discounts.sumOf { it.saves }

/** Leaves out journeys that another one beats: it leaves no earlier, arrives no later, and has the seats. */
fun withoutDetours(journeys: List<FerryJourney>, seats: Int) = journeys.filter { journey ->
    journeys.none { other ->
        other !== journey && other.left >= seats && other.fare <= journey.fare &&
            other.leaves >= journey.leaves && other.arrives <= journey.arrives &&
            (other.boats.size < journey.boats.size || other.leaves > journey.leaves || other.arrives < journey.arrives)
    }
}

/** The first free seats, side by side where possible. */
fun suggestSeats(free: List<Int>, count: Int): List<Int> =
    free.windowed(count).find { it.last() == it.first() + count - 1 } ?: free.take(count)

/** "777 1234" is a number in the Maldives, as +9607771234. Null when it can't be a phone number. */
fun phoneNumber(text: String): String? {
    val typed = text.replace(Regex("""[\s()-]"""), "").replace(Regex("^00"), "+")
    val full = when {
        Regex("""\d{7}""").matches(typed) -> "+960$typed"
        Regex("""960\d{7}""").matches(typed) -> "+$typed"
        else -> typed
    }
    return full.takeIf { Regex("""\+\d{8,15}""").matches(it) }
}

/** What is wrong with the details of each passenger, by their place in the list. */
fun problemsWith(passengers: List<Passenger>, rules: BookingRules, today: LocalDate): Map<Int, PassengerProblem> = buildMap {
    fun wrong(index: Int, kind: PassengerProblem.Kind, detail: String? = null) = put(index, PassengerProblem(kind, detail))

    passengers.forEachIndexed { index, person ->
        val idType = rules.idTypes.find { it.id == person.idType }
        val same = passengers.indexOfFirst { it.idNumber == person.idNumber }
        val born = person.born
        val maxAge = person.type.maxAge
        when {
            !Regex("[a-zA-Z-'\\s]+").matches(person.name) -> wrong(index, PassengerProblem.Kind.NAME_LETTERS)
            idType?.pattern?.matches(person.idNumber) != true -> wrong(index, PassengerProblem.Kind.ID_FORMAT, idType?.name)
            same < index -> wrong(index, PassengerProblem.Kind.SAME_ID, "${same + 1}")
            !person.needsBirthDate || maxAge == null -> Unit
            born == null || born > today -> wrong(index, PassengerProblem.Kind.NO_BIRTH_DATE)
            born < today.minusYears(maxAge.toLong()) -> wrong(index, PassengerProblem.Kind.TOO_OLD, "$maxAge")
        }
    }
}
