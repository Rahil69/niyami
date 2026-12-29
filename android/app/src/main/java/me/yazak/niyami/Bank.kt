package me.yazak.niyami

import java.security.KeyFactory
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import javax.crypto.Cipher
import kotlinx.coroutines.*
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import org.jsoup.Jsoup

private const val origin = "https://transaction.merchants.bankofmaldives.com.mv"
private const val api = "https://api.merchants.bankofmaldives.com.mv"
private const val gateway = "transaction.merchants.bankofmaldives.com.mv"

internal fun paymentForm(html: String, url: String, terms: Boolean): Request {
    val forms = Jsoup.parse(html, url).select("form")
    val form =
        if (terms)
            forms.firstOrNull { it.selectFirst("#terms_agree") != null } ?: forms.singleOrNull()
        else
            forms.firstOrNull {
                it.attr("action").contains("EXTMPI", true) ||
                    it.attr("action").contains("payment.action", true)
            }
    checkNotNull(form) { "No payment hand-off found." }
    val target = form.absUrl("action").ifEmpty { url }.toHttpUrl()
    check(
        target.isHttps &&
            target.port == 443 &&
            target.host in setOf("maldivian.aero", "book.maldivian.aero")
    )
    val body = FormBody.Builder()
    var agreement = false
    form.select("input[name]").forEach {
        val key = it.attr("name")
        val agree = terms && (key.contains("terms", true) || key.contains("agree", true))
        if (agree) agreement = true
        body.add(key, if (agree) "on" else it.attr("value"))
    }
    if (terms && !agreement) body.add("terms_agree", "on")
    return Request.Builder().url(target).post(body.build()).build()
}

internal fun transactionId(url: HttpUrl): String? =
    url.takeIf { it.isHttps && it.port == 443 && it.host == gateway }
        ?.pathSegments
        ?.firstOrNull()
        ?.takeIf { it.matches(Regex("[0-9a-fA-F]{24}")) }

class PaymentDeclined(message: String) : Exception(message)

class PaymentUnavailable(message: String) : Exception(message)

class Bank(private val userAgent: String, builder: OkHttpClient.Builder = OkHttpClient.Builder()) {
    private val jar =
        object : CookieJar {
            val cookies = mutableListOf<Cookie>()

            override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
                for (cookie in cookies) {
                    this.cookies.removeAll {
                        it.name == cookie.name &&
                            it.domain == cookie.domain &&
                            it.path == cookie.path
                    }
                    this.cookies.add(cookie)
                }
            }

