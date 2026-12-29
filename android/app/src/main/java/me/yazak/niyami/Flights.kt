package me.yazak.niyami

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.ConfirmationNumber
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

private data class Island(
    val code: String,
    val name: String,
    val area: String,
    val price: String,
    val detail: String,
    val a: Long,
    val b: Long,
)

private val islands =
    listOf(
        Island(
            "GAN",
            "Addu",
            "Seenu Atoll",
            "1,290",
            "4.8  ·  1h 30m",
            0xff6fd0e0,
            0xffbfe9dd,
        ),
        Island(
            "HAQ",
            "Hanimaadhoo",
            "Haa Dhaalu",
            "1,150",
            "4.7  ·  1h 10m",
            0xff7ec8c0,
            0xffe7e3c9,
        ),
        Island("FVM", "Fuvahmulah", "Gnaviyani", "1,420", "4.9  ·  1h 25m", 0xff5fb9d6, 0xffcfe9d2),
        Island("DRV", "Dharavandhoo", "Baa Atoll", "990", "4.8  ·  25m", 0xff86d2c4, 0xfff0e4c4),
    )
private val services = listOf("Flights", "RTL", "Rides", "More")

@Composable
fun Tabs(openRtl: () -> Unit) {
    Row(
        Modifier.padding(bottom = 8.dp)
            .background(Paper, CircleShape)
            .border(1.dp, LineColor, CircleShape)
            .padding(10.dp)
    ) {
        listOf(Icons.Default.Home, Icons.Default.Map, Icons.Default.Work, Icons.Default.Person)
            .forEachIndexed { i, icon ->
                Icon(
                    icon,
                    if (i == 1) "Buses and ferries" else null,
                    Modifier.size(52.dp)
                        .clip(CircleShape)
                        .clickable(enabled = i == 1, onClick = openRtl)
                        .background(if (i == 0) Accent else Paper, CircleShape)
                        .padding(14.dp),
                    if (i == 0) Paper else Dim,
                )
            }
    }
}

