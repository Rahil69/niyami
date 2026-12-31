package me.yazak.niyami.rtl

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.People
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.time.format.DateTimeFormatter
import java.util.Locale
import me.yazak.niyami.rtl.domain.Matcher
import me.yazak.niyami.rtl.domain.Network
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.TravelPlace
import me.yazak.niyami.rtl.domain.areaName
import me.yazak.niyami.rtl.domain.shortCode
import me.yazak.niyami.support.BeaconButton
import me.yazak.niyami.support.ChoiceSheet
import me.yazak.niyami.support.DateSheet
import me.yazak.niyami.support.OptionTile
import me.yazak.niyami.support.OptionTiles
import me.yazak.niyami.support.RoutePicker
import me.yazak.niyami.support.StepperRow
import me.yazak.niyami.support.Theme
import me.yazak.niyami.support.TripEnd
import me.yazak.niyami.support.TripTile
import me.yazak.niyami.support.Wallet
import me.yazak.niyami.support.morph

/** A place to choose, with the [detail] that tells it from others of the same name. */
data class Spot(val id: String, val name: String, val detail: String? = null, val code: String = shortCode(name))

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
    showsNames: Boolean = true,
    onFrom: (Spot) -> Unit,
    onTo: (Spot) -> Unit,
) {
    // The end being chosen: true is where the trip starts.
    var choosing by remember { mutableStateOf<Boolean?>(null) }
    @Composable
    fun end(spot: Spot?, start: Boolean) = TripEnd(
        stringResource(if (start) R.string.from else R.string.to),
        spot?.code,
        spot?.name ?: stringResource(R.string.choose),
        showsNames,
    ) { if (enabled) choosing = start }
    RoutePicker(end(from, true), end(to, false), stringResource(R.string.swap), canSwap && enabled, onSwap)
    val start = choosing ?: return
    SpotSheet(stringResource(if (start) R.string.from else R.string.to), if (start) origins else destinations, (if (start) from else to)?.id, { choosing = null }) {
        choosing = null
        if (start) onFrom(it) else onTo(it)
    }
}

@Composable
private fun SpotSheet(title: String, spots: List<Spot>, selected: String?, onClose: () -> Unit, onPick: (Spot) -> Unit) =
    ChoiceSheet(title, stringResource(R.string.cancel), onClose) {
        var search by remember { mutableStateOf("") }
        val found = remember(search, spots) { Matcher(search).let { matcher -> spots.filter { matcher.matches(it.name, it.detail, it.code) } } }
        OutlinedTextField(
            search, { search = it },
            Modifier.fillMaxWidth().padding(horizontal = Theme.gutter, vertical = 8.dp),
            label = { Text(stringResource(R.string.search_places)) },
            singleLine = true,
        )
        LazyColumn(Modifier.fillMaxWidth()) {
            items(found, key = { it.id }) { spot ->
                Row(
                    Modifier.fillMaxWidth().selectable(spot.id == selected) { onPick(spot) }.heightIn(min = 52.dp).padding(horizontal = Theme.gutter, vertical = 8.dp),
                    Arrangement.spacedBy(14.dp),
                    Alignment.CenterVertically,
                ) {
                    Text(spot.code, Modifier.widthIn(min = 44.dp), style = Theme.heading(15), color = Theme.ink, maxLines = 1, softWrap = false)
                    Column(Modifier.weight(1f)) {
                        Text(spot.name, style = Theme.body, color = Theme.ink)
                        if (spot.detail != null) Muted(spot.detail)
                    }
                    if (spot.id == selected) Icon(Icons.Outlined.Check, null, tint = Theme.accent)
                }
            }
        }
    }

private fun TravelPlace.spot(area: String?) = Spot(id, name, listOfNotNull(detail, area).distinct().joinToString().ifEmpty { null }, code)

