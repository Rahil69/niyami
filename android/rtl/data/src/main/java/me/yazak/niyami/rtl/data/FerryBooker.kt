package me.yazak.niyami.rtl.data

import java.io.IOException
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import me.yazak.niyami.rtl.domain.Boat
import me.yazak.niyami.rtl.domain.BookingRules
import me.yazak.niyami.rtl.domain.Discount
import me.yazak.niyami.rtl.domain.FerryBooking
import me.yazak.niyami.rtl.domain.FerryJourney
import me.yazak.niyami.rtl.domain.FerryOrder
import me.yazak.niyami.rtl.domain.IdType
import me.yazak.niyami.rtl.domain.Passenger
import me.yazak.niyami.rtl.domain.PassengerCheck
import me.yazak.niyami.rtl.domain.PassengerError
import me.yazak.niyami.rtl.domain.PassengerProblem
import me.yazak.niyami.rtl.domain.PassengerProblem.Kind
import me.yazak.niyami.rtl.domain.PassengerType
import me.yazak.niyami.rtl.domain.Reason
import me.yazak.niyami.rtl.domain.SeatsTaken
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.priceOf

private const val BOOKING = BOOKING_URL
private const val PAYMENT = "https://bo.rtl.mv:443/paymentservice/api/payment"

/** RTL's codes for a booking made on the web, for one way, and for a ferry. */
private const val WEB_DEVICE = 1
private const val ONE_WAY = 1
private const val FERRY = 3

private const val TIMEOUT = 20_000L

/**
 * Booking atoll ferries, in the same steps as RTL's own website: find a sailing, hold seats,
 * check who is travelling, and get the payment page.
 */
class FerryBooker(private val http: Http, private val scope: CoroutineScope) : FerryBooking {
    private suspend fun <T> ask(url: String, body: JsonObject? = null, read: (JsonObject) -> T): T {
        val text = try {
            http.send(url, body?.toString(), TIMEOUT)
        } catch (error: IOException) {
            throw TransportError(Reason.OFFLINE, error)
        }
        return try {
            read(Json.parseToJsonElement(text).jsonObject)
        } catch (error: TransportError) {
            throw error
        } catch (error: Exception) {
            throw TransportError(Reason.UNEXPECTED, error)
        }
    }

    override suspend fun rules() = ask("$BOOKING/v1/ferries/backofficeinfo", read = ::readRules)

    /** The sailings on a day, for the number of passengers of each type, by its code. */
    override suspend fun journeys(from: String, to: String, date: LocalDate, counts: Map<String, Int>): List<FerryJourney> {
        val body = buildJsonObject {
            products(counts)
            // An empty list would mean none of them.
            put("scheduleId", JsonNull)
            put("deviceType", WEB_DEVICE)
            put("sourceStation", from)
            put("destinationStation", to)
            put("inboundTripDate", date.format(DateTimeFormatter.BASIC_ISO_DATE) + "000000")
            put("outboundTripDate", JsonNull)
            put("qrType", ONE_WAY)
        }
        return ask("$BOOKING/v3/ferries/seats", body, ::readJourneys)
    }

    /** Holds the seats, and returns RTL's number for the booking. */
    override suspend fun hold(order: FerryOrder): Long {
        val body = buildJsonObject {
            putJsonArray("inbound") {
                order.journey.boats.forEachIndexed { index, boat ->
                    addJsonObject {
                        put("scheduleId", boat.scheduleId)
                        put("sourceStation", boat.fromCode)
                        put("destinationStation", boat.toCode)
                        putJsonArray("seats") {
                            for (seat in order.seats[index]) {
                                addJsonObject {
                                    put("deckCode", boat.deck)
                                    put("seatNumber", seat)
                                }
                            }
                        }
                    }
                }
            }
            putJsonArray("outbound") {}
            put("deviceType", WEB_DEVICE)
            products(order.passengers.groupingBy { it.type.code }.eachCount())
            put("startStation", order.from)
            put("endStation", order.to)
            put("totalPrice", number(order.journey.fare))
            put("qrType", ONE_WAY)
        }
        return ask("$BOOKING/v3/ferries/reserveFerrySeats", body) { reply ->
            if (reply.getValue("resultType").jsonPrimitive.int == 2) throw SeatsTaken()
            reply.getValue("bookingId").jsonPrimitive.long
        }
    }

