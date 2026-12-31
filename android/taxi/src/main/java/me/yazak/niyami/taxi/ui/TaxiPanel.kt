package me.yazak.niyami.taxi.ui

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Chat
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.AccountBalanceWallet
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Call
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.CreditCard
import androidx.compose.material.icons.outlined.Flag
import androidx.compose.material.icons.outlined.LocalTaxi
import androidx.compose.material.icons.outlined.Schedule
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.TripOrigin
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimeInput
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.ceil
import me.yazak.niyami.support.Choice
import me.yazak.niyami.support.ChoiceList
import me.yazak.niyami.support.DateSheet
import me.yazak.niyami.support.DialogAction
import me.yazak.niyami.support.HomeButton
import me.yazak.niyami.support.HomeDialog
import me.yazak.niyami.support.HomeSheet
import me.yazak.niyami.support.HomeStyle
import me.yazak.niyami.support.HomeTheme
import me.yazak.niyami.support.Theme
import me.yazak.niyami.taxi.data.Driver
import me.yazak.niyami.taxi.data.TaxiTrip
import me.yazak.niyami.taxi.data.TripStage
import me.yazak.niyami.taxi.logic.money
import me.yazak.niyami.taxi.logic.reasonText

private val SHORT = DateTimeFormatter.ofPattern("EEE d MMM, HH:mm", Locale.ENGLISH)

/** Follows the open trip while the app is on screen, whatever else is open. */
@Composable
fun FollowTrip(model: TaxiModel) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val id = model.trip?.id
    LaunchedEffect(id, model.trip?.isOver, lifecycle) {
        if (id != null && model.trip?.isOver == false) lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) { model.follow() }
    }
}

/** What there is to do about a taxi, shown over the map or beside it. */
@Composable
fun TaxiPanel(model: TaxiModel, modifier: Modifier = Modifier) {
    LaunchedEffect(Unit) { model.findTrip() }
    HomeTheme { Column(modifier.fillMaxWidth()) {
        val trip = model.trip
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(bottom = 12.dp)) {
            when {
                model.identifying -> Identify(model)
                model.onMap -> OnMap(model)
                trip != null -> Trip(model, trip)
                model.search != null -> Searching(model)
                else -> Plan(model)
            }
        }
        if (!model.identifying && !model.onMap && trip == null && model.search == null) OrderButton(model)
    } }
}

@Composable
internal fun Title(text: String, modifier: Modifier = Modifier) =
    Text(text, modifier.semantics { heading() }, style = Theme.heading(18), color = HomeStyle.ink)

@Composable
internal fun Quiet(text: String, modifier: Modifier = Modifier) = Text(text, modifier, style = Theme.sans(14, FontWeight.Normal), color = HomeStyle.dim)

@Composable
internal fun Problem(text: String?, modifier: Modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
    if (text != null) {
        Text(
            text,
            modifier.semantics { liveRegion = LiveRegionMode.Polite },
            style = Theme.caption,
            color = HomeStyle.bad,
        )
    }
}

@Composable
internal fun MainButton(text: String, busy: Boolean, enabled: Boolean = true, modifier: Modifier = Modifier, onClick: () -> Unit) =
    HomeButton(text, modifier, enabled, busy, onClick)

@Composable
private fun OnMap(model: TaxiModel) {
    BackHandler(onBack = model::stopTapping)
    Column(Modifier.padding(16.dp), Arrangement.spacedBy(8.dp)) {
        Title("Tap the map")
        Quiet(model.tapped?.name ?: "Tap where ${placeLabel(model.choosing, model.places.size).lowercase()} should be.")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SecondButton("Cancel", Modifier.weight(1f), true, model::stopTapping)
            HomeButton("Use this place", Modifier.weight(1f), model.tapped != null, onClick = model::confirmTap)
        }
    }
}

internal fun placeLabel(index: Int, count: Int) = when (index) {
    0 -> "Pickup"
    count - 1 -> "Drop-off"
    else -> "Stop $index"
}

