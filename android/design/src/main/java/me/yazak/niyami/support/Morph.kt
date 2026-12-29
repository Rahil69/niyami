@file:OptIn(ExperimentalSharedTransitionApi::class)

package me.yazak.niyami.support

import androidx.compose.animation.AnimatedVisibilityScope
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.SharedTransitionScope
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.ui.Modifier

/** How long one service takes to turn into another. */
const val MORPH_MILLIS = 480

/** The page that is coming or going, whose [morph] parts have twins on the other page. */
class Morph(internal val shared: SharedTransitionScope, val visibility: AnimatedVisibilityScope)

private val LocalShared = compositionLocalOf<SharedTransitionScope?> { null }

/** Null where nothing turns into anything, such as on every page but the searches. */
val LocalMorph = compositionLocalOf<Morph?> { null }

/** Around all services, so that parts can travel between them. */
@Composable
fun MorphRoot(content: @Composable () -> Unit) = SharedTransitionLayout(Modifier.fillMaxSize()) {
    CompositionLocalProvider(LocalShared provides this, content = content)
}

/** Lets what is inside travel when this page comes or goes. */
@Composable
fun AnimatedVisibilityScope.MorphPage(enabled: Boolean = true, content: @Composable () -> Unit) {
    val shared = LocalShared.current
    CompositionLocalProvider(LocalMorph provides if (enabled && shared != null) Morph(shared, this) else null, content = content)
}

/** Travels to and from the part with the same [key] on the other page. */
@Composable
fun Modifier.morph(key: String): Modifier {
    val morph = LocalMorph.current ?: return this
    return with(morph.shared) {
        this@morph.sharedBounds(
            rememberSharedContentState(key),
            morph.visibility,
            boundsTransform = { _, _ -> tween(MORPH_MILLIS, easing = FastOutSlowInEasing) },
        )
    }
}
