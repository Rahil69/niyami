package me.yazak.niyami

import java.security.KeyPairGenerator
import java.util.Base64
import okhttp3.*
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.junit.Assert.*

class BankFixture {
    var paidOnArrival = false
    var rejectFirstCode = false
    var decline = false
    val key =
        KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair().public
    val pem = Base64.getEncoder().encodeToString(key.encoded)
    val id = "0123456789abcdef01234567"
    val gateway = "https://transaction.merchants.bankofmaldives.com.mv/$id"
    val card = "0000000000000000"
    val steps = mutableListOf<String>()
    val client =
        OkHttpClient.Builder().addInterceptor { chain ->
            // All requests terminate here. Never open a socket during payment tests.
            val req = chain.request()
            val path =
                if (req.url.encodedPath.contains("/BookTripPlan.action;")) "/book"
                else req.url.encodedPath
            val body = Buffer().apply { req.body?.writeTo(this) }.readUtf8()
            assertFalse(body.contains(card))
            if (req.url.encodedPath.contains("/BookTripPlan.action;")) {
                assertTrue(body.contains("PAGE_TICKET=hold"))
                assertTrue(body.contains("REC_LOC=TEST01"))
                assertTrue(body.contains("PAYMENT_TYPE=EXT"))
            }
            val response =
                Response.Builder().request(req).protocol(Protocol.HTTP_1_1).code(200).message("OK")
            val text =
                when (path) {
                    "/book" ->
                        """<form action="https://maldivian.aero/EXTMPI/payment.action"><input name="ENC" value="signed"></form>"""
                    "/EXTMPI/payment.action" -> {
                        assertEquals("ENC=signed", body)
                        """<form action="/agree"><input id="terms_agree" name="terms_agree"></form>"""
                    }
                    "/agree" -> {
                        assertEquals("terms_agree=on", body)
                        response.code(302).header("Location", gateway)
                        ""
                    }
                    "/$id/paynow" ->
                        if (paidOnArrival)
                            """<script>window.appData = {"transaction":{"state":"CONFIRMED"}}</script>"""
                        else
                            """<script>window.appData = {"transaction":{"payerSession":"test","amount":168700,"currency":"MVR"},"merchant":{"tradingName":"Test"},"pomeloJsProviders":["mpgs"],"pomeloJsKey":"key"}</script>"""
                    "/transactions/$id" -> "{}"
                    "/public-client/credentials/$id" ->
                        """{"publicKey":{"publicKeyPem":"$pem","publicKeyId":"key"}}"""
                    "/public-client/bin-lookup/$id" -> {
                        assertTrue(body.contains("encryptedCardNumber"))
                        """{"tokenId":"token"}"""
                    }
                    "/public-client/transactions/next-action" ->
                        when {
                            decline -> """{"action":"TRANSACTION_FAILED"}"""
                            body.contains("RATE_OPTIONS") -> """{"action":"THREEDS"}"""
                            body.contains("THREEDS") ->
                                """{"3dsUrl":"https://bank.example/start"}"""
                            body.contains("POLL") -> """{"action":"TRANSACTION_CONFIRMED"}"""
                            else -> error("Unexpected action")
                        }
                    "/start" -> """<form action="/challenge"></form>"""
                    "/challenge" ->
                        """<form action="/code"><input name="destValue" value="mobile"><input name="destValue" value="email"></form>"""
                    "/code" -> {
                        assertTrue(body.contains("destValue=email"))
                        """<form action="/verify"><input name="otpValue"></form>"""
                    }
                    "/verify" -> {
                        assertTrue(body.contains("otpValue=000000"))
                        if (rejectFirstCode && "/verify" !in steps)
                            """<form action="/verify"><input name="otpValue"></form>"""
                        else """<form action="/result"><input name="cres" value="ok"></form>"""
                    }
                    "/result" -> "OK"
                    else -> error("Unexpected request")
                }
            steps.add(path)
            response.body(text.toResponseBody()).build()
        }
}