@Composable
private fun Plan(model: TaxiModel) {
    val ready = model.chosen != null
    Row(Modifier.padding(start = 16.dp, end = 4.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Title("Where to?", Modifier.weight(1f))
        if (model.places.any { it != null }) TextButton(model::startOver) { Text("Clear") }
        IconButton({ if (model.account == null) model.identify() else model.open(TaxiPage.ACCOUNT) }) { Icon(Icons.Outlined.AccountCircle, "Your taxi account") }
    }
    if (model.booked) Quiet("Your taxi is booked. A driver is assigned shortly before the time.", Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
    model.places.forEachIndexed { index, place ->
        val label = placeLabel(index, model.places.size)
        val isStop = index != 0 && index != model.places.lastIndex
        Row(
            Modifier.fillMaxWidth().clickable(onClickLabel = "Choose") { model.choose(index) }.heightIn(min = 48.dp).padding(start = 16.dp, end = 4.dp),
            Arrangement.spacedBy(12.dp),
            Alignment.CenterVertically,
        ) {
            val icon = if (index == 0) Icons.Outlined.TripOrigin else Icons.Outlined.Flag
            Icon(icon, null, Modifier.size(20.dp), tint = HomeStyle.dim)
            if (place == null) {
                Quiet(label, Modifier.weight(1f))
            } else {
                Text(place.name, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (isStop) IconButton({ model.removeStop(index) }) { Icon(Icons.Outlined.Close, "Remove $label") }
        }
    }
    if (ready) {
        Row(Modifier.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (model.places.size < MAX_PLACES) {
                TextButton(model::addStop) {
                    Icon(Icons.Outlined.Add, null, Modifier.padding(end = 6.dp).size(18.dp))
                    Text("Add a stop")
                }
            }
            WhenButton(model)
        }
        HorizontalDivider(Modifier.padding(vertical = 4.dp))
        val vehicles = model.vehicles
        when {
            model.account == null -> SeeFares(model)
            vehicles == null && model.error == null -> LinearProgressIndicator(Modifier.fillMaxWidth().padding(16.dp))
            vehicles?.isEmpty() == true -> Quiet("No taxis are available for this trip right now.", Modifier.padding(16.dp))
            else -> {
                val lowest = vehicles.orEmpty().minOfOrNull { it.fare }
                if (lowest != null) {
                    VehicleRow("Any available", "No model or luggage requirement", "from ${money(lowest)}", model.vehicle == null) { model.vehicle = null }
                }
                vehicles.orEmpty().forEach { type ->
                    VehicleRow(type.title, type.room, money(type.fare), type == model.vehicle) { model.vehicle = type }
                }
            }
        }
    }
    Problem(model.error)
    if (ready && model.account != null && model.vehicles.let { if (it == null) model.error != null else it.isEmpty() }) {
        FilledTonalButton(model::loadFares, Modifier.padding(horizontal = 16.dp)) { Text("Try again") }
    }
}

/** Always in view, below the types of taxi that scroll. */
@Composable
private fun OrderButton(model: TaxiModel) {
    val fare = model.fare.takeIf { model.chosen != null && model.account != null }
    if (fare != null) {
        val what = model.vehicle?.let { "${it.title} · ${money(fare)}" } ?: "any taxi · from ${money(fare)}"
        val action = if (model.time == null) "Order" else "Book"
        MainButton("$action $what", model.busy, modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
            model.order()
        }
    }
}

/** What is known without an account, and the way to the rest. */
@Composable
private fun SeeFares(model: TaxiModel) {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp)) {
        model.route?.let { Quiet(String.format(Locale.US, "%.1f km · about %d min", it.metres / 1000, ceil(it.seconds / 60).toInt())) }
        MainButton("See fares", false, model.error == null, onClick = model::identify)
    }
}

@Composable
private fun VehicleRow(title: String, room: String, fare: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().selectable(selected, role = Role.RadioButton, onClick = onClick).padding(horizontal = 16.dp, vertical = 6.dp),
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        RadioButton(selected, null)
        Icon(Icons.Outlined.LocalTaxi, null)
        Column(Modifier.weight(1f)) {
            Text(title)
            if (room.isNotEmpty()) Quiet(room)
        }
        Text(fare, fontWeight = FontWeight.SemiBold)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun WhenButton(model: TaxiModel) {
    var day by remember { mutableStateOf<LocalDate?>(null) }
    var choosing by remember { mutableStateOf(false) }
    val today = LocalDate.now(MALDIVES)
    val start = remember { LocalDateTime.now(MALDIVES).plusHours(4) }
    TextButton({ if (model.time == null) choosing = true else model.time = null }) {
        Icon(Icons.Outlined.Schedule, null, Modifier.padding(end = 6.dp).size(18.dp))
        Text(model.time?.format(SHORT) ?: "Now")
        if (model.time != null) Icon(Icons.Outlined.Close, "Order for now instead", Modifier.padding(start = 6.dp).size(16.dp))
    }
    if (choosing) DateSheet("Pickup day", "Next", start.toLocalDate(), today, onClose = { choosing = false }) { day = it }
    day?.let { chosen ->
        HomeSheet("Pickup time", { day = null }) {
            val clock = rememberTimePickerState(start.hour, 0, is24Hour = true)
            Quiet("Time in the Maldives.")
            TimeInput(clock, Modifier.align(Alignment.CenterHorizontally))
            HomeButton("Done") {
                model.time = chosen.atTime(clock.hour, clock.minute)
                model.clearError()
                day = null
            }
        }
    }
}

// --- The open trip -------------------------------------------------------------------

/** The order is being sent, again and again while every driver is busy. */
@Composable
private fun Searching(model: TaxiModel) {
    val search = model.search ?: return
    if (search.gaveUp) return NoDriverFound(model, model::stopSearch)
    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp), Arrangement.spacedBy(10.dp)) {
        Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
            Title("Searching for nearby drivers")
            Quiet(if (search.attempt == 1) search.places.last().name else "Every driver is busy. Trying again, ${search.attempt} of $TRIES.")
        }
        LinearProgressIndicator(Modifier.fillMaxWidth())
        Row(verticalAlignment = Alignment.CenterVertically) {
            Quiet("Fare", Modifier.weight(1f))
            Text(money(search.fare), fontWeight = FontWeight.SemiBold)
        }
        TextButton(model::stopSearch, Modifier.align(Alignment.CenterHorizontally), !search.stopping) {
            Text(if (search.stopping) "Cancelling…" else "Cancel")
        }
    }
}