    /** Gives the seats back. When it fails, RTL does it by itself after a while. */
    override fun release(bookingId: Long) {
        scope.launch {
            try {
                http.put("$BOOKING/v1/update/reservation/$bookingId", "{}", TIMEOUT)
            } catch (_: IOException) {
                // As above.
            }
        }
    }

    override suspend fun check(bookingId: Long, order: FerryOrder): PassengerCheck {
        val body = buildJsonObject {
            put("bookingId", bookingId)
            put("totalPrice", number(order.journey.fare))
            putJsonArray("passengers") {
                for (person in order.passengers) {
                    addJsonObject {
                        put("customerName", person.name)
                        put("customerId", person.idNumber)
                        put("customerCategoryId", person.idType)
                        put("dob", person.born?.let(::bornText))
                        put("productCode", person.type.code)
                    }
                }
            }
        }
        return ask("$BOOKING/v1/getProductConcession", body) { readCheck(it, order.passengers) }
    }

    /** Starts the payment, and returns the address of RTL's payment page. Nothing is charged before that. */
    override suspend fun pay(bookingId: Long, order: FerryOrder, discounts: List<Discount>, verified: Boolean): String =
        ask("$PAYMENT/v6/transaction", paymentRequest(bookingId, order, discounts, verified)) { reply ->
            if (reply["dnrStatus"].number() == 0) {
                val problems = (reply["dnrResponseList"] as? JsonArray).orEmpty().mapNotNull { item ->
                    problemOf(item.jsonObject)?.let { item.jsonObject.getValue("passengerCount").jsonPrimitive.int to it }
                }
                if (problems.isNotEmpty()) throw PassengerError(problems.toMap())
            }
            readPaymentUrl(reply)
        }
}

private fun JsonObjectBuilder.products(counts: Map<String, Int>) = putJsonArray("products") {
    for ((code, count) in counts.filterValues { it > 0 }) {
        addJsonObject {
            put("productCode", code)
            put("passengerCount", count)
        }
    }
}

/** 35, or 32.5. */
private fun number(amount: Double) =
    if (amount % 1 == 0.0) JsonPrimitive(amount.toLong()) else JsonPrimitive(amount)

/** RTL writes some whole numbers as 3.0. */
private fun JsonElement?.number() = amount()?.toInt()

private fun JsonElement?.amount() = (this as? JsonPrimitive)?.doubleOrNull

/** RTL writes dates as 31-12-2025. */
private fun bornText(date: LocalDate) = date.format(DateTimeFormatter.ofPattern("dd-MM-yyyy"))

/** What is sent to start the payment. */
internal fun paymentRequest(bookingId: Long, order: FerryOrder, discounts: List<Discount>, verified: Boolean) = buildJsonObject {
    put("isConcessional", if (discounts.isEmpty()) 0 else 1)
    put("isDnrVerified", if (verified) 1 else 0)
    putJsonArray("inbound") {
        order.journey.boats.forEachIndexed { at, boat ->
            addJsonObject {
                put("scheduleId", boat.scheduleId)
                putJsonArray("selectedSeats") {
                    order.passengers.forEachIndexed { index, person ->
                        addJsonObject {
                            put("isPrimary", if (index == 0) 1 else 0)
                            put("isAccompanied", if (person.type.hasSeat) 0 else 1)
                            put("customerCategoryId", person.idType)
                            put("customerId", person.idNumber)
                            put("customerName", person.name)
                            person.born?.let { put("dob", bornText(it)) }
                            put("productCode", discounts.find { it.idNumber == person.idNumber }?.code ?: person.type.code)
                            put("seatNumber", order.seats[at][if (person.type.hasSeat) index else person.with])
                            put("deckCode", boat.deck)
                            put("passengerCount", index)
                        }
                    }
                }
            }
        }
    }
    putJsonArray("outbound") {}
    put("bookingId", bookingId)
    put("rrn", "")
    put("qrType", ONE_WAY)
    put("totalPrice", number(priceOf(order.journey, discounts)))
    put("deviceType", WEB_DEVICE)
    put("vehicleType", FERRY)
    put("paymentType", 1)
    put("customerName", order.passengers.first().name)
    put("customerEmail", order.email)
    put("customerPhone", order.phone)
    // A guest pays with a new card that is not saved.
    put("tokenize", 0)
    put("cardId", JsonNull)
}

// --- What RTL answers ----------------------------------------------------------------

private fun JsonObject.text(key: String) = getValue(key).jsonPrimitive.content

