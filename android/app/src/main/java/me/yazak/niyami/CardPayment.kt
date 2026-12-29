package me.yazak.niyami

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import me.yazak.niyami.pay.CardFields
import me.yazak.niyami.support.FormSection
import me.yazak.niyami.support.NiyamiTheme
import me.yazak.niyami.support.RowDivider
import me.yazak.niyami.support.Theme
import me.yazak.niyami.support.ValueRow

/** Paying for the held seats, on the same card form as RTL's tickets. */
@Composable
fun CardScreen(b: Booking) {
    val bank = b.bank ?: return
    val paying = b.busy.isNotEmpty()
    FareCard(b, b.selected, strong = true)
    NiyamiTheme {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            // The amount is the bank's own, which is what it charges.
            FormSection {
                ValueRow("Pay to", bank.merchant)
                RowDivider()
                ValueRow("Amount", bank.total)
                if (b.reference.isNotBlank()) {
                    RowDivider()
                    ValueRow("Booking reference", b.reference)
                }
            }
            if (!b.paid && (paying || !b.paymentSent)) CardFields(b.card, enabled = !paying)
            val said = Modifier.padding(horizontal = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }
            if (paying) Text(b.busy, said, Theme.inkDim, style = Theme.caption)
            else if (b.problem.isNotBlank()) Text(b.problem, said, Theme.error, style = Theme.body)
        }
    }
}