            override fun loadForRequest(url: HttpUrl) =
                cookies.filter { it.matches(url) && it.expiresAt > System.currentTimeMillis() }
        }
    private val client =
        builder.cookieJar(jar).followRedirects(false).retryOnConnectionFailure(false).build()
    private lateinit var id: String
    private lateinit var pk: String
    private var session = ""
    var alreadyPaid = false
        private set

    var merchant = ""
        private set

    var total = ""
        private set

    val transactionReference
        get() = id

    val returnUrl
        get() = "$origin/$id?wait=1"

    val payerCookie
        get() =
            session
                .takeIf { it.isNotBlank() }
                ?.let { "pp_payer_session=$it; Path=/$id; Secure; HttpOnly" }

    private suspend fun send(request: Request): String =
        withContext(Dispatchers.IO) {
            check(request.url.isHttps)
            client
                .newCall(request.newBuilder().header("User-Agent", userAgent).build())
                .execute()
                .use {
                    if (
                        it.code in setOf(403, 503) &&
                            request.url.host.endsWith(".bankofmaldives.com.mv")
                    )
                        throw PaymentUnavailable(
                            "Bank of Maldives blocked the in-app connection. Check the payment status with Maldivian."
                        )
                    check(it.isSuccessful) { "Payment service unavailable." }
                    it.body!!.string()
                }
        }

    // The signed EXTMPI form belongs to the airline. Only a redirect to BML
    // can establish a transaction, and no card data is sent during this step.
    suspend fun begin(book: Request) {
        val ext = paymentForm(send(book), book.url.toString(), false)
        val terms = paymentForm(send(ext), ext.url.toString(), true)
        id =
            withContext(Dispatchers.IO) {
                client
                    .newCall(terms.newBuilder().header("User-Agent", userAgent).build())
                    .execute()
                    .use {
                        check(it.isRedirect)
                        checkNotNull(
                            transactionId(terms.url.resolve(it.header("Location").orEmpty())!!)
                        )
                    }
            }
        load()
    }

    suspend fun loadAt(url: HttpUrl) {
        id = checkNotNull(transactionId(url))
        load()
    }

    private suspend fun load() {
        val html = send(Request.Builder().url("$origin/$id/paynow").build())
        val app =
            JSONObject(html.substringAfter("window.appData = ", "").substringBefore("</script>"))
        val txn = app.getJSONObject("transaction")
        alreadyPaid = txn.str("state") == "CONFIRMED"
        session =
            txn.str("payerSession").ifBlank {
                jar.cookies
                    .firstOrNull {
                        it.name == "pp_payer_session" && it.matches(returnUrl.toHttpUrl())
                    }
                    ?.value
                    .orEmpty()
            }
        if (alreadyPaid) return
        val payee = app.obj("merchant")
        merchant =
            payee.str("tradingName").ifBlank { payee.str("registeredName") }.ifBlank { "Maldivian" }
        val amount = txn.optLong("payAmount", txn.optLong("amount"))
        val currency = txn.str("payCurrency").ifBlank { txn.str("currency") }
        check(amount > 0 && currency.isNotBlank())
        total = "$currency " + amount.toBigDecimal().movePointLeft(2).toPlainString()
        pk = app.str("pomeloJsKey")
        val providers = app.optJSONArray("pomeloJsProviders")
        if (
            providers == null ||
                (0 until providers.length()).none { providers.optString(it) == "mpgs" } ||
                pk.isBlank() ||
                session.isBlank()
        ) {
            throw PaymentUnavailable(
                "In-app card payment is unavailable. Complete the held booking on Maldivian’s website."
            )
        }
    }

    private suspend fun request(path: String, body: JSONObject? = null): JSONObject {
        val req = Request.Builder().url("$api/public-client/$path").header("Authorization", pk)
        if (path.startsWith("bin-lookup")) req.header("Origin", origin)
        if (body != null) req.post(body.toString().toRequestBody("application/json".toMediaType()))
        return JSONObject(send(req.build()))
    }

    private suspend fun errors(browserId: String): Int {
        val body = JSONObject().put("activeBrowserId", browserId)
        val req =
            Request.Builder()
                .url("$api/transactions/$id")
                .header("Origin", origin)
                .header("Referer", "$origin/")
                .header("X-Payer-Session", session)
                .patch(body.toString().toRequestBody("application/json".toMediaType()))
                .build()
        return JSONObject(send(req)).list("paymentErrorHistory").size
    }

    suspend fun pay(
        pan: String,
        expiry: String,
        cvv: String,
        holder: String,
        width: Int,
        height: Int,
        challenge: suspend (List<String>, Boolean) -> String,
    ) {
        check(!alreadyPaid) { "Payment already confirmed." }
        val browserId = "${id}_${System.currentTimeMillis()}"
        val prior = errors(browserId)
        val info = request("credentials/$id").getJSONObject("publicKey")
        val der =
            info
                .getString("publicKeyPem")
                .lineSequence()
                .filterNot { it.startsWith("---") }
                .joinToString("")
        val key =
            KeyFactory.getInstance("RSA")
                .generatePublic(X509EncodedKeySpec(Base64.getDecoder().decode(der)))
        fun encrypt(value: String): String {
            val cipher = Cipher.getInstance("RSA/ECB/OAEPWithSHA-1AndMGF1Padding")
            cipher.init(Cipher.ENCRYPT_MODE, key)
            return Base64.getEncoder().encodeToString(cipher.doFinal(value.toByteArray()))
        }
        val month = expiry.take(2)
        val year = expiry.takeLast(2)
        val bin =
            request(
                "bin-lookup/$id",
                JSONObject(
                    mapOf(
                        "encryptedCardNumber" to encrypt(pan),
                        "encryptedCardSecurityCode" to encrypt(cvv),
                        "encryptedCardExpiry" to encrypt(year + month),
                        "cardHolderName" to holder,
                        "encryptedCardExpiryMonth" to month,
                        "encryptedCardExpiryYear" to year,
                        "encSerialId" to info.getString("publicKeyId"),
                        "payerSession" to session,
                    )
                ),
            )
        val token = bin.str("tokenId")
        check(token.isNotEmpty())
        val base = JSONObject(mapOf("transactionId" to id, "payerSession" to session))
        val fields =
            JSONObject(base.toString())
                .put("cardName", holder)
                .put("tokenId", token)
                .put("javaEnabled", false)
                .put("javascriptEnabled", true)
                .put("language", java.util.Locale.getDefault().toLanguageTag())
                .put("colorDepth", 24)
                .put("screenHeight", height)
                .put("screenWidth", width)
                .put(
                    "tz",
                    -java.util.TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 60000,
                )
                .put("userAgent", userAgent)
        val aliases =
            mapOf("brand" to "cardBrand", "issuer" to "cardIssuer", "country" to "cardCountry")
        for (name in
            aliases.keys +
                listOf(
                    "bin8",
                    "cardCategory",
                    "isCommercial",
                    "isPrepaid",
                    "isReloadable",
                    "paddedPan",
                    "ipCountry",
                )) if (!bin.isNull(name)) fields.put(aliases[name] ?: name, bin.get(name))
        suspend fun next(action: String) =
            request(
                "transactions/next-action",
                (if (action == "POLL") base else fields).put("action", action),
            )
        var reply = next("RATE_OPTIONS")
        if (
            reply.str("action") !in
                setOf("WAIT", "POLL", "TRANSACTION_CONFIRMED", "TRANSACTION_FAILED") &&
                reply.str("3dsUrl").isBlank()
        )
            reply = next("THREEDS")
        var authenticated = false
        for (attempt in 0..30) {
            when (reply.str("action")) {
                "TRANSACTION_CONFIRMED" -> return
                "TRANSACTION_FAILED" -> throw PaymentDeclined("The bank declined this payment.")
            }
            if (attempt == 30) break
            if (!authenticated && reply.str("3dsUrl").isNotBlank()) {
                authenticate(reply.str("3dsUrl"), challenge)
                authenticated = true
            }
            if (authenticated && errors(browserId) > prior)
                throw PaymentDeclined("The bank declined this payment.")
            delay(if (authenticated) 2500 else 5000)
            reply = next("POLL")
        }
        error("Unknown payment status.")
    }

    private suspend fun authenticate(
        url: String,
        challenge: suspend (List<String>, Boolean) -> String,
    ) {
        var page = Jsoup.parse(send(Request.Builder().url(url).build()), url)
        suspend fun submit(extra: Map<String, String> = emptyMap()) {
            val form = checkNotNull(page.selectFirst("form"))
            val target = form.absUrl("action").ifBlank { page.baseUri() }.toHttpUrl()
            check(target.isHttps)
            if (extra.isNotEmpty()) check(target.host == page.baseUri().toHttpUrl().host)
            val fields =
                form.select("input[name]").associate { it.attr("name") to it.attr("value") } + extra
            val body = FormBody.Builder().apply { fields.forEach { (k, v) -> add(k, v) } }.build()
            page =
                Jsoup.parse(
                    send(Request.Builder().url(target).post(body).build()),
                    target.toString(),
                )
        }
        submit()
        val channels =
            page
                .select("input[name=destValue]")
                .map { it.attr("value") }
                .filter { it.isNotBlank() }
                .distinct()
        if (channels.isNotEmpty()) {
            val choice = channels.singleOrNull() ?: challenge(channels, false)
            check(choice in channels)
            submit(
                mapOf(
                    "destValue" to choice,
                    "selectChannel" to choice,
                    "authMethod" to "OOB",
                    "otpDest" to "",
                    "formReqType" to "SUBMIT",
                )
            )
        }
        for (i in 0..1) {
            if (page.selectFirst("input[name=otpValue]") == null) break
            submit(mapOf("otpValue" to challenge(emptyList(), i == 1), "formReqType" to "SUBMIT"))
        }
        if (page.selectFirst("input[name=otpValue]") != null)
            throw PaymentDeclined("The bank rejected the code. Check it and try again.")
        repeat(3) {
            if (page.selectFirst("input[name=cres],input[name=order.id]") == null) return
            submit()
        }
    }
}
