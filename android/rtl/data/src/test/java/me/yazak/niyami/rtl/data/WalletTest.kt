package me.yazak.niyami.rtl.data

import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import me.yazak.niyami.rtl.domain.BoughtTicket
import me.yazak.niyami.rtl.domain.Service
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

private const val DAY = 24 * 60 * 60 * 1000L

/** Laid out as RTL's bus ticket is, with made-up numbers. */
private val WORDS = listOf(
    PageText(370.0, 750.0, "Price:"), PageText(370.0, 728.0, "MVR 10.00"),
    PageText(370.0, 700.0, "Purchased On:"), PageText(370.0, 676.0, "12-29-2026 08:00:00"),
    PageText(140.0, 640.0, "991229000001"),
    PageText(120.0, 610.0, "Ticket Type"), PageText(370.0, 610.0, "Single Journey"),
    PageText(120.0, 584.0, "Trip Count"), PageText(370.0, 584.0, "1"),
    PageText(120.0, 558.0, "Validity"), PageText(370.0, 558.0, "From"), PageText(490.0, 558.0, "To"),
    PageText(370.0, 532.0, "Dec 29 2026"), PageText(370.0, 520.0, "08:00:00"),
    PageText(490.0, 532.0, "Jan 05 2027"), PageText(490.0, 520.0, "08:00:00"),
    PageText(120.0, 494.0, "Valid On:"), PageText(370.0, 494.0, "R15, R2, R4 "),
    PageText(126.0, 428.0, " * This ticket can be used 1 time"), PageText(126.0, 402.0, "* This ticket is valid for 7 days"),
    PageText(480.0, 20.0, "0000000000AB"),
)

class WalletTest {
    @get:Rule val folder = TemporaryFolder()
    private val asked = mutableListOf<String>()
    private var replies = ArrayDeque<ByteArray?>()
    private val pages = listOf(TicketPage(WORDS, listOf(byteArrayOf(1, 2, 3))))
    private var now = 100 * DAY

    private fun wallet() = PhoneWallet(
        folder.root,
        object : Http {
            override suspend fun send(url: String, body: String?, timeout: Long) = throw IOException()
            override suspend fun bytes(url: String, timeout: Long): ByteArray {
                asked += url
                return replies.removeFirstOrNull() ?: throw IOException()
            }
        },
        { pages },
        CoroutineScope(SupervisorJob() + Dispatchers.Unconfined),
        waits = listOf(0, 1, 1),
        now = { now },
    )

    private val pdf = "%PDF-1.4 test".toByteArray()
    private fun order(id: String = "0000000000AB") = BoughtTicket(id, Service.BUS, "R2", "#fff", "A route", "1 × Single", price = "MVR 10.00", boughtAt = now)
    private fun settle(done: () -> Boolean) {
        repeat(200) { if (done()) return else Thread.sleep(10) }
        throw AssertionError("Waited too long")
    }

    @Test fun `the address is the one that RTL's site makes`() {
        assertTrue(ticketAddress(Service.BUS, "000000000001").endsWith("/v1/export/busbookingticket/Z3kvZzBmRnlBTVJPMmQ4emZPdGJMdz09"))
        assertTrue("/ferriesticket/" in ticketAddress(Service.ATOLL_FERRY, "7"))
        assertTrue("/vesselbookingticket/" in ticketAddress(Service.HARBOUR_FERRY, "7"))
    }

    @Test fun `a ticket is read as it is printed`() {
        val pass = passesOf(pages).single()
        assertEquals("991229000001", pass.number)
        assertEquals("AQID", pass.code)
        assertEquals("Single Journey", pass.type)
        assertEquals("1", pass.trips)
        assertEquals("MVR 10.00", pass.price)
        assertEquals(listOf("R15", "R2", "R4"), pass.routes)
        assertEquals(7 * DAY, pass.until!! - pass.from!!)
        assertEquals("2026-12-29T03:00:00Z", java.time.Instant.ofEpochMilli(pass.from!!).toString())
        assertEquals(listOf("This ticket can be used 1 time", "This ticket is valid for 7 days"), pass.terms)
    }

    @Test fun `what is missing is not guessed`() {
        val pass = passesOf(listOf(TicketPage(listOf(PageText(1.0, 1.0, "991229000001")), listOf(byteArrayOf(1), byteArrayOf(2)))))
        assertEquals(listOf(null, null), pass.map { it.number })
        assertNull(pass.first().until)
        assertTrue(passesOf(listOf(TicketPage(WORDS, emptyList()))).isEmpty())
    }

    @Test fun `a paid ticket is fetched, also when RTL needs a moment, and survives a restart`() {
        val wallet = wallet()
        wallet.ordered(order())
        assertTrue("nothing is asked before it is paid", asked.isEmpty())
        replies = ArrayDeque(listOf(null, "<html>".toByteArray(), pdf))
        wallet.paid("0000000000AB")
        settle { wallet.fetching.value.isEmpty() }
        assertEquals(3, asked.size)
        wallet.paid("0000000000AB")
        assertEquals("only fetched once", 3, asked.size)
        val again = wallet().tickets.value.single()
        assertTrue(again.paid)
        assertEquals("991229000001", again.passes.single().number)
        assertNotNull(wallet().document("0000000000AB"))
        assertFalse(again.expired(again.until!!))
        assertTrue(again.expired(again.until!! + 1))
    }

    @Test fun `a ticket that can't be fetched stays paid and can be asked for again`() {
        val wallet = wallet()
        wallet.ordered(order())
        wallet.paid("0000000000AB")
        settle { wallet.fetching.value.isEmpty() }
        assertTrue(wallet.tickets.value.single().run { paid && passes.isEmpty() })
        replies.add(pdf)
        wallet.fetch("0000000000AB")
        settle { wallet.tickets.value.single().passes.isNotEmpty() }
    }

    @Test fun `old orders that were never paid are cleared, and paid ones kept`() {
        val wallet = wallet()
        wallet.ordered(order("old"))
        wallet.ordered(order("paid").copy(paid = true))
        now += 2 * DAY
        wallet.ordered(order("new"))
        assertEquals(listOf("new", "paid"), wallet.tickets.value.map { it.id })
    }

    @Test fun `a removed ticket leaves nothing behind`() {
        val wallet = wallet()
        wallet.ordered(order())
        replies.add(pdf)
        wallet.paid("0000000000AB")
        settle { wallet.fetching.value.isEmpty() }
        assertEquals(2, folder.root.listFiles()?.size)
        wallet.remove("0000000000AB")
        assertTrue(folder.root.listFiles().isNullOrEmpty())
        assertTrue(wallet.tickets.value.isEmpty())
    }
}
