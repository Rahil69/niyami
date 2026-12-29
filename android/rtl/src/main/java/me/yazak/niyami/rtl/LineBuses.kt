package me.yazak.niyami.rtl

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import me.yazak.niyami.rtl.R
import me.yazak.niyami.rtl.domain.LineDetail
import me.yazak.niyami.rtl.domain.LineProgress
import me.yazak.niyami.rtl.domain.ListPlace
import me.yazak.niyami.rtl.domain.LiveLine
import me.yazak.niyami.support.Theme

private const val STEP = 1_000

/** Buses closer than this many stops are moved apart sideways. */
private const val CLOSE = 0.4
private val SIZE = 28.dp

/** The buses of a route, moving along its [list] of stops. It lies over the list. */
@Composable
fun LineBuses(detail: LineDetail, live: LiveLine?, list: LazyListState, modifier: Modifier = Modifier) {
    val latest by rememberUpdatedState(live)
    // Refreshed data keeps the same road, so the buses carry on where they are.
    val progress = remember(detail.line.id, detail.path.segments) { LineProgress(detail) }
    val places by produceState(emptyList<ListPlace>(), progress) {
        while (true) {
            val now = latest
            value = if (now == null) emptyList() else progress.places(now.vehicles, now.arrivals, System.nanoTime() / 1e9).sortedBy { it.at }
            delay(STEP.toLong())
        }
    }
    // The times beside the stops say the same to a screen reader.
    Box(modifier.fillMaxSize().clipToBounds().clearAndSetSemantics {}) {
        var side = 0
        places.forEachIndexed { index, place ->
            side = if (index > 0 && place.at - places[index - 1].at < CLOSE) side + 1 else 0
            key(place.id) { LineBus(place, side, detail.line.color, list) }
        }
    }
}

@Composable
private fun LineBus(place: ListPlace, side: Int, color: String, list: LazyListState) {
    val at = remember { Animatable(place.at.toFloat()) }
    LaunchedEffect(place.at) {
        // When it has gone somewhere else in the list, sliding would look wrong.
        if (abs(at.value - place.at) > 2) at.snapTo(place.at.toFloat()) else at.animateTo(place.at.toFloat(), tween(STEP, easing = LinearEasing))
    }
    val (fill, ink) = remember(color) { signColors(color) }
    val moving = rememberInfiniteTransition()
    val pulse by moving.animateFloat(0f, 1f, infiniteRepeatable(tween(2_000)))
    val ride by moving.animateFloat(-1f, 1f, infiniteRepeatable(tween(350), RepeatMode.Reverse))
    Box(
        Modifier
            .offset {
                // The middle of the line beside the stops, inside their card.
                val x = (Theme.gutter + 26.dp).toPx() + side * 9.dp.toPx() - SIZE.toPx() / 2
                val y = list.middleOf(at.value) ?: -1_000f
                IntOffset(x.roundToInt(), (y - SIZE.toPx() / 2).roundToInt())
            }
            .size(SIZE),
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val radius = size.minDimension / 2
            if (!place.stopped) drawCircle(fill.copy(alpha = 0.5f * (1 - pulse)), radius * (1 + 0.8f * pulse))
            drawCircle(Color.White, radius)
            drawCircle(fill, radius - 2.dp.toPx())
        }
        Icon(
            painterResource(R.drawable.ic_bus),
            null,
            Modifier.size(17.dp).graphicsLayer {
                if (place.stopped) return@graphicsLayer
                translationY = ride * 0.6f * density
                rotationZ = ride * 2
            },
            tint = ink,
        )
        if (place.stopped) PauseMark(Modifier.align(Alignment.TopEnd).offset(6.dp, (-6).dp))
    }
}

@Composable
private fun PauseMark(modifier: Modifier) = Canvas(modifier.size(15.dp)) {
    drawCircle(Color.White)
    drawCircle(Color(0xFF111111), size.minDimension / 2 - 1.2.dp.toPx())
    for (side in listOf(-1, 1)) {
        val x = center.x + side * 2.dp.toPx()
        val half = 2.8.dp.toPx()
        drawLine(Color.White, Offset(x, center.y - half), Offset(x, center.y + half), 1.9.dp.toPx(), StrokeCap.Round)
    }
}

/** Where a place between two items is on screen, or null when neither is. */
private fun LazyListState.middleOf(at: Float): Float? {
    val index = at.toInt()
    val items = layoutInfo.visibleItemsInfo
    fun middle(item: Int) = items.find { it.index == item }?.let { it.offset + it.size / 2f }
    val here = middle(index)
    val next = middle(index + 1)
    val size = items.firstOrNull()?.size ?: return null
    val from = here ?: next?.minus(size) ?: return null
    return from + ((next ?: (from + size)) - from) * (at - index)
}
