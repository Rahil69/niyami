package me.yazak.niyami.support

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.unit.sp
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
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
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

/** One of the services at the top of a page. [overMap] fills those that aren't open, so that they can be read there. */
@Composable
fun ServicePill(icon: Painter, name: String, active: Boolean, modifier: Modifier = Modifier, overMap: Boolean = false, onClick: () -> Unit) {
    val color = if (active) Theme.ink else Theme.inkDim
    Row(
        modifier
            .clip(CircleShape)
            .then(if (active) Modifier.background(Theme.surface) else if (overMap) Modifier.background(Theme.paper) else Modifier)
            .border(1.5.dp, Theme.line, CircleShape)
            .selectable(active, role = Role.Tab, onClick = onClick)
            .heightIn(min = 52.dp)
            .padding(horizontal = 10.dp, vertical = 14.dp),
        Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(18.dp), tint = color)
        Text(name, style = Theme.sans(15, FontWeight.SemiBold), color = color, maxLines = 1, autoSize = fit(15))
    }
}

/** Letters that shrink rather than being cut off. */
private fun fit(size: Int) = TextAutoSize.StepBased((size * .7f).sp, size.sp, .5.sp)

/** Where a trip starts or ends: a [code] of three characters, and a [name] for places that few know by a code. */
class TripEnd(
    val label: String,
    val code: String?,
    val name: String? = null,
    /** False only says the name to screen readers. */
    val showsName: Boolean = true,
    val onClick: () -> Unit,
) {
    internal val shownName get() = name?.takeIf { showsName }
}

/** How far down the tiles start, below their label. */
private val LABEL = 24.dp

/** From and to on tiles, with the way between them and a button to turn it around. */
@Composable
fun RoutePicker(from: TripEnd, to: TripEnd, swap: String, canSwap: Boolean = true, onSwap: () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(top = 18.dp, bottom = 18.dp), Alignment.TopCenter) {
        RouteLines(Modifier.morph("lines").padding(top = LABEL + 6.dp).size(140.dp, 30.dp))
        Row(Modifier.fillMaxWidth()) {
            End(from, Alignment.Start, Modifier.weight(1f))
            // As wide as the lines between them.
            Spacer(Modifier.width(100.dp))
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
        Modifier.morph("tiles $side").widthIn(max = 100.dp).clearAndSetSemantics { if (end.shownName == null) contentDescription = end.name ?: end.code.orEmpty() },
        Arrangement.spacedBy(5.dp),
    ) {
        // The tiles don't grow with the text size, so neither do their letters.
        val size = with(LocalDensity.current) { 22.dp.toSp() }
        for (at in 0..2) {
            val letter = end.code?.getOrNull(at)
            Box(Modifier.weight(1f).height(44.dp).background(Theme.surface, RoundedCornerShape(9.dp)), Alignment.Center) {
                Text(
                    "${letter ?: '–'}",
                    style = Theme.sans(22, FontWeight.SemiBold).copy(fontSize = size, lineHeight = size),
                    color = if (letter == null) Theme.inkFaint else Theme.ink,
                    maxLines = 1,
                )
            }
        }
    }
    end.shownName?.let {
        Text(
            it, style = Theme.sans(14, FontWeight.Medium), color = if (end.code == null) Theme.accent else Theme.inkDim,
            maxLines = 2, overflow = TextOverflow.Ellipsis,
            textAlign = if (side == Alignment.Start) TextAlign.Start else TextAlign.End,
        )
    }
}


/** A dashed arc over a solid one. Both fade out before they reach the tiles. */
@Composable
private fun RouteLines(modifier: Modifier) = Canvas(modifier) {
    fun faded(color: Color) = Brush.horizontalGradient(0f to color.copy(alpha = 0f), .24f to color, .76f to color, 1f to color.copy(alpha = 0f))
    val foot = 22.dp.toPx()
    val arc = Path().apply {
        moveTo(0f, foot)
        quadraticTo(size.width / 2, -foot * .4f, size.width, foot)
    }
    val width = 1.5.dp.toPx()
    val dash = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx()))
    drawPath(arc, faded(Theme.inkFaint), style = Stroke(width, pathEffect = dash))
    translate(top = 8.dp.toPx()) { drawPath(arc, faded(Theme.inkFaint.copy(alpha = .7f)), style = Stroke(width)) }
}

/** Up to three [OptionTile]s side by side, all as tall as the tallest. */
@Composable
fun OptionTiles(content: @Composable RowScope.() -> Unit) =
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp), content = content)