@Composable
fun Home(open: () -> Unit, openRtl: () -> Unit) {
    Line {
        Text("niyami", fontSize = 22.sp, fontWeight = FontWeight.Black)
        Icon(
            Icons.Default.NotificationsNone,
            "Notifications",
            Modifier.size(42.dp).background(Paper, CircleShape).padding(10.dp),
        )
    }
    Title("Where to in the Maldives?")
    Row(
        Modifier.fillMaxWidth()
            .clip(CircleShape)
            .background(Paper)
            .clickable(onClick = open)
            .border(1.dp, LineColor, CircleShape)
            .padding(start = 18.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        Icon(Icons.Default.Search, null, Modifier.size(19.dp), tint = Faint)
        Text("Search flights & islands", Modifier.weight(1f), Faint)
        Icon(
            Icons.Default.Tune,
            null,
            Modifier.size(36.dp).background(Accent, CircleShape).padding(9.dp),
            Paper,
        )
    }
    Row(Modifier.fillMaxWidth().background(Wash, Round).padding(16.dp)) {
        services.forEachIndexed { i, name ->
            Column(
                Modifier.weight(1f).clickable(enabled = i < 2, onClick = if (i == 1) openRtl else open),
                Arrangement.spacedBy(8.dp),
                Alignment.CenterHorizontally,
            ) {
                Box(Modifier.size(54.dp).background(Paper, CircleShape), Alignment.Center) {
                    if (i == 3) Icon(Icons.Default.MoreHoriz, null, tint = Dim)
                    else
                        Text(
                            listOf("Q2", "RTL", "Av")[i],
                            color =
                                listOf(Color(0xffd81e05), Color(0xff0b7285), Color(0xff5b3df5))[i],
                            fontSize = if (i == 1) 14.sp else 19.sp,
                            fontWeight = FontWeight.Black,
                        )
                    if (i < 2)
                        Spacer(
                            Modifier.align(Alignment.TopEnd)
                                .size(10.dp)
                                .background(Accent, CircleShape)
                        )
                }
                Text(name, fontSize = 12.sp, color = if (i < 2) Ink else Dim)
            }
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Section("Popular islands", 22)
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(14.dp)) {
            islands.forEach { island ->
                Column(
                    Modifier.width(200.dp)
                        .border(1.dp, LineColor, Round)
                        .clip(Round)
                        .background(Paper)
                        .clickable(onClick = open)
                ) {
                    Box(
                        Modifier.fillMaxWidth()
                            .height(150.dp)
                            .background(
                                Brush.linearGradient(listOf(Color(island.a), Color(island.b)))
                            )
                            .padding(10.dp)
                    ) {
                        Icon(Icons.Default.WbSunny, null, tint = Paper.copy(alpha = .7f))
                        Text(
                            "from MVR ${island.price}",
                            Modifier.align(Alignment.BottomEnd)
                                .background(Color(0xffdff3ea), CircleShape)
                                .padding(10.dp, 4.dp),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                        )
                    }
                    Column(Modifier.padding(14.dp), Arrangement.spacedBy(5.dp)) {
                        Title(island.name, 19)
                        Text(island.area, color = Dim, fontSize = 13.sp)
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Default.Star, null, Modifier.size(13.dp), Accent)
                            Text(
                                " " + island.detail.substringBefore(" "),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                            Text(
                                " · " + island.detail.substringAfter("·").trim(),
                                fontSize = 13.sp,
                                color = Faint,
                            )
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Search(b: Booking, openRtl: () -> Unit = {}) {
    var dialog by remember { mutableStateOf("") }
    val ready = b.airports.isNotEmpty()
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        listOf(Icons.Default.Flight, Icons.Default.DirectionsBus, Icons.Default.DirectionsCar)
            .forEachIndexed { i, icon ->
                ServicePill(
                    rememberVectorPainter(icon),
                    services[i],
                    active = i == 0,
                    if (i < 2) Modifier.morph(services[i]) else Modifier,
                    openRtl.takeIf { i == 1 },
                )
            }
    }
    RoutePicker(
        TripEnd("From", b.from) { if (ready) dialog = "From" },
        TripEnd("To", b.to) { if (ready) dialog = "To" },
        "Swap",
    ) {
        if (b.from in b.routes[b.to].orEmpty()) {
            val temp = b.from
            b.from = b.to
            b.to = temp
        }
    }
    OptionTiles {
        OptionTile(
            rememberVectorPainter(Icons.Default.SwapHoriz),
            if (b.round) "Return" else "One way",
        ) {
            b.round = !b.round
        }
        OptionTile(
            rememberVectorPainter(Icons.Outlined.People),
            b.counts.sum().let { if (it == 1) "1 person" else "$it people" },
        ) {
            dialog = "Travellers"
        }
        OptionTile(
            rememberVectorPainter(Icons.Outlined.CalendarMonth),
            b.date.format(DateTimeFormatter.ofPattern("d MMM yyyy")),
        ) {
            dialog = "Depart"
        }
    }
    Box(Modifier.morph("action")) {
        when {
            ready -> Action("Search Flights", b.to in b.destinations && b.nationality.length == 2) { b.search() }
            b.unreachable -> Action("Try again") { b.open() }
            else -> Action("Connecting to Maldivian…", false) {}
        }
    }
    if (b.unreachable) Text("Can't reach Maldivian. Check your connection.", color = Dim, fontSize = 14.sp)
    YourFlights(b)
    if (dialog == "Depart")
        DateSheet("Depart", "Done", b.date, LocalDate.now(), onClose = { dialog = "" }) {
            b.date = it
            if (b.end < it) b.end = it
        }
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
        val colors =
            if (i == 0) listOf(Color(0xff8e95f2), Color(0xff6670ec)) else listOf(Paper, Paper)
        CompositionLocalProvider(LocalContentColor provides if (i == 0) Paper else Ink) {
            Row(
                Modifier.fillMaxWidth()
                    .clip(Round)
                    .background(Brush.linearGradient(colors))
                    .drawWithContent {
                        drawContent()
                        val x = size.width - 92.dp.toPx()
                        val inset = 14.dp.toPx()
                        drawLine(
                            if (i == 0) Paper.copy(alpha = .4f) else Gray,
                            Offset(x, inset),
                            Offset(x, size.height - inset),
                            strokeWidth = 1.dp.toPx(),
                            pathEffect =
                                PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())),
                        )
                        drawCircle(Gray, 9.dp.toPx(), Offset(x, 0f))
                        drawCircle(Gray, 9.dp.toPx(), Offset(x, size.height))
                    }
                    .clickable(!b.round && fare.flight.isNotBlank()) { b.select(fare) }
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
                    val stroke = if (i == 0) Paper.copy(alpha = .4f) else Gray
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
                            .background(if (i == 0) Paper.copy(alpha = .22f) else Wash, CircleShape)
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
}

@Composable
private fun FlightCard(ticket: FlightTicket, modifier: Modifier = Modifier, open: (() -> Unit)? = null) =
    WalletCard(
        ticket.airline,
        { rememberVectorPainter(Icons.Default.Flight) },
        ticket.from to ticket.to,
        ticket.cityFrom to ticket.cityTo,
        "Date" to ticket.day,
        "Ref" to ticket.reference,
        modifier,
        turn = 90f,
        onClick = open,
    )

// The booked flights, each opening in a sheet.
@Composable
private fun YourFlights(b: Booking) {
    var opened by remember { mutableStateOf<FlightTicket?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Title("Your tickets", 20)
        if (b.tickets.all.isEmpty())
            EmptyWallet(
                rememberVectorPainter(Icons.Outlined.ConfirmationNumber),
                "No tickets yet",
                "Your booked flights appear here.",
            )
        else
            Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(14.dp)) {
                b.tickets.all.forEach { FlightCard(it) { opened = it } }
            }
    }
    val ticket = opened ?: return
    ChoiceSheet("Ticket", "Close", { opened = null }) {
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
