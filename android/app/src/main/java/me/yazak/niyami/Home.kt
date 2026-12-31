package me.yazak.niyami

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.People
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import me.yazak.niyami.rtl.Mode
import me.yazak.niyami.rtl.RtlApp
import me.yazak.niyami.rtl.RtlModel
import me.yazak.niyami.rtl.RtlServices
import me.yazak.niyami.rtl.ServiceTab
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.support.BOTTOM_BAR
import me.yazak.niyami.support.BottomBar
import me.yazak.niyami.support.MorphPage
import me.yazak.niyami.support.MorphRoot
import me.yazak.niyami.support.NavTab
import me.yazak.niyami.support.NiyamiTheme
import me.yazak.niyami.support.Theme
import me.yazak.niyami.support.paperBackground

/** The whole app: the services at the top, and what they share at the bottom. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun Home(b: Booking, rtlModel: () -> RtlModel) {
    var rtl by rememberSaveable { mutableStateOf(false) }
    var tab by rememberSaveable { mutableStateOf(NavTab.HOME) }
    // Saved passengers open from the account, and lead back to it.
    val editing = tab == NavTab.ACCOUNT && b.screen in listOf(Screen.Saved, Screen.Edit)
    val covered = tab != NavTab.HOME && !editing
    val service = rtl && !editing
    MorphRoot {
        // Buses and ferries cover flights, which stay composed because they hold the browser.
        Box(if (service || covered) Modifier.clearAndSetSemantics {} else Modifier) {
            CompositionLocalProvider(LocalContentColor provides Ink) {
                App(b, shown = !service) { next ->
                    if (next != ServiceTab.FLIGHTS) {
                        rtlModel().run { openPage(if (next == ServiceTab.TAXI) Mode.TAXIS else lastMode) }
                        rtl = true
                    }
                }
            }
        }
        // They draw their own way in and out.
        AnimatedVisibility(service, enter = EnterTransition.None, exit = ExitTransition.None) {
            MorphPage {
                NiyamiTheme {
                    // Keeps taps from reaching the flights behind.
                    Box((if (covered) Modifier.clearAndSetSemantics {} else Modifier).fillMaxSize().pointerInput(Unit) {}) {
                        CompositionLocalProvider(LocalContentColor provides Theme.ink) {
                            RtlApp(
                                onClose = { rtl = false },
                                onFlights = {
                                    b.open()
                                    rtl = false
                                },
                            )
                        }
                    }
                }
            }
        }
        NiyamiTheme { Box(Modifier.fillMaxSize()) {
            AnimatedVisibility(covered, enter = fadeIn(), exit = fadeOut()) {
                BackHandler(covered) { tab = NavTab.HOME }
                Box(Modifier.fillMaxSize().paperBackground().pointerInput(Unit) {}) {
                    // What is fading out stays what it was.
                    var last by remember { mutableStateOf(tab) }
                    if (covered) last = tab
                    if (last == NavTab.LOGS) Logs(b.tickets.all) else Account(b)
                }
            }
            val atRoot = covered || if (service) rtlModel().isAtRoot else b.screen == Screen.Search && !b.browser && (b.busy.isEmpty() || b.connecting)
            AnimatedVisibility(
                atRoot && !WindowInsets.isImeVisible,
                Modifier.align(Alignment.BottomCenter),
                enter = fadeIn() + slideInVertically { it },
                exit = fadeOut() + slideOutVertically { it },
            ) { BottomBar(tab, Modifier.navigationBarsPadding().padding(bottom = 10.dp)) { tab = it } }
        } }
    }
}

@Composable
private fun Shared(title: String, content: @Composable ColumnScope.() -> Unit) = Column(
    Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState())
        .padding(horizontal = Theme.gutter).padding(top = 16.dp, bottom = BOTTOM_BAR + 16.dp),
    Arrangement.spacedBy(16.dp),
) {
    Text(title, Modifier.semantics { heading() }, style = Theme.display, color = Theme.ink)
    content()
}

private class Attempt(val icon: Painter, val turn: Float, val title: String, val detail: String, val state: String)

private val BOUGHT = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.UK).withZone(ZoneId.of("Indian/Maldives"))

/** Every ticket this phone has kept, and the orders at RTL that were never paid. */
@Composable
internal fun Logs(flights: List<FlightTicket>) {
    val context = LocalContext.current
    val wallet = remember { RtlServices.get(context).wallet }
    val rides by wallet.tickets.collectAsState()
    val plane = rememberVectorPainter(Icons.Default.Flight)
    val bus = painterResource(me.yazak.niyami.rtl.R.drawable.ic_bus)
    val boat = painterResource(me.yazak.niyami.rtl.R.drawable.ic_boat)
    val all = flights.map { Attempt(plane, 90f, "${it.from} – ${it.to}", "${it.day}, ${it.reference}", if (it.confirmed) "Booked" else "Not confirmed") } +
        rides.map {
            Attempt(
                if (it.service == Service.BUS) bus else boat, 0f,
                it.title ?: it.passes.firstOrNull()?.type ?: "RTL ticket",
                listOfNotNull(BOUGHT.format(Instant.ofEpochMilli(it.boughtAt)), it.price).joinToString(),
                if (it.paid) "Paid" else "Not paid",
            )
        }
    Shared("Logs") {
        val card = Modifier.fillMaxWidth().background(Theme.surface, RoundedCornerShape(Theme.cardRadius))
        if (all.isEmpty()) {
            Column(card.padding(horizontal = 24.dp, vertical = 44.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                Icon(Icons.Default.History, null, Modifier.size(30.dp), tint = Theme.inkFaint)
                Text("No attempts yet", style = Theme.sans(15, FontWeight.SemiBold), color = Theme.inkDim)
                Text("Every ticket you book, flights and RTL, shows up here.", style = Theme.caption, color = Theme.inkDim, textAlign = TextAlign.Center)
            }
        } else for (item in all) {
            Row(card.padding(16.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                RowIcon(item.icon, item.turn)
                RowText(item.title, item.detail, Modifier.weight(1f))
                Text(item.state, style = Theme.caption, color = if (item.state in listOf("Paid", "Booked")) Theme.accent else Theme.inkDim)
            }
        }
    }
}

@Composable
internal fun Account(b: Booking) = Shared("Account") {
    var clearing by remember { mutableStateOf(false) }
    if (b.busy.isEmpty()) clearing = false
    Text("Your profile and saved details will live here.", style = Theme.body, color = Theme.inkDim)
    Entry(Icons.Outlined.People, "Saved passengers", "Fills in who is flying for you.") {
        b.previous = Screen.Search
        b.screen = Screen.Saved
    }
    Entry(Icons.Outlined.DeleteOutline, "Clear cookies", "Resets the booking browser if it gets stuck.", clearing) {
        if (b.busy.isEmpty()) {
            b.open(true)
            clearing = true
        }
    }
}

@Composable
private fun Entry(icon: ImageVector, title: String, detail: String, busy: Boolean = false, onClick: () -> Unit) = Row(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(Theme.cardRadius)).background(Theme.surface).border(1.dp, Theme.line, RoundedCornerShape(Theme.cardRadius))
        .clickable(!busy, role = Role.Button, onClick = onClick).padding(16.dp),
    Arrangement.spacedBy(14.dp),
    Alignment.CenterVertically,
) {
    RowIcon(rememberVectorPainter(icon))
    RowText(title, detail, Modifier.weight(1f))
    if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
    else Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Theme.inkFaint)
}

@Composable
private fun RowIcon(icon: Painter, turn: Float = 0f) = Box(Modifier.size(44.dp).background(Theme.surfaceHi, CircleShape), Alignment.Center) {
    Icon(icon, null, Modifier.size(21.dp).rotate(turn), tint = Theme.inkDim)
}

@Composable
private fun RowText(title: String, detail: String, modifier: Modifier) = Column(modifier, Arrangement.spacedBy(2.dp)) {
    Text(title, style = Theme.sans(16, FontWeight.SemiBold), color = Theme.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
    Text(detail, style = Theme.caption, color = Theme.inkDim)
}
