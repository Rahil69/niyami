package me.yazak.niyami.support

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** A scrolling column of [FormSection]s. */
@Composable
fun Form(padding: PaddingValues, content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier
            .fillMaxSize()
            .padding(padding)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = Theme.gutter, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
        content = content,
    )
}

@Composable
fun FormSection(
    title: String? = null,
    footer: String? = null,
    action: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (title != null) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(title, Modifier.weight(1f).padding(start = 16.dp), Theme.inkDim, style = Theme.caption)
                action()
            }
        }
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Theme.surface),
            content = content,
        )
        if (footer != null) {
            Text(footer, Modifier.padding(horizontal = 16.dp), Theme.inkDim, style = Theme.caption)
        }
    }
}

@Composable
fun RowDivider() = HorizontalDivider(Modifier.padding(start = 16.dp), color = Theme.line)

@Composable
private fun FormRow(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    Row(
        modifier.fillMaxWidth().heightIn(min = 54.dp).padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}

@Composable
fun ValueRow(label: String, value: String) = FormRow {
    Text(label, style = Theme.body, color = Theme.inkDim)
    Text(value, Modifier.weight(1f), style = Theme.body, textAlign = TextAlign.End)
}

@Composable
fun ToggleRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit) =
    FormRow(Modifier.toggleable(checked, role = Role.Switch, onValueChange = onChange)) {
        Text(label, Modifier.weight(1f), style = Theme.body)
        Switch(checked, onCheckedChange = null)
    }

@Composable
fun StepperRow(
    label: String,
    value: Int,
    range: IntRange,
    enabled: Boolean = true,
    help: String? = null,
    onChange: (Int) -> Unit,
) =
    FormRow(Modifier.semantics { stateDescription = "$value" }) {
        Column(Modifier.weight(1f)) {
            Text(label, style = Theme.body)
            if (help != null) Text(help, style = Theme.caption, color = Theme.inkDim)
        }
        IconButton({ onChange(value - 1) }, enabled = enabled && value > range.first) {
            Icon(Icons.Default.Remove, "Fewer $label")
        }
        Text("$value", Modifier.widthIn(min = 20.dp), style = Theme.body, textAlign = TextAlign.Center)
        IconButton({ onChange(value + 1) }, enabled = enabled && value < range.last) {
            Icon(Icons.Default.Add, "More $label")
        }
    }

/** One choice from [options], each a value and the name shown for it. */
@Composable
fun <T> PickerRow(
    label: String,
    selected: T,
    options: List<Pair<T & Any, String>>,
    enabled: Boolean = true,
    onSelect: (T & Any) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    Box {
        FormRow(Modifier.clickable(enabled, role = Role.DropdownList) { open = true }) {
            Text(label, style = Theme.body)
            Text(
                options.firstOrNull { it.first == selected }?.second ?: "Select",
                Modifier.weight(1f), style = Theme.body, color = Theme.inkDim, textAlign = TextAlign.End,
            )
            Icon(Icons.Default.ArrowDropDown, null, tint = Theme.inkFaint)
        }
        Box(Modifier.align(Alignment.BottomEnd)) {
            DropdownMenu(open, { open = false }) {
                for ((value, name) in options) {
                    DropdownMenuItem({ Text(name) }, onClick = {
                        open = false
                        onSelect(value)
                    })
                }
            }
        }
    }
}

private val shownDate = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)

/** A date between [earliest] and [latest], both included. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DateRow(
    label: String,
    date: LocalDate?,
    earliest: LocalDate = LocalDate.of(1900, 1, 1),
    latest: LocalDate = LocalDate.of(2100, 12, 31),
    enabled: Boolean = true,
    onChange: (LocalDate) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    FormRow(Modifier.clickable(enabled, role = Role.Button) { open = true }) {
        Text(label, Modifier.weight(1f), style = Theme.body)
        Text(
            date?.format(shownDate) ?: "Select",
            style = Theme.body, color = if (date == null) Theme.accent else Theme.inkDim,
        )
    }
    if (!open) return

    val state = rememberDatePickerState(
        initialSelectedDateMillis = date?.toUtcMillis(),
        initialDisplayedMonthMillis = (date ?: minOf(LocalDate.now(), latest)).toUtcMillis(),
        yearRange = earliest.year..latest.year,
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis.toUtcDate() in earliest..latest
            override fun isSelectableYear(year: Int) = year in earliest.year..latest.year
        },
    )
    DatePickerDialog(
        onDismissRequest = { open = false },
        confirmButton = {
            TextButton(
                onClick = {
                    open = false
                    state.selectedDateMillis?.let { onChange(it.toUtcDate()) }
                },
                enabled = state.selectedDateMillis?.toUtcDate()?.let { it in earliest..latest } == true,
            ) { Text("OK") }
        },
        dismissButton = { TextButton({ open = false }) { Text("Cancel") } },
    ) { DatePicker(state) }
}

private fun LocalDate.toUtcMillis() = atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
private fun Long.toUtcDate(): LocalDate = Instant.ofEpochMilli(this).atZone(ZoneOffset.UTC).toLocalDate()

/**
 * A text row. [hint] explains what is wrong, and is only passed while something is; [help]
 * shows otherwise.
 */
@Composable
fun TextRow(
    label: String,
    value: String,
    onChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    hint: String? = null,
    keyboard: KeyboardType = KeyboardType.Text,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.None,
    autofill: ContentType? = null,
    enabled: Boolean = true,
    help: String? = null,
    format: VisualTransformation = VisualTransformation.None,
) {
    TextField(
        value, onChange,
        modifier.fillMaxWidth().padding(bottom = if (hint ?: help == null) 0.dp else 10.dp)
            .semantics { if (autofill != null) contentType = autofill },
        enabled = enabled,
        label = { Text(label) },
        singleLine = true,
        visualTransformation = format,
        isError = hint != null,
        supportingText = (hint ?: help)?.let { { Text(it) } },
        keyboardOptions = KeyboardOptions(
            capitalization = capitalization,
            // Names, codes and numbers: a "correction" would only break them.
            autoCorrectEnabled = false,
            keyboardType = keyboard,
        ),
        colors = TextFieldDefaults.colors(
            focusedContainerColor = Color.Transparent,
            unfocusedContainerColor = Color.Transparent,
            disabledContainerColor = Color.Transparent,
            disabledIndicatorColor = Color.Transparent,
            errorContainerColor = Color.Transparent,
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
            errorIndicatorColor = Color.Transparent,
        ),
    )
}

/** A two-letter country code. */
@Composable
fun CountryRow(label: String, value: String, valid: Boolean, onChange: (String) -> Unit) = TextRow(
    label, value, { onChange(it.uppercase(java.util.Locale.ROOT)) },
    hint = "2-letter country code, e.g. MV.".takeIf { value.isNotEmpty() && !valid },
    capitalization = KeyboardCapitalization.Characters,
)
