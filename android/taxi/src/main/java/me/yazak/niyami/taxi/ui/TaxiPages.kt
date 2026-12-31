package me.yazak.niyami.taxi.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.Send
import androidx.compose.material.icons.outlined.DirectionsBus
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Map
import androidx.compose.material.icons.outlined.MyLocation
import androidx.compose.material.icons.outlined.Place
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import me.yazak.niyami.support.DialogAction
import me.yazak.niyami.support.HomeDialog
import me.yazak.niyami.support.HomeStyle
import me.yazak.niyami.support.HomeTheme
import me.yazak.niyami.support.NiyamiScreen
import me.yazak.niyami.support.Theme
import me.yazak.niyami.taxi.data.Account
import me.yazak.niyami.taxi.data.PastTrip
import me.yazak.niyami.taxi.data.TaxiPlace
import me.yazak.niyami.taxi.data.TaxiPoint
import me.yazak.niyami.taxi.logic.money
import me.yazak.niyami.taxi.logic.reasonText

private val Plain @Composable get() = ListItemDefaults.colors(containerColor = Color.Transparent)

/**
 * The taxi page that is open, on the whole screen. [here] is where the visitor is, when that is
 * known, and [find] looks for places that the app knows by itself.
 */
@Composable
fun TaxiPages(model: TaxiModel, here: TaxiPoint?, find: (String) -> List<TaxiPlace>) {
    val page = model.page ?: return
    BackHandler(onBack = model::back)
    HomeTheme { NiyamiScreen(
        when (page) {
            TaxiPage.SEARCH -> placeLabel(model.choosing, model.places.size)
            TaxiPage.ACCOUNT -> "Your taxi account"
            TaxiPage.TRIPS -> "Your trips"
            TaxiPage.CHAT -> model.trip?.driver?.name ?: "Driver"
        },
        model::back,
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            when (page) {
                TaxiPage.SEARCH -> Search(model, here, find)
                TaxiPage.ACCOUNT -> AccountPage(model)
                TaxiPage.TRIPS -> Trips(model)
                TaxiPage.CHAT -> Chat(model)
            }
        }
    } }
}

/** Asks who is travelling, as part of planning the trip. */
@Composable
internal fun Identify(model: TaxiModel) {
    var phone by rememberSaveable { mutableStateOf("") }
    var name by rememberSaveable { mutableStateOf("") }
    var email by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    val isCode = model.pending != null
    BackHandler(onBack = model::stopIdentifying)
    LaunchedEffect(isCode) { focus.requestFocus() }
    Row(Modifier.padding(start = 4.dp, end = 16.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(model::stopIdentifying) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, "Back") }
        Title(if (isCode) "Enter the code" else "Your number")
    }
    Column(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(10.dp)) {
        if (isCode) {
            Quiet("Sent by SMS to +960 $phone.")
            val send = { if (code.length in 4..6) model.confirm(code, name.trim(), phone) }
            OutlinedTextField(
                code,
                { text -> code = text.filter { it.isDigit() }.take(6) },
                Modifier.fillMaxWidth().focusRequester(focus).semantics { contentType = ContentType.SmsOtpCode },
                label = { Text("Code") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { send() }),
            )
            Problem(model.error, Modifier)
            MainButton("Continue", model.busy, code.length in 4..6) { send() }
            return@Column
        }
        val complete = phone.length == 7 && (!model.isNew || name.trim().length in 2..100 && (email.isBlank() || "@" in email))
        val next = {
            if (complete) {
                code = ""
                if (model.isNew) model.register(name.trim(), email.trim(), phone) else model.signIn(phone)
            }
        }
        OutlinedTextField(
            phone,
            { text ->
                phone = text.filter { it.isDigit() }.take(7)
                // Another number can have an account.
                if (model.isNew && model.error != null) model.askName(false)
            },
            Modifier.fillMaxWidth().focusRequester(focus).semantics { contentType = ContentType.PhoneNumberDevice },
            label = { Text("Mobile number") }, prefix = { Text("+960 ") }, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = if (model.isNew) ImeAction.Next else ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { next() }),
        )
        if (model.isNew) {
            OutlinedTextField(
                name, { name = it }, Modifier.fillMaxWidth().semantics { contentType = ContentType.PersonFullName },
                label = { Text("Name") }, singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Next),
            )
            OutlinedTextField(
                email, { email = it }, Modifier.fillMaxWidth().semantics { contentType = ContentType.EmailAddress },
                label = { Text("Email (optional)") }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { next() }),
            )
        }
        Problem(model.error, Modifier)
        MainButton("Send me a code", model.busy, complete, onClick = next)
        TextButton({ model.askName(!model.isNew) }, Modifier.align(Alignment.CenterHorizontally), !model.busy) {
            Text(if (model.isNew) "I have used this number before" else "First time? Add your name")
        }
        Quiet("Malé Taxi drives you. It gets your number, trips and places, and its terms apply.")
    }
}

