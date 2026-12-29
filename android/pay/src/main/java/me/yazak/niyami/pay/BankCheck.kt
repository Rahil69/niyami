package me.yazak.niyami.pay

import android.annotation.SuppressLint
import android.content.Context
import android.view.ContextThemeWrapper
import android.view.ViewGroup.LayoutParams
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import androidx.core.net.toUri
import kotlin.coroutines.resume
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.JsonPrimitive
import me.yazak.niyami.engine.BmlCardPayClient.Channel
import me.yazak.niyami.engine.CheckEnd
import me.yazak.niyami.engine.CheckPage
import me.yazak.niyami.engine.array
import me.yazak.niyami.engine.bool
import me.yazak.niyami.engine.get
import me.yazak.niyami.engine.parseJson
import me.yazak.niyami.engine.string
import me.yazak.niyami.support.Theme

private const val LOOK_EVERY = 400L

/** How long a page may work by itself before it is shown. */
private const val PATIENCE = 8_000L

/** How long a page gets to react to an answer before it counts as refused. */
private const val REACTION = 4_000L
private const val NATIVE_TRIES = 2

/**
 * The card's bank checking who pays, on a page that has to run in a browser. It runs out of
 * sight while its questions can be asked natively, and is shown when they can't.
 */
class BankCheck internal constructor(internal val page: CheckPage, private val payment: CardPayment) {
    var shown by mutableStateOf(false); internal set
    internal var host by mutableStateOf(page.url.toUri().host.orEmpty())
    private val end = CompletableDeferred<CheckEnd>()

    /** The bank's answer is on its way to the merchant's bank, which can charge from then on. */
    private var passedOn = false
    private var atEnd = false

    internal suspend fun await() = end.await()

    internal fun cancel() {
        end.complete(if (passedOn) CheckEnd.UNCLEAR else CheckEnd.CANCELLED)
    }

    internal fun show() {
        if (!shown) page.note("page shown")
        shown = true
    }

    internal fun started(url: String) {
        host = url.toUri().host ?: host
        if (host != page.url.toUri().host) passedOn = true
        // The last page can move on before it counts as loaded.
        if (atEnd && !page.isEnd(url)) end.complete(CheckEnd.DONE)
        if (page.isEnd(url)) {
            passedOn = true
            atEnd = true
        }
    }

    internal fun finished(url: String) {
        if (atEnd || page.isEnd(url)) end.complete(CheckEnd.DONE)
    }

    /** Asks natively for what the page asks. */
    internal suspend fun drive(web: WebView) {
        var quiet = 0L
        var tries = 0
        while (!end.isCompleted && !shown) {
            delay(LOOK_EVERY)
            val seen = parseJson(web.run(LOOK))
            val channels = seen["channels"].array.orEmpty().mapNotNull { item ->
                Channel(item["value"].string ?: return@mapNotNull null, item["label"].string.orEmpty())
            }
            val asks = passedOn.not() && (seen["code"].bool == true || channels.size > 1)
            if (!asks) {
                quiet += LOOK_EVERY
                if (quiet >= PATIENCE) show()
                continue
            }
            quiet = 0
            if (tries >= NATIVE_TRIES + 1) return show()
            val answer = if (seen["code"].bool == true) {
                page.note("code asked")
                payment.enterOtp(retry = seen["wrong"].bool == true, hint = seen["hint"].string)
            } else {
                page.note("channel asked")
                payment.chooseChannel(channels)
            }
            tries++
            if (answer == null) return cancel()
            if (web.run("$ANSWER(${JsonPrimitive(answer)})") != "sent") return show()
            page.note("answered")
            delay(REACTION)
        }
    }
}

private suspend fun WebView.run(script: String): String = suspendCancellableCoroutine { reply ->
    evaluateJavascript(script) { raw ->
        // Scripts return strings, which arrive as JSON.
        if (reply.isActive) reply.resume(parseJson("[$raw]")[0].string.orEmpty())
    }
}

private const val COMMON = """
  const seen = e => { const s = getComputedStyle(e), r = e.getBoundingClientRect();
    return s.visibility !== 'hidden' && s.display !== 'none' && r.width > 0 && r.height > 0; };
  const all = q => [...document.querySelectorAll(q)];
  const words = e => (e.innerText || e.value || e.getAttribute('aria-label') || '').replace(/\s+/g, ' ').trim();
  const fields = all('input').filter(e => ['text','tel','number','password'].includes(e.type) && !e.readOnly && !e.disabled && seen(e));
  const radios = all('input[type=radio]').filter(e => !e.disabled);
  const go = all('button,input[type=submit],input[type=button],a[role=button]').filter(e => seen(e) &&
    /submit|verify|confirm|continue|next|proceed|send|authenticate|^ok$/i.test(words(e)) && !/resend|re-send|cancel|help/i.test(words(e)));
  const text = document.body ? document.body.innerText : '';
  const label = e => words((e.labels && e.labels[0]) || e.closest('label') || e.parentElement || e) || e.value;
"""

