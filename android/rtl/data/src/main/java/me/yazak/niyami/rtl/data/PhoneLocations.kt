package me.yazak.niyami.rtl.data

import android.annotation.SuppressLint
import android.content.Context
import android.location.LocationManager
import android.os.Build
import androidx.core.location.LocationListenerCompat
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.launch
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.Locations
import me.yazak.niyami.rtl.domain.Reading

/** In metres. */
private const val PRECISE = 20f

/** Android's own location service, without Google Play services. */
class PhoneLocations(private val context: Context) : Locations {
    @SuppressLint("MissingPermission") // Only called once it is allowed.
    override fun readings() = callbackFlow {
        val manager = context.getSystemService(LocationManager::class.java)
        var precise = false
        val listener = LocationListenerCompat {
            precise = precise || it.hasAccuracy() && it.accuracy <= PRECISE
            trySend(Reading(LngLat(it.longitude, it.latitude), it.accuracy.takeIf { _ -> it.hasAccuracy() }, it.elapsedRealtimeNanos))
        }
        // Best source first.
        val wanted = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) add(LocationManager.FUSED_PROVIDER)
            add(LocationManager.GPS_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER)
        }
        fun ask(millis: Long, metres: Float) {
            for (provider in wanted.filter { it in manager.allProviders }) {
                try {
                    // Asking again replaces what was asked before.
                    manager.requestLocationUpdates(provider, millis, metres, listener, context.mainLooper)
                } catch (_: SecurityException) {
                    // GPS needs the precise permission, which the visitor can refuse on its own.
                }
            }
        }
        // Often until the position is precise, and then only as they move, which saves the battery.
        ask(1_000, 0f)
        launch {
            while (!precise) delay(5_000)
            ask(5_000, 5f)
        }
        awaitClose { manager.removeUpdates(listener) }
    }
}
