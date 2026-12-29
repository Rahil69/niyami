package me.yazak.niyami.pay

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CompletableDeferred
import me.yazak.niyami.engine.BmlCardPayClient
import me.yazak.niyami.engine.BmlThreeDSDelegate
import me.yazak.niyami.engine.CheckEnd
import me.yazak.niyami.engine.CheckPage

/** What is typed to pay by card, and the bank's questions. It lives in memory only, and is never saved. */
@Stable
class CardPayment : BmlThreeDSDelegate {
    private var numberDigits by mutableStateOf("")
    private var expiryDigits by mutableStateOf("")
    private var cvvDigits by mutableStateOf("")

    // These keep digits only, whatever is typed or pasted.
    var number
        get() = numberDigits
        set(typed) { numberDigits = cardNumberDigits(typed) }

    /** MMYY */
    var expiry
        get() = expiryDigits
        set(typed) { expiryDigits = expiryDigits(typed) }
    var cvv
        get() = cvvDigits
        set(typed) { cvvDigits = cvvDigits(typed) }
    var name by mutableStateOf("")

    /** Non-null asks where the bank should send the code. */
    var channels: List<BmlCardPayClient.Channel>? by mutableStateOf(null); private set

    /** Asks for the code. */
    var askingCode by mutableStateOf(false); private set
    var codeRejected by mutableStateOf(false); private set
    var code by mutableStateOf("")

    /** The bank's words about the code, when it has some. */
    var codeHint: String? by mutableStateOf(null); private set

    /** The bank's check, while it runs in a browser. */
    var check: BankCheck? by mutableStateOf(null); private set

    private var channelReply: CompletableDeferred<String?>? = null
    private var codeReply: CompletableDeferred<String?>? = null

    /** The card, once it is typed in full. */
    fun card(): BmlCardPayClient.Card? {
        val pan = number
        val date = expiry
        val security = cvv
        val holder = name.trim()
        if (pan.length < 12 || date.length != 4 || security.length < 3 || holder.isEmpty()) return null
        if (date.take(2).toInt() !in 1..12) return null
        return BmlCardPayClient.Card(pan, date.take(2), date.drop(2), security, holder)
    }

    val isValid get() = card() != null

    fun clear() {
        number = ""
        expiry = ""
        cvv = ""
        name = ""
        code = ""
    }

    override suspend fun chooseChannel(options: List<BmlCardPayClient.Channel>): String? {
        val reply = CompletableDeferred<String?>()
        channelReply = reply
        channels = options
        return reply.await()
    }

    /** Null cancels the payment. */
    fun submitChannel(value: String?) {
        channels = null
        channelReply?.complete(value)
    }

    override suspend fun enterOtp(retry: Boolean): String? = enterOtp(retry, hint = null)

    internal suspend fun enterOtp(retry: Boolean, hint: String?): String? {
        codeHint = hint
        val reply = CompletableDeferred<String?>()
        codeReply = reply
        codeRejected = retry
        code = ""
        askingCode = true
        return reply.await()
    }

    /** Null cancels the payment. */
    fun submitCode(value: String?) {
        askingCode = false
        codeReply?.complete(value)
    }

    override suspend fun finishCheck(page: CheckPage): CheckEnd {
        val running = BankCheck(page, this)
        check = running
        return try {
            running.await()
        } finally {
            check = null
        }
    }

    /** Cancels the payment if the bank is waiting for an answer that can no longer come. */
    fun abandon() {
        submitChannel(null)
        submitCode(null)
        check?.cancel()
    }
}
