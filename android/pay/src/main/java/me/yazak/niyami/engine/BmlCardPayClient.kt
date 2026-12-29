package me.yazak.niyami.engine

import kotlinx.coroutines.delay
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyFactory
import java.security.PublicKey
import java.security.spec.MGF1ParameterSpec
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import java.util.TimeZone
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

/** The interactive parts of 3-D Secure. Returning null from either cancels the payment. */
interface BmlThreeDSDelegate {
    /** Which channel should the bank send the code to? Returns its [BmlCardPayClient.Channel.value]. */
    suspend fun chooseChannel(options: List<BmlCardPayClient.Channel>): String?

    /** The one-time code. [retry] is true after one was rejected or expired. */
    suspend fun enterOtp(retry: Boolean): String?

    /** Finishes the check in a browser, for a page that can't be answered from its forms alone. */
    suspend fun finishCheck(page: CheckPage): CheckEnd = CheckEnd.UNAVAILABLE
}

/** The page the card's bank answered with, for a browser to go on from. */
class CheckPage(
    val url: String,
    val html: String,
    val cookies: List<Cookie>,
    val userAgent: String,
    /** Whether an address is where the check ends, back at the merchant's bank. */
    val isEnd: (String) -> Boolean,
    /** Adds to the steps kept to explain a failure. */
    val note: (String) -> Unit,
)

enum class CheckEnd {
    /** Back at the merchant's bank, which knows the result. */
    DONE,

    /** Stopped before the result was passed on. */
    CANCELLED,

    /** Stopped after that. */
    UNCLEAR,
    UNAVAILABLE,
}

/**
 * Pays a BML Merchant Services card-only link natively, replaying the requests its own card
 * form and the issuer's 3-D Secure page make in a browser.
 *
 * One instance per payment, because it keeps the bank's session cookies. Card data is never
 * logged, and is RSA-encrypted before it leaves the device.
 */
