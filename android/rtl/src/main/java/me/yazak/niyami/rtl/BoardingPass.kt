package me.yazak.niyami.rtl

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import me.yazak.niyami.rtl.domain.shortCode
import me.yazak.niyami.support.Theme

/** Two words at the ends of a line: what it is, and what it says. */
data class Ends(val start: String, val end: String)

private val STUB = 92.dp

/** Codes for two places, as flights have them. Their names go below. */
fun codes(from: String, to: String) = Ends(shortCode(from), shortCode(to))

/** The boarding pass that flights are chosen from, for a bus or a boat. The [strong] one stands out. */
@Composable
fun BoardingPass(
    names: Ends,
    details: Ends,
    labels: Ends,
    values: Ends,
    stub: String,
    boat: Boolean,
    strong: Boolean,
    modifier: Modifier = Modifier,
    note: String? = null,
    onClick: (() -> Unit)? = null,
) {
    val colors = if (strong) listOf(Color(0xff8e95f2), Color(0xff6670ec)) else listOf(Theme.surface, Theme.surface)
    val dashes = if (strong) Color.White.copy(alpha = .4f) else Theme.paper
    val drawing = if (boat) R.drawable.ic_boat else R.drawable.ic_bus
    // Large system text needs a line for each, instead of two ends of one line.
    val large = LocalDensity.current.fontScale > 1.3f
    CompositionLocalProvider(LocalContentColor provides if (strong) Color.White else Theme.ink) {
        Row(
            modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(Theme.cardRadius))
                .background(Brush.linearGradient(colors))
                .drawWithContent {
                    drawContent()
                    val x = size.width - STUB.toPx()
                    val inset = 14.dp.toPx()
                    val dash = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx()))
                    drawLine(dashes, Offset(x, inset), Offset(x, size.height - inset), 1.dp.toPx(), pathEffect = dash)
                    drawCircle(Theme.paper, 9.dp.toPx(), Offset(x, 0f))
                    drawCircle(Theme.paper, 9.dp.toPx(), Offset(x, size.height))
                }
                .then(if (onClick == null) Modifier.semantics(mergeDescendants = true) {} else Modifier.clickable(onClick = onClick))
                .padding(vertical = 18.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f).padding(horizontal = 18.dp), Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    // Islands have names where airports have codes.
                    val size = if (maxOf(names.start.length, names.end.length) > 6 || large) 17 else 24
                    Text(names.start, Modifier.weight(1f), style = Theme.heading(size), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (!large) Icon(painterResource(drawing), null, Modifier.padding(horizontal = 6.dp).size(24.dp))
                    Text(
                        names.end, Modifier.weight(1f), style = Theme.heading(size), maxLines = 1,
                        overflow = TextOverflow.Ellipsis, textAlign = TextAlign.End,
                    )
                }
                val small = Theme.sans(12, FontWeight.Normal)
                if (large) {
                    Text(listOf(details.start, details.end).filter { it.isNotEmpty() }.joinToString("\n"), style = small)
                } else Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                    Text(details.start, Modifier.weight(1f), style = small, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (details.end.isNotEmpty()) {
                        Text(
                            details.end, Modifier.weight(1f), style = small, maxLines = 1,
                            overflow = TextOverflow.Ellipsis, textAlign = TextAlign.End,
                        )
                    }
                }
                Canvas(Modifier.fillMaxWidth().height(1.dp)) {
                    drawLine(
                        dashes, Offset.Zero, Offset(size.width, 0f), 1.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())),
                    )
                }
                if (large) {
                    Field(labels.start, values.start)
                    Field(labels.end, values.end)
                } else Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                    Field(labels.start, values.start)
                    Field(labels.end, values.end, Modifier.padding(start = 12.dp), Alignment.End)
                }
            }
            Column(Modifier.width(STUB).padding(horizontal = 6.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Icon(
                    // Its own, as a drawing can't be shared between two sizes.
                    painterResource(drawing), null,
                    Modifier.size(40.dp).background(if (strong) Color.White.copy(alpha = .22f) else Theme.wash, CircleShape).padding(10.dp),
                )
                Text(stub, style = Theme.heading(11), textAlign = TextAlign.Center)
                if (note != null) Text(note, style = Theme.sans(11, FontWeight.Normal), textAlign = TextAlign.Center)
            }
        }
    }
}

@Composable
private fun Field(label: String, value: String, modifier: Modifier = Modifier, side: Alignment.Horizontal = Alignment.Start) =
    Column(modifier, horizontalAlignment = side) {
        Text(label, style = Theme.sans(12, FontWeight.Normal))
        Text(value, style = Theme.heading(16), maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
