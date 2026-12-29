package me.yazak.niyami.rtl

import android.os.SystemClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import me.yazak.niyami.rtl.domain.TransportError

/** How soon to try again after a failure, so that the app recovers on its own. */
private const val FIRST_RETRY = 1_000L
private const val LATER_RETRY = 8_000L

/** Something loaded from RTL, or on its way. */
@Stable
class Loaded<T> {
    var data by mutableStateOf<T?>(null)
        internal set

    /** What went wrong the last time. There can still be older data. */
    var error by mutableStateOf<TransportError?>(null)
        internal set
    internal var attempt by mutableIntStateOf(0)

    fun retry() {
        error = null
        attempt++
    }
}

/**
 * Loads something while the app is on screen, again [every] so many milliseconds. A null
 * [key] loads nothing. Data that can't be refreshed is dropped after [keepFor].
 */
@Composable
fun <T> rememberLoaded(
    key: String?,
    every: Long? = null,
    keepFor: Long = Long.MAX_VALUE,
    load: suspend () -> T,
): Loaded<T> {
    val loaded = remember(key) { Loaded<T>() }
    val latest by rememberUpdatedState(load)
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(loaded, loaded.attempt, lifecycle) {
        if (key == null) return@LaunchedEffect
        var updated = SystemClock.elapsedRealtime()
        var failures = 0
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                val began = SystemClock.elapsedRealtime()
                try {
                    loaded.data = latest()
                    loaded.error = null
                    updated = SystemClock.elapsedRealtime()
                    failures = 0
                } catch (error: TransportError) {
                    failures++
                    // One failed refresh is not worth clearing the screen for.
                    if (SystemClock.elapsedRealtime() - updated >= keepFor) loaded.data = null
                    // Connections often drop for a moment, so try twice before showing a problem.
                    if (loaded.data == null && failures > 1) loaded.error = error
                }
                val wait = when {
                    failures == 1 -> FIRST_RETRY
                    failures > 1 -> LATER_RETRY
                    every == null -> break
                    else -> every
                }
                delay(minOf(wait, every ?: wait) - (SystemClock.elapsedRealtime() - began))
            }
        }
    }
    return loaded
}
