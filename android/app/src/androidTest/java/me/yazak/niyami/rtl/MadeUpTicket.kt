package me.yazak.niyami.rtl

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

/** A document laid out as RTL's ticket, for two people. Its codes are only a pattern, and scan as nothing. */
fun madeUpTicket(context: Context): ByteArray {
    PDFBoxResourceLoader.init(context)
    val day = DateTimeFormatter.ofPattern("MMM dd yyyy", Locale.ENGLISH)
    return PDDocument().use { document ->
        for (number in listOf("991229000001", "991229000002")) {
            val page = PDPage().also(document::addPage)
            val code = Bitmap.createBitmap(200, 200, Bitmap.Config.ARGB_8888).apply {
                for (x in 0 until 200) for (y in 0 until 200) {
                    setPixel(x, y, if ((x / 8 * 7 + y / 8 * 13 + (x / 8) * (y / 8)) % 5 < 2) Color.BLACK else Color.WHITE)
                }
            }
            PDPageContentStream(document, page).use { out ->
                out.drawImage(LosslessFactory.createFromImage(document, code), 110f, 660f, 90f, 90f)
                fun write(x: Float, y: Float, text: String) {
                    out.beginText()
                    out.setFont(PDType1Font.HELVETICA, 11f)
                    out.newLineAtOffset(x, y)
                    out.showText(text)
                    out.endText()
                }
                write(330f, 740f, "MVR 10.00")
                write(120f, 640f, number)
                write(110f, 610f, "Ticket Type"); write(330f, 610f, "Single Journey")
                write(110f, 585f, "Trip Count"); write(330f, 585f, "1")
                write(110f, 560f, "Validity"); write(330f, 560f, "From"); write(440f, 560f, "To")
                write(330f, 535f, day.format(LocalDate.now())); write(440f, 535f, day.format(LocalDate.now().plusDays(7)))
                write(330f, 523f, "00:00:00"); write(440f, 523f, "00:00:00")
                write(110f, 498f, "Valid On:"); write(330f, 498f, "R15, R2")
                write(110f, 450f, "* This ticket is made up")
                write(450f, 20f, "0000000000AB")
            }
        }
        ByteArrayOutputStream().also(document::save).toByteArray()
    }
}
