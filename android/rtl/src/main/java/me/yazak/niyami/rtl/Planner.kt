package me.yazak.niyami.rtl

import me.yazak.niyami.support.morph
import androidx.compose.material3.TextButton
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.Matcher
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.Stop
import me.yazak.niyami.rtl.domain.Trip
import me.yazak.niyami.rtl.domain.areaName
import me.yazak.niyami.rtl.domain.isDropOffOnly
import me.yazak.niyami.rtl.domain.minutesOf
import me.yazak.niyami.rtl.domain.reachableFrom
import me.yazak.niyami.rtl.domain.ridesFor
import me.yazak.niyami.rtl.domain.shortCode
import me.yazak.niyami.rtl.domain.stopName
import me.yazak.niyami.support.BeaconButton
import me.yazak.niyami.support.ChoiceSheet
import me.yazak.niyami.support.EmptyWallet
import me.yazak.niyami.support.RoutePicker
import me.yazak.niyami.support.Theme
import me.yazak.niyami.support.TripEnd

/** A place to choose, with the [detail] that tells it from others of the same name. */
data class Spot(val id: String, val name: String, val detail: String? = null)

private fun Stop.spot() = stopName(service, name).let { Spot(id, it.name, it.atoll ?: areaName(area)) }

/** From and to, each chosen from the places that are possible there. */
@Composable
fun PlacePicker(
    from: Spot?,
    to: Spot?,
    origins: List<Spot>,
    destinations: List<Spot>,
    canSwap: Boolean,
    onSwap: () -> Unit,
    enabled: Boolean = true,
    onFrom: (Spot) -> Unit,
    onTo: (Spot) -> Unit,
) {
    // The end being chosen: true is where the trip starts.
    var choosing by remember { mutableStateOf<Boolean?>(null) }
    @Composable
    fun end(spot: Spot?, start: Boolean) = TripEnd(
        stringResource(if (start) R.string.from else R.string.to),
        spot?.let { shortCode(it.name) },
        spot?.name ?: stringResource(R.string.choose),
    ) { if (enabled) choosing = start }
    RoutePicker(end(from, true), end(to, false), stringResource(R.string.swap), canSwap && enabled, onSwap)
    val start = choosing ?: return
    SpotSheet(stringResource(if (start) R.string.from else R.string.to), if (start) origins else destinations, { choosing = null }) {
        choosing = null
        if (start) onFrom(it) else onTo(it)
    }
}

@Composable
private fun SpotSheet(title: String, spots: List<Spot>, onClose: () -> Unit, onPick: (Spot) -> Unit) =
    ChoiceSheet(title, stringResource(R.string.cancel), onClose) {
        var search by remember { mutableStateOf("") }
        val found = remember(search, spots) { Matcher(search).let { matcher -> spots.filter { matcher.matches(it.name, it.detail) } } }
        OutlinedTextField(
            search, { search = it },
            Modifier.fillMaxWidth().padding(horizontal = Theme.gutter, vertical = 8.dp),
            label = { Text(stringResource(R.string.search_places)) },
            singleLine = true,
        )
        LazyColumn(Modifier.fillMaxWidth()) {
            items(found, key = { it.id }) { spot ->
                Row(
                    Modifier.fillMaxWidth().clickable { onPick(spot) }.heightIn(min = 52.dp).padding(horizontal = Theme.gutter, vertical = 8.dp),
                    Arrangement.spacedBy(14.dp),
                    Alignment.CenterVertically,
                ) {
                    Text(shortCode(spot.name), Modifier.widthIn(min = 44.dp), style = Theme.heading(15), color = Theme.ink, maxLines = 1, softWrap = false)
                    Column(Modifier.weight(1f)) {
                        Text(spot.name, style = Theme.body, color = Theme.ink)
                        if (spot.detail != null) Muted(spot.detail)
                    }
                }
            }
        }
    }

