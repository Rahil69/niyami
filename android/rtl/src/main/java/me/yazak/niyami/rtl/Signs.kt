package me.yazak.niyami.rtl

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.text.TextStyle

/** Marks live data. A deeper [Theme.wave], so that small text in it can be read on white. */
val liveColor = Color(0xFF1F7A68)

/** Digits of the same width, so that times line up. */
fun TextStyle.tabular() = copy(fontFeatureSettings = "tnum")

fun parseColor(hex: String) = Color(0xFF000000 or hex.removePrefix("#").toLong(16))

/**
 * Colours for a sign that are always readable (4.5:1). Transport signs use white on
 * strong colours, so those are darkened by the little it takes. Pale ones get black.
 */
fun signColors(hex: String): Pair<Color, Color> {
    var color = parseColor(hex)
    fun whiteContrast() = 1.05f / (color.luminance() + 0.05f)
    if (whiteContrast() < 3.2f) return color to Color.Black
    while (whiteContrast() < 4.6f) {
        color = Color(color.red * 0.98f, color.green * 0.98f, color.blue * 0.98f)
    }
    return color to Color.White
}
