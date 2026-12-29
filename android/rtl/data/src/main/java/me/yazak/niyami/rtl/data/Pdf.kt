package me.yazak.niyami.rtl.data

import android.content.Context
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.text.TextPosition
import java.io.StringWriter
import kotlin.math.abs

/** The text on each page of a PDF, and where it is. */
fun interface PdfReader {
    fun read(bytes: ByteArray): List<List<PageText>>
}

class PdfBoxReader(private val context: Context) : PdfReader {
    override fun read(bytes: ByteArray): List<List<PageText>> {
        PDFBoxResourceLoader.init(context)
        return PDDocument.load(bytes).use { document ->
            (1..document.numberOfPages).map { page ->
                Collector().apply {
                    startPage = page
                    endPage = page
                    writeText(document, StringWriter())
                }.texts()
            }
        }
    }
}

/** Joins letters into the pieces they were written in, by where each one follows the last. */
private class Collector : PDFTextStripper() {
    private class Piece(val x: Double, val y: Double) {
        val text = StringBuilder()
        var end = x
    }

    private val pieces = mutableListOf<Piece>()

    override fun processTextPosition(letter: TextPosition) {
        val x = letter.textMatrix.translateX.toDouble()
        val y = letter.textMatrix.translateY.toDouble()
        val last = pieces.lastOrNull()
        val follows = last != null && abs(y - last.y) < 1 && x > last.end - 2 && x < last.end + letter.fontSizeInPt
        val piece = if (follows) last else Piece(x, y).also { pieces += it }
        piece.text.append(letter.unicode)
        piece.end = x + letter.widthDirAdj
    }

    fun texts() = pieces.map { PageText(it.x, it.y, it.text.toString()) }
}
