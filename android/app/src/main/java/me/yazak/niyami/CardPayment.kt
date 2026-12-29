package me.yazak.niyami

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.*
import me.yazak.niyami.pay.BankChannelSheet
import me.yazak.niyami.pay.BankCodeSheet
import me.yazak.niyami.pay.CardNumberFormat
import me.yazak.niyami.pay.ExpiryFormat
import me.yazak.niyami.pay.cardNumberDigits
import me.yazak.niyami.pay.cvvDigits
import me.yazak.niyami.pay.expiryDigits

// A new draft is created for every payment screen. Never save it to a Bundle.
class CardDraft {
    var number by mutableStateOf("")
    var name by mutableStateOf("")
    var expiry by mutableStateOf("")
    var cvv by mutableStateOf("")
    val valid
        get() =
            number.length in 12..19 &&
                name.isNotBlank() &&
                cvv.length in 3..4 &&
                expiry.length == 4 &&
                expiry.take(2).toIntOrNull() in 1..12

    fun submit(b: Booking) {
        if (!valid) return
        b.pay(number, expiry, cvv, name.trim())
        number = ""
        name = ""
        expiry = ""
        cvv = ""
    }
}

@Composable
fun CardPayment(b: Booking, draft: CardDraft) {
    val bank = b.bank ?: return
    with(draft) {
        val numeric = KeyboardOptions(keyboardType = KeyboardType.NumberPassword)
        Panel {
            Line {
                Text("Pay to")
                Text(bank.merchant)
            }
            Line {
                Text("Amount")
                Title(bank.total, 18)
            }
        }
        if (b.paymentSent) {
            Text("Check the status of this payment before booking again.")
            return
        }
        Panel {
            Title("Card", 18)
            OutlinedTextField(
                number,
                { number = cardNumberDigits(it) },
                Modifier.fillMaxWidth(),
                label = { Text("Card number") },
                visualTransformation = CardNumberFormat,
                keyboardOptions = numeric,
                singleLine = true,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    expiry,
                    { expiry = expiryDigits(it) },
                    Modifier.weight(1f),
                    label = { Text("MM/YY") },
                    visualTransformation = ExpiryFormat,
                    keyboardOptions = numeric,
                    singleLine = true,
                )
                OutlinedTextField(
                    cvv,
                    { cvv = cvvDigits(it) },
                    Modifier.weight(1f),
                    label = { Text("CVV") },
                    keyboardOptions = numeric,
                    visualTransformation = PasswordVisualTransformation(),
                    singleLine = true,
                )
            }
            OutlinedTextField(
                name,
                { name = it },
                Modifier.fillMaxWidth(),
                label = { Text("Name on card") },
                singleLine = true,
            )
            Text(
                "Your card number and security code are encrypted on this device and sent to Bank of Maldives. Card details aren’t saved.",
                color = Dim,
                fontSize = 13.sp,
            )
        }
    }
}

@Composable
fun BankPrompt(prompt: Booking.Challenge) {
    var code by remember(prompt) { mutableStateOf("") }
    val otp = prompt.choices.isEmpty()
    fun cancel() {
        prompt.answer.completeExceptionally(PaymentDeclined("Verification cancelled."))
    }
    if (!otp)
        BankChannelSheet(
            prompt.choices.map { value ->
                value to
                    when (value.lowercase()) {
                        "mobile",
                        "sms" -> "Text message (SMS)"
                        "email" -> "Email"
                        "token",
                        "authenticator" -> "Authenticator app"
                        else -> value
                    }
            },
            { prompt.answer.complete(it) },
            ::cancel,
        )
    else
        BankCodeSheet(
            code,
            { code = it },
            prompt.retry,
            hint = null,
            onSubmit = {
                prompt.answer.complete(code)
                code = ""
            },
            onCancel = ::cancel,
        )
}
