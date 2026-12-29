package me.yazak.niyami.rtl

import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import me.yazak.niyami.support.Theme

/** What the hub itself shows: the sheet over the map, or the tickets that were bought. The rest are pages. */
enum class Tab { MAP, ROUTES, TICKETS }

/** What is open on the map, in short. */
@Composable
fun MapCard(
    title: String,
    onClose: () -> Unit,
    onExpand: (() -> Unit)? = null,
    number: String? = null,
    color: String = "",
    star: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(
        Modifier.fillMaxWidth().swipes(up = onExpand, down = onClose),
        shape = SheetShape,
        color = Theme.surface,
        border = BorderStroke(1.dp, Theme.line),
    ) {
        Column(Modifier.navigationBarsPadding().padding(bottom = 16.dp)) {
            Handle(onExpand?.let { stringResource(R.string.show_more) }) { onExpand?.invoke() }
            Row(Modifier.padding(start = 16.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                if (number != null) LineSign(number, color, Modifier.padding(end = 10.dp))
                Text(title, Modifier.weight(1f).semantics { heading() }, style = Theme.heading(18), color = Theme.ink)
                star()
                IconButton(onClose) { Icon(Icons.Outlined.Close, stringResource(R.string.close)) }
            }
            content()
        }
    }
}

@Composable
fun PageTitle(text: String, detail: String? = null) = Column(Modifier.padding(horizontal = Theme.gutter, vertical = 12.dp)) {
    Text(text, Modifier.semantics { heading() }, style = Theme.display, color = Theme.ink)
    if (detail != null) Muted(detail)
}

