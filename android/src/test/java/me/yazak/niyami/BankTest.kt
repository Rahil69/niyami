package me.yazak.niyami

import kotlinx.coroutines.runBlocking
import okhttp3.Request
import org.junit.Assert.*
import org.junit.Test

class BankTest {
    @Test
    fun explicitDeclineStopsBeforeAnIssuerChallenge() = runBlocking {
        val fixture = BankFixture().apply { decline = true }
        val bank = Bank("test", fixture.client)
        bank.begin(Request.Builder().url("https://book.maldivian.aero/book").build())
        val failure =
            runCatching {
                    bank.pay(fixture.card, "0130", "000", "Test", 1080, 1920) { _, _ ->
                        error("Unexpected challenge")
                    }
                }
                .exceptionOrNull()
        assertTrue(failure is PaymentDeclined)
        assertFalse(fixture.steps.contains("/start"))
    }

    @Test
    fun signedHandoffAndChallengeStayInTheExpectedOrder() = runBlocking {
        with(BankFixture()) {
            val bank = Bank("test", client)
            bank.begin(Request.Builder().url("https://book.maldivian.aero/book").build())
            assertEquals("MVR 1687.00", bank.total)
            bank.pay(card, "0130", "000", "Test", 1080, 1920) { options, retry ->
                assertFalse(retry)
                if (options.isEmpty()) "000000" else "email"
            }
            assertEquals(
                listOf("/challenge", "/code", "/verify", "/result"),
                steps.filter { it in setOf("/challenge", "/code", "/verify", "/result") },
            )
            assertEquals("$gateway?wait=1", bank.returnUrl)
        }
    }
}
