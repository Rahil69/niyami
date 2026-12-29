package me.yazak.niyami

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import java.time.LocalDate
import me.yazak.niyami.support.BeaconButton
import me.yazak.niyami.support.NiyamiTheme

@Composable
private fun Field(p: Passenger, key: String, label: String, valid: Boolean = p.valid(key)) {
    val invalid = p[key].isNotEmpty() && !valid
    val hint =
        when (key) {
            "FIRST_NAME",
            "LAST_NAME" -> "Use Latin letters."
            "NUMBER" -> "At least 4 letters or digits."
            "email" -> "Enter a valid email address."
            "mobile" -> "Enter a valid mobile number."
            "dial" -> "Use 1 to 4 digits."
            else -> "2-letter country code, e.g. MV."
        }
    val keyboard =
        when (key) {
            "email" -> KeyboardType.Email
            "mobile" -> KeyboardType.Phone
            "dial" -> KeyboardType.Number
            else -> KeyboardType.Text
        }
    OutlinedTextField(
        p[key],
        {
            p.fields[key] =
                when (key) {
                    "NATIONALITY",
                    "ISSUING_COUNTRY" -> it.uppercase().take(2)
                    "mobile",
                    "dial" -> it.filter(Char::isDigit)
                    else -> it
                }
        },
        Modifier.fillMaxWidth(),
        singleLine = true,
        label = { Text(label) },
        keyboardOptions =
            KeyboardOptions(
                keyboardType = keyboard,
                autoCorrectEnabled = false,
                capitalization =
                    when (key) {
                        "NUMBER",
                        "NATIONALITY",
                        "ISSUING_COUNTRY" -> KeyboardCapitalization.Characters
                        "FIRST_NAME",
                        "LAST_NAME" -> KeyboardCapitalization.Words
                        else -> KeyboardCapitalization.None
                    },
            ),
        isError = invalid,
        supportingText =
            if (invalid) {
                { Text(hint) }
            } else null,
    )
}

