package me.yazak.niyami.rtl

import androidx.compose.animation.EnterExitState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.AnchoredDraggableState
import androidx.compose.foundation.gestures.DraggableAnchors
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.animateTo
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import me.yazak.niyami.support.LocalMorph
import me.yazak.niyami.support.MORPH_MILLIS
import me.yazak.niyami.support.Theme

/** How round the top of a sheet over the map is. */
val SHEET_CORNER = 28.dp
val SheetShape = RoundedCornerShape(topStart = SHEET_CORNER, topEnd = SHEET_CORNER)

/** How fast a swipe has to be to go on to the next stop, in pixels a second. */
private const val SWIPE = 700f

/** How far a slow swipe has to go for the same. */
private val FAR = 56.dp

/** Whether the page covers the map, or is pulled down until only where the trip goes shows. */
enum class Rise { PEEK, FULL }

/**
 * Where a sheet goes when it is let go [at] a height, having last rested at [from]. A quick swipe
 * goes on to the next stop. So does a slow one that got [far] enough, as a busy phone can miss how
 * quick it was.
 */
internal fun nextStop(stops: Map<Rise, Float>, from: Rise, at: Float, speed: Float, far: Float): Rise {
    val moved = at - stops.getValue(from)
    val onwards = when {
        speed < -SWIPE -> stops.filterValues { it < at }.maxByOrNull { it.value }
        speed > SWIPE -> stops.filterValues { it > at }.minByOrNull { it.value }
        moved < -far -> stops.filterValues { it < stops.getValue(from) }.minByOrNull { kotlin.math.abs(it.value - at) }
        moved > far -> stops.filterValues { it > stops.getValue(from) }.minByOrNull { kotlin.math.abs(it.value - at) }
        else -> null
    }
    return (onwards ?: stops.minBy { kotlin.math.abs(it.value - at) }).key
}

/** The sheet over the map, which swipes between two stops. */
@Stable
class SheetState(start: Rise, private val scope: CoroutineScope, private val far: Float) {
    private val drag = AnchoredDraggableState(start)

    /** Where the sheet starts, from the top. */
    val top get() = drag.offset.takeUnless { it.isNaN() }
    val rise get() = drag.targetValue

    /** Where it last came to rest. */
    val rested get() = drag.settledValue

    /** How far it is above its lowest stop, in pixels. */
    val raisedBy get() = top?.let { drag.anchors.positionOf(Rise.PEEK) - it } ?: Float.MAX_VALUE

    /** From 0, where it covers the map, to 1, where it is all the way down. */
    val opened get() = top?.let { ((it - drag.anchors.positionOf(Rise.FULL)) / (drag.anchors.positionOf(Rise.PEEK) - drag.anchors.positionOf(Rise.FULL)).coerceAtLeast(1f)).coerceIn(0f, 1f) } ?: 0f

    fun measure(peek: Float, full: Float) = drag.updateAnchors(
        DraggableAnchors {
            Rise.PEEK at peek
            Rise.FULL at full
        },
        drag.targetValue,
    )

    fun to(next: Rise) {
        scope.launch { move(next) }
    }

    private suspend fun move(next: Rise) = drag.animateTo(next, spring(stiffness = Spring.StiffnessMediumLow))

    /** Rests where it was pulled to, as a drag alone doesn't count as getting there. */
    private fun arrive() {
        if (rested != Rise.FULL) to(Rise.FULL)
    }

    fun pull(by: Float) = drag.dispatchRawDelta(by)

    /** To the next stop after a swipe, or back. */
    suspend fun letGo(speed: Float) {
        val at = top ?: return
        move(nextStop(Rise.entries.associateWith { drag.anchors.positionOf(it) }, rested, at, speed, far))
    }

    /** A list inside moves the sheet up before it scrolls, and down once it is back at its start. */
    val scrolling = object : NestedScrollConnection {
        private val raised get() = top?.let { it <= drag.anchors.positionOf(Rise.FULL) } ?: true

        override fun onPreScroll(available: Offset, source: NestedScrollSource) =
            if (available.y < 0 && source == NestedScrollSource.UserInput) Offset(0f, pull(available.y)) else Offset.Zero

        override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource) =
            if (available.y > 0 && source == NestedScrollSource.UserInput) Offset(0f, pull(available.y)) else Offset.Zero

        override suspend fun onPreFling(available: Velocity): Velocity {
            if (raised) {
                // Pulled all the way before letting go. The rest of the swipe scrolls the list.
                arrive()
                return Velocity.Zero
            }
            letGo(available.y)
            return available
        }

        override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity {
            if (!raised) letGo(available.y)
            return available
        }
    }
}

@Composable
fun rememberSheet(): SheetState {
    val scope = rememberCoroutineScope()
    val far = with(LocalDensity.current) { FAR.toPx() }
    return rememberSaveable(saver = Saver({ it.rested.name }, { SheetState(Rise.valueOf(it), scope, far) })) { SheetState(Rise.FULL, scope, far) }
}

@Composable
fun Modifier.pulls(sheet: SheetState): Modifier = draggable(
    rememberDraggableState { sheet.pull(it) },
    Orientation.Vertical,
    onDragStopped = { sheet.letGo(it) },
)

/** Swipes a small sheet up into its page, or down to close it. */
@Composable
fun Modifier.swipes(up: (() -> Unit)?, down: () -> Unit): Modifier {
    val density = LocalDensity.current
    val pulled = remember { floatArrayOf(0f) }
    return draggable(
        rememberDraggableState { pulled[0] += it },
        Orientation.Vertical,
        onDragStarted = { pulled[0] = 0f },
        onDragStopped = { speed ->
            val far = with(density) { FAR.toPx() }
            if (up != null && (speed < -SWIPE || pulled[0] < -far)) up() else if (speed > SWIPE || pulled[0] > far) down()
        },
    )
}

/** The bar that shows a sheet can be swiped. Pressing it does the same, for those who can't swipe. */
@Composable
fun Handle(label: String?, onPress: () -> Unit) {
    Box(
        Modifier
            .fillMaxWidth()
            .then(if (label == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onPress).semantics { contentDescription = label })
            .padding(vertical = 10.dp),
        Alignment.Center,
    ) { Box(Modifier.size(40.dp, 5.dp).background(Theme.inkFaint, CircleShape)) }
}

/** From 0, where this page is still the one for flights, to 1, where it is RTL's. */
@Composable
fun rememberArrival(): State<Float> {
    val transition = LocalMorph.current?.visibility?.transition ?: return remember { mutableStateOf(1f) }
    return transition.animateFloat({ tween(MORPH_MILLIS, easing = FastOutSlowInEasing) }, "arrival") { if (it == EnterExitState.Visible) 1f else 0f }
}