/** Finds the routes between two stops, as flights are searched for. */
@Composable
fun Planner(model: RtlModel, lines: List<Line>, stops: List<Stop>) {
    val mode = model.mode
    val mine = remember(lines, mode) { lines.filter { it.isIn(mode) } }
    val spots = remember(stops, mode) { stops.filter { (it.service == Service.BUS) == (mode == Mode.BUSES) }.map { it.spot() } }
    val trip = model.trip
    val from = spots.find { it.id == trip.from }
    val to = spots.find { it.id == trip.to }
    val reachable = remember(trip.from, mine) { trip.from?.let { reachableFrom(it, mine) } }
    Column(Modifier.padding(horizontal = Theme.gutter), Arrangement.spacedBy(16.dp)) {
        PlacePicker(
            from, to,
            spots.filterNot { isDropOffOnly(it.name) },
            if (reachable == null) spots else spots.filter { it.id in reachable },
            canSwap = (from != null || to != null) && to?.let { isDropOffOnly(it.name) } != true,
            onSwap = { model.trip = trip.turned },
            onFrom = { chosen -> model.trip = Trip(chosen.id, trip.to?.takeIf { it in reachableFrom(chosen.id, mine) }) },
            onTo = { chosen -> model.trip = Trip(trip.from?.takeIf { chosen.id in reachableFrom(it, mine) }, chosen.id) },
        )
        BeaconButton(
            stringResource(if (mode == Mode.BUSES) R.string.search_buses else R.string.search_ferries),
            {
                val rides = ridesFor(trip, mine)
                val first = rides.firstOrNull()?.line
                // Atoll ferries are sold by island and day, whichever route sails there.
                if (first != null && rides.all { it.line.service == Service.ATOLL_FERRY }) model.open(Screen.Ticket(first.id))
                else if (from != null && to != null) model.open(Screen.Found(from.id, to.id))
            },
            Modifier.morph("action"),
            enabled = from != null && to != null,
        )
    }
}

/** The tickets that can still be used, as flights have them under their search. */
@Composable
fun YourTickets(model: RtlModel) {
    val kept by model.wallet.tickets.collectAsState()
    val current = kept.filter { it.paid && !it.expired(System.currentTimeMillis()) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        SectionTitle(stringResource(R.string.your_tickets), Modifier.weight(1f))
        if (kept.any { it.paid }) {
            TextButton({ model.choose(Tab.TICKETS) }, Modifier.padding(top = 12.dp, end = 8.dp)) { Text(stringResource(R.string.see_all)) }
        }
    }
    if (current.isEmpty()) {
        EmptyWallet(
            rememberVectorPainter(Icons.Outlined.ConfirmationNumber), stringResource(R.string.no_bought), stringResource(R.string.no_bought_short),
            Modifier.padding(horizontal = Theme.gutter),
        )
        return
    }
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Theme.gutter), Arrangement.spacedBy(14.dp)) {
        for (ticket in current) TicketInShort(ticket) { model.open(Screen.Bought(ticket.id)) }
    }
}

/** The routes between two stops, as boarding passes to choose from. */
@Composable
fun FoundScreen(screen: Screen.Found, lines: List<Line>, now: Now, onOpen: (Screen) -> Unit) {
    val rides = remember(screen, lines) { ridesFor(Trip(screen.from, screen.to), lines) }
    fun nameOf(id: String) = lines.firstNotNullOfOrNull { line -> line.stops.find { it.id == id }?.let { stopName(line.service, it.name).name } }.orEmpty()
    if (rides.isEmpty()) return Notice(stringResource(R.string.nothing_found), stringResource(R.string.no_rides))
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = Theme.gutter, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        itemsIndexed(rides, key = { _, ride -> ride.line.id }) { index, ride ->
            val line = ride.line
            val boat = line.service != Service.BUS
            val next = ride.departures.firstOrNull { minutesOf(it) >= now.minutes }
            BoardingPass(
                names = codes(nameOf(screen.from), nameOf(screen.to)),
                details = Ends(nameOf(screen.from), nameOf(screen.to)),
                labels = Ends(stringResource(R.string.paid_price), stringResource(R.string.next)),
                values = Ends(line.fare?.let { money(it) } ?: "–", next ?: "–"),
                stub = line.number,
                boat = boat,
                strong = index == 0,
                note = pluralStringResource(R.plurals.stop_count, ride.stops, ride.stops),
                onClick = { onOpen(Screen.Ticket(line.id)) },
            )
        }
    }
}

