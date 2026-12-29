package me.yazak.niyami.rtl

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import me.yazak.niyami.rtl.R
import me.yazak.niyami.rtl.domain.FerryTracking
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.LiveFerry
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.island
import me.yazak.niyami.support.Theme
import org.maplibre.android.style.expressions.Expression.stop

@Composable
fun LiveFerry.title(): String {
    val unknown = stringResource(R.string.unknown)
    return listOf(stops.firstOrNull(), stops.lastOrNull()).joinToString(" – ") { island(it?.name ?: unknown).name }
}

fun LiveFerry.color(lines: List<Line>) =
    lines.find { it.service == Service.ATOLL_FERRY && it.number == route }?.color ?: "#1673e6"

/** An atoll ferry that RTL is tracking now. */
@Composable
fun SailingScreen(ferry: LiveFerry, color: String, tracking: Loaded<FerryTracking>) {
    val data = tracking.data
    val onMap = !data?.boats.isNullOrEmpty()
    Column(Modifier.fillMaxSize()) {
        Heading(ferry.title(), ferry.route ?: stringResource(R.string.ferry), color, ferry.zone, boat = true)
        Status(
            when {
                onMap -> stringResource(R.string.live_on_map)
                tracking.error != null -> stringResource(R.string.boat_unavailable_retrying)
                data == null -> stringResource(R.string.looking_for_boat)
                else -> stringResource(R.string.boat_not_sent)
            },
            live = onMap,
            Modifier.padding(horizontal = Theme.gutter),
        )
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
            itemsIndexed(ferry.stops) { index, stop ->
                StopRow(color, first = index == 0, last = index == ferry.stops.lastIndex, Modifier.cardRow(index == 0, index == ferry.stops.lastIndex)) {
                    val times = listOfNotNull(stop.arrival?.let { stringResource(R.string.due, it) }, stop.departure?.let { stringResource(R.string.departs, it) })
                    StopNames(island(stop.name ?: stringResource(R.string.unknown)).name, times.joinToString())
                    data?.arrivals?.find { it.stopCode == stop.code }?.let {
                        Text(
                            it.eta,
                            color = liveColor,
                            style = Theme.body.tabular(),
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
            }
        }
    }
}
