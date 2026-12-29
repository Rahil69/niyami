package me.yazak.niyami.rtl

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import androidx.compose.ui.graphics.toArgb
import androidx.core.graphics.PathParser
import androidx.core.graphics.createBitmap

/** The size of a vehicle's picture, on whose grid it is also drawn. */
const val VEHICLE_SIZE = 52f

private const val EDGE = 0xB3111111.toInt()

/** [size] by [size] dp, with the middle at zero and [grid] units across. */
private fun picture(context: Context, size: Float, grid: Float, draw: Canvas.(Paint) -> Unit): Bitmap {
    val pixels = (size * context.resources.displayMetrics.density).toInt()
    return createBitmap(pixels, pixels).also { bitmap ->
        Canvas(bitmap).apply {
            scale(pixels / grid, pixels / grid)
            translate(grid / 2, grid / 2)
            draw(Paint(Paint.ANTI_ALIAS_FLAG))
        }
    }
}

private fun Canvas.whiteWithEdge(paint: Paint, path: Path) {
    paint.color = -1
    paint.style = Paint.Style.FILL
    drawPath(path, paint)
    paint.color = EDGE
    paint.style = Paint.Style.STROKE
    paint.strokeWidth = 1.5f
    drawPath(path, paint)
    paint.style = Paint.Style.FILL
}

/** What lies under a vehicle whose direction is not known, or that has stopped. */
fun vehicleBase(context: Context) = picture(context, VEHICLE_SIZE, VEHICLE_SIZE) { paint ->
    whiteWithEdge(paint, Path().apply { addCircle(0f, 0f, 16f, Path.Direction.CW) })
}

/** The same with a point to the north. */
fun vehiclePointer(context: Context) = picture(context, VEHICLE_SIZE, VEHICLE_SIZE) { paint ->
    whiteWithEdge(paint, PathParser.createPathFromPathData("M0-25 11.9-10.7A16 16 0 1 1-11.9-10.7Z"))
}

/** The middle, in the route's colour, with the route's [number] or else an [icon]. */
fun vehicleFace(context: Context, color: String, number: String?, icon: Drawable?) =
    picture(context, VEHICLE_SIZE, VEHICLE_SIZE) { paint ->
        val (fill, ink) = signColors(color)
        paint.color = fill.toArgb()
        drawCircle(0f, 0f, 13.2f, paint)
        paint.color = ink.toArgb()
        if (number != null) {
            paint.typeface = Typeface.DEFAULT_BOLD
            paint.textAlign = Paint.Align.CENTER
            paint.textSize = when (number.length) {
                in 0..2 -> 13f
                3 -> 11f
                4 -> 9f
                else -> 7.5f
            }
            drawText(number, 0f, -(paint.ascent() + paint.descent()) / 2, paint)
        } else {
            icon?.mutate()?.run {
                setTint(ink.toArgb())
                setBounds(-9, -9, 9, 9)
                draw(this@picture)
            }
        }
    }

/** Marks a vehicle that is standing still. */
fun pauseSign(context: Context) = picture(context, VEHICLE_SIZE, VEHICLE_SIZE) { paint ->
    translate(14f, -15f)
    paint.color = -1
    drawCircle(0f, 0f, 8.5f, paint)
    paint.color = 0xFF111111.toInt()
    drawCircle(0f, 0f, 7f, paint)
    paint.color = -1
    paint.strokeWidth = 2.2f
    paint.strokeCap = Paint.Cap.ROUND
    drawLine(-2.3f, -3.2f, -2.3f, 3.2f, paint)
    drawLine(2.3f, -3.2f, 2.3f, 3.2f, paint)
}

/** A white drawing on a coloured disc. [data] is on a grid of 24 by 24. */
fun placeIcon(context: Context, color: String, data: String) = picture(context, 18f, 40f) { paint ->
    paint.color = -1
    drawCircle(0f, 0f, 20f, paint)
    paint.color = parseColor(color).toArgb()
    drawCircle(0f, 0f, 18f, paint)
    translate(-12f, -12f)
    paint.color = -1
    paint.style = Paint.Style.STROKE
    paint.strokeWidth = 2.4f
    paint.strokeCap = Paint.Cap.ROUND
    paint.strokeJoin = Paint.Join.ROUND
    drawPath(PathParser.createPathFromPathData(data), paint)
}
