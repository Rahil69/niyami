package me.yazak.niyami

import java.io.File
import org.json.JSONObject

import android.util.Log
import androidx.compose.runtime.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.*
import me.yazak.niyami.pay.CardPayment

enum class Screen(val title: String) {
    Search("Flights"),
    Results("Select Flight"),
    Details("Passengers"),
    Saved("Saved passengers"),
    Edit("Saved passenger"),
    Review("Review"),
    Payment("Payment"),
    Confirmed("Confirmed"),
}

class Booking(
    val engine: Engine,
    val scope: CoroutineScope,
    val store: PassengerStore = PassengerStore(engine.web.context),
    val tickets: FlightTickets = FlightTickets(engine.web.context),
    private val bankFactory: () -> Bank = { Bank() },
    /** The airports of the last time, so that the app needn't wait for them again. */
    private val kept: File = File(engine.web.context.filesDir, "airports.json"),
) {
    var screen by mutableStateOf(Screen.Search)
    var busy by mutableStateOf("")
    var error by mutableStateOf("")

    /** What went wrong while paying, said beside the card instead of over it. */
    var problem by mutableStateOf("")

    /** Set when the airports couldn't be loaded. */
    var unreachable by mutableStateOf(false)
    var browser by mutableStateOf(false)
    private var job: Job? = null
    var airports by mutableStateOf(mapOf<String, String>())
    var routes by mutableStateOf(mapOf<String, List<String>>())
    var from by mutableStateOf("MLE")
    var to by mutableStateOf("")
    var round by mutableStateOf(false)
    var date by mutableStateOf(LocalDate.now().plusDays(7))
    var end by mutableStateOf(LocalDate.now().plusDays(10))
    val counts = mutableStateListOf(1, 0, 0)

    /** Until a day is chosen its tile only says what it is for. */
    var departPicked by mutableStateOf(false)
    var returnPicked by mutableStateOf(false)
    private var returnChosen = false

    /** The way back starts on the same day, until another is chosen for it. */
    fun departOn(day: LocalDate) {
        date = day
        departPicked = true
        if (!returnChosen || end < day) {
            end = day
            returnPicked = true
        }
    }

    fun returnOn(day: LocalDate) {
        end = maxOf(day, date)
        returnPicked = true
        returnChosen = true
    }
    var nationality by mutableStateOf("MV")
    var offers by mutableStateOf(emptyList<Fare>())
    lateinit var selected: Fare
    var ticketConfirmed by mutableStateOf(false)
    var people by mutableStateOf(emptyList<Passenger>())
    var contact by mutableStateOf(Passenger())
    var draft by mutableStateOf(Passenger())
    var accepted by mutableStateOf(false)
    var rememberMe by mutableStateOf(false)
    var committed by mutableStateOf(false)
    var reference by mutableStateOf("")
    var previous = Screen.Details
    val destinations
        get() = routes[from].orEmpty().sortedBy { airports[it] }

    init {
        runCatching { store.load() }.onFailure { error = "Couldn't read saved passengers." }
        runCatching { tickets.load() }.onFailure { error = "Couldn't read your tickets." }
        runCatching { if (kept.exists()) use(JSONObject(kept.readText())) }.onFailure { kept.delete() }
    }

    /** The airports are still being loaded, which leaves the rest of the app usable. */
    val connecting
        get() = busy.isNotEmpty() && airports.isEmpty()

    /** Nothing is being searched, booked or paid, so the airline's page isn't needed. */
    val idle
        get() =
            screen == Screen.Search && busy.isEmpty() && airports.isNotEmpty() && !browser &&
                !committed && card.check == null

    val canCancel
        get() =
            screen == Screen.Search ||
                browser ||
                (screen == Screen.Review && committed && !paid && !paymentSent)

    fun back() {
        if (card.check?.shown == true) return card.abandon()
        if (busy.isNotEmpty() && !connecting) {
            if (canCancel) {
                val cancellingPayment =
                    screen == Screen.Review && committed && !paid && !paymentSent
                job?.cancel()
                engine.stop()
                if (cancellingPayment) engine.cancelHold()
                if (cancellingPayment)
                    error =
                        "Seats may be held. Check your booking with Maldivian before trying again."
            }
            return
        }
        screen =
            when (screen) {
                Screen.Search -> return
                Screen.Saved -> previous
                Screen.Edit -> Screen.Saved
                Screen.Payment -> {
                    if (!paymentSent) engine.cancelHold()
                    card.clear()
                    bank = null
                    Screen.Search
                }
                Screen.Details -> Screen.Results
                Screen.Review,
                Screen.Confirmed,
                Screen.Results -> Screen.Search
            }
        if (screen == Screen.Search) clearBooking()
    }

    fun runStep(message: String, block: suspend () -> Unit) {
        if (busy.isNotEmpty()) return
        busy = message
        engine.wake()
        problem = ""
        job =
            // Every WebView call, including those following a native HTTP step, must run on the UI
            // thread.
            scope.launch(Dispatchers.Main.immediate) {
                try {
                    block()
                } catch (e: PaymentDeclined) {
                    paymentSent = false
                    error = e.message.orEmpty()
                } catch (e: PaymentUnavailable) {
                    error = "${e.message} $reference"
                } catch (e: Exception) {
                    if (e is CancellationException && e !is TimeoutCancellationException) throw e
                    error =
                        when {
                            paid ->
                                "The bank confirmed payment. Check with Maldivian for your e-ticket before booking again. $reference"
                            paymentSent ->
                                "Payment status unknown. Check with your bank and Maldivian before trying again. $reference"
                            committed ->
                                "Seats may be held. Check with Maldivian before retrying. $reference"
                            e is TimeoutCancellationException ->
                                "Maldivian is taking too long to answer. Check your connection and try again."
                            e is IllegalStateException && e !is CancellationException ->
                                e.message ?: "Please try again."
                            else ->
                                "Couldn't complete this step. Check your connection and try a new search."
                        }
                } finally {
                    if (screen == Screen.Payment) {
                        problem = error
                        error = ""
                    }
                    busy = ""
                    browser = false
                }
            }
    }

    /** Goes to the search. The airports are loaded once, unless they are [reset]. */
    fun open(reset: Boolean = false) {
        screen = Screen.Search
        committed = false
        if (airports.isNotEmpty() && !reset) return chooseRoute()
        unreachable = false
        runStep("Connecting to Maldivian…") {
            val catalog =
                try {
                    engine.catalog(reset)
                } catch (e: Exception) {
                    if (e is CancellationException && e !is TimeoutCancellationException) throw e
                    // Said on the page: a message over it would also be in the way of buses.
                    if (airports.isNotEmpty()) throw e
                    unreachable = true
                    return@runStep
                }
            keep(catalog)
        }
    }

    /** Reads the airports again behind the search, in case they changed. */
    suspend fun refreshAirports() {
        try {
            keep(engine.catalog(false))
        } catch (e: Exception) {
            if (e is CancellationException && e !is TimeoutCancellationException) throw e
            // Those of the last time still do.
        }
    }

    private fun keep(catalog: JSONObject) {
        use(catalog)
        runCatching { kept.writeText(catalog.toString()) }
    }

    private fun use(catalog: JSONObject) {
        val names = catalog.obj("airports")
        val map = catalog.obj("routes")
        val known = names.keys().asSequence().associateWith { names.getJSONArray(it).optString(0, it) }
        val found =
            map.keys()
                .asSequence()
                .filter { it in known }
                .associateWith { code -> map.str(code).split(",").map { it.trim() }.filter { it in known } }
        if (found.isEmpty()) return
        routes = found
        airports = known
        chooseRoute()
    }

    private fun chooseRoute() {
        if (from !in routes) from = routes.keys.first()
        if (to !in destinations) to = destinations.firstOrNull().orEmpty()
    }

    fun search() = runStep("Searching flights…") { refreshResults() }

    private fun clearBooking() {
        draft = Passenger()
        offers = emptyList()
        committed = false
        ticketConfirmed = false
        paymentSent = false
        paid = false
        bank = null
        card.clear()
        problem = ""
        reference = ""
        accepted = false
        people = emptyList()
        contact = Passenger()
        rememberMe = false
    }

    private suspend fun refreshResults() {
        screen = Screen.Search
        clearBooking()
        val fmt = DateTimeFormatter.ofPattern("dd-MMM-yyyy", Locale.ENGLISH)
        engine.search(
            mapOf(
                "origin" to from,
                "dest" to to,
                "depart" to date.format(fmt),
                "ret" to if (round) end.format(fmt) else "",
                "tidRadio" to if (round) "#tid_sb" else "#tid_ow",
                "nationality" to nationality,
                "adults" to counts[0].toString(),
                "children" to counts[1].toString(),
                "infants" to counts[2].toString(),
            )
        ) { browser = it }
        offers = engine.business.offers()
        screen = Screen.Results
    }

    fun select(fare: Fare) =
        runStep("Checking fare…") {
            try {
                engine.price(fare)
            } catch (_: FareExpired) {
                busy = "Refreshing flights…"
                refreshResults()
                error = "Those results had expired. Please pick your flight again."
                return@runStep
            }
            engine.dropNext()
            selected = fare
            val types = listOf("ADT", "CHD", "INF")
            val labels = listOf("Adult", "Child", "Infant")
            people =
                engine.business
                    .obj("TravellerList")
                    .list("Travellers")
                    .filter { it.str("Id").isNotBlank() }
                    .map {
                        Passenger(
                            it.str("Id"),
                            it.obj("Type").str("code").ifBlank { "ADT" },
                            it.obj("Type").str("singularLabel").ifBlank { "Passenger" },
                        )
                    }
                    .ifEmpty {
                        buildList {
                            counts.forEachIndexed { i, n ->
                                repeat(n) {
                                    add(Passenger((size + 1).toString(), types[i], labels[i]))
                                }
                            }
                        }
                    }
            screen = Screen.Details
        }

    fun save(person: Passenger) {
        store.update(
            Passenger().apply {
                fields.putAll(person.fields)
                for (key in listOf("email", "dial", "mobile")) fields[key] = contact[key]
            }
        )
    }

    fun submit() =
        runStep("Saving details…") {
            val cabin =
                engine.business
                    .obj("ListItineraryView")
                    .list("listItineraryElem")
                    .firstOrNull()
                    ?.str("cabin")
                    .orEmpty()
            val shared =
                mapOf(
                    "TYPE" to "AIR_TRIP_FARE",
                    "FROM_PAX" to "TRUE",
                    "gotoServices" to "on",
                    "gotoApis" to "on",
                    "SKIP_INSURANCE_CALL" to "TRUE",
                )
            val names =
                shared.toMutableMap().apply {
                    put("APIS_CHECK_VIEW", "NATN")
                    put("CONTACT_POINT_EMAIL_1", contact["email"].trim())
                    put("CONTACT_POINT_MOBILE_1_OC", contact["dial"])
                    put("CONTACT_POINT_MOBILE", contact["mobile"])
                    put("NEWS_SUBSCRIPTION", "false")
                }
            val docs =
                shared.toMutableMap().apply {
                    put("FROM_APIS", "TRUE")
                    put("TRAVELLER_NUMBER", people.size.toString())
                }
            people.forEach { it.appendTo(names, docs) }
            engine.step(
                "AddElementsTravellerInformation",
                mapOf("FROM_PAX" to "false", "TYPE" to "AIR_TRIP_FARE", "CABIN" to cabin),
                "ALPI",
                "APIS",
                "DFSR",
                "PURC",
            )
            if (!engine.page.contains("PURC"))
                engine.step("AddElementsAPIS", names, "APIS", "DFSR", "PURC")
            if (!engine.page.contains("PURC"))
                engine.step("AddElementsDynamicCatalogFromAPIS", docs, "DFSR", "PURC")
            reference = engine.payment.str("recLoc")
            screen = Screen.Review
        }

    fun checkout() {
        if (!accepted || committed) return
        runStep("Holding your seats…") {
            if (rememberMe) people.forEach(::save)
            committed = true
            if (!engine.page.contains("PURC"))
                engine.step(
                    "AddDynamicCatalogSelectionToTripPlan",
                    mapOf(
                        "TRANSACTION_ID" to "RequestAdditionalInformation",
                        "CONFIRM_SERVICE_SELECTION" to "TRUE",
                        "ACTION" to "BOOK",
                    ),
                    "PURC",
                )
            reference = engine.payment.str("recLoc").ifBlank { reference }
            busy = "Booking with Maldivian…"
            val client = bankFactory()
            engine.checkout(client) { busy = it }
            if (client.alreadyPaid) finishPayment(client)
            else {
                bank = client
                screen = Screen.Payment
            }
        }
    }

    var bank: Bank? = null
    var paymentSent by mutableStateOf(false)
    var paid by mutableStateOf(false)
        private set

    /** What is typed to pay, and the bank's questions. It is never saved. */
    val card = CardPayment()

    fun pay() {
        val client = bank ?: return
        val details = card.card() ?: return
        if (paymentSent || busy.isNotEmpty()) return
        paymentSent = true
        runStep("Contacting your bank…") {
            try {
                client.pay(details, card)
            } finally {
                // Steps and status codes only, never what was typed.
                Log.i("NiyamiPay", "flight: ${client.trace}")
            }
            finishPayment(client)
        }
    }

    /** Asks the bank how a payment ended. This charges nothing. */
    fun checkPayment() {
        val client = bank ?: return
        runStep("Asking your bank…") {
            when (client.isPaid()) {
                true -> finishPayment(client)
                false -> throw PaymentDeclined("The bank has no payment for this booking. You can try again.")
                null -> error("No answer")
            }
        }
    }

    private suspend fun finishPayment(client: Bank) {
        paid = true
        card.clear()
        busy = "Your payment went through. Waiting for Maldivian to confirm your booking…"
        ticketConfirmed =
            try {
                engine.confirm(client)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                false
            }
        bank = null
        reference =
            engine.payment.str("recLoc").ifBlank {
                reference.ifBlank { client.transactionReference }
            }
        // Failing to keep it must not look like a failed payment.
        runCatching {
            tickets.add(
                FlightTicket(
                    from,
                    to,
                    airports[from].orEmpty(),
                    airports[to].orEmpty(),
                    "Maldivian",
                    reference,
                    date,
                    selected.price,
                    ticketConfirmed,
                )
            )
        }
        screen = Screen.Confirmed
    }
}
