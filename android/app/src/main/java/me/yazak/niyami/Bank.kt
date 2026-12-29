package me.yazak.niyami

import kotlinx.coroutines.delay
import me.yazak.niyami.engine.BmlCardPayClient
import me.yazak.niyami.engine.BmlCardPayClient.PageResult
import me.yazak.niyami.engine.BmlCardPayClient.PayResult
import me.yazak.niyami.engine.BmlThreeDSDelegate
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient

private const val origin = "https://${BmlCardPayClient.BML_HOST}"

internal fun transactionId(url: HttpUrl): String? =
    BmlCardPayClient.transactionAt(url.toString()).takeIf { url.port == 443 }

/** Nothing was charged, so the card can be tried again. */
class PaymentDeclined(message: String) : Exception(message)

class PaymentUnavailable(message: String) : Exception(message)

/** Pays a booking by card, with the same code that pays for RTL's tickets. */
class Bank(builder: OkHttpClient.Builder = OkHttpClient.Builder(), private val askEvery: Long = 3_000) {
    // The airline's page goes back to it, in the browser that holds the booking.
    private val client = BmlCardPayClient(builder = builder, tellsMerchant = false)
    private lateinit var page: BmlCardPayClient.PayPage

    val alreadyPaid
        get() = page.isPaid

    val merchant
        get() = page.merchantName.ifBlank { "Maldivian" }

    val total
        get() = page.amountText

    val transactionReference
        get() = page.transactionId

    val returnUrl
        get() = "$origin/${page.transactionId}?wait=1"

    val payerCookie
        get() =
            page.payerSession?.let {
                "pp_payer_session=$it; Path=/${page.transactionId}; Secure; HttpOnly"
            }

    /** How far the last payment got, without any card details. */
    val trace
        get() = client.trace

    /** Opens the payment. This charges nothing, so it is tried again if the connection fails. */
    suspend fun loadAt(url: HttpUrl) {
        val id = checkNotNull(transactionId(url))
        repeat(3) { time ->
            if (time > 0) delay(askEvery)
            when (val result = client.fetchPayPage(id)) {
                is PageResult.Ready -> {
                    page = result.page
                    if (!page.isPaid && (!page.supportsCard || page.payerSession == null))
                        throw PaymentUnavailable(
                            "This booking can't be paid by card in the app. Pay for it on Maldivian’s website."
                        )
                    return
                }
                PageResult.Blocked ->
                    throw PaymentUnavailable(
                        "Bank of Maldives blocked the app's connection. Pay for the booking on Maldivian’s website."
                    )
                is PageResult.Error -> Unit
            }
        }
        throw PaymentUnavailable(
            "The bank's payment page didn't open. Pay for the booking on Maldivian’s website."
        )
    }

    /** Whether the bank has the payment, or null if it can't be asked. */
    suspend fun isPaid(): Boolean? = (client.fetchPayPage(page.transactionId) as? PageResult.Ready)?.page?.isPaid

    /** Returns once it is paid. Anything but [PaymentDeclined] means that it isn't known. */
    suspend fun pay(card: BmlCardPayClient.Card, questions: BmlThreeDSDelegate) {
        // Never sends a card for something that is paid, and renews the bank's session.
        val now =
            client.fetchPayPage(page.transactionId) as? PageResult.Ready
                ?: throw PaymentDeclined("Couldn't reach the bank. Your card wasn't charged. Try again.")
        page = now.page
        if (page.isPaid) return
        when (val result = client.pay(page, card, questions)) {
            is PayResult.Success -> return
            PayResult.Cancelled -> throw PaymentDeclined("Payment cancelled. Your card wasn't charged.")
            PayResult.CloudflareBlocked ->
                throw PaymentDeclined("The bank blocked the app's connection. Your card wasn't charged.")
            is PayResult.Failure -> {
                if (!result.unknown) throw PaymentDeclined(result.message)
                // The bank can take a moment to record a payment.
                repeat(4) { time ->
                    if (time > 0) delay(askEvery)
                    if (isPaid() == true) return
                }
                error("Unknown payment status.")
            }
        }
    }
}
