package me.yazak.niyami.support

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.Typography
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import me.yazak.niyami.design.R

/**
 * The single source of truth for Niyami's look: cool grey canvas, white cards,
 * one blue accent and bold sans headings. A new palette or typeface is a change to this file only.
 */
object Theme {
    /** Plus Jakarta Sans, one file with every weight in it. */
    val font = FontFamily(listOf(300, 400, 500, 600, 700, 800).map(::weighted))

    val paper = Color(0xFFEEF0F5)
    /** The foot of the background gradient. */
    val paperDeep = Color(0xFFE7E9EF)
    val surface = Color(0xFFFFFFFF)
    /** Subtle and disabled fills. */
    val surfaceHi = Color(0xFFF3F4F8)
    val line = Color(0xFFE3E6EC)

    val ink = Color(0xFF16161F)
    val inkDim = Color(0xFF868C98)
    val inkFaint = Color(0xFFB4B9C4)

    /** The one accent: main actions, active states, prices. */
    val accent = Color(0xFF4B57D6)
    val wash = Color(0xFFECEEFB)
    val mint = Color(0xFFDFF3EA)
    val wave = Color(0xFF0B7285)
    val error = Color(0xFFC62828)

    val gutter = 20.dp
    val cardRadius = 22.dp

    val display = heading(30, FontWeight.Bold)
    val body = TextStyle(fontSize = 16.sp, fontFamily = font)
    val caption = TextStyle(fontFamily = font, fontSize = 13.sp, fontWeight = FontWeight.Medium)

    fun heading(size: Int, weight: FontWeight = FontWeight.Bold) = sans(size, weight)

    fun sans(size: Int, weight: FontWeight) =
        TextStyle(fontFamily = font, fontSize = size.sp, lineHeight = (size * 1.2).sp, fontWeight = weight)
}

@OptIn(ExperimentalTextApi::class)
private fun weighted(weight: Int) =
    Font(R.font.plus_jakarta_sans, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)))

/** Material's sizes in Niyami's typeface. */
val NiyamiTypography = Typography().run {
    fun TextStyle.ours() = copy(fontFamily = Theme.font, letterSpacing = 0.sp)
    Typography(
        displayLarge.ours(), displayMedium.ours(), displaySmall.ours(),
        headlineLarge.ours(), headlineMedium.ours(), headlineSmall.ours(),
        titleLarge.ours(), titleMedium.ours(), titleSmall.ours(),
        bodyLarge.ours(), bodyMedium.ours(), bodySmall.ours(),
        labelLarge.ours(), labelMedium.ours(), labelSmall.ours(),
    )
}

/** Light only, like the brand. */
@Composable
fun NiyamiTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = Theme.accent,
            onPrimary = Color.White,
            primaryContainer = Theme.wash,
            onPrimaryContainer = Theme.ink,
            secondary = Theme.wave,
            secondaryContainer = Theme.wash,
            onSecondaryContainer = Theme.ink,
            background = Theme.paper,
            onBackground = Theme.ink,
            surface = Theme.surface,
            onSurface = Theme.ink,
            // Raised surfaces stay white instead of turning pink.
            surfaceTint = Theme.surface,
            surfaceVariant = Theme.surfaceHi,
            onSurfaceVariant = Theme.inkDim,
            surfaceContainerLow = Theme.surface,
            surfaceContainer = Theme.surface,
            surfaceContainerHigh = Theme.surface,
            surfaceContainerHighest = Theme.surfaceHi,
            outline = Theme.inkFaint,
            outlineVariant = Theme.line,
            error = Theme.error,
        ),
        typography = NiyamiTypography,
        content = content,
    )
}

fun Modifier.paperBackground(shape: Shape = RectangleShape) =
    background(Brush.verticalGradient(listOf(Theme.paper, Theme.paperDeep)), shape)

/** A small pill for tags and prices. */
@Composable
fun Chip(text: String, fill: Color, modifier: Modifier = Modifier) {
    Text(
        text,
        style = Theme.sans(13, FontWeight.SemiBold),
        color = Theme.ink,
        modifier = modifier.background(fill, CircleShape).padding(horizontal = 12.dp, vertical = 6.dp),
    )
}
