package me.yazak.niyami

import android.webkit.*
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.*
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.*

fun JSONArray.objects() = (0 until length()).mapNotNull { optJSONObject(it) }

fun JSONObject.obj(key: String) = optJSONObject(key) ?: JSONObject()

fun JSONObject.list(key: String) = optJSONArray(key)?.objects().orEmpty()

fun JSONObject.str(key: String) = if (isNull(key)) "" else optString(key)

/** What the airline's error page says, or null when it only says that nothing flies that day. */
fun JSONObject.searchError(): String? {
    val errors = obj("errorList").obj("globalErrors").let { it.list("E") + it.list("F") }
    if (errors.any { it.str("code") == "9200" }) return null
    val said =
        errors.firstNotNullOfOrNull { e ->
            e.str("localizedMessage").ifBlank { e.str("message") }.replace(Regex("\\s*\\([\\d\\s\\[\\]]+\\)\\s*$"), "").ifBlank { null }
        }
    return "Maldivian couldn't search: ${said ?: "it didn't say why."} Try again in a moment."
}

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

// The check's pass lasts five minutes from when it is given, which is after the page was asked for.
private const val CHECK_LASTS = 285_000L
private const val RENEW_AFTER = 240_000L
private const val ANSWER_WITHIN = 4_000L

/** The booking site's pass is renewed when it is used, and asked for again well before it can end. */
private const val GREETING_LASTS = 600_000L

/** The site answers with a page instead of the script that looks the browser over. */
private const val LOOKED_OVER =
    "location.host === 'book.maldivian.aero' && document.readyState === 'complete' && (!!window.pageDefinitionConfig || (!document.scripts.length && !!document.body && !!document.body.innerText.trim()))"