private fun readRules(data: JsonObject): BookingRules {
    val limits = data.getValue("afcConstants").jsonObject
    return BookingRules(
        types = data.getValue("products").jsonArray.map { it.jsonObject }.map {
            PassengerType(it.text("code"), it.text("label").trim(), it["isSeatRequired"].number() == 1, it["maxAge"].number())
        }.sortedByDescending { it.hasSeat },
        idTypes = data.getValue("customerIdTypes").jsonArray.map { it.jsonObject }.map {
            // RTL writes "[A|a]", which would also allow a "|".
            IdType(it.getValue("id").jsonPrimitive.int, it.text("name"), Regex(it.text("validation").replace("[A|a]", "[Aa]")))
        },
        maxPassengers = limits["maxNoOfPasngrsPerBooking"].number() ?: 10,
        holdMinutes = limits["timeToInitateBooking"].number() ?: 10,
        closesMinutes = limits["bookTicketBfrDprtr"].number() ?: 5,
    )
}

/** From "20261231080000". */
private fun time(text: String) = LocalDateTime.of(
    LocalDate.parse(text.take(8), DateTimeFormatter.BASIC_ISO_DATE),
    LocalTime.of(text.substring(8, 10).toInt(), text.substring(10, 12).toInt()),
)

private fun readJourneys(data: JsonObject): List<FerryJourney> {
    val journeys = (data["schedules"] as? JsonObject)?.get("journey") as? JsonArray ?: return emptyList()
    return journeys.map { it.jsonObject }.map { journey ->
        FerryJourney(
            fare = checkNotNull(journey["totalFare"].amount()),
            boats = journey.getValue("instances").jsonArray.map { it.jsonObject }.map { boat ->
                val deck = boat.getValue("deck").jsonObject
                Boat(
                    scheduleId = boat.getValue("scheduleId").jsonPrimitive.long,
                    fromCode = boat.text("startStationCode"),
                    from = boat.text("startStationName"),
                    toCode = boat.text("endStationCode"),
                    to = boat.text("endStationName"),
                    leaves = time(boat.text("startTime")),
                    arrives = time(boat.text("endTime")),
                    deck = deck.text("code"),
                    seats = deck.getValue("seatCount").jsonPrimitive.int,
                    free = deck.getValue("seats").jsonArray.map { it.jsonObject }
                        .filter { it["status"].number() == 1 }
                        .map { it.getValue("code").jsonPrimitive.int }
                        .sorted(),
                    route = (boat["routeName"] as? JsonPrimitive)?.contentOrNull?.ifBlank { null },
                )
            }.also { check(it.isNotEmpty()) },
        )
    }.sortedWith(compareBy({ it.leaves }, { it.arrives }))
}

private val PROBLEMS = mapOf(
    "100" to Kind.ID_NOT_VALID,
    "101" to Kind.NAME_NOT_ON_ID,
    "102" to Kind.WRONG_BIRTH_DATE,
    "103" to Kind.ADDRESS,
    "301" to Kind.OTHER_AGE,
)

private fun problemOf(item: JsonObject): PassengerProblem? {
    val code = (item["statusCodes"] as? JsonArray)?.firstOrNull()?.jsonPrimitive?.contentOrNull ?: return null
    return PassengerProblem(PROBLEMS[code] ?: Kind.REFUSED)
}

private fun readCheck(data: JsonObject, passengers: List<Passenger>): PassengerCheck {
    check(data["bookingStatus"].number() == 1)
    val found = data.getValue("passengers").jsonArray.map { it.jsonObject }
    val problems = mutableMapOf<Int, PassengerProblem>()
    val discounts = mutableListOf<Discount>()
    var verified = false
    passengers.forEachIndexed { index, person ->
        val item = found.find { it["customerId"]?.jsonPrimitive?.contentOrNull == person.idNumber } ?: return@forEachIndexed
        verified = item["dnrStatus"].number() != 0
        if (!verified) problemOf(item)?.let { problems[index] = it }
        val saves = (item["currentProductFare"].amount() ?: 0.0) - (item["concessionProductFare"].amount() ?: return@forEachIndexed)
        if (item["concessionStatus"].number() == 1 && saves > 0) {
            val name = item["concessionProductName"]?.jsonPrimitive?.contentOrNull
            discounts += Discount(person.idNumber, person.name, name, item.text("concessionProductCode"), saves)
        }
    }
    if (problems.isNotEmpty()) throw PassengerError(problems)
    return PassengerCheck(discounts, verified)
}