@Composable
private fun NoDriverFound(model: TaxiModel, onBack: () -> Unit, onAgain: () -> Unit = model::searchAgain) {
    Column(Modifier.padding(16.dp), Arrangement.spacedBy(10.dp)) {
        Title("No driver nearby")
        Quiet("Malé Taxi found no free driver near your pickup. Search again in a moment, or go back to change the trip.")
        Problem(model.error, Modifier)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SecondButton("Go back", Modifier.weight(1f), !model.busy, onBack)
            HomeButton("Search again", Modifier.weight(1f), !model.busy, onClick = onAgain)
        }
    }
}

@Composable
private fun Trip(model: TaxiModel, trip: TaxiTrip) {
    if (trip.foundNobody) return NoDriverFound(model, model::planAgain, model::orderAgain)
    if (trip.stage == TripStage.SEARCHING && model.waitedLong) return NoDriverFound(model, model::goBack)
    var cancelling by rememberSaveable { mutableStateOf(false) }
    var paying by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp), Arrangement.spacedBy(10.dp)) {
        Column(Modifier.semantics { liveRegion = LiveRegionMode.Polite }) {
            Title(
                when (trip.stage) {
                    TripStage.SEARCHING -> "Searching for nearby drivers"
                    TripStage.ASSIGNED -> "Your driver is on the way"
                    TripStage.ARRIVED -> "Your driver is here"
                    TripStage.STARTED -> "On the way"
                    TripStage.COMPLETED -> if (trip.paid) "You have arrived" else "You have arrived. Please pay."
                    TripStage.CANCELLED -> if (trip.cancelledBy == "ended") "The trip has ended" else "The trip was cancelled"
                },
            )
            Quiet(trip.places.last().name)
        }
        if (trip.stage == TripStage.SEARCHING) LinearProgressIndicator(Modifier.fillMaxWidth())
        if (trip.stage == TripStage.CANCELLED) {
            Quiet(
                when (trip.cancelledBy) {
                    "driver" -> "The driver cancelled it."
                    "admin", "operator" -> "Malé Taxi cancelled it."
                    "ended" -> "Malé Taxi had already closed it. Your trips can show more."
                    else -> reasonText(trip.why) ?: "You can order another taxi."
                },
            )
        }
        val driver = trip.driver
        if (driver != null && trip.stage in TripStage.ASSIGNED..TripStage.STARTED) DriverRow(model, driver)
        if (trip.pin != null && trip.stage in TripStage.ASSIGNED..TripStage.ARRIVED) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Quiet("PIN to give the driver", Modifier.weight(1f))
                Text(trip.pin, style = Theme.heading(24))
            }
        }
        if (trip.fare != null && trip.stage != TripStage.CANCELLED) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Quiet(if (trip.paid) "Paid" else "Fare", Modifier.weight(1f))
                Text(money(trip.fare), fontWeight = FontWeight.SemiBold)
            }
        }
        Problem(model.error, Modifier)
        if (trip.canPay) MainButton("Pay", model.busy) { paying = true }
        if (trip.stage == TripStage.COMPLETED && trip.paid) Rate(model)
        if (trip.canCancel) TextButton({ cancelling = true }, Modifier.align(Alignment.CenterHorizontally), !model.busy) { Text("Cancel the trip") }
        // Without a fare there is nothing here to pay with, and no other way out.
        if (trip.stage == TripStage.COMPLETED && !trip.paid && trip.fare == null) OutlinedButton(model::closeTrip, Modifier.fillMaxWidth()) { Text("Close") }
        if (trip.stage == TripStage.CANCELLED) MainButton("Done", false, onClick = model::closeTrip)
    }
    if (cancelling && trip.canCancel) {
        CancelDialog(trip.stage == TripStage.SEARCHING, { cancelling = false }) {
            cancelling = false
            model.cancel(it)
        }
    }
    if (paying && trip.canPay) PayDialog(model, trip) { paying = false }
}

