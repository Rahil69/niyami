package me.yazak.niyami.rtl

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import me.yazak.niyami.support.NiyamiTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class SheetScreenTest {
    @get:Rule val ui = createAndroidComposeRule<ComponentActivity>()
    private var closed = 0
    private var flights = 0

    // The map moves its buses all the time, so that the page is never idle by itself.
    private fun settle() {
        ui.mainClock.advanceTimeBy(2_000)
        ui.waitForIdle()
    }

    private fun top() = ui.onNodeWithText("Book a bus").getUnclippedBoundsInRoot().top

    private fun swipeTitle(by: Float) {
        ui.onNodeWithText("Book a bus").performTouchInput { swipe(center, center.copy(y = center.y + by * density), 200) }
        settle()
    }

    private fun back() {
        ui.runOnUiThread { ui.activity.onBackPressedDispatcher.onBackPressed() }
        settle()
    }

    @Test
    fun taxisSayThatTheyAreNotBookableYet() {
        ui.mainClock.autoAdvance = false
        ui.setContent { NiyamiTheme { RtlApp(onClose = {}, onFlights = {}) } }
        settle()
        ui.onNodeWithText("Taxi").performClick()
        settle()
        ui.onNodeWithText("Book a taxi").assertIsDisplayed()
        ui.onNodeWithText("Taxis aren't here yet").assertIsDisplayed()
        ui.onNodeWithContentDescription("Search route, stop or island").assertDoesNotExist()
        ui.onNodeWithText("Bus").performClick()
        settle()
        ui.onNodeWithText("Book a bus").assertIsDisplayed()
        ui.onNodeWithText("Taxis aren't here yet").assertDoesNotExist()
    }

    @Test
    fun busesAndFerriesArePagesOfTheirOwn() {
        ui.runOnUiThread {
            val model = androidx.lifecycle.ViewModelProvider(ui.activity)[RtlModel::class.java]
            model.open(Screen.Route("bus-133"))
            // The same page is where it was left, and another starts from its search.
            model.openPage(Mode.BUSES)
            assertEquals(Screen.Route("bus-133"), model.screen)
            model.openPage(Mode.FERRIES)
            assertEquals(Screen.Home(), model.screen)
        }
        ui.mainClock.autoAdvance = false
        ui.setContent { NiyamiTheme { RtlApp(onClose = {}, onFlights = {}) } }
        settle()
        ui.onNodeWithText("Book a ferry").assertIsDisplayed()
        ui.onNodeWithText("RTL").assertDoesNotExist()
    }

    @Test
    fun theSheetSwipesBetweenItsStopsAndLeadsBackToFlights() {
        ui.mainClock.autoAdvance = false
        ui.setContent { NiyamiTheme { RtlApp(onClose = { closed++ }, onFlights = { flights++ }) } }
        settle()
        val half = top()

        swipeTitle(-200f)
        val full = top()
        assertTrue("$full is not above $half", full < half)
        // Back lowers it before it leaves.
        back()
        assertEquals(half.value, top().value, 1f)
        assertEquals(0, closed)

        swipeTitle(120f)
        assertTrue("${top()} is not below $half", top() > half)
        ui.onNodeWithText("Ferry").assertIsDisplayed()

        // For those who can't swipe.
        ui.onNodeWithContentDescription("Show more").performClick()
        settle()
        assertEquals(half.value, top().value, 1f)
        ui.onNodeWithContentDescription("Show more").performClick()
        settle()
        assertEquals(full.value, top().value, 1f)
        ui.onNodeWithContentDescription("Show less").performClick()
        settle()
        assertEquals(half.value, top().value, 1f)

        ui.onNodeWithText("Flights").performClick()
        settle()
        assertEquals(1, flights)
        back()
        assertEquals(1, closed)
    }
}
