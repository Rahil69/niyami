package me.yazak.niyami.rtl

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import java.time.DayOfWeek
import me.yazak.niyami.rtl.R
import me.yazak.niyami.rtl.domain.FerryTrip
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.WEEK
import me.yazak.niyami.rtl.domain.island
import me.yazak.niyami.rtl.domain.length
import me.yazak.niyami.rtl.domain.nextSailing
import me.yazak.niyami.rtl.domain.runsOn
import me.yazak.niyami.rtl.domain.runsToday
import me.yazak.niyami.rtl.domain.startDate
import me.yazak.niyami.rtl.domain.tidy
import me.yazak.niyami.rtl.domain.tripStops
import me.yazak.niyami.rtl.domain.upcoming
import me.yazak.niyami.support.PickerRow
import me.yazak.niyami.support.Theme
import org.maplibre.android.style.expressions.Expression.stop

/** Buses and harbour ferries: the departures left today from one stop, by hour. */
@Composable
fun StopTimetable(line: Line, now: Now) {
    var index by rememberSaveable(line.id) { mutableStateOf(0) }
    if (line.stops.all { upcoming(it.departures, now).isEmpty() }) {
        Notice(
            stringResource(R.string.no_more_today),
            stringResource(R.string.only_today),
        )
        return
    }
    val stop = line.stops.getOrElse(index) { line.stops.first() }
    val times = upcoming(stop.departures, now)
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(vertical = 12.dp)) {
        item {
            Column(Modifier.padding(bottom = 10.dp).card()) {
                PickerRow(
                    stringResource(R.string.from),
                    index,
                    line.stops.mapIndexed { position, item -> position to "${position + 1}. ${tidy(item.name)}" },
                ) { index = it }
            }
        }
        val next = times.firstOrNull()
        if (next == null) {
            item { Notice(stringResource(R.string.no_more_today), stringResource(R.string.choose_other_stop)) }
            return@LazyColumn
        }
        item {
            NextUp(stringResource(R.string.next), next.time, waitText(next.wait))
            SectionTitle(stringResource(R.string.left_today))
        }
        val hours = times.map { it.time }.groupBy { it.take(2) }.toList()
        itemsIndexed(hours) { position, (hour, inHour) ->
            Row(
                Modifier
                    .cardRow(position == 0, position == hours.lastIndex)
                    .padding(horizontal = 16.dp, vertical = 10.dp)
                    .semantics(mergeDescendants = true) { contentDescription = inHour.joinToString() },
            ) {
                val style = Theme.body.tabular()
                Text(hour, Modifier.width(52.dp), style = style, fontWeight = FontWeight.SemiBold)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    for (time in inHour) Text(time.drop(3), style = style)
                }
            }
        }
    }
}

/** Atoll ferries: every sailing on a chosen day of the week. */
@Composable
fun WeekTimetable(trips: List<FerryTrip>, color: String, now: Now) {
    val next = nextSailing(trips, now)
    val today = now.date.dayOfWeek
    var chosen by rememberSaveable { mutableStateOf<DayOfWeek?>(null) }
    val day = chosen
        ?: today.takeIf { runsToday(trips, now) }
        ?: next?.date?.dayOfWeek
        ?: WEEK.first { trips.first().runsOn(it) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
        item {
            if (next != null) {
                NextUp(stringResource(R.string.next_from, island(next.trip.legs.first().from).name), next.time, next.whenText(now))
            }
            val days = daysText(trips)
            Muted(
                if (runsToday(trips, now)) days else stringResource(R.string.no_sailings_today, days, today.longName()),
                Modifier.padding(start = Theme.gutter, end = Theme.gutter, top = 16.dp, bottom = 10.dp),
            )
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = Theme.gutter)) {
                WEEK.forEachIndexed { index, item ->
                    val name = item.longName()
                    SegmentedButton(
                        selected = item == day,
                        onClick = { chosen = item },
                        shape = SegmentedButtonDefaults.itemShape(index, WEEK.size),
                        modifier = Modifier.semantics { contentDescription = name },
                        enabled = trips.any { it.runsOn(item) },
                        contentPadding = PaddingValues(0.dp),
                        icon = {},
                    ) { Text(item.shortName(), style = Theme.sans(12, FontWeight.Medium), maxLines = 1) }
                }
            }
        }
        items(trips.filter { it.runsOn(day) }) { Trip(it, color, now) }
    }
}

@Composable
private fun Trip(trip: FerryTrip, color: String, now: Now) {
    val stops = remember(trip) { tripStops(trip) }
    Column(Modifier.padding(top = 14.dp).card()) {
        Row(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "${trip.legs.first().departs} – ${trip.legs.last().arrives}",
                Modifier.weight(1f),
                style = Theme.heading(20).tabular(),
            )
            Muted(waitText(trip.length()))
        }
        stops.forEachIndexed { index, stop ->
            val place = island(stop.name)
            StopRow(color, first = index == 0, last = index == stops.lastIndex) {
                StopNames(place.name, place.atoll)
                Column(horizontalAlignment = Alignment.End) {
                    val style = Theme.sans(14, FontWeight.Normal).tabular()
                    val arrives = stop.arrives
                    val departs = stop.departs
                    if (arrives != null) {
                        if (departs == null) {
                            Text(stringResource(R.string.arrives, arrives), style = style, fontWeight = FontWeight.Medium)
                        } else {
                            Muted(stringResource(R.string.arrives, arrives))
                        }
                    }
                    if (departs != null) Text(stringResource(R.string.departs, departs), style = style, fontWeight = FontWeight.Medium)
                }
            }
        }
        val start = trip.startDate()
        Muted(
            if (start.isAfter(now.date)) stringResource(R.string.starts_on, formatDate(start)) else stringResource(R.string.in_effect, formatDate(start)),
            Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 12.dp),
        )
    }
}
