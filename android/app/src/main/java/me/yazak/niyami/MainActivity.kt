package me.yazak.niyami

import me.yazak.niyami.pay.BankCheckPage
import me.yazak.niyami.pay.BankQuestions
import android.os.Bundle
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.*
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.launch
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import me.yazak.niyami.rtl.Mode
import me.yazak.niyami.rtl.RtlApp
import me.yazak.niyami.rtl.RtlModel
import me.yazak.niyami.support.MORPH_MILLIS
import me.yazak.niyami.support.MorphPage
import me.yazak.niyami.support.MorphRoot
import me.yazak.niyami.support.NiyamiTheme
import me.yazak.niyami.support.NiyamiTypography
import me.yazak.niyami.support.Theme
import me.yazak.niyami.support.morph

val Ink = Color(0xff16161f)
val Faint = Color(0xffb4b9c4)
val LineColor = Color(0xffe3e6ec)
val Dim = Color(0xff868c98)
val Accent = Color(0xff4b57d6)
val Wash = Color(0xffeceefb)
val Paper = Color.White
val Round = RoundedCornerShape(22.dp)
val Gray = Color(0xffeef0f5)

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(androidx.activity.SystemBarStyle.light(0, 0))

        setContent {
            val scope = rememberCoroutineScope()
            val b = remember { Booking(Engine(WebView(this)), scope) }
            SideEffect {
                val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
                if (b.screen in listOf(Screen.Search, Screen.Results))
                    window.clearFlags(flag)
                else window.addFlags(flag)
                b.engine.web.importantForAccessibility = if (b.browser) 1 else 4
                b.engine.web.isFocusable = b.browser
                b.engine.web.isFocusableInTouchMode = b.browser
            }
            DisposableEffect(b) { onDispose { b.engine.web.destroy() } }
            MaterialTheme(
                colorScheme = lightColorScheme(primary = Accent, onSurface = Ink, surface = Paper),
                typography = NiyamiTypography,
            ) {
                var rtl by rememberSaveable { mutableStateOf(false) }
                MorphRoot {
                    // Buses and ferries cover flights, which stay composed because they hold the browser.
                    Box(if (rtl) Modifier.clearAndSetSemantics {} else Modifier) {
                        CompositionLocalProvider(LocalContentColor provides Ink) {
                            App(b, shown = !rtl, openPage = {
                                ViewModelProvider(this@MainActivity)[RtlModel::class.java].openPage(it)
                                rtl = true
                            })
                        }
                    }
                    // They draw their own way in and out.
                    AnimatedVisibility(rtl, enter = EnterTransition.None, exit = ExitTransition.None) {
                        MorphPage {
                            NiyamiTheme {
                                // Keeps taps from reaching the flights behind.
                                Box(Modifier.fillMaxSize().pointerInput(Unit) {}) {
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
                }
            }
        }
    }
}

@Composable
fun Title(text: String, size: Int = 30) =
    Text(text, fontSize = size.sp, lineHeight = (size + 5).sp, fontWeight = FontWeight.Bold)

@Composable
fun Panel(content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxWidth().background(Paper, Round).padding(17.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}

@Composable
fun Action(text: String, enabled: Boolean = true, click: () -> Unit) {
    Button(
        click,
        Modifier.fillMaxWidth().height(56.dp),
        enabled,
        shape = CircleShape,
    ) {
        Text(text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Line(content: @Composable RowScope.() -> Unit) {
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically, content)
}

@Composable
fun DateButton(
    label: String,
    value: LocalDate,
    min: LocalDate? = null,
    max: LocalDate? = null,
    change: (LocalDate) -> Unit,
) {
    val context = LocalContext.current
    TextButton({
        android.app
            .DatePickerDialog(
                context,
                { _, y, m, d -> change(LocalDate.of(y, m + 1, d)) },
                value.year,
                value.monthValue - 1,
                value.dayOfMonth,
            )
            .apply {
                min?.let {
                    datePicker.minDate =
                        it.atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
                }
                max?.let {
                    datePicker.maxDate =
                        it.atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
                }
            }
            .show()
    }) {
        Text("$label   ${value.format(DateTimeFormatter.ofPattern("dd MMM yyyy"))}")
    }
}

/**
 * The airline's page takes more memory than all the rest, so it is only kept while it can be needed.
 * It is never touched while a search, booking or payment is going on.
 */
@Composable
private fun SaveBrowser(b: Booking, shown: Boolean) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    LaunchedEffect(b, b.idle, b.engine.web, shown, lifecycle) {
        if (!b.idle) return@LaunchedEffect
        if (!shown) return@LaunchedEffect b.engine.release()
        lifecycle.currentStateFlow.map { it.isAtLeast(Lifecycle.State.STARTED) }.distinctUntilChanged().collectLatest { onScreen ->
            if (onScreen) {
                // Nobody chooses a flight for longer than this without a pause.
                repeat(4) { round ->
                    b.engine.warm()
                    if (round == 0) b.refreshAirports()
                    val left = b.engine.checkAhead()
                    b.engine.rest()
                    delay(left.coerceAtLeast(30_000))
                }
            } else {
                delay(60_000)
                if (b.idle) b.engine.release()
            }
        }
    }
}

@Composable
internal fun App(b: Booking, shown: Boolean = true, openPage: (Mode) -> Unit = {}) {
    // The app opens on the search, so going back from there leaves it.
    BackHandler(b.screen != Screen.Search || (b.busy.isNotEmpty() && !b.connecting)) { b.back() }
    LaunchedEffect(b) { if (b.airports.isEmpty()) b.open() }
    SaveBrowser(b, shown)
    Box(
        Modifier.fillMaxSize()
            .background(Brush.verticalGradient(listOf(Gray, Color(0xffe7e9ef))))
            .safeDrawingPadding()
            .imePadding()
    ) {
        // Keep the same browser attached and laid out while the native flow covers it.
        Column(Modifier.fillMaxSize()) {
            if (b.browser && !b.committed) QuickCheck(b::back)
            if (b.browser && b.committed)
                Line {
                    Text(
                        "Secure payment",
                        Modifier.weight(1f).padding(start = 12.dp),
                    )
                    val scope = rememberCoroutineScope()
                    TextButton({ scope.launch { b.copyDiagnostic(b.engine.pageInfo()) } }) {
                        Text("Copy page info")
                    }
                    TextButton(b::back) { Text("Cancel") }
                }
            key(b.engine.web) {
            AndroidView(
                { ctx -> android.widget.FrameLayout(ctx).apply { addView(b.engine.web) } },
                Modifier.fillMaxSize(),
                update = {
                    // A hidden page is slowed down, and then the airline's check can't finish.
                    it.visibility =
                        if (b.browser || b.busy.isNotEmpty() || b.engine.checking) android.view.View.VISIBLE else android.view.View.INVISIBLE
                },
            )
            }
        }
        if (!b.browser)
            Box(
                Modifier.fillMaxSize()
                    .background(Brush.verticalGradient(listOf(Gray, Color(0xffe7e9ef))))
                    // Keeps taps from reaching the page behind.
                    .pointerInput(Unit) {}
            ) {
                AnimatedVisibility(shown, enter = fadeIn(tween(MORPH_MILLIS / 2)), exit = fadeOut(tween(MORPH_MILLIS / 2))) {
                    MorphPage(b.screen == Screen.Search) {
                Column(Modifier.fillMaxSize()) {
                        Line {
                            if (b.screen == Screen.Search || b.screen == Screen.Confirmed) Spacer(Modifier.width(48.dp))
                            else IconButton(b::back) { Icon(Icons.Default.ChevronLeft, "Back") }
                            Box(Modifier.morph("title")) { Title(b.screen.title, 17) }
                            if (b.screen == Screen.Search) Options(b)
                            else Spacer(Modifier.width(48.dp))
                        }
                    key(b.screen) {
                        Column(
                            Modifier.weight(1f)
                                .fillMaxWidth()
                                .verticalScroll(rememberScrollState())
                                .padding(horizontal = 20.dp, vertical = 8.dp),
                            verticalArrangement =
                                Arrangement.spacedBy(
                                    when (b.screen) {
                                        Screen.Search -> 22.dp
                                        else -> 16.dp
                                    }
                                ),
                        ) {
                            when (b.screen) {
                                Screen.Search -> Search(b, openPage)
                                Screen.Results -> Results(b)
                                else -> PassengerScreens(b)
                            }
                            Spacer(Modifier.height(20.dp))
                        }
                        BookingFooter(b)
                    }
                }
                    }
                }
                // Paying says so on its own page.
                if (b.busy.isNotEmpty() && !b.connecting && b.screen != Screen.Payment)
                    Box(
                        Modifier.fillMaxSize().background(Gray.copy(alpha = .88f)).clickable(
                            interactionSource = null,
                            indication = null,
                        ) {},
                        Alignment.Center,
                    ) {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(16.dp),
                        ) {
                            CircularProgressIndicator()
                            Text(b.busy)
                            if (b.canCancel) TextButton(b::back) { Text("Cancel") }
                        }
                    }
            }
        BankCheckPage(b.card)
        BankQuestions(b.card)
        if (b.error.isNotBlank())
            AlertDialog(
                { b.error = "" },
                confirmButton = { TextButton({ b.error = "" }) { Text("OK") } },
                text = { Text(b.error) },
            )
    }
}

/** Over the airline's Cloudflare check, which is all that shows of its page. */
@Composable
private fun QuickCheck(cancel: () -> Unit) =
    Column(
        Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Line {
            IconButton(cancel) { Icon(Icons.Default.ChevronLeft, "Cancel") }
            Title("Quick check", 17)
            Spacer(Modifier.width(48.dp))
        }
        Icon(
            Icons.Default.Flight,
            null,
            Modifier.padding(top = 24.dp).size(64.dp).background(Wash, CircleShape).padding(18.dp).rotate(90f),
            tint = Accent,
        )
        Title("Confirm you're a person", 22)
        Text(
            "Maldivian asks for this now and then. Tick the box below and your flights load by themselves.",
            color = Dim,
            fontSize = 14.sp,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
        )
    }

@Composable
private fun Options(b: Booking) {
    var menu by remember { mutableStateOf(false) }
    Box {
        IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "Options") }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(
                { Text("Reconnect to Maldivian") },
                {
                    menu = false
                    b.open(true)
                },
            )
            DropdownMenuItem(
                { Text("Saved passengers") },
                {
                    menu = false
                    b.previous = Screen.Search
                    b.screen = Screen.Saved
                },
            )
        }
    }
}
