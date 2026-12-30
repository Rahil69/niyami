package me.yazak.niyami.rtl

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import me.yazak.niyami.rtl.domain.Coming
import me.yazak.niyami.rtl.domain.FerrySchedules
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.comingTo
import me.yazak.niyami.rtl.domain.nextSailing
import me.yazak.niyami.rtl.domain.stopName
import me.yazak.niyami.rtl.domain.title
import me.yazak.niyami.support.Theme

/** What a card is tall, and the space it leaves to what is under it. */
internal val FOUND_CARD = 80.dp
internal val FOUND_GAP = 14.dp

/** The routes a search found, side by side over the map. The one in the middle shows on it. */
@Composable
internal fun FoundCards(found: Found, model: RtlModel, schedules: FerrySchedules?, now: Now, following: Boolean, onFollow: (() -> Unit)?) {
    val lines = found.lines
    val pages = rememberPagerState(lines.indexOfFirst { it.id == model.shownLine }.coerceAtLeast(0)) { lines.size }
    val latest by rememberUpdatedState(lines)
    LaunchedEffect(pages) { snapshotFlow { pages.settledPage }.collect { page -> latest.getOrNull(page)?.let { model.show(it.id) } } }
    LaunchedEffect(model.shownLine) {
        val page = lines.indexOfFirst { it.id == model.shownLine }
        if (page >= 0 && page != pages.currentPage) pages.animateScrollToPage(page)
    }
    HorizontalPager(
        pages,
        // Leaves the edge of the next one in sight.
        contentPadding = PaddingValues(start = Theme.gutter, end = Theme.gutter + if (lines.size > 1) 22.dp else 0.dp),
        pageSpacing = 10.dp,
        key = { lines[it].id },
    ) { page ->
        val line = lines[page]
        val shown = line.id == model.shownLine
        FoundCard(line, timing(line, found, model, schedules, now), found.boarding(line)?.let { stopName(line.service, it.name).name } ?: line.title(), shown && following, {
            if (!shown) model.show(line.id) else onFollow?.invoke()
        }) { model.openTicket(line) }
    }
}

@Composable
private fun timing(line: Line, found: Found, model: RtlModel, schedules: FerrySchedules?, now: Now): String {
    // What comes now says nothing about another day.
    if (model.date?.let { it != now.date } == true) return line.title()
    val live = model.heard[line.id]
    val stop = found.boarding(line)
    return when (val next = comingTo(line, stop?.id, live, now)) {
        is Coming.Live -> if (next.minutes <= 0) stringResource(R.string.arriving_now) else stringResource(R.string.in_minutes, next.minutes)
        is Coming.Timetabled -> stringResource(R.string.next_at, next.time)
        null -> when {
            line.service == Service.BUS -> stringResource(if (live?.vehicles.isNullOrEmpty()) R.string.none_now else R.string.on_the_road)
            else -> schedules?.byLine?.get(line.id)?.let { nextSailing(it, now, stop?.name) }?.whenText(now) ?: line.title()
        }
    }
}

@Composable
private fun FoundCard(line: Line, timing: String, stop: String, following: Boolean, onFollow: () -> Unit, onTicket: () -> Unit) {
    val state = if (following) stringResource(R.string.following) else ""
    Surface(shape = RoundedCornerShape(26.dp), color = Theme.surface, shadowElevation = 6.dp) {
        Row(Modifier.fillMaxWidth().heightIn(min = FOUND_CARD).padding(end = 14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Row(
                Modifier.weight(1f).clip(RoundedCornerShape(26.dp)).clickable(role = Role.Button, onClick = onFollow)
                    .semantics(mergeDescendants = true) { stateDescription = state }.padding(start = 14.dp, top = 14.dp, bottom = 14.dp),
                Arrangement.spacedBy(14.dp),
                Alignment.CenterVertically,
            ) {
                val (fill, ink) = signColors(line.color)
                Box(Modifier.size(52.dp).background(fill, RoundedCornerShape(16.dp)).padding(horizontal = 6.dp), Alignment.Center) {
                    Text(
                        line.number, color = ink, style = Theme.sans(15, FontWeight.Bold), maxLines = 1, textAlign = TextAlign.Center,
                        autoSize = TextAutoSize.StepBased(9.sp, 15.sp, .5.sp),
                    )
                }
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(timing, Modifier.weight(1f, fill = false), Theme.ink, style = Theme.sans(17, FontWeight.Bold).tabular(), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (following) Icon(Icons.Filled.Navigation, null, Modifier.size(14.dp), tint = Theme.accent)
                    }
                    Text(stop, color = Theme.inkDim, style = Theme.caption, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Button(onTicket, shape = CircleShape, contentPadding = PaddingValues(horizontal = 18.dp)) {
                Text(stringResource(R.string.ticket), style = Theme.sans(14, FontWeight.SemiBold))
            }
        }
    }
}

/** Says over the map that nothing goes there. */
@Composable
internal fun NoRoute() = Box(Modifier.fillMaxWidth(), Alignment.Center) {
    Surface(shape = CircleShape, color = Theme.surface, shadowElevation = 6.dp) {
        Text(stringResource(R.string.no_direct), Modifier.padding(horizontal = 20.dp, vertical = 14.dp), Theme.ink, style = Theme.sans(14, FontWeight.SemiBold))
    }
}