/** Where a trip goes. The places around the visitor come first, and then those further away. */
@Composable
fun TripPlaces(model: RtlModel, networks: List<Network>) {
    val near = networks.firstOrNull()
    val spots = remember(networks) { networks.flatMap { network -> network.places.map { it.spot(areaName(network.area).takeIf { network !== near }) } } }
    val from = spots.find { it.id == model.from }
    val to = spots.find { it.id == model.to }
    // Nothing goes from one network to another.
    fun reaches(start: String, end: String) = networks.any { network -> network.places.any { it.id == start } && network.places.any { it.id == end } }
    val destinations = remember(networks, model.from) {
        val network = networks.find { network -> network.places.any { it.id == model.from } } ?: return@remember spots
        val ids = network.places.map { it.id }.toSet()
        spots.filter { it.id in ids }
    }
    PlacePicker(
        from, to, spots, destinations,
        canSwap = from != null || to != null,
        onSwap = { model.pick(model.to, model.from) },
        // Islands are named under their code, and single stops are only the code.
        showsNames = networks.any { network -> network.places.any { it.island != null && (it.id == model.from || it.id == model.to) } },
        onFrom = { chosen -> model.pick(chosen.id, model.to?.takeIf { it != chosen.id && reaches(chosen.id, it) }) },
        onTo = { chosen -> model.pick(model.from?.takeIf { it != chosen.id && reaches(it, chosen.id) }, chosen.id) },
    )
}

/** How a trip is made, and the button that looks for it. */
@Composable
fun TripOptions(model: RtlModel, now: Now, modifier: Modifier = Modifier, onSearch: () -> Unit) = Column(modifier, Arrangement.spacedBy(16.dp)) {
    var sheet by remember { mutableStateOf<TripSheet?>(null) }
    OptionTiles {
        TripTile(model.round, stringResource(R.string.one_way), stringResource(R.string.return_trip)) { model.round = !model.round }
        OptionTile(rememberVectorPainter(Icons.Outlined.People), pluralStringResource(R.plurals.travellers, model.count, model.count)) { sheet = TripSheet.PEOPLE }
        OptionTile(
            rememberVectorPainter(Icons.Outlined.CalendarMonth),
            model.date?.takeIf { it > now.date }?.format(SHORT_DATE) ?: stringResource(R.string.today),
        ) { sheet = TripSheet.DATE }
    }
    BeaconButton(
        stringResource(if (model.mode == Mode.FERRIES) R.string.search_ferries else R.string.search_buses),
        onSearch,
        Modifier.morph("action"),
        enabled = model.from != null && model.to != null,
        busy = model.searching,
    )
    if (model.noRoute) Muted(stringResource(R.string.no_direct), Modifier.fillMaxWidth(), TextAlign.Center)
    when (sheet) {
        TripSheet.PEOPLE -> ChoiceSheet(stringResource(R.string.passengers), stringResource(R.string.done), { sheet = null }) {
            StepperRow(stringResource(R.string.passengers), model.count, 1..MOST_PEOPLE) { model.count = it }
        }
        TripSheet.DATE -> DateSheet(
            stringResource(R.string.date), stringResource(R.string.done), model.date?.coerceAtLeast(now.date) ?: now.date, now.date, onClose = { sheet = null },
        ) { model.date = it.takeIf { day -> day != now.date } }
        null -> Unit
    }
}

private enum class TripSheet { PEOPLE, DATE }

private const val MOST_PEOPLE = 10
private val SHORT_DATE = DateTimeFormatter.ofPattern("d-M-yy", Locale.UK)

/** The wallet with the tickets that can still be used, as flights have it. It opens the list of all of them. */
@Composable
fun YourTickets(model: RtlModel, modifier: Modifier = Modifier) {
    val kept by model.wallet.tickets.collectAsState()
    val (old, current) = kept.filter { it.paid && it.service.isIn(model.mode) }.partition { it.expired(System.currentTimeMillis()) }
    Wallet(
        current.map { inWallet(it) },
        stringResource(R.string.your_tickets) + ", ${current.size}",
        if (old.isEmpty()) stringResource(R.string.no_bought) to stringResource(if (model.mode == Mode.BUSES) R.string.no_bus_tickets else R.string.no_ferry_tickets)
        else stringResource(R.string.no_current) to stringResource(R.string.no_current_detail),
        modifier.padding(start = Theme.gutter, end = Theme.gutter, top = 28.dp),
        { model.choose(Tab.TICKETS) }.takeIf { old.isNotEmpty() || current.isNotEmpty() },
    )
}
