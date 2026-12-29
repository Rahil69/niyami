package me.yazak.niyami.support

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.DatePicker
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

// What a trip is chosen with, the same for flights, buses and ferries.

/** A rectangle with a bite taken out of each corner. */
object ConcaveCard : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = size.width
        val h = size.height
        val r = minOf(with(density) { 16.dp.toPx() }, w / 2, h / 2)
        return Outline.Generic(
            Path().apply {
                moveTo(r, 0f)
                lineTo(w - r, 0f)
                arcTo(Rect(w - r, -r, w + r, r), 180f, -90f, false)
                lineTo(w, h - r)
                arcTo(Rect(w - r, h - r, w + r, h + r), 270f, -90f, false)
                lineTo(r, h)
                arcTo(Rect(-r, h - r, r, h + r), 0f, -90f, false)
                lineTo(0f, r)
                arcTo(Rect(-r, -r, r, r), 90f, -90f, false)
                close()
            },
        )
    }
}

/** One of the services at the top of a search. Without [onClick] it only shows where you are. */
@Composable
fun ServicePill(icon: Painter, name: String, active: Boolean, modifier: Modifier = Modifier, onClick: (() -> Unit)? = null) {
    val color = if (active) Theme.ink else Theme.inkFaint
    Row(
        modifier
            .clip(CircleShape)
            .then(if (active) Modifier.background(Theme.surface).border(1.dp, Theme.line, CircleShape) else Modifier)
            .then(if (onClick == null) Modifier else Modifier.selectable(active, role = Role.Tab, onClick = onClick))
            .padding(horizontal = 18.dp, vertical = 12.dp),
        Arrangement.spacedBy(8.dp),
        Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(18.dp), tint = color)
        Text(name, style = Theme.sans(15, FontWeight.SemiBold), color = color, maxLines = 1)
    }
}

/** Where a trip starts or ends: a [code] of three characters, and a [name] for places that few know by a code. */
class TripEnd(val label: String, val code: String?, val name: String? = null, val onClick: () -> Unit)

/** How far down the tiles start, below their label. */
private val LABEL = 24.dp

/** From and to on tiles, with the way between them and a button to turn it around. */
@Composable
fun RoutePicker(from: TripEnd, to: TripEnd, swap: String, canSwap: Boolean = true, onSwap: () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(top = 18.dp, bottom = if (from.name == null) 18.dp else 0.dp), Alignment.TopCenter) {
        RouteLines(Modifier.morph("lines").padding(top = LABEL + 6.dp).size(140.dp, 30.dp))
        Row(Modifier.fillMaxWidth()) {
            End(from, Alignment.Start, Modifier.weight(1f))
            // As wide as the lines between them.
            Spacer(Modifier.width(if (from.name == null) 108.dp else 72.dp))
            End(to, Alignment.End, Modifier.weight(1f))
        }
        IconButton(
            onSwap,
            Modifier.padding(top = LABEL - 2.dp).morph("swap").size(48.dp).background(if (canSwap) Theme.accent else Theme.inkFaint, CircleShape),
            enabled = canSwap,
        ) { Icon(Icons.Default.SwapHoriz, swap, Modifier.size(20.dp), tint = Color.White) }
    }
}

@Composable
private fun End(end: TripEnd, side: Alignment.Horizontal, modifier: Modifier) = Column(
    modifier.clip(RoundedCornerShape(9.dp)).clickable(role = Role.Button, onClick = end.onClick),
    Arrangement.spacedBy(8.dp),
    side,
) {
    Text(end.label, style = Theme.caption, color = Theme.inkDim)
    Row(
        // Read as one word, and not at all when the name follows.
        Modifier.morph("tiles $side").widthIn(max = 100.dp).clearAndSetSemantics { if (end.name == null) contentDescription = end.code.orEmpty() },
        Arrangement.spacedBy(5.dp),
    ) {
        // The tiles don't grow with the text size, so neither do their letters.
        val size = with(LocalDensity.current) { 22.dp.toSp() }
        for (at in 0..2) {
            val letter = end.code?.getOrNull(at)
            Box(Modifier.weight(1f).height(44.dp).background(Theme.surface, RoundedCornerShape(9.dp)), Alignment.Center) {
                Text(
                    "${letter ?: '–'}",
                    style = Theme.sans(22, FontWeight.Medium).copy(fontSize = size, lineHeight = size),
                    color = if (letter == null) Theme.inkFaint else Theme.ink,
                    maxLines = 1,
                )
            }
        }
    }
    if (end.name != null) {
        Text(
            end.name, style = Theme.caption, color = if (end.code == null) Theme.accent else Theme.ink,
            maxLines = 2, minLines = 2, overflow = TextOverflow.Ellipsis,
            textAlign = if (side == Alignment.Start) TextAlign.Start else TextAlign.End,
        )
    }
}

/** A dashed arc over a solid one. Both fade out before they reach the tiles. */
@Composable
private fun RouteLines(modifier: Modifier) = Canvas(
    modifier
        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
        .drawWithContent {
            drawContent()
            drawRect(
                Brush.horizontalGradient(0f to Color.Transparent, .24f to Color.Black, .76f to Color.Black, 1f to Color.Transparent),
                blendMode = BlendMode.DstIn,
            )
        },
) {
    val foot = 22.dp.toPx()
    val arc = Path().apply {
        moveTo(0f, foot)
        quadraticTo(size.width / 2, -foot * .4f, size.width, foot)
    }
    val width = 1.5.dp.toPx()
    val dash = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx()))
    drawPath(arc, Theme.inkFaint, style = Stroke(width, pathEffect = dash))
    translate(top = 8.dp.toPx()) { drawPath(arc, Theme.inkFaint.copy(alpha = .7f), style = Stroke(width)) }
}

