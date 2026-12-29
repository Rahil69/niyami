package me.yazak.niyami

import android.os.Bundle
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.launch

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
                if (b.screen in listOf(Screen.Home, Screen.Search, Screen.Results))
                    window.clearFlags(flag)
                else window.addFlags(flag)
                b.engine.web.importantForAccessibility = if (b.browser) 1 else 4
                b.engine.web.isFocusable = b.browser
                b.engine.web.isFocusableInTouchMode = b.browser
            }
            DisposableEffect(b) { onDispose { b.engine.web.destroy() } }
            MaterialTheme(
                colorScheme = lightColorScheme(primary = Accent, onSurface = Ink, surface = Paper)
            ) {
                CompositionLocalProvider(LocalContentColor provides Ink) { App(b) }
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
        shape = RoundedCornerShape(18.dp),
    ) {
        Text(text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
fun Line(content: @Composable RowScope.() -> Unit) {
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically, content)
}

@Composable
fun Section(text: String, size: Int = 20) = Line {
    Text(
        text,
        fontSize = size.sp,
        fontWeight = if (size == 22) FontWeight.SemiBold else FontWeight.Bold,
    )
    Text("See all", color = Accent, fontSize = 13.sp)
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
        if (label.isEmpty())
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Icon(Icons.Default.CalendarMonth, null, Modifier.tileIcon())
                Text(value.format(DateTimeFormatter.ofPattern("dd MMM")), color = Ink)
            }
        else Text("$label   ${value.format(DateTimeFormatter.ofPattern("dd MMM yyyy"))}")
    }
}

@Composable
internal fun App(b: Booking) {
    BackHandler(b.screen != Screen.Home) { b.back() }
    Box(
        Modifier.fillMaxSize()
            .background(Brush.verticalGradient(listOf(Gray, Color(0xffe7e9ef))))
            .safeDrawingPadding()
            .imePadding()
    ) {
        // Keep the same browser attached and laid out while the native flow covers it.
        Column(Modifier.fillMaxSize()) {
            if (b.browser)
                Line {
                    Text(
                        if (b.committed) "Secure payment" else b.verifyHint,
                        Modifier.weight(1f).padding(start = 12.dp),
                    )
                    if (b.committed) {
                        val scope = rememberCoroutineScope()
                        TextButton({ scope.launch { b.copyDiagnostic(b.engine.pageInfo()) } }) {
                            Text("Copy page info")
                        }
                    }
                    TextButton(b::back) { Text("Cancel") }
                }
            AndroidView(
                { ctx -> android.widget.FrameLayout(ctx).apply { addView(b.engine.web) } },
                Modifier.fillMaxSize(),
                update = {
                    it.visibility =
                        if (b.browser) android.view.View.VISIBLE else android.view.View.INVISIBLE
                },
            )
        }
        if (!b.browser)
            Box(
                Modifier.fillMaxSize()
                    .background(Brush.verticalGradient(listOf(Gray, Color(0xffe7e9ef))))
            ) {
                Column {
                    if (b.screen != Screen.Home)
                        Line {
                            if (b.screen == Screen.Confirmed) Spacer(Modifier.width(48.dp))
                            else IconButton(b::back) { Icon(Icons.Default.ChevronLeft, "Back") }
                            Title(b.screen.title, 17)
                            if (b.screen == Screen.Search) Options(b)
                            else Spacer(Modifier.width(48.dp))
                        }
                    key(b.screen) {
                        val card = remember { CardDraft() }
                        Column(
                            Modifier.weight(1f)
                                .fillMaxWidth()
                                .verticalScroll(rememberScrollState())
                                .padding(horizontal = 20.dp, vertical = 8.dp),
                            verticalArrangement =
                                Arrangement.spacedBy(if (b.screen == Screen.Home) 24.dp else 16.dp),
                        ) {
                            when (b.screen) {
                                Screen.Home -> Home { b.open() }
                                Screen.Search -> Search(b)
                                Screen.Results -> Results(b)
                                else -> PassengerScreens(b, card)
                            }
                            Spacer(Modifier.height(if (b.screen == Screen.Home) 100.dp else 20.dp))
                        }
                        BookingFooter(b, card)
                    }
                }
                if (b.screen == Screen.Home) Box(Modifier.align(Alignment.BottomCenter)) { Tabs() }
                if (b.busy.isNotEmpty())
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
        b.challenge?.let { BankPrompt(it) }
        if (b.error.isNotBlank())
            AlertDialog(
                { b.error = "" },
                confirmButton = { TextButton({ b.error = "" }) { Text("OK") } },
                text = { Text(b.error) },
            )
    }
}

@Composable
private fun Options(b: Booking) {
    var menu by remember { mutableStateOf(false) }
    Box {
        IconButton({ menu = true }) { Icon(Icons.Default.MoreHoriz, "Options") }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem(
                { Text("Reset browser (clear cookies)") },
                {
                    menu = false
                    b.open(true)
                },
            )
            DropdownMenuItem(
                { Text("Run native probe (experiment)") },
                {
                    menu = false
                    b.runStep("Checking connection…") { b.copyDiagnostic(b.engine.probe()) }
                },
            )
            DropdownMenuItem(
                { Text("Native engine (fare + passenger)") },
                {
                    b.engine.native = !b.engine.native
                    menu = false
                },
                trailingIcon = { Checkbox(b.engine.native, null) },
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
