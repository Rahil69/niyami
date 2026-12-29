package me.yazak.niyami.pay

import kotlinx.coroutines.runBlocking
import me.yazak.niyami.engine.*
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import java.net.URLDecoder
import java.security.KeyPairGenerator
import java.security.spec.MGF1ParameterSpec
import java.util.Base64
import java.util.concurrent.CopyOnWriteArrayList
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

/** The payment code against a stand-in bank. Nothing here touches the real one. */
class PaymentTest {
    private val server = MockWebServer()
    private val id = "0123456789abcdef01234567"
    private val keys = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()
    private val pem = "-----BEGIN PUBLIC KEY-----\n" +
        Base64.getMimeEncoder().encodeToString(keys.public.encoded) + "\n-----END PUBLIC KEY-----\n"
    private val seen = CopyOnWriteArrayList<Pair<String, String>>()
    private var reply: (path: String, body: String) -> MockResponse = { _, _ -> MockResponse(404) }

    @Before fun start() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.url.encodedPath + (request.url.encodedQuery?.let { "?$it" } ?: "")
                val body = request.body?.utf8().orEmpty()
                seen += "${request.method} $path" to body
                return reply(path, body)
            }
        }
        server.start()
    }

    @After fun stop() = server.close()

    private val origin get() = server.url("/").toString().removeSuffix("/")
    private fun html(body: String, status: Int = 200) = MockResponse(status, okhttp3.Headers.headersOf("Content-Type", "text/html"), body)
    private fun redirect(to: String) = MockResponse(302, okhttp3.Headers.headersOf("Location", to))
    private fun fields(body: String) = body.split("&").filter { "=" in it }
        .associate { URLDecoder.decode(it.substringBefore("="), "UTF-8") to URLDecoder.decode(it.substringAfter("="), "UTF-8") }

    private class Answers(vararg codes: String?, val channel: String? = "email") : BmlThreeDSDelegate {
        val codes = codes.toMutableList()
        val retries = mutableListOf<Boolean>()
        override suspend fun chooseChannel(options: List<BmlCardPayClient.Channel>) = channel
        override suspend fun enterOtp(retry: Boolean): String? { retries += retry; return codes.removeAt(0) }
    }

    private val card = BmlCardPayClient.Card("4111111111111111", "07", "28", "123", "ALI DIDI")
    private val otpPage = """<form><input name="otpValue" value=""></form>"""

    /** A bank that challenges with a channel picker and then accepts the code 1234. */
    private fun bank(verdict: String = "TRANSACTION_CONFIRMED", errors: () -> String = { "[]" }) {
        var authenticated = false
        reply = { path, body ->
            when {
                path == "/$id/paynow" -> html(
                    """<script>window.appData = {"transaction":{"state":"INITIATED","amount":129050,"currency":"MVR","payerSession":"ps"},
                    "merchant":{"tradingName":"Maldivian"},"pomeloJsKey":"pk","pomeloJsProviders":["mpgs"]}</script>""",
                )
                path == "/transactions/$id" -> html("""{"paymentErrorHistory":${errors()}}""")
                path.startsWith("/public-client/credentials/") ->
                    html("""{"publicKey":{"publicKeyId":"k1","publicKeyPem":"${pem.replace("\r", "").replace("\n", "\\n")}"}}""")
                path.startsWith("/public-client/bin-lookup/") -> html("""{"tokenId":"tok","brand":"VISA","isPrepaid":false,"issuer":null}""")
                path == "/public-client/transactions/next-action" -> when {
                    authenticated -> html("""{"action":"$verdict"}""")
                    "RATE_OPTIONS" in body -> html("""{"action":"WAIT"}""")
                    else -> html("""{"action":"POLL","3dsUrl":"$origin/tds"}""")
                }
                path == "/tds" -> html("""<form action="$origin/acs?a=1&amp;b=2"><input name="creq" value="a+b/c=="></form>""")
                path == "/acs?a=1&b=2" -> {
                    val sent = fields(body)
                    when {
                        "creq" in sent && "destValue" !in sent -> html(
                            """<form><input type="radio" name="destValue" value="mobile"><input type="radio" name="destValue" value="email"></form>""",
                        )
                        "destValue" in sent -> html(otpPage)
                        sent["otpValue"] == "1234" -> html("""<form action="$origin/gateway"><input name="cres" value="x+y"></form>""")
                        else -> html("$otpPage Incorrect code")
                    }
                }
                path == "/gateway" -> { authenticated = true; html("done") }
                path == "/$id?wait=1" -> html("thanks")
                else -> MockResponse(404)
            }
        }
    }

    private fun pay(answers: Answers) = runBlocking {
        val client = BmlCardPayClient(origin, origin, pollMs = 5)
        val page = (client.fetchPayPage(id) as BmlCardPayClient.PageResult.Ready).page
        assertEquals(1290.5, page.amount, 0.0)
        assertTrue(page.supportsCard)
        client.pay(page, card, answers)
    }

    @Test fun paysThroughThreeDSecure() {
        bank()
        val answers = Answers("9999", "1234")
        assertEquals(BmlCardPayClient.PayResult.Success("$origin/$id?wait=1"), pay(answers))
        assertEquals(listOf(false, true), answers.retries)

        val acs = seen.filter { it.first.startsWith("POST /acs") }.map { fields(it.second) }
        assertEquals("a+b/c==", acs[0]["creq"])
        assertEquals("email", acs[1]["destValue"])
        assertEquals("x+y", fields(seen.first { it.first == "POST /gateway" }.second)["cres"])

        val lookup = parseJson(seen.first { "bin-lookup" in it.first }.second)
        val cipher = Cipher.getInstance("RSA/ECB/OAEPPadding").apply {
            init(Cipher.DECRYPT_MODE, keys.private, OAEPParameterSpec("SHA-1", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT))
        }
        fun open(name: String) = String(cipher.doFinal(Base64.getDecoder().decode(lookup[name].string)))
        assertEquals(card.pan, open("encryptedCardNumber"))
        assertEquals("2807", open("encryptedCardExpiry"))
        // The card itself never leaves in the clear.
        assertTrue(seen.none { card.pan in it.second })
    }

    @Test fun cancellingStopsBeforeTheCodeIsSent() {
        bank()
        assertEquals(BmlCardPayClient.PayResult.Cancelled, pay(Answers(null as String?)))
        assertEquals(BmlCardPayClient.PayResult.Cancelled, pay(Answers(channel = null)))
        assertTrue(seen.none { it.first == "POST /gateway" })
    }

    @Test fun reportsDeclinesAndRejectedCodes() {
        bank(verdict = "TRANSACTION_FAILED")
        assertEquals(BmlCardPayClient.PayResult.Failure("The bank declined the payment"), pay(Answers("1234")))
        bank()
        assertTrue((pay(Answers("1", "2")) as BmlCardPayClient.PayResult.Failure).message.startsWith("The bank rejected the code"))
        var calls = 0
        bank(verdict = "WAIT") { if (calls++ == 0) "[]" else """[{"customerVisibleDescription":"Insufficient funds"}]""" }
        assertEquals(BmlCardPayClient.PayResult.Failure("Insufficient funds"), pay(Answers("1234")))
    }

    @Test fun saysWhenAChargeIsUncertain() {
        fun failure(answers: Answers = Answers("1234")) = pay(answers) as BmlCardPayClient.PayResult.Failure
        bank(verdict = "WAIT")
        assertTrue("no verdict", failure().unknown)
        // A new bank each time, as one stays approved.
        fun broken(where: (String, String) -> Boolean, how: MockResponse) {
            bank(verdict = "WAIT")
            val normal = reply
            reply = { path, body -> if (where(path, body)) how else normal(path, body) }
        }
        broken({ path, _ -> path == "/gateway" }, MockResponse(500))
        assertTrue("lost after the check was passed on", failure().unknown)
        broken({ _, body -> "RATE_OPTIONS" in body }, MockResponse(500))
        assertTrue("lost while asking for the payment", failure().unknown)
        broken({ _, body -> "RATE_OPTIONS" in body }, html("""{"message":"No such currency"}""", 400))
        assertEquals(BmlCardPayClient.PayResult.Failure("No such currency"), failure())
        broken({ path, _ -> path == "/tds" }, MockResponse(500))
        assertFalse("the check never started", failure().unknown)
        broken({ path, _ -> path.startsWith("/acs") }, html("<form><input name=push></form>"))
        assertFalse("a check the app doesn't know", failure().unknown)
        broken({ path, _ -> "bin-lookup" in path }, MockResponse(500))
        assertFalse("lost before the card was sent", failure().unknown)
        bank(verdict = "TRANSACTION_FAILED")
        assertFalse("declined", failure().unknown)
    }

    @Test fun aLostStatusCheckDoesNotEndThePayment() {
        bank()
        val normal = reply
        var lost = 0
        reply = { path, body ->
            if ("POLL" in body && lost++ in 0..1) MockResponse(if (lost == 1) 502 else 403) else normal(path, body)
        }
        assertTrue(pay(Answers("1234")) is BmlCardPayClient.PayResult.Success)
        assertTrue(lost > 2)
    }

    @Test fun readsTheFormsAsABrowserDoes() {
        bank()
        val normal = reply
        reply = { path, body ->
            if (path == "/tds") html("<form action='acs?a=1&amp;b=2'><input name=creq value='a&#x2B;b&#x2F;c&#61;&#61;'></form>") else normal(path, body)
        }
        assertTrue(pay(Answers("1234")) is BmlCardPayClient.PayResult.Success)
        assertEquals("a+b/c==", fields(seen.first { it.first.startsWith("POST /acs") }.second)["creq"])
    }

    @Test fun findsADeclineBeforeTheCheck() {
        var calls = 0
        bank { if (calls++ == 0) "[]" else """[{"customerVisibleDescription":"Card not allowed"}]""" }
        val normal = reply
        reply = { path, body -> if ("next-action" in path) html("""{"action":"WAIT"}""") else normal(path, body) }
        assertEquals(BmlCardPayClient.PayResult.Failure("Card not allowed"), pay(Answers()))
    }

    @Test fun theStepsKeptHoldNothingPrivate() {
        bank()
        val client = BmlCardPayClient(origin, origin, pollMs = 5)
        runBlocking { client.pay((client.fetchPayPage(id) as BmlCardPayClient.PageResult.Ready).page, card, Answers("1234")) }
        assertTrue("code sent 200" in client.trace)
        for (secret in listOf(id, card.pan, card.cvv, card.holderName, "1234", "tok")) assertFalse(secret in client.trace)
    }

    @Test fun describesAPageWithoutItsValues() {
        val outline = AcsForm.outline("<form><input type=hidden name=creq value=secret><input id=pass value=1234></form><script></script>")
        assertEquals("forms 1, scripts 1, input:hidden:creq,input::pass", outline)
    }

    @Test fun reportsABlockedPage() = runBlocking {
        reply = { _, _ -> MockResponse(403) }
        assertEquals(BmlCardPayClient.PageResult.Blocked, BmlCardPayClient(origin, origin).fetchPayPage(id))
    }

    @Test fun findsTheTransactionId() {
        assertEquals(id, BmlCardPayClient.transactionId("https://bml.test/${id.uppercase()}?x=1"))
        assertNull(BmlCardPayClient.transactionId("https://bml.test/nope"))
        val bank = "https://${BmlCardPayClient.BML_HOST}"
        assertEquals(id, BmlCardPayClient.transactionAt("$bank/$id?t=x"))
        assertNull(BmlCardPayClient.transactionAt("https://bml.test/$id"))
        assertNull(BmlCardPayClient.transactionAt("https://example.com/?to=$bank/$id"))
        assertNull(BmlCardPayClient.transactionAt("$bank/other/$id"))
    }
}