/** Up to three [OptionTile]s side by side, all as tall as the tallest. */
@Composable
fun OptionTiles(content: @Composable RowScope.() -> Unit) =
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp), content = content)

/** One choice of a trip, on a card with scooped corners. */
@Composable
fun RowScope.OptionTile(icon: Painter, value: String, enabled: Boolean = true, onClick: () -> Unit) {
    Column(
        Modifier
            .weight(1f)
            .fillMaxHeight()
            .clip(ConcaveCard)
            .background(Theme.surface)
            .clickable(enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 20.dp),
        Arrangement.spacedBy(10.dp),
        Alignment.CenterHorizontally,
    ) {
        Box(Modifier.size(44.dp).background(Theme.surfaceHi, CircleShape), Alignment.Center) {
            Icon(icon, null, Modifier.size(21.dp), tint = Theme.inkDim)
        }
        Text(value, style = Theme.sans(14, FontWeight.SemiBold), color = Theme.ink, maxLines = 3, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
    }
}

/** A ticket in the wallet, in short. Without [onClick] it is only shown. */
@Composable
fun WalletCard(
    title: String,
    icon: @Composable () -> Painter,
    names: Pair<String, String>,
    details: Pair<String, String>,
    first: Pair<String, String>,
    last: Pair<String, String>,
    modifier: Modifier = Modifier,
    turn: Float = 0f,
    onClick: (() -> Unit)? = null,
) {
    val quiet = Color.White.copy(alpha = .75f)
    Column(
        modifier
            .width(290.dp)
            .clip(RoundedCornerShape(Theme.cardRadius))
            .background(Brush.linearGradient(listOf(Color(0xFF8E95F2), Color(0xFF6670EC))))
            .then(if (onClick == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick))
            .padding(18.dp),
        Arrangement.spacedBy(16.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), Color.White, style = Theme.sans(14, FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(icon(), null, Modifier.size(18.dp).rotate(turn), tint = Color.White)
        }
        // Islands have names where airports have codes.
        val size = if (maxOf(names.first.length, names.second.length) > 5) 16 else 24
        Row(verticalAlignment = Alignment.CenterVertically) {
            WalletText(names.first, details.first, size, quiet, Alignment.Start)
            Icon(icon(), null, Modifier.padding(horizontal = 8.dp).size(20.dp).rotate(turn), tint = quiet)
            WalletText(names.second, details.second, size, quiet, Alignment.End)
        }
        Row {
            for ((field, side) in listOf(first to Alignment.Start, last to Alignment.End)) {
                Column(Modifier.weight(1f), horizontalAlignment = side) {
                    Text(field.first, style = Theme.sans(11, FontWeight.Medium), color = quiet)
                    Text(field.second, style = Theme.sans(13, FontWeight.SemiBold), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun RowScope.WalletText(name: String, detail: String, size: Int, quiet: Color, side: Alignment.Horizontal) =
    Column(Modifier.weight(1f), horizontalAlignment = side) {
        Text(name, style = Theme.heading(size), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (detail.isNotEmpty()) Text(detail, style = Theme.sans(11, FontWeight.Medium), color = quiet, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }

/** What the wallet shows before anything is bought. */
@Composable
fun EmptyWallet(icon: Painter, title: String, detail: String, modifier: Modifier = Modifier) = Column(
    modifier.fillMaxWidth().background(Theme.surface, RoundedCornerShape(Theme.cardRadius)).padding(horizontal = 18.dp, vertical = 32.dp),
    Arrangement.spacedBy(8.dp),
    Alignment.CenterHorizontally,
) {
    Icon(icon, null, Modifier.size(30.dp), tint = Theme.inkFaint)
    Text(title, style = Theme.sans(15, FontWeight.SemiBold), color = Theme.inkDim)
    Text(detail, style = Theme.caption, color = Theme.inkFaint, textAlign = TextAlign.Center)
}

/** A choice that slides up from the bottom. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ChoiceSheet(title: String, close: String, onClose: () -> Unit, content: @Composable ColumnScope.() -> Unit) = ModalBottomSheet(
    onDismissRequest = onClose,
    containerColor = Theme.surface,
    sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
) {
    Column(Modifier.imePadding().padding(bottom = 12.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = Theme.heading(20), color = Theme.ink)
            TextButton(onClose) { Text(close) }
        }
        content()
    }
}

/** A calendar for one day between [earliest] and [latest], both included. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DateSheet(
    title: String,
    close: String,
    date: LocalDate,
    earliest: LocalDate,
    latest: LocalDate = LocalDate.of(2100, 12, 31),
    onClose: () -> Unit,
    onChange: (LocalDate) -> Unit,
) {
    val state = rememberDatePickerState(
        initialSelectedDateMillis = date.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
        selectableDates = remember(earliest, latest) {
            object : SelectableDates {
                override fun isSelectableDate(utcTimeMillis: Long) = dayOf(utcTimeMillis) in earliest..latest
                override fun isSelectableYear(year: Int) = year in earliest.year..latest.year
            }
        },
    )
    LaunchedEffect(state.selectedDateMillis) {
        state.selectedDateMillis?.let(::dayOf)?.let { if (it != date && it in earliest..latest) onChange(it) }
    }
    ChoiceSheet(title, close, onClose) {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            DatePicker(state, title = null, headline = null, showModeToggle = false)
        }
    }
}

private fun dayOf(utcMillis: Long): LocalDate = Instant.ofEpochMilli(utcMillis).atZone(ZoneOffset.UTC).toLocalDate()
