package me.yazak.niyami

import kotlinx.coroutines.runBlocking
import me.yazak.niyami.engine.BmlCardPayClient
import me.yazak.niyami.engine.BmlThreeDSDelegate
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.*
import org.junit.Test

class BankTest {
    private val details = BmlCardPayClient.Card("0000000000000000", "01", "30", "000", "Test")

    private fun answers(code: String? = "000000") =
        object : BmlThreeDSDelegate {
            override suspend fun chooseChannel(options: List<BmlCardPayClient.Channel>) = "email"

            override suspend fun enterOtp(retry: Boolean) = code
        }

    private fun open(fixture: BankFixture) =
        Bank(fixture.client, askEvery = 1).also { runBlocking { it.loadAt(fixture.gateway.toHttpUrl()) } }

    @Test
    fun explicitDeclineStopsBeforeAnIssuerChallenge() = runBlocking {
        val fixture = BankFixture().apply { decline = true }
        val bank = open(fixture)
        val failure = runCatching { bank.pay(details, answers()) }.exceptionOrNull()
        assertTrue("$failure", failure is PaymentDeclined)
        assertFalse(fixture.steps.contains("/start"))
    }

    @Test
    fun theCheckRunsInOrderAndLeavesTheReturnToTheBrowser() = runBlocking {
        val fixture = BankFixture()
        val bank = open(fixture)
        assertEquals("MVR 1,687.00", bank.total)
        bank.pay(details, answers())
        assertEquals(
            listOf("/challenge", "/code", "/verify", "/result"),
            fixture.steps.filter { it in setOf("/challenge", "/code", "/verify", "/result") },
        )
        // The airline hears of it once, from the browser with the booking.
        assertFalse(fixture.steps.contains("/${fixture.id}"))
        assertEquals("${fixture.gateway}?wait=1", bank.returnUrl)
    }

    @Test
    fun cancellingTheCodeChargesNothing() = runBlocking {
        val fixture = BankFixture()
        val failure = runCatching { open(fixture).pay(details, answers(code = null)) }.exceptionOrNull()
        assertTrue("$failure", failure is PaymentDeclined)
        assertFalse(fixture.steps.contains("/result"))
    }

    @Test
    fun somethingPaidIsNeverPaidAgain() = runBlocking {
        val fixture = BankFixture()
        val bank = open(fixture)
        fixture.paidOnArrival = true
        bank.pay(details, answers())
        assertTrue(fixture.steps.none { "public-client" in it })
    }
}
