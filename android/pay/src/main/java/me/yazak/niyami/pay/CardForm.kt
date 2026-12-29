package me.yazak.niyami.pay

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import me.yazak.niyami.support.FormSection
import me.yazak.niyami.support.RowDivider
import me.yazak.niyami.support.TextRow

/** Card entry for the bank. The details stay in memory and are encrypted before they leave. */
@Composable
fun CardFields(payment: CardPayment, enabled: Boolean = true) = FormSection(
    "Card",
    footer = "Your card details are encrypted on this device and sent straight to Bank of Maldives. Nothing is stored.",
) {
    TextRow(
        "Card number", payment.number, { payment.number = it },
        keyboard = KeyboardType.Number, autofill = ContentType.CreditCardNumber, enabled = enabled,
        format = CardNumberFormat,
    )
    RowDivider()
    Row(Modifier.fillMaxWidth()) {
        TextRow(
            "MM/YY", payment.expiry, { payment.expiry = it }, Modifier.weight(1f),
            keyboard = KeyboardType.Number, autofill = ContentType.CreditCardExpirationDate, enabled = enabled,
            format = ExpiryFormat,
        )
        TextRow(
            "CVV", payment.cvv, { payment.cvv = it }, Modifier.weight(1f),
            keyboard = KeyboardType.NumberPassword, autofill = ContentType.CreditCardSecurityCode, enabled = enabled,
            format = PasswordVisualTransformation(),
        )
    }
    RowDivider()
    TextRow(
        "Name on card", payment.name, { payment.name = it },
        capitalization = KeyboardCapitalization.Characters, autofill = ContentType.PersonFullName, enabled = enabled,
    )
}

/** The bank's own check, asked natively: where to send the code, and the code. */
@Composable
fun BankQuestions(payment: CardPayment) {
    payment.channels?.let { channels ->
        BankChannelSheet(channels.map { it.value to it.label }, payment::submitChannel) { payment.submitChannel(null) }
    }
    if (payment.askingCode) {
        BankCodeSheet(
            payment.code, { payment.code = it }, payment.codeRejected, payment.codeHint,
            onSubmit = { payment.submitCode(payment.code) },
            onCancel = { payment.submitCode(null) },
        )
    }
}
