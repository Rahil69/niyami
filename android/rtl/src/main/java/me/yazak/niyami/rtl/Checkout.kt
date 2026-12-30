package me.yazak.niyami.rtl

import android.util.Log
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.SavedStateHandle
import kotlin.math.abs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import me.yazak.niyami.engine.BmlCardPayClient
import me.yazak.niyami.engine.BmlCardPayClient.PageResult
import me.yazak.niyami.engine.BmlCardPayClient.PayResult
import me.yazak.niyami.pay.CardPayment
import me.yazak.niyami.rtl.domain.paymentResult

/** The bank can take a moment to record a payment. */
private const val ASK_TIMES = 4
private const val ASK_EVERY = 3_000L

/** What stops a payment for now. The bank's own words come as [Said]. */
sealed interface PayProblem {
    data class Said(val words: String) : PayProblem

    /** The connection failed before the card was used. */
    data object NotSent : PayProblem

    /** The bank asks for something else than was agreed to. */
    data class OtherAmount(val amount: String) : PayProblem

    /** The card was used, and the bank hasn't said how it ended. [why] is what went wrong. */
    data class Unsure(val why: String) : PayProblem

    /** The bank was asked again, and has no payment. */
    data class NotPaid(val why: String) : PayProblem
}

/**
 * Pays an order, natively through Bank of Maldives as flights are. The web page is only for
 * an order that is paid some other way, or when the bank refuses the app.
 *
 * The address is kept, as Android can close the app while a bank's code is looked up in
 * another. What was typed is not.
 */
@Stable
class Checkout(private val state: SavedStateHandle, private val makeBank: () -> BmlCardPayClient, private val onPaid: () -> Unit = {}) {
    enum class Step { OPENING, CARD, FAILED, WEB }

    /** The payment page of the order being paid. */
    var url by mutableStateOf(state.get<String>("payment")); private set

    /** Whether the payment went through, or null until it ends. */
    var paid by mutableStateOf(state.get<Boolean>("paid")); private set

    /** Paid, but RTL hasn't confirmed that it knows. */
    var untold by mutableStateOf(state["untold"] ?: false); private set

    var step by mutableStateOf(Step.OPENING); private set
    var page: BmlCardPayClient.PayPage? by mutableStateOf(null); private set
    var problem: PayProblem? by mutableStateOf(null); private set

    /** The bank is being talked to about the money, so leaving has to wait. */
    var busy by mutableStateOf(false); private set
    val card = CardPayment()

    private var bank = makeBank()
    private var job: Job? = null

    // Not the screen's: closing the app must not stop a payment before RTL hears of it.
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    init {
        if (paid == null) start()
    }

    /** What the typed card pays as soon as the bank asks for it. Forgotten when the app is closed. */
    private var agreed: Double? = null

    /** Opens the payment. With an [amount] that was agreed to, the card that was typed pays it right away. */
    fun open(url: String, amount: Double? = null) {
        agreed = amount
        keep(url)
        state["web"] = false
        start()
    }

    private fun keep(url: String?, paid: Boolean? = null, untold: Boolean = false) {
        this.url = url
        this.paid = paid
        this.untold = untold
        state["payment"] = url
        state["paid"] = paid
        state["untold"] = untold
    }

    private fun start() {
        val url = url ?: return
        val id = BmlCardPayClient.transactionAt(url)
        page = null
        problem = null
        if (id == null || state["web"] ?: false) {
            step = Step.WEB
            return
        }
        step = Step.OPENING
        job?.cancel()
        job = scope.launch {
            bank = makeBank()
            when (val result = bank.fetchPayPage(id)) {
                is PageResult.Ready -> when {
                    result.page.isPaid -> finish(id)
                    result.page.supportsCard -> {
                        page = result.page
                        step = Step.CARD
                        payAgreed(result.page)
                    }
                    else -> payOnWeb()
                }
                PageResult.Blocked -> payOnWeb()
                is PageResult.Error -> step = Step.FAILED
            }
        }
    }

