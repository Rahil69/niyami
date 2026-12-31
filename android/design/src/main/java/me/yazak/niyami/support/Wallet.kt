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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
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

private val FRONT = 211.dp

/** How far the front ticket sticks out above the front, and the one behind it above that. */
private val OUT = 91.dp
private val BEHIND = 11.dp

/** How far each lighter layer looks out above the front. */
private val LIGHT = 15.4.dp
private val MIDDLE = 7.7.dp
private const val SHOWN = 2

private val Leather = listOf(Color(0xFF0F5C9C), Color(0xFF0D4B7E), Color(0xFF0C3663))
private val LeatherLight = Color(0xFFC0E9FF)
private val LeatherMiddle = Color(0xFF8FCDF3)
private val Stitch = Color(0xFF6FB0DC).copy(alpha = .75f)
private val Plane = Color(0xFF1273B8)
private val PlaneTrail = Color(0xFF9FD0EF)
private val TicketText = Color(0xFF6D717C)

/** The front of a wallet: round corners, and a dip in the middle of the top to take tickets out by. */
private class WalletShape(private val corner: Dp = 33.dp) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        fun px(dp: Float) = dp * density.density
        val w = size.width
        val h = size.height
        val middle = w / 2
        val c = with(density) { corner.toPx() }
        val k = c * .45f
        val half = px(45f)
        val deep = px(15.7f)
        return Outline.Generic(
            Path().apply {
                moveTo(0f, c)
                cubicTo(0f, k, k, 0f, c, 0f)
                lineTo(middle - half, 0f)
                cubicTo(middle - half + px(16f), 0f, middle - px(17f), deep, middle, deep)
                cubicTo(middle + px(17f), deep, middle + half - px(16f), 0f, middle + half, 0f)
                lineTo(w - c, 0f)
                cubicTo(w - k, 0f, w, k, w, c)
                lineTo(w, h - c)
                cubicTo(w, h - k, w - k, h, w - c, h)
                lineTo(c, h)
                cubicTo(k, h, 0f, h - k, 0f, h - c)
                close()
            },
        )
    }
}

private val Billfold = WalletShape()
private val Seam = WalletShape(25.dp)

/**
 * The first of [tickets] in a wallet, with the next behind it. It opens all of them. An empty
 * one has [empty] under it: a title and a line of text.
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
    val rise by animateDpAsState(
        if (shown.isEmpty()) LIGHT else OUT + BEHIND * (shown.size - 1),
        spring(.82f, Spring.StiffnessLow), label = "rise",
    )
    Box(
        Modifier
            .widthIn(max = 420.dp)
            .fillMaxWidth()
            .height(FRONT + rise)
            .then(
                if (onOpen == null) Modifier
                else Modifier.clickable(touches, indication = null, role = Role.Button, onClick = onOpen),
            )
            .semantics(mergeDescendants = true) { contentDescription = label },
        Alignment.TopCenter,
    ) {
        // The one in front is drawn last.
        for (at in shown.indices.reversed()) {
            Stub(shown[at], front = at == 0, Modifier.offset(y = rise - OUT - BEHIND * at - lift).fillMaxWidth(.874f * (1 - .05f * at)))
        }
        Box(Modifier.offset(y = rise - LIGHT).fillMaxWidth().height(FRONT).padding(horizontal = 15.dp).background(LeatherLight, Billfold))
        Box(Modifier.offset(y = rise - MIDDLE).fillMaxWidth().height(FRONT).padding(horizontal = 7.5.dp).background(LeatherMiddle, Billfold))
        Canvas(Modifier.offset(y = rise).fillMaxWidth().height(FRONT).background(Brush.verticalGradient(Leather), Billfold)) {
            val inset = 8.dp.toPx()
            val seam = Seam.createOutline(Size(size.width - inset * 2, size.height - inset * 2), layoutDirection, this)
            translate(inset, inset) {
                drawOutline(seam, Stitch, style = Stroke(1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
            }
        }
    }
    if (tickets.isEmpty()) {
        Column(Modifier.padding(horizontal = 18.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            Text(empty.first, style = Theme.sans(15, FontWeight.SemiBold), color = Theme.inkDim, textAlign = TextAlign.Center)
            Text(empty.second, style = Theme.caption, color = Theme.inkDim, textAlign = TextAlign.Center)
        }
    }
}

/** The head of a ticket. The rest of it is in the wallet, and of one that isn't in [front] only the edge shows. */
@Composable
private fun Stub(ticket: WalletTicket, front: Boolean, modifier: Modifier) {
    Column(modifier.height(150.dp).clip(ConcaveCard).background(Theme.surface).then(if (front) Modifier else Modifier.border(1.dp, Theme.line, ConcaveCard)).padding(start = 16.dp, end = 16.dp, top = 14.dp)) {
        if (!front) return@Column
        // As much of a ticket shows with any text size, so its letters don't grow either.
        val density = LocalDensity.current
        fun style(size: Int, weight: FontWeight) = with(density) {
            Theme.sans(size, weight).copy(fontSize = size.dp.toSp(), lineHeight = (size * 1.2f).dp.toSp())
        }
        // Islands have names where airports have codes.
        val name = style(if (maxOf(ticket.names.first.length, ticket.names.second.length) > 5) 15 else 24, FontWeight.SemiBold)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(ticket.names.first, style = name, color = Theme.ink, maxLines = 1)
            Dashes(PlaneTrail, Modifier.weight(1f).padding(horizontal = 8.dp))
            Icon(ticket.icon, null, Modifier.size(18.dp).rotate(ticket.turn), tint = Plane)
            Dashes(PlaneTrail, Modifier.weight(1f).padding(horizontal = 8.dp))
            Text(ticket.names.second, style = name, color = Theme.ink, maxLines = 1)
        }
        val small = style(12, FontWeight.Normal)
        @Composable
        fun RowScope.Small(text: String, side: TextAlign, share: Float) =
            Text(text, Modifier.weight(share), TicketText, style = small, textAlign = side, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Row(Modifier.padding(vertical = 7.dp)) {
            Small(ticket.details.first, TextAlign.Start, 1f)
            Small(ticket.date, TextAlign.Center, 1.2f)
            Small(ticket.details.second, TextAlign.End, 1f)
        }
        Dashes(Theme.line, Modifier.fillMaxWidth())
    }
}

@Composable
internal fun Dashes(color: Color, modifier: Modifier) = Canvas(modifier.height(1.5.dp)) {
    drawLine(
        color, Offset(0f, size.height / 2), Offset(size.width, size.height / 2), size.height,
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())),
    )
}
