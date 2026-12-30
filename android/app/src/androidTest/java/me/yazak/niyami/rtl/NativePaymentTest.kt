package me.yazak.niyami.rtl

import android.content.Intent
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import androidx.activity.compose.setContent
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.security.KeyPairGenerator
import java.util.Base64
import java.util.concurrent.CopyOnWriteArrayList
import me.yazak.niyami.MainActivity
import me.yazak.niyami.engine.BmlCardPayClient
import me.yazak.niyami.rtl.domain.TicketOrder
import me.yazak.niyami.support.NiyamiTheme
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okhttp3.Headers.Companion.headersOf
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** What the made up bank asks for. */
private const val DUE = 10.0

/** Pays for a ticket in the real app, at a stand-in for the bank. RTL's order is answered by [SafeRtl]. */
@RunWith(AndroidJUnit4::class)
class NativePaymentTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    /** Time to look at each step: `-e pause 3000`. */
    private val pause = InstrumentationRegistry.getArguments().getString("pause")?.toLong() ?: 0
    private val id = "0123456789abcdef01234567"
    private val bankPage = "https://${BmlCardPayClient.BML_HOST}/$id"
    private val server = MockWebServer()
    private val origin get() = server.url("/").toString().removeSuffix("/")
    private val seen = CopyOnWriteArrayList<String>()
    private val key = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair().public
    private lateinit var activity: MainActivity
    private lateinit var model: RtlModel
    private val checkout get() = model.checkout

    // How the bank behaves.
    @Volatile private var paid = false
    @Volatile private var loseReplies = false
    @Volatile private var loseReturn = false

    /** A check that only works in a browser, instead of one made of plain forms. */
    @Volatile private var scripted: String? = null

    @Before fun start() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.url.encodedPath
                seen += path
                return answer(path, request.url.encodedQuery, request.body?.utf8().orEmpty())
            }
        }
        server.start()
        val bankAt = origin
        SafeRtl.orders.clear()
        SafeRtl.payAt = bankPage
        SafeRtl.bank = { BmlCardPayClient(bankAt, bankAt, pollMs = 20) }
        val app = instrumentation.targetContext.applicationContext
        activity = instrumentation.startActivitySync(
            Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        ) as MainActivity
        instrumentation.runOnMainSync {
            activity.setContent { NiyamiTheme { RtlApp(onClose = {}) } }
            model = ViewModelProvider(activity)[RtlModel::class.java]
            model.open(Screen.Ticket("bus-133"))
        }
    }

    @After fun stop() {
        activity.finish()
        server.close()
        SafeRtl.ticket = null
        SafeRtl.payAt = "https://example.com/pay"
        SafeRtl.bank = { BmlCardPayClient("https://127.0.0.1:1", "https://127.0.0.1:1") }
    }

    private fun answer(path: String, query: String?, body: String): MockResponse = when {
        path == "/$id/paynow" -> html(
            """<script>window.appData = {"transaction":{"state":"${if (paid) "CONFIRMED" else "INITIATED"}","amount":1000,
            "currency":"MVR","payerSession":"ps"},"merchant":{"tradingName":"Raajje Transport Link"},
            "pomeloJsKey":"pk","pomeloJsProviders":["mpgs"]}</script>""",
        )
        path == "/transactions/$id" -> html("""{"paymentErrorHistory":[]}""")
        path.startsWith("/public-client/credentials/") -> html(
            """{"publicKey":{"publicKeyId":"k","publicKeyPem":"-----BEGIN PUBLIC KEY-----${Base64.getEncoder().encodeToString(key.encoded)}-----END PUBLIC KEY-----"}}""",
        )
        path.startsWith("/public-client/bin-lookup/") -> html("""{"tokenId":"tok","brand":"V"}""")
        path.endsWith("/next-action") -> when {
            paid && loseReplies -> MockResponse(500)
            paid -> html("""{"action":"TRANSACTION_CONFIRMED"}""")
            "RATE_OPTIONS" in body -> html("""{"action":"WAIT"}""")
            else -> html("""{"3dsUrl":"$origin/tds"}""")
        }
        path == "/tds" -> html("""<form action="$origin/acs"><input name="creq" value="c"></form>""")
        path == "/acs" && scripted != null -> when {
            "passcode=1234" in body || "approved=yes" in body ->
                html("""<body onload="document.forms[0].submit()"><form method="post" action="$origin/gateway"><input type="hidden" name="cres" value="r"></form>""")
            "passcode" in body -> html(scripted!!.replace("<!--said-->", "<p>Incorrect code, please try again.</p>"))
            else -> html(scripted!!)
        }
        path == "/acs" -> when {
            "otpValue=1234" in body -> html("""<form action="$origin/gateway"><input name="cres" value="r"></form>""")
            "destValue" in body -> html("""<form><input name="otpValue"></form>""")
            else -> html("""<form><input name="destValue" value="mobile"><input name="destValue" value="token"></form>""")
        }
        path == "/gateway" && scripted != null -> html(
            """<body onload="document.forms[0].submit()"><form method="post" action="$origin/transactions/mpgsNotification/$id"><input type="hidden" name="order.id" value="1"></form>""",
        )
        path == "/transactions/mpgsNotification/$id" ->
            html("<script>location.href='$origin/$id?wait=1'</script>").also { paid = true }
        path == "/gateway" -> html("done").also { paid = true }
        path == "/$id" && query == "wait=1" ->
            if (loseReturn) MockResponse(404) else MockResponse(302, headersOf("Location", "https://rtl.mv/#/payment/success"))
        path == "/elsewhere" -> html("<script>location.href='$bankPage'</script>")
        else -> MockResponse(404)
    }

    private fun html(body: String) = MockResponse(200, headersOf("Content-Type", "text/html"), body)

    private fun onMain(run: () -> Unit) {
        instrumentation.runOnMainSync(run)
        Thread.sleep(pause)
    }

    private fun waitFor(what: String, true_: () -> Boolean) {
        val end = System.currentTimeMillis() + 30_000
        while (System.currentTimeMillis() < end) {
            var found = false
            instrumentation.runOnMainSync { found = true_() }
            if (found) return Thread.sleep(pause)
            Thread.sleep(50)
        }
        throw AssertionError("Waited too long for $what. ${checkout.step} ${checkout.problem} $seen")
    }

    private fun orderAndTypeCard() {
        onMain { model.order(TicketOrder("bus-133", "201", 1, "test@example.com")) }
        waitFor("the card form") { checkout.step == Checkout.Step.CARD }
        typeCard()
    }

    private fun typeCard() = onMain {
        with(checkout.card) {
            number = "4111 1111 1111 1111"
            expiry = "07/28"
            cvv = "123"
            name = "TEST CARD"
        }
    }

    private fun payThroughTheBanksCheck() {
        // Pressing twice must not pay twice.
        onMain { repeat(2) { checkout.pay() } }
        waitFor("the channels") { checkout.card.channels != null }
        onMain {
            model.closePayment()
            assertEquals("leaving has to wait", bankPage, model.paymentUrl)
            checkout.card.submitChannel("token")
        }
        waitFor("the code") { checkout.card.askingCode }
        onMain { checkout.card.submitCode("1234") }
    }

    private fun sent(path: String) = seen.count { path in it }

    @Test fun paysWithoutAWebPage() {
        orderAndTypeCard()
        payThroughTheBanksCheck()
        waitFor("the end") { model.paid == true && !checkout.busy }
        assertEquals("RTL was told", false, checkout.untold)
        assertEquals(1, sent("bin-lookup"))
        assertEquals("the card is forgotten", "", checkout.card.number)
        instrumentation.runOnMainSync { assertNull(activity.window.decorView.webView()) }
        onMain { model.closePayment() }
        assertNull(model.paymentUrl)
        assertEquals(Screen.Home(), model.screen)
    }

    @Test fun theTicketOpensAfterPaying() {
        SafeRtl.ticket = madeUpTicket(instrumentation.targetContext)
        orderAndTypeCard()
        payThroughTheBanksCheck()
        waitFor("the end") { model.paid == true && !checkout.busy }
        waitFor("the ticket") { model.wallet.tickets.value.any { it.id == "1" && it.passes.isNotEmpty() } }
        val ticket = model.wallet.tickets.value.single { it.id == "1" }
        assertTrue(ticket.paid)
        assertEquals(2, ticket.passes.size)
        with(ticket.passes.first()) {
            assertEquals("991229000001", number)
            assertEquals("Single Journey", type)
            assertEquals(listOf("R15", "R2"), routes)
            assertTrue(until!! > from!!)
        }
        onMain { model.viewTicket() }
        assertNull(model.paymentUrl)
        assertEquals(Screen.Bought("1"), model.screen)
        Thread.sleep(1_000)
        onMain { model.back() }
        assertEquals(Screen.Home(Tab.TICKETS), model.screen)
        onMain { model.removeTicket("1") }
        assertTrue(model.wallet.tickets.value.none { it.id == "1" })
    }

    /** Built by a script, with names of its own and a button that waits for the code. */
    private val codePage = """<body><div id="app"></div><!--said--><script>
        const form = document.createElement("form"); form.method = "post";
        form.innerHTML = "<p>We sent a one-time code to ***123.</p><input name=passcode type=tel><button disabled>Verify</button>";
        const button = form.querySelector("button");
        form.querySelector("input").addEventListener("input", () => button.disabled = false);
        setTimeout(() => document.getElementById("app").append(form), 700);
        </script></body>"""

    @Test fun asksNativelyForTheCodeOfAScriptedPage() {
        scripted = codePage
        orderAndTypeCard()
        onMain { checkout.pay() }
        waitFor("the code") { checkout.card.askingCode }
        assertEquals("We sent a one-time code to ***123.", checkout.card.codeHint)
        assertEquals(false, checkout.card.codeRejected)
        assertEquals("the page stays out of sight", false, checkout.card.check?.shown)
        onMain { checkout.card.submitCode("9999") }
        waitFor("the code again") { checkout.card.askingCode }
        assertEquals(true, checkout.card.codeRejected)
        onMain { checkout.card.submitCode("1234") }
        waitFor("the end") { model.paid == true && !checkout.busy }
        assertEquals("RTL was told", false, checkout.untold)
        assertEquals(1, sent("bin-lookup"))
        assertNull(checkout.card.check)
    }

    @Test fun showsTheBanksPageWhenItCantBeAskedNatively() {
        scripted = """<body><form method="post"><input type="hidden" name="approved" value="yes">
            <p>Approve this in your bank's app</p><button id="done">I have approved it</button></form></body>"""
        orderAndTypeCard()
        onMain { checkout.pay() }
        waitFor("the bank's page") { checkout.card.check?.shown == true }
        onMain { activity.window.decorView.webView()!!.evaluateJavascript("document.getElementById('done').click()", null) }
        waitFor("the end") { model.paid == true && !checkout.busy }
        assertEquals(1, sent("bin-lookup"))
    }

    @Test fun closingTheBanksPageChargesNothing() {
        scripted = "<body><p>Approve this in your bank's app</p></body>"
        orderAndTypeCard()
        onMain { checkout.pay() }
        waitFor("the bank's page") { checkout.card.check?.shown == true }
        onMain { activity.onBackPressedDispatcher.onBackPressed() }
        waitFor("the form again") { !checkout.busy }
        assertNull(checkout.problem)
        assertNull(model.paid)
        assertEquals(bankPage, model.paymentUrl)
    }

    @Test fun cancellingChargesNothingAndCanBeTriedAgain() {
        orderAndTypeCard()
        onMain { checkout.pay() }
        waitFor("the channels") { checkout.card.channels != null }
        onMain { checkout.card.submitChannel(null) }
        waitFor("the form again") { !checkout.busy }
        assertNull(model.paid)
        assertNull(checkout.problem)
        payThroughTheBanksCheck()
        waitFor("the end") { model.paid == true && !checkout.busy }
    }

    @Test fun aLostAnswerIsCheckedAndNeverPaidTwice() {
        loseReplies = true
        orderAndTypeCard()
        payThroughTheBanksCheck()
        // The bank had taken the money, and asking it again shows that.
        waitFor("the end") { model.paid == true && !checkout.busy }
        assertEquals(1, sent("bin-lookup"))
    }

    @Test fun saysWhenRtlWasNotTold() {
        loseReturn = true
        orderAndTypeCard()
        payThroughTheBanksCheck()
        waitFor("the failed return") { checkout.untold && !checkout.busy }
        assertEquals(true, model.paid)
        loseReturn = false
        onMain { checkout.tellAgain() }
        waitFor("RTL to be told") { !checkout.untold && !checkout.busy }
        assertEquals(1, sent("bin-lookup"))
    }

    @Test fun takesOverWhenAnotherPageLeadsToTheBank() {
        onMain { checkout.open("$origin/elsewhere") }
        waitFor("the card form") { checkout.step == Checkout.Step.CARD }
        typeCard()
        instrumentation.runOnMainSync { assertEquals(bankPage, model.paymentUrl) }
        waitFor("the web page to close") { activity.window.decorView.webView() == null }
        assertTrue(checkout.card.isValid)
    }

    private fun orderWithCard(amount: Double) {
        typeCard()
        onMain { model.order(TicketOrder("bus-133", "201", 1, "test@example.com"), amount) }
    }

    @Test fun theCardOfTheTicketPagePaysByItself() {
        orderWithCard(DUE)
        waitFor("the channels") { checkout.card.channels != null }
        onMain { checkout.card.submitChannel("token") }
        waitFor("the code") { checkout.card.askingCode }
        onMain { checkout.card.submitCode("1234") }
        waitFor("the end") { model.paid == true && !checkout.busy }
        assertEquals(1, sent("bin-lookup"))
        assertEquals("the card is forgotten", "", checkout.card.number)
    }

    @Test fun anotherAmountIsNeverPaidByItself() {
        orderWithCard(DUE + 1)
        waitFor("the problem") { checkout.problem is PayProblem.OtherAmount }
        assertEquals(false, checkout.busy)
        assertEquals(0, sent("bin-lookup"))
        payThroughTheBanksCheck()
        waitFor("the end") { model.paid == true && !checkout.busy }
        assertEquals(1, sent("bin-lookup"))
    }

    @Test fun aCardIsForgottenWithItsTicketPage() {
        typeCard()
        onMain { model.back() }
        assertEquals("", checkout.card.number)
    }
}

private fun View.webView(): WebView? = when (this) {
    is WebView -> this
    is ViewGroup -> (0 until childCount).firstNotNullOfOrNull { getChildAt(it).webView() }
    else -> null
}
