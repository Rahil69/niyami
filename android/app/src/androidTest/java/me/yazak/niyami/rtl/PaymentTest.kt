package me.yazak.niyami.rtl

import android.content.Intent
import androidx.activity.compose.setContent
import me.yazak.niyami.MainActivity
import me.yazak.niyami.support.NiyamiTheme
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import me.yazak.niyami.rtl.domain.TicketOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class PaymentTest {
    @Test
    fun orderingOnceShowsThePaymentUntilItEnds() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val app = instrumentation.targetContext.applicationContext
        // Other tests use the same app.
        SafeRtl.orders.clear()

        val start = Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val activity = instrumentation.startActivitySync(start) as MainActivity
        instrumentation.runOnMainSync { activity.setContent { NiyamiTheme { RtlApp(onClose = {}) } } }
        lateinit var model: RtlModel
        instrumentation.runOnMainSync {
            model = ViewModelProvider(activity)[RtlModel::class.java]
            // Pressing twice must not order twice.
            model.open(Screen.Ticket("bus-133"))
            repeat(2) { model.order(TicketOrder("bus-133", "201", 1, "test@example.com")) }
        }
        fun <T : Any> waitFor(what: String, find: () -> T?): T {
            val end = System.currentTimeMillis() + 30_000
            while (System.currentTimeMillis() < end) {
                var found: T? = null
                instrumentation.runOnMainSync { found = find() }
                found?.let { return it }
                Thread.sleep(100)
            }
            throw AssertionError("Waited too long for $what")
        }
        val page = waitFor("the payment page") {
            activity.window.decorView.webView()?.takeIf { it.progress == 100 && it.url == "https://example.com/pay" }
        }
        assertEquals(null, model.paid)
        // The wallet may still be asking for the ticket of an earlier test.
        val orders = SafeRtl.orders.filter { it != "ticket" }
        assertEquals("$orders", 2, orders.size)
        assertEquals(
            """{"routeCode":"133","productCode":"201","ticketCount":1,"email":"test@example.com","deviceType":1}""",
            orders.first(),
        )
        assertFalse(model.ordering)
        assertEquals(null, model.orderError)

        // RTL's site is where the bank returns to.
        instrumentation.runOnMainSync { page.evaluateJavascript("location.href = 'https://rtl.mv/#/payment/success'", null) }
        assertEquals(true, waitFor("the end of the payment") { model.paid })
        waitFor("the page to close") { true.takeIf { activity.window.decorView.webView() == null } }
        instrumentation.runOnMainSync { model.closePayment() }
        assertEquals(null, model.paymentUrl)
        assertEquals(Screen.Home(), model.screen)
        activity.finish()
    }
}

private fun View.webView(): WebView? = when (this) {
    is WebView -> this
    is ViewGroup -> (0 until childCount).firstNotNullOfOrNull { getChildAt(it).webView() }
    else -> null
}