/** What the page asks: a code, when its only field is for one, or where to send it. */
private const val LOOK = """(function(){ try { $COMMON
  const code = fields.length === 1 && go.length > 0 && !document.querySelector('iframe[src^=http]') &&
    /otp|one.?time|code|passcode|token|pin\b/i.test(text + ' ' + fields[0].name + ' ' + fields[0].id + ' ' + fields[0].placeholder);
  const pick = fields.length === 0 && go.length > 0 && radios.length > 1 && new Set(radios.map(r => r.name)).size === 1;
  const lines = text.split('\n').map(l => l.trim()).filter(l => l.length > 12 && l.length < 220);
  return JSON.stringify({ code: code,
    channels: pick ? radios.map((r, i) => ({ value: String(i), label: label(r).slice(0, 80) })) : [],
    wrong: /incorrect|invalid|expired|wrong/i.test(text),
    hint: lines.find(l => /otp|code|sent/i.test(l)) || null });
} catch (e) { return '{}'; } })()"""

/** Fills in the answer and presses the page's own button, as a person would. */
private const val ANSWER = """(function(answer){ try { $COMMON
  if (go.length === 0) return 'no button';
  if (fields.length === 1) {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(fields[0], answer);
    for (const type of ['input', 'keyup', 'change']) fields[0].dispatchEvent(new Event(type, { bubbles: true }));
  } else {
    const radio = radios[Number(answer)];
    if (!radio) return 'no choice';
    radio.click();
  }
  // Some buttons wait for the field to be filled in.
  setTimeout(() => { const now = go.find(e => !e.disabled); if (now) now.click(); }, 300);
  return 'sent';
} catch (e) { return 'failed'; } })"""

/**
 * Runs the bank's check. Put it beside what covers it: it is behind that until it has to be
 * seen, and then fills the screen.
 */
@Composable
fun BankCheckPage(payment: CardPayment) {
    val check = payment.check ?: return
    val visible = check.shown
    Surface(
        Modifier.fillMaxSize().zIndex(if (visible) 1f else -1f)
            .then(if (visible) Modifier else Modifier.clearAndSetSemantics {}),
        color = Theme.paper,
    ) {
        Column(Modifier.windowInsetsPadding(WindowInsets.safeDrawing)) {
            Row(Modifier.fillMaxWidth().padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(check::cancel) { Icon(Icons.Default.Close, "Cancel payment") }
                Column(Modifier.padding(horizontal = 8.dp)) {
                    Text("Confirm with your bank", style = Theme.sans(17, FontWeight.SemiBold), color = Theme.ink)
                    // So that passengers can see who gets their code.
                    Text(check.host, style = Theme.caption, color = Theme.inkDim)
                }
            }
            key(check) {
                var web: WebView? by remember { mutableStateOf(null) }
                AndroidView(
                    factory = { context -> checkView(context, check).also { web = it } },
                    modifier = Modifier.fillMaxSize().clipToBounds(),
                    onRelease = { it.destroy() },
                )
                LaunchedEffect(web) { web?.let { check.drive(it) } }
            }
        }
    }
}

// The bank's page needs scripts. Nothing of the app is offered to it.
@SuppressLint("SetJavaScriptEnabled")
private fun checkView(context: Context, check: BankCheck) =
    WebView(ContextThemeWrapper(context, android.R.style.Theme_Material_Light_NoActionBar)).apply {
        layoutParams = LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT)
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.allowContentAccess = false
        settings.allowFileAccess = false
        // The bank has already met this browser.
        settings.userAgentString = check.page.userAgent
        val cookies = CookieManager.getInstance()
        cookies.setAcceptThirdPartyCookies(this, true)
        for (cookie in check.page.cookies) cookies.setCookie("https://${cookie.domain}${cookie.path}", cookie.toString())
        val scheme = check.page.url.toUri().scheme
        webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (request.url.scheme !in listOf("https", scheme, "about", "blob", "data")) return true
                if (request.isForMainFrame) check.started(request.url.toString())
                return false
            }

            override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) = check.started(url)
            override fun onPageFinished(view: WebView, url: String) = check.finished(url)

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) check.show()
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                check.cancel()
                return true
            }
        }
        // What the bank sent, where it was sent from. Asking again could use up the check.
        loadDataWithBaseURL(check.page.url, check.page.html, "text/html", "utf-8", check.page.url)
    }
