package me.yazak.niyami.rtl.data

import android.content.Context
import androidx.core.content.edit
import me.yazak.niyami.rtl.domain.Choices
import me.yazak.niyami.rtl.domain.LngLat

/** Kept in the phone's own preferences. */
class PhoneChoices(context: Context) : Choices {
    private val kept = context.getSharedPreferences("rtl", Context.MODE_PRIVATE)

    override var place: LngLat?
        get() = kept.getString("place", null)?.split(" ")?.mapNotNull { it.toDoubleOrNull() }
            ?.takeIf { it.size == 2 }?.let { (lng, lat) -> LngLat(lng, lat) }
        set(value) = kept.edit { if (value == null) remove("place") else putString("place", "${value.lng} ${value.lat}") }

    override var saved: List<String>
        get() = kept.getString("saved", null)?.split("\n")?.filter { it.isNotEmpty() }.orEmpty()
        set(value) = kept.edit { putString("saved", value.joinToString("\n")) }

    override var email: String
        get() = kept.getString("email", null).orEmpty()
        set(value) = kept.edit { putString("email", value) }
}
