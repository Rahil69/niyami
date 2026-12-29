package me.yazak.niyami.pay

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.input.VisualTransformation
import org.junit.Assert.*
import org.junit.Test

class CardFormatTest {
    private fun VisualTransformation.show(digits: String) = filter(AnnotatedString(digits)).text.text

    @Test fun groupsTheCardNumber() {
        assertEquals("1234", CardNumberFormat.show("1234"))
        assertEquals("1234 5", CardNumberFormat.show("12345"))
        assertEquals("1234 5678 9012 3456", CardNumberFormat.show("1234567890123456"))
        assertEquals("1234 5678 9012 3456 789", CardNumberFormat.show("1234567890123456789"))
        assertEquals("3782 822463 10005", CardNumberFormat.show("378282246310005"))
        assertEquals("1234567890123456", cardNumberDigits("1234 5678-9012 3456"))
    }

    @Test fun showsTheExpiryAsMonthAndYear() {
        assertEquals("03", ExpiryFormat.show("03"))
        assertEquals("03/3", ExpiryFormat.show("033"))
        assertEquals("03/31", ExpiryFormat.show("0331"))
        for (typed in listOf("0331", "331", "3/31", "03/31", "03 / 31", "03/2031", "032031")) {
            assertEquals(typed, "0331", expiryDigits(typed))
        }
        assertEquals("03", expiryDigits("3"))
        assertEquals("1", expiryDigits("1"))
        assertEquals("01", expiryDigits("1/"))
        assertEquals("1231", expiryDigits("12319"))
        assertEquals("", expiryDigits(""))
    }

    @Test fun theCursorStaysWithItsDigit() {
        for ((format, digits) in listOf(
            CardNumberFormat to "1234567890123456789", CardNumberFormat to "378282246310005", ExpiryFormat to "0331",
        )) for (length in 0..digits.length) {
            val shown = format.filter(AnnotatedString(digits.take(length)))
            for (at in 0..length) {
                val moved = shown.offsetMapping.originalToTransformed(at)
                assertTrue(moved in 0..shown.text.length)
                assertEquals(at, shown.offsetMapping.transformedToOriginal(moved))
            }
            for (at in 0..shown.text.length) assertTrue(shown.offsetMapping.transformedToOriginal(at) in 0..length)
        }
    }

    @Test fun theCardKeepsDigitsOnly() {
        val card = CardPayment().apply { number = "4111 1111 1111 1111"; expiry = "03/31"; cvv = "123"; name = "A B" }
        assertEquals("4111111111111111", card.number)
        assertEquals("0331", card.expiry)
        assertEquals("03" to "31", card.card()!!.let { it.expiryMonth to it.expiryYear })
    }
}
