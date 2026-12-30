package me.yazak.niyami.rtl

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Flight
import androidx.compose.material.icons.filled.LocalTaxi
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import me.yazak.niyami.support.ServicePill
import me.yazak.niyami.support.Theme
import me.yazak.niyami.support.morph

/** What the app books. Buses and ferries are both RTL's. */
enum class ServiceTab { FLIGHTS, RTL, TAXI }

/** Every service, at the same place at the top of each page. */
@Composable
fun ServiceBar(selected: ServiceTab, modifier: Modifier = Modifier, overMap: Boolean = false, onSelect: (ServiceTab) -> Unit) = Row(
    modifier.fillMaxWidth().padding(start = Theme.gutter, end = Theme.gutter, top = 8.dp, bottom = 4.dp).selectableGroup(),
    Arrangement.spacedBy(10.dp),
) {
    for (tab in ServiceTab.entries) {
        ServicePill(
            when (tab) {
                ServiceTab.FLIGHTS -> rememberVectorPainter(Icons.Default.Flight)
                ServiceTab.RTL -> painterResource(R.drawable.ic_bus)
                ServiceTab.TAXI -> rememberVectorPainter(Icons.Default.LocalTaxi)
            },
            stringResource(
                when (tab) {
                    ServiceTab.FLIGHTS -> R.string.flights
                    ServiceTab.RTL -> R.string.rtl_short
                    ServiceTab.TAXI -> R.string.taxi
                },
            ),
            active = tab == selected,
            Modifier.weight(1f).morph(tab.name),
            overMap,
        ) { onSelect(tab) }
    }
}