class BmlCardPayClient(
    private val apiBase: String = "https://api.merchants.bankofmaldives.com.mv",
    private val pageOrigin: String = "https://$BML_HOST",
    private val pollMs: Long = 5_000,
    builder: OkHttpClient.Builder = OkHttpClient.Builder(),
    /** False when something else takes the paid transaction back to the merchant. */
    private val tellsMerchant: Boolean = true,
) {
    class Card(
        val pan: String,
        val expiryMonth: String,
        val expiryYear: String,
        val cvv: String,
        val holderName: String,
    )

    /** What the payment page says about the transaction. */
    data class PayPage(
        val transactionId: String,
        val merchantName: String,
        /** In major units. */
        val amount: Double,
        val currency: String,
        val state: String,
        val supportsCard: Boolean,
        val pomeloKey: String?,
        val payerSession: String?,
    ) {
        val isPaid get() = state == "CONFIRMED"
        val amountText get() = "%s %,.2f".format(currency, amount)
    }

    data class Channel(val value: String, val label: String)

    sealed interface PayResult {
        /** Paid. [returnedTo] is the merchant's page it ended on, or null if the merchant couldn't be told. */
        data class Success(val returnedTo: String?) : PayResult

        /** Not paid, unless [unknown]: then the card was sent, and the bank's answer never came. */
        data class Failure(val message: String, val unknown: Boolean = false) : PayResult
        data object CloudflareBlocked : PayResult
        data object Cancelled : PayResult
    }

    sealed interface PageResult {
        data class Ready(val page: PayPage) : PageResult
        data object Blocked : PageResult
        data class Error(val message: String) : PageResult
    }

    private class BlockedException : Exception()
    private open class PayException(message: String) : Exception(message)

    /** The bank answered, and turned the request down. */
    private class RefusedException(message: String) : PayException(message)

    private val steps = mutableListOf<String>()

    /** How far the last payment got, to explain a failure. Never holds card, session or transaction details. */
    val trace get() = synchronized(steps) { steps.joinToString(" > ") }

    private fun note(step: String) = synchronized(steps) { steps += step }

    private val cookies = MemoryCookieJar()
    private val client = builder
        .cookieJar(cookies)
        .connectTimeout(30, TimeUnit.SECONDS)
        .readTimeout(45, TimeUnit.SECONDS)
        // A payment request must never be sent twice behind our back.
        .retryOnConnectionFailure(false)
        .build()

    /** Load the payment page, to show the amount before asking for a card. */
    suspend fun fetchPayPage(transactionId: String): PageResult = try {
        PageResult.Ready(loadPayPage(transactionId))
    } catch (_: BlockedException) {
        PageResult.Blocked
    } catch (e: PayException) {
        PageResult.Error(e.message.orEmpty())
    } catch (e: IOException) {
        PageResult.Error(e.message ?: "No connection")
    }

    /** Run the whole card payment, asking [delegate] for the 3-D Secure steps. */
    suspend fun pay(page: PayPage, card: Card, delegate: BmlThreeDSDelegate): PayResult {
        mayCharge = false
        synchronized(steps) { steps.clear() }
        return try {
            runPayment(page, card, delegate)
        } catch (_: BlockedException) {
            if (mayCharge) PayResult.Failure(BLOCKED_MESSAGE, unknown = true) else PayResult.CloudflareBlocked
        } catch (e: PayException) {
            PayResult.Failure(e.message.orEmpty(), unknown = mayCharge)
        } catch (e: IOException) {
            note(e.javaClass.simpleName)
            PayResult.Failure("The connection to the bank was lost", unknown = mayCharge)
        }
    }

    /**
     * True while the bank could be charging the card, when a lost reply proves nothing. It
     * can't be between asking for 3-D Secure and getting its answer.
     */
    private var mayCharge = false

    // region Payment steps

    private suspend fun runPayment(page: PayPage, card: Card, delegate: BmlThreeDSDelegate): PayResult {
        val key = page.pomeloKey ?: throw PayException("This merchant doesn't accept card payments")
        val payerSession = page.payerSession ?: throw PayException("Couldn't start the payment session")
        val id = page.transactionId
        rememberPayerSession(id, payerSession)

        // Announce the browser, and count the declines that pre-date this attempt so a
        // new one (insufficient funds, say, which never surfaces in a poll) is ours.
        val browserId = "${id}_${System.currentTimeMillis()}"
        val priorErrors = attempt { paymentErrors(id, browserId, payerSession) }?.size

        // 1. The key to encrypt the card with.
        val keyInfo = getJson("$apiBase/public-client/credentials/$id", key)["publicKey"]
        val publicKeyId = keyInfo["publicKeyId"].text
        val publicKey = keyInfo["publicKeyPem"].string?.let(::rsaPublicKey)
        if (publicKeyId == null || publicKey == null) throw PayException("Couldn't start card authentication")

        // 2. Swap the card for a token.
        val bin = postJson(
            "$apiBase/public-client/bin-lookup/$id", key, withOrigin = true,
            json(
                "encryptedCardNumber" to encrypt(publicKey, card.pan),
                "encryptedCardSecurityCode" to encrypt(publicKey, card.cvv),
                "encryptedCardExpiry" to encrypt(publicKey, card.expiryYear + card.expiryMonth),
                "cardHolderName" to card.holderName,
                "encryptedCardExpiryMonth" to card.expiryMonth, // sent clear despite the name
                "encryptedCardExpiryYear" to card.expiryYear,
                "encSerialId" to publicKeyId,
                "payerSession" to payerSession,
            ),
        )
        val tokenId = bin["tokenId"].string
        if (tokenId.isNullOrEmpty()) throw PayException("Card was not accepted")

        note("card accepted")

        // 3. Rate options → poll while waiting → the 3-D Secure URL.
        val cardFields = json(
            "payerSession" to payerSession,
            "transactionId" to id,
            "tokenId" to tokenId,
            "cardName" to card.holderName,
        ) + BIN_FIELDS.mapNotNull { (from, to) ->
            bin[from]?.takeUnless { it.isNull }?.let { to to it }
        } + browserInfo()

        mayCharge = true
        var action = start(key, cardFields + json("action" to "RATE_OPTIONS"))
        if (action["action"].string !in RESOLVED_ACTIONS && action["3dsUrl"].string.isNullOrEmpty()) {
            action = start(key, cardFields + json("action" to "THREEDS"))
        }

        var polls = 0
        while (action["3dsUrl"].string.isNullOrEmpty()) {
            verdict(action, id)?.let { return it }
            declined(id, browserId, payerSession, priorErrors)?.let { return it }
            if (polls++ == MAX_POLLS) return PayResult.Failure("Timed out waiting for the bank", unknown = true)
            delay(pollMs)
            action = poll(key, id, payerSession)
        }
        verdict(action, id)?.let { return it }

        // 4. The 3-D Secure challenge.
        mayCharge = false
        runThreeDS(action["3dsUrl"].string.orEmpty(), delegate)?.let { return it }

        // 5. Wait for the verdict to reach BML.
        repeat(MAX_POLLS * 2) {
            verdict(poll(key, id, payerSession), id)?.let { return it }
            declined(id, browserId, payerSession, priorErrors)?.let { return it }
            delay(pollMs / 2)
        }
        return PayResult.Failure("Payment status unknown — check with the merchant before retrying", unknown = true)
    }

    /** Asks for the payment. A refused request (HTTP 4xx) charges nothing. */
    private suspend fun start(key: String, body: Map<String, JsonElement>): JsonElement = try {
        nextAction(key, body)
    } catch (e: RefusedException) {
        mayCharge = false
        throw PayException(e.message.orEmpty())
    }

    /** A decline that no poll reports, only the transaction's history. */
    private suspend fun declined(id: String, browserId: String, payerSession: String, prior: Int?): PayResult? {
        val errors = attempt { paymentErrors(id, browserId, payerSession) }.orEmpty()
        if (prior == null || errors.size <= prior) return null
        note("declined")
        return PayResult.Failure(errors.last().ifEmpty { DECLINED })
    }

    private suspend fun verdict(action: JsonElement?, id: String): PayResult? = when (action["action"].string) {
        "TRANSACTION_CONFIRMED" -> PayResult.Success(if (tellsMerchant) returnToMerchant(id) else null)
        "TRANSACTION_FAILED" -> PayResult.Failure(DECLINED)
        else -> null
    }

    // endregion

    // region 3-D Secure

    /** Drive the issuer's challenge. Null means carry on; anything else ends the payment. */
    private suspend fun runThreeDS(threeDsUrl: String, delegate: BmlThreeDSDelegate): PayResult? {
        // An auto-submitting form posts to the issuer's page. That page's own forms carry
        // no action, because its script posts back to the same URL, so it is their default.
        val opening = load(htmlGet(threeDsUrl), "3ds page")
        val start = AcsForm.parse(opening.body, opening.url.toString())
            ?: throw PayException("Couldn't start card authentication")
        var page = load(htmlPost(start), "card's bank")
        val acsUrl = start.action
        fun form() = AcsForm.parse(page.body, acsUrl)

        form()?.takeIf { "destValue" in it.fields }?.let { picker ->
            val options = AcsForm.channels(page.body)
            val chosen = if (options.size <= 1) {
                options.firstOrNull()?.value ?: "mobile"
            } else {
                delegate.chooseChannel(options) ?: return PayResult.Cancelled
            }
            val answer = picker.with(
                "destValue" to chosen,
                "selectChannel" to chosen,
                "authMethod" to "OOB",
                "otpDest" to "",
                "formReqType" to "SUBMIT",
            )
            page = load(htmlPost(answer), "code requested")
        }

        // A wrong or expired code shows the code page again; allow one retry.
        for (retry in listOf(false, true)) {
            val form = form()?.takeIf { "otpValue" in it.fields } ?: break
            val code = delegate.enterOtp(retry) ?: return PayResult.Cancelled
            page = load(htmlPost(form.with("otpValue" to code, "formReqType" to "SUBMIT")), "code sent")
        }
        if ("otpValue" in form()?.fields.orEmpty()) {
            return PayResult.Failure("The bank rejected the code. Check it and try again.")
        }

        // The issuer posts its result to the gateway, which posts it on to BML.
        for (hop in 0 until 3) {
            val next = form()?.takeIf { "cres" in it.fields || "order.id" in it.fields }
            if (next == null) {
                // Nothing was approved, so waiting for the bank's verdict would be pointless.
                if (hop == 0) return finishInBrowser(page, delegate)
                break
            }
            mayCharge = true
            page = load(htmlPost(next), "result passed on")
        }
        return null
    }

    private suspend fun finishInBrowser(page: HttpReply, delegate: BmlThreeDSDelegate): PayResult? {
        note("unknown page [${AcsForm.outline(page.body)}]")
        val url = page.url.toString()
        val end = delegate.finishCheck(
            CheckPage(url, page.body, cookies.all(), BROWSER_UA, isEnd = ::isCheckEnd, note = ::note),
        )
        note("browser $end")
        mayCharge = end == CheckEnd.DONE || end == CheckEnd.UNCLEAR
        return when (end) {
            CheckEnd.DONE -> null
            CheckEnd.CANCELLED -> PayResult.Cancelled
            CheckEnd.UNCLEAR -> PayResult.Failure("The bank's check was closed early", unknown = true)
            CheckEnd.UNAVAILABLE -> throw PayException("This card's bank asks for a check that the app can't show")
        }
    }

    /** The notification of the result, or the payment page that the bank goes back to after it. */
    private fun isCheckEnd(address: String): Boolean {
        val url = address.toHttpUrlOrNull() ?: return false
        return when (url.host) {
            apiBase.toHttpUrl().host -> "mpgsNotification" in url.pathSegments
            else -> false
        } || url.host == pageOrigin.toHttpUrl().host && transactionId.matches(url.pathSegments.first())
    }

    // endregion

    // region Return to the merchant

    /**
     * Follow the paid transaction back to the merchant, which is how it learns it was paid.
     * Returns the page it ended on, or null if it didn't get there. It charges nothing, so
     * it can be done again.
     */
    suspend fun returnToMerchant(id: String): String? {
        repeat(RETURN_ATTEMPTS) { attempt ->
            if (attempt > 0) delay(2_000)
            attempt { followReturn(id) }?.let { return it }
        }
        return null
    }

    private suspend fun followReturn(id: String): String? {
        var request = htmlGet("$pageOrigin/$id?wait=1")
        for (hop in 0..MAX_AUTO_SUBMITS) {
            val reply = client.send(request)
            if (!reply.isSuccessful) return null
            val address = reply.url.toString()
            if (hop == MAX_AUTO_SUBMITS || !autoSubmit.containsMatchIn(reply.body)) return address
            val form = AcsForm.parse(reply.body, address) ?: return address
            request = htmlPost(form)
        }
        return null
    }

    // endregion

    // region Payment page

    private suspend fun loadPayPage(id: String): PayPage {
        val reply = client.send(htmlGet("$pageOrigin/$id/paynow"))
        if (reply.status in BLOCKED) throw BlockedException()
        if (!reply.isSuccessful) throw PayException("Payment page failed (HTTP ${reply.status})")
        return parsePayPage(id, reply.body, cookies.value(PAYER_SESSION_COOKIE))
    }

    private fun rememberPayerSession(id: String, session: String) {
        val origin = pageOrigin.toHttpUrl()
        val cookie = Cookie.Builder().name(PAYER_SESSION_COOKIE).value(session)
            .hostOnlyDomain(origin.host).path("/$id")
        if (origin.isHttps) cookie.secure()
        cookies.put(cookie.build())
    }

    /** The transaction's decline messages, oldest first. */
    private suspend fun paymentErrors(id: String, browserId: String, payerSession: String): List<String> {
        val request = request("$apiBase/transactions/$id")
            .header("Accept", "*/*")
            .header("Origin", pageOrigin)
            .header("Referer", "$pageOrigin/")
            .header("X-Payer-Session", payerSession)
            .patch(jsonBody(json("activeBrowserId" to browserId)))
            .build()
        val reply = client.send(request)
        val transaction = parseJson(reply.body).takeIf { reply.isSuccessful && it.obj != null }
            ?: throw PayException("Transaction lookup failed (HTTP ${reply.status})")
        return transaction["paymentErrorHistory"].array.orEmpty().map { error ->
            error["customerVisibleDescription"].string?.ifEmpty { null } ?: error["reason"].string.orEmpty()
        }
    }

    // endregion

    // region HTTP

    private suspend fun nextAction(key: String, body: Map<String, JsonElement>) =
        postJson("$apiBase/public-client/transactions/next-action", key, withOrigin = false, body)
            .also { note("bank says ${it["action"].string?.take(24)}") }

    /** Only asks, so a lost or refused one is no reason to give up on the payment. */
    private suspend fun poll(key: String, id: String, payerSession: String): JsonElement =
        attempt { nextAction(key, json("payerSession" to payerSession, "action" to "POLL", "transactionId" to id)) }
            ?: JsonObject(emptyMap()).also { note("no reply") }

    private suspend fun getJson(url: String, auth: String): JsonElement = sendForJson(
        request(url).header("Authorization", auth).header("Accept", "application/json").build(),
    )

    private suspend fun postJson(
        url: String, auth: String, withOrigin: Boolean, body: Map<String, JsonElement>,
    ): JsonElement {
        val request = request(url).header("Authorization", auth).header("Accept", "*/*").post(jsonBody(body))
        if (withOrigin) request.header("Origin", pageOrigin)
        return sendForJson(request.build())
    }

    private suspend fun sendForJson(request: Request): JsonElement {
        val reply = client.send(request)
        if (reply.status in BLOCKED) throw BlockedException()
        if (reply.status in 400..499) {
            note("HTTP ${reply.status}")
            val reason = parseJson(reply.body)["message"].string?.takeIf { it.length in 1..160 }
            throw RefusedException(reason ?: "The bank refused the request (HTTP ${reply.status})")
        }
        if (!reply.isSuccessful) {
            note("HTTP ${reply.status}")
            throw PayException("The bank had a problem (HTTP ${reply.status})")
        }
        if (reply.body.isEmpty()) return JsonObject(emptyMap())
        return parseJson(reply.body) as? JsonObject ?: throw PayException("Unexpected response from the bank")
    }

    private suspend fun load(request: Request, step: String): HttpReply {
        val reply = client.send(request)
        note("$step ${reply.status}")
        if (reply.status in BLOCKED) throw BlockedException()
        if (!reply.isSuccessful) throw PayException("The card's bank had a problem (HTTP ${reply.status})")
        return reply
    }

    private fun htmlGet(url: String): Request =
        request(url).header("Accept", HTML_ACCEPT).header("Accept-Language", "en-US,en;q=0.9").build()

    private fun htmlPost(form: AcsForm): Request =
        request(form.action).header("Accept", HTML_ACCEPT).post(formBody(form.fields)).build()

    private fun request(url: String): Request.Builder {
        val target = url.toHttpUrlOrNull() ?: throw PayException("Bad payment URL")
        // These hosts refuse a user agent that isn't a browser's.
        return Request.Builder().url(target).header("User-Agent", BROWSER_UA)
    }

    private fun jsonBody(body: Map<String, JsonElement>) =
        JsonObject(body).toString().toByteArray().toRequestBody("application/json".toMediaType())

    private fun json(vararg fields: Pair<String, String>): Map<String, JsonElement> =
        fields.associate { (name, value) -> name to JsonPrimitive(value) }

    private fun browserInfo(): Map<String, JsonElement> = mapOf(
        "javaEnabled" to JsonPrimitive(false),
        "javascriptEnabled" to JsonPrimitive(true),
        "language" to JsonPrimitive("en-US"),
        "colorDepth" to JsonPrimitive(24),
        "screenHeight" to JsonPrimitive(1850),
        "screenWidth" to JsonPrimitive(1080),
        "tz" to JsonPrimitive(-TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 60_000),
        "userAgent" to JsonPrimitive("Mozilla/5.0 (Android 14; Mobile)"),
    )

    // endregion

    companion object {
        const val BML_HOST = "transaction.merchants.bankofmaldives.com.mv"

        private const val PAYER_SESSION_COOKIE = "pp_payer_session"
        private const val BROWSER_UA = "Mozilla/5.0 (Android 14; Mobile; rv:150.0) Gecko/150.0 Firefox/150.0"
        private const val DECLINED = "The bank declined the payment"
        const val BLOCKED_MESSAGE = "The bank blocked the app's connection"
        private const val MAX_POLLS = 10
        private const val RETURN_ATTEMPTS = 3
        private const val MAX_AUTO_SUBMITS = 2
        private val BLOCKED = setOf(403, 503)
        private val RESOLVED_ACTIONS = setOf("WAIT", "POLL", "TRANSACTION_CONFIRMED", "TRANSACTION_FAILED")

        /** What the card lookup calls each field → what the payment calls it. */
        private val BIN_FIELDS = mapOf(
            "brand" to "cardBrand",
            "bin8" to "bin8",
            "issuer" to "cardIssuer",
            "country" to "cardCountry",
            "cardCategory" to "cardCategory",
            "isCommercial" to "isCommercial",
            "isPrepaid" to "isPrepaid",
            "isReloadable" to "isReloadable",
            "paddedPan" to "paddedPan",
            "ipCountry" to "ipCountry",
        )

        private val autoSubmit = Regex("""onload\s*=\s*("[^"]*|'[^']*)\.submit\(\)""", RegexOption.IGNORE_CASE)
        private val transactionId = Regex("[0-9a-fA-F]{24}")

        /** The transaction id in a payment link, or a bare one. */
        fun transactionId(from: String): String? = transactionId.find(from)?.value?.lowercase()

        /** The transaction id, only if [url] is really the bank's own payment page. */
        fun transactionAt(url: String): String? =
            url.toHttpUrlOrNull()?.takeIf { it.isHttps && it.host == BML_HOST }?.pathSegments?.first()
                ?.takeIf(transactionId::matches)?.lowercase()

        fun parsePayPage(id: String, html: String, sessionCookie: String?): PayPage {
            val json = html.substringAfter("window.appData = ", "").substringBefore("</script>", "")
            if (json.isEmpty()) throw PayException("Payment page has no app data")
            val data = parseJson(json.trim().removeSuffix(";"))
            val transaction = data["transaction"]
            if (transaction.obj == null) throw PayException("Payment page has no transaction")

            val key = data["pomeloJsKey"].string?.ifEmpty { null }
            val cents = transaction["payAmount"].number ?: transaction["amount"].number ?: 0.0
            return PayPage(
                transactionId = id,
                merchantName = data["merchant"]["tradingName"].string?.ifEmpty { null }
                    ?: data["merchant"]["registeredName"].string.orEmpty(),
                amount = cents / 100,
                currency = transaction["payCurrency"].string?.ifEmpty { null }
                    ?: transaction["currency"].string ?: "MVR",
                state = transaction["state"].string.orEmpty(),
                supportsCard = key != null && data["pomeloJsProviders"].array.orEmpty().any { it.string == "mpgs" },
                pomeloKey = key,
                payerSession = transaction["payerSession"].string?.ifEmpty { null } ?: sessionCookie,
            )
        }

        fun rsaPublicKey(pem: String): PublicKey? = try {
            val der = pem.replace(Regex("-----[A-Z ]+-----"), "").replace(Regex("\\s"), "")
            KeyFactory.getInstance("RSA").generatePublic(X509EncodedKeySpec(Base64.getDecoder().decode(der)))
        } catch (_: GeneralSecurityException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }

        /** RSA-OAEP with SHA-1 throughout, as the bank's own card form does. */
        fun encrypt(key: PublicKey, value: String): String = try {
            val cipher = Cipher.getInstance("RSA/ECB/OAEPPadding")
            cipher.init(
                Cipher.ENCRYPT_MODE, key,
                OAEPParameterSpec("SHA-1", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT),
            )
            Base64.getEncoder().encodeToString(cipher.doFinal(value.toByteArray()))
        } catch (_: GeneralSecurityException) {
            throw PayException("Couldn't secure the card details")
        }
    }
}