@Composable
private fun Choice(p: Passenger, key: String, label: String, values: Map<String, String>) {
    var open by remember { mutableStateOf(false) }
    Line {
        Text(label)
        Box {
            TextButton({ open = true }) { Text("${values[p[key]]}  ⌄") }
            DropdownMenu(open, { open = false }) {
                values.forEach { (code, name) ->
                    DropdownMenuItem(
                        { Text(name) },
                        {
                            p.fields[key] = code
                            open = false
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun Form(p: Passenger, editingProfile: Boolean = false) {
    Choice(p, "TITLE", "Title", listOf("MR", "MRS", "MS", "MSTR", "MISS").associateWith { it })
    Field(p, "FIRST_NAME", "First name")
    Field(p, "LAST_NAME", "Last name")
    Field(p, "NATIONALITY", "Nationality (ISO-2)")
    if (editingProfile || p.type != "ADT")
        DateButton("Date of birth", LocalDate.parse(p["DATE_OF_BIRTH"]), max = LocalDate.now()) {
            p.fields["DATE_OF_BIRTH"] = it.toString()
        }
    Choice(p, "GENDER", "Gender", mapOf("M" to "Male", "F" to "Female"))
    Choice(p, "TYPE", "Document", mapOf("P" to "Passport", "I" to "ID card"))
    Field(p, "NUMBER", "Document number")
    Field(p, "ISSUING_COUNTRY", "Issuing country (ISO-2)")
    DateButton("Expiry", LocalDate.parse(p["EXPIRY_DATE"]), LocalDate.now()) {
        p.fields["EXPIRY_DATE"] = it.toString()
    }
}

private fun Passenger.emailValid() =
    android.util.Patterns.EMAIL_ADDRESS.matcher(this["email"].trim()).matches()

private fun Passenger.contactValid() =
    emailValid() && this["dial"].length in 1..4 && this["mobile"].length in 5..15

@Composable
private fun Contact(p: Passenger) {
    Panel {
        Title("Contact", 18)
        Field(p, "email", "Email", p.emailValid())
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.width(90.dp)) { Field(p, "dial", "Code", p["dial"].length in 1..4) }
            Box(Modifier.weight(1f)) { Field(p, "mobile", "Mobile", p["mobile"].length in 5..15) }
        }
    }
}

@Composable
private fun SavedMenu(b: Booking, p: Passenger) {
    var open by remember { mutableStateOf(false) }
    Box {
        TextButton({ open = true }) { Text("Saved  ⌄") }
        DropdownMenu(open, { open = false }) {
            b.store.people.forEach { saved ->
                DropdownMenuItem(
                    { Text(saved.name) },
                    {
                        p.applySaved(saved, b.contact)
                        open = false
                    },
                )
            }
            DropdownMenuItem(
                { Text("Save these details") },
                {
                    open = false
                    b.runStep("Saving…") { b.save(p) }
                },
                enabled = p.canSave,
            )
            DropdownMenuItem(
                { Text("Manage saved…") },
                {
                    open = false
                    b.previous = Screen.Details
                    b.screen = Screen.Saved
                },
            )
        }
    }
}

@Composable
fun PassengerScreens(b: Booking) {
    when (b.screen) {
        Screen.Saved -> {
            if (b.store.people.isEmpty())
                Text(
                    "Save a traveller’s details from the passenger form, or add one here, to reuse them next time."
                )
            b.store.people.forEach { p ->
                Panel {
                    Line {
                        Column(
                            Modifier.weight(1f).clickable {
                                b.draft = Passenger(p.id).apply { fields.putAll(p.fields) }
                                b.screen = Screen.Edit
                            }
                        ) {
                            Title(p.name, 17)
                            Text("${p["NATIONALITY"]} · doc ${p["NUMBER"]}", color = Dim)
                        }
                        IconButton({ b.runStep("Removing…") { b.store.update(p, true) } }) {
                            Icon(Icons.Default.Delete, "Delete")
                        }
                    }
                }
            }
            Action("Add passenger") {
                b.draft = Passenger()
                b.screen = Screen.Edit
            }
        }
        Screen.Edit -> {
            Panel { Form(b.draft, editingProfile = true) }
            Contact(b.draft)
        }
        Screen.Details -> {
            b.people.forEach { person ->
                Panel {
                    Line {
                        Title(person.label, 18)
                        SavedMenu(b, person)
                    }
                    Form(person)
                }
            }
            Contact(b.contact)
        }
        Screen.Payment -> CardScreen(b)
        Screen.Review -> Review(b)
        Screen.Confirmed -> {
            Column(
                Modifier.fillMaxWidth().padding(top = 56.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                Icon(Icons.Default.CheckCircle, null, Modifier.size(80.dp), Accent)
                Title(if (b.ticketConfirmed) "You're booked" else "Payment received")
                if (b.reference.isNotBlank()) {
                    Row(
                        Modifier.background(Paper, CircleShape).padding(16.dp, 10.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Text("Reference", color = Dim)
                        Title(b.reference, 15)
                    }
                }
                Text(
                    if (b.ticketConfirmed) "Your e-ticket is on its way to ${b.contact["email"]}."
                    else
                        "The bank confirmed payment. Check your email or contact Maldivian for your ticket before booking again.",
                    textAlign = TextAlign.Center,
                    color = Dim,
                )
            }
        }
        else -> Unit
    }
}

@Composable
private fun Review(b: Booking) {
    Title("Review your trip")
    Panel {
        Row(
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(
                Icons.Default.Flight,
                null,
                Modifier.size(34.dp).background(Wash, CircleShape).padding(8.dp).rotate(90f),
                Accent,
            )
            Title("Maldivian", 16)
        }
        Line {
            Column(Modifier.weight(1f)) {
                Title(b.from, 24)
                Text(b.airports[b.from].orEmpty(), color = Dim, fontSize = 13.sp, maxLines = 1)
            }
            Icon(Icons.Default.Flight, null, Modifier.rotate(90f), Dim)
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.End) {
                Title(b.to, 24)
                Text(b.airports[b.to].orEmpty(), color = Dim, fontSize = 13.sp, maxLines = 1)
            }
        }
        HorizontalDivider()
        Line {
            Text("Total", color = Dim)
            Text(
                b.selected.price,
                Modifier.background(Ink, CircleShape).padding(14.dp, 8.dp),
                color = Paper,
                fontSize = 17.sp,
                fontWeight = FontWeight.Bold,
            )
        }
        if (b.reference.isNotBlank())
            Line {
                Text("Reference", color = Dim, fontSize = 13.sp)
                Text(
                    b.reference,
                    fontFamily = FontFamily.Monospace,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                )
            }
    }
    Panel {
        Title("Passengers", 18)
        b.people.forEach {
            Line {
                Text("${it["TITLE"]} ${it.name}")
                Text(it.label, color = Dim)
            }
        }
    }
    Panel {
        Line {
            Text("Remember my details", Modifier.weight(1f))
            Switch(b.rememberMe, { b.rememberMe = it })
        }
        Line {
            Text("I accept the Terms & Conditions", Modifier.weight(1f))
            Switch(b.accepted, { b.accepted = it })
        }
    }
    Text(
        "Next you pay by card, here in Niyami. Continuing holds the seats, which can't be undone.",
        Modifier.background(Wash, Round).padding(14.dp),
        Accent,
    )
}

@Composable
fun BookingFooter(b: Booking) {
    var confirm by remember { mutableStateOf(false) }
    if (
        b.screen !in
            setOf(Screen.Edit, Screen.Details, Screen.Review, Screen.Payment, Screen.Confirmed)
    )
        return
    Box(Modifier.fillMaxWidth().background(Paper.copy(alpha = .95f)).padding(20.dp, 12.dp)) {
        when (b.screen) {
            Screen.Edit ->
                Action("Save", b.draft.canSave) {
                    b.runStep("Saving…") {
                        b.store.update(b.draft)
                        b.screen = Screen.Saved
                    }
                }
            Screen.Details ->
                Action(
                    "Continue to review",
                    b.people.all { it.valid } && b.contact.contactValid(),
                ) {
                    b.submit()
                }
            Screen.Payment ->
                NiyamiTheme {
                    val paying = b.busy.isNotEmpty()
                    if (b.paymentSent && !paying) BeaconButton("Check payment", b::checkPayment)
                    else
                        BeaconButton(
                            "Pay ${b.bank?.total.orEmpty()}",
                            b::pay,
                            enabled = b.card.isValid,
                            busy = paying,
                            icon = Icons.Default.CreditCard,
                        )
                }
            Screen.Confirmed -> Action("Done") { b.back() }
            Screen.Review ->
                Action("Continue to payment", b.accepted && !b.committed) { confirm = true }
            else -> Unit
        }
    }
    if (confirm)
        AlertDialog(
            { confirm = false },
            title = { Text("Hold seats and continue?") },
            text = { Text("Maldivian holds your seats, and then you pay by card here in Niyami.") },
            confirmButton = {
                TextButton({
                    confirm = false
                    b.checkout()
                }) {
                    Text("Continue")
                }
            },
            dismissButton = { TextButton({ confirm = false }) { Text("Cancel") } },
        )
}
