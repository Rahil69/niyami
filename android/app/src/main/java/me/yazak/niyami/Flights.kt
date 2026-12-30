package me.yazak.niyami

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.People
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import me.yazak.niyami.support.*

private val TILE_DATE = DateTimeFormatter.ofPattern("d-M-yy")

/** "Malé City (MLE)" is only Malé here, as its code is above it. */
internal fun cityName(airport: String?) = airport?.replace(Regex("""\s*\([^)]*\)"""), "")?.removeSuffix(" City")?.trim()?.ifEmpty { null }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Search(b: Booking) {
    var dialog by remember { mutableStateOf("") }
    val ready = b.airports.isNotEmpty()
    val calendar = rememberVectorPainter(Icons.Outlined.CalendarMonth)
    RoutePicker(
        TripEnd("From", b.from, cityName(b.airports[b.from])) { if (ready) dialog = "From" },
        TripEnd("To", b.to, cityName(b.airports[b.to])) { if (ready) dialog = "To" },
        "Swap",
    ) {
        if (b.from in b.routes[b.to].orEmpty()) {
            val temp = b.from
            b.from = b.to
            b.to = temp
        }
    }
    val depart = if (b.departPicked) b.date.format(TILE_DATE) else "Departure"
    Column {
        OptionTiles {
            TripTile(b.round, "One way", "Return") { b.round = !b.round }
            OptionTile(
                rememberVectorPainter(Icons.Outlined.People),
                b.counts.sum().let { if (it == 1) "1 Person" else "$it People" },
            ) {
                dialog = "Travellers"
            }
            if (!b.round) OptionTile(calendar, depart) { dialog = "Departure" }
        }
        AnimatedVisibility(b.round) {
            Box(Modifier.padding(top = 12.dp)) {
                DatesCard(calendar, depart, if (b.returnPicked) b.end.format(TILE_DATE) else "Return", { dialog = "Departure" }) { dialog = "Return" }
            }
        }
    }
    Box(Modifier.morph("action")) {

        when {
            ready -> Action("Search Flights", b.to in b.destinations && b.nationality.length == 2) {
                // Never searches for a day that nobody chose.
                when {
                    !b.departPicked -> dialog = "Departure"
                    b.round && !b.returnPicked -> dialog = "Return"
                    else -> b.search()
                }
            }
            b.unreachable -> Action("Try again") { b.open() }
            else -> Action("Connecting to Maldivian…", false) {}
        }
    }
    if (b.unreachable) Text("Can't reach Maldivian. Check your connection.", color = Dim, fontSize = 14.sp)
    YourFlights(b.tickets.all)
    if (dialog == "Departure")
        DateSheet("Departure", "Done", b.date, LocalDate.now(), onClose = { dialog = "" }, onChange = b::departOn)
    else if (dialog == "Return")
        DateSheet("Return", "Done", maxOf(b.end, b.date), b.date, onClose = { dialog = "" }, onChange = b::returnOn)
    else if (dialog.isNotEmpty())
        ModalBottomSheet(
            onDismissRequest = { dialog = "" },
            containerColor = Paper,
            sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        ) {
            Column(
                Modifier.fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .padding(bottom = 24.dp)
                    .imePadding()
            ) {
                Line {
                    Title(dialog, 20)
                    TextButton({ dialog = "" }) {
                        Text(if (dialog == "Travellers") "Done" else "Cancel")
                    }
                }
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    if (dialog == "Travellers") {
                        listOf("Adults", "Children", "Infants").forEachIndexed { i, name ->
                            Line {
                                Text(name, Modifier.weight(1f))
                                IconButton(
                                    {
                                        b.counts[i]--
                                        b.counts[2] = minOf(b.counts[0], b.counts[2])
                                    },
                                    enabled = b.counts[i] > (if (i == 0) 1 else 0),
                                ) {
                                    Icon(Icons.Default.Remove, "Remove $name")
                                }
                                Text("${b.counts[i]}")
                                IconButton(
                                    { b.counts[i]++ },
                                    enabled = b.counts[i] < listOf(9, 8, b.counts[0])[i],
                                ) {
                                    Icon(Icons.Default.Add, "Add $name")
                                }
                            }
                        }
                        OutlinedTextField(
                            b.nationality,
                            { b.nationality = it.filter(Char::isLetter).uppercase().take(2) },
                            label = { Text("Nationality") },
                        )
                    } else {
                        var query by remember { mutableStateOf("") }
                        OutlinedTextField(
                            query,
                            { query = it },
                            label = { Text("Search airports") },
                        )
                        val options =
                            if (dialog == "From") b.routes.keys.sortedBy { b.airports[it] }
                            else b.destinations
                        options
                            .filter { "$it ${b.airports[it]}".contains(query, true) }
                            .forEach { code ->
                                Text(
                                    "$code    ${b.airports[code]}",
                                    Modifier.fillMaxWidth()
                                        .clickable {
                                            if (dialog == "From") {
                                                b.from = code
                                                if (b.to !in b.destinations)
                                                    b.to = b.destinations.firstOrNull().orEmpty()
                                            } else b.to = code
                                            dialog = ""
                                        }
                                        .padding(vertical = 15.dp),
                                )
                            }
                    }
                }
            }
        }
}

