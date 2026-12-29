package me.yazak.niyami.rtl

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import me.yazak.niyami.rtl.R
import me.yazak.niyami.rtl.domain.FerrySchedules
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.StopBoard
import me.yazak.niyami.rtl.domain.areaName
import me.yazak.niyami.rtl.domain.nextSailing
import me.yazak.niyami.rtl.domain.stopName
import me.yazak.niyami.rtl.domain.title
import me.yazak.niyami.rtl.domain.upcoming
import me.yazak.niyami.support.RowDivider
import me.yazak.niyami.support.Theme
import org.maplibre.android.style.expressions.Expression.get
import org.maplibre.android.style.expressions.Expression.stop

/** A route that calls at the stop. [wait] is in minutes, or null when nothing more is known to leave. */
private class Call(val line: Line, val wait: Int?, val main: String = "", val note: String = "")

@Composable
private fun callsAt(board: StopBoard, schedules: Loaded<FerrySchedules>, now: Now) = board.calls.map { (line, departures) ->
    if (board.stop.service == Service.ATOLL_FERRY) {
        val trips = schedules.data?.byLine?.get(line.id).orEmpty()
        val sailing = nextSailing(trips, now, from = board.stop.name) ?: return@map Call(line, null)
        Call(line, sailing.wait(now), sailing.time, sailing.whenText(now))
    } else {
        val times = upcoming(departures, now)
        val next = times.firstOrNull() ?: return@map Call(line, null)
        Call(line, next.wait, waitText(next.wait), times.take(3).joinToString("  ") { it.time })
    }
}

/** The next few departures, for when the map needs the room. */
@Composable
fun NextDepartures(board: StopBoard, schedules: Loaded<FerrySchedules>, now: Now, onOpen: (Screen) -> Unit) {
    val leaving = callsAt(board, schedules, now).filter { it.wait != null }.sortedBy { it.wait }.take(3)
    if (leaving.isEmpty()) {
        val waiting = board.stop.service == Service.ATOLL_FERRY && schedules.data == null && schedules.error == null
        Status(if (waiting) stringResource(R.string.loading_departures) else stringResource(R.string.no_more_departures))
    }
    for (call in leaving) {
        Row(
            Modifier.fillMaxWidth().clickable { onOpen(Screen.Route(call.line.id)) }.heightIn(min = 48.dp).padding(horizontal = 16.dp),
            Arrangement.spacedBy(12.dp),
            Alignment.CenterVertically,
        ) {
            LineSign(call.line.number, call.line.color)
            Text(call.line.title(), Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(call.main, style = Theme.sans(16, FontWeight.SemiBold).tabular())
        }
    }
}

/** The departure board for one stop: every route that calls, soonest first. */
@Composable
fun StopScreen(board: StopBoard, schedules: Loaded<FerrySchedules>, now: Now, onOpen: (Screen) -> Unit) {
    val stop = board.stop
    val place = stopName(stop.service, stop.name)
    val isAtoll = stop.service == Service.ATOLL_FERRY
    Column(Modifier.fillMaxSize()) {
        Heading(place.name, detail = place.atoll ?: areaName(stop.area), boat = stop.service != Service.BUS)
        if (isAtoll && schedules.data == null) {
            Show(schedules, stringResource(R.string.reading_timetables)) {}
            return
        }
        val calls = callsAt(board, schedules, now)
        val (some, others) = calls.partition { it.wait != null }
        val leaving = some.sortedBy { it.wait }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp)) {
            if (leaving.isEmpty()) {
                item {
                    if (isAtoll) {
                        Notice(stringResource(R.string.no_sailings_published), stringResource(R.string.no_sailings_published_detail))
                    } else {
                        Notice(stringResource(R.string.no_more_today), stringResource(R.string.no_more_today_detail))
                    }
                }
            } else {
                item { SectionTitle(stringResource(R.string.next_departures)) }
                callCard(leaving, onOpen)
            }
            if (others.isNotEmpty()) {
                item {
                    SectionTitle(
                        when {
                            leaving.isEmpty() -> stringResource(R.string.routes)
                            isAtoll -> stringResource(R.string.also_no_times)
                            else -> stringResource(R.string.also_finished)
                        },
                    )
                }
                callCard(others, onOpen)
            }
        }
    }
}

private fun LazyListScope.callCard(calls: List<Call>, onOpen: (Screen) -> Unit) = itemsIndexed(calls) { index, call ->
    Column(Modifier.cardRow(index == 0, index == calls.lastIndex)) {
        if (index > 0) RowDivider()
        CallRow(call, onOpen)
    }
}

@Composable
private fun CallRow(call: Call, onOpen: (Screen) -> Unit) = ListItem(
    headlineContent = { Text(call.line.title(), style = Theme.body) },
    modifier = Modifier.clickable { onOpen(Screen.Route(call.line.id)) },
    leadingContent = { LineSign(call.line.number, call.line.color) },
    trailingContent = if (call.wait == null) {
        null
    } else {
        {
            Column(horizontalAlignment = Alignment.End) {
                Text(call.main, style = Theme.sans(16, FontWeight.SemiBold).tabular(), color = Theme.ink)
                Muted(call.note)
            }
        }
    },
    colors = ListItemDefaults.colors(containerColor = Color.Transparent),
)