/** One choice of a trip, on a card with scooped corners. */
@Composable
fun RowScope.OptionTile(icon: Painter, value: String, enabled: Boolean = true, onClick: () -> Unit) = Tile(icon, enabled, 0f, onClick) {
    Text(value, style = Theme.sans(14, FontWeight.SemiBold), color = Theme.ink, maxLines = 3, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
}

/** One way or return. Its arrows turn around, and the words change places. */
@Composable
fun RowScope.TripTile(round: Boolean, oneWay: String, both: String, onClick: () -> Unit) {
    val turn by animateFloatAsState(if (round) 180f else 0f, spring(.72f, Spring.StiffnessMediumLow), label = "turn")
    Tile(rememberVectorPainter(Icons.Default.SwapHoriz), true, turn, onClick) {
        AnimatedContent(
            round,
            transitionSpec = { slideInVertically { -it } + fadeIn() togetherWith slideOutVertically { it } + fadeOut() },
            label = "trip",
        ) { Text(if (it) both else oneWay, style = Theme.sans(14, FontWeight.SemiBold), color = Theme.ink, maxLines = 1) }
    }
}

@Composable
private fun RowScope.Tile(icon: Painter, enabled: Boolean, turn: Float, onClick: () -> Unit, text: @Composable () -> Unit) = Column(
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
    TileIcon(icon, turn)
    text()
}

@Composable
private fun TileIcon(icon: Painter, turn: Float = 0f) = Box(Modifier.size(44.dp).background(Theme.surfaceHi, CircleShape), Alignment.Center) {
    Icon(icon, null, Modifier.size(21.dp).graphicsLayer { rotationZ = turn }, tint = Theme.inkDim)
}

/** Both days of a return trip on one card. */
@Composable
fun DatesCard(icon: Painter, first: String, last: String, onFirst: () -> Unit, onLast: () -> Unit) = Row(
    Modifier.fillMaxWidth().height(IntrinsicSize.Min).clip(ConcaveCard).background(Theme.surface),
    verticalAlignment = Alignment.CenterVertically,
) {
    @Composable
    fun half(text: String, onClick: () -> Unit) = Column(
        Modifier.weight(1f).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 6.dp, vertical = 20.dp),
        Arrangement.spacedBy(10.dp),
        Alignment.CenterHorizontally,
    ) {
        TileIcon(icon)
        Text(text, style = Theme.sans(14, FontWeight.SemiBold), color = Theme.ink, maxLines = 1)
    }
    half(first, onFirst)
    Box(Modifier.width(1.dp).fillMaxHeight().padding(vertical = 18.dp).background(Theme.line))
    half(last, onLast)
}

/** A ticket as a boarding pass, with holes where it tears. Without [onClick] it is only shown. */
@Composable
fun WalletCard(
    title: String,
    state: String,
    icon: Painter,
    names: Pair<String, String>,
    details: Pair<String, String>,
    first: Pair<String, String>,
    last: Pair<String, String>,
    modifier: Modifier = Modifier,
    /** What is behind it, which shows through the holes. */
    behind: Color = Theme.surface,
    turn: Float = 0f,
    onClick: (() -> Unit)? = null,
) = Column(
    modifier
        .width(300.dp)
        .clip(RoundedCornerShape(24.dp))
        .background(Brush.linearGradient(listOf(Color(0xFF8E95F2), Color(0xFF6670EC))))
        .then(if (onClick == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick)),
) {
    val quiet = Color.White.copy(alpha = .8f)
    Column(Modifier.padding(18.dp), Arrangement.spacedBy(18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, Modifier.size(16.dp).rotate(turn), tint = Color.White)
            Text(title, Modifier.padding(horizontal = 6.dp).weight(1f), Color.White, style = Theme.sans(13, FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                state,
                Modifier.background(Color.White.copy(alpha = .22f), CircleShape).padding(horizontal = 9.dp, vertical = 4.dp),
                Color.White, style = Theme.sans(9, FontWeight.Bold).copy(letterSpacing = .5.sp), maxLines = 1,
            )
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            WalletText(names.first, details.first, quiet, Alignment.Start)
            Box(Modifier.padding(horizontal = 10.dp).width(58.dp), Alignment.Center) {
                Dashes(Color.White.copy(alpha = .45f), Modifier.fillMaxWidth())
                Icon(icon, null, Modifier.size(18.dp).rotate(turn), tint = Color.White)
            }
            WalletText(names.second, details.second, quiet, Alignment.End)
        }
    }
    Box(Modifier.fillMaxWidth().height(18.dp), Alignment.Center) {
        Dashes(Color.White.copy(alpha = .5f), Modifier.fillMaxWidth().padding(horizontal = 16.dp))
        Box(Modifier.align(Alignment.CenterStart).offset(x = (-9).dp).size(18.dp).background(behind, CircleShape))
        Box(Modifier.align(Alignment.CenterEnd).offset(x = 9.dp).size(18.dp).background(behind, CircleShape))
    }
    Row(Modifier.padding(horizontal = 18.dp, vertical = 14.dp)) {
        for ((field, side) in listOf(first to Alignment.Start, last to Alignment.End)) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp), side) {
                Text(field.first, style = Theme.sans(10, FontWeight.Medium), color = quiet)
                Text(field.second, style = Theme.sans(13, FontWeight.SemiBold), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun RowScope.WalletText(name: String, detail: String, quiet: Color, side: Alignment.Horizontal) =
    Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp), side) {
        Text(name, style = Theme.heading(30), color = Color.White, maxLines = 1, autoSize = fit(30))
        if (detail.isNotEmpty()) Text(detail, style = Theme.sans(11, FontWeight.Medium), color = quiet, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }

/** A choice that slides up from the bottom. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ChoiceSheet(title: String, close: String, onClose: () -> Unit, onPress: () -> Unit = onClose, content: @Composable ColumnScope.() -> Unit) = ModalBottomSheet(
    onDismissRequest = onClose,
    containerColor = Theme.surface,
    sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
) {
    Column(Modifier.imePadding().padding(bottom = 12.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = Theme.heading(20), color = Theme.ink)
            TextButton(onPress) { Text(close) }
        }
        content()
    }
}

/** A calendar for one day between [earliest] and [latest], both included. [close] also takes the day that is shown. */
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
    fun done() {
        onChange(state.selectedDateMillis?.let(::dayOf)?.takeIf { it in earliest..latest } ?: date)
        onClose()
    }
    ChoiceSheet(title, close, onClose, ::done) {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            DatePicker(state, title = null, headline = null, showModeToggle = false)
        }
    }
}

private fun dayOf(utcMillis: Long): LocalDate = Instant.ofEpochMilli(utcMillis).atZone(ZoneOffset.UTC).toLocalDate()
