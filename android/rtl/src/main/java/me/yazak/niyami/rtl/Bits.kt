package me.yazak.niyami.rtl

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.title
import me.yazak.niyami.support.Theme

private val CardShape = RoundedCornerShape(Theme.cardRadius)

/** A white card that is as wide as the page allows. */
fun Modifier.card(fill: Color = Theme.surface) =
    fillMaxWidth().padding(horizontal = Theme.gutter).clip(CardShape).background(fill)

/** One row of a card whose rows are separate items in a list. */
fun Modifier.cardRow(first: Boolean, last: Boolean): Modifier {
    val top = if (first) Theme.cardRadius else 0.dp
    val bottom = if (last) Theme.cardRadius else 0.dp
    return fillMaxWidth().padding(horizontal = Theme.gutter)
        .clip(RoundedCornerShape(top, top, bottom, bottom)).background(Theme.surface)
}

/** The route number as a sign in RTL's colour for it. */
@Composable
fun LineSign(number: String, color: String, modifier: Modifier = Modifier) {
    val (background, foreground) = remember(color) { signColors(color) }
    Box(
        modifier
            .defaultMinSize(minWidth = 48.dp, minHeight = 28.dp)
            .clip(RoundedCornerShape(8.dp))
            .background(background)
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(number, color = foreground, style = Theme.sans(14, FontWeight.Bold))
    }
}

@Composable
fun LiveDot(modifier: Modifier = Modifier) = Box(modifier.size(8.dp).clip(CircleShape).background(liveColor))

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) = Text(
    text,
    modifier.padding(start = Theme.gutter, end = Theme.gutter, top = 24.dp, bottom = 10.dp).semantics { heading() },
    style = Theme.heading(20),
    color = Theme.ink,
)

/** What is open: its sign, name and place, with the vehicle that goes there. */
@Composable
fun Heading(title: String, number: String? = null, color: String = "", detail: String? = null, boat: Boolean = false) {
    Row(
        Modifier.padding(top = 4.dp, bottom = 14.dp).card(Theme.wash).padding(18.dp),
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            if (number != null) LineSign(number, color)
            Text(title, Modifier.semantics { heading() }, style = Theme.heading(22), color = Theme.ink)
            if (detail != null) Text(detail, style = Theme.caption, color = Theme.inkDim)
        }
        Box(Modifier.size(54.dp).background(Theme.surface, CircleShape), Alignment.Center) {
            Icon(painterResource(if (boat) R.drawable.ic_boat else R.drawable.ic_bus), null, Modifier.size(26.dp), tint = Theme.accent)
        }
    }
}

@Composable
fun Muted(text: String, modifier: Modifier = Modifier, textAlign: TextAlign? = null) = Text(
    text,
    modifier,
    style = Theme.sans(14, FontWeight.Normal).tabular(),
    color = Theme.inkDim,
    textAlign = textAlign,
)

/** A line of text that is read out when it changes. */
@Composable
fun Status(text: String, live: Boolean = false, modifier: Modifier = Modifier) {
    Row(
        modifier
            .fillMaxWidth()
            .heightIn(min = 44.dp)
            .padding(horizontal = 16.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (live) LiveDot()
        Muted(text)
    }
}

@Composable
fun Loading(label: String) {
    Column(
        Modifier.fillMaxWidth().padding(32.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CircularProgressIndicator()
        Muted(label, textAlign = TextAlign.Center)
    }
}

@Composable
fun Notice(title: String, detail: String? = null, action: String? = null, onAction: () -> Unit = {}) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 32.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(title, style = Theme.heading(20), color = Theme.ink, textAlign = TextAlign.Center)
        if (detail != null) Muted(detail, textAlign = TextAlign.Center)
        if (action != null) FilledTonalButton(onAction, Modifier.padding(top = 10.dp)) { Text(action) }
    }
}

/** Shows what was loaded, or why it isn't there. */
@Composable
fun <T : Any> Show(loaded: Loaded<T>, label: String, content: @Composable (T) -> Unit) {
    val data = loaded.data
    val error = loaded.error
    when {
        data != null -> content(data)
        error != null -> Notice(error.text(), action = stringResource(R.string.try_again), onAction = loaded::retry)
        else -> Loading(label)
    }
}

/** A stop on a route: a dot on the route's line, with its name and one value. */
@Composable
fun StopRow(
    color: String,
    first: Boolean,
    last: Boolean,
    modifier: Modifier = Modifier,
    marked: Boolean = false,
    content: @Composable RowScope.() -> Unit,
) {
    val line = remember(color) { parseColor(color) }
    Row(
        modifier.fillMaxWidth().height(IntrinsicSize.Min).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Canvas(Modifier.width(20.dp).fillMaxHeight()) {
            val top = if (first) center.y else 0f
            val bottom = if (last) center.y else size.height
            if (bottom > top) drawLine(line, Offset(center.x, top), Offset(center.x, bottom), 4.dp.toPx())
            drawCircle(line, if (marked) 9.dp.toPx() else 7.dp.toPx())
            drawCircle(Color.White, 4.5.dp.toPx())
        }
        Row(
            Modifier.weight(1f).heightIn(min = 54.dp).padding(start = 14.dp, top = 8.dp, bottom = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            content = content,
        )
    }
}

@Composable
fun RowScope.StopNames(name: String, detail: String? = null) {
    Column(Modifier.weight(1f)) {
        Text(name, style = Theme.body, color = Theme.ink)
        if (!detail.isNullOrEmpty()) Muted(detail)
    }
}

/** The next departure, set apart as the one thing most people came for. */
@Composable
fun NextUp(label: String, time: String, wait: String) {
    Row(
        Modifier.padding(top = 4.dp).card(Theme.mint).padding(18.dp).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.Bottom,
    ) {
        Column(Modifier.weight(1f)) {
            Text(label, style = Theme.caption, color = Theme.ink)
            Text(time, style = Theme.heading(32, FontWeight.Bold).tabular(), color = Theme.ink)
        }
        Text(wait, style = Theme.heading(22).tabular(), color = Theme.ink)
    }
}

/** What is being bought, as the same boarding pass that flights have. */
@Composable
fun TicketStub(line: Line, detail: String, price: String?, trip: Pair<String, String>? = null, number: String = line.number) {
    val boat = line.service != Service.BUS
    BoardingPass(
        names = trip?.let { (from, to) -> codes(from, to) }
            ?: Ends(number, stringResource(if (boat) R.string.ferry_short else R.string.bus_short)),
        details = trip?.let { (from, to) -> Ends(from, to) } ?: Ends(line.title(), ""),
        labels = Ends(stringResource(R.string.total), stringResource(R.string.ticket_type)),
        values = Ends(price ?: "–", detail),
        stub = if (trip == null) stringResource(R.string.rtl_short) else number,
        boat = boat,
        strong = true,
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        note = if (price == null) stringResource(R.string.choose_journey) else null,
    )
}

/** A problem with what was typed or ordered, read out at once. */
@Composable
fun Problem(text: String?) {
    if (text == null) return
    Text(text, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, color = Theme.error, style = Theme.body)
}
