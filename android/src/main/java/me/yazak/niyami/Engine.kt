package me.yazak.niyami

import android.webkit.*
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import kotlin.coroutines.resume
import kotlinx.coroutines.*
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.*

fun JSONArray.objects() = (0 until length()).mapNotNull { optJSONObject(it) }

fun JSONObject.obj(key: String) = optJSONObject(key) ?: JSONObject()

fun JSONObject.list(key: String) = optJSONArray(key)?.objects().orEmpty()

fun JSONObject.str(key: String) = if (isNull(key)) "" else optString(key)

data class Fare(
    val reco: String,
    val flight: String,
    val amount: Double,
    val currency: String,
    val seats: String,
) {
    val price
        get() = "$currency " + java.text.DecimalFormat("#,##0.##").format(amount)
}

fun JSONObject.offers(): List<Fare> {
    val availability = obj("Availability")
    return availability
        .list("recommendationList")
        .mapNotNull {
            val flight = it.list("bounds").firstOrNull()?.list("flightGroupList")?.firstOrNull()
            val price = it.obj("recoAmount")
            val amount = price.optDouble("totalAmount")
            if (!amount.isFinite() || it.str("recoId").isBlank()) return@mapNotNull null
            Fare(
                it.str("recoId"),
                flight?.str("flightId").orEmpty(),
                amount,
                price.obj("currency").str("code").ifBlank {
                    availability.obj("currencyBean").str("code")
                },
                flight?.str("numberOfSeatsLeft").orEmpty(),
            )
        }
        .sortedBy { it.amount }
}

private const val base = "https://book.maldivian.aero/plnext/MaldivianAero"
private const val home = "https://maldivian.aero/"

class FareExpired : Exception()