@Composable
fun Results(b: Booking) {
    if (b.offers.isEmpty()) {
        Title("No flights")
        Text(
            if (b.engine.page == "FDCT") "No flights on that date. Try another day."
            else "The engine returned ${b.engine.page} with no priced offers."
        )
        return
    }
    Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(10.dp)) {
        listOf("Stops", "Airlines", "Cabin Class", "Times").forEach {
            Text(
                "$it  ⌄",
                Modifier.background(Paper, CircleShape).padding(16.dp, 10.dp),
                fontSize = 14.sp,
            )
        }
    }
    if (b.round) Text("Return bookings are unavailable.")
    b.offers.forEachIndexed { i, fare ->
        FareCard(b, fare, strong = i == 0, open = { b.select(fare) }.takeIf { !b.round && fare.flight.isNotBlank() })
    }
}

/** A fare as a boarding pass. */
@Composable
fun FareCard(b: Booking, fare: Fare, strong: Boolean, open: (() -> Unit)? = null) {
        val colors =
            if (strong) listOf(Color(0xff8e95f2), Color(0xff6670ec)) else listOf(Paper, Paper)
        CompositionLocalProvider(LocalContentColor provides if (strong) Paper else Ink) {
            Row(
                Modifier.fillMaxWidth()
                    .clip(Round)
                    .background(Brush.linearGradient(colors))
                    .drawWithContent {
                        drawContent()
                        val x = size.width - 92.dp.toPx()
                        val inset = 14.dp.toPx()
                        drawLine(
                            if (strong) Paper.copy(alpha = .4f) else Gray,
                            Offset(x, inset),
                            Offset(x, size.height - inset),
                            strokeWidth = 1.dp.toPx(),
                            pathEffect =
                                PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())),
                        )
                        drawCircle(Gray, 9.dp.toPx(), Offset(x, 0f))
                        drawCircle(Gray, 9.dp.toPx(), Offset(x, size.height))
                    }
                    .then(if (open == null) Modifier else Modifier.clickable(onClick = open))
                    .padding(vertical = 18.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(
                    Modifier.weight(1f).padding(horizontal = 18.dp),
                    Arrangement.spacedBy(12.dp),
                ) {
                    Line {
                        Title(b.from, 24)
                        Icon(Icons.Default.Flight, null, Modifier.rotate(90f))
                        Title(b.to, 24)
                    }
                    Line {
                        listOf(b.from, b.to).forEach {
                            Text(
                                b.airports[it].orEmpty(),
                                Modifier.weight(1f),
                                fontSize = 12.sp,
                                maxLines = 1,
                                textAlign =
                                    if (it == b.from) androidx.compose.ui.text.style.TextAlign.Start
                                    else androidx.compose.ui.text.style.TextAlign.End,
                            )
                        }
                    }
                    val stroke = if (strong) Paper.copy(alpha = .4f) else Gray
                    Canvas(Modifier.fillMaxWidth().height(1.dp)) {
                        drawLine(
                            stroke,
                            androidx.compose.ui.geometry.Offset.Zero,
                            androidx.compose.ui.geometry.Offset(size.width, 0f),
                            strokeWidth = 1.dp.toPx(),
                            pathEffect =
                                PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())),
                        )
                    }
                    Line {
                        Column {
                            Text("Price", fontSize = 12.sp)
                            Title(fare.price, 16)
                        }
                        Column(horizontalAlignment = Alignment.End) {
                            Text("Class", fontSize = 12.sp)
                            Title("Economy", 16)
                        }
                    }
                }
                Column(
                    Modifier.width(92.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        Icons.Default.Flight,
                        null,
                        Modifier.size(40.dp)
                            .background(if (strong) Paper.copy(alpha = .22f) else Wash, CircleShape)
                            .padding(10.dp)
                            .rotate(90f),
                    )
                    Title("Maldivian", 11)
                    if ((fare.seats.toIntOrNull() ?: 6) <= 5)
                        Text("${fare.seats} left", fontSize = 11.sp)
                }
            }
        }
}

