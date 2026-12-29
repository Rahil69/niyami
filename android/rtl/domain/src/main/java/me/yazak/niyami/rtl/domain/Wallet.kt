package me.yazak.niyami.rtl.domain

import java.io.File
import java.util.Locale
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.Serializable

/** What RTL returns for an order: its number for the booking, and the page where it is paid. */
data class PlacedOrder(val id: String, val url: String, val ticket: BoughtTicket)

/** One code to show on board, with what RTL printed beside it. Times are in milliseconds since 1970. */
@Serializable
data class Pass(
    val number: String?,
    /** The picture of the QR code, as a PNG in Base64. */
    val code: String,
    val type: String? = null,
    val trips: String? = null,
    val from: Long? = null,
    val until: Long? = null,
    val routes: List<String> = emptyList(),
    val price: String? = null,
    val terms: List<String> = emptyList(),
)

/** A purchase, and the codes that RTL gave for it. */
@Serializable
data class BoughtTicket(
    /** RTL's number for the booking. */
    val id: String,
    val service: Service,
    val number: String = "",
    val color: String = "",
    val title: String? = null,
    val detail: String? = null,
    /** Where a ferry goes. Bus tickets are for a route, or several. */
    val from: String? = null,
    val to: String? = null,
    val price: String? = null,
    val boughtAt: Long,
    val paid: Boolean = false,
    val passes: List<Pass> = emptyList(),
) {
    val until get() = passes.mapNotNull { it.until }.maxOrNull()

    /** RTL doesn't say whether a ticket was used, only until when it can be. */
    fun expired(now: Long) = until?.let { it < now } ?: false
}

/** Tickets bought in the app, kept on this phone only, so that they open without a connection. */
interface Wallet {
    /** The newest first, with orders that were never paid. */
    val tickets: StateFlow<List<BoughtTicket>>

    /** The bookings whose ticket is being fetched from RTL. */
    val fetching: StateFlow<Set<String>>

    /** Kept before paying, so that closing the app during a payment can't lose it. */
    fun ordered(ticket: BoughtTicket)

    /** Marks it as paid, and fetches the ticket. */
    fun paid(id: String)

    fun fetch(id: String)

    fun remove(id: String)

    /** RTL's own document, once it was fetched. */
    fun document(id: String): File?
}

fun mvr(amount: Double) = "MVR %,.2f".format(Locale.UK, amount)