    private fun payAgreed(page: BmlCardPayClient.PayPage) {
        val amount = agreed ?: return
        agreed = null
        if (!card.isValid) return
        // Never charges a figure that was not on the button.
        if (page.currency == "MVR" && abs(page.amount - amount) < .005) pay() else problem = PayProblem.OtherAmount(page.amountText)
    }

    fun retry() = start()

    /** Shows the page itself, which has the bank's other ways to pay. */
    fun payOnWeb() {
        state["web"] = true
        card.clear()
        problem = null
        step = Step.WEB
    }

    /** RTL's page went on to the bank. True if the app takes over from here. */
    fun reachedBank(address: String): Boolean {
        if (step != Step.WEB || state["web"] ?: false || BmlCardPayClient.transactionAt(address) == null) return false
        keep(address)
        start()
        return true
    }

    /** Pays, or first finds out how the last try ended if that isn't known. */
    fun pay() {
        val id = page?.transactionId ?: return
        if (busy) return
        val unsure = problem as? PayProblem.Unsure
        val details = card.card()
        if (unsure == null && details == null) return
        busy = true
        problem = null
        job = scope.launch {
            try {
                // Never sends a card for something that is paid, and renews the bank's session.
                val now = bank.fetchPayPage(id)
                when {
                    now !is PageResult.Ready -> problem = unsure ?: PayProblem.NotSent
                    now.page.isPaid -> finish(id)
                    unsure != null -> problem = PayProblem.NotPaid(unsure.why)
                    details != null -> {
                        page = now.page
                        send(now.page, details)
                    }
                }
            } finally {
                busy = false
            }
        }
    }

    private suspend fun send(page: BmlCardPayClient.PayPage, details: BmlCardPayClient.Card) {
        val result = bank.pay(page, details, card)
        // Steps and status codes only, never what was typed.
        Log.i("NiyamiPay", "${result.javaClass.simpleName}: ${bank.trace}")
        problem = when (result) {
            is PayResult.Success -> return ended(result.returnedTo)
            is PayResult.Failure -> {
                if (!result.unknown) PayProblem.Said(result.message) else ask(page.transactionId, result.message) ?: return
            }
            PayResult.CloudflareBlocked -> PayProblem.Said(BmlCardPayClient.BLOCKED_MESSAGE)
            PayResult.Cancelled -> null
        }
    }

    /** Asks the bank after a lost reply. Null if it was paid after all. */
    private suspend fun ask(id: String, why: String): PayProblem? {
        repeat(ASK_TIMES) { time ->
            if (time > 0) delay(ASK_EVERY)
            val now = bank.fetchPayPage(id)
            if (now is PageResult.Ready && now.page.isPaid) {
                finish(id)
                return null
            }
        }
        return PayProblem.Unsure(why)
    }

    private suspend fun finish(id: String) {
        // Kept first, so that closing the app meanwhile can't lose it.
        ended(returnedTo = null)
        busy = true
        try {
            ended(bank.returnToMerchant(id))
        } finally {
            busy = false
        }
    }

    private fun ended(returnedTo: String?) {
        card.clear()
        keep(url, paid = true, untold = returnedTo?.let(::paymentResult) != true)
        onPaid()
    }

    /** Tells RTL again that it was paid. This charges nothing. */
    fun tellAgain() {
        val id = url?.let(BmlCardPayClient::transactionAt) ?: return
        if (busy) return
        job = scope.launch { finish(id) }
    }

    /** The web page returned to RTL's site. It can report the same end more than once. */
    fun webEnded(paid: Boolean) {
        if (url == null || this.paid != null) return
        keep(url, paid)
        if (paid) onPaid()
    }

    /** False if the bank is still being talked to. */
    fun close(): Boolean {
        if (busy) return false
        job?.cancel()
        card.clear()
        page = null
        problem = null
        state["web"] = false
        keep(null, null)
        return true
    }

    /** The app is closing. Nobody is left to answer the bank's questions. */
    fun abandon() {
        if (busy) card.abandon() else job?.cancel()
    }
}