@Composable
private fun FlightCard(ticket: FlightTicket, modifier: Modifier = Modifier, open: (() -> Unit)? = null) =
    WalletCard(
        ticket.airline,
        when {
            !ticket.confirmed -> "NOT CONFIRMED"
            ticket.date < LocalDate.now() -> "FLOWN"
            else -> "ACTIVE"
        },
        rememberVectorPainter(Icons.Default.Flight),
        ticket.from to ticket.to,
        ticket.cityFrom to ticket.cityTo,
        "Date" to ticket.day,
        "Booking" to ticket.reference,
        modifier,
        turn = 90f,
        onClick = open,
    )

// The wallet with the booked flights. It opens a sheet with all of them, and each opens there.
@Composable
internal fun YourFlights(kept: List<FlightTicket>) {
    // The next flight comes first, and those that are over last.
    val all = LocalDate.now().let { today -> kept.sortedWith(compareBy<FlightTicket> { it.date < today }.thenBy { it.date }) }
    var listing by remember { mutableStateOf(false) }
    var opened by remember { mutableStateOf<FlightTicket?>(null) }
    val plane = rememberVectorPainter(Icons.Default.Flight)
    Wallet(
        all.map { WalletTicket(it.from to it.to, it.cityFrom to it.cityTo, it.day, plane, turn = 90f) },
        "Your tickets, ${all.size}",
        "No tickets yet" to "Your booked flights appear here.",
        Modifier.padding(top = 12.dp),
        { listing = true }.takeIf { all.isNotEmpty() },
    )
    if (listing && opened == null)
        ChoiceSheet("Your tickets", "Close", { listing = false }) {
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp),
                Arrangement.spacedBy(12.dp),
            ) {
                all.forEach { FlightCard(it, Modifier.fillMaxWidth()) { opened = it } }
            }
        }
    val ticket = opened ?: return
    ChoiceSheet("Ticket", "Back", { opened = null }) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp),
            Arrangement.spacedBy(20.dp),
            Alignment.CenterHorizontally,
        ) {
            FlightCard(ticket)
            Column(Modifier.background(Gray, Round).padding(18.dp), Arrangement.spacedBy(12.dp)) {
                listOfNotNull(
                        "Passenger fare" to ticket.price,
                        "Booking reference" to ticket.reference,
                        "Date" to ticket.day,
                        ("Status" to "Paid, not confirmed yet").takeUnless { ticket.confirmed },
                    )
                    .forEach { (label, value) ->
                        Line {
                            Text(label, color = Dim)
                            Text(value, fontWeight = FontWeight.SemiBold)
                        }
                    }
            }
            Action("Done") { opened = null }
        }
    }
}
