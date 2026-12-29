package me.yazak.niyami.rtl.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import java.io.ByteArrayOutputStream
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Base64
import java.util.Locale
import kotlin.math.abs
import me.yazak.niyami.rtl.domain.Pass

/** A page of RTL's ticket: its words, and its QR codes as PNGs. */
class TicketPage(val texts: List<PageText>, val codes: List<ByteArray>)

fun interface TicketReader {
    fun read(pdf: ByteArray): List<TicketPage>
}

class PdfTicketReader(private val context: Context) : TicketReader {
    override fun read(pdf: ByteArray): List<TicketPage> {
        PDFBoxResourceLoader.init(context)
        val texts = PdfBoxReader(context).read(pdf)
        return PDDocument.load(pdf).use { document ->
            texts.mapIndexed { index, words -> TicketPage(words, codes(document.getPage(index).resources)) }
        }
    }

    private fun codes(resources: PDResources?): List<ByteArray> = resources?.xObjectNames?.flatMap { name ->
        when (val item = resources.getXObject(name)) {
            is PDFormXObject -> codes(item.resources)
            is PDImageXObject -> if (item.width == item.height && item.width >= 21) listOfNotNull(png(item.image)) else emptyList()
            else -> emptyList()
        }
    }.orEmpty()

    /** Null for a picture that isn't only black and white, such as a logo. */
    private fun png(image: Bitmap): ByteArray? {
        val pixels = IntArray(image.width * image.height)
        image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        val dark = pixels.count { Color.red(it) < 40 && Color.green(it) < 40 && Color.blue(it) < 40 }
        val light = pixels.count { Color.red(it) > 215 && Color.green(it) > 215 && Color.blue(it) > 215 }
        if (dark + light < pixels.size * 0.98 || dark < pixels.size * 0.2 || light < pixels.size * 0.2) return null
        return ByteArrayOutputStream().also { image.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }
}

private val NUMBER = Regex("""\d{10,14}""")
private val DAY = Regex("""[A-Z][a-z]{2} \d{2} \d{4}""")
private val TIME = Regex("""\d{2}:\d{2}:\d{2}""")
private val WRITTEN = DateTimeFormatter.ofPattern("MMM dd yyyy HH:mm:ss", Locale.ENGLISH)

/** The codes on RTL's ticket. What can't be found beside one is left out, never guessed. */
internal fun passesOf(pages: List<TicketPage>): List<Pass> = pages.flatMap { page ->
    val words = page.texts.map { it.copy(text = it.text.trim()) }.filter { it.text.isNotEmpty() }
    // On paper, up is more.
    val downwards = words.sortedByDescending { it.y }
    val numbers = downwards.filter { NUMBER.matches(it.text) }.map { it.text }
    fun beside(label: String): String? {
        val found = words.find { it.text.startsWith(label, ignoreCase = true) } ?: return null
        return words.filter { it.x > found.x && abs(it.y - found.y) < 3 }.minByOrNull { it.x }?.text
    }
    val times = words.filter { DAY.matches(it.text) }.sortedBy { it.x }.mapNotNull { day ->
        val time = words.filter { TIME.matches(it.text) && abs(it.x - day.x) < 3 && it.y < day.y }.maxByOrNull { it.y }
        runCatching {
            LocalDateTime.parse("${day.text} ${time?.text}", WRITTEN).atZone(ZoneId.of("Indian/Maldives")).toInstant().toEpochMilli()
        }.getOrNull()
    }.takeIf { it.size == 2 }
    page.codes.mapIndexed { index, code ->
        Pass(
            // With more codes than numbers, it isn't known which belongs to which.
            number = numbers.getOrNull(index).takeIf { numbers.size == page.codes.size },
            code = Base64.getEncoder().encodeToString(code),
            type = beside("Ticket Type"),
            trips = beside("Trip Count"),
            from = times?.first(),
            until = times?.last(),
            routes = beside("Valid On")?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty(),
            price = words.find { it.text.startsWith("MVR ") }?.text,
            terms = downwards.filter { it.text.startsWith("*") }.map { it.text.removePrefix("*").trim() },
        )
    }
}