@Composable
private fun Search(model: TaxiModel, here: TaxiPoint?, find: (String) -> List<TaxiPlace>) {
    var text by rememberSaveable(model.choosing) { mutableStateOf("") }
    val known = remember(text, find) { if (text.trim().length < 2) emptyList() else find(text).take(5) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    OutlinedTextField(
        text,
        {
            text = it
            model.search(it)
        },
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp).focusRequester(focus),
        placeholder = { Text("Search a street, building or place") },
        singleLine = true,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
    )
    Problem(model.error)
    LazyColumn(Modifier.fillMaxSize()) {
        val hints = model.hints
        items(known) { place ->
            ListItem(
                { Text(place.name) },
                Modifier.clickable(!model.busy) { model.set(place) },
                supportingContent = { Text("Bus stop") },
                leadingContent = { Icon(Icons.Outlined.DirectionsBus, null) },
                colors = Plain,
            )
        }
        if (hints != null) {
            items(hints, key = { it.id }) { hint ->
                ListItem(
                    { Text(hint.name.removeSuffix(", Maldives")) },
                    Modifier.clickable(!model.busy) { model.take(hint) },
                    leadingContent = { Icon(Icons.Outlined.Place, null) },
                    colors = Plain,
                )
            }
            if (hints.isEmpty() && known.isEmpty()) item { Quiet("Nothing found. Try another name, or choose it on the map.", Modifier.padding(16.dp)) }
        }
        if (here != null) {
            item {
                ListItem(
                    { Text("My location") },
                    Modifier.clickable { model.takeHere(here) },
                    leadingContent = { Icon(Icons.Outlined.MyLocation, null) },
                    colors = Plain,
                )
            }
        }
        item {
            ListItem(
                { Text("Choose on the map") },
                Modifier.clickable(onClick = model::chooseOnMap),
                leadingContent = { Icon(Icons.Outlined.Map, null) },
                colors = Plain,
            )
        }
        if (hints == null) {
            items(model.recent) { place ->
                ListItem(
                    { Text(place.name) },
                    Modifier.clickable { model.set(place) },
                    leadingContent = { Icon(Icons.Outlined.History, null) },
                    colors = Plain,
                )
            }
        }
    }
}

@Composable
private fun AccountPage(model: TaxiModel) {
    val account: Account = model.account ?: return
    var amount by rememberSaveable { mutableStateOf("") }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Column {
            Text(account.name.ifEmpty { "Malé Taxi customer" }, style = Theme.heading(20))
            Quiet(listOf(account.phone, account.email).filter { it.isNotEmpty() }.joinToString(" · "))
        }
        OutlinedButton({ model.open(TaxiPage.TRIPS) }, Modifier.fillMaxWidth()) { Text("Your trips") }
        HorizontalDivider()
        Row(verticalAlignment = Alignment.CenterVertically) {
            Title("Wallet", Modifier.weight(1f))
            Text(account.wallet?.let(::money) ?: "–", style = Theme.heading(20))
        }
        OutlinedTextField(
            amount, { text -> amount = text.filter { it.isDigit() }.take(5) }, Modifier.fillMaxWidth(),
            label = { Text("Amount to add") }, prefix = { Text("MVR ") }, singleLine = true,
            supportingText = { Text("From MVR 30 to MVR 50,000") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number, imeAction = ImeAction.Done),
        )
        Problem(model.error, Modifier)
        MainButton("Add to wallet", model.busy, (amount.toIntOrNull() ?: 0) in 30..50_000) { model.topUp(amount.toDouble()) }
        HorizontalDivider()
        TextButton(model::signOut, Modifier.align(Alignment.CenterHorizontally), !model.busy) { Text("Sign out") }
    }
}

@Composable
private fun Trips(model: TaxiModel) {
    var cancelling by remember { mutableStateOf<PastTrip?>(null) }
    Problem(model.error)
    val trips = model.trips
    when {
        trips == null && model.error == null -> Box(Modifier.fillMaxWidth().padding(32.dp), Alignment.Center) { CircularProgressIndicator() }
        trips?.isEmpty() == true -> Quiet("No trips yet.", Modifier.padding(16.dp))
        else -> LazyColumn(Modifier.fillMaxSize()) {
            items(trips.orEmpty(), key = { it.id }) { trip ->
                ListItem(
                    { Text("${trip.from} – ${trip.to}") },
                    supportingContent = {
                        val status = trip.status.replace('_', ' ').replaceFirstChar { it.uppercase() }
                        Text(listOfNotNull(trip.date?.take(16)?.replace('T', ' '), status, reasonText(trip.why)).joinToString(" · "))
                    },
                    trailingContent = {
                        if (trip.scheduled && trip.status in setOf("pending", "requested", "scheduled")) {
                            TextButton({ cancelling = trip }, enabled = !model.busy) { Text("Cancel") }
                        } else if (trip.fare != null) {
                            Text(money(trip.fare))
                        }
                    },
                    colors = Plain,
                )
            }
        }
    }
    cancelling?.let { trip ->
        HomeDialog(
            "Cancel this booking?", "${trip.from} – ${trip.to}",
            listOf(DialogAction("Cancel booking") {
                cancelling = null
                model.cancelScheduled(trip.id)
            }),
            cancel = "Keep", onCancel = { cancelling = null },
        )
    }
}

@Composable
private fun Chat(model: TaxiModel) {
    var text by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(model.trip?.id) {
        while (true) {
            model.loadChat()
            delay(5_000)
        }
    }
    Column(Modifier.fillMaxSize()) {
        // From the bottom, so that the newest is always in view.
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), reverseLayout = true) {
            items(model.chat.asReversed()) { message ->
                Box(
                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
                    if (message.mine) Alignment.CenterEnd else Alignment.CenterStart,
                ) {
                    Surface(
                        shape = RoundedCornerShape(16.dp),
                        color = if (message.mine) HomeStyle.sky else Theme.surface,
                    ) { Text(message.text, Modifier.widthIn(max = 280.dp).padding(horizontal = 14.dp, vertical = 8.dp)) }
                }
            }
        }
        Problem(model.error)
        Row(Modifier.padding(start = 16.dp, end = 4.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(text, { text = it }, Modifier.weight(1f), placeholder = { Text("Message") }, maxLines = 4)
            IconButton({ model.say(text.trim()) { text = "" } }, enabled = text.isNotBlank() && !model.busy) {
                Icon(Icons.AutoMirrored.Outlined.Send, "Send")
            }
        }
    }
}
