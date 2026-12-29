package me.yazak.niyami.support

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/** What shows of a ticket that sticks out of the [Wallet]. */
class WalletTicket(
    val names: Pair<String, String>,
    val details: Pair<String, String>,
    val date: String,
    val icon: Painter,
    val turn: Float = 0f,
)

private val WIDTH = 280.dp
private val BACK = 210.dp
private val POCKET = 150.dp
/** How far the front ticket sticks out above the wallet, and the one behind it above that. */
private val OUT = 24.dp
private val BEHIND = 40.dp
private const val SHOWN = 2

private val LeatherDark = Color(0xFF1B3A6B)
private val LeatherDeep = Color(0xFF17335F)
private val LeatherLight = Color(0xFF285C98)
private val Stitch = Color(0xFF6FA3D8)
private val Plane = Color(0xFF2F6FB5)

/**
 * The first two of [tickets] in a wallet, which opens all of them. An empty one has [empty]
 * under it: a title and a line of text.
 */
@Composable
fun Wallet(
    tickets: List<WalletTicket>,
    label: String,
    empty: Pair<String, String>,
    modifier: Modifier = Modifier,
    onOpen: (() -> Unit)? = null,
) = Column(modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
    val shown = tickets.take(SHOWN)
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    val lift by animateDpAsState(if (pressed) 6.dp else 0.dp, label = "lift")
    val rise = when (shown.size) {
        0 -> 0.dp
        1 -> OUT
        else -> OUT + BEHIND
    }
    Box(
        Modifier
            .width(WIDTH)
            .height(BACK + rise)
            .then(
                if (onOpen == null) Modifier
                else Modifier.clickable(touches, indication = null, role = Role.Button, onClick = onOpen),
            )
            .semantics(mergeDescendants = true) { contentDescription = label },
        Alignment.BottomCenter,
    ) {
        val round = RoundedCornerShape(26.dp)
        Box(
            Modifier.fillMaxWidth().height(BACK).shadow(8.dp, round)
                .background(Brush.verticalGradient(listOf(LeatherDark, LeatherDeep)), round),
        )
        // The one in front is drawn last.
        for (at in shown.indices.reversed()) {
            val top = if (at == 0) rise - OUT else 0.dp
            Stub(shown[at], Modifier.align(Alignment.TopCenter).offset(y = top - lift).width(if (at == 0) 245.dp else 229.dp))
        }
        Pocket()
    }
    if (tickets.isEmpty()) {
        Column(Modifier.padding(horizontal = 18.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            Text(empty.first, style = Theme.sans(15, FontWeight.SemiBold), color = Theme.inkDim, textAlign = TextAlign.Center)
            Text(empty.second, style = Theme.caption, color = Theme.inkDim, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun Pocket() {
    val shape = RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp, bottomStart = 26.dp, bottomEnd = 26.dp)
    Canvas(
        Modifier.fillMaxWidth().height(POCKET).shadow(6.dp, shape)
            .background(Brush.verticalGradient(listOf(LeatherLight, LeatherDeep)), shape),
    ) {
        val inset = 8.dp.toPx()
        drawRoundRect(
            Stitch,
            Offset(inset, inset),
            Size(size.width - inset * 2, size.height - inset * 2),
            CornerRadius(16.dp.toPx()),
            Stroke(1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))),
        )
    }
}

/** The head of a ticket. The rest of it is in the wallet. */
@Composable
private fun Stub(ticket: WalletTicket, modifier: Modifier) = Column(
    modifier.height(130.dp).clip(ConcaveCard).background(Theme.surface).border(1.dp, Theme.line, ConcaveCard)
        .padding(horizontal = 18.dp, vertical = 12.dp),
) {
    // As much of a ticket shows with any text size, so its letters don't grow either.
    val density = LocalDensity.current
    fun style(size: Int, weight: FontWeight) = with(density) {
        Theme.sans(size, weight).copy(fontSize = size.dp.toSp(), lineHeight = (size * 1.2f).dp.toSp())
    }
    // Islands have names where airports have codes.
    val name = style(if (maxOf(ticket.names.first.length, ticket.names.second.length) > 5) 14 else 21, FontWeight.SemiBold)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(ticket.names.first, style = name, color = Theme.ink, maxLines = 1)
        Dashes(Plane.copy(alpha = .5f), Modifier.weight(1f).padding(horizontal = 10.dp))
        Icon(ticket.icon, null, Modifier.size(20.dp).rotate(ticket.turn), tint = Plane)
        Dashes(Plane.copy(alpha = .5f), Modifier.weight(1f).padding(horizontal = 10.dp))
        Text(ticket.names.second, style = name, color = Theme.ink, maxLines = 1)
    }
    val small = style(11, FontWeight.Medium)
    @Composable
    fun RowScope.Small(text: String, side: TextAlign, share: Float) =
        Text(text, Modifier.weight(share), Theme.inkDim, style = small, textAlign = side, maxLines = 1, overflow = TextOverflow.Ellipsis)
    Row(Modifier.padding(top = 3.dp, bottom = 12.dp)) {
        Small(ticket.details.first, TextAlign.Start, 1f)
        Small(ticket.date, TextAlign.Center, 1.4f)
        Small(ticket.details.second, TextAlign.End, 1f)
    }
    Dashes(Theme.line, Modifier.fillMaxWidth())
}

@Composable
private fun Dashes(color: Color, modifier: Modifier) = Canvas(modifier.height(1.5.dp)) {
    drawLine(
        color, Offset(0f, size.height / 2), Offset(size.width, size.height / 2), size.height,
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())),
    )
}
