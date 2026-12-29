package me.yazak.niyami.rtl

import android.content.Intent
import me.yazak.niyami.MainActivity
import androidx.activity.compose.setContent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import me.yazak.niyami.rtl.domain.FerryTrip
import me.yazak.niyami.rtl.domain.Leg
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class WordsTest {
    @Test
    fun waitsAndDaysAreWrittenShort() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val start = Intent(instrumentation.targetContext, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val activity = instrumentation.startActivitySync(start) as MainActivity
        val trip = FerryTrip(listOf("SUN", "TUE"), "2026-10-01", listOf(Leg("a", "07:00", "b", "12:10")))
        val written = mutableListOf<String>()
        val done = CountDownLatch(1)
        instrumentation.runOnMainSync {
            activity.setContent {
                val words = listOf(0, 59, 60, 61).map { waitText(it) } + daysText(listOf(trip))
                if (written.isEmpty()) written += words
                done.countDown()
            }
        }
        assertTrue(done.await(20, TimeUnit.SECONDS))
        assertEquals(listOf("Now", "59 min", "1 h", "1 h 1 min", "Sun, Tue"), written)
        activity.finish()
    }
}
