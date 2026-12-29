package me.yazak.niyami.rtl.data

import android.annotation.SuppressLint
import android.content.Context
import android.location.LocationManager
import android.os.Build
import androidx.core.location.LocationListenerCompat
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.callbackFlow
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.Locations
import me.yazak.niyami.rtl.domain.Reading

/** Android's own location service, without Google Play services. */
class PhoneLocations(private val context: Context) : Locations {
    @SuppressLint("MissingPermission") // Only called once it is allowed.
    override fun readings() = callbackFlow {
        val manager = context.getSystemService(LocationManager::class.java)
        val listener = LocationListenerCompat {
            trySend(Reading(LngLat(it.longitude, it.latitude), it.accuracy.takeIf { _ -> it.hasAccuracy() }, it.elapsedRealtimeNanos))
        }
        // Best source first.
        val wanted = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) add(LocationManager.FUSED_PROVIDER)
            add(LocationManager.GPS_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER)
        }
        for (provider in wanted.filter { it in manager.allProviders }) {
            try {
                manager.requestLocationUpdates(provider, 1_000, 0f, listener, context.mainLooper)
            } catch (_: SecurityException) {
                // GPS needs the precise permission, which the visitor can refuse on its own.
            }
        }
        awaitClose { manager.removeUpdates(listener) }
    }
}
