package me.yazak.niyami.pay

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.outlined.Message
import androidx.compose.material.icons.outlined.Email
import androidx.compose.material.icons.outlined.Key
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.PhonelinkLock
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import me.yazak.niyami.support.BeaconButton
import me.yazak.niyami.support.Theme

/** How a code reaches the passenger. */
enum class CodeWay(internal val icon: ImageVector) {
    TEXT(Icons.AutoMirrored.Outlined.Message),
    EMAIL(Icons.Outlined.Email),
    APP(Icons.Outlined.PhonelinkLock),
    OTHER(Icons.Outlined.Key),
}

/** One of the bank's choices, as it is shown. */
data class CodeChoice(val way: CodeWay, val title: String, val detail: String?)

private val HIDDEN = Regex("""\+?[^\s:()]*[*•●]+[^\s:()]*(?: ?[*•●\d]+)*""")
private val SAYS_TEXT = Regex("""\b(sms|text|mobile|phone)\b""", RegexOption.IGNORE_CASE)
private val SAYS_EMAIL = Regex("""\be-?mail\b|@""", RegexOption.IGNORE_CASE)
private val SAYS_APP = Regex("""\b(token|authenticator|app)\b""", RegexOption.IGNORE_CASE)

/** Splits the bank's words into the way and the address. Anything unusual is shown as the bank wrote it. */
fun codeChoice(label: String): CodeChoice {
    val said = label.trim()
    val ways = listOfNotNull(
        CodeWay.TEXT.takeIf { SAYS_TEXT.containsMatchIn(said) },
        CodeWay.EMAIL.takeIf { SAYS_EMAIL.containsMatchIn(said) },
        CodeWay.APP.takeIf { SAYS_APP.containsMatchIn(said) },
    )
    val hidden = HIDDEN.find(said)?.value
    val way = ways.singleOrNull()
        ?: (CodeWay.TEXT.takeIf { ways.isEmpty() && hidden != null })
        ?: return CodeChoice(CodeWay.OTHER, said, null)
    val title = when (way) {
        CodeWay.TEXT -> "Text message"
        CodeWay.EMAIL -> "Email"
        else -> "Authenticator app"
    }
    if (hidden != null) return CodeChoice(way, title, hidden)
    // A plain name needs no repeating, but a sentence can say something that matters.
    if (said.length > 24) return CodeChoice(way, said, null)
    return CodeChoice(
        way, title,
        when (way) {
            CodeWay.TEXT -> "To the number your bank has for you"
            CodeWay.EMAIL -> "To the address your bank has for you"
            else -> "Use the code it shows you"
        },
    )
}

/** Asks where the bank should send its code. [choices] are the values to answer with, and the bank's words. */
@Composable
fun BankChannelSheet(choices: List<Pair<String, String>>, onChoose: (String) -> Unit, onCancel: () -> Unit) = BankSheet(
    icon = Icons.Outlined.PhonelinkLock,
    title = "Where should the bank send your code?",
    detail = "Your card's bank checks that it's you before it pays. Choose one to get a one-time code.",
    onCancel = onCancel,
) {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
        for ((value, label) in choices) {
            val choice = remember(label) { codeChoice(label) }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(OptionShape)
                    .background(Theme.surfaceHi)
                    .border(1.dp, Theme.line, OptionShape)
                    .clickable(role = Role.Button) { onChoose(value) }
                    .heightIn(min = 76.dp)
                    .padding(horizontal = 14.dp, vertical = 12.dp),
                Arrangement.spacedBy(14.dp),
                Alignment.CenterVertically,
            ) {
                Box(Modifier.size(46.dp).background(Theme.surface, CircleShape), Alignment.Center) {
                    Icon(choice.way.icon, null, Modifier.size(22.dp), tint = Theme.accent)
                }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(choice.title, style = Theme.sans(16, FontWeight.SemiBold), color = Theme.ink)
                    choice.detail?.let { Text(it, style = Theme.caption, color = Theme.inkDim) }
                }
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Theme.inkFaint)
            }
        }
    }
}