class Engine(
    val web: WebView,
    private val connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection },
) {
    private val scripts =
        listOf("catalog", "driveForm", "extract", "engineContext", "ajax", "handoff")
            .associateWith {
                web.context.assets.open("$it.js").bufferedReader().use { reader ->
                    reader.readText()
                }
            }
    private var session = ""
    private var common = mapOf<String, String>()
    private var data = JSONObject()
    val business
        get() = data.obj("business")

    val payment
        get() = business.obj("PAYMENT")

    var page = ""
    var native = true
    private var waitingForBank = false
    private var bankLink: HttpUrl? = null

    init {
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)
        web.webViewClient =
            object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView,
                    request: WebResourceRequest,
                ): Boolean {
                    if (!waitingForBank || !request.isForMainFrame) return false
                    val link = request.url.toString().toHttpUrlOrNull() ?: return false
                    if (transactionId(link) == null) return false
                    bankLink = link
                    return true
                }
            }
        web.webChromeClient =
            object : WebChromeClient() {
                override fun onJsAlert(
                    view: WebView,
                    url: String,
                    message: String,
                    result: JsResult,
                ): Boolean {
                    result.confirm()
                    return true
                }
            }
    }

    private suspend fun js(code: String): String = suspendCancellableCoroutine { c ->
        web.evaluateJavascript(code) { raw ->
            c.resume(if (raw == null || raw == "null") "" else JSONArray("[$raw]").optString(0))
        }
    }

    private suspend fun read(name: String) =
        js("(function(){${scripts.getValue(name)}})()")
            .takeIf { it.startsWith("{") }
            ?.let(::JSONObject)

    private suspend fun waitUntil(seconds: Int, check: suspend () -> Boolean) {
        withTimeout(seconds * 1000L) { while (!check()) delay(350) }
    }

    suspend fun catalog(reset: Boolean): JSONObject {
        if (reset) {
            web.stopLoading()
            web.clearCache(true)
            WebStorage.getInstance().deleteAllData()
            suspendCancellableCoroutine<Unit> { c ->
                CookieManager.getInstance().removeAllCookies { c.resume(Unit) }
            }
        }
        // Don't read the old document while a reset is still navigating.
        js("window.niyamiLeaving = true")
        web.loadUrl(home)
        var result: JSONObject? = null
        waitUntil(40) {
            if (
                js(
                    "!window.niyamiLeaving && location.origin === 'https://maldivian.aero' && !!document.querySelector('#ibe-search') && !!window.jQuery"
                ) == "true"
            )
                result = read("catalog")
            result?.obj("routes")?.length() ?: 0 > 0
        }
        return result!!
    }

    suspend fun search(args: Map<String, String>, reveal: (String) -> Unit) {
        if (
            js(
                "location.origin === 'https://maldivian.aero' && !!document.querySelector('#ibe-search')"
            ) != "true"
        )
            catalog(false)
        suspend fun prepare(): Boolean {
            js(
                "(function({${args.keys.joinToString()}}){${scripts["driveForm"]}})(${JSONObject(args)})"
            )
            return withTimeoutOrNull(6500) {
                waitUntil(10) {
                    js("!!document.querySelector('[name=cf-turnstile-response]')?.value") == "true"
                }
                true
            } == true
        }
        var ready = prepare()
        if (!ready) {
            catalog(true)
            ready = prepare()
        }
        if (ready) js("document.querySelector('#ibe-search').submit()")
        waitUntil(180) {
            if (!ready) {
                val state =
                    js(
                        """(() => {
                    if (location.hostname === 'book.maldivian.aero' || document.querySelector('[name=cf-turnstile-response]')?.value) return 'loading'
                    if (document.querySelector('iframe[src*="challenges.cloudflare.com"], .cf-turnstile')) return 'verify'
                    return 'search'
                })()"""
                    )
                reveal(
                    when (state) {
                        "loading" -> "Check done — loading flights…"
                        "verify" -> "Complete the check below. Results will load automatically."
                        else -> "Tap the red Search button on the page below to start."
                    }
                )
            }
            val cfg = read("extract")
            if (
                cfg != null &&
                    js("location.origin") == "https://book.maldivian.aero" &&
                    cfg.str("pageId") in listOf("FPOW", "FDCT") &&
                    (cfg.str("pageId") == "FDCT" ||
                        cfg.obj("pageData").str("pageTicket").isNotEmpty())
            ) {
                page = cfg.str("pageId")
                data = cfg.obj("pageData")
                true
            } else false
        }
        val context = read("engineContext") ?: error("Missing booking session")
        session =
            context.str("jsessionid").ifBlank {
                CookieManager.getInstance()
                    .getCookie("https://book.maldivian.aero/pathTForLateLogin")
                    .orEmpty()
                    .split(";")
                    .map { it.trim() }
                    .find { it.startsWith("JSESSIONID=") }
                    ?.substringAfter('=')
                    .orEmpty()
            }
        val params = context.obj("requestParameters")
        common = params.keys().asSequence().associateWith { params.str(it) }
    }

    private fun url(action: String) =
        "$base/$action.action;jsessionid=${android.net.Uri.encode(session,"!._-")}"

    private fun fields(extra: Map<String, String>): Map<String, String> {
        val ticket = data.str("pageTicket")
        check(ticket.isNotBlank()) { "Session expired. Search again." }
        return common + ("PAGE_TICKET" to ticket) + extra
    }

    private fun encode(values: Map<String, String>) =
        values.entries
            .joinToString("&") {
                URLEncoder.encode(it.key, "UTF-8") + "=" + URLEncoder.encode(it.value, "UTF-8")
            }
            .toByteArray()

    // The engine also scopes a session cookie to the late-login path.
    private fun engineCookies(url: String) =
        listOf(url, "https://book.maldivian.aero/pathTForLateLogin")
            .flatMap { CookieManager.getInstance().getCookie(it).orEmpty().split("; ") }
            .filter { it.isNotBlank() }
            .distinct()
            .joinToString("; ")

    // Do not put customer information, payment links or session tokens on the clipboard.
    suspend fun pageInfo() =
        js(
            """(() => [
        location.hostname,
        'Forms: ' + document.forms.length,
        'Terms: ' + !!document.querySelector('#terms_agree'),
        'Submit: ' + !!document.querySelector('#form-submit')
    ].join('\n'))()"""
        )

    suspend fun probe(): String {
        val ua = web.settings.userAgentString
        val hosts = listOf(home, "https://book.maldivian.aero/")
        return withContext(Dispatchers.IO) {
            hosts.joinToString("\n") { target ->
                val connection = connect(URL(target))
                try {
                    connection.instanceFollowRedirects = false
                    connection.connectTimeout = 10000
                    connection.readTimeout = 10000
                    connection.setRequestProperty("User-Agent", ua)
                    connection.setRequestProperty(
                        "Cookie",
                        CookieManager.getInstance().getCookie(target).orEmpty(),
                    )
                    "${connection.url.host} · HTTP ${connection.responseCode}"
                } finally {
                    connection.disconnect()
                }
            }
        }
    }

    private suspend fun post(
        url: String,
        values: Map<String, String>,
        xhr: Boolean = false,
    ): String {
        val ua = web.settings.userAgentString
        val cookies = engineCookies(url)
        return withContext(Dispatchers.IO) {
            val conn = connect(URL(url))
            try {
                conn.instanceFollowRedirects = false
                conn.connectTimeout = 15000
                conn.readTimeout = 30000
                conn.doOutput = true
                conn.setRequestProperty("User-Agent", ua)
                conn.setRequestProperty("Origin", "https://book.maldivian.aero")
                conn.setRequestProperty("Referer", "$base/")
                if (cookies.isNotEmpty()) conn.setRequestProperty("Cookie", cookies)
                if (xhr) {
                    conn.setRequestProperty("X-Requested-With", "XMLHttpRequest")
                    conn.setRequestProperty("Accept", "application/json")
                }
                conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
                conn.outputStream.use { it.write(encode(values)) }
                check(conn.responseCode in 200..299) {
                    "The booking service returned ${conn.responseCode}."
                }
                conn.headerFields.entries
                    .filter { it.key.equals("Set-Cookie", true) }
                    .flatMap { it.value }
                    .forEach { CookieManager.getInstance().setCookie(url, it) }
                conn.inputStream.bufferedReader().use { it.readText() }
            } finally {
                conn.disconnect()
            }
        }
    }

    suspend fun price(fare: Fare) {
        check(js("location.origin") == "https://book.maldivian.aero") {
            "Session expired. Search again."
        }
        val current = read("extract")?.obj("pageData")
        if (current != null && current.str("pageTicket").isNotBlank()) data = current
        val search = business.obj("Search")
        val values =
            fields(
                mapOf(
                    "TRIP_TYPE" to search.str("tripType"),
                    "PRICING_TYPE" to search.str("pricingType"),
                    "RECOMMENDATION_ID_1" to fare.reco,
                    "FLIGHT_ID_1" to fare.flight,
                    "IS_MILES_MODE" to "false",
                )
            )
        val target = url("AjaxCall") + "?UID=FARE&UI_ACTION=ajax"
        val raw =
            if (native) post(target, values, true)
            else {
                js(
                    "window.niyamiReply=null;(async function(url,fields){${scripts["ajax"]}})(${JSONObject.quote(target)},${JSONObject(values)}).then(v=>window.niyamiReply=v)"
                )
                waitUntil(30) { js("!!window.niyamiReply") == "true" }
                JSONObject(js("window.niyamiReply")).str("text")
            }
        if (!raw.trimStart().startsWith("{")) throw FareExpired()
        val reply = JSONObject(raw)
        val priced = reply.obj("data")
        val errors = priced.obj("errorList").obj("globalErrors")
        check(
            !priced.obj("business").isNull("Price") &&
                listOf("E", "F").all { (errors.optJSONArray(it)?.length() ?: 0) == 0 }
        ) {
            "This fare is no longer available. Try a new search."
        }
        session = reply.str("sessionId").ifBlank { session }
        if (priced.str("pageTicket").isBlank()) priced.put("pageTicket", data.str("pageTicket"))
        data = priced
        page = "ALPI"
    }

    suspend fun step(action: String, extra: Map<String, String>, vararg expected: String) {
        val target =
            url(action) +
                if (action == "AddElementsTravellerInformation") ""
                else "?X-Accept-Charset=iso-8859-1"
        val values = fields(extra)
        val cfg =
            if (native) {
                val html = post(target, values)
                val start =
                    html.substringAfter("\"pageDefinitionConfig\"", "").substringAfter('{', "")
                check(start.isNotEmpty()) { "Session expired. Start a new search." }
                JSONObject("{$start")
            } else {
                val old = read("extract")?.obj("pageData")?.str("pageTicket")
                web.postUrl(target, encode(values))
                var next: JSONObject? = null
                waitUntil(45) {
                    next = read("extract")
                    val ticket = next?.obj("pageData")?.str("pageTicket")
                    !ticket.isNullOrBlank() && ticket != old
                }
                next!!
            }
        page = cfg.str("pageId")
        check(expected.any { page.contains(it) }) {
            "Unexpected booking step ($page). Check your details and search again."
        }
        data = cfg.getJSONObject("pageData")
    }

    fun cancelHold() {
        val url =
            payment
                .obj("externalPaymentBean")
                .obj("externalPaymentURLMap")
                .str("cancellationUrl")
                .toHttpUrlOrNull()
        if (
            url != null && url.isHttps && url.host in setOf("book.maldivian.aero", "maldivian.aero")
        )
            web.loadUrl(url.toString())
    }

    private suspend fun webCheckout(
        target: String,
        values: Map<String, String>,
        reveal: (Boolean) -> Unit,
    ): HttpUrl {
        val start = android.os.SystemClock.elapsedRealtime()
        bankLink = null
        waitingForBank = true
        try {
            web.postUrl(target, encode(values))
            waitUntil(300) {
                val current = web.url?.toHttpUrlOrNull()
                if (current != null && transactionId(current) != null) bankLink = current
                if (bankLink != null) return@waitUntil true
                val elapsed = android.os.SystemClock.elapsedRealtime() - start
                // Never expose the old PURC submit button or resubmit BookTripPlan.
                if (elapsed > 1500) {
                    val state = js("(function(){${scripts.getValue("handoff")}})()")
                    if (state == "pending" || (elapsed > 30000 && state == "review"))
                        throw PaymentUnavailable(
                            "This booking may have a pending payment. Check Manage Booking on Maldivian’s website before trying again."
                        )
                    reveal(elapsed > 30000 && state == "terms")
                }
                false
            }
            return checkNotNull(bankLink)
        } finally {
            reveal(false)
            waitingForBank = false
            bankLink = null
        }
    }

    suspend fun checkout(bank: Bank, reveal: (Boolean) -> Unit) {
        val urls = payment.obj("externalPaymentBean").obj("externalPaymentURLMap")
        val values =
            fields(
                mapOf(
                    "REC_LOC" to payment.str("recLoc"),
                    "PAYMENT_TYPE" to "EXT",
                    "DELIVERY_TYPE" to "ETCKT",
                    "ACTION" to "BOOK",
                    "SERVICE_PRICING_MODE" to "UPDATE_PRICE_BOOK",
                    "CALLING_PAGE" to "PURC",
                    "PLTG_FROMPAGE" to "purc",
                    "PLTG_FROM_PURC" to "TRUE",
                    "DIRECT_RETRIEVE" to "true",
                    "REGISTER_START_OVER" to "false",
                    "HOTEL_HBP" to "false",
                    "DO_NOT_APPLY_BOOKING_FEE" to "false",
                    "MERCHANT_URL" to urls.str("merchantUrl"),
                    "CONFIRMATION_URL" to urls.str("confirmationUrl"),
                    "CANCELLATION_URL" to urls.str("cancellationUrl"),
                    "KEEPALIVESESSION_URL" to urls.str("keepAliveSessionUrl"),
                    "backToSearchUrl" to urls.str("backToSearchUrl"),
                )
            )
        val target = url("BookTripPlan") + "?X-Accept-Charset=iso-8859-1"
        if (native) {
            val cookies = engineCookies(target)
            bank.begin(
                Request.Builder()
                    .url(target)
                    .header("Cookie", cookies)
                    .post(
                        encode(values)
                            .toRequestBody("application/x-www-form-urlencoded".toMediaType())
                    )
                    .build()
            )
        } else {
            bank.loadAt(webCheckout(target, values, reveal))
        }
    }

    suspend fun confirm(bank: Bank): Boolean {
        bank.payerCookie?.let { cookie ->
            suspendCancellableCoroutine<Unit> { c ->
                CookieManager.getInstance().setCookie(bank.returnUrl, cookie) { c.resume(Unit) }
            }
        }
        val confirmation =
            payment
                .obj("externalPaymentBean")
                .obj("externalPaymentURLMap")
                .str("confirmationUrl")
                .toHttpUrlOrNull()
                ?.takeIf {
                    it.isHttps &&
                        it.port == 443 &&
                        it.host in setOf("book.maldivian.aero", "maldivian.aero")
                }
        // Let BML notify the merchant first. If its return stalls, use the
        // signed confirmation URL from this booking's payment bean.
        web.loadUrl(bank.returnUrl)
        suspend fun confirmed(): Boolean {
            return if (js("location.origin") != "https://book.maldivian.aero") false
            else {
                val cfg = read("extract")
                if (cfg != null && cfg.str("pageId").contains("CONF")) {
                    data = cfg.obj("pageData")
                    true
                } else false
            }
        }
        if (
            withTimeoutOrNull(30000L) {
                while (!confirmed()) delay(500)
                true
            } == true
        )
            return true
        if (confirmation != null) web.loadUrl(confirmation.toString())
        return withTimeoutOrNull(60000L) {
            while (!confirmed()) delay(500)
            true
        } == true
    }
}
