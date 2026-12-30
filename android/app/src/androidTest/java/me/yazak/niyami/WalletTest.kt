package me.yazak.niyami

import androidx.activity.ComponentActivity
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import java.time.LocalDate
import me.yazak.niyami.support.NiyamiTheme
import org.junit.Rule
import org.junit.Test

class WalletTest {
    @get:Rule val ui = createAndroidComposeRule<ComponentActivity>()

    private fun ticket(to: String) =
        FlightTicket("MLE", to, "Male", "City $to", "Maldivian", "REF$to", LocalDate.of(2027, 1, 5), "MVR 1,687", true)

    @Test
    fun theWalletShowsTheNextTicketAndOpensAllOfThem() {
        val all = mutableStateListOf<FlightTicket>()
        ui.setContent { NiyamiTheme { YourFlights(all) } }
        ui.onNodeWithText("No tickets yet").assertIsDisplayed()
        ui.onNodeWithText("Your booked flights appear here.").assertIsDisplayed()
        ui.onNodeWithContentDescription("Your tickets, 0").assertHasNoClickAction()

        ui.runOnIdle { all += listOf(ticket("GAN"), ticket("HAQ"), ticket("FVM")) }
        ui.onNodeWithText("No tickets yet").assertDoesNotExist()
        ui.onNodeWithText("GAN", useUnmergedTree = true).assertIsDisplayed()
        ui.onNodeWithText("HAQ", useUnmergedTree = true).assertDoesNotExist()
        ui.onNodeWithText("FVM", useUnmergedTree = true).assertDoesNotExist()

        ui.onNodeWithContentDescription("Your tickets, 3").performClick()
        listOf("REFGAN", "REFHAQ", "REFFVM").forEach { ui.onNodeWithText(it).performScrollTo().assertIsDisplayed() }
        ui.onNodeWithText("REFFVM").performClick()
        ui.onNodeWithText("Booking reference").assertExists()
        ui.onNodeWithText("Done").performScrollTo().performClick()
        // Back to the list.
        ui.onNodeWithText("REFHAQ").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun theNextFlightIsInFront() {
        val today = LocalDate.now()
        ui.setContent {
            NiyamiTheme {
                YourFlights(listOf(ticket("GAN").copy(date = today.plusDays(9)), ticket("HAQ").copy(date = today.minusDays(1)), ticket("FVM").copy(date = today.plusDays(2))))
            }
        }
        ui.onNodeWithText("FVM", useUnmergedTree = true).assertIsDisplayed()
        ui.onNodeWithContentDescription("Your tickets, 3").performClick()
        ui.onNodeWithText("FLOWN").performScrollTo().assertIsDisplayed()
        ui.onAllNodesWithText("ACTIVE").assertCountEquals(2)
    }
}