/** Asks for the code itself. [hint] is what the bank said about it. */
@Composable
fun BankCodeSheet(
    code: String,
    onCode: (String) -> Unit,
    rejected: Boolean,
    hint: String?,
    onSubmit: () -> Unit,
    onCancel: () -> Unit,
) {
    val focus = remember { FocusRequester() }
    val complete = code.length >= 4
    BankSheet(
        icon = Icons.Outlined.Lock,
        title = "Enter the code",
        detail = hint ?: "Your bank just sent a one-time code to confirm this payment.",
        onCancel = onCancel,
    ) {
        BasicTextField(
            code,
            { typed -> onCode(typed.filter { it in '0'..'9' }.take(10)) },
            Modifier
                .fillMaxWidth()
                .focusRequester(focus)
                .semantics {
                    contentDescription = "Code"
                    contentType = ContentType.SmsOtpCode
                },
            singleLine = true,
            textStyle = Theme.sans(30, FontWeight.Bold).copy(color = Theme.ink, textAlign = TextAlign.Center, letterSpacing = 8.sp),
            cursorBrush = SolidColor(Theme.accent),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword, imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { if (complete) onSubmit() }),
            decorationBox = { field ->
                Box(
                    Modifier
                        .fillMaxWidth()
                        .background(Theme.surfaceHi, OptionShape)
                        .border(1.5.dp, if (rejected && code.isEmpty()) Theme.error else Theme.accent, OptionShape)
                        .padding(vertical = 18.dp),
                    Alignment.Center,
                ) {
                    if (code.isEmpty()) {
                        Text("••••••", style = Theme.sans(30, FontWeight.Bold).copy(letterSpacing = 8.sp), color = Theme.inkFaint)
                    }
                    field()
                }
            },
        )
        if (rejected) {
            Text(
                "That code wasn't accepted. Check it, or wait for a new one, and try again.",
                Modifier.semantics { liveRegion = LiveRegionMode.Assertive },
                style = Theme.caption, color = Theme.error, textAlign = TextAlign.Center,
            )
        }
        BeaconButton("Confirm payment", onSubmit, Modifier.fillMaxWidth(), enabled = complete)
    }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
}

private val OptionShape = RoundedCornerShape(18.dp)

/** A question from the bank, over whatever is being paid. A stray tap or back press must not cancel a payment. */
@Composable
private fun BankSheet(icon: ImageVector, title: String, detail: String, onCancel: () -> Unit, content: @Composable ColumnScope.() -> Unit) =
    Dialog(
        onDismissRequest = {},
        DialogProperties(dismissOnBackPress = false, dismissOnClickOutside = false, usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        val shown = remember { MutableTransitionState(false).apply { targetState = true } }
        Box(Modifier.fillMaxSize().statusBarsPadding().imePadding().navigationBarsPadding().padding(12.dp), Alignment.BottomCenter) {
            AnimatedVisibility(shown, enter = slideInVertically { it / 3 } + fadeIn()) {
                Surface(Modifier.widthIn(max = 480.dp), RoundedCornerShape(28.dp), Theme.surface, Theme.ink) {
                    Column(
                        Modifier.verticalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, top = 26.dp, bottom = 10.dp),
                        Arrangement.spacedBy(16.dp),
                        Alignment.CenterHorizontally,
                    ) {
                        Box(Modifier.size(64.dp).background(Theme.wash, CircleShape), Alignment.Center) {
                            Icon(icon, null, Modifier.size(28.dp), tint = Theme.accent)
                        }
                        Column(Modifier.padding(horizontal = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                            Text(title, Modifier.semantics { heading() }, style = Theme.heading(22), textAlign = TextAlign.Center)
                            Text(detail, style = Theme.sans(14, FontWeight.Normal), color = Theme.inkDim, textAlign = TextAlign.Center)
                        }
                        content()
                        TextButton(onCancel) { Text("Cancel payment", style = Theme.sans(15, FontWeight.SemiBold), color = Theme.inkDim) }
                    }
                }
            }
        }
    }