class Engine(
    first: WebView,
    private val connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection },
) {
    /** Another one after Android has closed it to free memory. */
    var web by mutableStateOf(first)
        private set

    /** Applied to every page the app opens later by itself. Tests put their own airline in it. */
    internal var dress: (WebView) -> Unit = {}

    /**
     * The home page for another search, whose check is done while the results of this one are looked at.
     * Those stay in [web], as booking goes on from there.
     */
    var next by mutableStateOf<WebView?>(null)
        private set
    private var nextAsked = 0L
    private var nextFailed = false

    /** A visit to the booking site before the first search. See [greet]. */
    @Volatile private var greeting: WebView? = null
    private var greeted = 0L
    private var cookiesCleared = 0

    private val scripts =
        listOf("catalog", "driveForm", "extract", "engineContext", "ajax", "handoff", "book", "check", "onlySearch", "showCheck")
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
    private var unreachable = false

    init {
        prepare(web)
    }

    private fun prepare(page: WebView) {
        page.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(page, true)
        page.webViewClient =
            object : WebViewClient() {
                override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                    val address = request.url.toString()
                    val unused =
                        !request.isForMainFrame &&
                            when {
                                view === greeting -> isBookingInterface(address)
                                view !== web || atHome -> isDeadWeight(address)
                                else -> onlyReading && isBookingInterface(address)
                            }
                    return if (unused) nothing() else null
                }

                override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) {
                    askAgain(view)
                }

                override fun onPageCommitVisible(view: WebView, url: String) {
                    if (view === greeting) return
                    if (view !== web || atHome) view.evaluateJavascript("(function(){${scripts["onlySearch"]}})()", null)
                    else if (onlyReading) took(url.substringBefore('?').substringBefore(';').substringAfterLast('/'), submitted)
                }

                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    replace(view)
                    return true
                }

                override fun onReceivedError(
                    view: WebView,
                    request: WebResourceRequest,
                    error: WebResourceError,
                ) {
                    if (!request.isForMainFrame) return
                    if (view === web) unreachable = true else if (view === next) nextFailed = true
                }

                override fun shouldOverrideUrlLoading(
                    view: WebView,
                    request: WebResourceRequest,
                ): Boolean {
                    if (view !== web || !waitingForBank || !request.isForMainFrame) return false
                    val link = request.url.toString().toHttpUrlOrNull() ?: return false
                    if (transactionId(link) == null) return false
                    bankLink = link
                    return true
                }
            }
        page.webChromeClient =
            object : WebChromeClient() {
                override fun onJsBeforeUnload(
                    view: WebView,
                    url: String,
                    message: String,
                    result: JsResult,
                ): Boolean {
                    result.confirm()
                    return true
                }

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

    /** When the airline's home page was last asked for, or 0 when another page has taken its place. */
    @Volatile private var askedHome = 0L
    private val atHome
        get() = askedHome != 0L

    /** Until when a request to give up held seats is left alone. */
    private var letGoUntil = 0L

    /** The flights are read from the text of the airline's results page, which is never shown. */
    @Volatile private var onlyReading = false
    private var submitted = 0L

    private fun now() = android.os.SystemClock.elapsedRealtime()

    /** Quiets a page that nobody uses: it polls and animates even when it can't be seen. */
    fun rest() = web.onPause()

    fun wake() = web.onResume()

    /** Gives back the memory of the airline's page, which is more than the rest of the app takes. */
    suspend fun release() {
        dropNext()
        delay(letGoUntil - now())
        if (web.url == null || web.url == "about:blank") return
        web.onResume()
        web.stopLoading()
        askedHome = 0
        web.loadUrl("about:blank")
        // Even an empty page wakes the phone for every frame until it is paused.
        delay(1_500)
        web.onPause()
    }

    /** Loads the home page ahead of a search, so that its check is done by then. */
    suspend fun warm() {
        takeNext()
        web.onResume()
        delay(letGoUntil - now())
        if (!atHome || unreachable || now() - askedHome > RENEW_AFTER) loadHome()
    }

    private fun open() = WebView(web.context).also {
        prepare(it)
        it.importantForAccessibility = android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        it.isFocusable = false
        dress(it)
    }

    private fun close(page: WebView) {
        (page.parent as? android.view.ViewGroup)?.removeView(page)
        page.destroy()
    }

    /**
     * The booking site looks a new browser over before it answers, which took phones 4 to 6 seconds of
     * the first search. This lets it do so while a flight is being chosen. Its pass is an ordinary cookie.
     */
    suspend fun greet() {
        if (!native || greeting != null || (greeted != 0L && now() - greeted < GREETING_LASTS)) return
        val start = now()
        val page = open()
        greeting = page
        try {
            withTimeoutOrNull(30_000) {
                var cookies = -1
                do {
                    // Without its cookies the visit counts for nothing.
                    if (cookies != cookiesCleared) page.loadUrl("$base/Override.action")
                    cookies = cookiesCleared
                    delay(300)
                } while (js(LOOKED_OVER, page) != "true" || cookies != cookiesCleared)
                greeted = now()
                took("greeting", start)
            }
        } finally {
            greeting = null
            close(page)
        }
    }

    /** Gets the check of another search done while the results of this one are looked at. */
    suspend fun readyNext() {
        if (!native) return
        if (nextFailed || now() - nextAsked > RENEW_AFTER) dropNext()
        val page = next ?: open().also {
            nextFailed = false
            nextAsked = now()
            next = it
            it.loadUrl(home)
        }
        page.onResume()
        // The page of the results works on, which would slow this one. Every step wakes it again.
        rest()
        checking = true
        try {
            withTimeoutOrNull(60_000) {
                while (next === page && !checkState(page).optBoolean("passed")) delay(500)
                if (next === page) took("next check", nextAsked)
            }
        } finally {
            checking = false
        }
        if (next === page) page.onPause()
    }

    /** Gives back its memory once a flight is chosen. */
    fun dropNext() {
        val page = next ?: return
        next = null
        close(page)
    }

    /** Leaves the results for the home page that was made ready, if there is one. */
    private fun takeNext() {
        val page = next ?: return
        if (nextFailed || now() - nextAsked > RENEW_AFTER || now() < letGoUntil) return dropNext()
        val old = web
        next = null
        web = page
        askedHome = nextAsked
        onlyReading = false
        unreachable = false
        wantsPerson = false
        page.onResume()
        askAgain(old)
        close(old)
    }

    fun close() {
        dropNext()
        web.destroy()
    }

    /** The page's check is on its way. It only finishes while Android counts the page as visible. */
    var checking by mutableStateOf(false)
        private set

    /** The check had all the time it needs and still didn't pass, so waiting longer won't help. */
    private var wantsPerson = false

    /** Lets the check finish before anyone searches, and tells for how long it can still be used. */
    suspend fun checkAhead(): Long {
        checking = true
        try {
            wantsPerson = false
            ahead { wantsPerson = withTimeoutOrNull(90_000) { while (!checkState().optBoolean("passed")) delay(500) } == null }
        } finally {
            checking = false
        }
        return askedHome + RENEW_AFTER - now()
    }

    /** Stops for a cancelled step. What had loaded by then is not enough to go on with. */
    fun stop() {
        web.stopLoading()
        askedHome = 0
    }

    private fun loadHome() {
        onlyReading = false
        wantsPerson = false
        // So that the old document isn't taken for the new one.
        web.evaluateJavascript("window.niyamiLeaving = true", null)
        unreachable = false
        askedHome = now()
        web.loadUrl(home)
    }

    private suspend fun homeIsReady() =
        js(
            "!window.niyamiLeaving && location.origin === 'https://maldivian.aero' && !!document.querySelector('#ibe-search') && !!window.jQuery"
        ) == "true"

    /** Waits for a home page that is on its way, instead of starting it again. */
    private suspend fun openHome() {
        val age = now() - askedHome
        if (!atHome || unreachable || age > CHECK_LASTS || (age > 60_000 && !homeIsReady())) loadHome()
        waitUntil(75) {
            check(!unreachable) { "Can't reach Maldivian. Check your connection and try again." }
            homeIsReady()
        }
    }

    /** Those waiting for an answer of the page, which never comes once Android has closed it. */
    private val waiting = mutableMapOf<CancellableContinuation<String>, WebView>()

    /**
     * Asks the page. It says nothing when it is replaced before it could answer: newer versions of the
     * browser then never call back, so whoever polls must be able to ask the next page.
     */
    private suspend fun js(code: String, page: WebView = web): String = withTimeoutOrNull(ANSWER_WITHIN) { ask(code, page) }.orEmpty()

    private suspend fun ask(code: String, page: WebView): String = suspendCancellableCoroutine { c ->
        waiting[c] = page
        c.invokeOnCancellation { waiting -= c }
        page.evaluateJavascript(code) { raw ->
            if (waiting.remove(c) != null) c.resume(if (raw == null || raw == "null") "" else JSONArray("[$raw]").optString(0))
        }
    }

    private fun askAgain(page: WebView = web) = askers(page).forEach { it.resume("") }

    private fun askers(page: WebView) = waiting.filterValues { it === page }.keys.toList().onEach { waiting.remove(it) }

    /** For what is done ahead: when it fails, the search does it after all. */
    private suspend fun ahead(work: suspend () -> Unit) {
        try {
            work()
        } catch (e: IllegalStateException) {
            if (e is CancellationException) throw e
        }
    }

    /** Without this, Android would close the whole app with the page. */
    internal fun replace(gone: WebView) {
        if (gone !== web) askAgain(gone)
        if (gone === next) return dropNext()
        if (gone !== web) return
        val context = gone.context
        (gone.parent as? android.view.ViewGroup)?.removeView(gone)
        gone.destroy()
        askedHome = 0
        web = WebView(context).also(::prepare).also(dress)
        askers(gone).forEach {
            it.resumeWithException(IllegalStateException("Your phone ran low on memory and closed Maldivian's page. Try again."))
        }
    }

    private suspend fun read(name: String) =
        js("(function(){${scripts.getValue(name)}})()")
            .takeIf { it.startsWith("{") }
            ?.let(::JSONObject)

    private suspend fun waitUntil(seconds: Int, check: suspend () -> Boolean) {
        withTimeout(seconds * 1000L) { while (!check()) delay(200) }
    }

    suspend fun catalog(reset: Boolean): JSONObject {
        if (reset) {
            web.stopLoading()
            // The files it kept are fine, and slow to get again.
            WebStorage.getInstance().deleteAllData()
            suspendCancellableCoroutine<Unit> { c ->
                CookieManager.getInstance().removeAllCookies { c.resume(Unit) }
            }
            greeted = 0
            cookiesCleared++
            loadHome()
        }
        openHome()
        var result: JSONObject? = null
        waitUntil(20) {
            result = read("catalog")
            (result?.obj("routes")?.length() ?: 0) > 0
        }
        return result!!
    }

    /** What the site's own Cloudflare check has come to. */
    private suspend fun checkState(page: WebView = web) = js("(function(){${scripts.getValue("check")}})()", page).let {
        if (it.startsWith("{")) JSONObject(it) else JSONObject()
    }

    /**
     * Fills in the form and waits for the check to pass by itself. The site only starts it once
     * the whole page has loaded, trackers included, so its time is counted from then.
     */
    private suspend fun checkPasses(args: Map<String, String>, patience: Long): Boolean {
        js(
            "(function({${args.keys.joinToString()}}){${scripts["driveForm"]}})(${JSONObject(args)})"
        )
        val start = android.os.SystemClock.elapsedRealtime()
        var loaded = 0L
        while (true) {
            val now = android.os.SystemClock.elapsedRealtime()
            val state = checkState()
            if (state.optBoolean("passed")) {
                took("check", start)
                return true
            }
            if (loaded == 0L && state.optBoolean("loaded")) loaded = now
            if (now - start > 90_000 || (loaded > 0 && now - loaded > (if (state.optBoolean("box")) minOf(patience, 12_000) else patience))) return false
            delay(200)
        }
    }

    private suspend fun submitSearch(): Boolean {
        val start = now()
        askedHome = 0
        onlyReading = true
        submitted = start
        js("window.niyamiSent = true; document.querySelector('#ibe-search').submit()")
        var stuckSince = 0L
        var refused = false
        return withTimeoutOrNull(90_000) {
            waitUntil(100) {
                // The airline's site answered by itself instead of passing the search on.
                val stuck =
                    js("location.origin === 'https://maldivian.aero' && !window.niyamiSent && document.readyState === 'complete'") == "true"
                if (!stuck) stuckSince = 0 else if (stuckSince == 0L) stuckSince = now()
                if (stuck && now() - stuckSince > 20_000) {
                    refused = true
                    return@waitUntil true
                }
                val cfg = read("extract")
                if (cfg?.str("pageId") == "GERR") {
                    // Its error page. Asking again would only get the same answer.
                    data = cfg.obj("pageData")
                    data.searchError()?.let { error(it) }
                    page = "FDCT"
                    took("no flights", start)
                    return@waitUntil true
                }
                if (
                    cfg != null &&
                        js("location.origin") == "https://book.maldivian.aero" &&
                        cfg.str("pageId") in listOf("FPOW", "FDCT") &&
                        (cfg.str("pageId") == "FDCT" ||
                            cfg.obj("pageData").str("pageTicket").isNotEmpty())
                ) {
                    page = cfg.str("pageId")
                    data = cfg.obj("pageData")
                    took("results", start)
                    true
                } else false
            }
            !refused
        } == true
    }

    /** How long each part of a search took. Never what was searched. */
    private fun took(part: String, since: Long) =
        android.util.Log.i("NiyamiSearch", "$part ${now() - since} ms")

    /** [reveal] shows only the check itself, and only when it wants a tap. */
    suspend fun search(args: Map<String, String>, reveal: (Boolean) -> Unit) {
        val start = now()
        takeNext()
        openHome()
        took("home page", start)
        var found = checkPasses(args, if (wantsPerson) 3_000 else 30_000) && submitSearch()
        if (!found) {
            // An old clearance cookie can make the check fail, so start again without it.
            catalog(true)
            if (checkPasses(args, 30_000)) found = submitSearch()
            else {
                check(js("(function(){${scripts.getValue("showCheck")}})()") == "true") {
                    "Maldivian's security check didn't finish. Wait a minute and try again."
                }
                try {
                    reveal(true)
                    waitUntil(180) { checkState().optBoolean("passed") }
                } finally {
                    reveal(false)
                }
                found = submitSearch()
            }
        }
        check(found) { "Maldivian isn't sending flights right now. Try again in a moment." }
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
        ) {
            letGoUntil = now() + 10_000
            onlyReading = false
            web.loadUrl(url.toString())
        }
    }

    private suspend fun webCheckout(
        target: String,
        values: Map<String, String>,
        progress: (String) -> Unit,
    ): HttpUrl {
        val start = android.os.SystemClock.elapsedRealtime()
        bankLink = null
        waitingForBank = true
        onlyReading = false
        var seen = ""
        var changed = start
        try {
            val sent =
                js(
                    "(function(action,fields){${scripts["book"]}})(${JSONObject.quote(target)},${JSONObject(values)})"
                )
            // Only when nothing was sent, as it can only be sent once.
            if (sent == "elsewhere") web.postUrl(target, encode(values))
            waitUntil(150) {
                val current = web.url?.toHttpUrlOrNull()
                if (current != null && transactionId(current) != null) bankLink = current
                if (bankLink != null) return@waitUntil true
                val elapsed = android.os.SystemClock.elapsedRealtime() - start
                // Never expose the old PURC submit button or resubmit BookTripPlan.
                if (elapsed > 1500) {
                    val state = js("(function(){${scripts.getValue("handoff")}})()")
                    val step = "$state at ${current?.host} ${current?.encodedPath?.substringBefore(';')?.substringAfterLast('/')}"
                    if (step != seen) android.util.Log.i("NiyamiPay", "hand-off: $step after ${elapsed / 1000} s")
                    if (step != seen) changed = now()
                    seen = step
                    if (state == "pending" || (elapsed > 30000 && state == "review"))
                        throw PaymentUnavailable(
                            "This booking may have a pending payment. Check Manage Booking on Maldivian’s website before trying again."
                        )
                    if (elapsed > 5000 && state.startsWith("refused"))
                        throw PaymentUnavailable(
                            "Maldivian didn't open the payment. ${state.removePrefix("refused").trim()} Check Manage Booking on its website."
                        )
                    if (state.startsWith("terms")) progress("Connecting to the bank…")
                    // Its website is never shown for this, as with buses: it says no more than this does.
                    if (now() - changed > 60_000 && (state.startsWith("terms") || state in listOf("airline", "other")))
                        throw PaymentUnavailable(
                            "Maldivian didn't open the payment, and your card wasn't charged. Your seats may be held: check Manage Booking on its website before booking again."
                        )
                }
                false
            }
            // The airline's page counts down and then cancels the booking, even while it is being paid.
            web.loadUrl("about:blank")
            return checkNotNull(bankLink)
        } finally {
            waitingForBank = false
            bankLink = null
        }
    }

    suspend fun checkout(bank: Bank, progress: (String) -> Unit) {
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
        // The browser holds the airline's session, and the page before the bank's needs it.
        bank.loadAt(webCheckout(target, values, progress))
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
        onlyReading = false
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