@Composable
private fun DriverRow(model: TaxiModel, driver: Driver) {
    val context = LocalContext.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(driver.name, style = Theme.sans(16, FontWeight.SemiBold))
                if (driver.rating != null) {
                    Icon(Icons.Filled.Star, "Rated", Modifier.padding(start = 8.dp, end = 2.dp).size(16.dp))
                    Quiet(driver.rating)
                }
            }
            Quiet(listOfNotNull(driver.plate, driver.car).joinToString(" · "))
        }
        IconButton({ model.open(TaxiPage.CHAT) }) { Icon(Icons.AutoMirrored.Outlined.Chat, "Message the driver") }
        if (driver.phone != null) {
            IconButton({
                try {
                    context.startActivity(Intent(Intent.ACTION_DIAL, "tel:${driver.phone.filter { it.isDigit() || it == '+' }}".toUri()))
                } catch (_: ActivityNotFoundException) {
                    // A tablet without a way to call. Messages still work.
                }
            }) { Icon(Icons.Outlined.Call, "Call the driver") }
        }
    }
}

private val REASONS = listOf(
    "Driver is taking too long", "Found alternative transport", "Driver is not responding", "Wrong vehicle type", "Other reason",
)

@Composable
private fun CancelDialog(searching: Boolean, onClose: () -> Unit, onCancel: (String) -> Unit) {
    if (searching) return HomeDialog(
        "Cancel the trip?", "No driver has taken it yet.",
        listOf(DialogAction("Cancel trip") { onCancel("Customer cancelled before driver assignment") }),
        cancel = "Keep trip", onCancel = onClose,
    )
    HomeDialog("Cancel the trip?", "Tell the driver why.", cancel = "Keep trip", onCancel = onClose) {
        ChoiceList(REASONS.map { Choice(it, it) }, onPick = onCancel)
    }
}

@Composable
private fun PayDialog(model: TaxiModel, trip: TaxiTrip, onClose: () -> Unit) {
    val fare = trip.fare ?: return
    val wallet = model.account?.wallet
    val hasEnough = wallet != null && wallet >= fare
    HomeSheet("Pay ${money(fare)}", onClose) {
        ChoiceList(
            listOf(
                Choice(true, "Card", rememberVectorPainter(Icons.Outlined.CreditCard)),
                Choice(
                    false, "Wallet", rememberVectorPainter(Icons.Outlined.AccountBalanceWallet),
                    if (wallet == null) null else if (hasEnough) money(wallet) else "${money(wallet)}, which is not enough",
                ),
            ),
        ) { byCard ->
            if (byCard || hasEnough) {
                onClose()
                if (byCard) model.payByCard() else model.payFromWallet()
            }
        }
        Quiet("To pay by QR, scan the code on the driver's screen with your BML app. It shows here once it is paid.")
    }
}

/** The quieter of two buttons side by side. */
@Composable
private fun SecondButton(text: String, modifier: Modifier, enabled: Boolean, onClick: () -> Unit) =
    OutlinedButton(onClick, modifier.heightIn(min = 52.dp), enabled) { Text(text, style = Theme.sans(16, FontWeight.Medium), color = HomeStyle.ink) }

@Composable
private fun Rate(model: TaxiModel) {
    var vehicle by rememberSaveable { mutableIntStateOf(5) }
    var driver by rememberSaveable { mutableIntStateOf(5) }
    var driving by rememberSaveable { mutableIntStateOf(5) }
    var manner by rememberSaveable { mutableIntStateOf(5) }
    var message by rememberSaveable { mutableStateOf("") }
    Stars("Clean vehicle", vehicle) { vehicle = it }
    Stars("Clean driver", driver) { driver = it }
    Stars("Driving", driving) { driving = it }
    Stars("Communication", manner) { manner = it }
    OutlinedTextField(message, { message = it }, Modifier.fillMaxWidth(), label = { Text("Message (optional)") }, maxLines = 3)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        SecondButton("Skip", Modifier.weight(1f), !model.busy, model::closeTrip)
        HomeButton("Send rating", Modifier.weight(1f), !model.busy, onClick = { model.rate(vehicle, driver, driving, manner, message.trim()) })
    }
}

@Composable
private fun Stars(label: String, value: Int, onChange: (Int) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f))
        for (star in 1..5) {
            IconButton({ onChange(star) }, Modifier.size(40.dp)) {
                Icon(if (star <= value) Icons.Filled.Star else Icons.Outlined.StarOutline, "$label: $star of 5")
            }
        }
    }
}
