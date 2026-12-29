package me.yazak.niyami.pay

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation

// Fields hold digits only. The spaces and the slash are drawn, never stored or sent.

private fun String.digits() = filter { it in '0'..'9' }

/** Up to the 19 digits a card number can have. */
fun cardNumberDigits(typed: String) = typed.digits().take(19)

fun cvvDigits(typed: String) = typed.digits().take(4)

/** MMYY, from what is typed, pasted or autofilled: 331, 3/31, 03/31, 03/2031. */
fun expiryDigits(typed: String): String {
    if ('/' in typed) {
        val month = typed.substringBefore('/').digits().take(2)
        val year = typed.substringAfter('/').digits()
        return if (month.isEmpty()) year.take(4) else month.padStart(2, '0') + year.takeLast(2)
    }
    val digits = typed.digits()
    return when {
        digits.isEmpty() -> ""
        // No month starts with 2 to 9.
        digits[0] > '1' -> "0$digits".take(4)
        digits.length == 6 -> digits.take(2) + digits.takeLast(2)
        else -> digits.take(4)
    }
}

/** 1234 5678 9012 3456, or 3782 822463 10005 for American Express. */
val CardNumberFormat = VisualTransformation { text ->
    val amex = text.startsWith("34") || text.startsWith("37")
    separated(text.text, ' ', if (amex) listOf(4, 10) else listOf(4, 8, 12, 16))
}

/** 03/31 */
val ExpiryFormat = VisualTransformation { separated(it.text, '/', listOf(2)) }

/** Shows [separator] before the digit at each of [breaks], once there is one. */
private fun separated(digits: String, separator: Char, breaks: List<Int>): TransformedText {
    val used = breaks.filter { it < digits.length }
    val shown = buildString {
        digits.forEachIndexed { index, digit ->
            if (index in used) append(separator)
            append(digit)
        }
    }
    return TransformedText(
        AnnotatedString(shown),
        object : OffsetMapping {
            override fun originalToTransformed(offset: Int) = offset + used.count { it < offset }
            override fun transformedToOriginal(offset: Int) =
                offset - used.withIndex().count { (index, at) -> at + index < offset }
        },
    )
}
