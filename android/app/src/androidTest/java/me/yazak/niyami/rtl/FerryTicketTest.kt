package me.yazak.niyami.rtl

import android.content.Intent
import androidx.activity.compose.setContent
import me.yazak.niyami.MainActivity
import me.yazak.niyami.support.NiyamiTheme
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import me.yazak.niyami.rtl.domain.Now
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Books with RTL's real sailings, while the test app answers holds and payments itself. */
@RunWith(AndroidJUnit4::class)
class FerryTicketTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    /** Time to look at each step: `-e pause 5000`. */
    private val pause = InstrumentationRegistry.getArguments().getString("pause")?.toLong() ?: 200

    private fun onMain(run: () -> Unit) {
        instrumentation.runOnMainSync(run)
        Thread.sleep(pause)
    }

    @Test
    fun bookingHoldsSeatsOnceAndGivesThemBackUnlessPaying() {
        val app = instrumentation.targetContext.applicationContext
        val start = Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val activity = instrumentation.startActivitySync(start) as MainActivity
        instrumentation.runOnMainSync { activity.setContent { NiyamiTheme { RtlApp(onClose = {}) } } }
        lateinit var model: RtlModel
        lateinit var form: FerryForm
        val services = RtlServices.get(app)
        val line = runBlocking { services.transport.line("atoll-ferry-740").line }
        val rules = runBlocking { services.ferries.rules() }
        // Ferries don't sail every day.
        val (date, journey) = runBlocking {
            (1L..8L).firstNotNullOf { ahead ->
                val day = LocalDate.now().plusDays(ahead)
                val found = services.ferries.journeys("143", "145", day, mapOf("101" to 1))
                found.firstOrNull { it.left > 0 }?.let { day to it }
            }
        }
        fun fill() {
            form.date = date
            form.choose(journey)
            form.step = FerryStep.PEOPLE
            form.change(0, form.people[0].copy(name = "Ann Ali", idNumber = "a111111"))
            form.email = "test@example.com"
            form.phone = "7771234"
        }
        onMain {
            model = ViewModelProvider(activity)[RtlModel::class.java]
            model.open(Screen.Ticket(line.id))
            form = model.ferryForm(line, rules, null)
            form.date = date
        }
        Thread.sleep(pause)
        onMain { form.choose(journey) }
        onMain { form.step = FerryStep.PEOPLE }
        onMain { assertEquals("nothing is typed yet", null, form.order(Now.get())) }
        SafeRtl.orders.clear()

        // Pressing twice must not hold or pay twice.
        onMain {
            fill()
            repeat(2) { model.order(form, checkNotNull(form.order(Now.get()))) }
        }
        val end = System.currentTimeMillis() + 20_000
        while (model.paymentUrl == null && System.currentTimeMillis() < end) Thread.sleep(100)
        assertEquals("https://example.com/pay", model.paymentUrl)
        assertEquals(listOf("hold", "pay"), SafeRtl.orders.map { it.substringBefore(" ") })
        // Leaving after that must not cancel what can have been paid.
        onMain { model.closePayment() }
        onMain { model.choose(Tab.MAP) }
        assertEquals(2, SafeRtl.orders.size)

        SafeRtl.orders.clear()
        onMain {
            model.open(Screen.Ticket(line.id))
            form = model.ferryForm(line, rules, null)
            fill()
            // Closed while the seats are being held.
            model.order(form, checkNotNull(form.order(Now.get())))
            model.choose(Tab.MAP)
        }
        Thread.sleep(1500)
        assertEquals("release 7", SafeRtl.orders.last())
        assertTrue(SafeRtl.orders.none { it.startsWith("pay") })
        activity.finish()
    }
}
