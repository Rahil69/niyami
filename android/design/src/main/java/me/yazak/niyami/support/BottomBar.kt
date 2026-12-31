package me.yazak.niyami.support

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

/** The parts of the app that every service shares. */
enum class NavTab(val title: String, internal val icon: ImageVector) {
    HOME("Home", Icons.Default.Home),
    LOGS("Logs", Icons.Default.History),
    ACCOUNT("Account", Icons.Default.Person),
}

/** How much of the foot of a page the [BottomBar] lies over, above Android's own bar. */
val BOTTOM_BAR = 88.dp

/** A small floating pill. The open tab shows its name, and the others only a picture. */
@Composable
fun BottomBar(selected: NavTab, modifier: Modifier = Modifier, onSelect: (NavTab) -> Unit) = Row(
    modifier.clip(CircleShape).background(Theme.surface).border(1.dp, Theme.line, CircleShape).padding(6.dp).selectableGroup(),
    Arrangement.spacedBy(6.dp),
) {
    for (tab in NavTab.entries) {
        val active = tab == selected
        val fill by animateColorAsState(if (active) Theme.ink else Theme.surface, label = "fill")
        val color by animateColorAsState(if (active) Color.White else Theme.inkDim, label = "ink")
        val side by animateDpAsState(if (active) 20.dp else 15.dp, spring(.82f, Spring.StiffnessMediumLow), label = "side")
        Row(
            Modifier
                .height(50.dp)
                .clip(CircleShape)
                .background(fill)
                .selectable(active, role = Role.Tab) { onSelect(tab) }
                .then(if (active) Modifier else Modifier.semantics { contentDescription = tab.title })
                .padding(horizontal = side),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(tab.icon, null, Modifier.size(20.dp), tint = color)
            AnimatedVisibility(
                active,
                enter = fadeIn() + expandHorizontally(spring(.82f, Spring.StiffnessMediumLow)),
                exit = fadeOut() + shrinkHorizontally(spring(.82f, Spring.StiffnessMediumLow)),
            ) { Text(tab.title, Modifier.padding(start = 8.dp), color, style = Theme.sans(15, FontWeight.SemiBold), maxLines = 1, softWrap = false) }
        }
    }
}
