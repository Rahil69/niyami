package me.yazak.niyami.rtl

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import me.yazak.niyami.rtl.R
import me.yazak.niyami.rtl.domain.FerrySchedules
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.LineDetail
import me.yazak.niyami.rtl.domain.LiveLine
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.StopBoard
import me.yazak.niyami.rtl.domain.areaName
import me.yazak.niyami.rtl.domain.stopName
import me.yazak.niyami.rtl.domain.title
import me.yazak.niyami.rtl.domain.upcoming
import me.yazak.niyami.support.BottomAction
import me.yazak.niyami.support.Theme
import org.maplibre.android.style.expressions.Expression.get
import org.maplibre.android.style.expressions.Expression.stop

/** One route: its stops with live times, or its timetable. */
@Composable
fun RouteScreen(
    detail: LineDetail,
    timetable: Boolean,
    live: Loaded<LiveLine>,
    schedules: Loaded<FerrySchedules>,
    now: Now,
    model: RtlModel,
) {
    val line = detail.line
    val isAtoll = line.service == Service.ATOLL_FERRY
    Column(Modifier.fillMaxSize()) {
        Heading(line.title(), line.number, line.color, areaName(line.area), boat = line.service != Service.BUS)
        if (!isAtoll) {
            val labels = listOf(stringResource(R.string.stops), stringResource(R.string.timetable))
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = Theme.gutter)) {
                labels.forEachIndexed { index, label ->
                    SegmentedButton(
                        selected = (index == 1) == timetable,
                        onClick = { model.showTimetable(index == 1) },
                        shape = SegmentedButtonDefaults.itemShape(index, labels.size),
                    ) { Text(label) }
                }
            }
        }
        Column(Modifier.weight(1f).fillMaxWidth()) {
            when {
                isAtoll -> Ferry(line, schedules, now, model::open)
                timetable -> StopTimetable(line, now)
                else -> Stops(detail, live, now, model::open)
            }
        }
        val fare = line.fare
        BottomAction(
            if (fare == null) stringResource(R.string.book_ticket) else stringResource(R.string.book_ticket_for, fareText(fare)),
            onClick = { model.open(Screen.Ticket(line.id)) },
            icon = Icons.Outlined.ConfirmationNumber,
        )
    }
}

/** 10, or 3.25. */
fun fareText(fare: Double) = if (fare % 1 == 0.0) fare.toInt().toString() else fare.toString()

/** Each stop with one time: live minutes when a bus is tracked, otherwise the next scheduled time. */
@Composable
private fun Stops(detail: LineDetail, live: Loaded<LiveLine>, now: Now, onOpen: (Screen) -> Unit) {
    val line = detail.line
    val data = live.data
    val count = data?.vehicles?.size ?: 0
    Status(
        when {
            count > 0 -> pluralStringResource(R.plurals.buses_live_times, count, count)
            live.error != null -> stringResource(R.string.times_scheduled)
            line.service == Service.BUS && data == null -> stringResource(R.string.looking_for_buses)
            else -> stringResource(R.string.next_scheduled)
        },
        live = count > 0,
        Modifier.padding(horizontal = Theme.gutter),
    )
    val list = rememberLazyListState()
    Box(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize(), list) {
            // A circular route can call at a stop twice, so the place in the list tells them apart.
            itemsIndexed(line.stops) { index, stop ->
                val arrival = data?.arrivals?.find { it.stopId == stop.id }
                LineStopRow(line, index, onOpen, marked = arrival?.minutes == 0) {
                    val style = Theme.body.tabular()
                    if (arrival != null) {
                        Text(
                            if (arrival.minutes == 0) stringResource(R.string.now) else stringResource(R.string.minutes, arrival.minutes),
                            color = liveColor,
                            style = style,
                            fontWeight = FontWeight.Medium,
                        )
                    } else {
                        upcoming(stop.departures, now).firstOrNull()?.let {
                            Text(it.time, color = Theme.inkDim, style = style)
                        }
                    }
                }
            }
        }
        if (line.service == Service.BUS) LineBuses(detail, data, list)
    }
}

/** Atoll ferries: the timetable has the stops in it, so there is nothing to switch between. */
@Composable
private fun Ferry(line: Line, schedules: Loaded<FerrySchedules>, now: Now, onOpen: (Screen) -> Unit) {
    val trips = schedules.data?.byLine?.get(line.id)
    if (trips != null) {
        WeekTimetable(trips, line.color, now)
        return
    }
    val unavailable = schedules.error != null || schedules.data?.unavailableAreas?.contains(line.area) == true
    Status(
        when {
            unavailable -> stringResource(R.string.timetable_unreadable)
            schedules.data != null -> stringResource(R.string.no_ferry_times)
            else -> stringResource(R.string.loading_sailing_times)
        },
        modifier = Modifier.padding(horizontal = Theme.gutter),
    )
    LazyColumn(Modifier.fillMaxSize()) {
        itemsIndexed(line.stops) { index, _ -> LineStopRow(line, index, onOpen) {} }
    }
}

@Composable
private fun LineStopRow(
    line: Line,
    index: Int,
    onOpen: (Screen) -> Unit,
    marked: Boolean = false,
    value: @Composable () -> Unit,
) {
    val stop = line.stops[index]
    val place = stopName(line.service, stop.name)
    StopRow(
        line.color,
        first = index == 0,
        last = index == line.stops.lastIndex,
        modifier = Modifier.cardRow(index == 0, index == line.stops.lastIndex).clickable { onOpen(Screen.StopBoard(stop.id)) },
        marked = marked,
    ) {
        StopNames(place.name, place.atoll)
        value()
    }
}
