package me.yazak.niyami.rtl

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import androidx.compose.ui.graphics.toArgb
import androidx.core.graphics.createBitmap
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

// A small bus in three dimensions, drawn once for each way it faces. The map only moves finished
// pictures around, so that many buses cost next to nothing.

private const val SIDE = 48f

/** Degrees between two pictures. What is left over is made up by turning the picture. */
private const val STEP = 10

/** How far above the horizon it is looked down on from. */
private const val PITCH = 40 * PI / 180

/** How much of the world a picture shows, where a bus is 2.7 long. */
private const val WORLD = 3.2f

/** Towards the sun. */
private val SUN = doubleArrayOf(-.305, .84, .446)

private const val GLASS = 0xFF212B40.toInt()
private const val WHITE = 0xFFF7F7F7.toInt()
private const val GREY = 0xFFD6D6D6.toInt()
private const val TYRE = 0xFF1F1F1F.toInt()
private const val LAMP = 0xFFFFF2B3.toInt()
private const val REAR = 0xFFE62626.toInt()

/** Which picture shows a heading, and how much further to turn it. */
internal fun busView(course: Double): Pair<Int, Double> {
    val nearest = (course / STEP).roundToInt()
    return nearest.mod(360 / STEP) to course - nearest * STEP
}

/** The bus in the colour of its route, facing the way of a [busView]. */
internal fun busPicture(context: Context, color: String, view: Int): Bitmap {
    val pixels = (SIDE * context.resources.displayMetrics.density).toInt()
    val heading = view * STEP * PI / 180
    return createBitmap(pixels, pixels).also { bitmap ->
        val canvas = Canvas(bitmap)
        canvas.scale(pixels / WORLD, pixels / WORLD)
        canvas.translate(WORLD / 2, WORLD / 2)
        // From above at an angle north looks closer, so it is turned a touch further to still line up with its street.
        BusDrawing(canvas, atan2(sin(heading) * sin(PITCH), cos(heading))).draw(parseColor(color).toArgb())
    }
}

private class BusDrawing(private val canvas: Canvas, yaw: Double) {
    private val turnSin = sin(yaw)
    private val turnCos = cos(yaw)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        strokeJoin = Paint.Join.ROUND
        strokeWidth = .06f
        style = Paint.Style.FILL_AND_STROKE
    }

    // Forward is -z, up is y, and the viewer is at +z.
    private fun turned(x: Double, z: Double) = x * turnCos - z * turnSin to x * turnSin + z * turnCos

    private fun face(points: List<DoubleArray>, color: Int) {
        val path = Path()
        points.forEachIndexed { index, (x, y, z) ->
            val (right, near) = turned(x, z)
            val down = near * sin(PITCH) - (y - .5) * cos(PITCH)
            if (index == 0) path.moveTo(right.toFloat(), down.toFloat()) else path.lineTo(right.toFloat(), down.toFloat())
        }
        path.close()
        paint.color = color
        canvas.drawPath(path, paint)
    }

    private fun facesViewer(x: Double, z: Double) = turned(x, z).second > .001

    private fun lit(color: Int, x: Double, y: Double, z: Double): Int {
        val (right, near) = turned(x, z)
        val light = (.52 + .85 * (right * SUN[0] + y * SUN[1] + near * SUN[2]).coerceAtLeast(0.0)).coerceAtMost(1.0)
        fun part(shift: Int) = ((color shr shift and 0xFF) * light).toInt() shl shift
        return 0xFF shl 24 or part(16) or part(8) or part(0)
    }

    /** Only the sides that can be seen. Boxes are drawn from the ground up, so the upper ones hide the lower. */
    private fun box(wide: Double, high: Double, long: Double, color: Int, y: Double, x: Double = 0.0, z: Double = 0.0) {
        val left = x - wide / 2
        val right = x + wide / 2
        val front = z - long / 2
        val back = z + long / 2
        val low = y - high / 2
        val top = y + high / 2
        fun side(ax: Double, az: Double, bx: Double, bz: Double, nx: Double, nz: Double) {
            if (facesViewer(nx, nz)) face(
                listOf(doubleArrayOf(ax, low, az), doubleArrayOf(bx, low, bz), doubleArrayOf(bx, top, bz), doubleArrayOf(ax, top, az)),
                lit(color, nx, 0.0, nz),
            )
        }
        side(left, front, right, front, 0.0, -1.0)
        side(left, back, right, back, 0.0, 1.0)
        side(left, front, left, back, -1.0, 0.0)
        side(right, front, right, back, 1.0, 0.0)
        face(listOf(doubleArrayOf(left, top, front), doubleArrayOf(right, top, front), doubleArrayOf(right, top, back), doubleArrayOf(left, top, back)), lit(color, 0.0, 1.0, 0.0))
    }

    private fun wheel(side: Double, z: Double) {
        if (facesViewer(side, 0.0)) face(
            List(16) { at -> (at * PI / 8).let { doubleArrayOf(side * .57, .22 + .22 * sin(it), z + .22 * cos(it)) } },
            TYRE,
        )
    }

    fun draw(color: Int) {
        // Its shadow on the road.
        face(listOf(doubleArrayOf(-.7, .01, -1.45), doubleArrayOf(.7, .01, -1.45), doubleArrayOf(.7, .01, 1.45), doubleArrayOf(-.7, .01, 1.45)), 0x4D000000)
        box(1.08, .52, 2.7, color, y = .44)
        for (side in listOf(-1.0, 1.0)) for (z in listOf(-.82, .82)) wheel(side, z)
        for (x in listOf(-.36, .36)) {
            if (facesViewer(0.0, -1.0)) box(.22, .12, .06, LAMP, .42, x, -1.35)
            if (facesViewer(0.0, 1.0)) box(.20, .12, .06, REAR, .42, x, 1.35)
        }
        box(1.02, .40, 2.6, GLASS, y = .82)
        for (z in listOf(-.62, .0, .62)) for (side in listOf(-1.0, 1.0)) {
            if (facesViewer(side, 0.0)) face(
                listOf(doubleArrayOf(side * .53, .62, z - .035), doubleArrayOf(side * .53, .62, z + .035), doubleArrayOf(side * .53, 1.02, z + .035), doubleArrayOf(side * .53, 1.02, z - .035)),
                lit(color, side, 0.0, 0.0),
            )
        }
        box(1.08, .16, 2.7, color, y = 1.06)
        box(.90, .10, 2.46, WHITE, y = 1.11)
        box(.60, .12, .70, GREY, y = 1.2, z = .55)
    }
}
